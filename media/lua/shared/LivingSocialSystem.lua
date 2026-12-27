--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingSocialSystem.lua
    Descricao: Etapa 4 - RelationshipSystem e SocialMemory persistentes no ModData.
               Armazena afinidade, confianca, tensao, tom e memorias sociais
               resumidas entre pares de NPCs aliados.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "LivingQuestState"

LivingSocialSystem = LivingSocialSystem or {}
LivingSocialSystem.RelationshipSystem = LivingSocialSystem.RelationshipSystem or {}
LivingSocialSystem.SocialMemory = LivingSocialSystem.SocialMemory or {}

local MAX_MEMORIES_PER_PAIR = 8

local SURVIVOR_LABELS = {
    survivor_clementine_01 = "Clarice",
    survivor_kenny_01      = "Frank",
    survivor_glenn_01      = "Daniel",
    survivor_maggie_01     = "Hannah",
    survivor_rick_01       = "Marcus Vance"
}

local DEFAULT_PAIR_PROFILES = {
    ["survivor_glenn_01|survivor_maggie_01"]      = { affinity = 88, trust = 92, tension = 4,  tone = "casal_unido" },
    ["survivor_clementine_01|survivor_kenny_01"]  = { affinity = 62, trust = 70, tension = 8,  tone = "protetor" },
    ["survivor_clementine_01|survivor_maggie_01"] = { affinity = 66, trust = 72, tension = 5,  tone = "carinho_materno" },
    ["survivor_clementine_01|survivor_glenn_01"]  = { affinity = 60, trust = 68, tension = 5,  tone = "irmao_mais_velho" },
    ["survivor_clementine_01|survivor_rick_01"]   = { affinity = 58, trust = 74, tension = 6,  tone = "mentor_protetor" },
    ["survivor_kenny_01|survivor_rick_01"]        = { affinity = 42, trust = 58, tension = 22, tone = "respeito_tenso" },
    ["survivor_glenn_01|survivor_kenny_01"]       = { affinity = 48, trust = 60, tension = 12, tone = "camaradagem" },
    ["survivor_kenny_01|survivor_maggie_01"]      = { affinity = 46, trust = 58, tension = 12, tone = "respeito" },
    ["survivor_glenn_01|survivor_rick_01"]        = { affinity = 55, trust = 68, tension = 8,  tone = "lealdade" },
    ["survivor_maggie_01|survivor_rick_01"]       = { affinity = 56, trust = 70, tension = 8,  tone = "alianca_firme" }
}

function LivingSocialSystem.normalizeId(id)
    local s = tostring(id or "")
    if s == "survivor_elena_01" then return "survivor_clementine_01" end
    return s
end

function LivingSocialSystem.makePairKey(idA, idB)
    local a = LivingSocialSystem.normalizeId(idA)
    local b = LivingSocialSystem.normalizeId(idB)
    if a < b then return a .. "|" .. b end
    return b .. "|" .. a
end

function LivingSocialSystem.getSocialStore()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if not qData then return nil end
    if type(qData.socialData) ~= "table" then qData.socialData = {} end
    local sd = qData.socialData
    if type(sd.lastGlobalTalkHour) ~= "number" then sd.lastGlobalTalkHour = -999 end
    if type(sd.pairLastTalkHour) ~= "table" then sd.pairLastTalkHour = {} end
    if type(sd.relationships) ~= "table" then sd.relationships = {} end
    if type(sd.memories) ~= "table" then sd.memories = {} end
    if type(sd.lastTopics) ~= "table" then sd.lastTopics = {} end
    return sd
end

local function clamp(val, minV, maxV)
    local n = tonumber(val) or 0
    if n < minV then return minV end
    if n > maxV then return maxV end
    return n
end

local function computeDynamicTone(rel, defaultTone)
    local aff = tonumber(rel.affinity) or 40
    local ten = tonumber(rel.tension) or 10
    if ten >= 60 then return "desconfianca_e_atrito" end
    if ten >= 38 then return "discordancia_tensa" end
    if aff >= 80 then return defaultTone or "alianca_muito_forte" end
    if aff >= 55 then return defaultTone or "amizade_e_protecao" end
    if aff <= 0 then return "desconfianca" end
    return defaultTone or "camaradagem"
end

function LivingSocialSystem.RelationshipSystem.getRelationship(idA, idB)
    local pairKey = LivingSocialSystem.makePairKey(idA, idB)
    local def = DEFAULT_PAIR_PROFILES[pairKey] or { affinity = 40, trust = 55, tension = 12, tone = "amizade" }
    local sd = LivingSocialSystem.getSocialStore()
    if not sd then
        return {
            affinity = def.affinity,
            trust = def.trust,
            tension = def.tension,
            tone = def.tone,
            interactionsCount = 0
        }
    end
    if type(sd.relationships[pairKey]) ~= "table" then
        sd.relationships[pairKey] = {
            affinity = def.affinity,
            trust = def.trust,
            tension = def.tension,
            tone = def.tone,
            interactionsCount = 0
        }
    end
    return sd.relationships[pairKey]
end

function LivingSocialSystem.RelationshipSystem.applyDelta(idA, idB, affinityDelta, tensionDelta)
    local pairKey = LivingSocialSystem.makePairKey(idA, idB)
    local rel = LivingSocialSystem.RelationshipSystem.getRelationship(idA, idB)
    local dAff = clamp(math.floor((tonumber(affinityDelta) or 0) + 0.5), -8, 8)
    local dTen = clamp(math.floor((tonumber(tensionDelta) or 0) + 0.5), -8, 8)

    rel.affinity = clamp((tonumber(rel.affinity) or 40) + dAff, -100, 100)
    rel.tension = clamp((tonumber(rel.tension) or 10) + dTen, 0, 100)
    local trustShift = math.floor((dAff * 0.5) - (dTen * 0.35))
    rel.trust = clamp((tonumber(rel.trust) or 55) + trustShift, 0, 100)
    rel.interactionsCount = (tonumber(rel.interactionsCount) or 0) + 1

    local def = DEFAULT_PAIR_PROFILES[pairKey]
    rel.tone = computeDynamicTone(rel, def and def.tone or nil)
    return rel
end

function LivingSocialSystem.SocialMemory.addMemory(idA, idB, summaryText, eventType)
    local txt = tostring(summaryText or "")
    txt = string.gsub(txt, "^%s*(.-)%s*$", "%1")
    if txt == "" then return false end

    local sd = LivingSocialSystem.getSocialStore()
    if not sd then return false end

    local pairKey = LivingSocialSystem.makePairKey(idA, idB)
    if type(sd.memories[pairKey]) ~= "table" then
        sd.memories[pairKey] = {}
    end

    local list = sd.memories[pairKey]
    local worldHours = (LivingQuestState and type(LivingQuestState.getWorldHours) == "function" and LivingQuestState.getWorldHours()) or 0
    local dayNum = math.max(1, math.floor(worldHours / 24.0) + 1)
    local entry = "Dia " .. tostring(dayNum) .. ": " .. txt

    -- Evita duplicacao da ultima memoria identica
    if #list > 0 and list[#list] == entry then
        return false
    end

    table.insert(list, entry)
    while #list > MAX_MEMORIES_PER_PAIR do
        table.remove(list, 1)
    end
    return true
end

function LivingSocialSystem.SocialMemory.getRecentMemories(idA, idB, maxCount)
    local sd = LivingSocialSystem.getSocialStore()
    if not sd then return {} end
    local pairKey = LivingSocialSystem.makePairKey(idA, idB)
    local list = sd.memories[pairKey]
    if type(list) ~= "table" or #list == 0 then return {} end

    local limit = tonumber(maxCount) or 3
    local out = {}
    local startIdx = math.max(1, #list - limit + 1)
    for i = startIdx, #list do
        table.insert(out, tostring(list[i]))
    end
    return out
end

-- Monta resumo compacto dos relacionamentos e memorias sociais de um NPC para injetar na IA
function LivingSocialSystem.getSummaryForSurvivor(survivorId)
    local myId = LivingSocialSystem.normalizeId(survivorId)
    local sd = LivingSocialSystem.getSocialStore()
    if not sd then return "" end

    local parts = {}
    for otherId, otherName in pairs(SURVIVOR_LABELS) do
        if otherId ~= myId then
            local pairKey = LivingSocialSystem.makePairKey(myId, otherId)
            local rel = sd.relationships[pairKey]
            local mems = sd.memories[pairKey]
            if rel and (tonumber(rel.interactionsCount) or 0) > 0 then
                local lastMem = (type(mems) == "table" and #mems > 0) and (" [" .. tostring(mems[#mems]) .. "]") or ""
                table.insert(parts, otherName .. " (afinidade:" .. tostring(rel.affinity) .. ", tom:" .. tostring(rel.tone) .. ")" .. lastMem)
            end
        end
    end

    if #parts == 0 then
        return "Sem memorias de conversas espontaneas recentes ainda"
    end
    return table.concat(parts, "; ")
end
