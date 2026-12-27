--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/server/LivingEmergencyRadio.lua
    Descricao: Estacao dedicada no DynamicRadio na frequencia 102.2 MHz ("Walkie-Talkie Clem")
               que transmite o sinal de socorro da jovem Clementine (12 anos) em Irvington
               e seus chamados ansiosos enquanto o jogador procura seus pais em Louisville.
--]]

require "radio/ISDynamicRadio"
require "LivingQuestState"

LivingEmergencyRadio = {
    channelUUID = "LSAI-CLARICE-1022",
    channelName = "Walkie-Talkie Clarice",
    frequency = 102200,
    channel = nil,
    lastAiredSlot = -1
}

function LivingEmergencyRadio.enabled()
    if type(isClient) == "function" and isClient() then return false end
    -- No fork custom roster, a campanha fixa de 102.2 MHz (Clarice) fica desativada
    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE == true then
        return false
    end
    return true
end

function LivingEmergencyRadio.buildBroadcastLines()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    local stage = qData and qData.stage or "STAGE_0_BROADCAST"

    if stage == "STAGE_5_TOLD_CLEM_BY_RADIO" or stage == "STAGE_6_GUARDIAN_BOND" or stage == "STAGE_2_CLEM_RESCUED" then
        return nil
    end

    if stage == "STAGE_3_LOUISVILLE_SIEGE" or stage == "STAGE_4_PARENTS_FOUND_DEAD" then
        return {
            { r = 0.55, g = 0.95, b = 0.65, text = "[102.2 MHz - WALKIE-TALKIE]: *KZZZT* ... respiracao apreensiva na linha..." },
            { r = 0.85, g = 0.95, b = 0.80, text = "Clarice: Voce esta me ouvindo na 102.2? Ja conseguiu entrar no Saguao do Aeroporto de Louisville?" },
            { r = 0.95, g = 0.85, b = 0.55, text = "Clarice: Por favor, me diz que encontrou meu pai e minha mae no aeroporto! Me chama no walkie-talkie assim que achar eles..." }
        }
    end

    if (qData and qData.clemSpawnedInHouse == true) or not (stage == "STAGE_0_BROADCAST" or stage == "STAGE_1_HOUSE_JOURNEY") then
        return nil
    end

    local urg = LivingQuestState and LivingQuestState.getUrgencyInfo and LivingQuestState.getUrgencyInfo() or { level = "MODERADA" }

    if urg.level == "CRITICA" then
        return {
            { r = 0.95, g = 0.45, b = 0.35, text = "[102.2 MHz - PILHAS FRACAS]: *KZZZT* ... choro baixinho no walkie-talkie..." },
            { r = 0.95, g = 0.65, b = 0.40, text = "Clarice: *chiado*... Alguem me escuta na 102.2? Eu estou com muita fome aqui na minha casa em Irvington..." },
            { r = 0.95, g = 0.55, b = 0.35, text = "Clarice: A minha baba morreu e fiquei sozinha trancada dentro de casa... Por favor, vem me ajudar!" }
        }
    elseif urg.level == "ALTA" then
        return {
            { r = 0.95, g = 0.80, b = 0.35, text = "[102.2 MHz - SINAL DE WALKIE-TALKIE]: *KZZZT* ... Chamado na frequencia 102.2 MHz..." },
            { r = 0.95, g = 0.85, b = 0.50, text = "Clarice: Alo? Pai? Mae? Aqui e a Clarice... A comida da nossa casa em Irvington acabou." },
            { r = 0.95, g = 0.75, b = 0.45, text = "Clarice: Se alguem bom estiver ouvindo meu walkie-talkie na 102.2 MHz, por favor venha me buscar em Irvington antes que os monstros quebrem as janelas!" }
        }
    else
        return {
            { r = 0.55, g = 0.95, b = 0.65, text = "[102.2 MHz - WALKIE-TALKIE]: *KZZZT* ... Voz de menina chamando na frequencia 102.2 MHz..." },
            { r = 0.85, g = 0.95, b = 0.80, text = "Clarice: Alo? Tem alguem ai? Meu nome e Clarice, eu tenho 12 anos, a minha baba morreu e fiquei sozinha na minha casa em Irvington, perto da minha casa na arvore!" },
            { r = 0.85, g = 0.95, b = 0.80, text = "Clarice: Estou com medo dos monstros la fora... Se voce tiver um Walkie-Talkie, fala comigo na 102.2 MHz, por favor!" }
        }
    end
end

function LivingEmergencyRadio.OnEveryHour(channel, time)
    if not LivingEmergencyRadio.enabled() or channel == nil or time == nil then return end

    local day = time:getNightsSurvived() or 0
    local hour = time:getHour() or 0
    local slot = day * 24 + hour
    if LivingEmergencyRadio.lastAiredSlot == slot then return end

    if channel:getAiringBroadcast() ~= nil then
        return
    end

    local lines = LivingEmergencyRadio.buildBroadcastLines()
    if not lines or #lines == 0 then return end

    local ok = pcall(function()
        local bc = RadioBroadCast.new(LivingEmergencyRadio.channelUUID .. "-" .. tostring(slot), -1, -1)
        for _, ln in ipairs(lines) do
            bc:AddRadioLine(RadioLine.new(ln.text, ln.r, ln.g, ln.b))
        end
        channel:setAiringBroadcast(bc)
        LivingEmergencyRadio.lastAiredSlot = slot
    end)

    if not ok then
        print("[LivingEmergencyRadio] Aviso: nao foi possivel emitir transmissao horaria em 102.2 MHz.")
    end
end

function LivingEmergencyRadio.register()
    if type(isClient) == "function" and isClient() then return end
    if type(DynamicRadio) ~= "table" then return end

    if type(DynamicRadio.channels) == "table" then
        for i = #DynamicRadio.channels, 1, -1 do
            if DynamicRadio.channels[i] and DynamicRadio.channels[i].uuid == LivingEmergencyRadio.channelUUID then
                table.remove(DynamicRadio.channels, i)
            end
        end
    end

    if type(DynamicRadio.scripts) == "table" then
        for i, script in ipairs(DynamicRadio.scripts) do
            if script and script.channelUUID == LivingEmergencyRadio.channelUUID then
                DynamicRadio.scripts[i] = LivingEmergencyRadio
                return
            end
        end
        table.insert(DynamicRadio.scripts, LivingEmergencyRadio)
    end
end

function LivingEmergencyRadio.start()
    if not LivingEmergencyRadio.enabled() then return end
    local ch = LivingEmergencyRadio.channel
    if ch ~= nil and type(getGameTime) == "function" then
        LivingEmergencyRadio.OnEveryHour(ch, getGameTime())
    end
end

function LivingEmergencyRadio.load(manager)
    LivingEmergencyRadio.channel = nil
    if type(DynamicRadio) == "table" and type(DynamicRadio.cache) == "table" then
        DynamicRadio.cache[LivingEmergencyRadio.channelUUID] = nil
    end

    if not LivingEmergencyRadio.enabled() or manager == nil then return false end

    local freq = LivingEmergencyRadio.frequency
    local channel = manager:getRadioChannel(LivingEmergencyRadio.channelUUID)
    if channel == nil then
        local candidate = DynamicRadioChannel.new(
            LivingEmergencyRadio.channelName,
            freq,
            ChannelCategory.Radio,
            LivingEmergencyRadio.channelUUID
        )
        manager:AddChannel(candidate, false)
        channel = manager:getRadioChannel(LivingEmergencyRadio.channelUUID)
    end

    if channel == nil then
        print("[LivingEmergencyRadio] ERRO: Falha ao registrar canal 102.2 MHz.")
        return false
    end

    LivingEmergencyRadio.channel = channel
    if type(DynamicRadio) == "table" and type(DynamicRadio.cache) == "table" then
        DynamicRadio.cache[LivingEmergencyRadio.channelUUID] = channel
    end
    LivingEmergencyRadio.start()
    print("[LivingEmergencyRadio] [+] Canal 'Walkie-Talkie Clarice' ativo em 102.2 MHz!")
    return true
end

LivingEmergencyRadio.register()

if type(Events) == "table" then
    if Events.OnLoadRadioScripts ~= nil then Events.OnLoadRadioScripts.Add(LivingEmergencyRadio.load) end
    if Events.OnGameStart ~= nil then Events.OnGameStart.Add(LivingEmergencyRadio.start) end
end

return LivingEmergencyRadio
