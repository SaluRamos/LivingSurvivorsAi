-- Recebe conversas NPC-NPC geradas pelo bridge e apresenta falas em sequência curta.
require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingNpcDetailsUI"

local C_a_acute = string.char(225)
local C_a_tilde = string.char(227)
local C_e_circ  = string.char(234)
local C_i_acute = string.char(237)
local C_o_acute = string.char(243)

LivingNpcSocial = LivingNpcSocial or {}
LivingNpcSocial.RESPONSE_FILE = "living_npc_social_response.json"
LivingNpcSocial.REQUEST_FILE = "living_npc_social_request.json"
LivingNpcSocial.VOICE_COMMAND_FILE = "living_npc_social_voice_cmd.json"
LivingNpcSocial.VOICE_STATUS_FILE = "living_npc_social_voice_status.json"
LivingNpcSocial.pollTicks = 0
LivingNpcSocial.voiceStatusPollTicks = 0
LivingNpcSocial.responseId = nil
LivingNpcSocial.queue = {}
LivingNpcSocial.turnDelay = 0
LivingNpcSocial.activeTurn = nil
LivingNpcSocial.pendingRequestId = nil
LivingNpcSocial.pendingStartedAt = 0

local function clearResponseFile()
    if type(getFileWriter) ~= "function" then return false end
    local ok = pcall(function()
        local writer = getFileWriter(LivingNpcSocial.RESPONSE_FILE, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end)
    return ok
end

local function clearRequestFile()
    if type(getFileWriter) ~= "function" then return false end
    local ok = pcall(function()
        local writer = getFileWriter(LivingNpcSocial.REQUEST_FILE, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end)
    return ok
end

local function clearVoiceFile(fileName)
    if type(getFileWriter) ~= "function" then return false end
    local ok = pcall(function()
        local writer = getFileWriter(fileName, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end)
    return ok
end

local function writeJsonFile(fileName, payload)
    if type(getFileWriter) ~= "function" or not LivingJSON or type(LivingJSON.encode) ~= "function" then
        return false
    end
    local encoded = LivingJSON.encode(payload)
    if type(encoded) ~= "string" or encoded == "" then return false end
    local wrote = false
    local ok = pcall(function()
        local writer = getFileWriter(fileName, true, false)
        if writer then
            writer:write(encoded)
            writer:close()
            wrote = true
        end
    end)
    return ok and wrote
end

local function readPosition(character)
    if not character then return nil end
    local x, y, z = nil, nil, nil
    local ok = pcall(function()
        x = tonumber(character:getX())
        y = tonumber(character:getY())
        z = tonumber(character:getZ())
    end)
    if not ok or not x or not y or not z then return nil end
    return { x = x, y = y, z = z }
end

local function distanceBetween(a, b)
    if not a or not b or math.abs(a.z - b.z) > 1.0 then return nil end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

local function randomIndex(count)
    if count <= 1 then return 1 end
    if type(ZombRand) == "function" then
        local ok, value = pcall(ZombRand, count)
        if ok and tonumber(value) then return math.max(1, math.min(count, math.floor(tonumber(value)) + 1)) end
    end
    return math.random(1, count)
end

function LivingNpcSocial.startRandomConversation(initiatorId)
    if not initiatorId then return false, "NPC sem identificador." end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    if LivingNpcSocial.pendingRequestId then
        if nowMs - (tonumber(LivingNpcSocial.pendingStartedAt) or 0) < 120000 then
            return false, "J" .. C_a_acute .. " existe uma conversa aleat" .. C_o_acute .. "ria aguardando resposta do Bridge."
        end
        LivingNpcSocial.pendingRequestId = nil
        LivingNpcSocial.pendingStartedAt = 0
    end
    local initiator = LivingWorldNPC and type(LivingWorldNPC.findExistingCompanion) == "function"
        and LivingWorldNPC.findExistingCompanion(initiatorId) or nil
    if not initiator or (type(initiator.isDead) == "function" and initiator:isDead()) then
        return false, "O NPC selecionado n" .. C_a_tilde .. "o est" .. C_a_acute .. " presente no mundo."
    end
    local initiatorPosition = readPosition(initiator)
    if not initiatorPosition then return false, "N" .. C_a_tilde .. "o consegui localizar o NPC no mundo." end

    local candidates = {}
    local player = type(getPlayer) == "function" and getPlayer() or nil
    local playerPosition = readPosition(player)
    local playerDistance = distanceBetween(initiatorPosition, playerPosition)
    if player and playerDistance and playerDistance <= 12 then
        table.insert(candidates, { kind = "player", id = "player", name = "voc" .. C_e_circ })
    end

    if LivingRoster and type(LivingRoster.getNpcs) == "function" then
        for _, npc in ipairs(LivingRoster.getNpcs(false) or {}) do
            local npcId = tostring(npc.id or "")
            if npcId ~= "" and npcId ~= tostring(initiatorId) then
                local character = LivingWorldNPC.findExistingCompanion(npcId)
                if character and not (type(character.isDead) == "function" and character:isDead()) then
                    local position = readPosition(character)
                    local distance = distanceBetween(initiatorPosition, position)
                    if distance and distance <= 10 then
                        table.insert(candidates, {
                            kind = "npc",
                            id = npcId,
                            name = tostring(npc.fullname or npc.name or "NPC")
                        })
                    end
                end
            end
        end
    end

    if #candidates == 0 then
        return false, "N" .. C_a_tilde .. "o h" .. C_a_acute .. " jogador ou NPC pr" .. C_o_acute .. "ximo para iniciar a conversa."
    end
    local target = candidates[randomIndex(#candidates)]
    local requestId = "dialogue_" .. tostring((type(getTimestampMs) == "function" and getTimestampMs()) or os.time())
        .. "_" .. tostring(initiatorId) .. "_" .. tostring(target.id)

    if target.kind == "player" then
        if not LivingBridgeClient or type(LivingBridgeClient.sendNpcInitiatedDialogue) ~= "function" then
            return false, "O canal de di" .. C_a_acute .. "logo com o Bridge est" .. C_a_acute .. " indispon" .. C_i_acute .. "vel."
        end
        if not LivingBridgeClient.sendNpcInitiatedDialogue(initiatorId, requestId) then
            return false, "N" .. C_a_tilde .. "o consegui enviar o pedido de di" .. C_a_acute .. "logo ao Bridge."
        end
    else
        clearResponseFile()
        local request = {
            id = requestId,
            initiatorId = tostring(initiatorId),
            targetId = tostring(target.id),
            ts = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
        }
        if not writeJsonFile(LivingNpcSocial.REQUEST_FILE, request) then
            return false, "N" .. C_a_tilde .. "o consegui enviar o pedido de conversa NPC-NPC ao Bridge."
        end
        LivingNpcSocial.pendingRequestId = requestId
        LivingNpcSocial.pendingStartedAt = nowMs
    end

    return true, { kind = target.kind, targetId = target.id, targetName = target.name }
end

local function readJsonFile(fileName)
    if type(getFileReader) ~= "function" then return nil end
    local reader = nil
    local okReader = pcall(function() reader = getFileReader(fileName, false) end)
    if not okReader or not reader then return nil end
    local lines = {}
    local okRead = pcall(function()
        while true do
            local line = reader:readLine()
            if not line then break end
            table.insert(lines, line)
        end
    end)
    pcall(function() reader:close() end)
    if not okRead or #lines == 0 then return nil end
    local raw = table.concat(lines, "\n")
    local trimmed = string.match(raw, "^%s*(.-)%s*$") or ""
    if trimmed == "" or not LivingJSON or type(LivingJSON.decode) ~= "function" then return nil end
    local okDecode, decoded = pcall(LivingJSON.decode, trimmed)
    if okDecode and type(decoded) == "table" then return decoded end
    return nil
end

local function readResponse()
    return readJsonFile(LivingNpcSocial.RESPONSE_FILE)
end

local function refreshParticipant(uuid, npcId)
    if LivingRoster and type(LivingRoster.reload) == "function" then
        LivingRoster.reload()
    end
    local npc = LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(npcId) or nil
    if not npc and LivingRoster and LivingRoster.getNpcs then
        for _, candidate in ipairs(LivingRoster.getNpcs(false)) do
            if tostring(candidate.uuid or "") == tostring(uuid or "") then npc = candidate break end
        end
    end
    local resolvedId = (npc and npc.id) or npcId
    if resolvedId and LivingSurvivorData and LivingSurvivorData.getOrCreateSurvivor then
        LivingSurvivorData.getOrCreateSurvivor(resolvedId)
    end
    if resolvedId and LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(resolvedId)
    end
end

function LivingNpcSocial.pollResponse()
    local payload = readResponse()
    if not payload then return false end
    if type(payload.error) == "string" and payload.error ~= "" then
        if payload.requestId == nil or tostring(payload.requestId) == tostring(LivingNpcSocial.pendingRequestId or "") then
            LivingNpcSocial.pendingRequestId = nil
            LivingNpcSocial.pendingStartedAt = 0
        end
        local player = type(getPlayer) == "function" and getPlayer() or nil
        if player and type(player.Say) == "function" then
            pcall(player.Say, player, "Conversa NPC indispon" .. C_i_acute .. "vel: " .. tostring(payload.error))
        end
        clearResponseFile()
        return false
    end
    local conversation = payload.conversation
    local conversationId = tostring(payload.id or conversation and conversation.id or "")
    if not conversation or type(conversation.turns) ~= "table" or conversationId == "" then
        clearResponseFile()
        return false
    end
    if conversationId == LivingNpcSocial.responseId then
        clearResponseFile()
        return false
    end
    LivingNpcSocial.responseId = conversationId
    if payload.requestId ~= nil and tostring(payload.requestId) == tostring(LivingNpcSocial.pendingRequestId or "") then
        LivingNpcSocial.pendingRequestId = nil
        LivingNpcSocial.pendingStartedAt = 0
    end
    LivingNpcSocial.queue = {}
    for turnIndex, turn in ipairs(conversation.turns) do
        if type(turn) == "table" and tostring(turn.speakerId or "") ~= "" and tostring(turn.text or "") ~= "" then
            table.insert(LivingNpcSocial.queue, {
                turnIndex = turnIndex,
                conversationId = conversationId,
                speakerId = tostring(turn.speakerId),
                speakerUuid = tostring(turn.speakerUuid or ""),
                speakerName = tostring(turn.speakerName or "NPC"),
                mood = tostring(turn.mood or "NEUTRAL"),
                text = tostring(turn.text),
                targetId = tostring(turn.speakerId or "") == tostring(conversation.initiatorId or "")
                    and tostring(conversation.targetId or "") or tostring(conversation.initiatorId or "")
            })
        end
    end
    refreshParticipant(conversation.initiatorUuid, conversation.initiatorId)
    if type(conversation.participantUuids) == "table" then
        for _, uuid in ipairs(conversation.participantUuids) do
            refreshParticipant(uuid, nil)
        end
    end
    clearResponseFile()
    LivingNpcSocial.turnDelay = 0
    LivingNpcSocial.activeTurn = nil
    return #LivingNpcSocial.queue > 0
end

local function showTurn(turn)
    if not turn then return end
    local target = turn.targetId ~= "" and LivingWorldNPC.findExistingCompanion(turn.targetId) or nil
    local spoken = turn.speakerName .. ": " .. turn.text
    local ok, err = pcall(LivingWorldNPC.sayNpcOverhead, turn.speakerId, spoken, target)
    if not ok then print("[Living Survivors AI] Falha ao exibir conversa NPC-NPC: " .. tostring(err)) end
end

local function beginNextTurn()
    local turn = LivingNpcSocial.queue[1]
    if not turn then return false end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local requestId = tostring(turn.conversationId or "npc_social") .. "_" .. tostring(turn.turnIndex or 0) .. "_" .. tostring(nowMs)
    clearVoiceFile(LivingNpcSocial.VOICE_STATUS_FILE)
    local request = {
        id = requestId,
        conversationId = tostring(turn.conversationId or ""),
        turnIndex = tonumber(turn.turnIndex) or 0,
        command = "SPEAK",
        speakerId = tostring(turn.speakerId or ""),
        text = tostring(turn.text or ""),
        mood = tostring(turn.mood or "NEUTRAL"),
        ts = nowMs
    }
    if not writeJsonFile(LivingNpcSocial.VOICE_COMMAND_FILE, request) then
        print("[Living Survivors AI] Nao foi possivel solicitar o audio da fala NPC-NPC.")
        showTurn(turn)
        table.remove(LivingNpcSocial.queue, 1)
        LivingNpcSocial.turnDelay = 0
        return false
    end
    LivingNpcSocial.activeTurn = {
        id = requestId,
        turn = turn,
        startedAt = nowMs,
        shown = false
    }
    return true
end

local function pollVoiceStatus()
    local active = LivingNpcSocial.activeTurn
    if not active then return false end
    local status = readJsonFile(LivingNpcSocial.VOICE_STATUS_FILE)
    if type(status) ~= "table" or tostring(status.id or "") ~= tostring(active.id) then
        local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
        if nowMs - (tonumber(active.startedAt) or nowMs) > 120000 then
            print("[Living Survivors AI] Tempo esgotado esperando o audio NPC-NPC; seguindo para a proxima fala.")
            if not active.shown then showTurn(active.turn) end
            table.remove(LivingNpcSocial.queue, 1)
            LivingNpcSocial.activeTurn = nil
            LivingNpcSocial.turnDelay = 0
            clearVoiceFile(LivingNpcSocial.VOICE_STATUS_FILE)
            return true
        end
        return false
    end

    if status.status == "started" and not active.shown then
        showTurn(active.turn)
        active.shown = true
    elseif status.status == "error" then
        print("[Living Survivors AI] Falha no audio NPC-NPC: " .. tostring(status.error or "erro TTS"))
        if not active.shown then showTurn(active.turn) end
        table.remove(LivingNpcSocial.queue, 1)
        LivingNpcSocial.activeTurn = nil
        LivingNpcSocial.turnDelay = 0
        clearVoiceFile(LivingNpcSocial.VOICE_STATUS_FILE)
        return true
    elseif status.status == "finished" then
        if not active.shown then showTurn(active.turn) end
        table.remove(LivingNpcSocial.queue, 1)
        LivingNpcSocial.activeTurn = nil
        LivingNpcSocial.turnDelay = 0
        clearVoiceFile(LivingNpcSocial.VOICE_STATUS_FILE)
        return true
    end
    return false
end

function LivingNpcSocial.onTick()
    LivingNpcSocial.pollTicks = (LivingNpcSocial.pollTicks or 0) + 1
    if LivingNpcSocial.pollTicks >= 10 then
        LivingNpcSocial.pollTicks = 0
        if #LivingNpcSocial.queue == 0 then
            LivingNpcSocial.pollResponse()
        end
    end
    LivingNpcSocial.voiceStatusPollTicks = (LivingNpcSocial.voiceStatusPollTicks or 0) + 1
    if LivingNpcSocial.voiceStatusPollTicks >= 3 then
        LivingNpcSocial.voiceStatusPollTicks = 0
        pollVoiceStatus()
    end
    if LivingNpcSocial.activeTurn then return end
    if #LivingNpcSocial.queue == 0 then return end
    LivingNpcSocial.turnDelay = (LivingNpcSocial.turnDelay or 0) + 1
    if LivingNpcSocial.turnDelay < 15 then return end
    LivingNpcSocial.turnDelay = 0
    beginNextTurn()
end

function LivingNpcSocial.onMainMenuEnter()
    LivingNpcSocial.queue = {}
    LivingNpcSocial.activeTurn = nil
    LivingNpcSocial.pendingRequestId = nil
    LivingNpcSocial.pendingStartedAt = 0
    clearRequestFile()
    clearResponseFile()
    clearVoiceFile(LivingNpcSocial.VOICE_COMMAND_FILE)
    clearVoiceFile(LivingNpcSocial.VOICE_STATUS_FILE)
end

if Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
    Events.OnTick.Add(LivingNpcSocial.onTick)
end
if Events and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
    Events.OnMainMenuEnter.Add(LivingNpcSocial.onMainMenuEnter)
end

return LivingNpcSocial
