--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/shared/LivingSurvivorData.lua
    Descricao: Estado em memoria e persistencia no ModData dos NPCs do roster do Bridge.
--]]

require "LivingRoster"
require "LivingRelationshipEnums"

LivingSurvivorData = LivingSurvivorData or {}
LivingSurvivorData.MODDATA_KEY = "LivingSurvivorsAI_Fork_v3"
LivingSurvivorData.Survivors = {}
LivingSurvivorData._localEditTs = LivingSurvivorData._localEditTs or {}

local function nowMsLocal()
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return (os.time and os.time() or 0) * 1000
end

local MACRONUTRIENTS = { "carbohydrates", "proteins", "lipids" }

function LivingSurvivorData.normalizeNutritionBalances(nutrition)
    nutrition.dailyCalorieIntake = math.max(0, tonumber(nutrition.dailyCalorieIntake)
        or tonumber(nutrition.calories) or 0)
    nutrition.calories = math.max(-2200, math.min(3700, tonumber(nutrition.calories) or 0))
    for _, key in ipairs(MACRONUTRIENTS) do
        nutrition[key] = math.max(-500, math.min(1000, tonumber(nutrition[key]) or 0))
    end
end

local function copyNutritionRecord(nutrition)
    if type(nutrition) ~= "table" then return nil end
    local copy = {
        weight = math.max(35, math.min(250, tonumber(nutrition.weight) or 80)),
        calories = nutrition.calories,
        dailyCalorieIntake = nutrition.dailyCalorieIntake,
        carbohydrates = nutrition.carbohydrates,
        proteins = nutrition.proteins,
        lipids = nutrition.lipids,
        gameDay = math.max(0, math.floor(tonumber(nutrition.gameDay) or 0)),
        lastWorldAgeHours = tonumber(nutrition.lastWorldAgeHours),
        trend = tostring(nutrition.trend or "Estavel"),
        weightBand = tostring(nutrition.weightBand or "healthy"),
        traitBand = tostring(nutrition.traitBand or ""),
    }
    LivingSurvivorData.normalizeNutritionBalances(copy)
    if type(nutrition.baseWeightTraits) == "table" then
        copy.baseWeightTraits = {}
        for _, key in ipairs({ "UNDERWEIGHT", "VERY_UNDERWEIGHT", "EMACIATED", "OVERWEIGHT", "OBESE" }) do
            if nutrition.baseWeightTraits[key] ~= nil then
                copy.baseWeightTraits[key] = nutrition.baseWeightTraits[key] == true
            end
        end
    end
    return copy
end

function LivingSurvivorData.markLocalStatusEdit(survivorId)
    if not survivorId then return end
    LivingSurvivorData._localEditTs[survivorId] = nowMsLocal()
end

function LivingSurvivorData.hasRecentLocalEdit(survivorId, windowMs)
    if not survivorId then return false end
    local ts = tonumber(LivingSurvivorData._localEditTs[survivorId])
    if not ts then return false end
    return (nowMsLocal() - ts) <= (tonumber(windowMs) or 2500)
end

function LivingSurvivorData.refreshEnumLabels(survivor, clearWhenMissing)
    if type(survivor) ~= "table" then return end
    local age = tonumber(survivor.age) or 30
    survivor.trustScore = LivingRoster.normalizeScore(survivor.trustScore, 0.5)
    survivor.friendshipScore = LivingRoster.normalizeScore(survivor.friendshipScore, 0.5)
    survivor.romanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(survivor.romanceScore, 0.0)

    if LivingRelationshipEnums and LivingRelationshipEnums.isReady() then
        local tInfo = LivingRelationshipEnums.resolve("trust", survivor.trustScore, age)
        local fInfo = LivingRelationshipEnums.resolve("friendship", survivor.friendshipScore, age)
        survivor.trustLabel = (tInfo and tInfo.label) or ""
        survivor.trustEnum = (tInfo and tInfo.enumName) or ""
        survivor.friendshipLabel = (fInfo and fInfo.label) or ""
        survivor.friendshipEnum = (fInfo and fInfo.enumName) or ""
        if age < 18 then
            survivor.romanceLabel = ""
            survivor.romanceEnum = ""
        else
            local rInfo = LivingRelationshipEnums.resolve("romance", survivor.romanceScore, age)
            survivor.romanceLabel = (rInfo and rInfo.label) or ""
            survivor.romanceEnum = (rInfo and rInfo.enumName) or ""
        end
        return
    end

    if age < 18 then
        survivor.romanceLabel = ""
        survivor.romanceEnum = ""
    end
    if clearWhenMissing == true then
        survivor.trustLabel = ""
        survivor.friendshipLabel = ""
        survivor.romanceLabel = ""
    end
end

function LivingSurvivorData.refreshAllLoadedLabels()
    if type(LivingSurvivorData.Survivors) ~= "table" then return end
    for _, cur in pairs(LivingSurvivorData.Survivors) do
        if type(cur) == "table" then
            LivingSurvivorData.refreshEnumLabels(cur, false)
            LivingSurvivorData.syncToSave(cur)
        end
    end
end

function LivingSurvivorData.getSaveRoot()
    if not ModData or type(ModData.getOrCreate) ~= "function" then
        return { npcs = {} }
    end
    local root = ModData.getOrCreate(LivingSurvivorData.MODDATA_KEY)
    if type(root.npcs) ~= "table" then
        root.npcs = {}
    end
    return root
end

LivingSurvivorData.DEFAULT_SKILLS = {
    -- Agricultura
    ["Abate"] = 0,
    ["Agricultura"] = 0,
    ["Cuidados com Animais"] = 0,
    -- Combate - Armas de Fogo
    ["Pontaria"] = 0,
    ["Recarga"] = 0,
    -- Combate - Corpo a Corpo
    ["Contundentes Curtos"] = 0,
    ["Contundentes Longos"] = 0,
    ["Lancas"] = 0,
    ["Laminas Curtas"] = 0,
    ["Laminas Longas"] = 0,
    ["Machados"] = 0,
    ["Manutencao"] = 0,
    -- Fabricacao
    ["Alvenaria"] = 0,
    ["Carpintaria"] = 0,
    ["Ceramica"] = 0,
    ["Costura"] = 0,
    ["Culinaria"] = 0,
    ["Eletrica"] = 0,
    ["Entalhamento"] = 0,
    ["Ferraria"] = 0,
    ["Lascamento"] = 0,
    ["Mecanica"] = 0,
    ["Soldagem"] = 0,
    ["Vidraria"] = 0,
    -- Fisica
    ["Agilidade"] = 0,
    ["Aptidao Fisica"] = 5,
    ["Corrida"] = 0,
    ["Discricao"] = 0,
    ["Forca"] = 5,
    ["Furtividade"] = 0,
    -- Sobrevivencia
    ["Armadilhas"] = 0,
    ["Coleta"] = 0,
    ["Pesca"] = 0,
    ["Primeiros Socorros"] = 0,
    ["Rastreamento"] = 0
}

LivingSurvivorData.SKILL_XP_THRESHOLDS = {
    [0] = 0,
    [1] = 10,
    [2] = 30,
    [3] = 60,
    [4] = 100,
    [5] = 175,
    [6] = 240,
    [7] = 300,
    [8] = 575,
    [9] = 900,
    [10] = 1300
}

local SKILL_KEY_ALIASES = {
    Butchering = "Abate",
    Farming = "Agricultura",
    Husbandry = "Cuidados com Animais",
    Aiming = "Pontaria",
    Reloading = "Recarga",
    SmallBlunt = "Contundentes Curtos",
    Blunt = "Contundentes Longos",
    Spear = "Lancas",
    SmallBlade = "Laminas Curtas",
    LongBlade = "Laminas Longas",
    Axe = "Machados",
    Maintenance = "Manutencao",
    Masonry = "Alvenaria",
    Woodwork = "Carpintaria",
    Carpentry = "Carpintaria",
    Pottery = "Ceramica",
    Tailoring = "Costura",
    Cooking = "Culinaria",
    Electricity = "Eletrica",
    Electrical = "Eletrica",
    Carving = "Entalhamento",
    Blacksmith = "Ferraria",
    FlintKnapping = "Lascamento",
    Mechanics = "Mecanica",
    MetalWelding = "Soldagem",
    Glassmaking = "Vidraria",
    Nimble = "Agilidade",
    Fitness = "Aptidao Fisica",
    Sprinting = "Corrida",
    Lightfoot = "Discricao",
    Strength = "Forca",
    Sneak = "Furtividade",
    Trapping = "Armadilhas",
    PlantScavenging = "Coleta",
    Foraging = "Coleta",
    Fishing = "Pesca",
    Doctor = "Primeiros Socorros",
    Tracking = "Rastreamento"
}

local function mergeSkillTable(target, source)
    if type(source) ~= "table" then return end
    for k, rawVal in pairs(source) do
        local num = tonumber(rawVal)
        if num ~= nil then
            local canonical = LivingSurvivorData.DEFAULT_SKILLS[k] ~= nil and k or SKILL_KEY_ALIASES[k]
            if canonical and LivingSurvivorData.DEFAULT_SKILLS[canonical] ~= nil then
                target[canonical] = math.max(0, math.min(10, math.floor(num)))
            end
        end
    end
end

local function copyDefaultSkills(savedSkills, rosterSkills)
    local out = {}
    for k, defaultVal in pairs(LivingSurvivorData.DEFAULT_SKILLS) do
        out[k] = defaultVal
    end
    mergeSkillTable(out, rosterSkills)
    mergeSkillTable(out, savedSkills)
    return out
end

function LivingSurvivorData.expandStartingInventory(startingInv)
    if type(startingInv) ~= "table" or #startingInv == 0 then return nil end
    local out = {}
    for _, spec in ipairs(startingInv) do
        if type(spec) == "table" and type(spec.fullType) == "string" and spec.fullType ~= "" then
            local qty = math.max(1, math.min(999, math.floor(tonumber(spec.quantity) or 1)))
            for _i = 1, qty do
                local itemRec = {
                    fullType = tostring(spec.fullType)
                }
                if spec.condition ~= nil and tonumber(spec.condition) ~= nil then
                    itemRec.condition = tonumber(spec.condition)
                end
                if spec.equipped ~= nil then
                    itemRec.equipped = (spec.equipped == true)
                end
                if type(spec.slot) == "string" and spec.slot ~= "" then
                    itemRec.slot = spec.slot
                end
                if type(spec.tint) == "table" then
                    local tr = tonumber(spec.tint.r) or tonumber(spec.tint[1])
                    local tg = tonumber(spec.tint.g) or tonumber(spec.tint[2])
                    local tb = tonumber(spec.tint.b) or tonumber(spec.tint[3])
                    if tr ~= nil and tg ~= nil and tb ~= nil then
                        itemRec.tint = { r = tr, g = tg, b = tb }
                    end
                end
                if spec.textureChoice ~= nil and tonumber(spec.textureChoice) ~= nil then
                    itemRec.textureChoice = math.floor(tonumber(spec.textureChoice))
                end
                if spec.baseTexture ~= nil and tonumber(spec.baseTexture) ~= nil then
                    itemRec.baseTexture = math.floor(tonumber(spec.baseTexture))
                end
                table.insert(out, itemRec)
            end
        end
    end
    if #out == 0 then return nil end
    return out
end

local function copySkillXp(skills, savedXp)
    local out = {}
    local maxXp = LivingSurvivorData.SKILL_XP_THRESHOLDS[10] or 1300
    for k, defaultVal in pairs(LivingSurvivorData.DEFAULT_SKILLS) do
        local lvl = (type(skills) == "table" and tonumber(skills[k])) or defaultVal
        lvl = math.max(0, math.min(10, math.floor(lvl)))
        local floorXp = LivingSurvivorData.SKILL_XP_THRESHOLDS[lvl] or 0
        local savedVal = (type(savedXp) == "table") and tonumber(savedXp[k]) or nil
        if savedVal == nil then
            out[k] = floorXp
        else
            out[k] = math.max(floorXp, math.min(maxXp, math.floor(savedVal * 100 + 0.5) / 100))
        end
    end
    return out
end

LivingSurvivorData.ACTION_IDS = {
    "none",
    "hostile_player",
    "aggressive_zombies",
    "rest",
    "follow",
    "follow_fear",
    "smoke",
    "read_book",
    "fishing",
    "exercise",
    "dance",
    "wash_sink",
    "scavenge",
    "chop_tree",
    "watch_tv",
    "cook",
    "self_treat",
    "treat_player",
    "toilet",
    "loot_house",
    "eat",
    "drink"
}

LivingSurvivorData.VALID_ACTIONS = {}
for _, actionId in ipairs(LivingSurvivorData.ACTION_IDS) do
    LivingSurvivorData.VALID_ACTIONS[actionId] = true
end

LivingSurvivorData.ACTIVITY_ACTION_IDS = {
    fishing = true,
    exercise = true,
    dance = true,
    wash_sink = true,
    scavenge = true,
    chop_tree = true,
    watch_tv = true,
    cook = true,
    self_treat = true,
    treat_player = true,
    toilet = true,
    loot_house = true,
    eat = true,
    drink = true
}

local function copyNpcActivities(source, singleEnabled)
    local out = {}
    local foundEnabled = false
    if type(source) ~= "table" then return out, false end
    local ids = {}
    for activityId, record in pairs(source) do
        if type(activityId) == "string" and LivingSurvivorData.ACTIVITY_ACTION_IDS[activityId]
            and type(record) == "table" then
            table.insert(ids, activityId)
        end
    end
    table.sort(ids)
    for _, activityId in ipairs(ids) do
        local record = source[activityId]
        local params = {}
        if type(record.params) == "table" then
            for key, value in pairs(record.params) do
                if type(key) == "string" and (type(value) == "number" or type(value) == "string" or type(value) == "boolean") then
                    params[key] = value
                end
            end
        end
        local isEnabled = (LivingSurvivorData.ACTIVITY_ACTION_IDS[activityId] == true) and (record.enabled == true)
        if singleEnabled and isEnabled then
            if foundEnabled then
                isEnabled = false
            else
                foundEnabled = true
            end
        elseif isEnabled then
            foundEnabled = true
        end
        out[activityId] = { enabled = isEnabled, params = params }
    end
    return out, foundEnabled
end

local function findFirstEnabledActivityId(npcActivities)
    if type(npcActivities) ~= "table" then return nil end
    local ids = {}
    for activityId, rec in pairs(npcActivities) do
        if type(activityId) == "string" and LivingSurvivorData.ACTIVITY_ACTION_IDS[activityId]
            and type(rec) == "table" and rec.enabled == true then
            table.insert(ids, activityId)
        end
    end
    table.sort(ids)
    return ids[1]
end

function LivingSurvivorData.deriveActionFromLegacyFields(rec)
    if type(rec) ~= "table" then return "none" end
    if rec.forceHostile == true then return "hostile_player" end
    if rec.smokingActive == true then return "smoke" end
    if rec.readingActive == true then return "read_book" end
    local enabledAct = findFirstEnabledActivityId(rec.npcActivities)
    if enabledAct then return enabledAct end
    if rec.resting == true then return "rest" end
    if rec.aggressiveZombies == true and rec.combatEnabled ~= false and rec.fearZombies ~= true then
        return "aggressive_zombies"
    end
    if rec.order == "Seguindo" then
        return (rec.fearZombies == true) and "follow_fear" or "follow"
    end
    return "none"
end

function LivingSurvivorData.applyActiveAction(rec, actionId)
    if type(rec) ~= "table" then return "none" end
    local action = (type(actionId) == "string" and LivingSurvivorData.VALID_ACTIONS[actionId])
        and actionId or "none"
    if action == "aggressive_zombies" and rec.combatEnabled == false then
        action = "none"
    end

    rec.activeAction = action
    rec.order = "Aguardando"
    rec.fearZombies = false
    rec.forceHostile = false
    rec.aggressiveZombies = false
    rec.resting = false
    rec.smokingActive = false
    rec.readingActive = false

    rec.npcActivities = copyNpcActivities(rec.npcActivities, false)
    for _, entry in pairs(rec.npcActivities) do
        if type(entry) == "table" then
            entry.enabled = false
        end
    end

    if action == "follow" then
        rec.order = "Seguindo"
        rec.fearZombies = false
    elseif action == "follow_fear" then
        rec.order = "Seguindo"
        rec.fearZombies = true
    elseif action == "hostile_player" then
        rec.forceHostile = true
    elseif action == "aggressive_zombies" then
        rec.aggressiveZombies = true
    elseif action == "rest" then
        rec.resting = true
    elseif action == "smoke" then
        rec.smokingActive = true
    elseif action == "read_book" then
        rec.readingActive = true
    elseif LivingSurvivorData.ACTIVITY_ACTION_IDS[action] then
        local existing = rec.npcActivities[action]
        if type(existing) ~= "table" then
            existing = { enabled = true, params = {} }
            rec.npcActivities[action] = existing
        else
            existing.enabled = true
        end
    end
    return action
end

function LivingSurvivorData.getActiveAction(rec)
    if type(rec) ~= "table" then return "none" end
    if type(rec.activeAction) == "string" and LivingSurvivorData.VALID_ACTIONS[rec.activeAction] then
        if rec.activeAction == "aggressive_zombies"
            and (rec.combatEnabled == false or rec.fearZombies == true) then
            return "none"
        end
        return rec.activeAction
    end
    return LivingSurvivorData.deriveActionFromLegacyFields(rec)
end

local function sanitizeExclusiveActionFields(rec)
    if type(rec) ~= "table" then return end
    rec.npcActivities = copyNpcActivities(rec.npcActivities, true)
    local enabledAct = findFirstEnabledActivityId(rec.npcActivities)
    local action = rec.activeAction
    if type(action) ~= "string" or not LivingSurvivorData.VALID_ACTIONS[action] then
        action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
    else
        -- Detecta mutacoes legadas feitas diretamente em campos antigos sem passar por setNpcAction
        if action ~= "hostile_player" and rec.forceHostile == true then
            action = "hostile_player"
        elseif action ~= "smoke" and rec.smokingActive == true then
            action = "smoke"
        elseif action ~= "read_book" and rec.readingActive == true then
            action = "read_book"
        elseif enabledAct and enabledAct ~= action then
            action = enabledAct
        elseif action ~= "rest" and rec.resting == true then
            action = "rest"
        elseif action ~= "aggressive_zombies" and rec.aggressiveZombies == true
            and rec.combatEnabled ~= false and rec.fearZombies ~= true then
            action = "aggressive_zombies"
        elseif action ~= "follow" and action ~= "follow_fear" and rec.order == "Seguindo" then
            action = (rec.fearZombies == true) and "follow_fear" or "follow"
        elseif action == "follow" then
            if rec.order ~= "Seguindo" then
                action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
            elseif rec.fearZombies == true then
                action = "follow_fear"
            end
        elseif action == "follow_fear" then
            if rec.order ~= "Seguindo" then
                action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
            elseif rec.fearZombies ~= true then
                action = "follow"
            end
        elseif action == "hostile_player" and rec.forceHostile ~= true then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        elseif action == "aggressive_zombies" and (rec.aggressiveZombies ~= true or rec.combatEnabled == false or rec.fearZombies == true) then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        elseif action == "rest" and rec.resting ~= true then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        elseif action == "smoke" and rec.smokingActive ~= true then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        elseif action == "read_book" and rec.readingActive ~= true then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        elseif LivingSurvivorData.ACTIVITY_ACTION_IDS[action] and enabledAct ~= action then
            action = LivingSurvivorData.deriveActionFromLegacyFields(rec)
        end
    end

    LivingSurvivorData.applyActiveAction(rec, action)
end

function LivingSurvivorData.syncToSave(survivor)
    if not survivor or not survivor.id then return end
    local root = LivingSurvivorData.getSaveRoot()
    local age = tonumber(survivor.age) or 30
    local rec = root.npcs[survivor.id] or {}
    rec.trust = LivingRoster.normalizeScore(survivor.trustScore, 0.5)
    rec.friendship = LivingRoster.normalizeScore(survivor.friendshipScore, 0.5)
    rec.romance = (age < 18) and 0.0 or LivingRoster.normalizeScore(survivor.romanceScore, 0.0)
    rec.trustLabel = tostring(survivor.trustLabel or rec.trustLabel or "")
    rec.friendshipLabel = tostring(survivor.friendshipLabel or rec.friendshipLabel or "")
    rec.romanceLabel = (age < 18) and "" or tostring(survivor.romanceLabel or rec.romanceLabel or "")
    rec.nickname = tostring(survivor.nickname or rec.nickname or "")
    rec.activeAction = survivor.activeAction
    rec.order = (survivor.order == "Seguindo") and "Seguindo" or "Aguardando"
    rec.immortal = (survivor.immortal ~= false)
    rec.immune = (survivor.immune == true)
    rec.enableBreakEquipment = (survivor.enableBreakEquipment ~= false)
    rec.combatEnabled = (survivor.combatEnabled ~= false)
    rec.aggressiveZombies = (survivor.aggressiveZombies == true)
    rec.fearZombies = (survivor.fearZombies == true)
    rec.eatToCure = (survivor.eatToCure ~= false)
    rec.allowNpcEating = (survivor.allowNpcEating ~= false)
    rec.allowNpcDrinking = (survivor.allowNpcDrinking ~= false)
    rec.forceHostile = (survivor.forceHostile == true)
    rec.resting = (survivor.resting == true)
    rec.canBeInfected = (survivor.canBeInfected == true)
    rec.smokingActive = (survivor.smokingActive == true)
    rec.readingActive = (survivor.readingActive == true and not rec.smokingActive)
    rec.npcActivities = copyNpcActivities(survivor.npcActivities, true)
    sanitizeExclusiveActionFields(rec)
    survivor.activeAction = rec.activeAction
    survivor.order = rec.order
    survivor.fearZombies = rec.fearZombies
    survivor.forceHostile = rec.forceHostile
    survivor.aggressiveZombies = rec.aggressiveZombies
    survivor.resting = rec.resting
    survivor.smokingActive = rec.smokingActive
    survivor.readingActive = rec.readingActive
    survivor.npcActivities = copyNpcActivities(rec.npcActivities, true)
    rec.skills = copyDefaultSkills(survivor.skills)
    rec.skillXp = copySkillXp(rec.skills, survivor.skillXp)
    if type(survivor.professionId) == "string" and survivor.professionId ~= "" then
        rec.professionId = survivor.professionId
    end
    if type(survivor.traits) == "table" then
        rec.traits = survivor.traits
    end
    if type(survivor.visual) == "table" then
        rec.visual = survivor.visual
    end
    if type(survivor.startingInventory) == "table" then
        rec.startingInventory = survivor.startingInventory
    end
    rec.panic = math.max(0.0, math.min(100.0, tonumber(survivor.panic) or 0.0))
    if type(survivor.inventoryItems) == "table" then
        rec.inventoryItems = survivor.inventoryItems
    end
    if type(survivor.health) == "table" then
        local woundsCopy = {}
        local bodyPartDamageCopy = {}
        local bodyPartInfectedCopy = {}
        local bodyPartFakeInfectedCopy = {}
        if type(survivor.health.wounds) == "table" then
            for _, w in ipairs(survivor.health.wounds) do
                if type(w) == "table" then
                    table.insert(woundsCopy, {
                        part = tostring(w.part or "Torso"),
                        kind = tostring(w.kind or ("Arranh" .. string.char(227) .. "o")),
                        chance = tonumber(w.chance) or 7,
                        causedInfection = (w.causedInfection == true),
                        fakeInfection = (w.fakeInfection == true),
                        bodyPartIndex = tonumber(w.bodyPartIndex),
                        dmg = tonumber(w.dmg) or 0
                    })
                end
            end
        end
        if type(survivor.health.bodyPartDamage) == "table" then
            for i = 1, 17 do
                bodyPartDamageCopy[i] = math.max(0, math.min(100, tonumber(survivor.health.bodyPartDamage[i]) or 0))
            end
        end
        if type(survivor.health.bodyPartInfected) == "table" then
            for i = 1, 17 do
                bodyPartInfectedCopy[i] = survivor.health.bodyPartInfected[i] == true
            end
        end
        if type(survivor.health.bodyPartFakeInfected) == "table" then
            for i = 1, 17 do
                bodyPartFakeInfectedCopy[i] = survivor.health.bodyPartFakeInfected[i] == true
            end
        end
        rec.health = {
            hp = math.max(0, math.min(100, tonumber(survivor.health.hp) or 100)),
            knoxInfected = (survivor.health.knoxInfected == true),
            infectionProgress = math.max(0, math.min(100, tonumber(survivor.health.infectionProgress) or 0)),
            lastAttackKind = tostring(survivor.health.lastAttackKind or ""),
            wounds = woundsCopy,
            bodyPartDamage = bodyPartDamageCopy,
            bodyPartInfected = bodyPartInfectedCopy,
            bodyPartFakeInfected = bodyPartFakeInfectedCopy,
            nutrition = copyNutritionRecord(survivor.health.nutrition)
        }
    end
    local wr = tonumber(survivor.wanderRadius)
    if wr and wr > 0 then
        rec.wanderRadius = math.max(5, math.min(1000, math.floor(wr + 0.5)))
    end
    local cr = tonumber(survivor.chaseSafeRadius)
    if cr and cr > 0 then
        rec.chaseSafeRadius = math.max(2, math.min(100, math.floor(cr + 0.5)))
    end
    local ir = tonumber(survivor.idleSafeRadius)
    if ir and ir > 0 then
        rec.idleSafeRadius = math.max(2, math.min(100, math.floor(ir + 0.5)))
    end
    local rr = tonumber(survivor.restRadius)
    if rr and rr > 0 then
        rec.restRadius = math.max(2, math.min(100, math.floor(rr + 0.5)))
    end
    local zc = tonumber(survivor.zombieChangeTargetChanceWhenProvocated)
    if zc ~= nil then
        rec.zombieChangeTargetChanceWhenProvocated = math.max(0.0, math.min(1.0, zc))
    end
    local er = tonumber(survivor.engageZombiesRadiusWhenOutnumbered)
    if er ~= nil then
        rec.engageZombiesRadiusWhenOutnumbered = math.max(0.0, math.min(50.0, math.floor(er * 10 + 0.5) / 10))
    end
    local mr = tonumber(survivor.mapResolution)
    if mr ~= nil then
        rec.mapResolution = math.max(256, math.min(1920, math.floor(mr + 0.5)))
    end
    local mrad = tonumber(survivor.mapRadius)
    if mrad ~= nil then
        rec.mapRadius = math.max(4, math.min(40, math.floor(mrad + 0.5)))
    end
    if type(survivor.aiState) == "table" then
        rec.aiState = {
            mode = tostring(survivor.aiState.mode or "normal"),
            lastSeenPlayerX = tonumber(survivor.aiState.lastSeenPlayerX),
            lastSeenPlayerY = tonumber(survivor.aiState.lastSeenPlayerY),
            lastSeenPlayerZ = tonumber(survivor.aiState.lastSeenPlayerZ),
            lostOriginX = tonumber(survivor.aiState.lostOriginX),
            lostOriginY = tonumber(survivor.aiState.lostOriginY),
            lostOriginZ = tonumber(survivor.aiState.lostOriginZ),
            migrationTargetX = tonumber(survivor.aiState.migrationTargetX),
            migrationTargetY = tonumber(survivor.aiState.migrationTargetY),
            migrationTargetZ = tonumber(survivor.aiState.migrationTargetZ)
        }
    end
    if type(survivor.worldPos) == "table" then
        rec.worldPos = {
            x = tonumber(survivor.worldPos.x) or 0,
            y = tonumber(survivor.worldPos.y) or 0,
            z = math.floor(tonumber(survivor.worldPos.z) or 0),
            active = (survivor.worldPos.active == true)
        }
    end
    root.npcs[survivor.id] = rec
end

local function buildFromRoster(npc, fallbackId)
    local id = (npc and npc.id) or tostring(fallbackId or "custom_npc")
    local age = (npc and tonumber(npc.age)) or 30
    local root = LivingSurvivorData.getSaveRoot()
    local saved = root.npcs[id]

    local trust = (npc and npc.trust) or (saved and saved.trust) or 0.5
    local friendship = (npc and npc.friendship) or (saved and saved.friendship) or 0.5
    local romance = (age < 18) and 0.0 or ((npc and npc.romance) or (saved and saved.romance) or 0.0)

    local tLabel = (npc and npc.trustLabel ~= "" and npc.trustLabel) or (saved and saved.trustLabel) or ""
    local fLabel = (npc and npc.friendshipLabel ~= "" and npc.friendshipLabel) or (saved and saved.friendshipLabel) or ""
    local rLabel = (age < 18) and "" or ((npc and npc.romanceLabel ~= "" and npc.romanceLabel) or (saved and saved.romanceLabel) or "")

    local initialSkills = copyDefaultSkills(saved and saved.skills, npc and npc.skills)
    local initialSkillXp = copySkillXp(initialSkills, saved and saved.skillXp)
    local initialInventoryItems = nil
    if saved and type(saved.inventoryItems) == "table" then
        initialInventoryItems = saved.inventoryItems
    elseif npc and type(npc.startingInventory) == "table" and #npc.startingInventory > 0 then
        initialInventoryItems = LivingSurvivorData.expandStartingInventory(npc.startingInventory)
    end

    local entry = {
        id = id,
        uuid = (npc and npc.uuid) or (saved and saved.uuid) or "",
        npcRelationships = (npc and type(npc.npcRelationships) == "table" and npc.npcRelationships)
            or (saved and type(saved.npcRelationships) == "table" and saved.npcRelationships)
            or {},
        fullname = (npc and npc.fullname) or "Sobrevivente",
        nickname = tostring((npc and npc.nickname and npc.nickname ~= "" and npc.nickname) or (saved and saved.nickname) or ""),
        forename = (npc and npc.forename) or "Sobrevivente",
        surname = (npc and npc.surname) or "",
        gender = (npc and npc.gender) or "male",
        isFemale = (npc and npc.isFemale == true) or false,
        age = age,
        profession = (npc and npc.profession) or "Sobrevivente",
        professionId = (npc and npc.professionId) or (saved and saved.professionId) or nil,
        traits = (npc and type(npc.traits) == "table" and npc.traits)
            or (saved and type(saved.traits) == "table" and saved.traits)
            or nil,
        visual = (npc and type(npc.visual) == "table" and npc.visual)
            or (saved and type(saved.visual) == "table" and saved.visual)
            or nil,
        startingInventory = (npc and type(npc.startingInventory) == "table" and npc.startingInventory)
            or (saved and type(saved.startingInventory) == "table" and saved.startingInventory)
            or nil,
        town = (npc and npc.town) or "Knox Country",
        street = (npc and npc.street) or "",
        trustScore = LivingRoster.normalizeScore(trust, 0.5),
        friendshipScore = LivingRoster.normalizeScore(friendship, 0.5),
        romanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(romance, 0.0),
        trustLabel = tLabel,
        friendshipLabel = fLabel,
        romanceLabel = rLabel,
        activeAction = (saved and saved.activeAction) or (saved == nil and "none" or nil),
        order = (saved and saved.order == "Seguindo") and "Seguindo" or "Aguardando",
        immortal = (saved == nil or saved.immortal ~= false),
        immune = (saved ~= nil and saved.immune == true) or false,
        enableBreakEquipment = (saved == nil or saved.enableBreakEquipment ~= false),
        combatEnabled = (saved == nil or saved.combatEnabled ~= false),
        aggressiveZombies = (saved and saved.aggressiveZombies == true) or false,
        fearZombies = (saved ~= nil and saved.fearZombies == true) or false,
        eatToCure = (saved == nil or saved.eatToCure ~= false),
        allowNpcEating = (saved == nil or saved.allowNpcEating ~= false),
        allowNpcDrinking = (saved == nil or saved.allowNpcDrinking ~= false),
        forceHostile = (saved and saved.forceHostile == true) or false,
        resting = (saved and saved.resting == true) or false,
        canBeInfected = (saved and saved.canBeInfected == true) or false,
        smokingActive = (saved and saved.smokingActive == true) or false,
        readingActive = (saved and saved.readingActive == true and not (saved and saved.smokingActive == true)) or false,
        npcActivities = copyNpcActivities(saved and saved.npcActivities, true),
        skills = initialSkills,
        skillXp = initialSkillXp,
        panic = math.max(0.0, math.min(100.0, tonumber(saved and saved.panic) or 0.0)),
        inventoryItems = initialInventoryItems,
        health = (saved and type(saved.health) == "table") and {
            hp = math.max(0, math.min(100, tonumber(saved.health.hp) or 100)),
            knoxInfected = (saved.health.knoxInfected == true),
            infectionProgress = math.max(0, math.min(100, tonumber(saved.health.infectionProgress) or 0)),
            lastAttackKind = tostring(saved.health.lastAttackKind or ""),
            wounds = (type(saved.health.wounds) == "table") and saved.health.wounds or {},
            bodyPartDamage = (type(saved.health.bodyPartDamage) == "table") and saved.health.bodyPartDamage or {},
            bodyPartInfected = (type(saved.health.bodyPartInfected) == "table") and saved.health.bodyPartInfected or {},
            bodyPartFakeInfected = (type(saved.health.bodyPartFakeInfected) == "table") and saved.health.bodyPartFakeInfected or {},
            nutrition = copyNutritionRecord(saved.health.nutrition)
        } or {
            hp = 100,
            knoxInfected = false,
            infectionProgress = 0,
            lastAttackKind = "",
            wounds = {},
            bodyPartDamage = {},
            bodyPartInfected = {},
            bodyPartFakeInfected = {}
        },
        wanderRadius = (saved and tonumber(saved.wanderRadius) and tonumber(saved.wanderRadius) > 0)
            and math.max(5, math.min(1000, math.floor(tonumber(saved.wanderRadius) + 0.5)))
            or 100,
        chaseSafeRadius = (saved and tonumber(saved.chaseSafeRadius) and tonumber(saved.chaseSafeRadius) > 0)
            and math.max(2, math.min(100, math.floor(tonumber(saved.chaseSafeRadius) + 0.5)))
            or 16,
        idleSafeRadius = (saved and tonumber(saved.idleSafeRadius) and tonumber(saved.idleSafeRadius) > 0)
            and math.max(2, math.min(100, math.floor(tonumber(saved.idleSafeRadius) + 0.5)))
            or 8,
        restRadius = (saved and tonumber(saved.restRadius) and tonumber(saved.restRadius) > 0)
            and math.max(2, math.min(100, math.floor(tonumber(saved.restRadius) + 0.5)))
            or 14,
        zombieChangeTargetChanceWhenProvocated = (saved and tonumber(saved.zombieChangeTargetChanceWhenProvocated) ~= nil)
            and math.max(0.0, math.min(1.0, tonumber(saved.zombieChangeTargetChanceWhenProvocated)))
            or 0.5,
        engageZombiesRadiusWhenOutnumbered = (saved and tonumber(saved.engageZombiesRadiusWhenOutnumbered) ~= nil)
            and math.max(0.0, math.min(50.0, tonumber(saved.engageZombiesRadiusWhenOutnumbered)))
            or 3.0,
        mapResolution = (saved and tonumber(saved.mapResolution) ~= nil)
            and math.max(256, math.min(1920, math.floor(tonumber(saved.mapResolution) + 0.5)))
            or 1024,
        mapRadius = (saved and tonumber(saved.mapRadius) ~= nil)
            and math.max(4, math.min(40, math.floor(tonumber(saved.mapRadius) + 0.5)))
            or 14,
        aiState = (saved and type(saved.aiState) == "table") and {
            mode = tostring(saved.aiState.mode or "normal"),
            lastSeenPlayerX = tonumber(saved.aiState.lastSeenPlayerX),
            lastSeenPlayerY = tonumber(saved.aiState.lastSeenPlayerY),
            lastSeenPlayerZ = tonumber(saved.aiState.lastSeenPlayerZ),
            lostOriginX = tonumber(saved.aiState.lostOriginX),
            lostOriginY = tonumber(saved.aiState.lostOriginY),
            lostOriginZ = tonumber(saved.aiState.lostOriginZ),
            migrationTargetX = tonumber(saved.aiState.migrationTargetX),
            migrationTargetY = tonumber(saved.aiState.migrationTargetY),
            migrationTargetZ = tonumber(saved.aiState.migrationTargetZ)
        } or nil,
        worldPos = (saved and type(saved.worldPos) == "table") and saved.worldPos or nil
    }
    sanitizeExclusiveActionFields(entry)
    return entry
end

function LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local npc = survivorId and LivingRoster.getNpcById(survivorId) or LivingRoster.getFirstNpc()
    local sId = (npc and npc.id) or survivorId
    if not sId then return nil end

    local cur = LivingSurvivorData.Survivors[sId]
    if not cur then
        cur = buildFromRoster(npc, sId)
        LivingSurvivorData.refreshEnumLabels(cur, false)
        LivingSurvivorData.Survivors[sId] = cur
    elseif npc then
        if npc.uuid and npc.uuid ~= "" then cur.uuid = npc.uuid end
        if type(npc.npcRelationships) == "table" then cur.npcRelationships = npc.npcRelationships end
        cur.fullname = npc.fullname or cur.fullname
        if npc.nickname and npc.nickname ~= "" then
            cur.nickname = npc.nickname
        end
        cur.forename = npc.forename or cur.forename
        cur.surname = npc.surname or cur.surname
        cur.age = npc.age or cur.age
        cur.gender = npc.gender or cur.gender
        cur.isFemale = (npc.isFemale == true)
        cur.profession = npc.profession or cur.profession
        if type(npc.professionId) == "string" and npc.professionId ~= "" then
            cur.professionId = npc.professionId
        end
        if type(npc.traits) == "table" then
            cur.traits = npc.traits
        end
        if type(npc.visual) == "table" then
            cur.visual = npc.visual
        end
        if type(npc.startingInventory) == "table" then
            cur.startingInventory = npc.startingInventory
        end
        cur.town = npc.town or cur.town
        cur.street = npc.street or cur.street
        if LivingRelationshipEnums and LivingRelationshipEnums.isReady() then
            LivingSurvivorData.refreshEnumLabels(cur, false)
        else
            if npc.trustLabel and npc.trustLabel ~= "" and cur.trustLabel == "" then
                cur.trustLabel = npc.trustLabel
            end
            if npc.friendshipLabel and npc.friendshipLabel ~= "" and cur.friendshipLabel == "" then
                cur.friendshipLabel = npc.friendshipLabel
            end
            if cur.age < 18 then
                cur.romanceScore = 0.0
                cur.romanceLabel = ""
            elseif npc.romanceLabel and npc.romanceLabel ~= "" and cur.romanceLabel == "" then
                cur.romanceLabel = npc.romanceLabel
            end
        end
    end
    return cur
end

function LivingSurvivorData.applyBridgeUpdate(npcId, resp)
    if not npcId or type(resp) ~= "table" then return nil end
    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    if not s then return nil end

    local age = tonumber(s.age) or 30
    if resp.trust ~= nil then
        s.trustScore = LivingRoster.normalizeScore(resp.trust, s.trustScore)
    elseif resp.trustDelta ~= nil then
        s.trustScore = LivingRoster.clampUnit(s.trustScore + LivingRoster.normalizeDelta(resp.trustDelta))
    end

    if resp.friendship ~= nil then
        s.friendshipScore = LivingRoster.normalizeScore(resp.friendship, s.friendshipScore)
    elseif resp.friendshipDelta ~= nil then
        s.friendshipScore = LivingRoster.clampUnit(s.friendshipScore + LivingRoster.normalizeDelta(resp.friendshipDelta))
    end

    if age < 18 then
        s.romanceScore = 0.0
        s.romanceLabel = ""
    else
        if resp.romance ~= nil then
            s.romanceScore = LivingRoster.normalizeScore(resp.romance, s.romanceScore)
        elseif resp.romanceDelta ~= nil then
            s.romanceScore = LivingRoster.clampUnit(s.romanceScore + LivingRoster.normalizeDelta(resp.romanceDelta))
        end
        if type(resp.romanceLabel) == "string" and resp.romanceLabel ~= "" then
            s.romanceLabel = resp.romanceLabel
        end
    end

    if type(resp.trustLabel) == "string" and resp.trustLabel ~= "" then
        s.trustLabel = resp.trustLabel
    end
    if type(resp.friendshipLabel) == "string" and resp.friendshipLabel ~= "" then
        s.friendshipLabel = resp.friendshipLabel
    end
    if type(resp.nickname) == "string" and resp.nickname ~= "" then
        s.nickname = resp.nickname
    end

    LivingSurvivorData.refreshEnumLabels(s, false)
    LivingSurvivorData.syncToSave(s)
    return s
end

function LivingSurvivorData.resetCache()
    LivingSurvivorData.Survivors = {}
    LivingSurvivorData._localEditTs = {}
end

if type(Events) == "table" and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(LivingSurvivorData.resetCache)
end

return LivingSurvivorData
