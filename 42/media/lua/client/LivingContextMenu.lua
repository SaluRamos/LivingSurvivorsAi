--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingContextMenu.lua
    Descricao: Menu de contexto do mundo e do inventario da Campanha da Clementine (12 anos):
               - Sintonizar e falar com a Clementine via Walkie-Talkies / Radios (102.2 MHz)
               - Interacao presencial (entregar comida/agua, seguir, ficar escondida no radio)
               - Suporte aos sobreviventes humanos do Project A-Life
               - Submenu [Debug / Teste Rapido da Campanha] com os 2 Atos (Irvington e Louisville)
--]]

require "LivingJSON"
require "LivingDialogueUI"
require "LivingInventoryUI"
require "LivingSurvivorData"
require "LivingQuestState"
require "LivingWorldNPC"
require "LivingRadioClient"

LivingContextMenu = {}

local function getNearbySurvivorsForTrade(playerObj)
    local list = {}
    if not playerObj then return list end
    local pX, pY = playerObj:getX(), playerObj:getY()

    local clem = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or nil
    if clem and not clem:isDead() then
        local d = math.sqrt((pX - clem:getX())^2 + (pY - clem:getY())^2)
        if d <= 15.0 then
            table.insert(list, {
                id = "survivor_clementine_01",
                survivor = LivingSurvivorData.getOrCreateMock(),
                char = clem,
                dist = d
            })
        end
    end

    for _, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
        local comp = LivingWorldNPC and LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(sId) or nil
        if comp and not comp:isDead() then
            local d = math.sqrt((pX - comp:getX())^2 + (pY - comp:getY())^2)
            if d <= 15.0 then
                table.insert(list, {
                    id = sId,
                    survivor = LivingSurvivorData.getOrCreateSurvivor(sId),
                    char = comp,
                    dist = d
                })
            end
        end
    end
    return list
end

local function isClementineModData(md)
    if not md then return false end
    return md.livingSurvivorId == "survivor_clementine_01"
        or md.livingSurvivorId == "survivor_elena_01"
        or md.ProjectALifeUID == "palife_clem_01"
        or md.ProjectALifeUID == "palife_elena_01"
end

local function isCompanionModData(md)
    if not md or not md.livingSurvivorId then return nil end
    local sId = md.livingSurvivorId
    if sId == "survivor_kenny_01" or sId == "survivor_glenn_01" or sId == "survivor_maggie_01" or sId == "survivor_rick_01" then
        return sId
    end
    return nil
end

-- Menu de Clique Direito em Itens do Inventario (Walkie-Talkies e Radios Portateis)
LivingContextMenu.onFillInventoryObjectContextMenu = function(playerNum, context, items)
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj or not items then return end

    local actualItems = {}
    if type(ISInventoryPane) == "table" and type(ISInventoryPane.getActualItems) == "function" then
        actualItems = ISInventoryPane.getActualItems(items)
    else
        for _, entry in ipairs(items) do
            if type(entry) == "table" and type(entry.items) == "table" then
                table.insert(actualItems, entry.items[2] or entry.items[1])
            else
                table.insert(actualItems, entry)
            end
        end
    end

    for _, item in ipairs(actualItems) do
        if LivingQuestState and LivingQuestState.isParentsLetterItem and LivingQuestState.isParentsLetterItem(item) then
            context:addOption(LivingFixText("[Ler Carta] Ler Carta de Despedida dos Pais da Clarice"), playerObj, function()
                LivingQuestState.openParentsLetterReader(playerObj)
            end)
            local qData = LivingQuestState.getData()
            local clem3D = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or nil
            if clem3D and not clem3D:isDead() and not qData.letterDeliveredToClem then
                local dist = math.sqrt((playerObj:getX() - clem3D:getX())^2 + (playerObj:getY() - clem3D:getY())^2)
                if dist <= 12.0 then
                    context:addOption(LivingFixText(("[Entregar Carta] Entregar Carta dos Pais para a Clarice (Ela vai ler p/ voc" .. string.char(234) .. "!)")), playerObj, function()
                        local s = LivingSurvivorData.getOrCreateMock()
                        LivingQuestState.deliverParentsLetterToClem(playerObj, s)
                        LivingDialogueUI.openDialogue(s, "FACE_TO_FACE")
                    end)
                end
            end
            return
        end

        local data = LivingRadioClient.getDeviceData(item)
        if data then
            local canTx = LivingRadioClient.canTransmit(data)
            local isOn = type(data.getIsTurnedOn) == "function" and data:getIsTurnedOn() == true
            local chan = type(data.getChannel) == "function" and tonumber(data:getChannel()) or 0
            local qData = LivingQuestState.getData()

            if canTx then
                local unlocked = (LivingQuestState and LivingQuestState.getUnlockedRadioChannels and LivingQuestState.getUnlockedRadioChannels()) or {}
                for _, ch in ipairs(unlocked) do
                    local isClem = (ch.id == "survivor_clementine_01")
                    if not isClem or qData.heardAutoAlert or chan == LivingQuestState.CLEM_FREQUENCY then
                        local isTunedNow = isOn and (chan == ch.freq) and LivingRadioClient.hasPower(data)
                        local optLabel = nil
                        if isClem and qData.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
                            optLabel = "[102.2 MHz] Avisar Clarice sobre os Pais pelo Walkie-Talkie!"
                        elseif isTunedNow then
                            optLabel = "[" .. tostring(ch.freqText) .. "] Falar com " .. tostring(ch.name) .. " pelo Walkie-Talkie"
                        else
                            optLabel = "[" .. tostring(ch.freqText) .. "] Sintonizar Walkie-Talkie e Falar com " .. tostring(ch.name)
                        end
                        context:addOption(LivingFixText(optLabel), playerObj, function()
                            local ok, msg = LivingRadioClient.tuneTransmitterToSurvivor(ch.id, { device = item, data = data })
                            if ok then
                                local targetS = LivingSurvivorData.getOrCreateSurvivor(ch.id)
                                LivingDialogueUI.openDialogue(targetS, "RADIO")
                            else
                                LivingPlayerSay(playerObj, msg)
                            end
                        end)
                    end
                end
            end
            return
        end
    end

    -- Permite abrir a Mochila / Inventario da Clarice apenas quando ela estiver fisicamente proxima (<= 15m)
    local clemS = LivingSurvivorData.getOrCreateMock()
    local clemChar = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or nil
    if clemChar and not clemChar:isDead() then
        local dClem = math.sqrt((playerObj:getX() - clemChar:getX())^2 + (playerObj:getY() - clemChar:getY())^2)
        if dClem <= 15.0 then
            context:addOption(LivingFixText(("[Mochila da Clarice] Abrir Invent" .. string.char(225) .. "rio / Trocar Itens e Cuidados")), playerObj, function()
                LivingInventoryUI.open(clemS, clemChar)
            end)
        end
    end

    local targetItem = actualItems[1]
    if targetItem then
        local isWorn = (type(playerObj.isEquippedClothing) == "function" and playerObj:isEquippedClothing(targetItem) == true)
        if not isWorn then
            local nearby = getNearbySurvivorsForTrade(playerObj)
            local itemName = (type(targetItem.getDisplayName) == "function" and targetItem:getDisplayName())
                or (type(targetItem.getName) == "function" and targetItem:getName())
                or "Item"
            for _, entry in ipairs(nearby) do
                local sName = (entry.survivor and entry.survivor.fullname) or "Clarice"
                context:addOption(LivingFixText("[Dar para " .. sName .. "] Entregar " .. tostring(itemName)), playerObj, function()
                    LivingQuestState.giveItemToSurvivor(playerObj, entry.survivor, entry.char, targetItem)
                    if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then
                        LivingInventoryUI.refreshIfVisible()
                    end
                end)
            end
        end
    end
end

-- Handler do clique direito no mundo 3D
LivingContextMenu.onFillWorldObjectContextMenu = function(playerNum, context, worldobjects, test)
    if test then return true end

    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end

    local s = LivingSurvivorData.getOrCreateMock()
    local qData = LivingQuestState.getData()

    local alifeClicked = nil
    local clemClicked = nil
    local companionClicked = nil
    local companionClickedId = nil
    local worldRadioClicked = nil
    local clickedVehicle = nil

    for _, obj in ipairs(worldobjects or {}) do
        if obj then
            if not worldRadioClicked and LivingRadioClient.getDeviceData(obj) then
                worldRadioClicked = obj
            end
            if not clickedVehicle then
                if type(obj.getVehicle) == "function" and obj:getVehicle() then
                    clickedVehicle = obj:getVehicle()
                elseif instanceof(obj, "IsoVehicle") then
                    clickedVehicle = obj
                end
            end
            if type(obj.getModData) == "function" then
                local md = obj:getModData()
                if md then
                    local compId = isCompanionModData(md)
                    if isClementineModData(md) then
                        clemClicked = obj
                        break
                    elseif compId then
                        companionClicked = obj
                        companionClickedId = compId
                        break
                    elseif md.ProjectALifeOwned == true and md.ProjectALifeUID then
                        alifeClicked = obj
                        break
                    end
                end
            end
        end
    end

    if not alifeClicked and not clemClicked and not companionClicked and worldobjects and worldobjects[1] and type(worldobjects[1].getSquare) == "function" then
        local sq = worldobjects[1]:getSquare()
        if sq and type(sq.getMovingObjects) == "function" then
            local moving = sq:getMovingObjects()
            if moving then
                for i = 0, moving:size() - 1 do
                    local obj = moving:get(i)
                    if obj and type(obj.getModData) == "function" then
                        local md = obj:getModData()
                        if md then
                            local compId = isCompanionModData(md)
                            if isClementineModData(md) then
                                clemClicked = obj
                                break
                            elseif compId then
                                companionClicked = obj
                                companionClickedId = compId
                                break
                            elseif md.ProjectALifeOwned == true and md.ProjectALifeUID then
                                alifeClicked = obj
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    if worldRadioClicked then
        local rData = LivingRadioClient.getDeviceData(worldRadioClicked)
        if rData and LivingRadioClient.canTransmit(rData) then
            local isOn = type(rData.getIsTurnedOn) == "function" and rData:getIsTurnedOn() == true
            local chan = type(rData.getChannel) == "function" and tonumber(rData:getChannel()) or 0
            local unlocked = (LivingQuestState and LivingQuestState.getUnlockedRadioChannels and LivingQuestState.getUnlockedRadioChannels()) or {}
            for _, ch in ipairs(unlocked) do
                local isClem = (ch.id == "survivor_clementine_01")
                if not isClem or qData.heardAutoAlert or chan == LivingQuestState.CLEM_FREQUENCY then
                    local isTunedNow = isOn and (chan == ch.freq) and LivingRadioClient.hasPower(rData)
                    local optLabel = isTunedNow
                        and ("[" .. tostring(ch.freqText) .. "] Falar com " .. tostring(ch.name) .. " pelo R" .. string.char(225) .. "dio")
                        or ("[" .. tostring(ch.freqText) .. "] Sintonizar R" .. string.char(225) .. "dio e Falar com " .. tostring(ch.name))
                    context:addOption(LivingFixText(optLabel), playerObj, function()
                        local ok = LivingRadioClient.tuneTransmitterToSurvivor(ch.id, { device = worldRadioClicked, data = rData })
                        if ok then
                            local targetS = LivingSurvivorData.getOrCreateSurvivor(ch.id)
                            LivingDialogueUI.openDialogue(targetS, "RADIO")
                        end
                    end)
                end
            end
        end
    end

    if clickedVehicle then
        local clem = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena()
        if clem and not clem:isDead() then
            local distClem = math.sqrt((clem:getX() - clickedVehicle:getX())^2 + (clem:getY() - clickedVehicle:getY())^2)
            if distClem <= 15.0 or LivingWorldNPC.inVehicle then
                local vMenu = context:addOption(LivingFixText(("Clarice (Ve" .. string.char(237) .. "culo)")), nil, nil)
                local subV = ISContextMenu and ISContextMenu:getNew(context) or context:getNew(context)
                context:addSubMenu(vMenu, subV)

                if LivingWorldNPC.inVehicle then
                    subV:addOption(LivingFixText("Mandar Clarice Sair do Carro"), playerObj, function()
                        LivingWorldNPC.exitVehicle(playerObj, clem)
                    end)
                else
                    subV:addOption(LivingFixText("Mandar Clarice Entrar no Carro"), playerObj, function()
                        LivingWorldNPC.enterVehicle(playerObj, clem)
                    end)
                end
            end
        end
    end

    -- =========================================================================
    -- A) SE CLICOU NA CLEMENTINE PRESENCIALMENTE (CORPO 3D):
    -- =========================================================================
    if clemClicked then
        local clemMenu = context:addOption(LivingFixText("Clarice (12 anos)"), nil, nil)
        local subClem = ISContextMenu and ISContextMenu:getNew(context) or context:getNew(context)
        context:addSubMenu(clemMenu, subClem)

        if LivingQuestState and LivingQuestState.playerCanDeliverParentsLetter and LivingQuestState.playerCanDeliverParentsLetter(playerObj) then
            subClem:addOption(LivingFixText(("[Entregar Carta] Entregar Carta dos Pais (Ela vai ler para voc" .. string.char(234) .. "!)")), playerObj, function()
                LivingQuestState.deliverParentsLetterToClem(playerObj, s)
                LivingDialogueUI.openDialogue(s, "FACE_TO_FACE")
            end)
        end

        subClem:addOption(LivingFixText("[Conversar] Falar com a Clarice"), playerObj, function()
            LivingDialogueUI.openDialogue(s, "FACE_TO_FACE")
        end)

        subClem:addOption(LivingFixText(("[Invent" .. string.char(225) .. "rio / Mochila] Trocar Itens com a Clarice (Dar e Receber)")), playerObj, function()
            LivingInventoryUI.open(s, clemClicked)
        end)

        local nClem = s.needs or { hunger = 35, thirst = 30, health = 92 }
        local careOpt = subClem:addOption(LivingFixText(("[Cuidar / Vida & Necessidades] (Vida: ") .. tostring(nClem.health or 92) .. "% | Sede: " .. tostring(nClem.thirst or 30) .. "% | Fome: " .. tostring(nClem.hunger or 35) .. "%)"), nil, nil)
        local subCare = ISContextMenu and ISContextMenu:getNew(subClem) or subClem:getNew(subClem)
        subClem:addSubMenu(careOpt, subCare)

        subCare:addOption(LivingFixText(("Dar " .. string.char(193) .. "gua para Clarice (Sede: ") .. tostring(nClem.thirst or 30) .. "%)"), playerObj, function()
            LivingQuestState.feedOrHydrateSurvivor(playerObj, s, clemClicked, "WATER")
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCare:addOption(LivingFixText("Dar Comida para Clarice (Fome: " .. tostring(nClem.hunger or 35) .. "%)"), playerObj, function()
            LivingQuestState.feedOrHydrateSurvivor(playerObj, s, clemClicked, "FOOD")
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCare:addOption(LivingFixText(("Tratar Ferimento / Restaurar Vida da Clarice (Vida: ") .. tostring(nClem.health or 92) .. "%)"), playerObj, function()
            LivingQuestState.treatSurvivorWounds(playerObj, s, clemClicked)
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCare:addOption(LivingFixText(("Abrir Mochila Completa da Clarice (Dar / Pegar Qualquer Item)")), playerObj, function()
            LivingInventoryUI.open(s, clemClicked)
        end)

        local tacticOpt = subClem:addOption(LivingFixText(("[Ordens T" .. string.char(225) .. "ticas] Comandar Clarice")), nil, nil)
        local subTactic = ISContextMenu and ISContextMenu:getNew(subClem) or subClem:getNew(subClem)
        subClem:addSubMenu(tacticOpt, subTactic)

        subTactic:addOption(LivingFixText("Me Siga (Vem Comigo)"), playerObj, function()
            LivingWorldNPC.setOrder("Seguindo")
        end)

        subTactic:addOption(LivingFixText("Entre no Carro"), playerObj, function()
            LivingWorldNPC.enterVehicle(playerObj, clemClicked)
        end)

        subTactic:addOption(LivingFixText("Saia do Carro"), playerObj, function()
            LivingWorldNPC.exitVehicle(playerObj, clemClicked)
        end)

        subTactic:addOption(LivingFixText("Fique Aqui (Aguardar)"), playerObj, function()
            LivingWorldNPC.setOrder("Aguardando")
        end)

        subTactic:addOption(LivingFixText("Ataque / Defenda (Combate)"), playerObj, function()
            LivingWorldNPC.setOrder("Combate")
        end)

        subTactic:addOption(LivingFixText(("Se Esconda (Abrigo e R" .. string.char(225) .. "dio 102.2)")), playerObj, function()
            LivingWorldNPC.setOrder("Escondida")
        end)

        subTactic:addOption(LivingFixText("Se Abaixe (Modo Furtivo / Agachar)"), playerObj, function()
            LivingWorldNPC.setOrder("Furtivo")
        end)

        subTactic:addOption(LivingFixText(("Fa" .. string.char(231) .. "a Sil" .. string.char(234) .. "ncio (Sil" .. string.char(234) .. "ncio Absoluto)")), playerObj, function()
            LivingWorldNPC.setOrder("Silencio")
        end)

        subTactic:addOption(LivingFixText("Procure Suprimentos (Vasculhar)"), playerObj, function()
            LivingWorldNPC.orderScavengeSupplies(clemClicked, playerObj)
        end)

        subClem:addOption(LivingFixText(("[Sa" .. string.char(250) .. "de] Pedir Ajuda com Curativo")), playerObj, function()
            LivingWorldNPC.performFirstAid(playerObj)
        end)

        subClem:addOption(LivingFixText("[Gerenciar] Chamar Clarice p/ Perto"), playerObj, function()
            LivingWorldNPC.teleportElenaToPlayer(playerObj)
        end)
        return
    end

    -- =========================================================================
    -- A2) SE CLICOU EM UM PERSONAGEM DO ATO III (KENNY, GLENN, MAGGIE, RICK):
    -- =========================================================================
    if companionClicked and companionClickedId then
        local compS = LivingSurvivorData.getOrCreateSurvivor(companionClickedId)
        local compTrust = (compS.trust and tonumber(compS.trust.playerLevel)) or 25
        local statusTag = (compTrust >= 60) and "Recrutado" or ("Desconfiado: " .. tostring(compTrust) .. "%/60%")
        local compMenu = context:addOption(LivingFixText(compS.fullname .. " (" .. compS.profession .. " | " .. statusTag .. ")"), nil, nil)
        local subComp = ISContextMenu and ISContextMenu:getNew(context) or context:getNew(context)
        context:addSubMenu(compMenu, subComp)

        subComp:addOption(LivingFixText("[Conversar] Falar com " .. compS.fullname .. " (Convencer / Dialogar)"), playerObj, function()
            LivingDialogueUI.openDialogue(compS, "FACE_TO_FACE")
        end)

        subComp:addOption(LivingFixText(("[Invent" .. string.char(225) .. "rio / Mochila] Trocar Itens com ") .. compS.fullname .. " (Dar e Receber)"), playerObj, function()
            LivingInventoryUI.open(compS, companionClicked)
        end)

        local nComp = compS.needs or { hunger = 30, thirst = 28, health = 96 }
        local careCompOpt = subComp:addOption(LivingFixText(("[Cuidar / Vida & Necessidades] (Vida: ") .. tostring(nComp.health or 96) .. "% | Sede: " .. tostring(nComp.thirst or 28) .. "% | Fome: " .. tostring(nComp.hunger or 30) .. "%)"), nil, nil)
        local subCareComp = ISContextMenu and ISContextMenu:getNew(subComp) or subComp:getNew(subComp)
        subComp:addSubMenu(careCompOpt, subCareComp)

        subCareComp:addOption(LivingFixText(("Dar " .. string.char(193) .. "gua para ") .. compS.fullname .. " (Sede: " .. tostring(nComp.thirst or 28) .. "%)"), playerObj, function()
            LivingQuestState.feedOrHydrateSurvivor(playerObj, compS, companionClicked, "WATER")
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCareComp:addOption(LivingFixText("Dar Comida para " .. compS.fullname .. " (Fome: " .. tostring(nComp.hunger or 30) .. "%)"), playerObj, function()
            LivingQuestState.feedOrHydrateSurvivor(playerObj, compS, companionClicked, "FOOD")
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCareComp:addOption(LivingFixText("Tratar Ferimento / Restaurar Vida de " .. compS.fullname .. " (Vida: " .. tostring(nComp.health or 96) .. "%)"), playerObj, function()
            LivingQuestState.treatSurvivorWounds(playerObj, compS, companionClicked)
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then LivingInventoryUI.refreshIfVisible() end
        end)

        subCareComp:addOption(LivingFixText("Pedir Ajuda com Curativo de " .. compS.fullname), playerObj, function()
            LivingWorldNPC.performFirstAid(playerObj, companionClickedId)
        end)

        subCareComp:addOption(LivingFixText("Abrir Mochila Completa de " .. compS.fullname .. " (Dar / Pegar Qualquer Item)"), playerObj, function()
            LivingInventoryUI.open(compS, companionClicked)
        end)

        local tacticOpt = subComp:addOption(LivingFixText(("[Ordens T" .. string.char(225) .. "ticas] Comandar ") .. compS.fullname), nil, nil)
        local subTactic = ISContextMenu and ISContextMenu:getNew(subComp) or subComp:getNew(subComp)
        subComp:addSubMenu(tacticOpt, subTactic)

        subTactic:addOption(LivingFixText("Me Siga (Vem Comigo)"), playerObj, function()
            LivingWorldNPC.setCompanionOrder(companionClickedId, "Seguindo")
        end)
        subTactic:addOption(LivingFixText(("Fique Aqui (Aguardar Posi" .. string.char(231, 227) .. "o)")), playerObj, function()
            LivingWorldNPC.setCompanionOrder(companionClickedId, "Aguardando")
        end)
        subTactic:addOption(LivingFixText("Se Esconda (Ficar Agachado)"), playerObj, function()
            LivingWorldNPC.setCompanionOrder(companionClickedId, "Escondida")
        end)
        subTactic:addOption(LivingFixText("Ataque / Defenda (Combate)"), playerObj, function()
            LivingWorldNPC.setCompanionOrder(companionClickedId, "Combate")
        end)

        if companionClickedId == "survivor_maggie_01" then
            subComp:addOption(LivingFixText(("[M" .. string.char(233) .. "dica] Pedir Tratamento M" .. string.char(233) .. "dico da Hannah")), playerObj, function()
                if compTrust < 60 then
                    LivingWorldNPC.sayCompanionOverhead(companionClickedId, ("Hannah: Conven" .. string.char(231) .. "a o Daniel e eu de que voc" .. string.char(234) .. " " .. string.char(233) .. " confi" .. string.char(225) .. "vel (60%+) antes de pedir tratamento!"))
                else
                    LivingWorldNPC.performFirstAid(playerObj)
                    LivingWorldNPC.sayCompanionOverhead(companionClickedId, ("Hannah: Pronto, desinfetei e enfaixei seus ferimentos. Tome mais cuidado l" .. string.char(225) .. " fora!"))
                end
            end)
        elseif companionClickedId == "survivor_kenny_01" then
            subComp:addOption(LivingFixText(("[Armeiro] Pedir Muni" .. string.char(231, 227) .. "o T" .. string.char(225) .. "tica ao Frank")), playerObj, function()
                if compTrust < 60 then
                    LivingWorldNPC.sayCompanionOverhead(companionClickedId, ("Frank: Nem pensar, parceiro! Minhas muni" .. string.char(231, 245) .. "es s" .. string.char(227) .. "o s" .. string.char(243) .. " pra quem " .. string.char(233) .. " da fam" .. string.char(237) .. "lia (60%+ de confian" .. string.char(231) .. "a)!"))
                else
                    pcall(function()
                        local inv = playerObj:getInventory()
                        if inv then
                            inv:AddItem("Base.ShotgunShellsBox")
                            inv:AddItem("Base.Bullets9mmBox")
                        end
                    end)
                    LivingWorldNPC.sayCompanionOverhead(companionClickedId, ("Frank: Toma a" .. string.char(237) .. " cartuchos de calibre 12 e 9mm, parceiro! Faz cada tiro valer a pena!"))
                end
            end)
        end
        return
    end

    -- =========================================================================
    -- B) SE CLICOU EM OUTRO SOBREVIVENTE HUMANO DO PROJECT A-LIFE:
    -- =========================================================================
    if alifeClicked then
        local md = alifeClicked:getModData()
        local uid = tostring(md.ProjectALifeUID or "desconhecido")
        local survivorName = "Sobrevivente"
        local survivorProf = "Sobrevivente"
        local survivorFaction = md.ProjectALifeFactionId or "Civis"

        if ProjectALife and ProjectALife.ActorRegistry and ProjectALife.ActorRegistry.records then
            local rec = ProjectALife.ActorRegistry.records[uid]
            if rec then
                if rec.fullname then
                    survivorName = rec.fullname
                elseif rec.forename and rec.surname then
                    survivorName = rec.forename .. " " .. rec.surname
                end
                if rec.profession then survivorProf = rec.profession end
                if rec.factionId then survivorFaction = rec.factionId end
            end
        end

        if survivorName == "Sobrevivente" and type(alifeClicked.getDescriptor) == "function" then
            local okDesc, desc = pcall(function() return alifeClicked:getDescriptor() end)
            if okDesc and desc then
                pcall(function()
                    local fn = (type(desc.getForename) == "function" and desc:getForename()) or ""
                    local sn = (type(desc.getSurname) == "function" and desc:getSurname()) or ""
                    if fn ~= "" or sn ~= "" then
                        survivorName = string.match(fn .. " " .. sn, "^%s*(.-)%s*$")
                    end
                end)
                pcall(function()
                    if type(desc.getProfession) == "function" then
                        local prof = desc:getProfession()
                        if prof and prof ~= "" then survivorProf = prof end
                    elseif type(desc.getProfessionName) == "function" then
                        local prof = desc:getProfessionName()
                        if prof and prof ~= "" then survivorProf = prof end
                    end
                end)
            end
        end

        local dynamicSurvivor = {
            id = "alife_" .. uid,
            fullname = survivorName,
            profession = survivorProf,
            faction = survivorFaction,
            personality = {
                trait = ("Sobrevivente da fac" .. string.char(231, 227) .. "o ") .. survivorFaction,
                tone = "Realista, alerta e adaptado ao apocalipse",
                speechStyle = ("Fala direta em portugu" .. string.char(234) .. "s do Brasil")
            },
            trust = { playerLevel = 50 },
            needs = { hunger = 30, thirst = 30, fatigue = 40, health = 95 },
            dialogueHistory = {},
            alifeCharacter = alifeClicked
        }

        local optText = LivingFixText(survivorName .. " (" .. survivorProf .. ")")
        local directOpt = context:addOption(optText, nil, nil)
        local subAlife = ISContextMenu and ISContextMenu:getNew(context) or context:getNew(context)
        context:addSubMenu(directOpt, subAlife)

        subAlife:addOption(LivingFixText("[Conversar] Falar com " .. survivorName), playerObj, function()
            LivingDialogueUI.openDialogue(dynamicSurvivor, "FACE_TO_FACE")
        end)

        subAlife:addOption(LivingFixText(("[T" .. string.char(225) .. "tico] Pedir para me Seguir")), playerObj, function()
            local pX, pY, pZ = playerObj:getX(), playerObj:getY(), playerObj:getZ()
            LivingWorldNPC.issueMove(alifeClicked, pX, pY, pZ, false)
            pcall(function() if type(alifeClicked.Say) == "function" then alifeClicked:Say("Certo, estou te cobrindo!") end end)
        end)

        subAlife:addOption(LivingFixText(("[T" .. string.char(225) .. "tico] Pedir para Aguardar Aqui")), playerObj, function()
            LivingWorldNPC.stopMove(alifeClicked)
            local guardMsg = LivingFixText(("Entendido, montando guarda nesta posi" .. string.char(231, 227) .. "o."))
            pcall(function() if type(alifeClicked.Say) == "function" then alifeClicked:Say(guardMsg) end end)
        end)
        return
    end

    -- =========================================================================
    -- C) MENU NO CHAO: EXCLUSIVO DO MODO ADM / DEV!
    -- Em modo usuario (build publica da Steam), clicar no chao NAO exibe nenhum menu
    -- do mod, garantindo imersao total (falar apenas pelo Walkie-Talkie ou clicando
    -- diretamente no corpo 3D do sobrevivente quando estiver perto).
    -- =========================================================================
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

if Events.OnFillInventoryObjectContextMenu then
    Events.OnFillInventoryObjectContextMenu.Add(LivingContextMenu.onFillInventoryObjectContextMenu)
end
if Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(LivingContextMenu.onFillWorldObjectContextMenu)
end
if Events.OnKeyPressed then
    Events.OnKeyPressed.Add(LivingContextMenu.onKeyPressed)
end
