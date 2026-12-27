--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/shared/LivingRelationshipEnums.lua
    Descricao: Cache local da lista de enums de relacionamento fornecida pelo Bridge.
               Ao iniciar o mapa, baixa uma unica vez via IPC (living_relationship_enums.json)
               e resolve localmente todos os rotulos ao arrastar sliders, sem duplicar enums
               em codigo Lua e sem consultar o servidor continuamente.
--]]

pcall(require, "LivingJSON")

LivingRelationshipEnums = LivingRelationshipEnums or {}
LivingRelationshipEnums.ENUMS_FILE = "living_relationship_enums.json"
LivingRelationshipEnums.REQUEST_FILE = "living_enum_request.json"
LivingRelationshipEnums.MODDATA_KEY = "LivingSurvivorsAI_EnumsCache_v1"

LivingRelationshipEnums._catalog = LivingRelationshipEnums._catalog or nil
LivingRelationshipEnums._downloadedFromBridge = LivingRelationshipEnums._downloadedFromBridge == true
LivingRelationshipEnums._lastRequestMs = LivingRelationshipEnums._lastRequestMs or 0
LivingRelationshipEnums._lastReadAttemptMs = LivingRelationshipEnums._lastReadAttemptMs or 0

local CANDIDATE_FILES = {
    LivingRelationshipEnums.ENUMS_FILE,
    "livingsurvivorsai_fork/" .. LivingRelationshipEnums.ENUMS_FILE,
    "livingsurvivorsai/" .. LivingRelationshipEnums.ENUMS_FILE,
    "livingsurvivorsai_dev/" .. LivingRelationshipEnums.ENUMS_FILE
}

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return (os.time and os.time() or 0) * 1000
end

local function normalizeScoreLocal(val, fallback)
    local fb = tonumber(fallback)
    if fb == nil then fb = 0.0 end
    local num = tonumber(val)
    if num == nil then return fb end
    if num > 2 then
        num = num / 100.0
    end
    if num < 0 then num = 0 end
    if num > 1 then num = 1 end
    return math.floor(num * 100 + 0.5) / 100
end

local function normalizeLevelList(rawList)
    if type(rawList) ~= "table" or #rawList == 0 then return nil end
    local out = {}
    for idx, entry in ipairs(rawList) do
        if type(entry) == "table" then
            local label = tostring(entry.label or "")
            local enumName = tostring(entry.enumName or "")
            if label ~= "" or enumName ~= "" then
                table.insert(out, {
                    level = tonumber(entry.level) or idx,
                    minScore = tonumber(entry.minScore),
                    maxScore = tonumber(entry.maxScore),
                    enumName = enumName,
                    label = label ~= "" and label or enumName,
                    signed = tonumber(entry.signed),
                    zone = entry.zone and tostring(entry.zone) or nil,
                    answersCalls = (entry.answersCalls == true)
                })
            end
        end
    end
    if #out == 0 then return nil end
    table.sort(out, function(a, b)
        return (tonumber(a.level) or 0) < (tonumber(b.level) or 0)
    end)
    return out
end

local function normalizeCatalog(raw)
    if type(raw) ~= "table" then return nil end
    local trust = normalizeLevelList(raw.trust)
    local friendship = normalizeLevelList(raw.friendship)
    local romance = normalizeLevelList(raw.romance)
    if not trust or not friendship or not romance then
        return nil
    end
    return {
        version = tonumber(raw.version) or 1,
        updatedAt = tostring(raw.updatedAt or ""),
        callTrustThreshold = tonumber(raw.callTrustThreshold) or 0.55,
        minorRomanceMaxAge = tonumber(raw.minorRomanceMaxAge) or 18,
        trust = trust,
        friendship = friendship,
        romance = romance
    }
end

local function saveToModData(catalog)
    if not catalog or not ModData or type(ModData.getOrCreate) ~= "function" then return end
    local ok, root = pcall(ModData.getOrCreate, LivingRelationshipEnums.MODDATA_KEY)
    if ok and type(root) == "table" then
        root.catalog = catalog
    end
end

local function restoreFromModData()
    if LivingRelationshipEnums._catalog then return true end
    if not ModData or type(ModData.getOrCreate) ~= "function" then return false end
    local ok, root = pcall(ModData.getOrCreate, LivingRelationshipEnums.MODDATA_KEY)
    if ok and type(root) == "table" and type(root.catalog) == "table" then
        local norm = normalizeCatalog(root.catalog)
        if norm then
            LivingRelationshipEnums._catalog = norm
            return true
        end
    end
    return false
end

function LivingRelationshipEnums.isReady()
    return type(LivingRelationshipEnums._catalog) == "table"
end

function LivingRelationshipEnums.isDownloaded()
    return LivingRelationshipEnums._downloadedFromBridge == true
end

function LivingRelationshipEnums.tryReadFromIpc()
    if type(getFileReader) ~= "function" or not LivingJSON or type(LivingJSON.decode) ~= "function" then
        return false
    end

    for _, rel in ipairs(CANDIDATE_FILES) do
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
                local okDec, decoded = pcall(LivingJSON.decode, raw)
                if okDec then
                    local catalog = normalizeCatalog(decoded)
                    if catalog then
                        LivingRelationshipEnums._catalog = catalog
                        LivingRelationshipEnums._downloadedFromBridge = true
                        saveToModData(catalog)
                        return true
                    end
                end
            end
        end
    end
    return false
end

function LivingRelationshipEnums.requestOnceFromBridge()
    if LivingRelationshipEnums._downloadedFromBridge then return false end
    if type(getFileWriter) ~= "function" or not LivingJSON or type(LivingJSON.encode) ~= "function" then
        return false
    end
    local now = nowMs()
    if (now - (LivingRelationshipEnums._lastRequestMs or 0)) < 8000 then
        return false
    end
    LivingRelationshipEnums._lastRequestMs = now

    local ok, writer = pcall(getFileWriter, LivingRelationshipEnums.REQUEST_FILE, true, false)
    if ok and writer then
        writer:write(LivingJSON.encode({
            cmd = "GET_ENUMS",
            ts = now
        }))
        pcall(function() writer:close() end)
        return true
    end
    return false
end

function LivingRelationshipEnums.initAtMapStart()
    LivingRelationshipEnums._downloadedFromBridge = false
    LivingRelationshipEnums._lastRequestMs = 0
    LivingRelationshipEnums._lastReadAttemptMs = nowMs()

    if LivingRelationshipEnums.tryReadFromIpc() then
        return true
    end

    restoreFromModData()
    LivingRelationshipEnums.requestOnceFromBridge()
    return LivingRelationshipEnums.isReady()
end

function LivingRelationshipEnums.ensureDownloaded()
    if LivingRelationshipEnums._downloadedFromBridge then
        return false
    end
    local now = nowMs()
    if (now - (LivingRelationshipEnums._lastReadAttemptMs or 0)) < 1500 then
        return false
    end
    LivingRelationshipEnums._lastReadAttemptMs = now

    if LivingRelationshipEnums.tryReadFromIpc() then
        return true
    end

    LivingRelationshipEnums.requestOnceFromBridge()
    return false
end

function LivingRelationshipEnums.resolve(kind, score, age)
    local cat = LivingRelationshipEnums._catalog
    if type(cat) ~= "table" then return nil end

    local list = cat[kind]
    if type(list) ~= "table" or #list == 0 then return nil end

    local minorLimit = tonumber(cat.minorRomanceMaxAge) or 18
    local numAge = tonumber(age)
    if kind == "romance" and numAge and numAge > 0 and numAge < minorLimit then
        return {
            score = 0.0,
            level = 1,
            enumName = list[1].enumName or "",
            label = "",
            locked = true
        }
    end

    local norm = normalizeScoreLocal(score, (kind == "romance") and 0.0 or 0.5)
    local pct = math.floor(norm * 100 + 0.5)
    local count = #list
    local idx = math.min(count, math.floor((pct * count) / 100) + 1)
    local entry = list[idx] or list[1]
    if not entry then return nil end

    return {
        score = norm,
        level = entry.level,
        enumName = entry.enumName,
        label = entry.label,
        signed = entry.signed,
        zone = entry.zone,
        answersCalls = entry.answersCalls,
        locked = false
    }
end

function LivingRelationshipEnums.getLabel(kind, score, age)
    local info = LivingRelationshipEnums.resolve(kind, score, age)
    if not info then return "" end
    return tostring(info.label or "")
end

function LivingRelationshipEnums.resetSession()
    LivingRelationshipEnums._catalog = nil
    LivingRelationshipEnums._downloadedFromBridge = false
    LivingRelationshipEnums._lastRequestMs = 0
    LivingRelationshipEnums._lastReadAttemptMs = 0
end

if type(Events) == "table" and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
    Events.OnMainMenuEnter.Add(LivingRelationshipEnums.resetSession)
end

return LivingRelationshipEnums
