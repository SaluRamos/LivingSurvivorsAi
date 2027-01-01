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
    local nextXp = math.min(maxXp, math.floor((curXp + delta) * 100 + 0.5) / 100)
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

function LivingWorldNPC.setNpcSkillLevel(survivorId, skillName, level)
    if not survivorId or not skillName or skillName == "" then return false end

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return false end
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    if skills[skillName] == nil and LivingSurvivorData.DEFAULT_SKILLS[skillName] == nil then
        return false
    end

    local nextLevel = math.max(0, math.min(10, math.floor(tonumber(level) or 0)))
    local currentLevel = math.max(0, math.min(10, math.floor(tonumber(skills[skillName]) or 0)))
    if currentLevel == nextLevel then
        return true, currentLevel, tonumber(LivingWorldNPC.getNpcSkillXpTable(survivorId)[skillName]) or 0
    end

    skills[skillName] = nextLevel
    local xpTable = LivingWorldNPC.getNpcSkillXpTable(survivorId)
    xpTable[skillName] = LivingWorldNPC.SKILL_XP_THRESHOLDS[nextLevel] or 0
    LivingSurvivorData.syncToSave(s)

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true, nextLevel, xpTable[skillName]
end

-- Calcula dano final da arma para IsoZombie:Hit(weapon, wielder, dmg, ...) conforme nivel de habilidade.
function LivingWorldNPC.computeWeaponDamage(char, survivorId, loadout)
    if not loadout then return 0.35 end
    local weapon = loadout.weapon
    local skills = (survivorId and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local strengthLvl = math.max(0, math.min(10, tonumber(skills["Forca"]) or 5))
    local skillLvl = math.max(0, math.min(10, tonumber(loadout.skillLevel) or tonumber(skills[loadout.skillName or ""]) or 0))

    local minDmg, maxDmg, critChance = 0.2, 0.4, 20
    if weapon then
        pcall(function()
            if weapon.getMinDamage then minDmg = tonumber(weapon:getMinDamage()) or minDmg end
            if weapon.getMaxDamage then maxDmg = tonumber(weapon:getMaxDamage()) or maxDmg end
            if weapon.getCriticalChance then critChance = tonumber(weapon:getCriticalChance()) or critChance end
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

    local alwaysKnockdown = false
    pcall(function()
        alwaysKnockdown = weapon and weapon.isAlwaysKnockdown and weapon:isAlwaysKnockdown() == true
    end)
    local effectiveCrit = alwaysKnockdown and 100
        or math.max(10, math.min(90, critChance + (skillLvl * 3.0) - (panicVal >= 65 and 8 or 0)))
    local critRoll = (ZombRand and ZombRand(100)) or math.random(0, 99)
    local finalDmg = math.max(0.18, baseWeaponDmg * skillMult * panicMult)
    return finalDmg, alwaysKnockdown or critRoll < effectiveCrit
end

function LivingWorldNPC.isNpcBreakEquipmentEnabled(survivorId)
    if not survivorId then return true end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    return s == nil or s.enableBreakEquipment ~= false
end

function LivingWorldNPC.setNpcBreakEquipmentEnabled(survivorId, enabled)
    if not survivorId then return true end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.enableBreakEquipment = flag
        LivingSurvivorData.syncToSave(s)
    end
    if type(LivingWorldNPC.sayNpcOverhead) == "function" then
        LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Desgaste de equipamentos: ATIVADO" or "Desgaste de equipamentos: DESATIVADO")
    end
    return flag
end

function LivingWorldNPC.applyWeaponWear(char, survivorId, weapon, weaponSkillLvl)
    if not char or not weapon then return false end
    if survivorId and not LivingWorldNPC.isNpcBreakEquipmentEnabled(survivorId) then
        return false
    end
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
    if not didConnect then return end

    if loadout.mode ~= "firearm" then
        LivingWorldNPC.addNpcSkillXp(survivorId, "Forca", 0.3)
    end

    if loadout.mode == "unarmed" or not loadout.weapon then
        return
    end

    if loadout.skillName and loadout.skillName ~= "" then
        LivingWorldNPC.addNpcSkillXp(survivorId, loadout.skillName, 1)
    end
    LivingWorldNPC.addNpcSkillXp(survivorId, "Manutencao", 1)
    LivingWorldNPC.applyWeaponWear(char, survivorId, loadout.weapon, loadout.skillLevel or 0)
end

local SKILL_DESCRIPTIONS = {
    -- Fisica
    ["Forca"] = {
        howUp = "+0.3 XP por ataque corpo a corpo (com arma branca ou desarmado) que acerta um zumbi.",
        howAffect = "Aumenta a capacidade maxima de peso carregado (8 + nivel kg na carga base) e aumenta o dano corpo a corpo.",
        bonus = function(lvl)
            local baseKg = math.max(6, 8 + lvl)
            local dmgPct = (lvl - 5) * 5
            local dmgStr = dmgPct >= 0 and ("+" .. tostring(dmgPct) .. "%") or (tostring(dmgPct) .. "%")
            return string.format("Atual: carga base %d kg | mod. dano %s", baseKg, dmgStr)
        end
    },
    ["Aptidao Fisica"] = {
        howUp = "+0.3 XP a cada 1.2s correndo com deslocamento real pelo mapa.",
        howAffect = "Acelera a velocidade dos ataques corpo a corpo (+1% por nivel) e sustenta corridas e combates.",
        bonus = function(lvl)
            return string.format("Atual: +%d%% velocidade de golpe corpo a corpo", lvl)
        end
    },
    ["Corrida"] = {
        howUp = "+0.3 XP a cada 1.2s correndo com deslocamento real (seguindo, fugindo ou em combate).",
        howAffect = "Aumenta a velocidade real de corrida do NPC de 1.02x (nivel 0) ate 1.20x (nivel 10), sem lesao grave.",
        bonus = function(lvl)
            local mult = 1.02 + (lvl * 0.018)
            return string.format("Atual: velocidade de corrida %.2fx (+%d%%)", mult, math.floor((mult - 1.0) * 100 + 0.5))
        end
    },
    ["Agilidade"] = {
        howUp = "+0.3 XP a cada 1.2s se movimentando agachado com deslocamento real.",
        howAffect = "Aumenta a velocidade de deslocamento agachado/tatico de 1.02x (nivel 0) ate 1.20x (nivel 10).",
        bonus = function(lvl)
            local mult = 1.02 + (lvl * 0.018)
            return string.format("Atual: passo tatico/agachado %.2fx (+%d%%)", mult, math.floor((mult - 1.0) * 100 + 0.5))
        end
    },
    ["Discricao"] = {
        howUp = "+0.3 XP a cada 1.2s caminhando sem correr ou se movendo agachado.",
        howAffect = "Diminui o barulho de passos e reduz o raio em que zumbis percebem o NPC (-0.6m em pe / -0.3m agachado por nivel).",
        bonus = function(lvl)
            local standR = math.max(10.0, 18.0 - (lvl * 0.6))
            return string.format("Atual: raio sonoro em pe %.1fm (padrao 18.0m)", standR)
        end
    },
    ["Furtividade"] = {
        howUp = "+0.3 XP a cada 1.2s se movimentando agachado junto ao jogador.",
        howAffect = "Reduz drasticamente a distancia em que zumbis detectam o NPC enquanto agachado (caindo de 9.0m ate 2.5m).",
        bonus = function(lvl, skills)
            local disc = math.max(0, math.min(10, tonumber(skills and skills["Discricao"]) or 0))
            local crouchR = math.max(2.5, 9.0 - (lvl * 0.5) - (disc * 0.3))
            return string.format("Atual: raio de deteccao agachado %.1fm", crouchR)
        end
    },
    -- Combate - Corpo a Corpo
    ["Contundentes Curtos"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando contundentes curtos (martelo, chave, cassetete etc.).",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Contundentes Longos"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando contundentes longos (taco, pe-de-cabra, taco de golfe etc.).",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Lancas"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando lancas.",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Laminas Curtas"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando laminas curtas (facas, adagas, tesouras etc.).",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Laminas Longas"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando laminas longas (katana, machete etc.).",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Machados"] = {
        howUp = "+1 XP a cada golpe que acerta um zumbi usando machados.",
        howAffect = "Aumenta dano (0.55x a 1.75x), chance de critico (+3%/nv), velocidade (+2%/nv) e reduz desgaste da arma.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% critico | +%d%% vel.", 0.55 + lvl * 0.12, lvl * 3, lvl * 2)
        end
    },
    ["Manutencao"] = {
        howUp = "+1 XP a cada ataque armado (corpo a corpo ou fogo) que acerta um zumbi.",
        howAffect = "Reduz a probabilidade da arma perder durabilidade a cada ataque conectado.",
        bonus = function(lvl)
            return string.format("Atual: +%d na resistencia ao desgaste (somado a metade do nivel da arma)", lvl * 2)
        end
    },
    -- Combate - Armas de Fogo
    ["Pontaria"] = {
        howUp = "+1 XP a cada disparo com arma de fogo que acerta um zumbi (usada em extremo perigo, > 5 zumbis).",
        howAffect = "Aumenta a precisao dos disparos (+5% por nivel), alcance efetivo e dano/critico.",
        bonus = function(lvl)
            return string.format("Atual: mult. dano %.2fx | +%d%% acerto e critico", 0.70 + lvl * 0.11, lvl * 5)
        end
    },
    ["Recarga"] = {
        howUp = "Nivel definido pela ficha/profissao (sem treino automatico de recarga no momento).",
        howAffect = "Compoe a ficha de combate do NPC para futuras acoes autonomas com armas de fogo."
    },
    -- Fabricacao
    ["Culinaria"] = {
        howUp = "+0.5 XP a cada 1.5s cozinhando no fogao (+1 XP bonus ao concluir o ciclo).",
        howAffect = "Representa a experiencia culinaria do sobrevivente na cozinha (nivel 0 a 10).",
        bonus = function(lvl)
            return string.format("Atual: nivel %d/10 em Culinaria", lvl)
        end
    }
}

function LivingWorldNPC.getNpcMovementModifiers(survivorId)
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function" and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local corr = math.max(0, math.min(10, tonumber(skills["Corrida"]) or 0))
    local agil = math.max(0, math.min(10, tonumber(skills["Agilidade"]) or 0))
    local disc = math.max(0, math.min(10, tonumber(skills["Discricao"]) or 0))
    local furt = math.max(0, math.min(10, tonumber(skills["Furtividade"]) or 0))
    local weight = 80
    if survivorId and type(LivingWorldNPC.getNpcNutrition) == "function" then
        local nutrition = LivingWorldNPC.getNpcNutrition(survivorId)
        if nutrition then weight = tonumber(nutrition.weight) or weight end
    end
    local weightSpeed = 1.0
    if weight >= 120 then
        weightSpeed = 0.82
    elseif weight >= 100 then
        weightSpeed = 0.85
    elseif weight > 85 then
        weightSpeed = 0.99
    elseif weight <= 50 then
        weightSpeed = 0.82
    elseif weight <= 65 then
        weightSpeed = 0.90
    elseif weight < 75 then
        weightSpeed = 0.97
    end
    return {
        runSpeed = (1.02 + (corr * 0.018)) * weightSpeed,
        walkSpeed = (1.02 + (agil * 0.018)) * math.max(weightSpeed, 0.90),
        standAttractRadius = math.max(10.0, 18.0 - (disc * 0.6)),
        crouchAttractRadius = math.max(2.5, 9.0 - (furt * 0.5) - (disc * 0.3)),
    }
end

function LivingWorldNPC.getNpcSkillTooltip(survivorId, skillName)
    local name = tostring(skillName or "Habilidade")
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function" and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local prog = (survivorId and type(LivingWorldNPC.getNpcSkillProgress) == "function")
        and LivingWorldNPC.getNpcSkillProgress(survivorId, name)
        or { level = math.max(0, math.min(10, tonumber(skills[name]) or 0)), xp = 0, nextLevelXp = 10, isMax = false }

    local info = SKILL_DESCRIPTIONS[name]
    local howUp = info and info.howUp or "Habilidade da ficha/profissao (ainda sem treino automatico ativo em campo)."
    local howAffect = info and info.howAffect or "Compoe o perfil do sobrevivente; aguardando mecanica especifica desta categoria."

    local xpRounded = math.floor((tonumber(prog.xp) or 0) * 10 + 0.5) / 10
    local xpStr = (math.abs(xpRounded - math.floor(xpRounded)) < 0.01)
        and tostring(math.floor(xpRounded))
        or string.format("%.1f", xpRounded)
    local xpLine = prog.isMax
        and string.format("XP: %s (Nivel Maximo)", xpStr)
        or string.format("XP: %s / %d", xpStr, tonumber(prog.nextLevelXp) or 10)

    local lines = {
        string.format("<RGB:0.55,0.88,0.98> %s", xpLine),
        "<LINE> <RGB:0.95,0.86,0.45> Como upa: <RGB:0.92,0.94,0.96> " .. howUp,
        "<LINE> <RGB:0.48,0.92,0.65> Como afeta: <RGB:0.92,0.94,0.96> " .. howAffect,
    }
    if info and type(info.bonus) == "function" then
        local bonusTxt = info.bonus(prog.level or 0, skills)
        if bonusTxt and bonusTxt ~= "" then
            table.insert(lines, "<LINE> <RGB:0.75,0.84,0.96> " .. bonusTxt)
        end
    end
    return {
        title = string.format("%s (Nivel %d/10)", name, tonumber(prog.level) or 0),
        description = table.concat(lines, " ")
    }
end

function LivingWorldNPC.stepNpcMovementSkillXp(char, survivorId, st, isRunningNow, isWalkingQuietly, isCrouchingNow, cX, cY, cZ)
    if not char or not survivorId or not st or char:isDead() then return end
    local now = getNowMs()
    local curX = tonumber(cX) or tonumber(char:getX()) or 0
    local curY = tonumber(cY) or tonumber(char:getY()) or 0
    local curZ = math.floor((tonumber(cZ) or tonumber(char:getZ()) or 0) + 0.5)

    if not st.skillMoveAnchorX or not st.skillMoveAnchorY or st.skillMoveAnchorZ ~= curZ then
        st.skillMoveAnchorX = curX
        st.skillMoveAnchorY = curY
        st.skillMoveAnchorZ = curZ
        st.nextRunSkillXpMs = now + 1200
        st.nextCrouchSkillXpMs = now + 1200
        st.nextLightfootSkillXpMs = now + 1200
        return
    end

    if (not isRunningNow) and (not isWalkingQuietly) and (not isCrouchingNow) then
        st.skillMoveAnchorX = curX
        st.skillMoveAnchorY = curY
        st.skillMoveAnchorZ = curZ
        st.nextRunSkillXpMs = math.max(st.nextRunSkillXpMs or 0, now + 400)
        st.nextCrouchSkillXpMs = math.max(st.nextCrouchSkillXpMs or 0, now + 400)
        st.nextLightfootSkillXpMs = math.max(st.nextLightfootSkillXpMs or 0, now + 400)
        return
    end

    local movedSq = (curX - st.skillMoveAnchorX)^2 + (curY - st.skillMoveAnchorY)^2
    local awarded = false

    if isRunningNow and now >= (st.nextRunSkillXpMs or 0) then
        if movedSq >= (0.35 * 0.35) then
            LivingWorldNPC.addNpcSkillXp(survivorId, "Aptidao Fisica", 0.3)
            LivingWorldNPC.addNpcSkillXp(survivorId, "Corrida", 0.3)
            awarded = true
        end
        st.nextRunSkillXpMs = now + 1200
    elseif not isRunningNow then
        st.nextRunSkillXpMs = math.max(st.nextRunSkillXpMs or 0, now + 400)
    end

    if isCrouchingNow and now >= (st.nextCrouchSkillXpMs or 0) then
        if movedSq >= (0.15 * 0.15) then
            LivingWorldNPC.addNpcSkillXp(survivorId, "Agilidade", 0.3)
            LivingWorldNPC.addNpcSkillXp(survivorId, "Furtividade", 0.3)
            LivingWorldNPC.addNpcSkillXp(survivorId, "Discricao", 0.3)
            awarded = true
        end
        st.nextCrouchSkillXpMs = now + 1200
    elseif not isCrouchingNow then
        st.nextCrouchSkillXpMs = math.max(st.nextCrouchSkillXpMs or 0, now + 400)
    end

    if isWalkingQuietly and (not isRunningNow) and (not isCrouchingNow) and now >= (st.nextLightfootSkillXpMs or 0) then
        if movedSq >= (0.28 * 0.28) then
            LivingWorldNPC.addNpcSkillXp(survivorId, "Discricao", 0.3)
            awarded = true
        end
        st.nextLightfootSkillXpMs = now + 1200
    elseif (not isWalkingQuietly) or isRunningNow or isCrouchingNow then
        st.nextLightfootSkillXpMs = math.max(st.nextLightfootSkillXpMs or 0, now + 400)
    end

    if awarded then
        st.skillMoveAnchorX = curX
        st.skillMoveAnchorY = curY
        st.skillMoveAnchorZ = curZ
    end
end

return LivingWorldNPC
