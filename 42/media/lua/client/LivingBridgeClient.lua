--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingBridgeClient.lua
    Descricao: Cliente IPC enxuto:
      - Escreve living_heartbeat.json (~1s) com o NPC spawnado mais proximo (ate 20m),
        permitindo que o Bridge mantenha o microfone em escuta continua e saiba para qual
        NPC direcionar a fala do jogador apos 3 segundos de silencio;
      - Faz polling continuo em living_ai_response.json para exibir a resposta da LLM,
        atualizar Confianca/Amizade/Romance no ModData e atualizar a janela Inspecionar NPC.
--]]

require "LivingJSON"
require "LivingRelationshipEnums"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingWorldTelemetry"
require "LivingNpcDetailsUI"
require "LivingNpcActionDispatcher"
require "LivingNpcSettings"

LivingBridgeClient = LivingBridgeClient or {}
LivingBridgeClient.channelRequest = "living_ai_request.json"
LivingBridgeClient.channelResponse = "living_ai_response.json"
LivingBridgeClient.channelVoiceCmd = "living_voice_cmd.json"
LivingBridgeClient.channelStatusUpdate = "living_status_update.json"
LivingBridgeClient.channelHeartbeat = "living_heartbeat.json"
LivingBridgeClient.channelLootRequest = "living_loot_request.json"
LivingBridgeClient.channelLootResponse = "living_loot_response.json"
LivingBridgeClient.heartbeatTick = 0
LivingBridgeClient.pollTick = 0
LivingBridgeClient.lastHandledEventId = nil
LivingBridgeClient.lastPlayerAudioEndedAt = nil
LivingBridgeClient.dialogueRequestPendingId = nil
LivingBridgeClient.dialogueRequestStartedAt = 0

function LivingBridgeClient.writeHeartbeat(inGame)
    if type(getFileWriter) ~= "function" then return end

    local nearestPayload = nil
    local worldTelemetry = nil
    local visitedAreas = nil
    local gameTimeStr = nil
    local npcWatches = nil
    local npcInventories = nil
    if inGame ~= false and type(getPlayer) == "function" then
        local p = getPlayer()
        if LivingWorldNPC and type(LivingWorldNPC.getFormattedGameTime) == "function" then
            gameTimeStr = LivingWorldNPC.getFormattedGameTime()
        end
        if LivingWorldNPC and type(LivingWorldNPC.getNpcWatchStates) == "function" then
            npcWatches = LivingWorldNPC.getNpcWatchStates()
        end
        if LivingWorldNPC and type(LivingWorldNPC.getNpcInventoryMapForPrompt) == "function" then
            npcInventories = LivingWorldNPC.getNpcInventoryMapForPrompt()
        end
        if p and not p:isDead() and LivingWorldNPC and type(LivingWorldNPC.getNearestSpawnedNpc) == "function" then
            local preferredId = (LivingNpcDetailsUI and LivingNpcDetailsUI.window and LivingNpcDetailsUI.window:isVisible())
                and LivingNpcDetailsUI.window.npcId or nil
            local near = LivingWorldNPC.getNearestSpawnedNpc(p, 20.0, preferredId)
            if near then
                nearestPayload = {
                    id = near.id,
                    fullname = near.fullname,
                    distance = math.floor(near.distance * 10 + 0.5) / 10,
                    x = math.floor(near.x),
                    y = math.floor(near.y),
                    z = math.floor(near.z),
                    hasWristWatch = (near.hasWristWatch == true),
                    inventory = near.inventory
                }
            end
            if LivingWorldTelemetry and type(LivingWorldTelemetry.collect) == "function" then
                local okTelemetry, telemetry, areas = pcall(LivingWorldTelemetry.collect, p, near)
                if okTelemetry then
                    worldTelemetry = telemetry
                    visitedAreas = areas
                end
            end
        end
    end

    local payload = {
        ts = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000),
        inGame = (inGame ~= false),
        npcSettings = (inGame ~= false) and LivingNpcSettings.get() or nil,
        gameTime = gameTimeStr,
        npcWatches = npcWatches,
        npcInventories = npcInventories,
        nearestNpc = nearestPayload,
        worldTelemetry = worldTelemetry,
        visitedAreas = visitedAreas
    }

    local writer = getFileWriter(LivingBridgeClient.channelHeartbeat, true, false)
    if writer then
        writer:write(LivingJSON.encode(payload))
        writer:close()
    end
end

function LivingBridgeClient.sendVoiceControl(cmdName, extra)
    if type(getFileWriter) ~= "function" then return false end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local payload = {
        cmd = tostring(cmdName or ""),
        ts = nowMs
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            payload[k] = v
        end
    end
    if payload.cmd == "STOP_RECORD" then
        LivingBridgeClient.lastPlayerAudioEndedAt = tonumber(payload.ts) or nowMs
    elseif payload.cmd == "CANCEL_RECORD" then
        LivingBridgeClient.lastPlayerAudioEndedAt = nil
    end
    local writer = getFileWriter(LivingBridgeClient.channelVoiceCmd, true, false)
    if writer then
        writer:write(LivingJSON.encode(payload))
        writer:close()
        return true
    end
    return false
end

function LivingBridgeClient.sendStatusUpdate(npcId, trust, friendship, romance)
    if not npcId or type(getFileWriter) ~= "function" then return false end
    local payload = {
        npcId = tostring(npcId),
        trust = tonumber(trust),
        friendship = tonumber(friendship),
        romance = tonumber(romance),
        ts = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    }
    local writer = getFileWriter(LivingBridgeClient.channelStatusUpdate, true, false)
    if writer then
        writer:write(LivingJSON.encode(payload))
        writer:close()
        return true
    end
    return false
end

function LivingBridgeClient.sendNpcInitiatedDialogue(npcId, requestId)
    if not npcId or type(getFileWriter) ~= "function" or not LivingJSON or type(LivingJSON.encode) ~= "function" then
        return false
    end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    if LivingBridgeClient.dialogueRequestPendingId
        and nowMs - (tonumber(LivingBridgeClient.dialogueRequestStartedAt) or 0) < 120000 then
        return false
    end
    if type(getFileReader) == "function" then
        local existing = nil
        pcall(function() existing = getFileReader(LivingBridgeClient.channelRequest, false) end)
        if existing then
            local lines = {}
            pcall(function()
                while true do
                    local line = existing:readLine()
                    if not line then break end
                    table.insert(lines, line)
                end
            end)
            pcall(function() existing:close() end)
            if (table.concat(lines, ""):match("^%s*(.-)%s*$") or "") ~= "" then return false end
        end
    end
    local survivor = LivingSurvivorData and type(LivingSurvivorData.getOrCreateSurvivor) == "function"
        and LivingSurvivorData.getOrCreateSurvivor(npcId) or nil
    local payload = {
        id = tostring(requestId or ("npc_dialogue_" .. tostring(nowMs))),
        npcInitiated = true,
        playerMessage = "",
        voiceReplyEnabled = true,
        survivor = {
            id = tostring(npcId),
            fullname = tostring((survivor and survivor.fullname) or "Sobrevivente")
        },
        ts = nowMs
    }
    local encoded = LivingJSON.encode(payload)
    if type(encoded) ~= "string" or encoded == "" then return false end
    if type(LivingBridgeClient.clearResponseFile) == "function" then
        LivingBridgeClient.clearResponseFile()
    end
    local wrote = false
    local ok = pcall(function()
        local writer = getFileWriter(LivingBridgeClient.channelRequest, true, false)
        if writer then
            writer:write(encoded)
            writer:close()
            wrote = true
        end
    end)
    if ok and wrote then
        LivingBridgeClient.dialogueRequestPendingId = payload.id
        LivingBridgeClient.dialogueRequestStartedAt = nowMs
    end
    return ok and wrote
end

local function clearChannelFile(channelName)
    if type(getFileWriter) ~= "function" or type(channelName) ~= "string" or channelName == "" then
        return false
    end
    local ok = pcall(function()
        local writer = getFileWriter(channelName, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end)
    return ok
end

function LivingBridgeClient.clearResponseFile()
    clearChannelFile(LivingBridgeClient.channelResponse)
end

function LivingBridgeClient.clearLootIpc()
    local reqCleared = clearChannelFile(LivingBridgeClient.channelLootRequest)
    local resCleared = clearChannelFile(LivingBridgeClient.channelLootResponse)
    return reqCleared or resCleared
end

function LivingBridgeClient.sendLootRequest(payload)
    if type(payload) ~= "table" or type(getFileWriter) ~= "function" then
        return false
    end
    clearChannelFile(LivingBridgeClient.channelLootResponse)
    local encoded = LivingJSON and type(LivingJSON.encode) == "function" and LivingJSON.encode(payload) or nil
    if type(encoded) ~= "string" or encoded == "" then
        return false
    end
    local wrote = false
    pcall(function()
        local writer = getFileWriter(LivingBridgeClient.channelLootRequest, true, false)
        if writer then
            writer:write(encoded)
            writer:close()
            wrote = true
        end
    end)
    return wrote
end

function LivingBridgeClient.pollLootResponse(expectedRequestId)
    local okPoll, response, pollError = pcall(function()
        if type(getFileReader) ~= "function" then
            return nil, "API getFileReader indispon" .. string.char(237) .. "vel"
        end
        if type(LivingJSON) ~= "table" or type(LivingJSON.decode) ~= "function" then
            return nil, "Decoder LivingJSON.decode indispon" .. string.char(237) .. "vel"
        end

        local reader = getFileReader(LivingBridgeClient.channelLootResponse, false)
        if not reader then return nil end

        local lines = {}
        local readOk, readError = pcall(function()
            while true do
                local line = reader:readLine()
                if not line then break end
                table.insert(lines, line)
            end
        end)
        pcall(function() reader:close() end)
        if not readOk then return nil, readError end
        if #lines == 0 then return nil end

        local fullText = table.concat(lines, "\n")
        local trimmed = string.match(fullText, "^%s*(.-)%s*$") or ""
        if trimmed == "" then return nil end
        if string.sub(trimmed, 1, 1) == "{" and string.sub(trimmed, -1) ~= "}" then
            return nil
        end

        local okDecode, resp = pcall(LivingJSON.decode, trimmed)
        if not okDecode or type(resp) ~= "table" then
            return nil
        end

        if expectedRequestId ~= nil and tostring(expectedRequestId) ~= "" then
            local respReqId = tostring(resp.requestId or resp.id or "")
            if respReqId ~= tostring(expectedRequestId) then
                return nil
            end
        end

        clearChannelFile(LivingBridgeClient.channelLootResponse)
        return resp
    end)

    if not okPoll then return nil, response end
    return response, pollError
end

local function pollIncomingAiResponse()
    if type(getFileReader) ~= "function" then return end

    local reader = getFileReader(LivingBridgeClient.channelResponse, false)
    if not reader then return end

    local lines = {}
    while true do
        local line = reader:readLine()
        if not line then break end
        table.insert(lines, line)
    end
    reader:close()

    if #lines == 0 then return end
    local fullText = table.concat(lines, "\n")
    local trimmed = string.match(fullText, "^%s*(.-)%s*$") or ""
    if trimmed == "" then return end

    local resp = LivingJSON.decode(fullText)
    if type(resp) ~= "table" then return end

    local eventId = tostring(resp.eventId or resp.id or "")
    LivingBridgeClient.clearResponseFile()
    if eventId ~= "" and eventId == LivingBridgeClient.lastHandledEventId then
        return
    end
    LivingBridgeClient.lastHandledEventId = eventId
    if eventId ~= "" and eventId == LivingBridgeClient.dialogueRequestPendingId then
        LivingBridgeClient.dialogueRequestPendingId = nil
        LivingBridgeClient.dialogueRequestStartedAt = 0
    end

    local player = type(getPlayer) == "function" and getPlayer() or nil
    local npcId = resp.npcId
    if (not npcId or npcId == "") and player and LivingWorldNPC.getNearestSpawnedNpc then
        local near = LivingWorldNPC.getNearestSpawnedNpc(player, 25.0)
        npcId = near and near.id or nil
    end

    if npcId then
        LivingSurvivorData.applyBridgeUpdate(npcId, resp)
        if LivingNpcActionDispatcher and type(LivingNpcActionDispatcher.apply) == "function"
            and type(resp.action) == "string" and resp.action ~= "" then
            local actionOk, actionError = LivingNpcActionDispatcher.apply(npcId, resp.action, resp.actionArgs)
            if not actionOk and actionError then
                print("[Living Survivors AI] A" .. string.char(231) .. string.char(227) .. "o da LLM n" .. string.char(227) .. "o aplicada: " .. tostring(actionError))
            end
        end
        LivingNpcDetailsUI.refreshIfOpen(npcId)
    end

    if player and type(resp.playerTranscript) == "string" and resp.playerTranscript ~= "" then
        local youLine = "Voce: " .. tostring(resp.playerTranscript)
        if type(player.Say) == "function" then
            pcall(player.Say, player, youLine)
        end
    end

    if npcId and type(resp.reply) == "string" and resp.reply ~= "" then
        local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
        local nick = (s and type(s.nickname) == "string" and s.nickname ~= "") and (" (" .. s.nickname .. ")") or ""
        local npcName = tostring(resp.npcName or (s and s.fullname) or "NPC") .. nick
        local latencyMs = tonumber(resp.responseLatencyMs)
        if not latencyMs and LivingBridgeClient.lastPlayerAudioEndedAt then
            local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
            latencyMs = math.max(0, math.floor(nowMs - LivingBridgeClient.lastPlayerAudioEndedAt + 0.5))
        end
        LivingBridgeClient.lastPlayerAudioEndedAt = nil
        local latencyTag = ""
        if latencyMs and latencyMs >= 0 then
            latencyTag = " [" .. tostring(math.floor(latencyMs + 0.5)) .. "ms]"
        end
        LivingWorldNPC.sayNpcOverhead(npcId, npcName .. latencyTag .. ": " .. tostring(resp.reply), player)
    else
        LivingBridgeClient.lastPlayerAudioEndedAt = nil
    end
end

function LivingBridgeClient.onTick()
    LivingBridgeClient.heartbeatTick = (LivingBridgeClient.heartbeatTick or 0) + 1
    if LivingBridgeClient.heartbeatTick >= 55 then
        LivingBridgeClient.heartbeatTick = 0
        LivingBridgeClient.writeHeartbeat(true)
    end

    LivingBridgeClient.pollTick = (LivingBridgeClient.pollTick or 0) + 1
    if LivingBridgeClient.pollTick >= 3 then
        LivingBridgeClient.pollTick = 0
        pollIncomingAiResponse()
        if LivingRelationshipEnums and not LivingRelationshipEnums.isDownloaded() then
            if LivingRelationshipEnums.ensureDownloaded() then
                LivingSurvivorData.refreshAllLoadedLabels()
                if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                    LivingNpcDetailsUI.refreshIfOpen()
                end
            end
        end
    end
end

function LivingBridgeClient.onMainMenuEnter()
    LivingBridgeClient.writeHeartbeat(false)
    LivingBridgeClient.sendVoiceControl("CANCEL_RECORD")
    LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
    LivingBridgeClient.clearLootIpc()
    clearChannelFile(LivingBridgeClient.channelRequest)
    LivingBridgeClient.dialogueRequestPendingId = nil
    LivingBridgeClient.dialogueRequestStartedAt = 0
end

function LivingBridgeClient.onPlayerDeath()
    LivingBridgeClient.sendVoiceControl("CANCEL_RECORD")
    LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
    LivingBridgeClient.clearLootIpc()
end

Events.OnTick.Add(LivingBridgeClient.onTick)
Events.OnMainMenuEnter.Add(LivingBridgeClient.onMainMenuEnter)
Events.OnPlayerDeath.Add(LivingBridgeClient.onPlayerDeath)

return LivingBridgeClient
