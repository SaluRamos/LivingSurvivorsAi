--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcSkills.lua
    Descricao: Sistema unificado de XP (0..10) para todas as habilidades,
               progresso +1 XP por ataque na arma e em Manutencao,
               escalonamento real de dano por nivel de habilidade e desgaste de armas.
--]]

require "LivingRoster"
require "LivingSurvivorData"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end

-- Tabela oficial de XP acumulado por nivel (0..10), valida para qualquer habilidade:
-- 0->1: 10 (+10) | 1->2: 30 (+20) | 2->3: 60 (+30) | 3->4: 100 (+40) | 4->5: 175 (+75)
-- 5->6: 240 (+65) | 6->7: 300 (+60) | 7->8: 575 (+275) | 8->9: 900 (+325) | 9->10: 1300 (+400)
LivingWorldNPC.SKILL_XP_THRESHOLDS = LivingSurvivorData.SKILL_XP_THRESHOLDS or {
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
    [10] = 1300,
}

local function levelForTotalXp(xp)
    local total = math.max(0, tonumber(xp) or 0)
    local lvl = 0
    for i = 1, 10 do
        local req = LivingWorldNPC.SKILL_XP_THRESHOLDS[i] or 1300
        if total >= req then
            lvl = i
        else
            break
        end
    end
    return lvl
end

function LivingWorldNPC.getNpcSkillXpTable(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return {} end
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    if type(s.skillXp) ~= "table" then
        s.skillXp = {}
    end
    for k, lvl in pairs(skills) do
        local nLvl = math.max(0, math.min(10, math.floor(tonumber(lvl) or 0)))
        local floorXp = LivingWorldNPC.SKILL_XP_THRESHOLDS[nLvl] or 0
        local cur = tonumber(s.skillXp[k])
        if cur == nil or cur < floorXp then
            s.skillXp[k] = floorXp
        end
    end
    return s.skillXp
end

function LivingWorldNPC.getNpcSkillProgress(survivorId, skillName)
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    local xpTbl = LivingWorldNPC.getNpcSkillXpTable(survivorId)
    local lvl = math.max(0, math.min(10, math.floor(tonumber(skills[skillName]) or 0)))
    local totalXp = math.max(LivingWorldNPC.SKILL_XP_THRESHOLDS[lvl] or 0, tonumber(xpTbl[skillName]) or 0)
    local curBase = LivingWorldNPC.SKILL_XP_THRESHOLDS[lvl] or 0
    if lvl >= 10 then
        return {
            level = 10,
            xp = totalXp,
            curLevelXp = curBase,
            nextLevelXp = curBase,
            intoLevel = 0,
            neededInLevel = 0,
            isMax = true,
        }
    end
    local nextTarget = LivingWorldNPC.SKILL_XP_THRESHOLDS[lvl + 1] or 1300
    return {
        level = lvl,
        xp = totalXp,
        curLevelXp = curBase,
        nextLevelXp = nextTarget,
        intoLevel = math.max(0, totalXp - curBase),
        neededInLevel = math.max(1, nextTarget - curBase),
        isMax = false,
    }
end

function LivingWorldNPC.addNpcSkillXp(survivorId, skillName, amount)
    if not survivorId or not skillName or skillName == "" then return false end
    local delta = tonumber(amount) or 1
    if delta <= 0 then return false end

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return false end
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    if skills[skillName] == nil and LivingSurvivorData.DEFAULT_SKILLS[skillName] == nil then
        return false
    end

    local xpTbl = LivingWorldNPC.getNpcSkillXpTable(survivorId)
    local oldLvl = math.max(0, math.min(10, math.floor(tonumber(skills[skillName]) or 0)))
    local maxXp = LivingWorldNPC.SKILL_XP_THRESHOLDS[10] or 1300
    local curXp = math.max(LivingWorldNPC.SKILL_XP_THRESHOLDS[oldLvl] or 0, tonumber(xpTbl[skillName]) or 0)
    local nextXp = math.min(maxXp, math.floor(curXp + delta + 0.5))
    local nextLvl = math.max(oldLvl, levelForTotalXp(nextXp))

    xpTbl[skillName] = nextXp
    skills[skillName] = nextLvl
    LivingSurvivorData.syncToSave(s)

    if nextLvl > oldLvl and type(LivingWorldNPC.sayNpcOverhead) == "function" then
        LivingWorldNPC.sayNpcOverhead(survivorId, string.format("%s subiu para nivel %d!", tostring(skillName), nextLvl))
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true, nextLvl, nextXp
end

-- Calcula dano final da arma para IsoZombie:Hit(weapon, wielder, dmg, ...) conforme nivel de habilidade.
function LivingWorldNPC.computeWeaponDamage(char, survivorId, loadout)
    if not loadout then return 0.35 end
    local weapon = loadout.weapon
    local skills = (survivorId and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local strengthLvl = math.max(0, math.min(10, tonumber(skills["Forca"]) or 5))
    local skillLvl = math.max(0, math.min(10, tonumber(loadout.skillLevel) or tonumber(skills[loadout.skillName or ""]) or 0))

    local minDmg, maxDmg, critChance, critMult = 0.2, 0.4, 10, 1.8
    if weapon then
        pcall(function()
            if weapon.getMinDamage then minDmg = tonumber(weapon:getMinDamage()) or minDmg end
            if weapon.getMaxDamage then maxDmg = tonumber(weapon:getMaxDamage()) or maxDmg end
            if weapon.getCriticalChance then critChance = tonumber(weapon:getCriticalChance()) or critChance end
            if weapon.getCriticalDamageMultiplier then critMult = math.max(1.3, tonumber(weapon:getCriticalDamageMultiplier()) or critMult) end
        end)
    end
    if maxDmg < minDmg then maxDmg = minDmg end

    local randFrac = ((ZombRand and ZombRand(1000)) or math.random(0, 999)) / 1000.0
    -- Nivel de habilidade puxa a rolagem em direcao ao teto da arma (skill 0 = aleatorio; skill 10 = consistente perto do maximo)
    local biasedFrac = math.min(1.0, randFrac + (skillLvl * 0.04))
    local baseWeaponDmg = minDmg + (maxDmg - minDmg) * biasedFrac

    -- Escala clara com nivel de habilidade:
    -- Nivel 0 = 0.55x | Nivel 5 = 1.15x | Nivel 10 = 1.75x (+ bonus de Forca em corpo a corpo)
    local skillMult = (loadout.mode == "firearm")
        and (0.70 + (skillLvl * 0.11))
        or (0.55 + (skillLvl * 0.12) + ((strengthLvl - 5) * 0.05))

    local panicVal = (type(LivingWorldNPC.getNpcPanic) == "function" and select(1, LivingWorldNPC.getNpcPanic(survivorId))) or 0
    local panicMult = 1.0
    if panicVal >= 80 then
        panicMult = (loadout.mode == "firearm") and 0.85 or 0.90
    elseif panicVal >= 65 then
        panicMult = (loadout.mode == "firearm") and 0.92 or 0.95
    end

    local effectiveCrit = math.max(2, math.min(85, critChance + (skillLvl * 3.0) - (panicVal >= 65 and 8 or 0)))
    local critRoll = (ZombRand and ZombRand(100)) or math.random(0, 99)
    local finalDmg = math.max(0.18, baseWeaponDmg * skillMult * panicMult)
    if critRoll < effectiveCrit then
        finalDmg = finalDmg * math.min(2.6, critMult)
    end
    return finalDmg
end

function LivingWorldNPC.applyWeaponWear(char, survivorId, weapon, weaponSkillLvl)
    if not char or not weapon then return false end
    local isBare = false
    pcall(function()
        if weapon.isBareHands and weapon:isBareHands() then isBare = true end
        local ft = weapon.getFullType and tostring(weapon:getFullType() or "") or ""
        if ft == "Base.BareHands" then isBare = true end
    end)
    if isBare then return false end

    local curCond, lowerChance = nil, nil
    pcall(function()
        if weapon.getCondition then curCond = tonumber(weapon:getCondition()) end
        if weapon.getConditionLowerChance then lowerChance = tonumber(weapon:getConditionLowerChance()) end
    end)
    if not curCond or curCond <= 0 or not lowerChance or lowerChance <= 0 then
        return false
    end

    local skills = (survivorId and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local maintLvl = math.max(0, math.min(10, tonumber(skills["Manutencao"]) or 0))
    local wepLvl = math.max(0, math.min(10, tonumber(weaponSkillLvl) or 0))
    -- Espelha IsoGameCharacter.getMaintenanceMod(): Manutencao + (nivelArma / 2)
    local maintMod = maintLvl + math.floor(wepLvl / 2)
    local denom = math.max(1, math.floor(lowerChance + (maintMod * 2)))
    local roll = (ZombRand and ZombRand(denom)) or math.random(0, denom - 1)
    if roll ~= 0 then
        return false
    end

    local nextCond = math.max(0, math.floor(curCond - 1))
    pcall(function()
        if weapon.setCondition then weapon:setCondition(nextCond) end
        if weapon.checkSyncItemFields then weapon:checkSyncItemFields(true) end
    end)

    if survivorId and type(LivingWorldNPC.saveNpcInventory) == "function" then
        LivingWorldNPC.saveNpcInventory(char, survivorId)
    end

    if nextCond <= 0 then
        pcall(function()
            if char.removeFromHands then char:removeFromHands(weapon) end
            if char.playSound then char:playSound("BreakMetalItem") end
        end)
        if survivorId and type(LivingWorldNPC.sayNpcOverhead) == "function" then
            LivingWorldNPC.sayNpcOverhead(survivorId, "Minha arma quebrou!")
        end
        if type(LivingWorldNPC.equipBestWeaponFromInventory) == "function" then
            LivingWorldNPC.equipBestWeaponFromInventory(char, survivorId, 0, true)
        end
    end
    return true
end

function LivingWorldNPC.applyNpcAttackSkillProgressionAndWear(char, survivorId, loadout, didConnect)
    if not char or not survivorId or not loadout then return end
    if loadout.mode == "unarmed" or not loadout.weapon then
        return
    end
    if not didConnect then return end

    if loadout.skillName and loadout.skillName ~= "" then
        LivingWorldNPC.addNpcSkillXp(survivorId, loadout.skillName, 1)
    end
    LivingWorldNPC.addNpcSkillXp(survivorId, "Manutencao", 1)
    LivingWorldNPC.applyWeaponWear(char, survivorId, loadout.weapon, loadout.skillLevel or 0)
end

return LivingWorldNPC
