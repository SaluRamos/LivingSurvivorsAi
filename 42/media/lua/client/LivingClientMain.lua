--[[
    Living Survivors AI (Fork - Core Minimalista) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingClientMain.lua
    Funcionalidades ativas (apenas o nucleo essencial):
      1. Instanciar NPCs de living_npc_roster.json nas coordenadas (x, y, z)
      2. Conversar (texto/voz via IPC com LivingSurvivorsAI-Bridge)
      3. Seguir jogador ("Seguindo")
      4. Esperar no local ("Aguardando")
      5. Opcao de invencibilidade (ON/OFF)
    Demais funcionalidades foram desativadas temporariamente (ver README.md).
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingQuestState"
require "LivingI18n"
require "LivingSurvivorData"
require "LivingBridgeClient"
require "LivingWorldNPC"
require "LivingDialogueUI"
require "LivingNpcDetailsUI"
require "LivingContextMenu"

LivingClientMain = {}

function LivingClientMain.onGameStart()
    local npcs = LivingRoster and LivingRoster.getNpcs and LivingRoster.getNpcs(true) or {}
    local first = npcs[1]
    if first then
        local s = LivingSurvivorData.getOrCreateSurvivor(first.id)
        LivingQuestState.restoreSurvivorFromSave(s)
    end

    print("==================================================================")
    print("[Living Survivors AI - Fork (Core)] Inicializado na Build 42!")
    print("[Living Survivors AI - Fork (Core)] NPCs no roster: " .. tostring(#npcs))
    print("[Living Survivors AI - Fork (Core)] Ativo: Spawn, Conversar, Seguir, Esperar, Invencibilidade")
    print("==================================================================")
end

Events.OnGameStart.Add(LivingClientMain.onGameStart)
