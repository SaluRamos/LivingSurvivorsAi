--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingClientMain.lua
    Descricao: Ponto de entrada do cliente e restauracao da Campanha da Clementine
               (Ato I: Irvington -> Ato II: Edificio Bateman em Louisville | 102.2 MHz).
--]]

require "LivingQuestState"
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

LivingClientMain = {}

function LivingClientMain.onGameStart()
    local s = LivingSurvivorData.getOrCreateMock()
    LivingQuestState.restoreSurvivorFromSave(s)
    local qData = LivingQuestState.getData()

    print("==================================================================")
    print("[Living Survivors AI] Inicializado com sucesso na Build 42!")
    print("[Living Survivors AI] Campanha Ativa: A Promessa para Clarice (Irvington -> Louisville)")
    print("[Living Survivors AI] Walkie-Talkie: 102.2 MHz | Fase Atual: " .. tostring(qData.stage))
    print("==================================================================")
end

Events.OnGameStart.Add(LivingClientMain.onGameStart)
