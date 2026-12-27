--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingRadioClient.lua
    Descricao: Sistema cliente de Walkie-Talkie / Radio da Campanha da Clementine (102.2 MHz):
               1. Interceptacao automatica do SOS infantil da Clementine em qualquer radio ligado;
               2. Injecao automatica do preset "Walkie-Talkie Clem (102.2)" nos aparelhos;
               3. Botao interativo dentro da janela nativa ISRadioWindow do Project Zomboid;
               4. Suporte continuo ao radio em Irvington (Ato I) e no 27o andar de Louisville (Ato II)
                  para dar a noticia sobre Ed e Diana pelo Walkie-Talkie!
--]]

require "LivingJSON"
require "LivingQuestState"
require "LivingSurvivorData"

pcall(require, "RadioCom/ISRadioWindow")
pcall(require, "RadioCom/RadioWindowModules/RWMChannel")

LivingRadioClient = LivingRadioClient or {}
LivingRadioClient.tickCounter = 0
LivingRadioClient.checkIntervalTicks = 90
LivingRadioClient.listenTicksAccum = 0
LivingRadioClient.pendingRelayQueue = {}
LivingRadioClient.relayTickTimer = 0
LivingRadioClient.hookedRadioWindow = false
LivingRadioClient.hookedPresetModule = false

function LivingRadioClient.getDeviceData(obj)
    if not obj then return nil end
    if type(obj.getDeviceData) == "function" then
        local ok, data = pcall(obj.getDeviceData, obj)
        if ok and data then
            local isTv = false
            pcall(function()
                if type(data.getIsTelevision) == "function" and data:getIsTelevision() then isTv = true end
            end)
            if not isTv then return data end
        end
    end
    return nil
end

function LivingRadioClient.hasPower(data)
    if not data then return false end
    local okOn, isOn = pcall(function() return type(data.getIsTurnedOn) == "function" and data:getIsTurnedOn() end)
    if okOn and isOn then
        local okBat, isBat = pcall(function() return type(data.getIsBatteryPowered) == "function" and data:getIsBatteryPowered() end)
        if okBat and isBat then
            local pwr = 0
            pcall(function() if type(data.getPower) == "function" then pwr = tonumber(data:getPower()) or 0 end end)
            return pwr > 0.001
        end
        return true
    end

    local okBat2, isBat2 = pcall(function() return type(data.getIsBatteryPowered) == "function" and data:getIsBatteryPowered() end)
    if okBat2 and isBat2 then
        local pwr = 0
        pcall(function() if type(data.getPower) == "function" then pwr = tonumber(data:getPower()) or 0 end end)
        return pwr > 0.001
    end

    local canPower = false
    pcall(function()
        if type(data.canBePoweredHere) == "function" and data:canBePoweredHere() then canPower = true end
    end)
    return canPower
end

function LivingRadioClient.canTransmit(data)
    if not data then return false end
    local noTx = true
    pcall(function()
        if type(data.isNoTransmit) == "function" then
            noTx = data:isNoTransmit() == true
        else
            noTx = false
        end
    end)
    if noTx then return false end

    local minF, maxF = 0, 999999
    pcall(function()
        if type(data.getMinChannelRange) == "function" then minF = tonumber(data:getMinChannelRange()) or 0 end
        if type(data.getMaxChannelRange) == "function" then maxF = tonumber(data:getMaxChannelRange()) or 999999 end
    end)
    return LivingQuestState.CLEM_FREQUENCY >= minF and LivingQuestState.CLEM_FREQUENCY <= maxF
end

function LivingRadioClient.ensurePresetOnDevice(data)
    if not data then return false end
    local ok = false
    pcall(function()
        local minF = type(data.getMinChannelRange) == "function" and tonumber(data:getMinChannelRange()) or 0
        local maxF = type(data.getMaxChannelRange) == "function" and tonumber(data:getMaxChannelRange()) or 999999

        local bank = type(data.getDevicePresets) == "function" and data:getDevicePresets() or nil
        if not bank then return end
        local list = type(bank.getPresets) == "function" and bank:getPresets() or nil
        if not list then return end

        local maxP = (type(bank.getMaxPresets) == "function" and tonumber(bank:getMaxPresets())) or 10
        if maxP < 14 and type(bank.setMaxPresets) == "function" then
            pcall(bank.setMaxPresets, bank, 14)
            maxP = (type(bank.getMaxPresets) == "function" and tonumber(bank:getMaxPresets())) or 14
        end

        local unlockedChannels = (LivingQuestState and LivingQuestState.getUnlockedRadioChannels and LivingQuestState.getUnlockedRadioChannels()) or {
            {
                id = "survivor_clementine_01",
                freq = LivingQuestState.CLEM_FREQUENCY,
                presetName = LivingQuestState.CLEM_PRESET_NAME
            }
        }

        local campaignFreqs = {
            [102200] = true,
            [94800]  = true,
            [98600]  = true,
            [107400] = true
        }

        local seenFreq = {}
        local changed = false

        for _, ch in ipairs(unlockedChannels) do
            local freq = tonumber(ch.freq)
            if freq and not seenFreq[freq] and freq >= minF and freq <= maxF then
                seenFreq[freq] = true
                local alreadyExists = false
                for i = 0, list:size() - 1 do
                    local entry = list:get(i)
                    if entry and type(entry.getFrequency) == "function" and entry:getFrequency() == freq then
                        alreadyExists = true
                        break
                    end
                end

                if not alreadyExists and PresetEntry and type(PresetEntry.new) == "function" then
                    if list:size() >= maxP and list:size() > 0 then
                        for rmIdx = list:size() - 1, 0, -1 do
                            local oldEntry = list:get(rmIdx)
                            local oldF = oldEntry and type(oldEntry.getFrequency) == "function" and oldEntry:getFrequency() or 0
                            if not campaignFreqs[oldF] then
                                list:remove(rmIdx)
                                break
                            end
                        end
                    end
                    if list:size() < maxP then
                        local pName = LivingFixText(ch.presetName or "Canal Sobrevivente")
                        list:add(PresetEntry.new(pName, freq))
                        changed = true
                    end
                end
                ok = true
            end
        end

        if changed and type(data.transmitPresets) == "function" then
            data:transmitPresets()
        end
    end)
    return ok
end

function LivingRadioClient.getSurvivorForFrequency(freq)
    local f = tonumber(freq) or 0
    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE and LivingRoster then
        local npc = LivingRoster.getNpcByFrequency(f)
        if npc then
            return LivingSurvivorData.getOrCreateSurvivor(npc.id), LivingRoster.getRadioMetaForNpc(npc)
        end
        return nil, nil
    end
    if f == LivingQuestState.CLEM_FREQUENCY then
        return LivingSurvivorData.getOrCreateMock(), LivingQuestState.getSurvivorRadioMeta("survivor_clementine_01")
    elseif f == 94800 and LivingQuestState.isCompanionUnlocked("survivor_kenny_01") then
        return LivingSurvivorData.getOrCreateSurvivor("survivor_kenny_01"), LivingQuestState.getSurvivorRadioMeta("survivor_kenny_01")
    elseif f == 98600 and LivingQuestState.isCompanionUnlocked("survivor_glenn_01") then
        local activeId = (LivingRadioClient.last986SurvivorId == "survivor_maggie_01") and "survivor_maggie_01" or "survivor_glenn_01"
        return LivingSurvivorData.getOrCreateSurvivor(activeId), LivingQuestState.getSurvivorRadioMeta(activeId)
    elseif f == 107400 and LivingQuestState.isCompanionUnlocked("survivor_rick_01") then
        return LivingSurvivorData.getOrCreateSurvivor("survivor_rick_01"), LivingQuestState.getSurvivorRadioMeta("survivor_rick_01")
    end
    return nil, nil
end

function LivingRadioClient.collectNearbyRadios(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local list = {}
    local seen = {}
    if not p then return list end

    local function pushCandidate(dev, kind, dist)
        if not dev or seen[dev] then return end
        local data = LivingRadioClient.getDeviceData(dev)
        if not data then return end
        seen[dev] = true

        local isOn = false
        local chan = 0
        local name = ("R" .. string.char(225) .. "dio")
        pcall(function()
            if type(data.getIsTurnedOn) == "function" then isOn = data:getIsTurnedOn() == true end
            if type(data.getChannel) == "function" then chan = tonumber(data:getChannel()) or 0 end
            if type(data.getDeviceName) == "function" then name = tostring(data:getDeviceName() or ("R" .. string.char(225) .. "dio")) end
        end)

        table.insert(list, {
            device = dev,
            data = data,
            kind = kind,
            dist = dist or 0,
            isOn = isOn,
            channel = chan,
            name = name,
            hasPower = LivingRadioClient.hasPower(data),
            canTransmit = LivingRadioClient.canTransmit(data)
        })
    end

    pcall(function()
        if type(p.getPrimaryHandItem) == "function" then pushCandidate(p:getPrimaryHandItem(), "held", 0) end
        if type(p.getSecondaryHandItem) == "function" then pushCandidate(p:getSecondaryHandItem(), "held", 0) end
        if type(p.getEquipedRadio) == "function" then pushCandidate(p:getEquipedRadio(), "held", 0) end
    end)

    pcall(function()
        local inv = type(p.getInventory) == "function" and p:getInventory() or nil
        local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
        if items then
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it then
                    pushCandidate(it, "inventory", 0.5)
                    if type(it.getCategory) == "function" and it:getCategory() == "Container" and type(it.getInventory) == "function" then
                        local sub = it:getInventory()
                        local subItems = sub and type(sub.getItems) == "function" and sub:getItems() or nil
                        if subItems then
                            for j = 0, subItems:size() - 1 do
                                pushCandidate(subItems:get(j), "inventory", 0.8)
                            end
                        end
                    end
                end
            end
        end
    end)

    pcall(function()
        local veh = (type(p.getVehicle) == "function" and p:getVehicle()) or (type(p.getNearVehicle) == "function" and p:getNearVehicle())
        if veh and type(veh.getPartById) == "function" then
            local radioPart = veh:getPartById("Radio")
            if radioPart then
                pushCandidate(radioPart, "vehicle", 1.0)
            end
        end
    end)

    pcall(function()
        local px, py, pz = p:getX(), p:getY(), p:getZ()
        if type(getZomboidRadio) == "function" and getZomboidRadio() and type(getZomboidRadio().getDevices) == "function" then
            local devs = getZomboidRadio():getDevices()
            if devs then
                for i = 0, math.min(devs:size() - 1, 200) do
                    local d = devs:get(i)
                    if d and type(d.getX) == "function" and type(d.getY) == "function" and type(d.getZ) == "function" then
                        local dz = math.abs((d:getZ() or 0) - pz)
                        if dz <= 1 then
                            local dist = math.sqrt(((d:getX() or 0) - px)^2 + ((d:getY() or 0) - py)^2)
                            if dist <= 10 then
                                pushCandidate(d, "world", dist)
                            end
                        end
                    end
                end
            end
        end
    end)

    return list
end

function LivingRadioClient.emitRadioSpeech(text, r, g, b, targetCandidate)
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not p or not text then return end

    local clean = LivingFixText(string.gsub(text, "\n", " "))
    if string.len(clean) > 118 then
        clean = string.sub(clean, 1, 115) .. "..."
    end

    local colR = r or 0.55
    local colG = g or 0.95
    local colB = b or 0.65

    local cand = targetCandidate
    if not cand then
        local radios = LivingRadioClient.collectNearbyRadios(p)
        for _, c in ipairs(radios) do
            if c.isOn and c.hasPower then
                cand = c
                break
            end
        end
    end

    pcall(function()
        local emitter = type(p.getEmitter) == "function" and p:getEmitter() or nil
        if emitter and type(emitter.playSound) == "function" then
            emitter:playSound("TuneRadio")
        end
    end)

    local emitted = false
    if cand and cand.device then
        pcall(function()
            local dev = cand.device
            if cand.kind == "world" and type(dev.Say) == "function" then
                dev:Say(clean)
                emitted = true
            elseif type(dev.AddDeviceText) == "function" then
                dev:AddDeviceText(clean, colR, colG, colB, nil, nil, -1)
                emitted = true
            elseif type(dev.Say) == "function" then
                dev:Say(clean)
                emitted = true
            end
        end)
    end

    if not emitted and type(p.Say) == "function" then
        pcall(p.Say, p, clean)
    end
end

-- Verifica se o jogador pode falar com a Clementine agora (Presencialmente OU via Walkie-Talkie 102.2 MHz)
function LivingRadioClient.getCommunicationStatus(player, clemEntity)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then
        return { canTalk = false, mode = "NONE", reason = "Sem jogador ativo." }
    end

    local qData = LivingQuestState.getData()

    -- 1. Checa se esta cara a cara com a Clementine no mundo (exceto quando precisa contar pelo radio no 27o andar)
    if clemEntity and not clemEntity:isDead() then
        local dx = p:getX() - clemEntity:getX()
        local dy = p:getY() - clemEntity:getY()
        local dist = math.sqrt(dx * dx + dy * dy)
        local dz = math.abs((p:getZ() or 0) - (clemEntity:getZ() or 0))
        if dist <= 10.0 and dz <= 1.5 and qData.stage ~= LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            return {
                canTalk = true,
                mode = "FACE_TO_FACE",
                distance = dist,
                reason = "Conversa presencial com a Clarice."
            }
        end
    end

    -- 2. Checa Walkie-Talkies / Radios proximos ou no inventario
    local radios = LivingRadioClient.collectNearbyRadios(p)
    local freq = LivingQuestState.CLEM_FREQUENCY
    local untunedTransmitter = nil
    local receiveOnlyAtFreq = nil

    for _, c in ipairs(radios) do
        if c.canTransmit then
            if c.isOn and c.hasPower and c.channel == freq then
                return {
                    canTalk = true,
                    mode = "RADIO",
                    candidate = c,
                    reason = "Conectado com a Clarice via " .. c.name .. " em 102.2 MHz."
                }
            elseif c.hasPower and not untunedTransmitter then
                untunedTransmitter = c
            end
        else
            if c.isOn and c.hasPower and c.channel == freq then
                receiveOnlyAtFreq = c
            end
        end
    end

    if receiveOnlyAtFreq then
        return {
            canTalk = false,
            mode = "RECEIVE_ONLY",
            candidate = receiveOnlyAtFreq,
            untunedTransmitter = untunedTransmitter,
            reason = ("Este r" .. string.char(225) .. "dio s" .. string.char(243) .. " recebe " .. string.char(225) .. "udio! Use um Walkie-Talkie ou R" .. string.char(225) .. "dio Amador (HAM) na 102.2 MHz para falar com a Clarice.")
        }
    end

    if untunedTransmitter then
        return {
            canTalk = false,
            mode = "UNTUNED_TX",
            untunedTransmitter = untunedTransmitter,
            reason = ("Voc" .. string.char(234) .. " tem um ") .. untunedTransmitter.name .. ", mas ele precisa estar LIGADO e sintonizado em 102.2 MHz para falar com a Clarice!"
        }
    end

    return {
        canTalk = false,
        mode = "NO_RADIO",
        reason = ("Preciso de um Walkie-Talkie ligado na frequ" .. string.char(234) .. "ncia 102.2 MHz para falar com a Clarice " .. string.char(224) .. " dist" .. string.char(226) .. "ncia.")
    }
end

function LivingRadioClient.tuneTransmitterToSurvivor(survivorId, deviceOrCandidate)
    local sId = survivorId or "survivor_clementine_01"
    if sId == "survivor_elena_01" then sId = "survivor_clementine_01" end
    if sId == "survivor_glenn_01" or sId == "survivor_maggie_01" then
        LivingRadioClient.last986SurvivorId = sId
    end

    local meta = LivingQuestState.getSurvivorRadioMeta(sId)
    local targetFreq = meta.freq or LivingQuestState.CLEM_FREQUENCY

    local data = nil
    local devObj = nil

    if type(deviceOrCandidate) == "table" and deviceOrCandidate.data then
        data = deviceOrCandidate.data
        devObj = deviceOrCandidate.device
    elseif deviceOrCandidate then
        devObj = deviceOrCandidate
        data = LivingRadioClient.getDeviceData(deviceOrCandidate)
    end

    if not data then
        local p = type(getPlayer) == "function" and getPlayer() or nil
        local radios = LivingRadioClient.collectNearbyRadios(p)
        for _, c in ipairs(radios) do
            if c.canTransmit and c.hasPower then
                data = c.data
                devObj = c.device
                break
            end
        end
    end

    if not data then return false, ("Nenhum Walkie-Talkie ou R" .. string.char(225) .. "dio Transmissor com bateria encontrado.") end
    if not LivingRadioClient.hasPower(data) then
        return false, ("O walkie-talkie est" .. string.char(225) .. " sem pilhas ou sem energia!")
    end

    local ok = pcall(function()
        if type(data.setIsTurnedOn) == "function" and type(data.getIsTurnedOn) == "function" and not data:getIsTurnedOn() then
            data:setIsTurnedOn(true)
        end
        if type(data.getDeviceVolume) == "function" and (tonumber(data:getDeviceVolume()) or 0) < 0.3 then
            if type(data.setDeviceVolume) == "function" then data:setDeviceVolume(0.7) end
        end
        LivingRadioClient.ensurePresetOnDevice(data)
        if type(data.setChannel) == "function" then
            data:setChannel(targetFreq)
        end
    end)

    if ok then
        local qData = LivingQuestState.getData()
        qData.heardAutoAlert = true
        if not qData.firstAlertHour then qData.firstAlertHour = LivingQuestState.getWorldHours() end
        LivingRadioClient.emitRadioSpeech(
            "[WALKIE-TALKIE SINTONIZADO EM " .. tostring(meta.freqText) .. " - " .. string.upper(tostring(meta.name)) .. "]",
            0.45, 0.95, 0.65,
            { device = devObj, data = data, kind = "held" }
        )
        return true, "Sintonizado em " .. tostring(meta.freqText) .. " (" .. tostring(meta.name) .. ")!"
    end
    return false, ("N" .. string.char(227) .. "o foi poss" .. string.char(237) .. "vel sintonizar o r" .. string.char(225) .. "dio.")
end

function LivingRadioClient.tuneTransmitterToElena(deviceOrCandidate)
    return LivingRadioClient.tuneTransmitterToSurvivor("survivor_clementine_01", deviceOrCandidate)
end

LivingRadioClient.tuneTransmitterToClementine = LivingRadioClient.tuneTransmitterToElena

function LivingRadioClient.triggerAutomaticAlertBroadcast(radioCandidate, forceNow)
    local qData = LivingQuestState.getData()
    if not forceNow and (qData.stage ~= LivingQuestState.STAGES.STAGE_0_BROADCAST or qData.clemSpawnedInHouse == true) then
        return false
    end

    local nowH = LivingQuestState.getWorldHours()
    if not forceNow and (nowH - (tonumber(qData.lastAutoAlertHour) or -999)) < 5.0 then
        return false
    end

    qData.heardAutoAlert = true
    qData.lastAutoAlertHour = nowH
    if not qData.firstAlertHour then qData.firstAlertHour = nowH end

    if radioCandidate and radioCandidate.data then
        LivingRadioClient.ensurePresetOnDevice(radioCandidate.data)
    end

    LivingRadioClient.pendingRelayQueue = {
        {
            delayTicks = 5,
            r = 0.95, g = 0.80, b = 0.30,
            cand = radioCandidate,
            text = ("[SINAL FRACO EM 102.2 MHz]: *KZZZT* ... Uma voz de menina assustada corta o chiado do r" .. string.char(225) .. "dio...")
        },
        {
            delayTicks = 210,
            r = 0.55, g = 0.95, b = 0.65,
            cand = radioCandidate,
            text = ("[VOZ INFANTIL - CLARICE]: Pai? M" .. string.char(227) .. "e? Tem algu" .. string.char(233) .. "m me ouvindo na frequ" .. string.char(234) .. "ncia 102.2 MHz?! Meu nome " .. string.char(233) .. " Clarice, eu tenho 12 anos...")
        },
        {
            delayTicks = 240,
            r = 0.85, g = 0.95, b = 0.75,
            cand = radioCandidate,
            text = ("[CLARICE - 102.2 MHz]: A minha bab" .. string.char(225) .. " morreu e fiquei sozinha trancada na minha casa em Irvington... Responda com um Walkie-Talkie na 102.2 MHz! (Preset salvo)")
        }
    }
    LivingRadioClient.relayTickTimer = 0
    return true
end

function LivingRadioClient.giveTunedWalkieTalkie(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or type(p.getInventory) ~= "function" then return false end

    local created = nil
    pcall(function()
        local inv = p:getInventory()
        local candidates = { "Base.WalkieTalkie4", "Base.WalkieTalkie3", "Base.WalkieTalkie2", "Radio.WalkieTalkie4", "Radio.WalkieTalkie2" }
        for _, itemType in ipairs(candidates) do
            created = inv:AddItem(itemType)
            if created then break end
        end

        if created then
            local data = LivingRadioClient.getDeviceData(created)
            if data then
                if type(data.setPower) == "function" then data:setPower(1.0) end
                if type(data.setIsTurnedOn) == "function" then data:setIsTurnedOn(true) end
                if type(data.setDeviceVolume) == "function" then data:setDeviceVolume(0.75) end
                LivingRadioClient.ensurePresetOnDevice(data)
                if type(data.setChannel) == "function" then data:setChannel(LivingQuestState.CLEM_FREQUENCY) end
            end
            if type(p.setSecondaryHandItem) == "function" and type(p.getSecondaryHandItem) == "function" and not p:getSecondaryHandItem() then
                p:setSecondaryHandItem(created)
            end
        end
    end)

    if created then
        local qData = LivingQuestState.getData()
        qData.heardAutoAlert = true
        if not qData.firstAlertHour then qData.firstAlertHour = LivingQuestState.getWorldHours() end
        LivingRadioClient.emitRadioSpeech("[Walkie-Talkie ligado e sintonizado em 102.2 MHz (Canal da Clarice)!]", 0.45, 0.95, 0.65)
        return true
    end
    return false
end

-- =========================================================================
-- INTEGRACAO NATIVA COM A JANELA DE RADIO DO PROJECT ZOMBOID (ISRadioWindow)
-- =========================================================================

function LivingRadioClient.onRadioWindowButtonClick(window)
    if not window or not window.deviceData then return end
    local data = window.deviceData
    local chan = type(data.getChannel) == "function" and tonumber(data:getChannel()) or 0
    local isOn = type(data.getIsTurnedOn) == "function" and data:getIsTurnedOn() == true
    local canTx = LivingRadioClient.canTransmit(data)
    local tunedSurvivor, _ = LivingRadioClient.getSurvivorForFrequency(chan)

    if canTx and isOn and tunedSurvivor and LivingRadioClient.hasPower(data) then
        if LivingDialogueUI and LivingDialogueUI.openDialogue then
            LivingDialogueUI.openDialogue(tunedSurvivor, "RADIO")
        end
    elseif canTx then
        local ok, msg = LivingRadioClient.tuneTransmitterToElena({ device = window.device, data = data })
        if not ok and getPlayer() then
            LivingPlayerSay(getPlayer(), msg)
        end
    else
        if getPlayer() then
            LivingPlayerSay(getPlayer(), ("Este aparelho s" .. string.char(243) .. " recebe " .. string.char(225) .. "udio. Preciso de um Walkie-Talkie ou R" .. string.char(225) .. "dio Amador para responder na 102.2 MHz!"))
        end
    end
end

function LivingRadioClient.attachButtonToRadioWindow(window)
    if type(ISButton) ~= "table" or not window or window.lsaiElenaBtn ~= nil then return end
    local btn = ISButton:new(6, 0, math.max(80, window.width - 12), 24, LivingFixText("[102.2 MHz] Walkie-Talkie Clarice"), window, LivingRadioClient.onRadioWindowButtonClick)
    btn:initialise()
    btn:instantiate()
    btn.backgroundColor = { r = 0.10, g = 0.28, b = 0.18, a = 0.95 }
    btn.backgroundColorMouseOver = { r = 0.16, g = 0.42, b = 0.26, a = 1.0 }
    btn.borderColor = { r = 0.35, g = 0.80, b = 0.50, a = 1.0 }
    btn:setVisible(false)
    window:addChild(btn)
    window.lsaiElenaBtn = btn
end

function LivingRadioClient.updateRadioWindowButton(window)
    local btn = window and window.lsaiElenaBtn
    if not btn then return end

    local data = window.deviceData
    local qData = LivingQuestState.getData()
    local validRadio = data ~= nil and LivingRadioClient.getDeviceData(window.device) ~= nil and window.isCollapsed ~= true

    if not validRadio then
        btn:setVisible(false)
        return
    end

    if qData.heardAutoAlert then
        LivingRadioClient.ensurePresetOnDevice(data)
    end

    local chan = type(data.getChannel) == "function" and tonumber(data:getChannel()) or 0
    local isOn = type(data.getIsTurnedOn) == "function" and data:getIsTurnedOn() == true
    local canTx = LivingRadioClient.canTransmit(data)
    local tunedSurvivor, tunedMeta = LivingRadioClient.getSurvivorForFrequency(chan)

    if not tunedSurvivor and not qData.heardAutoAlert then
        btn:setVisible(false)
        return
    end

    if tunedSurvivor and tunedMeta and isOn and canTx and LivingRadioClient.hasPower(data) then
        if tunedMeta.id == "survivor_clementine_01" and qData.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            btn:setTitle(LivingFixText("[102.2 MHz] Avisar Clarice sobre os Pais..."))
            btn.backgroundColor = { r = 0.42, g = 0.14, b = 0.14, a = 0.96 }
            btn.borderColor = { r = 0.95, g = 0.40, b = 0.40, a = 1.0 }
        elseif chan == 98600 then
            btn:setTitle(LivingFixText("[98.6 MHz] Falar com Daniel & Hannah"))
            btn.backgroundColor = { r = 0.12, g = 0.38, b = 0.22, a = 0.95 }
            btn.borderColor = { r = 0.40, g = 0.90, b = 0.55, a = 1.0 }
        else
            btn:setTitle(LivingFixText("[" .. tostring(tunedMeta.freqText) .. "] Falar com " .. tostring(tunedMeta.name)))
            btn.backgroundColor = { r = 0.12, g = 0.38, b = 0.22, a = 0.95 }
            btn.borderColor = { r = 0.40, g = 0.90, b = 0.55, a = 1.0 }
        end
    elseif canTx then
        btn:setTitle(LivingFixText("Sintonizar 102.2 MHz (Walkie-Talkie Clarice)"))
        btn.backgroundColor = { r = 0.18, g = 0.24, b = 0.34, a = 0.95 }
        btn.borderColor = { r = 0.40, g = 0.65, b = 0.90, a = 1.0 }
    else
        btn:setTitle(LivingFixText("[Apenas Receptor] Use Walkie-Talkie p/ Responder"))
        btn.backgroundColor = { r = 0.28, g = 0.20, b = 0.12, a = 0.95 }
        btn.borderColor = { r = 0.75, g = 0.55, b = 0.25, a = 1.0 }
    end

    btn:setVisible(true)
    local curH = window:getHeight()
    btn:setWidth(math.max(80, window:getWidth() - 12))
    btn:setY(curH + 2)
    window:setHeight(curH + btn:getHeight() + 6)
end

function LivingRadioClient.installHooks()
    if not LivingRadioClient.hookedPresetModule and type(RWMChannel) == "table" and type(RWMChannel.readFromObject) == "function" then
        local origRead = RWMChannel.readFromObject
        RWMChannel.readFromObject = function(self, player, object, deviceData, deviceType)
            local qData = LivingQuestState.getData()
            if qData and qData.heardAutoAlert and deviceData then
                LivingRadioClient.ensurePresetOnDevice(deviceData)
            end
            return origRead(self, player, object, deviceData, deviceType)
        end
        LivingRadioClient.hookedPresetModule = true
    end

    if not LivingRadioClient.hookedRadioWindow and type(ISRadioWindow) == "table"
            and type(ISRadioWindow.createChildren) == "function"
            and type(ISRadioWindow.prerender) == "function" then
        local origCreate = ISRadioWindow.createChildren
        local origPrerender = ISRadioWindow.prerender

        ISRadioWindow.createChildren = function(window)
            origCreate(window)
            LivingRadioClient.attachButtonToRadioWindow(window)
        end

        ISRadioWindow.prerender = function(window)
            origPrerender(window)
            LivingRadioClient.updateRadioWindowButton(window)
        end

        LivingRadioClient.hookedRadioWindow = true
    end
end

function LivingRadioClient.checkProactiveRadioCalls(player, qData)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return end
    if not qData then qData = LivingQuestState.getData() end

    -- 1. Nao interromper se janela de dialogo estiver aberta ou requisicao pendente
    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:isVisible() then
        return
    end
    if LivingBridgeClient and LivingBridgeClient.pendingRequest then
        return
    end
    if #LivingRadioClient.pendingRelayQueue > 0 then
        return
    end

    -- 2. Se o jogador estiver fisicamente proximo da Clementine (presencial), nao chamar pelo radio
    local distHouseTiles, distHouseKm = LivingQuestState.getDistanceToClemHouse(p)
    local clem3D = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or nil
    if clem3D and not clem3D:isDead() then
        local dx = p:getX() - clem3D:getX()
        local dy = p:getY() - clem3D:getY()
        if math.sqrt(dx * dx + dy * dy) <= 15.0 then
            return
        end
    elseif distHouseTiles <= 15 then
        return
    end

    -- 3. Jogador tem um radio/walkie-talkie ligado e sintonizado em 102.2 MHz?
    local radios = LivingRadioClient.collectNearbyRadios(p)
    local tunedRadio = nil
    for _, c in ipairs(radios) do
        if c.isOn and c.hasPower and c.channel == LivingQuestState.CLEM_FREQUENCY then
            tunedRadio = c
            break
        end
    end
    if not tunedRadio then
        return
    end

    -- 4. Intervalo de tempo: minimo de 1.8 horas in-game
    local curHour = LivingQuestState.getWorldHours()
    local lastHour = tonumber(qData.lastProactiveCallHour) or -999
    if (curHour - lastHour) < 1.8 then
        return
    end

    -- 5. Seleciona chamada proativa do repertorio contextual
    local call = LivingQuestState.getNextProactiveCall and LivingQuestState.getNextProactiveCall(p, qData)
    if not call or not call.text then
        return
    end

    qData.lastProactiveCallHour = curHour

    -- 6. Toca som de clique/squelch de radio
    pcall(function()
        if type(getSoundManager) == "function" and getSoundManager() then
            getSoundManager():PlayWorldSound("RadioStatic", p:getCurrentSquare(), 0.5, 8, 1.0, false)
        end
    end)

    -- 7. Exibe legenda de radio sobre o personagem / radio
    local lineText = LivingFixText(call.text)
    LivingRadioClient.emitRadioSpeech("[102.2 MHz] Clarice: " .. lineText, 0.45, 0.95, 0.65)

    -- 8. Registra no historico do sobrevivente para que o chat preserve a fala
    local s = LivingSurvivorData.getOrCreateMock()
    LivingSurvivorData.addMessage(s, "Clarice [102.2 MHz]", false, lineText)
    LivingQuestState.syncSurvivorToSave(s)

    -- 9. Envia chamada proativa para sintese de voz do bridge server
    if LivingBridgeClient and LivingBridgeClient.sendProactiveVoice then
        LivingBridgeClient.sendProactiveVoice(lineText, call.mood or "SCARED")
    end
end

function LivingRadioClient.syncUnlockedPresetsToNearbyRadios(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return end
    local qData = LivingQuestState.getData()
    if not qData.heardAutoAlert and qData.stage == LivingQuestState.STAGES.STAGE_0_BROADCAST then
        return
    end
    local curStep = (qData.stage == LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND) and LivingQuestState.checkAct3Progression() or 0
    local radios = LivingRadioClient.collectNearbyRadios(p)
    for _, c in ipairs(radios) do
        if c.data then
            LivingRadioClient.ensurePresetOnDevice(c.data)
        end
    end

    if curStep > (tonumber(LivingRadioClient.lastSyncedAct3Step) or 0) then
        LivingRadioClient.lastSyncedAct3Step = curStep
        if curStep == 1 then
            LivingRadioClient.emitRadioSpeech(("[WALKIE-TALKIE]: Nova frequ" .. string.char(234) .. "ncia adicionada ao r" .. string.char(225) .. "dio: 94.8 MHz (Frank - Rosewood)!"), 0.55, 0.95, 0.65)
        elseif curStep == 2 then
            LivingRadioClient.emitRadioSpeech(("[WALKIE-TALKIE]: Nova frequ" .. string.char(234) .. "ncia adicionada ao r" .. string.char(225) .. "dio: 98.6 MHz (Daniel & Hannah - Riverside)!"), 0.55, 0.95, 0.65)
        elseif curStep >= 3 then
            LivingRadioClient.emitRadioSpeech(("[WALKIE-TALKIE]: Nova frequ" .. string.char(234) .. "ncia adicionada ao r" .. string.char(225) .. "dio: 107.4 MHz (Marcus Vance - West Point)!"), 0.55, 0.95, 0.65)
        end
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() and LivingDialogueUI.instance.updateRadioSwitcherButtons then
            LivingDialogueUI.instance:updateRadioSwitcherButtons()
        end
    end
end

-- =========================================================================
-- TRANSMISSAO DIARIA AMEACADORA DO VILAO: O GOVERNADOR (88.4 MHz | 1x POR DIA!)
-- =========================================================================
function LivingRadioClient.triggerGovernorDailyBroadcast(player, forceNow)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return false end

    if not forceNow and not LivingQuestState.isGovernorUnlocked() then
        return false
    end
    if not forceNow and not LivingQuestState.canGovernorContactToday() then
        return false
    end

    if not forceNow then
        -- Exige pelo menos 1 radio/walkie-talkie ligado ou no inventario para captar a invasao de frequencia
        local radios = LivingRadioClient.collectNearbyRadios(p)
        if #radios == 0 then return false end
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
            if LivingDialogueUI.instance.isRecordingMic or LivingDialogueUI.instance.isAwaitingResponse then
                return false
            end
        end
    end

    local threatText, callIdx = LivingQuestState.getNextGovernorDailyThreat()
    local lineText = LivingFixText(threatText)
    LivingQuestState.markGovernorContactAndCutRadio()

    -- Som pesado de estatica / invasao de radio
    pcall(function()
        if type(getSoundManager) == "function" and getSoundManager() then
            getSoundManager():PlayWorldSound("RadioStatic", p:getCurrentSquare(), 0.75, 10, 1.0, false)
        end
    end)

    -- Exibe transmissao hostil em VERMELHO sobre o jogador
    LivingRadioClient.emitRadioSpeech("[88.4 MHz - SINAL HOSTIL] O COMANDANTE: " .. lineText, 1.0, 0.22, 0.22)

    local govS = LivingSurvivorData.getOrCreateSurvivor("survivor_governor_01")
    LivingSurvivorData.addMessage(govS, "O Comandante [88.4 MHz]", false, lineText)
    LivingSurvivorData.addMessage(govS, "Sistema de R" .. string.char(225) .. "dio", false, "[Sinal encerrado - O Comandante desligou o transmissor.]", true)
    LivingQuestState.syncSurvivorToSave(govS)

    -- Voz grave e intimidadora do Governador via bridge-server!
    if LivingBridgeClient and LivingBridgeClient.sendProactiveVoice then
        LivingBridgeClient.sendProactiveVoice(lineText, "ANGRY", "RADIO", govS)
    end

    -- Na 1a invasao de radio, se a Clementine estiver perto, ela reage assustada!
    if callIdx == 1 and LivingWorldNPC and LivingWorldNPC.findExistingElena then
        local clem = LivingWorldNPC.findExistingElena()
        if clem and not clem:isDead() then
            local d = math.sqrt((p:getX() - clem:getX())^2 + (p:getY() - clem:getY())^2)
            if d <= 16.0 then
                LivingWorldNPC.sayOverhead(("Clarice: Quem era esse homem no r" .. string.char(225) .. "dio?! A voz dele me deu muito medo... promete que n" .. string.char(227) .. "o vai deixar ele achar a gente?"))
            end
        end
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:updateRadioSwitcherButtons()
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end
    return true
end

function LivingRadioClient.onTick()
    if #LivingRadioClient.pendingRelayQueue > 0 then
        LivingRadioClient.relayTickTimer = LivingRadioClient.relayTickTimer + 1
        local nextItem = LivingRadioClient.pendingRelayQueue[1]
        if LivingRadioClient.relayTickTimer >= (nextItem.delayTicks or 60) then
            LivingRadioClient.relayTickTimer = 0
            table.remove(LivingRadioClient.pendingRelayQueue, 1)
            LivingRadioClient.emitRadioSpeech(nextItem.text, nextItem.r, nextItem.g, nextItem.b, nextItem.cand)
        end
    end

    LivingRadioClient.tickCounter = LivingRadioClient.tickCounter + 1
    if LivingRadioClient.tickCounter < LivingRadioClient.checkIntervalTicks then return end
    LivingRadioClient.tickCounter = 0

    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not p or p:isDead() then return end

    local qData = LivingQuestState.getData()
    LivingRadioClient.syncUnlockedPresetsToNearbyRadios(p)

    if qData.stage ~= LivingQuestState.STAGES.STAGE_0_BROADCAST then
        LivingRadioClient.checkProactiveRadioCalls(p, qData)
        LivingRadioClient.triggerGovernorDailyBroadcast(p, false)
        return
    end
    if #LivingRadioClient.pendingRelayQueue > 0 then return end

    local radios = LivingRadioClient.collectNearbyRadios(p)
    local activeRadio = nil
    for _, c in ipairs(radios) do
        if c.isOn and c.hasPower then
            activeRadio = c
            if c.channel == LivingQuestState.CLEM_FREQUENCY then
                qData.heardAutoAlert = true
                if not qData.firstAlertHour then qData.firstAlertHour = LivingQuestState.getWorldHours() end
                LivingRadioClient.ensurePresetOnDevice(c.data)
            end
            break
        end
    end

    if activeRadio then
        LivingRadioClient.listenTicksAccum = LivingRadioClient.listenTicksAccum + 1
        if LivingRadioClient.listenTicksAccum >= 4 then
            LivingRadioClient.listenTicksAccum = 0
            LivingRadioClient.triggerAutomaticAlertBroadcast(activeRadio, false)
        end
    else
        LivingRadioClient.listenTicksAccum = 0
    end
end

LivingRadioClient.installHooks()

if type(Events) == "table" then
    if Events.OnGameStart then Events.OnGameStart.Add(LivingRadioClient.installHooks) end
    if Events.OnTick then Events.OnTick.Add(LivingRadioClient.onTick) end
end

return LivingRadioClient
