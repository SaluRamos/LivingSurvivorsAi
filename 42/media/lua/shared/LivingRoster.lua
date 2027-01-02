--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/shared/LivingRoster.lua
    Descricao: Le living_npc_roster.json sincronizado pelo Bridge Server.
               Consome valores (0.00..1.00) e rotulos dos enums enviados pelo Bridge,
               sem duplicar enums no Lua.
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
    -- Regra obrigatoria: usar > 2 (nunca > 1), evitando que 1.05 vire 0.01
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

local function decodeRosterJsonSafe(raw)
    if not raw or raw == "" then return nil end
    if LivingJSON and type(LivingJSON.decode) == "function" then
        local ok, data = pcall(LivingJSON.decode, raw)
        if ok and type(data) == "table" and type(data.npcs) == "table" then
            return data.npcs, data.legacyNpcSettings
        end
    end
    return nil
end

local function normalizeNpcEntry(raw, idx)
    if type(raw) ~= "table" then return nil end
    local x = tonumber(raw.x) or 0
    local y = tonumber(raw.y) or 0
    local z = math.floor(tonumber(raw.z) or 0)
    local age = math.floor(tonumber(raw.age) or 30)
    local id = tostring(raw.id or "")
    if id == "" then id = "custom_npc_" .. tostring(idx) end
    local fullname = tostring(raw.fullname or "Sobrevivente")
    if fullname == "" then fullname = "Sobrevivente" end
    local nickname = tostring(raw.nickname or "")
    local forename = string.match(fullname, "^(%S+)") or fullname
    local surname = string.match(fullname, "^%S+%s+(.+)$") or ""
    local gender = tostring(raw.gender or "male")
    local trust = LivingRoster.normalizeScore(raw.trust, 0.5)
    local friendship = LivingRoster.normalizeScore(raw.friendship, 0.5)
    local romance = (age < 18) and 0.0 or LivingRoster.normalizeScore(raw.romance, 0.0)

    local entry = {
        id = id,
        uuid = tostring(raw.uuid or ""),
        fullname = fullname,
        nickname = nickname,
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
        trust = trust,
        friendship = friendship,
        romance = romance,
        npcRelationships = type(raw.npcRelationships) == "table" and raw.npcRelationships or {},
        trustLabel = tostring(raw.trustLabel or ""),
        friendshipLabel = tostring(raw.friendshipLabel or ""),
        romanceLabel = (age < 18) and "" or tostring(raw.romanceLabel or "")
    }
    if type(raw.professionId) == "string" and raw.professionId ~= "" then
        entry.professionId = raw.professionId
    end
    if type(raw.traits) == "table" then
        entry.traits = raw.traits
    end
    if type(raw.skills) == "table" then
        entry.skills = raw.skills
    end
    if type(raw.visual) == "table" then
        entry.visual = raw.visual
    end
    if type(raw.startingInventory) == "table" then
        entry.startingInventory = raw.startingInventory
    end
    return entry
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
                    local decoded, legacyNpcSettings = decodeRosterJsonSafe(raw)
                    if type(decoded) == "table" then
                        LivingRoster.legacyNpcSettings = legacyNpcSettings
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

return LivingRoster
