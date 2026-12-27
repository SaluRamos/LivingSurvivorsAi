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

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeCall = function(...) return LivingWorldNPC._internal.safeCall(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end
local findNearbyRestFurniture = function(...) return LivingWorldNPC._internal.findNearbyRestFurniture(...) end
local stopNpcRestVisual = function(...) return LivingWorldNPC._internal.stopNpcRestVisual(...) end
local applyNpcStandUp = function(...) return LivingWorldNPC._internal.applyNpcStandUp(...) end

function LivingWorldNPC._internal.ensureHealthRecord(s)
    if not s then return nil end
    if type(s.health) ~= "table" then
        s.health = {
            hp = 100,
            knoxInfected = false,
            infectionProgress = 0,
            lastAttackKind = "",
            wounds = {}
        }
    end
    if type(s.health.wounds) ~= "table" then
        s.health.wounds = {}
    end
    s.health.hp = math.max(0, math.min(100, tonumber(s.health.hp) or 100))
    s.health.infectionProgress = math.max(0, math.min(100, tonumber(s.health.infectionProgress) or 0))
    return s.health
end

function LivingWorldNPC.isNpcCanBeInfected(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return (s and s.canBeInfected == true) or false
end

function LivingWorldNPC.setNpcCanBeInfected(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.canBeInfected = flag
        LivingSurvivorData.syncToSave(s)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Infeccao: LIGADA" or "Infeccao: DESLIGADA")
    return flag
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
        wounds = {}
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

-- Probabilidades oficiais do Project Zomboid para infeccao Knox no jogador:
-- Arranhao: 7% | Laceracao: 25% | Mordida: 100%
local function rollAttackWound()
    local r = (ZombRand and ZombRand(100)) or math.random(0, 99)
    if r < 60 then
        return "Arranhao", 7, 10
    elseif r < 85 then
        return "Laceracao", 25, 22
    else
        return "Mordida", 100, 35
    end
end

function LivingWorldNPC.simulateZombieAttackOnNpc(char, survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return false end
    local h = ensureHealthRecord(s)
    local immortal = LivingWorldNPC.isNpcImmortal(survivorId)
    local canInfect = (s.canBeInfected == true)

    local kind, infectChance, baseDmg = rollAttackWound()
    local partIdx = ((ZombRand and ZombRand(#LivingWorldNPC.BODY_PARTS)) or math.random(0, #LivingWorldNPC.BODY_PARTS - 1)) + 1
    local part = LivingWorldNPC.BODY_PARTS[partIdx] or "Torso"

    local causedInfection = false
    if canInfect and not h.knoxInfected then
        local roll = (ZombRand and ZombRand(100)) or math.random(0, 99)
        if roll < infectChance then
            h.knoxInfected = true
            h.infectionProgress = math.max(h.infectionProgress, 1)
            causedInfection = true
        end
    end

    local nextHp = h.hp - baseDmg
    if immortal then
        h.hp = math.max(10, nextHp)
    else
        h.hp = math.max(0, nextHp)
    end
    h.lastAttackKind = kind .. " (" .. part .. ")"

    table.insert(h.wounds, 1, {
        part = part,
        kind = kind,
        chance = infectChance,
        causedInfection = causedInfection,
        dmg = baseDmg
    })
    while #h.wounds > 12 do
        table.remove(h.wounds)
    end

    local panicBump = (kind == "Mordida" and 25) or (kind == "Laceracao" and 18) or 12
    LivingWorldNPC.addNpcPanic(survivorId, panicBump, true)

    LivingSurvivorData.syncToSave(s)
    if (not immortal) and h.hp <= 0 then
        LivingWorldNPC.killNpc(survivorId, char)
        return
    end

    if causedInfection then
        LivingWorldNPC.sayNpcOverhead(survivorId, kind .. " em " .. part .. "! INFECTADO!")
    else
        LivingWorldNPC.sayNpcOverhead(survivorId, kind .. " em " .. part .. " (Vida: " .. tostring(math.floor(h.hp)) .. "%)")
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end


return LivingWorldNPC
