--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcHealth.lua
    Descricao: Registro de saude, infeccao Knox, ferimentos de perna, temperatura, cura e dano de zumbis.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}
-- False keeps eating/drinking visual. Set either switch to true for real stats and item use.
if LivingWorldNPC.activateRealHungry == nil then LivingWorldNPC.activateRealHungry = false end
if LivingWorldNPC.activateRealThirst == nil then LivingWorldNPC.activateRealThirst = false end

-- A general daily maintenance target for NPCs with real hunger enabled.
LivingWorldNPC.NPC_DAILY_CALORIE_TARGET = LivingWorldNPC.NPC_DAILY_CALORIE_TARGET or 2200

function LivingWorldNPC.setRealHungryEnabled(enabled)
    LivingWorldNPC.activateRealHungry = enabled == true
end

function LivingWorldNPC.setRealThirstEnabled(enabled)
    LivingWorldNPC.activateRealThirst = enabled == true
end

local function getWorldAgeHours()
    if type(getGameTime) ~= "function" then return nil end
    local ok, time = pcall(getGameTime)
    if not ok or not time then return nil end
    local value
    pcall(function()
        if type(time.getWorldAgeHours) == "function" then value = tonumber(time:getWorldAgeHours()) end
        if value == nil and type(time.getWorldAgeDays) == "function" then
            value = (tonumber(time:getWorldAgeDays()) or 0) * 24
        end
    end)
    return value
end

local function ensureNutrition(s)
    local h = LivingWorldNPC._internal.ensureHealthRecord(s)
    if type(h.nutrition) ~= "table" then
        local ageHours = getWorldAgeHours() or 0
        h.nutrition = {
            weight = 80,
            calories = 0,
            dailyCalorieIntake = 0,
            carbohydrates = 0,
            proteins = 0,
            lipids = 0,
            gameDay = math.floor(ageHours / 24),
            lastWorldAgeHours = ageHours,
            trend = "Estavel",
        }
    end
    local n = h.nutrition
    n.weight = math.max(35, math.min(250, tonumber(n.weight) or 80))
    LivingSurvivorData.normalizeNutritionBalances(n)
    n.gameDay = math.max(0, math.floor(tonumber(n.gameDay) or 0))
    n.trend = tostring(n.trend or "Estavel")
    return h, n
end

function LivingWorldNPC.getNpcNutrition(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return nil end
    local _, n = ensureNutrition(s)
    return n
end

function LivingWorldNPC.captureNpcNutritionIntake(item, fraction)
    if not item then return nil end
    local portion = math.max(0, math.min(1, tonumber(fraction) or 1))
    local function read(method)
        local ok, value = pcall(function() return type(item[method]) == "function" and tonumber(item[method](item)) or 0 end)
        return ok and math.max(0, value or 0) * portion or 0
    end
    local calories, carbohydrates, proteins, lipids = 0, 0, 0, 0
    local fluid
    pcall(function()
        if type(item.getFluidContainer) == "function" then fluid = item:getFluidContainer() end
        if type(item.getFluidContainerFromSelfOrWorldItem) == "function" and not fluid then
            fluid = item:getFluidContainerFromSelfOrWorldItem()
        end
    end)
    if fluid then
        pcall(function()
            local properties = type(fluid.getProperties) == "function" and fluid:getProperties() or nil
            if properties then
                calories = (tonumber(properties:getCalories()) or 0) * portion
                carbohydrates = (tonumber(properties:getCarbohydrates()) or 0) * portion
                proteins = (tonumber(properties:getProteins()) or 0) * portion
                lipids = (tonumber(properties:getLipids()) or 0) * portion
            end
        end)
    else
        local burnt = false
        pcall(function() burnt = type(item.IsBurnt) == "function" and item:IsBurnt() == true end)
        if burnt then portion = portion / 5 end
        calories = read("getCalories")
        carbohydrates = read("getCarbohydrates")
        proteins = read("getProteins")
        lipids = read("getLipids")
    end
    return {
        isNpcNutritionSnapshot = true,
        calories = calories,
        carbohydrates = carbohydrates,
        proteins = proteins,
        lipids = lipids,
    }
end

function LivingWorldNPC.recordNpcNutritionIntake(survivorId, intake, fraction)
    if not LivingWorldNPC.activateRealHungry or not intake then return false end
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return false end
    local _, n = ensureNutrition(s)
    local snapshot = type(intake) == "table" and intake.isNpcNutritionSnapshot == true
        and intake or LivingWorldNPC.captureNpcNutritionIntake(intake, fraction)
    if not snapshot then return false end
    local calories = tonumber(snapshot.calories) or 0
    n.calories = n.calories + calories
    n.dailyCalorieIntake = n.dailyCalorieIntake + calories
    n.carbohydrates = n.carbohydrates + (tonumber(snapshot.carbohydrates) or 0)
    n.proteins = n.proteins + (tonumber(snapshot.proteins) or 0)
    n.lipids = n.lipids + (tonumber(snapshot.lipids) or 0)
    LivingSurvivorData.normalizeNutritionBalances(n)
    LivingSurvivorData.syncToSave(s)
    return true
end

function LivingWorldNPC.updateNpcMetabolism(char, survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s or not char then return end
    local _, n = ensureNutrition(s)
    local ageHours = getWorldAgeHours()
    local previousHours = tonumber(n.lastWorldAgeHours)
    local elapsedHours = 0
    local dayChanged = false
    if ageHours then
        if previousHours then elapsedHours = math.max(0, math.min(24, ageHours - previousHours)) end
        n.lastWorldAgeHours = ageHours
        local target = math.max(1, tonumber(LivingWorldNPC.NPC_DAILY_CALORIE_TARGET) or 2200)
        local day = math.floor(ageHours / 24)
        dayChanged = day > n.gameDay
        if dayChanged then
            if LivingWorldNPC.activateRealHungry == true then
                local surplus = n.dailyCalorieIntake - target
                local gainMultiplier = 1
                local maxMacro = math.max(tonumber(n.carbohydrates) or 0, tonumber(n.lipids) or 0)
                if surplus > 0 then
                    if maxMacro > 700 then
                        gainMultiplier = 3
                    elseif maxMacro > 400 then
                        gainMultiplier = 2
                    end
                end
                local weightDelta = surplus / 7700
                if weightDelta > 0 then weightDelta = weightDelta * gainMultiplier end
                n.weight = math.max(35, math.min(250, n.weight + weightDelta))
                if surplus > 500 or (surplus > 0 and gainMultiplier > 1) then
                    n.trend = "Ganho acentuado"
                elseif surplus > 100 then
                    n.trend = "Ganho"
                elseif surplus < -500 then
                    n.trend = "Perda acentuada"
                elseif surplus < -100 then
                    n.trend = "Perda"
                else
                    n.trend = "Estavel"
                end
            else
                n.trend = "Estavel"
            end
            n.dailyCalorieIntake = 0
            n.gameDay = day
        end
        if LivingWorldNPC.activateRealHungry == true and elapsedHours > 0 then
            local worldSeconds = elapsedHours * 3600
            n.calories = n.calories - target * elapsedHours / 24
            n.carbohydrates = n.carbohydrates - 0.0035 * worldSeconds
            n.proteins = n.proteins - 0.00086 * worldSeconds
            n.lipids = n.lipids - 0.00113 * worldSeconds
            LivingSurvivorData.normalizeNutritionBalances(n)
        end
    end
    local stats
    pcall(function() if type(char.getStats) == "function" then stats = char:getStats() end end)
    pcall(function()
    if stats and CharacterStat and type(stats.get) == "function" and type(stats.set) == "function" then
        local worldSeconds = elapsedHours * 3600
        local statsMultiplier = 1.0
        pcall(function()
            if SandboxOptions and SandboxOptions.instance
                and type(SandboxOptions.instance.getStatsDecreaseMultiplier) == "function" then
                statsMultiplier = math.max(0, tonumber(SandboxOptions.instance:getStatsDecreaseMultiplier()) or 1.0)
            end
        end)
        local running = type(char.isRunning) == "function" and char:isRunning() == true
        if LivingWorldNPC.activateRealHungry and CharacterStat.HUNGER then
            local hunger = tonumber(stats:get(CharacterStat.HUNGER)) or 0
            local rate = (ZomboidGlobals and tonumber(ZomboidGlobals.HungerIncrease)) or 0.0000096
            local appetite = math.max(0, 1 - hunger)
            local foodEaten = false
            pcall(function()
                local moodles = type(char.getMoodles) == "function" and char:getMoodles() or nil
                if moodles and MoodleType and MoodleType.FOOD_EATEN and type(moodles.getMoodleLevel) == "function" then
                    foodEaten = (tonumber(moodles:getMoodleLevel(MoodleType.FOOD_EATEN)) or 0) > 0
                end
            end)
            if foodEaten then
                rate = running
                    and ((ZomboidGlobals and tonumber(ZomboidGlobals.HungerIncreaseWhenExercise)) or rate) or
                    ((ZomboidGlobals and tonumber(ZomboidGlobals.HungerIncreaseWhenWellFed)) or 0)
            elseif running and ZomboidGlobals and tonumber(ZomboidGlobals.HungerIncreaseWhenExercise) then
                rate = tonumber(ZomboidGlobals.HungerIncreaseWhenExercise) / 3
            end
            pcall(function()
                local traits = type(char.getCharacterTraits) == "function" and char:getCharacterTraits() or nil
                if traits and CharacterTrait and type(traits.get) == "function" then
                    if CharacterTrait.HEARTY_APPETITE and traits:get(CharacterTrait.HEARTY_APPETITE) then appetite = appetite * 1.5 end
                    if CharacterTrait.LIGHT_EATER and traits:get(CharacterTrait.LIGHT_EATER) then appetite = appetite * 0.75 end
                end
            end)
            pcall(function()
                if type(char.getHungerMultiplier) == "function" then
                    rate = rate * math.max(0, tonumber(char:getHungerMultiplier()) or 1)
                end
            end)
            stats:set(CharacterStat.HUNGER, math.max(0, math.min(1, hunger + rate * statsMultiplier * appetite * worldSeconds * 0.8)))
        end
        if LivingWorldNPC.activateRealThirst and CharacterStat.THIRST then
            local thirst = tonumber(stats:get(CharacterStat.THIRST)) or 0
            local rate = (ZomboidGlobals and tonumber(ZomboidGlobals.ThirstIncrease)) or 0.000008
            local sleeping = type(char.isAsleep) == "function" and char:isAsleep() == true
            if sleeping and ZomboidGlobals and tonumber(ZomboidGlobals.ThirstSleepingIncrease) then
                rate = tonumber(ZomboidGlobals.ThirstSleepingIncrease)
            end
            pcall(function()
                if type(char.getRunningThirstReduction) == "function" and running then
                    rate = rate * math.max(0, tonumber(char:getRunningThirstReduction()) or 1)
                end
                if type(char.getThirstMultiplier) == "function" then
                    rate = rate * math.max(0, tonumber(char:getThirstMultiplier()) or 1)
                end
                local traits = type(char.getCharacterTraits) == "function" and char:getCharacterTraits() or nil
                if traits and CharacterTrait and type(traits.get) == "function" then
                    if CharacterTrait.HIGH_THIRST and traits:get(CharacterTrait.HIGH_THIRST) then rate = rate * 2 end
                    if CharacterTrait.LOW_THIRST and traits:get(CharacterTrait.LOW_THIRST) then rate = rate * 0.5 end
                end
            end)
            stats:set(CharacterStat.THIRST, math.max(0, math.min(1, thirst + rate * statsMultiplier * worldSeconds * 0.8)))
        end
    end
    end)
    n.weightBand = n.weight >= 100 and "obese" or (n.weight > 85 and "overweight" or (n.weight <= 50 and "emaciated" or (n.weight <= 65 and "very_underweight" or (n.weight < 75 and "underweight" or "healthy"))))
    local previousTraitBand = n.traitBand
    n.traitBand = n.weightBand
    pcall(function()
        if not CharacterTrait or type(char.getCharacterTraits) ~= "function" then return end
        local traits = char:getCharacterTraits()
        if not traits then return end
        local traitNames = { "UNDERWEIGHT", "VERY_UNDERWEIGHT", "EMACIATED", "OVERWEIGHT", "OBESE" }
        n.baseWeightTraits = type(n.baseWeightTraits) == "table" and n.baseWeightTraits or {}
        for _, name in ipairs(traitNames) do
            local trait = CharacterTrait[name]
            if trait then
                local current = type(traits.get) == "function" and traits:get(trait) == true or false
                if n.baseWeightTraits[name] == nil then n.baseWeightTraits[name] = current end
                local requested = n.weightBand == string.lower(name)
                if name == "VERY_UNDERWEIGHT" then requested = n.weightBand == "very_underweight" end
                if name == "UNDERWEIGHT" then requested = n.weightBand == "underweight" end
                if name == "EMACIATED" then requested = n.weightBand == "emaciated" end
                if name == "OVERWEIGHT" then requested = n.weightBand == "overweight" end
                if name == "OBESE" then requested = n.weightBand == "obese" end
                local desired = n.baseWeightTraits[name] == true or requested
                if current ~= desired and type(traits.set) == "function" then
                    traits:set(trait, desired)
                end
            end
        end
    end)
    if dayChanged or previousTraitBand ~= n.traitBand then LivingSurvivorData.syncToSave(s) end
    return n
end

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeCall = function(...) return LivingWorldNPC._internal.safeCall(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end
local findNearbyRestFurniture = function(...) return LivingWorldNPC._internal.findNearbyRestFurniture(...) end
local stopNpcRestVisual = function(...) return LivingWorldNPC._internal.stopNpcRestVisual(...) end
local applyNpcStandUp = function(...) return LivingWorldNPC._internal.applyNpcStandUp(...) end

-- BodyPartType order and damage modifiers from PZ B42. The NPC actor is an
-- IsoZombie shell, so it has no native BodyDamage instance. These values keep
-- the persistent NPC health record aligned with BodyDamage.calculateOverallHealth.
local VANILLA_BODY_PARTS = {
    { name = "Mao Esq.", damageModifier = 0.10 },
    { name = "Mao Dir.", damageModifier = 0.10 },
    { name = "Antebraco Esq.", damageModifier = 0.20 },
    { name = "Antebraco Dir.", damageModifier = 0.20 },
    { name = "Braco Esq.", damageModifier = 0.30 },
    { name = "Braco Dir.", damageModifier = 0.30 },
    { name = "Torso", damageModifier = 0.35 },
    { name = "Torso", damageModifier = 0.40 },
    { name = "Cabeca", damageModifier = 0.60 },
    { name = "Pescoco", damageModifier = 0.70 },
    { name = "Virilha", damageModifier = 0.40 },
    { name = "Coxa Esq.", damageModifier = 0.30 },
    { name = "Coxa Dir.", damageModifier = 0.30 },
    { name = "Canela Esq.", damageModifier = 0.20 },
    { name = "Canela Dir.", damageModifier = 0.20 },
    { name = "Pe Esq.", damageModifier = 0.20 },
    { name = "Pe Dir.", damageModifier = 0.20 }
}

local function ensureBodyPartDamage(h)
    if type(h.bodyPartDamage) ~= "table" then h.bodyPartDamage = {} end
    for i = 1, #VANILLA_BODY_PARTS do
        h.bodyPartDamage[i] = math.max(0, math.min(100, tonumber(h.bodyPartDamage[i]) or 0))
    end
    return h.bodyPartDamage
end

local function ensureBodyPartInfection(h)
    local hasInfectionParts = type(h.bodyPartInfected) == "table"
    local hasFakeInfectionParts = type(h.bodyPartFakeInfected) == "table"
    if not hasInfectionParts then h.bodyPartInfected = {} end
    if not hasFakeInfectionParts then h.bodyPartFakeInfected = {} end

    -- Older saves stored Knox infection only as one global flag. Preserve that
    -- state by assigning it to a body part during the one-time migration.
    if not hasInfectionParts and h.knoxInfected == true then
        h.bodyPartInfected[1] = true
    end

    local anyInfected = false
    for i = 1, #VANILLA_BODY_PARTS do
        h.bodyPartInfected[i] = h.bodyPartInfected[i] == true
        h.bodyPartFakeInfected[i] = h.bodyPartFakeInfected[i] == true
        if h.bodyPartInfected[i] then anyInfected = true end
    end
    h.knoxInfected = anyInfected
    return h.bodyPartInfected, h.bodyPartFakeInfected
end

local function randomIntInclusiveMinExclusiveMax(minValue, maxValue)
    if ZombRand then return ZombRand(minValue, maxValue) end
    return math.random(minValue, maxValue - 1)
end

local function getZombieLoreOption(name, fallback)
    local lore = SandboxVars and SandboxVars.ZombieLore or nil
    local rawValue = lore and lore[name] or nil
    if rawValue == true or rawValue == false then return rawValue end
    local value = tonumber(rawValue)
    return value == nil and fallback or value
end

local function hasCharacterTrait(char, traitName)
    if not char or type(char.hasTrait) ~= "function" then return false end
    local traitValue = CharacterTrait and CharacterTrait[traitName] or nil
    local ok, value = pcall(char.hasTrait, char, traitValue or traitName)
    return ok and value == true
end

function LivingWorldNPC._internal.ensureHealthRecord(s)
    if not s then return nil end
    if type(s.health) ~= "table" then
        s.health = {
            hp = 100,
            knoxInfected = false,
            infectionProgress = 0,
            lastAttackKind = "",
            wounds = {},
            bodyPartDamage = {},
            bodyPartInfected = {},
            bodyPartFakeInfected = {}
        }
    end
    if type(s.health.wounds) ~= "table" then
        s.health.wounds = {}
    end
    ensureBodyPartDamage(s.health)
    ensureBodyPartInfection(s.health)
    s.health.hp = math.max(0, math.min(100, tonumber(s.health.hp) or 100))
    s.health.infectionProgress = math.max(0, math.min(100, tonumber(s.health.infectionProgress) or 0))
    return s.health
end

function LivingWorldNPC.isNpcCanBeInfected(survivorId)
    return survivorId ~= nil and LivingSurvivorData.getOrCreateSurvivor(survivorId) ~= nil
end

function LivingWorldNPC.setNpcCanBeInfected(survivorId, enabled)
    if not survivorId then return false end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        -- Compatibility shim for old saves/scripts. NPC infection now follows
        -- the same sandbox rules as player infection and cannot be overridden.
        s.canBeInfected = true
        LivingSurvivorData.syncToSave(s)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, "Infeccao segue as configuracoes do jogo")
    return true
end

LivingWorldNPC.KCAL_PER_10_PERCENT_HP = 250.0

function LivingWorldNPC.isNpcEatToCureEnabled(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return true end
    return s.eatToCure ~= false
end

function LivingWorldNPC.setNpcEatToCureEnabled(survivorId, enabled)
    if not survivorId then return true end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.eatToCure = flag
        LivingSurvivorData.syncToSave(s)
    end
    if not flag then
        local ch = LivingWorldNPC.findExistingCompanion(survivorId)
        if ch then LivingWorldNPC.abortNpcEatToCure(ch, survivorId) end
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "eatToCure: ATIVADO" or "eatToCure: DESATIVADO")
    return flag
end

local function isSafeHealingFood(item)
    if not item then return false, 0 end
    local ok, isFood = pcall(function()
        return type(item.IsFood) == "function" and item:IsFood() == true
    end)
    if not ok or not isFood then return false, 0 end

    local fullType = ""
    local rotten, poison, dangUncooked, burnt, cal, hung = false, false, false, false, 0, 0
    pcall(function()
        if type(item.getFullType) == "function" then fullType = tostring(item:getFullType() or "") end
        if type(item.isRotten) == "function" then rotten = (item:isRotten() == true) end
        if type(item.isPoison) == "function" then poison = (item:isPoison() == true) end
        if type(item.isbDangerousUncooked) == "function" then dangUncooked = (item:isbDangerousUncooked() == true) end
        if type(item.isBurnt) == "function" then burnt = (item:isBurnt() == true) end
        if type(item.getCalories) == "function" then cal = tonumber(item:getCalories()) or 0 end
        if type(item.getHungChange) == "function" then hung = math.abs(tonumber(item:getHungChange()) or 0) end
    end)
    if fullType == "Base.Cigarettes" or rotten or poison or dangUncooked or burnt then
        return false, 0
    end
    if cal <= 0 then
        return false, 0
    end
    return true, cal, hung
end

local function findBestHealingFood(char, neededHealHp)
    if not char or char:isDead() then return nil, 0 end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return nil, 0 end

    local neededKcal = math.max(1, (tonumber(neededHealHp) or 10) * 25.0)
    local bestItem, bestCal, bestScore = nil, 0, 999999
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        local okFood, cal = isSafeHealingFood(it)
        if okFood and cal > 0 then
            local diff = math.abs(cal - neededKcal)
            local score = (cal <= neededKcal + 40) and diff or (diff + 200)
            if score < bestScore then
                bestScore = score
                bestItem = it
                bestCal = cal
            end
        end
    end
    return bestItem, bestCal
end

local function consumeHealingFood(char, survivorId, item, neededHealHp)
    if not char or not item then return 0, 0 end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return 0, 0 end
    local stillInInv = false
    pcall(function()
        if type(inv.contains) == "function" then
            stillInInv = (inv:contains(item) == true)
        end
    end)
    if not stillInInv then return 0, 0 end

    local itemKcal = 0
    pcall(function() itemKcal = math.max(0, tonumber(item:getCalories()) or 0) end)
    if itemKcal <= 0 then return 0, 0 end

    local neededKcal = math.max(1.0, (tonumber(neededHealHp) or 0) * 25.0)
    local consumedKcal = math.min(itemKcal, neededKcal)
    local remainRatio = math.max(0.0, (itemKcal - consumedKcal) / itemKcal)

    if remainRatio <= 0.04 then
        consumedKcal = itemKcal
        pcall(function()
            if type(inv.Remove) == "function" then
                inv:Remove(item)
            elseif type(inv.removeItem) == "function" then
                inv:removeItem(item)
            end
        end)
    else
        pcall(function()
            if type(item.setCalories) == "function" then item:setCalories(itemKcal - consumedKcal) end
            if type(item.getHungChange) == "function" and type(item.setHungChange) == "function" then
                item:setHungChange((tonumber(item:getHungChange()) or 0) * remainRatio)
            end
            if type(item.getThirstChange) == "function" and type(item.setThirstChange) == "function" then
                item:setThirstChange((tonumber(item:getThirstChange()) or 0) * remainRatio)
            end
            if type(item.getCarbohydrates) == "function" and type(item.setCarbohydrates) == "function" then
                item:setCarbohydrates((tonumber(item:getCarbohydrates()) or 0) * remainRatio)
            end
            if type(item.getProteins) == "function" and type(item.setProteins) == "function" then
                item:setProteins((tonumber(item:getProteins()) or 0) * remainRatio)
            end
            if type(item.getLipids) == "function" and type(item.setLipids) == "function" then
                item:setLipids((tonumber(item:getLipids()) or 0) * remainRatio)
            end
            local curW = (type(item.getActualWeight) == "function" and tonumber(item:getActualWeight()))
                or (type(item.getWeight) == "function" and tonumber(item:getWeight()))
                or nil
            if curW and curW > 0 then
                if type(item.setActualWeight) == "function" then item:setActualWeight(math.max(0.01, curW * remainRatio)) end
                if type(item.setWeight) == "function" then item:setWeight(math.max(0.01, curW * remainRatio)) end
                if type(item.setCustomWeight) == "function" then item:setCustomWeight(true) end
            end
        end)
    end

    if survivorId and type(LivingWorldNPC.saveNpcInventory) == "function" then
        LivingWorldNPC.saveNpcInventory(char, survivorId)
    end

    local healPct = (consumedKcal / LivingWorldNPC.KCAL_PER_10_PERCENT_HP) * 10.0
    return consumedKcal, healPct
end

function LivingWorldNPC.abortNpcEatToCure(char, survivorId)
    if not char then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if not md or type(md.livingEatAction) ~= "table" then return end
    md.livingEatAction = nil
    pcall(function()
        if type(char.clearVariable) == "function" then
            char:clearVariable("BumpType")
        end
        if type(char.setVariable) == "function" then
            char:setVariable("BumpDone", true)
            char:setVariable("BumpAnimFinished", true)
            char:setVariable("BumpFall", false)
        end
        if BumpedState ~= nil and type(char.getCurrentState) == "function"
            and char:getCurrentState() == BumpedState.instance() and ZombieIdleState ~= nil then
            char:changeState(ZombieIdleState.instance())
        end
    end)
    if survivorId and type(LivingWorldNPC.equipBestWeaponFromInventory) == "function" then
        LivingWorldNPC.equipBestWeaponFromInventory(char, survivorId, 0, false)
    end
end

function LivingWorldNPC.stepNpcEatToCure(char, survivorId, st, isBusy)
    if not char or char:isDead() or not st then return false end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if not md then return false end

    local eatEnabled = LivingWorldNPC.isNpcEatToCureEnabled(survivorId)
    local now = getNowMs()

    if type(md.livingEatAction) == "table" then
        if isBusy or (not eatEnabled) then
            LivingWorldNPC.abortNpcEatToCure(char, survivorId)
            return false
        end

        local act = md.livingEatAction
        if now < (act.finishMs or 0) then
            if type(LivingWorldNPC.stopMove) == "function" then
                LivingWorldNPC.stopMove(char)
            end
            pcall(function()
                if act.foodItem then
                    if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
                    if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(act.foodItem) end
                end
                if type(char.setVariable) == "function" then
                    char:setVariable("ALifeActor", true)
                    char:setVariable("BumpFall", false)
                    char:setVariable("BumpDone", false)
                    char:setVariable("BumpAnimFinished", false)
                    char:setVariable("BumpType", act.bumpType or "ALifeSnackBite")
                end
                if BumpedState ~= nil and type(char.changeState) == "function"
                    and type(char.getCurrentState) == "function" and char:getCurrentState() ~= BumpedState.instance() then
                    char:changeState(BumpedState.instance())
                end
            end)
            return true
        end

        -- Concluiu animacao de comer: aplica cura (250 kcal = 10% vida)
        local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
        local hr = ensureHealthRecord(s)
        local missingHp = hr and math.max(0, 100 - (tonumber(hr.hp) or 100)) or 0
        local consumedKcal, healPct = consumeHealingFood(char, survivorId, act.foodItem, missingHp)
        md.livingEatAction = nil
        st.eatCooldownUntilMs = now + 1500

        pcall(function()
            if type(char.clearVariable) == "function" then char:clearVariable("BumpType") end
            if type(char.setVariable) == "function" then
                char:setVariable("BumpDone", true)
                char:setVariable("BumpAnimFinished", true)
            end
            if BumpedState ~= nil and type(char.changeState) == "function"
                and type(char.getCurrentState) == "function" and char:getCurrentState() == BumpedState.instance()
                and ZombieIdleState ~= nil then
                char:changeState(ZombieIdleState.instance())
            end
        end)
        if type(LivingWorldNPC.equipBestWeaponFromInventory) == "function" then
            LivingWorldNPC.equipBestWeaponFromInventory(char, survivorId, 0, false)
        end

        if hr and healPct > 0 then
            hr.hp = math.min(100, math.floor((hr.hp + healPct) * 10 + 0.5) / 10)
            LivingSurvivorData.syncToSave(s)
            if type(char.setHealth) == "function" then
                pcall(char.setHealth, char, math.max(0.5, hr.hp / 10.0))
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, string.format("Comendo %s (+%.1f%% vida | %.0f kcal)", tostring(act.foodName or "comida"), healPct, consumedKcal))
            if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                LivingNpcDetailsUI.refreshIfOpen(survivorId)
            end
        end
        return false
    end

    if isBusy or (not eatEnabled) or now < (st.eatCooldownUntilMs or 0) then
        return false
    end

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local hr = ensureHealthRecord(s)
    if not hr or hr.hp >= 99.5 then
        return false
    end

    local missingHp = 100 - hr.hp
    local foodItem = findBestHealingFood(char, missingHp)
    if not foodItem then
        return false
    end

    local foodName = "comida"
    local bumpType = "ALifeSnackBite"
    local eatSound = "Eating"
    pcall(function()
        foodName = (type(foodItem.getDisplayName) == "function" and foodItem:getDisplayName())
            or (type(foodItem.getName) == "function" and foodItem:getName())
            or "comida"
        local customEat = type(foodItem.getCustomEatSound) == "function" and foodItem:getCustomEatSound() or nil
        if customEat and customEat ~= "" then eatSound = customEat end
        local eatType = type(foodItem.getEatType) == "function" and string.lower(tostring(foodItem:getEatType() or "")) or ""
        local customOpt = type(foodItem.getCustomMenuOption) == "function" and string.lower(tostring(foodItem:getCustomMenuOption() or "")) or ""
        if string.find(eatType, "drink", 1, true) or string.find(customOpt, "drink", 1, true) or string.find(customOpt, "beber", 1, true) then
            bumpType = "ALifeBottleSip"
            if eatSound == "Eating" then eatSound = "DrinkingFromBottle" end
        end
    end)

    if type(LivingWorldNPC.stopMove) == "function" then
        LivingWorldNPC.stopMove(char)
    end
    md.livingEatAction = {
        foodItem = foodItem,
        foodName = foodName,
        bumpType = bumpType,
        startMs = now,
        finishMs = now + 2200
    }

    pcall(function()
        if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
        if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(foodItem) end
        if type(char.resetModelNextFrame) == "function" then char:resetModelNextFrame() end
        if type(char.playSound) == "function" and eatSound ~= "" then
            pcall(char.playSound, char, eatSound)
        end
        if type(char.setBumpFall) == "function" then char:setBumpFall(false) end
        if type(char.setBumpDone) == "function" then char:setBumpDone(false) end
        if type(char.setVariable) == "function" then
            char:setVariable("ALifeActor", true)
            char:setVariable("BumpFall", false)
            char:setVariable("BumpDone", false)
            char:setVariable("BumpAnimFinished", false)
            char:setVariable("BumpType", bumpType)
        end
        if type(char.setBumpType) == "function" then char:setBumpType(bumpType) end
        if BumpedState ~= nil and type(char.changeState) == "function" then
            char:changeState(BumpedState.instance())
        end
    end)

    return true
end

function LivingWorldNPC.getNpcLegInjuryState(survivorId)
    local h = LivingWorldNPC.getNpcHealth(survivorId)
    local left, right, severeLeft, severeRight = false, false, false, false
    if h and type(h.wounds) == "table" then
        for _, w in ipairs(h.wounds) do
            if type(w) == "table" and w.part then
                local p = w.part
                local sev = (w.kind == "Fratura" or w.kind == "Ferimento de bala" or w.kind == "Corte profundo" or w.kind == "Mordida")
                if p == "Coxa Esq." or p == "Canela Esq." or p == "Pe Esq." then
                    left = true
                    if sev then severeLeft = true end
                elseif p == "Coxa Dir." or p == "Canela Dir." or p == "Pe Dir." then
                    right = true
                    if sev then severeRight = true end
                end
            end
        end
    end
    return {
        leftLeg = left,
        rightLeg = right,
        limping = (left or right),
        bothLegsSevere = (severeLeft and severeRight)
    }
end

-- Calcula temperatura corporal/ambiente e penalidades semelhantes ao jogador do PZ
function LivingWorldNPC.getNpcTemperatureInfo(survivorId, char)
    local ambient = 20.0
    pcall(function()
        if type(getClimateManager) == "function" then
            local cm = getClimateManager()
            if cm then
                if char and type(cm.getAirTemperatureForCharacter) == "function" then
                    ambient = tonumber(cm:getAirTemperatureForCharacter(char, false)) or ambient
                elseif type(cm.getTemperature) == "function" then
                    ambient = tonumber(cm:getTemperature()) or ambient
                end
            end
        end
    end)

    -- Bonus de isolamento vindo de roupas reais no inventario do NPC
    local insulation = 0.0
    local inv = char and type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if items and type(items.size) == "function" then
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it then
                pcall(function()
                    if type(it.IsClothing) == "function" and it:IsClothing() then
                        local ins = type(it.getInsulation) == "function" and tonumber(it:getInsulation()) or 0.1
                        insulation = insulation + (ins or 0.1) * 4.5
                    end
                end)
            end
        end
    end

    -- Aproxima a temperatura corporal do NPC em torno de 37.0 C com base no ambiente e isolamento
    local effectiveEnv = ambient + insulation
    local delta = 0.0
    if effectiveEnv < 18.0 then
        delta = (effectiveEnv - 18.0) * 0.14
    elseif effectiveEnv > 28.0 then
        delta = (effectiveEnv - 28.0) * 0.14
    end
    local bodyTemp = math.max(30.0, math.min(42.0, 37.0 + delta))
    bodyTemp = math.floor(bodyTemp * 10 + 0.5) / 10
    ambient = math.floor(ambient * 10 + 0.5) / 10

    local status = "Confortavel"
    local penalty = "Nenhuma"
    local hpDrain = false
    local speedPenalty = false
    local tint = { 0.35, 0.90, 0.45 } -- verde confortavel

    if bodyTemp <= 33.0 then
        status = "Hipotermia"
        penalty = "Velocidade reduzida e perda de vida"
        hpDrain = true
        speedPenalty = true
        tint = { 0.25, 0.55, 1.0 }
    elseif bodyTemp <= 34.5 then
        status = "Congelando"
        penalty = "Velocidade reduzida (frio severo)"
        speedPenalty = true
        tint = { 0.35, 0.72, 1.0 }
    elseif bodyTemp < 35.8 then
        status = "Com frio"
        penalty = "Desconforto leve por frio"
        tint = { 0.52, 0.84, 1.0 }
    elseif bodyTemp >= 40.0 then
        status = "Hipertermia"
        penalty = "Velocidade reduzida e perda de vida"
        hpDrain = true
        speedPenalty = true
        tint = { 1.0, 0.22, 0.22 }
    elseif bodyTemp >= 39.0 then
        status = "Superaquecido"
        penalty = "Velocidade reduzida (calor severo)"
        speedPenalty = true
        tint = { 1.0, 0.48, 0.22 }
    elseif bodyTemp > 38.0 then
        status = "Com calor"
        penalty = "Desconforto leve por calor"
        tint = { 1.0, 0.78, 0.26 }
    end

    return {
        ambient = ambient,
        bodyTemp = bodyTemp,
        insulation = math.floor(insulation * 10 + 0.5) / 10,
        status = status,
        penalty = penalty,
        hpDrain = hpDrain,
        speedPenalty = speedPenalty,
        tint = tint
    }
end

function LivingWorldNPC.getNpcHealth(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return ensureHealthRecord(s)
end

-- Limpa sangue, sujeira, furos e danos visuais (incluindo ZedDmg_* / Visceral / Crossed_FaceDamage)
function LivingWorldNPC.clearNpcVisualDamage(char)
    if not char then return end
    pcall(function()
        local visual = (type(char.getHumanVisual) == "function" and char:getHumanVisual())
            or (type(char.getVisual) == "function" and char:getVisual())
        if visual then
            if type(visual.removeBlood) == "function" then visual:removeBlood() end
            if type(visual.removeDirt) == "function" then visual:removeDirt() end
            -- Remove todos os bodyVisuals de dano (Base.ZedDmg_*, Visceral, Crossed_FaceDamage)
            local bv = type(visual.getBodyVisuals) == "function" and visual:getBodyVisuals() or nil
            if bv and type(bv.size) == "function" then
                for i = bv:size() - 1, 0, -1 do
                    local it = bv:get(i)
                    if it then
                        local ft = ""
                        pcall(function()
                            if type(it.getItemType) == "function" then ft = tostring(it:getItemType()) end
                        end)
                        if ft ~= "" and type(visual.removeBodyVisualFromItemType) == "function" then
                            pcall(visual.removeBodyVisualFromItemType, visual, ft)
                        end
                    end
                end
            end
            if type(visual.clear) == "function" and (not bv or bv:size() == 0) then
                -- nao limpa pele/cabelo se ja estiver sem bodyVisuals
            end
            if type(visual.setZombieRotStage) == "function" then visual:setZombieRotStage(0) end
        end

        -- Remove sangue/furos das roupas/itens visuais (se houver)
        local itemVisuals = type(char.getItemVisuals) == "function" and char:getItemVisuals() or nil
        if itemVisuals and type(itemVisuals.size) == "function" then
            for i = 0, itemVisuals:size() - 1 do
                local iv = itemVisuals:get(i)
                if iv then
                    if type(iv.removeBlood) == "function" then iv:removeBlood() end
                    if type(iv.removeDirt) == "function" then iv:removeDirt() end
                    if type(iv.clearHoles) == "function" then iv:clearHoles() end
                    if type(iv.removeHole) == "function" then
                        for bi = 0, 16 do
                            pcall(iv.removeHole, iv, bi)
                        end
                    end
                end
            end
        end

        -- Remove armas cravadas no corpo do IsoZombie (ex.: faca/tesoura nas costas ou ombro)
        if type(char.clearAttachedItems) == "function" then
            pcall(char.clearAttachedItems, char)
        else
            local attached = type(char.getAttachedItems) == "function" and char:getAttachedItems() or nil
            if attached and type(attached.clear) == "function" then
                pcall(attached.clear, attached)
            end
        end

        if type(char.resetBodyPartBlood) == "function" then pcall(char.resetBodyPartBlood, char) end
        if type(char.removeBlood) == "function" then pcall(char.removeBlood, char) end
        if type(char.setHitReaction) == "function" then char:setHitReaction("") end
        if type(char.setZombieWalkType) == "function" then char:setZombieWalkType("ALifeHuman") end
        if type(char.setVariable) == "function" then char:setVariable("isInjured", false) end

        local md = type(char.getModData) == "function" and char:getModData() or nil
        if md then
            md.CrossedLegL = nil
            md.CrossedLegR = nil
            md.VisceralDamage = nil
            md.visceralState = nil
        end

        if type(char.resetModelNextFrame) == "function" then char:resetModelNextFrame() end
        if type(char.resetModel) == "function" then pcall(char.resetModel, char) end
    end)
end

function LivingWorldNPC.getNpcPanic(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return 0.0 end
    s.panic = math.max(0.0, math.min(100.0, tonumber(s.panic) or 0.0))
    return s.panic
end

function LivingWorldNPC.getNpcPanicLabel(panicVal)
    local p = tonumber(panicVal) or 0
    if p >= 80.0 then return "Panico Extremo" end
    if p >= 65.0 then return "Panico Forte" end
    if p >= 30.0 then return "Panico" end
    if p >= 6.0 then return "Nervoso" end
    return "Calmo"
end

function LivingWorldNPC.setNpcPanic(survivorId, val, skipUi)
    if not survivorId then return 0.0 end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return 0.0 end
    local prevFloor = math.floor((tonumber(s.panic) or 0) + 0.5)
    local nextVal = math.max(0.0, math.min(100.0, tonumber(val) or 0.0))
    s.panic = nextVal
    local nextFloor = math.floor(nextVal + 0.5)
    if nextFloor ~= prevFloor then
        LivingSurvivorData.syncToSave(s)
        if not skipUi and LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshPanicIfOpen) == "function" then
            LivingNpcDetailsUI.refreshPanicIfOpen(survivorId)
        end
    end
    return nextVal
end

function LivingWorldNPC.addNpcPanic(survivorId, delta, skipUi)
    if not survivorId then return 0.0 end
    local cur = LivingWorldNPC.getNpcPanic(survivorId)
    return LivingWorldNPC.setNpcPanic(survivorId, cur + (tonumber(delta) or 0), skipUi)
end

-- Espelha BodyDamage.UpdatePanicState do PZ Build 42:
--   aumento por novos zumbis visiveis (~7.0 por zumbi novo no campo visual, 3.5 dentro de veiculo)
--   pressao continua se houver varios zumbis muito proximos perseguindo
--   reducao gradual (~1.8/s em repouso, mais rapida descansando/fumando)
function LivingWorldNPC.updateNpcPanicState(char, survivorId, st, isSmoking, isResting)
    if not char or char:isDead() or not survivorId then return 0.0 end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return 0.0 end

    local nowMs = getNowMs()
    local prevMs = (st and st._panicLastMs) or nowMs
    local dtSec = math.max(0.02, math.min(0.5, (nowMs - prevMs) / 1000.0))
    if st then st._panicLastMs = nowMs end

    local panic = math.max(0.0, math.min(100.0, tonumber(s.panic) or 0.0))
    local visibleZombies = 0
    local closeChasers = 0

    local cell = type(getCell) == "function" and getCell() or nil
    local zList = cell and cell.getZombieList and cell:getZombieList() or nil
    if zList then
        local cX, cY, cZ = char:getX(), char:getY(), char:getZ()
        local isShellFn = LivingWorldNPC.isLivingSurvivorShell
        for i = 0, zList:size() - 1 do
            local z = zList:get(i)
            if z and z ~= char and not z:isDead() and not (isShellFn and isShellFn(z)) then
                local dz = math.abs((z:getZ() or 0) - cZ)
                if dz < 1.2 then
                    local dx = (z:getX() or 0) - cX
                    local dy = (z:getY() or 0) - cY
                    local distSq = dx * dx + dy * dy
                    if distSq <= 256.0 then -- 16 tiles
                        local canSee = (distSq <= 25.0)
                        if not canSee and type(char.CanSee) == "function" then
                            local okSee, resSee = pcall(char.CanSee, char, z)
                            if okSee then canSee = (resSee == true) end
                        elseif not canSee and distSq <= 144.0 then
                            canSee = (LivingWorldNPC.hasLineOfSight and LivingWorldNPC.hasLineOfSight(char, z)) or false
                        end
                        if canSee then
                            visibleZombies = visibleZombies + 1
                            if distSq <= 25.0 then -- 5 tiles
                                closeChasers = closeChasers + 1
                            end
                        end
                    end
                end
            end
        end
    end

    local prevVisible = (st and st._panicLastVisible) or 0
    if st then st._panicLastVisible = visibleZombies end

    local inVehicle = false
    pcall(function()
        if type(char.getVehicle) == "function" and char:getVehicle() ~= nil then
            inVehicle = true
        end
    end)

    if visibleZombies > prevVisible then
        local diff = visibleZombies - prevVisible
        local incPerZombie = inVehicle and 3.5 or 7.0
        panic = panic + (diff * incPerZombie)
    end

    if closeChasers >= 2 and not inVehicle then
        panic = panic + ((closeChasers - 1) * 1.6 * dtSec)
    elseif closeChasers == 0 then
        local decay = 1.8 -- ~0.06 * 30 FPS
        if visibleZombies > 0 then
            decay = 0.65
        elseif isResting then
            decay = 3.2
        end
        if isSmoking then
            decay = decay + 7.5
        end
        panic = panic - (decay * dtSec)
    elseif isSmoking then
        panic = panic - (5.0 * dtSec)
    end

    panic = math.max(0.0, math.min(100.0, panic))
    return LivingWorldNPC.setNpcPanic(survivorId, panic, false)
end

function LivingWorldNPC.healNpc(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return nil end
    s.health = {
        hp = 100,
        knoxInfected = false,
        infectionProgress = 0,
        lastAttackKind = "",
        wounds = {},
        bodyPartDamage = {},
        bodyPartInfected = {},
        bodyPartFakeInfected = {}
    }
    s.panic = 0.0
    LivingSurvivorData.syncToSave(s)
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and not ch:isDead() then
        LivingWorldNPC.clearNpcVisualDamage(ch)
        if type(ch.setHealth) == "function" then pcall(ch.setHealth, ch, 10.0) end
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, "Saude restaurada (100%)")
    return s.health
end

local RANDOM_WOUND_POOL = {
    { kind = "Arranhao",          minHpDmg = 5,  maxHpDmg = 10, partDmg = 16, canInfect = false, infectionChance = 0,   weight = 18 },
    { kind = "Hematoma",          minHpDmg = 7,  maxHpDmg = 14, partDmg = 22, canInfect = false, infectionChance = 0,   weight = 16 },
    { kind = "Corte",             minHpDmg = 9,  maxHpDmg = 16, partDmg = 26, canInfect = false, infectionChance = 0,   weight = 16 },
    { kind = "Laceracao",         minHpDmg = 13, maxHpDmg = 22, partDmg = 34, canInfect = false, infectionChance = 0,   weight = 14 },
    { kind = "Perfuracao",        minHpDmg = 15, maxHpDmg = 24, partDmg = 38, canInfect = false, infectionChance = 0,   weight = 10 },
    { kind = "Corte profundo",    minHpDmg = 18, maxHpDmg = 28, partDmg = 46, canInfect = false, infectionChance = 0,   weight = 9 },
    { kind = "Fratura",           minHpDmg = 20, maxHpDmg = 30, partDmg = 54, canInfect = false, infectionChance = 0,   weight = 8 },
    { kind = "Ferimento de bala", minHpDmg = 24, maxHpDmg = 36, partDmg = 64, canInfect = false, infectionChance = 0,   weight = 5 },
    { kind = "Mordida",           minHpDmg = 18, maxHpDmg = 28, partDmg = 48, canInfect = true,  infectionChance = 100, weight = 4 }
}

local function chooseRandomWoundProfile()
    local totalWeight = 0
    for _, entry in ipairs(RANDOM_WOUND_POOL) do
        totalWeight = totalWeight + (tonumber(entry.weight) or 1)
    end
    local roll = randomIntInclusiveMinExclusiveMax(0, math.max(1, totalWeight))
    local acc = 0
    for _, entry in ipairs(RANDOM_WOUND_POOL) do
        acc = acc + (tonumber(entry.weight) or 1)
        if roll < acc then
            return entry
        end
    end
    return RANDOM_WOUND_POOL[1]
end

local function getNpcAttackSide(char, attacker)
    if char and attacker and type(char.testDotSide) == "function" then
        local ok, side = pcall(char.testDotSide, char, attacker)
        if ok and type(side) == "string" then return side end
    end
    return "FRONT"
end

local function getNpcAttackerCount(char, fallbackCount, includeCrawlers, minimumOne)
    local minCount = minimumOne == false and 0 or 1
    local count = math.max(minCount, math.floor(tonumber(fallbackCount) or minCount))
    if char and type(char.getSurroundingAttackingZombies) == "function" then
        local ok, nativeCount = pcall(char.getSurroundingAttackingZombies, char, includeCrawlers == true)
        if ok and tonumber(nativeCount) then
            return math.max(count, minCount, math.floor(tonumber(nativeCount)))
        end
    end
    return count
end

local function getVanillaAttackParameters(char, attacker, fallbackAttackerCount)
    local baseChance = 15
    if char and type(char.getMeleeCombatMod) == "function" then
        local ok, value = pcall(char.getMeleeCombatMod, char)
        if ok then baseChance = baseChance + (tonumber(value) or 0) end
    end

    local baseBiteChance = 85
    local baseLacerationChance = 65
    local side = getNpcAttackSide(char, attacker)
    local isBehind = side == "BEHIND"
    local isLeftOrRight = side == "LEFT" or side == "RIGHT"
    local zombiesAttacking = getNpcAttackerCount(char, fallbackAttackerCount, false)
    baseChance = baseChance - (zombiesAttacking - 1) * 10
    baseBiteChance = baseBiteChance - (zombiesAttacking - 1) * 30
    baseLacerationChance = baseLacerationChance - (zombiesAttacking - 1) * 15

    if hasCharacterTrait(char, "THICK_SKINNED") then
        baseChance = math.modf(baseChance * 1.3)
    end
    if hasCharacterTrait(char, "THIN_SKINNED") then
        baseChance = math.modf(baseChance / 1.3)
    end

    local strength = getZombieLoreOption("Strength", 2)
    local neededZedToDragDown = strength == 1 and 2 or (strength == 3 and 6 or 3)
    local includeCrawlers = getZombieLoreOption("ZombiesCrawlersDragDown", false) == true
    local dragDownZeds = getNpcAttackerCount(char, fallbackAttackerCount, includeCrawlers, false)
    local draggedDown = false
    local currentHitReaction = ""
    local isGodMode = false
    local isSitting = false
    pcall(function()
        if type(char.getHitReaction) == "function" then currentHitReaction = tostring(char:getHitReaction() or "") end
        if type(char.isGodMod) == "function" then isGodMode = char:isGodMod() == true end
        if type(char.isSitOnGround) == "function" then isSitting = char:isSitOnGround() == true end
    end)
    local dragDownEnabled = getZombieLoreOption("ZombiesDragDown", true) == true
    if currentHitReaction ~= "EndDeath" then
        if not isGodMode and dragDownZeds >= neededZedToDragDown and dragDownEnabled and not isSitting then
            baseBiteChance = 0
            baseLacerationChance = 0
            baseChance = 0
            draggedDown = true
            pcall(function()
                if type(char.setHitReaction) == "function" then char:setHitReaction("EndDeath") end
                if type(char.setDeathDragDown) == "function" then char:setDeathDragDown(true) end
            end)
        else
            pcall(function()
                if type(char.setHitReaction) == "function" then char:setHitReaction("Bite") end
            end)
        end
    end

    local rearVulnerability = tonumber(SandboxVars and SandboxVars.RearVulnerability) or 3
    if isBehind then
        baseChance = baseChance - 15
        baseBiteChance = baseBiteChance - 25
        baseLacerationChance = baseLacerationChance - 35
        if rearVulnerability == 1 then
            baseChance = baseChance + 15
            baseBiteChance = baseBiteChance + 25
            baseLacerationChance = baseLacerationChance + 35
        elseif rearVulnerability == 2 then
            baseChance = baseChance + 7
            baseBiteChance = baseBiteChance + 17
            baseLacerationChance = baseLacerationChance + 23
        end
        if zombiesAttacking > 2 then
            baseBiteChance = baseBiteChance - 15
            baseLacerationChance = baseLacerationChance - 15
        end
    end
    if isLeftOrRight then
        baseChance = baseChance - 30
        baseBiteChance = baseBiteChance - 7
        baseLacerationChance = baseLacerationChance - 27
        if rearVulnerability == 1 then
            baseChance = baseChance + 30
            baseBiteChance = baseBiteChance + 7
            baseLacerationChance = baseLacerationChance + 27
        elseif rearVulnerability == 2 then
            baseChance = baseChance + 15
            baseBiteChance = baseBiteChance + 4
            baseLacerationChance = baseLacerationChance + 15
        end
    end

    local inactive = false
    pcall(function() inactive = attacker and attacker.inactive == true end)
    if inactive then
        baseChance = baseChance + 20
        baseBiteChance = baseBiteChance + 20
        baseLacerationChance = baseLacerationChance + 20
    end

    return {
        baseChance = baseChance,
        baseBiteChance = baseBiteChance,
        baseLacerationChance = baseLacerationChance,
        zombiesAttacking = zombiesAttacking,
        isBehind = isBehind,
        isLeftOrRight = isLeftOrRight,
        draggedDown = draggedDown
    }
end

local function chooseVanillaBodyPart(attacker, attackParams)
    local crawling = false
    pcall(function()
        if attacker and type(attacker.isCrawling) == "function" then crawling = attacker:isCrawling() == true end
    end)
    if crawling then
        if randomIntInclusiveMinExclusiveMax(0, 2) ~= 0 then
            return nil, true
        end
        if randomIntInclusiveMinExclusiveMax(0, 10) == 0 then
            return randomIntInclusiveMinExclusiveMax(10, #VANILLA_BODY_PARTS), false
        end
        return randomIntInclusiveMinExclusiveMax(11, #VANILLA_BODY_PARTS), false
    end

    local partIndex
    if randomIntInclusiveMinExclusiveMax(0, 10) == 0 then
        partIndex = randomIntInclusiveMinExclusiveMax(0, 11)
    else
        partIndex = randomIntInclusiveMinExclusiveMax(0, 10)
    end
    local chanceToGetNeck = 10 * attackParams.zombiesAttacking
    if attackParams.isBehind then chanceToGetNeck = chanceToGetNeck + 5 end
    if attackParams.isLeftOrRight then chanceToGetNeck = chanceToGetNeck + 2 end
    if attackParams.isBehind and randomIntInclusiveMinExclusiveMax(0, 100) < chanceToGetNeck then
        partIndex = 9
    end

    if partIndex == 8 or partIndex == 9 then
        local percent = attackParams.isBehind and 90 or (attackParams.isLeftOrRight and 80 or 70)
        if randomIntInclusiveMinExclusiveMax(0, 100) > percent then
            repeat
                partIndex = randomIntInclusiveMinExclusiveMax(0, 8)
            until partIndex ~= 8 and partIndex ~= 9 and partIndex ~= 10
        end
    end
    return partIndex, false
end

local function getVanillaAttackWoundKind(attacker, attackParams)
    local isScratch = true
    local isLaceration = false
    if randomIntInclusiveMinExclusiveMax(0, 100) > attackParams.baseLacerationChance then
        isScratch = false
        isLaceration = true
    end
    local biteRoll = randomIntInclusiveMinExclusiveMax(0, 100)
    local cantBite = false
    pcall(function()
        if attacker and type(attacker.cantBite) == "function" then cantBite = attacker:cantBite() == true end
    end)
    if biteRoll > attackParams.baseBiteChance and not cantBite then
        isScratch = false
        isLaceration = false
        return "Mordida", 100
    end
    if isScratch then return "Arranhao", 7 end
    if isLaceration then return "Laceracao", 25 end
    return "Arranhao", 7
end

local function applyVanillaInfectionChance(h, partIndex, kind, chance, canInfect)
    local transmission = getZombieLoreOption("Transmission", 1)
    local mortality = getZombieLoreOption("Mortality", 5)
    local bodyPartInfected, bodyPartFakeInfected = ensureBodyPartInfection(h)
    local bodyPartSlot = partIndex + 1
    local wasInfected = bodyPartInfected[bodyPartSlot] == true
    local wasFakeInfected = bodyPartFakeInfected[bodyPartSlot] == true
    local isInfected = wasInfected
    local isFakeInfected = wasFakeInfected
    local fakeInfection = false
    if kind == "Mordida" then
        if canInfect and transmission ~= 4 then
            isInfected = true
            isFakeInfected = false
        end
    else
        local infectionRoll = randomIntInclusiveMinExclusiveMax(0, 100)
        if canInfect and infectionRoll < chance then isInfected = true end
        if transmission == 2 or transmission == 4 then
            isInfected = false
            isFakeInfected = false
        end
    end

    if isInfected and mortality == 7 then
        isInfected = false
        isFakeInfected = true
        fakeInfection = true
    end
    bodyPartInfected[bodyPartSlot] = isInfected
    bodyPartFakeInfected[bodyPartSlot] = isFakeInfected
    local anyInfected = false
    for i = 1, #VANILLA_BODY_PARTS do
        if bodyPartInfected[i] == true then
            anyInfected = true
            break
        end
    end
    h.knoxInfected = anyInfected
    local causedInfection = isInfected and not wasInfected
    if causedInfection then
        h.infectionProgress = math.max(tonumber(h.infectionProgress) or 0, 1)
    end
    return causedInfection, fakeInfection
end

local function recordWoundOnHealth(h, partIndex, kind, infectionChance, canInfect, partDamageAmount, overrideHpDamage)
    local part = VANILLA_BODY_PARTS[partIndex + 1] or VANILLA_BODY_PARTS[7]
    local bodyPartDamage = ensureBodyPartDamage(h)
    local currentPartDamage = tonumber(bodyPartDamage[partIndex + 1]) or 0
    local appliedDamage = math.min(tonumber(partDamageAmount) or 0, math.max(0, 100 - currentPartDamage))
    bodyPartDamage[partIndex + 1] = currentPartDamage + appliedDamage
    local overallDamage = overrideHpDamage ~= nil
        and math.max(0, tonumber(overrideHpDamage) or 0)
        or math.max(1.0, appliedDamage * part.damageModifier)
    h.hp = math.max(0, (tonumber(h.hp) or 100) - overallDamage)

    local causedInfection, fakeInfection = applyVanillaInfectionChance(h, partIndex, kind, infectionChance, canInfect)
    h.lastAttackKind = kind .. " (" .. part.name .. ")"
    table.insert(h.wounds, 1, {
        part = part.name,
        kind = kind,
        chance = infectionChance,
        causedInfection = causedInfection,
        fakeInfection = fakeInfection,
        dmg = appliedDamage,
        bodyPartIndex = partIndex
    })
    while #h.wounds > 12 do table.remove(h.wounds) end
    return {
        applied = true,
        kind = kind,
        part = part.name,
        chance = infectionChance,
        causedInfection = causedInfection
    }
end

-- Port of B42 BodyDamage.AddRandomDamageFromZombie for the NPC's IsoZombie shell.
-- The game gives IsoZombie no BodyDamage instance, so this keeps the exact attack
-- rolls, location selection, sandbox modifiers, clothing defense, and body-part
-- damage scaling in the persisted NPC health model.
local function applyVanillaZombieAttackWound(char, attacker, h, canInfect, fallbackAttackerCount)
    local attackParams = getVanillaAttackParameters(char, attacker, fallbackAttackerCount)
    local partIndex, crawlerMiss = chooseVanillaBodyPart(attacker, attackParams)
    if crawlerMiss then return { applied = false, draggedDown = attackParams.draggedDown } end

    local damage = (randomIntInclusiveMinExclusiveMax(0, 1000) / 1000.0)
        * (randomIntInclusiveMinExclusiveMax(10, 20))
    local hitRoll = randomIntInclusiveMinExclusiveMax(0, 100)
    if hitRoll <= attackParams.baseChance then
        return { applied = false, draggedDown = attackParams.draggedDown }
    end

    local kind, infectionChance = getVanillaAttackWoundKind(attacker, attackParams)
    local bite = kind == "Mordida"
    local defense = 0
    pcall(function()
        if type(char.getBodyPartClothingDefense) == "function" then
            defense = math.max(0, math.min(100, tonumber(char:getBodyPartClothingDefense(partIndex, bite, false)) or 0))
        end
    end)
    if randomIntInclusiveMinExclusiveMax(0, 100) < defense then
        return { applied = false, blocked = true, draggedDown = attackParams.draggedDown }
    end

    local result = recordWoundOnHealth(h, partIndex, kind, infectionChance, canInfect, damage, nil)
    result.draggedDown = attackParams.draggedDown
    return result
end

local painSuffix = {
    Arranhao = "Scratch", Laceracao = "Lacerate", Mordida = "Bite"
}

function LivingWorldNPC.playNpcPainReaction(char, kind)
    if not char then return end
    local md = char:getModData()
    local now = getNowMs()
    if now < (tonumber(md.livingNextPainSoundMs) or 0) then return end
    local prefix = char:isFemale() and "VoiceFemale" or "VoiceMale"
    local sound = prefix .. "PainFrom" .. (painSuffix[kind] or "HitBlunt")
    local x, y, z = char:getX(), char:getY(), char:getZ()
    -- Emissor independente do vocalEvent de zumbi, inclusive em golpes fatais.
    local ok, id = pcall(function()
        return getWorld():getFreeEmitter(x, y, z):playSound(sound)
    end)
    if not ok or (tonumber(id) or 0) <= 0 then
        ok, id = pcall(function() return char:getEmitter():playVocals(sound) end)
    end
    if ok and (tonumber(id) or 0) > 0 then
        md.livingNextPainSoundMs = now + 1200
    else
        print("[LivingNPC] Falha no audio " .. sound .. " / " .. tostring(id))
    end
    if addSound then pcall(addSound, nil, math.floor(x), math.floor(y), math.floor(z), 10, 8) end
end

function LivingWorldNPC.simulateZombieAttackOnNpc(char, survivorId, attacker, attackerCount)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s or not char or not attacker then return false end
    if type(LivingWorldNPC.isNpcImmune) == "function" and LivingWorldNPC.isNpcImmune(survivorId) then
        LivingWorldNPC.clearNpcVisualDamage(char)
        return true
    end
    local h = ensureHealthRecord(s)
    local immortal = LivingWorldNPC.isNpcImmortal(survivorId)
    local canInfect = true
    local result = applyVanillaZombieAttackWound(char, attacker, h, canInfect, attackerCount)
    if not result then return false end
    if immortal then h.hp = math.max(10, h.hp) end
    if result.applied then LivingWorldNPC.playNpcPainReaction(char, result.kind) end

    LivingSurvivorData.syncToSave(s)
    if type(LivingWorldNPC.applyNpcZombieAttackReaction) == "function" then
        LivingWorldNPC.applyNpcZombieAttackReaction(char, attacker, result.kind, result.draggedDown)
    end
    if (not immortal) and h.hp <= 0 then
        LivingWorldNPC.killNpc(survivorId, char)
        return true
    end
    if type(char.setHealth) == "function" then
        pcall(char.setHealth, char, math.max(0.5, h.hp / 10.0))
    end

    if result.applied then
        if result.causedInfection then
            LivingWorldNPC.sayNpcOverhead(survivorId, result.kind .. " em " .. result.part .. "! INFECTADO!")
        else
            LivingWorldNPC.sayNpcOverhead(survivorId, result.kind .. " em " .. result.part .. " (Vida: " .. tostring(math.floor(h.hp)) .. "%)")
        end
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end

function LivingWorldNPC.inflictRandomWoundOnNpc(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s or s.isDead == true then return nil end

    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and type(ch.isDead) == "function" and ch:isDead() then
        return nil
    end

    local h = ensureHealthRecord(s)
    if not h then return nil end

    local partIndex = randomIntInclusiveMinExclusiveMax(0, #VANILLA_BODY_PARTS)
    local part = VANILLA_BODY_PARTS[partIndex + 1] or VANILLA_BODY_PARTS[7]
    local profile = chooseRandomWoundProfile()
    local baseHpDmg = randomIntInclusiveMinExclusiveMax(profile.minHpDmg, profile.maxHpDmg + 1)
    local partScale = 0.75 + ((tonumber(part.damageModifier) or 0.3) * 0.75)
    local hpDamage = math.max(1, math.floor(baseHpDmg * partScale + 0.5))

    local result = recordWoundOnHealth(
        h,
        partIndex,
        profile.kind,
        profile.infectionChance,
        profile.canInfect,
        profile.partDmg,
        hpDamage
    )

    local immortal = type(LivingWorldNPC.isNpcImmortal) == "function" and LivingWorldNPC.isNpcImmortal(survivorId)
    if immortal then
        h.hp = math.max(10, h.hp)
    end

    if type(LivingWorldNPC.addNpcPanic) == "function" then
        LivingWorldNPC.addNpcPanic(survivorId, 8, true)
    end
    if ch and not ch:isDead() then
        LivingWorldNPC.playNpcPainReaction(ch, result.kind)
    end

    LivingSurvivorData.syncToSave(s)
    if (not immortal) and h.hp <= 0 then
        if type(LivingWorldNPC.killNpc) == "function" then
            LivingWorldNPC.killNpc(survivorId, ch)
        end
        result.killed = true
        result.hp = 0
        return result
    end

    if result.causedInfection then
        LivingWorldNPC.sayNpcOverhead(survivorId, result.kind .. " em " .. result.part .. "! INFECTADO!")
    else
        LivingWorldNPC.sayNpcOverhead(survivorId, result.kind .. " em " .. result.part .. " (Vida: " .. tostring(math.floor(h.hp)) .. "%)")
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    result.hp = h.hp
    return result
end


return LivingWorldNPC
