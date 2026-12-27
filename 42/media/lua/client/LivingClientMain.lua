--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingClientMain.lua
    Funcionalidades do Mod:
      1. Tecla F8 abre seletor de NPCs do servidor (living_npc_roster.json) e spawna o escolhido ao seu lado.
      2. Tecla F7 alterna rapidamente o switch "Seguir" dos NPCs ativos (ou G olhando em 1a pessoa).
      3. Botao direito no NPC -> "Inspecionar NPC" (switches de Seguir e Imortalidade + status de Confianca, Amizade e Romance).
      4. Push-to-Talk (PTT): segure a tecla V perto do NPC para gravar o microfone e solte para enviar o prompt.
--]]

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
require "LivingBridgeClient"
require "LivingVoicePTT"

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
    print("[Living Survivors AI - Fork] NPCs disponiveis no servidor (F8): " .. tostring(#npcs))
    print("==================================================================")
end

Events.OnGameStart.Add(LivingClientMain.onGameStart)

return LivingClientMain
