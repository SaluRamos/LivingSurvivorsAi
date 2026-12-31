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

local function copyDefaultSkills(savedSkills)
    local out = {}
    for k, defaultVal in pairs(LivingSurvivorData.DEFAULT_SKILLS) do
        local v = (type(savedSkills) == "table") and tonumber(savedSkills[k]) or nil
        if v == nil then
            out[k] = defaultVal
        else
            out[k] = math.max(0, math.min(10, math.floor(v)))
        end
    end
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

local function copyNpcActivities(source)
    local out = {}
    if type(source) ~= "table" then return out end
    for activityId, record in pairs(source) do
        if type(activityId) == "string" and type(record) == "table" then
            local params = {}
            if type(record.params) == "table" then
                for key, value in pairs(record.params) do
                    if type(key) == "string" and (type(value) == "number" or type(value) == "string" or type(value) == "boolean") then
                        params[key] = value
                    end
                end
            end
            out[activityId] = { enabled = record.enabled == true, params = params }
        end
    end
    return out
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
    rec.order = (survivor.order == "Seguindo") and "Seguindo" or "Aguardando"
    rec.immortal = (survivor.immortal ~= false)
    rec.combatEnabled = (survivor.combatEnabled ~= false)
    rec.aggressiveZombies = (survivor.aggressiveZombies == true)
    rec.fearZombies = (survivor.fearZombies ~= false)
    rec.eatToCure = (survivor.eatToCure ~= false)
    rec.forceHostile = (survivor.forceHostile == true)
    rec.resting = (survivor.resting == true)
    rec.canBeInfected = (survivor.canBeInfected == true)
    rec.smokingActive = (survivor.smokingActive == true)
    rec.readingActive = (survivor.readingActive == true and not rec.smokingActive)
    rec.npcActivities = copyNpcActivities(survivor.npcActivities)
    rec.skills = copyDefaultSkills(survivor.skills)
    rec.skillXp = copySkillXp(rec.skills, survivor.skillXp)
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
                        kind = tostring(w.kind or "Arranhão"),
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
            bodyPartFakeInfected = bodyPartFakeInfectedCopy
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

    return {
        id = id,
        fullname = (npc and npc.fullname) or "Sobrevivente",
        nickname = tostring((npc and npc.nickname and npc.nickname ~= "" and npc.nickname) or (saved and saved.nickname) or ""),
        forename = (npc and npc.forename) or "Sobrevivente",
        surname = (npc and npc.surname) or "",
        gender = (npc and npc.gender) or "male",
        isFemale = (npc and npc.isFemale == true) or false,
        age = age,
        profession = (npc and npc.profession) or "Sobrevivente",
        town = (npc and npc.town) or "Knox Country",
        street = (npc and npc.street) or "",
        trustScore = LivingRoster.normalizeScore(trust, 0.5),
        friendshipScore = LivingRoster.normalizeScore(friendship, 0.5),
        romanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(romance, 0.0),
        trustLabel = tLabel,
        friendshipLabel = fLabel,
        romanceLabel = rLabel,
        order = (saved and saved.order == "Seguindo") and "Seguindo" or "Aguardando",
        immortal = (saved == nil or saved.immortal ~= false),
        combatEnabled = (saved == nil or saved.combatEnabled ~= false),
        aggressiveZombies = (saved and saved.aggressiveZombies == true) or false,
        fearZombies = (saved == nil or saved.fearZombies ~= false),
        eatToCure = (saved == nil or saved.eatToCure ~= false),
        forceHostile = (saved and saved.forceHostile == true) or false,
        resting = (saved and saved.resting == true) or false,
        canBeInfected = (saved and saved.canBeInfected == true) or false,
        smokingActive = (saved and saved.smokingActive == true) or false,
        readingActive = (saved and saved.readingActive == true and not (saved and saved.smokingActive == true)) or false,
        npcActivities = copyNpcActivities(saved and saved.npcActivities),
        skills = copyDefaultSkills(saved and saved.skills),
        skillXp = copySkillXp(copyDefaultSkills(saved and saved.skills), saved and saved.skillXp),
        panic = math.max(0.0, math.min(100.0, tonumber(saved and saved.panic) or 0.0)),
        inventoryItems = (saved and type(saved.inventoryItems) == "table") and saved.inventoryItems or nil,
        health = (saved and type(saved.health) == "table") and {
            hp = math.max(0, math.min(100, tonumber(saved.health.hp) or 100)),
            knoxInfected = (saved.health.knoxInfected == true),
            infectionProgress = math.max(0, math.min(100, tonumber(saved.health.infectionProgress) or 0)),
            lastAttackKind = tostring(saved.health.lastAttackKind or ""),
            wounds = (type(saved.health.wounds) == "table") and saved.health.wounds or {},
            bodyPartDamage = (type(saved.health.bodyPartDamage) == "table") and saved.health.bodyPartDamage or {},
            bodyPartInfected = (type(saved.health.bodyPartInfected) == "table") and saved.health.bodyPartInfected or {},
            bodyPartFakeInfected = (type(saved.health.bodyPartFakeInfected) == "table") and saved.health.bodyPartFakeInfected or {}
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
