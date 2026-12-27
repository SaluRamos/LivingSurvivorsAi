--[[
    Living Survivors AI (Fork - Core Minimalista) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingContextMenu.lua
    - Clique direito no NPC exibe "Ver detalhes do NPC" (abre LivingNpcDetailsUI com switches
      de Seguir jogador e Invencibilidade sem aggro de zumbi).
    - Segurar tecla [V] grava audio (Push-to-Talk) e soltar [V] envia para a LLM do character.
    - Tecla [K] abre/fecha a janela de dialogo.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingDialogueUI"
require "LivingNpcDetailsUI"
require "LivingSurvivorData"
require "LivingBridgeClient"
require "LivingWorldNPC"

LivingContextMenu = {}
LivingContextMenu._holdingPtt = false
LivingContextMenu._pttTargetSurvivor = nil

local function getRosterNpcIdFromModData(md)
    if not md or not md.livingSurvivorId then return nil end
    if LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(md.livingSurvivorId) then
        return md.livingSurvivorId
    end
    return tostring(md.livingSurvivorId)
end

local function resolveActiveOrNearestSurvivor()
    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance.survivor then
        return LivingDialogueUI.instance.survivor
    end
    if LivingNpcDetailsUI and LivingNpcDetailsUI.window and LivingNpcDetailsUI.window.npcId then
        return LivingSurvivorData.getOrCreateSurvivor(LivingNpcDetailsUI.window.npcId)
    end
    local p = getPlayer()
    if p and LivingRoster and LivingWorldNPC and LivingWorldNPC.findExistingCompanion then
        local bestId = nil
        local bestDist = 999999
        local pX, pY = p:getX(), p:getY()
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            local ch = LivingWorldNPC.findExistingCompanion(npc.id)
            if ch and not ch:isDead() then
                local dx = pX - ch:getX()
                local dy = pY - ch:getY()
                local d = math.sqrt(dx * dx + dy * dy)
                if d < bestDist then
                    bestDist = d
                    bestId = npc.id
                end
            end
        end
        if bestId then
            return LivingSurvivorData.getOrCreateSurvivor(bestId)
        end
    end
    return LivingSurvivorData.getOrCreateSurvivor(nil)
end

local function isTextInputFocused()
    return LivingDialogueUI
        and LivingDialogueUI.instance
        and LivingDialogueUI.instance.textEntry
        and LivingDialogueUI.instance.textEntry:isFocused()
end

LivingContextMenu.onFillWorldObjectContextMenu = function(playerNum, context, worldobjects, test)
    if test then return true end
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end

    local npcChar = nil
    local npcId = nil

    for _, obj in ipairs(worldobjects or {}) do
        if obj and type(obj.getModData) == "function" then
            local md = obj:getModData()
            if md and (md.isLivingSurvivor == true or md.livingSurvivorId) then
                npcChar = obj
                npcId = getRosterNpcIdFromModData(md)
                break
            end
        end
    end

    if not npcChar and worldobjects and worldobjects[1] and type(worldobjects[1].getSquare) == "function" then
        local sq = worldobjects[1]:getSquare()
        if sq and type(sq.getMovingObjects) == "function" then
            local moving = sq:getMovingObjects()
            if moving then
                for i = 0, moving:size() - 1 do
                    local obj = moving:get(i)
                    if obj and type(obj.getModData) == "function" then
                        local md = obj:getModData()
                        if md and (md.isLivingSurvivor == true or md.livingSurvivorId) then
                            npcChar = obj
                            npcId = getRosterNpcIdFromModData(md)
                            break
                        end
                    end
                end
            end
        end
    end

    if not npcChar or not npcId then return end

    context:addOption("Ver detalhes do NPC", playerObj, function()
        LivingNpcDetailsUI.open(npcId)
    end)
end

-- Push-to-Talk: segurar [V] inicia gravacao, soltar [V] envia para a LLM do character
LivingContextMenu.onKeyStartPressed = function(key)
    local keyV = (Keyboard and Keyboard.KEY_V) or 47
    if key ~= keyV then return end
    if isTextInputFocused() then return end
    if LivingContextMenu._holdingPtt then return end

    local s = resolveActiveOrNearestSurvivor()
    if not s then return end
    LivingContextMenu._holdingPtt = true
    LivingContextMenu._pttTargetSurvivor = s

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance.isRecordingMic = true
        if LivingDialogueUI.instance.updateVoiceButtonStyle then
            LivingDialogueUI.instance:updateVoiceButtonStyle()
        end
    end
    LivingBridgeClient.stopVoicePlayback()
    LivingBridgeClient.startVoiceRecording()
    local p = getPlayer()
    if p and HaloTextHelper and HaloTextHelper.addText then
        pcall(HaloTextHelper.addText, p, "Gravando voz para " .. tostring(s.fullname or "NPC") .. "... (solte V)", HaloTextHelper.getColorGreen())
    end
end

LivingContextMenu.onKeyPressed = function(key)
    local keyK = (Keyboard and Keyboard.KEY_K) or 37
    local keyV = (Keyboard and Keyboard.KEY_V) or 47

    if key == keyV then
        if not LivingContextMenu._holdingPtt then return end
        LivingContextMenu._holdingPtt = false
        local targetS = LivingContextMenu._pttTargetSurvivor or resolveActiveOrNearestSurvivor()
        LivingContextMenu._pttTargetSurvivor = nil
        if not targetS then
            LivingBridgeClient.cancelVoiceRecording()
            return
        end

        if LivingDialogueUI and LivingDialogueUI.instance then
            LivingDialogueUI.instance.isRecordingMic = false
            LivingDialogueUI.instance.isAwaitingResponse = true
            LivingDialogueUI.instance.awaitingVoiceInput = true
            if LivingDialogueUI.instance.updateVoiceButtonStyle then
                LivingDialogueUI.instance:updateVoiceButtonStyle()
            end
        end

        LivingBridgeClient.stopAndSendVoiceRequest(targetS, "FACE_TO_FACE",
            function(resp)
                if LivingDialogueUI and LivingDialogueUI.instance then
                    LivingDialogueUI.instance.isAwaitingResponse = false
                    LivingDialogueUI.instance.awaitingVoiceInput = false
                    local transcript = tostring(resp.playerTranscript or "[Voz]")
                    LivingSurvivorData.addMessage(targetS, "Voce (Voz)", true, transcript)
                    LivingDialogueUI.instance:applyOnlineAIResponse(targetS, "FACE_TO_FACE", resp, transcript)
                else
                    LivingBridgeClient.applyStatusDeltasToSurvivor(targetS, resp)
                    if resp.reply and LivingWorldNPC and LivingWorldNPC.sayCompanionOverhead then
                        LivingWorldNPC.sayCompanionOverhead(targetS.id, tostring(targetS.fullname or "NPC") .. ": " .. tostring(resp.reply))
                    end
                end
            end,
            function(reason)
                if LivingDialogueUI and LivingDialogueUI.instance then
                    LivingDialogueUI.instance.isAwaitingResponse = false
                    LivingDialogueUI.instance.awaitingVoiceInput = false
                end
                print("[LivingContextMenu] Erro no PTT [V]: " .. tostring(reason))
            end
        )
        return
    end

    if key == keyK or key == 37 then
        if isTextInputFocused() then return end
        if LivingDialogueUI and LivingDialogueUI.toggleDialogue then
            LivingDialogueUI.toggleDialogue()
        end
    end
end

if Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(LivingContextMenu.onFillWorldObjectContextMenu)
end
if Events.OnKeyStartPressed then
    Events.OnKeyStartPressed.Add(LivingContextMenu.onKeyStartPressed)
end
if Events.OnKeyPressed then
    Events.OnKeyPressed.Add(LivingContextMenu.onKeyPressed)
end
