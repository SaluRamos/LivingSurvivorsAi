--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingPsychology.lua
    Descricao: Motor de Psicologia Humana, Sentimentos, Valores e Discordancia.
               Garante que cada NPC tenha vontade propria, estresse, moral, medo,
               teimosia, empatia, coragem e possa questionar, debater, negociar
               ou recusar ordens imprudentes em vez de imitar/aceitar tudo.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "LivingQuestState"

LivingPsychology = LivingPsychology or {}

local BASE_PSYCHOLOGY = {
    survivor_clementine_01 = {
        -- Estados dinamicos (0..100)
        stress = 28,
        morale = 64,
        fear = 32,
        energy = 75,
        -- Tracos fixos de personalidade humana (0..100)
        stubbornness = 58,
        empathy = 90,
        courage = 54,
        independence = 56,
        -- Valores e limites pessoais (o que faz ela discordar de verdade!)
        values = "Valoriza honestidade e compaixao; nao gosta de ser tratada como bebe nem deixada sozinha no escuro; questiona planos crueis ou arriscados demais; tem opinioes proprias de garota inteligente de 12 anos."
    },
    survivor_kenny_01 = {
        stress = 38,
        morale = 58,
        fear = 16,
        energy = 78,
        stubbornness = 84,
        empathy = 60,
        courage = 82,
        independence = 82,
        values = "Muito cabeca-dura e franco; detesta receber ordens autoritarias sem explicacao; discorda de planos covardes ou suicidas sem municao; protege a Clarice acima de tudo mas debate forte com o lider."
    },
    survivor_glenn_01 = {
        stress = 26,
        morale = 68,
        fear = 24,
        energy = 82,
        stubbornness = 50,
        empathy = 82,
        courage = 70,
        independence = 66,
        values = "Pragmatico, agil e atento a rotas de fuga; discorda de enfrentar hordas de frente sem plano B; coloca a seguranca da Hannah em primeiro lugar e questiona riscos desnecessarios com humor ironico."
    },
    survivor_maggie_01 = {
        stress = 30,
        morale = 65,
        fear = 20,
        energy = 76,
        stubbornness = 68,
        empathy = 92,
        courage = 74,
        independence = 70,
        values = "Medica firme e protetora; recusa avancar para combate quando alguem do grupo ou o lider esta ferido/sangrando; cobra descanso, comida e cuidado com a Clarice; nao aceita imprudencia."
    },
    survivor_rick_01 = {
        stress = 32,
        morale = 66,
        fear = 12,
        energy = 80,
        stubbornness = 74,
        empathy = 75,
        courage = 88,
        independence = 80,
        values = "Ex-xerife e braco direito do lider; respeita o jogador mas age como segunda autoridade real: questiona taticas falhas, alerta sobre perigos noturnos/hordas e exige justificativa solida antes de arriscar o grupo."
    }
}

local function clamp(val, minV, maxV)
    local n = tonumber(val) or 0
    if n < minV then return minV end
    if n > maxV then return maxV end
    return n
end

function LivingPsychology.normalizeId(id)
    local s = tostring(id or "survivor_clementine_01")
    if s == "survivor_elena_01" then return "survivor_clementine_01" end
    return s
end

function LivingPsychology.getProfile(survivorId)
    local sId = LivingPsychology.normalizeId(survivorId)
    local base = BASE_PSYCHOLOGY[sId] or BASE_PSYCHOLOGY.survivor_clementine_01
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if not qData then
        return {
            stress = base.stress, morale = base.morale, fear = base.fear, energy = base.energy,
            stubbornness = base.stubbornness, empathy = base.empathy, courage = base.courage, independence = base.independence,
            values = base.values, feelings = {}, lastDisagreeTurn = 0, turnCounter = 0
        }
    end

    if type(qData.psychologyData) ~= "table" then
        qData.psychologyData = {}
    end
    if type(qData.psychologyData[sId]) ~= "table" then
        qData.psychologyData[sId] = {
            stress = base.stress,
            morale = base.morale,
            fear = base.fear,
            energy = base.energy,
            stubbornness = base.stubbornness,
            empathy = base.empathy,
            courage = base.courage,
            independence = base.independence,
            values = base.values,
            feelings = {},
            lastDisagreeTurn = 0,
            turnCounter = 0
        }
    end
    local prof = qData.psychologyData[sId]
    if type(prof.feelings) ~= "table" then prof.feelings = {} end
    if not prof.values then prof.values = base.values end
    return prof
end

-- Atualiza estresse, medo, moral e energia conforme a realidade fisica do mundo 3D
function LivingPsychology.syncFromWorldState(survivor, player, zombiesNear, isNight, isRaining)
    if not survivor then return nil end
    local prof = LivingPsychology.getProfile(survivor.id)
    local n = survivor.needs or { hunger = 35, thirst = 30, fatigue = 30, health = 95 }
    local hp = tonumber(n.health) or 95
    local hunger = tonumber(n.hunger) or 35
    local thirst = tonumber(n.thirst) or 30
    local fatigue = tonumber(n.fatigue) or 30
    local zCount = tonumber(zombiesNear) or 0

    -- Calcula alvos organicos para medo e energia
    local targetFear = 12
    if zCount >= 5 then targetFear = 82
    elseif zCount >= 2 then targetFear = 54
    elseif zCount == 1 then targetFear = 32 end
    if isNight then targetFear = targetFear + 14 end
    if hp < 60 then targetFear = targetFear + 18 end
    -- Coragem reduz medo efetivo
    targetFear = clamp(targetFear - math.floor((tonumber(prof.courage) or 60) * 0.28), 5, 98)

    local targetStress = 20
    if hunger >= 65 then targetStress = targetStress + 18 end
    if thirst >= 65 then targetStress = targetStress + 20 end
    if hp < 70 then targetStress = targetStress + 22 end
    if isRaining then targetStress = targetStress + 8 end
    if zCount >= 3 then targetStress = targetStress + 20 end

    -- Convergencia suave para nao dar saltos bruscos
    prof.fear = clamp(math.floor(((tonumber(prof.fear) or 25) * 0.65) + (targetFear * 0.35)), 0, 100)
    prof.stress = clamp(math.floor(((tonumber(prof.stress) or 30) * 0.75) + (targetStress * 0.25)), 0, 100)
    prof.energy = clamp(100 - fatigue, 10, 100)

    local targetMorale = 65
    if hp < 60 or hunger >= 75 or thirst >= 75 then targetMorale = 35 end
    if (tonumber(prof.stress) or 30) >= 70 then targetMorale = targetMorale - 18 end
    prof.morale = clamp(math.floor(((tonumber(prof.morale) or 65) * 0.80) + (targetMorale * 0.20)), 5, 100)

    return prof
end

function LivingPsychology.applyInteractionFeedback(survivorId, stressDelta, moraleDelta, disagreed, feelingNote)
    local prof = LivingPsychology.getProfile(survivorId)
    prof.turnCounter = (tonumber(prof.turnCounter) or 0) + 1
    local dS = clamp(math.floor((tonumber(stressDelta) or 0) + 0.5), -15, 15)
    local dM = clamp(math.floor((tonumber(moraleDelta) or 0) + 0.5), -15, 15)

    prof.stress = clamp((tonumber(prof.stress) or 30) + dS, 0, 100)
    prof.morale = clamp((tonumber(prof.morale) or 65) + dM, 5, 100)

    if disagreed == true then
        prof.lastDisagreeTurn = prof.turnCounter
    end

    if feelingNote and type(feelingNote) == "string" then
        local clean = string.gsub(feelingNote, "^%s*(.-)%s*$", "%1")
        if clean ~= "" then
            table.insert(prof.feelings, clean)
            while #prof.feelings > 5 do
                table.remove(prof.feelings, 1)
            end
        end
    end
    return prof
end

function LivingPsychology.getMoodLabelPT(prof)
    if not prof then return "Equilibrado" end
    local stress = tonumber(prof.stress) or 30
    local fear = tonumber(prof.fear) or 20
    local morale = tonumber(prof.morale) or 65
    local stub = tonumber(prof.stubbornness) or 55

    if fear >= 68 then return "Assustado / Alerta" end
    if stress >= 72 then return "Irritado / Estressado" end
    if morale <= 32 then return "Desanimado / Cansado" end
    if stress >= 50 and stub >= 65 then return ("Teimoso / Cr" .. string.char(237) .. "tico") end
    if morale >= 75 and stress <= 35 then return "Confiante / Firme" end
    return ("Reflexivo / Opini" .. string.char(227) .. "o Pr" .. string.char(243) .. "pria")
end

-- Calcula a postura humana atual do NPC (COOPERATIVE, SKEPTICAL, PUSHBACK ou REFUSING)
-- para que ele NAO seja um boneco que aceita e imita tudo!
function LivingPsychology.buildTelemetry(survivor, player, zombiesNear, isNight, isRaining)
    if not survivor then return nil end
    local prof = LivingPsychology.syncFromWorldState(survivor, player, zombiesNear, isNight, isRaining)
    if not prof then return nil end

    local trust = (survivor.trust and tonumber(survivor.trust.playerLevel)) or 55
    local n = survivor.needs or { hunger = 35, thirst = 30, health = 95 }
    local hp = tonumber(n.health) or 95
    local hunger = tonumber(n.hunger) or 35
    local thirst = tonumber(n.thirst) or 30
    local stress = tonumber(prof.stress) or 30
    local fear = tonumber(prof.fear) or 20
    local morale = tonumber(prof.morale) or 65
    local stub = tonumber(prof.stubbornness) or 55
    local indep = tonumber(prof.independence) or 60

    local stance = "OPINIONATED_ALLY"
    local stanceReason = "Tem opiniao propria e personalidade humana; pode concordar, discordar ou sugerir alternativas sem imitar o jogador."

    local turnsSinceDisagree = (tonumber(prof.turnCounter) or 0) - (tonumber(prof.lastDisagreeTurn) or 0)

    if hp < 50 or hunger >= 80 or thirst >= 80 or stress >= 78 then
        stance = "PUSHBACK_OR_REFUSE"
        stanceReason = "Esta no limite fisico/emocional (ferido, com fome/sede ou muito estressado). Pode recusar ordens arriscadas e exigir cuidado/descanso primeiro!"
    elseif fear >= 70 and (tonumber(zombiesNear) or 0) >= 3 then
        stance = "SCARED_PUSHBACK"
        stanceReason = "Esta com muito medo por causa de infectados por perto; pode questionar ou recusar ordens que parecam perigosas demais."
    elseif trust < 55 or stress >= 55 or (stub >= 70 and turnsSinceDisagree >= 2) then
        stance = "SKEPTICAL_DEBATE"
        stanceReason = "Esta critico e com a teimosia alta; deve questionar a ideia do jogador, apontar falhas ou propor outro plano em vez de apenas dizer sim."
    elseif indep >= 55 and turnsSinceDisagree >= 3 then
        stance = "INDEPENDENT_COUNTERPOINT"
        stanceReason = "Faz tempo que concorda demais; nesta conversa traga um contraponto, duvida sincera, opiniao diferente ou humor proprio para soar 100% humano!"
    end

    return {
        stress = stress,
        morale = morale,
        fear = fear,
        energy = tonumber(prof.energy) or 75,
        stubbornness = stub,
        empathy = tonumber(prof.empathy) or 70,
        courage = tonumber(prof.courage) or 65,
        independence = indep,
        moodLabel = LivingPsychology.getMoodLabelPT(prof),
        stance = stance,
        stanceReason = stanceReason,
        values = prof.values or "",
        recentFeelings = (#prof.feelings > 0) and table.concat(prof.feelings, " | ") or "nenhum atrito recente"
    }
end
