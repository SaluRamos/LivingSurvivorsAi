--[[
    Living Survivors AI (Fork - Core Minimalista) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingContextMenu.lua
    Menu de contexto reduzido exclusivamente as funcionalidades essenciais:
      - Conversar (abre LivingDialogueUI em modo presencial)
      - Seguir ("Seguindo")
      - Esperar no local ("Aguardando")
      - Invencibilidade (ON / OFF)
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingDialogueUI"
require "LivingSurvivorData"
require "LivingWorldNPC"

LivingContextMenu = {}

local function getRosterNpcIdFromModData(md)
    if not md or not md.livingSurvivorId then return nil end
    if LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(md.livingSurvivorId) then
        return md.livingSurvivorId
    end
    return tostring(md.livingSurvivorId)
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

    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    local isInv = LivingWorldNPC.isNpcInvincible and LivingWorldNPC.isNpcInvincible(npcId) or false
    local headerLabel = tostring(s.fullname or "Sobrevivente") .. " (" .. tostring(s.profession or "Sobrevivente") .. ")"
    local npcMenu = context:addOption(headerLabel, nil, nil)
    local subMenu = ISContextMenu and ISContextMenu:getNew(context) or context:getNew(context)
    context:addSubMenu(npcMenu, subMenu)

    subMenu:addOption("Conversar", playerObj, function()
        LivingDialogueUI.openDialogue(s, "FACE_TO_FACE")
    end)

    subMenu:addOption("Seguir (Me Siga)", playerObj, function()
        LivingWorldNPC.setSimpleOrder(npcId, "Seguindo")
    end)

    subMenu:addOption("Esperar no Local", playerObj, function()
        LivingWorldNPC.setSimpleOrder(npcId, "Aguardando")
    end)

    local invLabel = isInv and "Invencibilidade: LIGADA (Desligar)" or "Invencibilidade: DESLIGADA (Ligar)"
    subMenu:addOption(invLabel, playerObj, function()
        LivingWorldNPC.toggleNpcInvincible(npcId)
    end)
end

LivingContextMenu.onKeyPressed = function(key)
    local keyK = (Keyboard and Keyboard.KEY_K) or 37
    local keyV = (Keyboard and Keyboard.KEY_V) or 47

    if key == keyV then
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
            if LivingDialogueUI.instance.textEntry and LivingDialogueUI.instance.textEntry:isFocused() then
                return
            end
            if LivingDialogueUI.instance.toggleVoiceRecording then
                LivingDialogueUI.instance:toggleVoiceRecording()
            end
        end
        return
    end

    if key == keyK or key == 37 then
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance.textEntry and LivingDialogueUI.instance.textEntry:isFocused() then
            return
        end
        if LivingDialogueUI and LivingDialogueUI.toggleDialogue then
            LivingDialogueUI.toggleDialogue()
        end
    end
end

if Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(LivingContextMenu.onFillWorldObjectContextMenu)
end
if Events.OnKeyPressed then
    Events.OnKeyPressed.Add(LivingContextMenu.onKeyPressed)
end
