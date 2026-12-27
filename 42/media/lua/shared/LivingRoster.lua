--[[
    Living Survivors AI (Fork) - Build 42
    Arquivo: 42/media/lua/shared/LivingRoster.lua
    Descricao: Fonte unica de verdade para os NPCs customizados vindos de living_npc_roster.json
               (gerado pelo LivingSurvivorsAI-Bridge).
               - Normaliza trust/friendship/romance em 0.00..1.00 (regra > 2 => /100).
               - Trava romance em 0.00 para age < 18.
               - Atribui frequencia de radio dinamica por NPC (sem depender da campanha 102.2 MHz).
--]]

pcall(require, "LivingJSON")

LivingRoster = LivingRoster or {}
LivingRoster.ROSTER_FILE = "living_npc_roster.json"
LivingRoster.CALL_TRUST_THRESHOLD = 0.55
LivingRoster._cache = nil
LivingRoster._cacheById = nil
LivingRoster._cacheTime = 0

function LivingRoster.normalizeScore(val, fallback)
    local fb = tonumber(fallback)
    if fb == nil then fb = 0.5 end
    local num = tonumber(val)
    if num == nil then return fb end
    -- Regra critica: usar > 2 (nunca > 1), evitando que 1.05 vire 0.01!
    if num > 2 then
        num = num / 100.0
    end
    if num < 0 then num = 0 end
    if num > 1 then num = 1 end
    return math.floor(num * 100 + 0.5) / 100
end

function LivingRoster.normalizeDelta(val)
    local num = tonumber(val)
    if num == nil or num == 0 then return 0 end
    -- Se vier inteiro legado (-15..+15), converte para escala 0..1
    if math.abs(num) > 2 then
        num = num / 100.0
    end
    if num < -0.10 then num = -0.10 end
    if num > 0.10 then num = 0.10 end
    return math.floor(num * 100 + 0.5) / 100
end

function LivingRoster.clampUnit(val)
    local num = tonumber(val) or 0
    if num < 0 then num = 0 end
    if num > 1 then num = 1 end
    return math.floor(num * 100 + 0.5) / 100
end

function LivingRoster.isFemaleGender(gender)
    local g = string.lower(tostring(gender or ""))
    return string.sub(g, 1, 1) == "f"
end

function LivingRoster.getFrequencyForIndex(idx, rawFreq)
    local f = tonumber(rawFreq)
    if f and f >= 88000 and f <= 108000 then
        f = math.floor(f)
    else
        f = 100100 + ((tonumber(idx) or 1) - 1) * 200
        if f > 107900 then f = 100100 + (((tonumber(idx) or 1) - 1) % 39) * 200 end
    end
    local fNum = string.format("%.1f", f / 1000.0)
    return f, fNum, fNum .. " MHz"
end

local function decodeRosterJsonSafe(raw)
    if not raw or raw == "" then return nil end
    if LivingJSON and type(LivingJSON.decode) == "function" then
        local ok, data = pcall(LivingJSON.decode, raw)
        if ok and type(data) == "table" and type(data.npcs) == "table" then
            return data.npcs
        end
    end
    -- Fallback simples caso LivingJSON falhe ou nao esteja disponivel
    local npcs = {}
    for objStr in string.gmatch(raw, "{[^{}]+}") do
        local x = tonumber(string.match(objStr, '"x"%s*:%s*(-?%d+)'))
        local y = tonumber(string.match(objStr, '"y"%s*:%s*(-?%d+)'))
        if x and y then
            local z = tonumber(string.match(objStr, '"z"%s*:%s*(-?%d+)')) or 0
            local age = tonumber(string.match(objStr, '"age"%s*:%s*(%d+)')) or 30
            table.insert(npcs, {
                id = string.match(objStr, '"id"%s*:%s*"([^"]*)"') or "",
                fullname = string.match(objStr, '"fullname"%s*:%s*"([^"]*)"') or "Sobrevivente",
                gender = string.match(objStr, '"gender"%s*:%s*"([^"]*)"') or "Masculino",
                age = age,
                profession = string.match(objStr, '"profession"%s*:%s*"([^"]*)"') or "Sobrevivente",
                town = string.match(objStr, '"town"%s*:%s*"([^"]*)"') or "Knox Country",
                street = string.match(objStr, '"street"%s*:%s*"([^"]*)"') or "",
                x = x,
                y = y,
                z = z,
                freq = tonumber(string.match(objStr, '"freq"%s*:%s*(%d+)')),
                trust = tonumber(string.match(objStr, '"trust"%s*:%s*([%d%.]+)')) or 0.5,
                friendship = tonumber(string.match(objStr, '"friendship"%s*:%s*([%d%.]+)')) or 0.5,
                romance = tonumber(string.match(objStr, '"romance"%s*:%s*([%d%.]+)')) or 0.0
            })
        end
    end
    return npcs
end

local function normalizeNpcEntry(raw, idx)
    if type(raw) ~= "table" then return nil end
    local x = tonumber(raw.x)
    local y = tonumber(raw.y)
    if not x or not y then return nil end
    local z = math.floor(tonumber(raw.z) or 0)
    local age = math.floor(tonumber(raw.age) or 30)
    local id = tostring(raw.id or "")
    if id == "" then id = "custom_npc_" .. tostring(idx) end
    local fullname = tostring(raw.fullname or "Sobrevivente")
    if fullname == "" then fullname = "Sobrevivente" end
    local forename = string.match(fullname, "^(%S+)") or fullname
    local surname = string.match(fullname, "^%S+%s+(.+)$") or ""
    local gender = tostring(raw.gender or "Masculino")
    local freq, freqNumber, freqText = LivingRoster.getFrequencyForIndex(idx, raw.freq)
    local trust = LivingRoster.normalizeScore(raw.trust, 0.5)
    local friendship = LivingRoster.normalizeScore(raw.friendship, 0.5)
    local romance = (age < 18) and 0.0 or LivingRoster.normalizeScore(raw.romance, 0.0)

    return {
        id = id,
        fullname = fullname,
        forename = forename,
        surname = surname,
        gender = gender,
        isFemale = LivingRoster.isFemaleGender(gender),
        age = age,
        profession = tostring(raw.profession or "Sobrevivente"),
        town = tostring(raw.town or "Knox Country"),
        street = tostring(raw.street or ""),
        x = math.floor(x),
        y = math.floor(y),
        z = z,
        freq = freq,
        freqNumber = freqNumber,
        freqText = freqText,
        presetName = "Canal " .. forename .. " (" .. freqNumber .. ")",
        trust = trust,
        friendship = friendship,
        romance = romance
    }
end

function LivingRoster.reload()
    local candidates = {
        LivingRoster.ROSTER_FILE,
        "livingsurvivorsai/" .. LivingRoster.ROSTER_FILE,
        "livingsurvivorsai_dev/" .. LivingRoster.ROSTER_FILE
    }
    local rawList = {}
    if type(getFileReader) == "function" then
        for _, rel in ipairs(candidates) do
            local ok, reader = pcall(getFileReader, rel, false)
            if ok and reader then
                local chunks = {}
                while true do
                    local line = reader:readLine()
                    if line == nil then break end
                    table.insert(chunks, line)
                end
                pcall(function() reader:close() end)
                local raw = table.concat(chunks, "\n")
                if raw ~= "" then
                    local decoded = decodeRosterJsonSafe(raw)
                    if type(decoded) == "table" then
                        rawList = decoded
                        break
                    end
                end
            end
        end
    end

    local list = {}
    local byId = {}
    for idx, entry in ipairs(rawList) do
        local norm = normalizeNpcEntry(entry, idx)
        if norm then
            table.insert(list, norm)
            byId[norm.id] = norm
        end
    end

    LivingRoster._cache = list
    LivingRoster._cacheById = byId
    LivingRoster._cacheTime = os.time and os.time() or 0
    return list
end

function LivingRoster.getNpcs(forceReload)
    local now = os.time and os.time() or 0
    if forceReload or not LivingRoster._cache or (now - (LivingRoster._cacheTime or 0) >= 5) then
        return LivingRoster.reload()
    end
    return LivingRoster._cache
end

function LivingRoster.getNpcById(npcId)
    if not npcId then return nil end
    local list = LivingRoster.getNpcs(false)
    if LivingRoster._cacheById and LivingRoster._cacheById[npcId] then
        return LivingRoster._cacheById[npcId]
    end
    local lowerId = string.lower(tostring(npcId))
    for _, npc in ipairs(list) do
        if string.lower(npc.id) == lowerId or string.lower(npc.fullname) == lowerId then
            return npc
        end
    end
    return nil
end

function LivingRoster.getFirstNpc()
    local list = LivingRoster.getNpcs(false)
    return list[1]
end

function LivingRoster.getNpcByFrequency(freq)
    local f = tonumber(freq)
    if not f then return nil end
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        if tonumber(npc.freq) == f then
            return npc
        end
    end
    return nil
end

function LivingRoster.getRadioMetaForNpc(npc)
    if not npc then return nil end
    local shortName = npc.forename or npc.fullname or "NPC"
    return {
        id = npc.id,
        name = npc.fullname,
        shortBtnLabel = tostring(npc.freqNumber or "100.1") .. " " .. tostring(shortName),
        freq = npc.freq,
        freqNumber = npc.freqNumber,
        freqText = npc.freqText,
        presetName = npc.presetName
    }
end

function LivingRoster.getTrustScore(survivor)
    if not survivor then return 0.5 end
    if type(survivor.trustScore) == "number" then
        return LivingRoster.normalizeScore(survivor.trustScore, 0.5)
    end
    if type(survivor.trust) == "table" and survivor.trust.playerLevel ~= nil then
        return LivingRoster.normalizeScore(survivor.trust.playerLevel, 0.5)
    end
    if type(survivor.trust) == "number" then
        return LivingRoster.normalizeScore(survivor.trust, 0.5)
    end
    return 0.5
end

function LivingRoster.getFriendshipScore(survivor)
    if not survivor then return 0.5 end
    if type(survivor.friendshipScore) == "number" then
        return LivingRoster.normalizeScore(survivor.friendshipScore, 0.5)
    end
    if type(survivor.friendship) == "number" then
        return LivingRoster.normalizeScore(survivor.friendship, 0.5)
    end
    return 0.5
end

function LivingRoster.getRomanceScore(survivor)
    if not survivor then return 0.0 end
    local age = tonumber(survivor.age) or 30
    if age < 18 then return 0.0 end
    if type(survivor.romanceScore) == "number" then
        return LivingRoster.normalizeScore(survivor.romanceScore, 0.0)
    end
    if type(survivor.romance) == "number" then
        return LivingRoster.normalizeScore(survivor.romance, 0.0)
    end
    return 0.0
end

function LivingRoster.canAnswerCalls(survivor)
    return LivingRoster.getTrustScore(survivor) >= LivingRoster.CALL_TRUST_THRESHOLD
end

function LivingRoster.applyDeltas(survivor, trustDelta, friendshipDelta, romanceDelta)
    if not survivor then
        return { trustDelta = 0, friendshipDelta = 0, romanceDelta = 0, trust = 0.5, friendship = 0.5, romance = 0 }
    end
    local td = LivingRoster.normalizeDelta(trustDelta)
    local fd = LivingRoster.normalizeDelta(friendshipDelta)
    local age = tonumber(survivor.age) or 30
    local rd = (age < 18) and 0 or LivingRoster.normalizeDelta(romanceDelta)

    local newTrust = LivingRoster.clampUnit(LivingRoster.getTrustScore(survivor) + td)
    local newFriend = LivingRoster.clampUnit(LivingRoster.getFriendshipScore(survivor) + fd)
    local newRomance = (age < 18) and 0.0 or LivingRoster.clampUnit(LivingRoster.getRomanceScore(survivor) + rd)

    survivor.trustScore = newTrust
    survivor.friendshipScore = newFriend
    survivor.romanceScore = newRomance
    survivor.trust = survivor.trust or {}
    if type(survivor.trust) == "table" then
        survivor.trust.playerLevel = math.floor(newTrust * 100 + 0.5)
    end

    return {
        trustDelta = td,
        friendshipDelta = fd,
        romanceDelta = rd,
        trust = newTrust,
        friendship = newFriend,
        romance = newRomance
    }
end

return LivingRoster
