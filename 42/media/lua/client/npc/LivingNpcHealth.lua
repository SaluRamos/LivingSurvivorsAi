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
                    if BloodBodyPartType and type(BloodBodyPartType.FromIndex) == "function" and type(iv.setHole) == "function" then
                        for bi = 0, 16 do
                            pcall(function()
                                local bpt = BloodBodyPartType.FromIndex(bi)
                                if bpt and type(iv.removeHole) == "function" then iv:removeHole(bpt) end
                            end)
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

    LivingSurvivorData.syncToSave(s)
    if (not immortal) and h.hp <= 0 then
        LivingWorldNPC.killNpc(survivorId, npcChar)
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
