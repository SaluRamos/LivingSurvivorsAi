--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingClientMain.lua
    Funcionalidades do Mod:
      1. O atalho da lista abre os NPCs disponíveis no servidor (living_npc_roster.json).
      2. O atalho de seguir alterna rapidamente o switch "Seguir" dos NPCs ativos.
      3. Botao direito no NPC -> "Inspecionar NPC" (switches de Seguir e Imortalidade + status de Confianca, Amizade e Romance).
      4. Falar (microfone): segure o atalho configurado para falar perto do NPC e solte para enviar o prompt.
--]]

require "LivingKeybinds"
require "LivingJSON"
require "LivingRelationshipEnums"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingNpcDetailsUI"
require "LivingNpcMapPrint"
require "LivingContextMenu"
require "LivingTeleportUI"
require "LivingViewpointHUD"
require "LivingViewpointQOLCompatibility"
require "LivingBridgeClient"
require "LivingNpcSocial"
require "LivingNpcActionDispatcher"
require "LivingVoicePTT"
pcall(require, "LivingErrorMagnifierFix")

LivingClientMain = {}

function LivingClientMain.onGameStart()
    local enumsReady = LivingRelationshipEnums.initAtMapStart()
    local npcs = LivingRoster.getNpcs(true)
    if enumsReady and LivingSurvivorData and type(LivingSurvivorData.refreshAllLoadedLabels) == "function" then
        LivingSurvivorData.refreshAllLoadedLabels()
    end
    print("==================================================================")
    print("[Living Survivors AI - Fork] Inicializado na Build 42!")
    print("[Living Survivors AI - Fork] Enums do Bridge em cache: " .. tostring(enumsReady and "OK" or "aguardando Bridge"))
    print("[Living Survivors AI - Fork] NPCs disponiveis no servidor (" .. LivingKeybinds.getKeyLabel("openNpcList") .. "): " .. tostring(#npcs))
    print("==================================================================")
end

Events.OnGameStart.Add(LivingClientMain.onGameStart)

return LivingClientMain
