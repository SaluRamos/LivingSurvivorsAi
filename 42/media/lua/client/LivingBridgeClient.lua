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
require "LivingNpcDetailsUI"

LivingBridgeClient = LivingBridgeClient or {}
LivingBridgeClient.channelResponse = "living_ai_response.json"
LivingBridgeClient.channelVoiceCmd = "living_voice_cmd.json"
LivingBridgeClient.channelStatusUpdate = "living_status_update.json"
LivingBridgeClient.channelHeartbeat = "living_heartbeat.json"
LivingBridgeClient.heartbeatTick = 0
LivingBridgeClient.pollTick = 0
LivingBridgeClient.lastHandledEventId = nil

function LivingBridgeClient.writeHeartbeat(inGame)
    if type(getFileWriter) ~= "function" then return end

    local nearestPayload = nil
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
        end
    end

    local payload = {
        ts = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000),
        inGame = (inGame ~= false),
        gameTime = gameTimeStr,
        npcWatches = npcWatches,
        npcInventories = npcInventories,
        nearestNpc = nearestPayload
    }

    local writer = getFileWriter(LivingBridgeClient.channelHeartbeat, true, false)
    if writer then
        writer:write(LivingJSON.encode(payload))
        writer:close()
    end
end

function LivingBridgeClient.sendVoiceControl(cmdName, extra)
    if type(getFileWriter) ~= "function" then return false end
    local payload = {
        cmd = tostring(cmdName or ""),
        ts = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            payload[k] = v
        end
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

function LivingBridgeClient.clearResponseFile()
    if type(getFileWriter) == "function" then
        local writer = getFileWriter(LivingBridgeClient.channelResponse, true, false)
        if writer then
            writer:write("")
            writer:close()
        end
    end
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

    local player = type(getPlayer) == "function" and getPlayer() or nil
    local npcId = resp.npcId
    if (not npcId or npcId == "") and player and LivingWorldNPC.getNearestSpawnedNpc then
        local near = LivingWorldNPC.getNearestSpawnedNpc(player, 25.0)
        npcId = near and near.id or nil
    end

    if npcId then
        LivingSurvivorData.applyBridgeUpdate(npcId, resp)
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
        LivingWorldNPC.sayNpcOverhead(npcId, npcName .. ": " .. tostring(resp.reply), player)
    end
end

function LivingBridgeClient.onTick()
    LivingBridgeClient.heartbeatTick = (LivingBridgeClient.heartbeatTick or 0) + 1
    if LivingBridgeClient.heartbeatTick >= 55 then
        LivingBridgeClient.heartbeatTick = 0
        LivingBridgeClient.writeHeartbeat(true)
    end

    LivingBridgeClient.pollTick = (LivingBridgeClient.pollTick or 0) + 1
    if LivingBridgeClient.pollTick >= 12 then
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
end

function LivingBridgeClient.onPlayerDeath()
    LivingBridgeClient.sendVoiceControl("CANCEL_RECORD")
    LivingBridgeClient.sendVoiceControl("STOP_AUDIO")
end

Events.OnTick.Add(LivingBridgeClient.onTick)
Events.OnMainMenuEnter.Add(LivingBridgeClient.onMainMenuEnter)
Events.OnPlayerDeath.Add(LivingBridgeClient.onPlayerDeath)

return LivingBridgeClient
