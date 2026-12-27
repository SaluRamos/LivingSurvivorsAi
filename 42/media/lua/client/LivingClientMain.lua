--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingClientMain.lua
    Descricao: Ponto de entrada do cliente e restauracao da Campanha da Clementine
               (Ato I: Irvington -> Ato II: Edificio Bateman em Louisville | 102.2 MHz).
--]]

require "LivingQuestState"
require "LivingRoster"
require "LivingI18n"
require "LivingPsychology"
require "LivingSocialSystem"
require "LivingDecisions"
require "LivingSurvivorData"
require "LivingRadioClient"
require "LivingWorldNPC"
require "LivingSocialManager"
require "LivingDecisionsUI"
require "LivingDialogueUI"
require "LivingContextMenu"
require "LivingTeleportUI"

LivingClientMain = {}

function LivingClientMain.onGameStart()
    local npcs = LivingRoster and LivingRoster.getNpcs and LivingRoster.getNpcs(true) or {}
    local first = npcs[1]
    if first then
        local s = LivingSurvivorData.getOrCreateSurvivor(first.id)
        LivingQuestState.restoreSurvivorFromSave(s)
    end

    print("==================================================================")
    print("[Living Survivors AI - Fork] Inicializado com sucesso na Build 42!")
    print("[Living Survivors AI - Fork] Modo Roster Dinamico: " .. tostring(#npcs) .. " NPC(s) em living_npc_roster.json")
    print("[Living Survivors AI - Fork] Teleporte rapido integrado na tecla [F8]")
    print("==================================================================")
end

Events.OnGameStart.Add(LivingClientMain.onGameStart)
