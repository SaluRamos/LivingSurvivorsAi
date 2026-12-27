--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingBridgeClient.lua
    Descricao: Cliente de comunicacao IPC (via arquivos em Zomboid/Lua)
               conectando o Project Zomboid ao servidor intermediario Node.js,
               com telemetria de 2 Atos da Clementine (Irvington -> Louisville),
               microfone Push-to-Talk [V] e sintese de voz infantil no Walkie-Talkie (102.2 MHz).
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingQuestState"

LivingBridgeClient = {}
LivingBridgeClient.pendingRequest = nil
LivingBridgeClient.requestCounter = 0
LivingBridgeClient.channelRequest = "living_ai_request.json"
LivingBridgeClient.channelResponse = "living_ai_response.json"
LivingBridgeClient.channelVoiceCmd = "living_voice_cmd.json"
LivingBridgeClient.channelHeartbeat = "living_heartbeat.json"
LivingBridgeClient.voiceEnabled = true
LivingBridgeClient.isRecordingVoice = false
LivingBridgeClient.timeoutSeconds = 38.0
LivingBridgeClient.voiceTimeoutSeconds = 48.0
LivingBridgeClient.pollIntervalTicks = 8
LivingBridgeClient.tickCounter = 0
LivingBridgeClient.heartbeatTick = 0

function LivingBridgeClient.writeHeartbeat(inGame)
    if type(getFileWriter) ~= "function" then return end
    local payload = {
        ts = getTimestampMs and getTimestampMs() or (os.time() * 1000),
        inGame = (inGame ~= false)
    }
    local writer = getFileWriter(LivingBridgeClient.channelHeartbeat, true, false)
    if writer then
        writer:write(LivingJSON.encode(payload))
        writer:close()
    end
end

local function buildRecentHistory(survivor)
    local history = {}
    local rawHist = (survivor and survivor.dialogueHistory) or {}
    local startIdx = math.max(1, #rawHist - 10)
    for i = startIdx, #rawHist do
        local m = rawHist[i]
        if m and not m.isSystemAlert then
            table.insert(history, {
                role = m.isPlayer and "user" or "model",
                sender = m.sender,
                text = m.text
            })
        end
    end
    return history
end

local function buildSurvivorSummary(survivor)
    local tScore = LivingRoster.getTrustScore(survivor)
    local fScore = LivingRoster.getFriendshipScore(survivor)
    local rScore = LivingRoster.getRomanceScore(survivor)
    return {
        id = survivor.id or "custom_empty_01",
        fullname = survivor.fullname or "Sobrevivente",
        gender = survivor.gender or "Masculino",
        age = survivor.age or 30,
        profession = survivor.profession or "Sobrevivente",
        frequency = survivor.frequency,
        frequencyText = survivor.frequencyText,
        personality = survivor.personality or {},
        needs = survivor.needs or { hunger = 25, thirst = 25, fatigue = 25, health = 100 },
        trust = tScore,
        friendship = fScore,
        romance = rScore,
        trustScore = tScore,
        friendshipScore = fScore,
        romanceScore = rScore,
        answersCalls = (tScore >= LivingRoster.CALL_TRUST_THRESHOLD),
        state = survivor.state or { currentOrder = "Aguardando" }
    }
end

function LivingBridgeClient.applyStatusDeltasToSurvivor(survivor, resp)
    if not survivor or type(resp) ~= "table" then return nil end
    local td = resp.trustDelta
    local fd = resp.friendshipDelta
    local rd = resp.romanceDelta
    if type(resp.deltas) == "table" then
        if td == nil then td = resp.deltas.trustDelta end
        if fd == nil then fd = resp.deltas.friendshipDelta end
        if rd == nil then rd = resp.deltas.romanceDelta end
    end
    if LivingSurvivorData and type(LivingSurvivorData.applyStatusDeltas) == "function" then
        return LivingSurvivorData.applyStatusDeltas(survivor, td, fd, rd)
    end
    return LivingRoster.applyDeltas(survivor, td, fd, rd)
end

local function buildQuestContextForSurvivor(survivor, commMode)
    if LivingQuestState and LivingQuestState.buildBridgeQuestContext then
        local p = type(getPlayer) == "function" and getPlayer() or nil
        return LivingQuestState.buildBridgeQuestContext(p, survivor, commMode or "RADIO")
    end
    return {
        survivorId = (survivor and survivor.id) or "survivor_clementine_01",
        communicationMode = commMode or "FACE_TO_FACE"
    }
end

function LivingBridgeClient.sendVoiceControl(cmdName)
    if type(getFileWriter) ~= "function" then
        return false
    end
    local payload = {
        cmd = tostring(cmdName or ""),
        ts = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    }
    local jsonStr = LivingJSON.encode(payload)
    local writer = getFileWriter(LivingBridgeClient.channelVoiceCmd, true, false)
    if writer then
        writer:write(jsonStr)
        writer:close()
        return true
    end
    return false
end

function LivingBridgeClient.startVoiceRecording()
    LivingBridgeClient.isRecordingVoice = true
    return LivingBridgeClient.sendVoiceControl("START_RECORD")
end

function LivingBridgeClient.cancelVoiceRecording()
    LivingBridgeClient.isRecordingVoice = false
    return LivingBridgeClient.sendVoiceControl("CANCEL_RECORD")
end

function LivingBridgeClient.stopVoicePlayback()
    return LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
end

function LivingBridgeClient.sendDialogueRequest(survivor, playerMessage, commMode, callbackSuccess, callbackFallback)
    if type(commMode) == "function" then
        callbackFallback = callbackSuccess
        callbackSuccess = commMode
        commMode = "RADIO"
    end

    LivingBridgeClient.requestCounter = LivingBridgeClient.requestCounter + 1
    local safeTime = string.format("%.0f", os.time())
    local reqId = "req_" .. safeTime .. "_" .. tostring(LivingBridgeClient.requestCounter)

    local payload = {
        id = reqId,
        timestamp = os.time(),
        isVoiceInput = false,
        voiceReplyEnabled = (LivingBridgeClient.voiceEnabled == true),
        survivor = buildSurvivorSummary(survivor),
        questContext = buildQuestContextForSurvivor(survivor, commMode),
        playerMessage = playerMessage,
        history = buildRecentHistory(survivor)
    }

    local jsonStr = LivingJSON.encode(payload)

    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelRequest, true, false)
        if writer then
            writer:write(jsonStr)
            writer:close()
        else
            if callbackFallback then callbackFallback("Nao foi possivel escrever o arquivo de canal IPC.") end
            return
        end
    else
        if callbackFallback then callbackFallback("API getFileWriter nao disponivel.") end
        return
    end

    LivingBridgeClient.pendingRequest = {
        id = reqId,
        startTime = getTimestampMs and getTimestampMs() or (os.time() * 1000),
        timeout = LivingBridgeClient.timeoutSeconds,
        isVoiceInput = false,
        survivor = survivor,
        playerMessage = playerMessage,
        onSuccess = callbackSuccess,
        onFallback = callbackFallback
    }
end

function LivingBridgeClient.stopAndSendVoiceRequest(survivor, commMode, callbackSuccess, callbackFallback)
    LivingBridgeClient.isRecordingVoice = false

    LivingBridgeClient.requestCounter = LivingBridgeClient.requestCounter + 1
    local safeTime = string.format("%.0f", os.time())
    local reqId = "req_voice_" .. safeTime .. "_" .. tostring(LivingBridgeClient.requestCounter)

    local payload = {
        id = reqId,
        timestamp = os.time(),
        isVoiceInput = true,
        voiceReplyEnabled = (LivingBridgeClient.voiceEnabled == true),
        survivor = buildSurvivorSummary(survivor),
        questContext = buildQuestContextForSurvivor(survivor, commMode),
        playerMessage = "",
        history = buildRecentHistory(survivor)
    }

    local jsonStr = LivingJSON.encode(payload)

    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelRequest, true, false)
        if writer then
            writer:write(jsonStr)
            writer:close()
        else
            if callbackFallback then callbackFallback("Nao foi possivel enviar requisicao de voz via IPC.") end
            return
        end
    else
        if callbackFallback then callbackFallback("API getFileWriter nao disponivel.") end
        return
    end

    LivingBridgeClient.pendingRequest = {
        id = reqId,
        startTime = getTimestampMs and getTimestampMs() or (os.time() * 1000),
        timeout = LivingBridgeClient.voiceTimeoutSeconds,
        isVoiceInput = true,
        survivor = survivor,
        playerMessage = "",
        onSuccess = callbackSuccess,
        onFallback = callbackFallback
    }
end

function LivingBridgeClient.sendProactiveVoice(text, mood, commMode, targetSurvivor, isSocialVoice)
    if not text or type(text) ~= "string" or string.len(text) == 0 then return false end
    if LivingBridgeClient.pendingRequest then return false end
    if not LivingBridgeClient.voiceEnabled then return false end

    LivingBridgeClient.requestCounter = LivingBridgeClient.requestCounter + 1
    local safeTime = string.format("%.0f", os.time())
    local reqId = "req_proact_" .. safeTime .. "_" .. tostring(LivingBridgeClient.requestCounter)

    local s = targetSurvivor or LivingSurvivorData.getOrCreateMock()
    local mode = commMode or "RADIO"
    local payload = {
        id = reqId,
        timestamp = os.time(),
        isProactiveCall = true,
        proactiveText = text,
        mood = mood or "SCARED",
        isVoiceInput = false,
        voiceReplyEnabled = true,
        survivor = buildSurvivorSummary(s),
        questContext = buildQuestContextForSurvivor(s, mode),
        playerMessage = "",
        history = buildRecentHistory(s)
    }

    local jsonStr = LivingJSON.encode(payload)

    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelRequest, true, false)
        if writer then
            writer:write(jsonStr)
            writer:close()

            LivingBridgeClient.pendingRequest = {
                id = reqId,
                startTime = getTimestampMs and getTimestampMs() or (os.time() * 1000),
                timeout = 16.0,
                isVoiceInput = false,
                isSocialVoice = (isSocialVoice == true),
                survivor = s,
                playerMessage = "",
                onSuccess = function(resp)
                end,
                onFallback = function(reason)
                end
            }
            return true
        end
    end
    return false
end

function LivingBridgeClient.sendSocialDialogueRequest(socialPayload, callbackSuccess, callbackFallback)
    if not socialPayload or type(socialPayload) ~= "table" then return false end
    -- Prioridade absoluta para o jogador: nunca envia conversa social se houver requisicao ou gravacao ativa
    if LivingBridgeClient.pendingRequest or LivingBridgeClient.isRecordingVoice then
        return false
    end

    LivingBridgeClient.requestCounter = LivingBridgeClient.requestCounter + 1
    local safeTime = string.format("%.0f", os.time())
    local reqId = "req_social_" .. safeTime .. "_" .. tostring(LivingBridgeClient.requestCounter)

    local payload = {
        id = reqId,
        timestamp = os.time(),
        isSocialConversation = true,
        voiceReplyEnabled = false,
        participantA = socialPayload.participantA,
        participantB = socialPayload.participantB,
        event = socialPayload.event,
        relationship = socialPayload.relationship,
        memories = socialPayload.memories,
        lastTopics = socialPayload.lastTopics,
        selectedLanguage = socialPayload.selectedLanguage or ((LivingI18n and type(LivingI18n.getLang) == "function") and LivingI18n.getLang() or "PT"),
        worldSummary = socialPayload.worldSummary or "Knox County"
    }

    local jsonStr = LivingJSON.encode(payload)
    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelRequest, true, false)
        if writer then
            writer:write(jsonStr)
            writer:close()

            LivingBridgeClient.pendingRequest = {
                id = reqId,
                startTime = getTimestampMs and getTimestampMs() or (os.time() * 1000),
                timeout = 24.0,
                isVoiceInput = false,
                isSocialConversation = true,
                onSuccess = callbackSuccess,
                onFallback = callbackFallback
            }
            return true
        end
    end
    return false
end

function LivingBridgeClient.clearResponseFile()
    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelResponse, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end
end

function LivingBridgeClient.onTick()
    -- 1. Heartbeat continuo para o servidor Node.js saber que o jogo esta vivo (~1 segundo)
    LivingBridgeClient.heartbeatTick = (LivingBridgeClient.heartbeatTick or 0) + 1
    if LivingBridgeClient.heartbeatTick >= 60 then
        LivingBridgeClient.heartbeatTick = 0
        LivingBridgeClient.writeHeartbeat(true)
    end

    if not LivingBridgeClient.pendingRequest then return end

    LivingBridgeClient.tickCounter = LivingBridgeClient.tickCounter + 1
    if LivingBridgeClient.tickCounter < LivingBridgeClient.pollIntervalTicks then
        return
    end
    LivingBridgeClient.tickCounter = 0

    local req = LivingBridgeClient.pendingRequest
    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    local elapsed = (now - req.startTime) / 1000
    local maxWait = req.timeout or LivingBridgeClient.timeoutSeconds

    if elapsed >= maxWait then
        LivingBridgeClient.pendingRequest = nil
        if req.onFallback then
            req.onFallback("Timeout: Servidor Node.js nao respondeu em " .. tostring(maxWait) .. "s.")
        end
        return
    end

    if type(getFileReader) ~= "function" then return end

    local reader = getFileReader(LivingBridgeClient.channelResponse, false)
    if not reader then return end

    local content = {}
    while true do
        local line = reader:readLine()
        if not line then break end
        table.insert(content, line)
    end
    reader:close()

    if #content == 0 then return end
    local fullText = table.concat(content, "\n")
    local trimmed = string.match(fullText, "^%s*(.-)%s*$") or ""
    if string.len(trimmed) == 0 then return end

    local respData = LivingJSON.decode(fullText)
    if not respData or type(respData) ~= "table" then return end

    if respData.id == req.id then
        LivingBridgeClient.pendingRequest = nil
        LivingBridgeClient.clearResponseFile()

        if req.onSuccess then
            req.onSuccess(respData)
        end
    end
end

-- Desconexao instantanea de audio e processo ao sair para o Menu Principal ou fechar jogo
function LivingBridgeClient.onMainMenuEnter()
    LivingBridgeClient.writeHeartbeat(false)
    LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
    LivingBridgeClient.pendingRequest = nil
end

function LivingBridgeClient.onPlayerDeath()
    LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
end

Events.OnTick.Add(LivingBridgeClient.onTick)
Events.OnMainMenuEnter.Add(LivingBridgeClient.onMainMenuEnter)
Events.OnPlayerDeath.Add(LivingBridgeClient.onPlayerDeath)
