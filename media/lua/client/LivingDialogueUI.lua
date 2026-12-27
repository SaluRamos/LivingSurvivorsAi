--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingDialogueUI.lua
    Descricao: Interface grafica de conversa (Dialogue UI) da Campanha da Clementine (12 anos):
               - Suporte dual a Walkie-Talkie (102.2 MHz) e Conversa Presencial;
               - Comunicacao por VOZ Push-to-Talk (botao Falar [V] + atalho Tecla [V]);
               - Botoes rapidos dinamicos para o Ato I (Irvington), Treino de Combate,
                 Subida do Edificio Bateman e Revelacao Tragica sobre Ed e Diana pelo Radio!
--]]

require "LivingJSON"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISRichTextPanel"
require "ISUI/ISTextEntryBox"
require "ISUI/ISButton"
require "LivingSurvivorData"
require "LivingQuestState"
require "LivingBridgeClient"
require "LivingWorldNPC"
require "LivingRadioClient"
require "LivingInventoryUI"

local function safeTrim(s)
    if not s then return "" end
    return string.match(s, "^%s*(.-)%s*$") or ""
end

LivingDialogueUI = ISCollapsableWindow:derive("LivingDialogueUI")
LivingDialogueUI.instance = nil

function LivingDialogueUI:getCurrentRadioMeta()
    local sId = (self.survivor and self.survivor.id) or "survivor_clementine_01"
    if LivingQuestState and LivingQuestState.getSurvivorRadioMeta then
        return LivingQuestState.getSurvivorRadioMeta(sId)
    end
    return {
        id = sId,
        name = (self.survivor and self.survivor.fullname) or "Clarice",
        shortBtnLabel = "102.2 Clarice",
        freq = 102200,
        freqNumber = "102.2",
        freqText = "102.2 MHz"
    }
end

function LivingDialogueUI:updateWindowTitleAndInput()
    local sName = (self.survivor and self.survivor.fullname) or "Clarice"
    local meta = self:getCurrentRadioMeta()
    local fTxt = meta.freqText or "102.2 MHz"
    if self.commMode == "RADIO" then
        self:setTitle(LivingFixText("Walkie-Talkie " .. fTxt .. " - " .. sName))
    else
        self:setTitle(LivingFixText("Conversa Presencial - " .. sName))
    end
    if self.textEntry then
        if self.commMode == "RADIO" then
            self.textEntry:setPlaceholderText(LivingFixText("Digite ou aperte [V] p/ falar na " .. fTxt .. " com " .. sName .. "..."))
        else
            self.textEntry:setPlaceholderText(LivingFixText("Digite ou aperte [V] p/ falar com " .. sName .. "..."))
        end
    end
    if self.sendBtn then
        local sendLabel = (self.commMode == "RADIO") and "Transmitir" or "Enviar"
        self.sendBtn:setTitle(LivingFixText(sendLabel))
    end
end

function LivingDialogueUI:initialise()
    ISCollapsableWindow.initialise(self)
    self:updateWindowTitleAndInput()
    self.resizable = false
    self.isRecordingMic = false
    self.micStartMs = 0
    self.awaitingVoiceInput = false
    self.backgroundColor = {r=0.08, g=0.09, b=0.11, a=0.94}
    self.borderColor = {r=0.25, g=0.28, b=0.33, a=1.0}
end

function LivingDialogueUI:createChildren()
    ISCollapsableWindow.createChildren(self)

    local titleH = self:titleBarHeight()
    local pad = 12
    local curY = titleH + 6

    -- 1. Area de Cabecalho + Barra de Ferramentas + Faixa de Objetivo da Campanha
    self.headerY = curY
    self.headerH = 130

    local function tr(k, a1)
        return (LivingI18n and LivingI18n.t) and LivingI18n.t(k, a1) or k
    end

    local tbY = self.headerY + 74
    local tbH = 24
    local tbGap = 6
    local tbX = pad + 8

    -- 6 botoes limpos e sem sobreposicao (94+94+82+88+88+104 + 5*6 = 580px exatos!)
    self.groupBtn = ISButton:new(tbX, tbY, 94, tbH, tr("btn_talk_all"), self, function(ui)
        if LivingSquadCommandUI and LivingSquadCommandUI.toggle then
            LivingSquadCommandUI.toggle()
        end
    end)
    self.groupBtn:initialise()
    self.groupBtn:instantiate()
    self:styleSecondaryButton(self.groupBtn)
    self.groupBtn.backgroundColor = {r=0.52, g=0.26, b=0.08, a=0.98}
    self.groupBtn.backgroundColorMouseOver = {r=0.70, g=0.36, b=0.12, a=1.0}
    self.groupBtn.borderColor = {r=1.0, g=0.68, b=0.26, a=1.0}
    self:addChild(self.groupBtn)

    local xInv = tbX + 94 + tbGap
    self.invBtn = ISButton:new(xInv, tbY, 94, tbH, tr("btn_backpack"), self, function(ui)
        local targetS = ui.survivor or LivingSurvivorData.getOrCreateMock()
        if targetS and targetS.id == "survivor_governor_01" then
            targetS = LivingSurvivorData.getOrCreateMock()
        end
        if LivingInventoryUI and LivingInventoryUI.open then
            LivingInventoryUI.open(targetS, nil)
        end
    end)
    self.invBtn:initialise()
    self.invBtn:instantiate()
    self:styleSecondaryButton(self.invBtn)
    self.invBtn.backgroundColor = {r=0.14, g=0.42, b=0.24, a=0.98}
    self.invBtn.backgroundColorMouseOver = {r=0.22, g=0.56, b=0.34, a=1.0}
    self.invBtn.borderColor = {r=0.45, g=0.95, b=0.60, a=1.0}
    self:addChild(self.invBtn)

    local xMap = xInv + 94 + tbGap
    self.mapBtn = ISButton:new(xMap, tbY, 82, tbH, tr("btn_map"), self, function(ui)
        local p = getPlayer()
        if ui:isElenaQuest() then
            LivingQuestState.showHouseOnWorldMap(p)
        elseif ui.survivor and ui.survivor.id and LivingQuestState.showCompanionOnWorldMap then
            LivingQuestState.showCompanionOnWorldMap(p, ui.survivor.id)
        end
    end)
    self.mapBtn:initialise()
    self.mapBtn:instantiate()
    self:styleSecondaryButton(self.mapBtn)
    self.mapBtn.backgroundColor = {r=0.10, g=0.24, b=0.34, a=0.95}
    self.mapBtn.backgroundColorMouseOver = {r=0.16, g=0.35, b=0.48, a=1.0}
    self.mapBtn.borderColor = {r=0.28, g=0.58, b=0.82, a=1.0}
    self:addChild(self.mapBtn)

    local xVoice = xMap + 82 + tbGap
    self.muteVoiceBtn = ISButton:new(xVoice, tbY, 88, tbH, "", self, function(ui)
        ui:onToggleVoiceMute()
    end)
    self.muteVoiceBtn:initialise()
    self.muteVoiceBtn:instantiate()
    self.muteVoiceBtn.font = UIFont.Small
    self:updateMuteVoiceButtonStyle()
    self:addChild(self.muteVoiceBtn)

    local xLang = xVoice + 88 + tbGap
    self.langBtn = ISButton:new(xLang, tbY, 88, tbH, tr("lang_btn"), self, function(ui)
        if LivingLanguageUI and LivingLanguageUI.toggle then
            LivingLanguageUI.toggle()
        end
    end)
    self.langBtn:initialise()
    self.langBtn:instantiate()
    self.langBtn.font = UIFont.Small
    self.langBtn.backgroundColor = {r=0.24, g=0.18, b=0.42, a=0.96}
    self.langBtn.backgroundColorMouseOver = {r=0.36, g=0.26, b=0.58, a=1.0}
    self.langBtn.borderColor = {r=0.68, g=0.54, b=0.98, a=1.0}
    self:addChild(self.langBtn)

    local xMin = xLang + 88 + tbGap
    self.minimizeBtn = ISButton:new(xMin, tbY, 104, tbH, tr("btn_minimize"), self, function(ui)
        ui:setMinimizedMode(true)
    end)
    self.minimizeBtn:initialise()
    self.minimizeBtn:instantiate()
    self.minimizeBtn.font = UIFont.Small
    self.minimizeBtn.backgroundColor = {r=0.28, g=0.22, b=0.08, a=0.96}
    self.minimizeBtn.backgroundColorMouseOver = {r=0.42, g=0.33, b=0.12, a=1.0}
    self.minimizeBtn.borderColor = {r=0.88, g=0.72, b=0.28, a=1.0}
    self:addChild(self.minimizeBtn)

    -- Botoes exclusivos do Modo Minimizado (Mini Walkie-Talkie Compacto + Botao Todos + Mochila + Maximizar!)
    self.miniTalkBtn = ISButton:new(8, titleH + 6, 148, 28, "", self, function(ui)
        ui:toggleVoiceRecording()
    end)
    self.miniTalkBtn:initialise()
    self.miniTalkBtn:instantiate()
    self.miniTalkBtn.font = UIFont.Small
    self.miniTalkBtn:setVisible(false)
    self:addChild(self.miniTalkBtn)

    self.miniGroupBtn = ISButton:new(160, titleH + 6, 78, 28, LivingFixText("Todos"), self, function(ui)
        if LivingSquadCommandUI and LivingSquadCommandUI.toggle then
            LivingSquadCommandUI.toggle()
        end
    end)
    self.miniGroupBtn:initialise()
    self.miniGroupBtn:instantiate()
    self.miniGroupBtn.font = UIFont.Small
    self.miniGroupBtn.backgroundColor = {r=0.52, g=0.26, b=0.08, a=0.98}
    self.miniGroupBtn.backgroundColorMouseOver = {r=0.70, g=0.36, b=0.12, a=1.0}
    self.miniGroupBtn.borderColor = {r=1.0, g=0.68, b=0.26, a=1.0}
    self.miniGroupBtn:setVisible(false)
    self:addChild(self.miniGroupBtn)

    self.miniInvBtn = ISButton:new(242, titleH + 6, 84, 28, LivingFixText("Mochila [I]"), self, function(ui)
        local targetS = ui.survivor or LivingSurvivorData.getOrCreateMock()
        if LivingInventoryUI and LivingInventoryUI.open then
            LivingInventoryUI.open(targetS, nil)
        end
    end)
    self.miniInvBtn:initialise()
    self.miniInvBtn:instantiate()
    self.miniInvBtn.font = UIFont.Small
    self.miniInvBtn.backgroundColor = {r=0.16, g=0.38, b=0.22, a=0.98}
    self.miniInvBtn.backgroundColorMouseOver = {r=0.24, g=0.52, b=0.32, a=1.0}
    self.miniInvBtn.borderColor = {r=0.45, g=0.92, b=0.58, a=1.0}
    self.miniInvBtn:setVisible(false)
    self:addChild(self.miniInvBtn)

    self.miniMaximizeBtn = ISButton:new(330, titleH + 6, 98, 28, LivingFixText("Maximizar [+]"), self, function(ui)
        ui:setMinimizedMode(false)
    end)
    self.miniMaximizeBtn:initialise()
    self.miniMaximizeBtn:instantiate()
    self.miniMaximizeBtn.font = UIFont.Small
    self.miniMaximizeBtn.backgroundColor = {r=0.16, g=0.30, b=0.44, a=0.98}
    self.miniMaximizeBtn.backgroundColorMouseOver = {r=0.24, g=0.44, b=0.62, a=1.0}
    self.miniMaximizeBtn.borderColor = {r=0.45, g=0.78, b=0.98, a=1.0}
    self.miniMaximizeBtn:setVisible(false)
    self:addChild(self.miniMaximizeBtn)

    curY = curY + self.headerH + 6

    -- 1B. Barra de Selecao de Radios / Personagens (Aparecem na medida em que os personagens surgem na campanha!)
    self.radioBarY = curY
    self.radioBarH = 26
    local chatW = self.width - (pad * 2)

    self.btnCycleRadio = ISButton:new(pad, curY, 108, self.radioBarH, LivingFixText(("Mudar R" .. string.char(225) .. "dio >")), self, function(ui)
        ui:cycleNextRadioChannel()
    end)
    self.btnCycleRadio:initialise()
    self.btnCycleRadio:instantiate()
    self.btnCycleRadio.font = UIFont.Small
    self.btnCycleRadio.backgroundColor = {r=0.14, g=0.26, b=0.36, a=0.96}
    self.btnCycleRadio.backgroundColorMouseOver = {r=0.20, g=0.38, b=0.52, a=1.0}
    self.btnCycleRadio.borderColor = {r=0.38, g=0.72, b=0.95, a=1.0}
    self:addChild(self.btnCycleRadio)

    self.radioCharButtons = {}
    local allOrder = {
        "survivor_clementine_01",
        "survivor_governor_01",
        "survivor_kenny_01",
        "survivor_glenn_01",
        "survivor_maggie_01",
        "survivor_rick_01"
    }
    for _, sId in ipairs(allOrder) do
        local meta = LivingQuestState.getSurvivorRadioMeta(sId)
        local rBtn = ISButton:new(pad + 114, curY, 90, self.radioBarH, LivingFixText(meta.shortBtnLabel), self, function(ui)
            ui:switchRadioCharacter(sId)
        end)
        rBtn:initialise()
        rBtn:instantiate()
        rBtn.font = UIFont.Small
        self:styleSecondaryButton(rBtn)
        self:addChild(rBtn)
        self.radioCharButtons[sId] = rBtn
    end

    curY = curY + self.radioBarH + 6

    -- 2. Area de Historico de Chat (ISRichTextPanel com Barra de Rolagem)
    local chatH = 252
    self.chatText = ISRichTextPanel:new(pad, curY, chatW, chatH)
    self.chatText.marginRight = 24
    self.chatText:initialise()
    self.chatText:instantiate()
    self.chatText.background = true
    self.chatText.backgroundColor = {r=0.04, g=0.05, b=0.07, a=0.95}
    self.chatText.borderColor = {r=0.20, g=0.23, b=0.28, a=1.0}
    self.chatText.clip = true
    self.chatText.autosetheight = false
    self.chatText:setAnchorLeft(true)
    self.chatText:setAnchorRight(true)
    self.chatText:setAnchorTop(true)
    self.chatText:setAnchorBottom(false)
    self.chatText:addScrollBars()
    self.chatText.onMouseWheel = function(panel, del)
        panel:setYScroll(panel:getYScroll() - (del * 35))
        return true
    end
    self:addChild(self.chatText)

    curY = curY + chatH + 8

    -- 3. Botoes de Acao Rapida Dinamicos conforme a Fase da Campanha
    local btnW = math.floor((chatW - 18) / 4)
    local btnH = 25

    self.btnQuick1 = ISButton:new(pad, curY, btnW, btnH, "", self, function(ui) ui:onQuickAction(1) end)
    self.btnQuick1:initialise()
    self.btnQuick1:instantiate()
    self:styleSecondaryButton(self.btnQuick1)
    self:addChild(self.btnQuick1)

    self.btnQuick2 = ISButton:new(pad + btnW + 6, curY, btnW, btnH, "", self, function(ui) ui:onQuickAction(2) end)
    self.btnQuick2:initialise()
    self.btnQuick2:instantiate()
    self:styleSecondaryButton(self.btnQuick2)
    self:addChild(self.btnQuick2)

    self.btnQuick3 = ISButton:new(pad + (btnW + 6) * 2, curY, btnW, btnH, "", self, function(ui) ui:onQuickAction(3) end)
    self.btnQuick3:initialise()
    self.btnQuick3:instantiate()
    self:styleSecondaryButton(self.btnQuick3)
    self:addChild(self.btnQuick3)

    self.btnQuick4 = ISButton:new(pad + (btnW + 6) * 3, curY, btnW, btnH, "", self, function(ui) ui:onQuickAction(4) end)
    self.btnQuick4:initialise()
    self.btnQuick4:instantiate()
    self:styleSecondaryButton(self.btnQuick4)
    self:addChild(self.btnQuick4)

    curY = curY + btnH + 10

    -- 4. Linha Inferior: Campo de Texto + Botao Falar [V] + Botao Transmitir/Enviar
    local inputH = 30
    local sendBtnW = 94
    local voiceBtnW = 134
    local gap = 6
    local inputW = chatW - voiceBtnW - sendBtnW - (gap * 2)

    self.textEntry = ISTextEntryBox:new("", pad, curY, inputW, inputH)
    self.textEntry.font = UIFont.Small
    self.textEntry:initialise()
    self.textEntry:instantiate()
    self.textEntry.backgroundColor = {r=0.03, g=0.04, b=0.06, a=0.95}
    self.textEntry.borderColor = {r=0.35, g=0.40, b=0.48, a=1.0}
    self.textEntry:setMultipleLine(false)
    self.textEntry.onCommandEntered = function(entry)
        self:onSendSubmitted()
    end
    self:addChild(self.textEntry)

    local voiceX = pad + inputW + gap
    self.voiceBtn = ISButton:new(voiceX, curY, voiceBtnW, inputH, "", self, function(ui)
        ui:toggleVoiceRecording()
    end)
    self.voiceBtn:initialise()
    self.voiceBtn:instantiate()
    self.voiceBtn.font = UIFont.Small
    self:updateVoiceButtonStyle()
    self:addChild(self.voiceBtn)

    local sendX = voiceX + voiceBtnW + gap
    local sendLabel = (self.commMode == "RADIO") and "Transmitir" or "Enviar"
    self.sendBtn = ISButton:new(sendX, curY, sendBtnW, inputH, LivingFixText(sendLabel), self, function(ui)
        ui:onSendSubmitted()
    end)
    self.sendBtn:initialise()
    self.sendBtn:instantiate()
    self.sendBtn.font = UIFont.Small
    self.sendBtn.backgroundColor = {r=0.18, g=0.45, b=0.28, a=1.0}
    self.sendBtn.backgroundColorMouseOver = {r=0.25, g=0.60, b=0.38, a=1.0}
    self.sendBtn.borderColor = {r=0.4, g=0.75, b=0.5, a=1.0}
    self:addChild(self.sendBtn)

    self:updateWindowTitleAndInput()
    self:updateRadioSwitcherButtons()
    self:updateQuickButtonLabels()
    self:refreshDialogueDisplay()
end

function LivingDialogueUI:updateRadioSwitcherButtons()
    if not self.radioCharButtons then return end
    local pad = 12
    local chatW = self.width - (pad * 2)
    local cycleW = 108
    local gap = 4
    local startX = pad + cycleW + gap
    local availW = chatW - cycleW - gap

    local unlocked = (LivingQuestState and LivingQuestState.getUnlockedRadioChannels and LivingQuestState.getUnlockedRadioChannels()) or {
        LivingQuestState.getSurvivorRadioMeta("survivor_clementine_01")
    }

    local unlockedMap = {}
    for _, ch in ipairs(unlocked) do
        unlockedMap[ch.id] = ch
    end

    local curId = (self.survivor and self.survivor.id) or "survivor_clementine_01"
    if curId == "survivor_elena_01" then curId = "survivor_clementine_01" end

    for sId, btn in pairs(self.radioCharButtons) do
        if not unlockedMap[sId] then
            btn:setVisible(false)
        end
    end

    local count = math.max(1, #unlocked)
    local eachW = math.floor((availW - ((count - 1) * gap)) / count)
    local curX = startX

    for idx, ch in ipairs(unlocked) do
        local btn = self.radioCharButtons[ch.id]
        if btn then
            local w = (idx == count) and (pad + chatW - curX) or eachW
            btn:setX(curX)
            btn:setWidth(w)
            local lbl = (count == 1) and ("R" .. string.char(225) .. "dio 102.2 MHz: Clarice") or ch.shortBtnLabel
            btn:setTitle(LivingFixText(lbl))
            if ch.isVillain or ch.id == "survivor_governor_01" then
                if ch.id == curId then
                    btn.backgroundColor = {r=0.58, g=0.08, b=0.08, a=0.98}
                    btn.backgroundColorMouseOver = {r=0.72, g=0.12, b=0.12, a=1.0}
                    btn.borderColor = {r=1.0, g=0.30, b=0.30, a=1.0}
                else
                    btn.backgroundColor = {r=0.30, g=0.07, b=0.07, a=0.95}
                    btn.backgroundColorMouseOver = {r=0.45, g=0.10, b=0.10, a=1.0}
                    btn.borderColor = {r=0.78, g=0.22, b=0.22, a=0.95}
                end
            elseif ch.id == curId then
                btn.backgroundColor = {r=0.12, g=0.42, b=0.24, a=0.98}
                btn.backgroundColorMouseOver = {r=0.18, g=0.54, b=0.32, a=1.0}
                btn.borderColor = {r=0.42, g=0.95, b=0.60, a=1.0}
            else
                self:styleSecondaryButton(btn)
            end
            btn:setVisible(true)
            curX = curX + w + gap
        end
    end
end

function LivingDialogueUI:switchRadioCharacter(survivorId)
    local sId = survivorId or "survivor_clementine_01"
    if sId == "survivor_elena_01" then sId = "survivor_clementine_01" end

    if not LivingQuestState.isCompanionUnlocked(sId) then
        return
    end

    if self.isRecordingMic then
        self.isRecordingMic = false
        self:updateVoiceButtonStyle()
        LivingBridgeClient.cancelVoiceRecording()
    end
    self.isAwaitingResponse = false
    self.awaitingVoiceInput = false
    if LivingBridgeClient and LivingBridgeClient.stopVoicePlayback then
        LivingBridgeClient.stopVoicePlayback()
    end

    self:playPttClickSound()
    if LivingRadioClient and LivingRadioClient.tuneTransmitterToSurvivor then
        LivingRadioClient.tuneTransmitterToSurvivor(sId)
    end

    local targetSurvivor = LivingSurvivorData.getOrCreateSurvivor(sId)
    if sId == "survivor_clementine_01" then
        LivingQuestState.markRadioContactMade()
        LivingQuestState.applyUrgencyToSurvivor(targetSurvivor)
    end

    self.survivor = targetSurvivor
    self.commMode = "RADIO"
    self:updateWindowTitleAndInput()
    self:updateRadioSwitcherButtons()
    self:updateQuickButtonLabels()
    self:refreshDialogueDisplay()
end

function LivingDialogueUI:cycleNextRadioChannel()
    local unlocked = (LivingQuestState and LivingQuestState.getUnlockedRadioChannels and LivingQuestState.getUnlockedRadioChannels()) or {
        LivingQuestState.getSurvivorRadioMeta("survivor_clementine_01")
    }
    if #unlocked <= 1 then
        self:switchRadioCharacter("survivor_clementine_01")
        local p = getPlayer()
        if p then
            LivingPlayerSay(p, ("Apenas o canal 102.2 MHz (Clarice) est" .. string.char(225) .. " ativo por enquanto. Novos canais surgir" .. string.char(227) .. "o conforme os outros personagens aparecerem!"))
        end
        return
    end

    local curId = (self.survivor and self.survivor.id) or "survivor_clementine_01"
    if curId == "survivor_elena_01" then curId = "survivor_clementine_01" end

    local nextIdx = 1
    for i, ch in ipairs(unlocked) do
        if ch.id == curId then
            nextIdx = (i % #unlocked) + 1
            break
        end
    end
    self:switchRadioCharacter(unlocked[nextIdx].id)
end

function LivingDialogueUI:styleSecondaryButton(btn)
    btn.font = UIFont.Small
    btn.backgroundColor = {r=0.14, g=0.16, b=0.20, a=0.92}
    btn.backgroundColorMouseOver = {r=0.22, g=0.26, b=0.32, a=1.0}
    btn.borderColor = {r=0.30, g=0.35, b=0.42, a=0.85}
end

function LivingDialogueUI:updateMuteVoiceButtonStyle()
    if not self.muteVoiceBtn then return end
    if LivingBridgeClient.voiceEnabled then
        self.muteVoiceBtn:setTitle(LivingFixText("Voz: ON"))
        self.muteVoiceBtn.backgroundColor = {r=0.10, g=0.32, b=0.22, a=0.95}
        self.muteVoiceBtn.backgroundColorMouseOver = {r=0.16, g=0.44, b=0.30, a=1.0}
        self.muteVoiceBtn.borderColor = {r=0.32, g=0.75, b=0.52, a=1.0}
    else
        self.muteVoiceBtn:setTitle(LivingFixText("Voz: OFF"))
        self.muteVoiceBtn.backgroundColor = {r=0.22, g=0.16, b=0.18, a=0.95}
        self.muteVoiceBtn.backgroundColorMouseOver = {r=0.32, g=0.22, b=0.24, a=1.0}
        self.muteVoiceBtn.borderColor = {r=0.55, g=0.38, b=0.40, a=0.95}
    end
end

function LivingDialogueUI:onToggleVoiceMute()
    LivingBridgeClient.voiceEnabled = not LivingBridgeClient.voiceEnabled
    if not LivingBridgeClient.voiceEnabled then
        LivingBridgeClient.stopVoicePlayback()
    end
    self:updateMuteVoiceButtonStyle()
end

function LivingDialogueUI:updateVoiceButtonStyle()
    if self.voiceBtn then
        if self.isRecordingMic then
            self.voiceBtn:setTitle(LivingFixText("Gravando! [V]"))
            self.voiceBtn.backgroundColor = {r=0.72, g=0.14, b=0.14, a=1.0}
            self.voiceBtn.backgroundColorMouseOver = {r=0.86, g=0.22, b=0.22, a=1.0}
            self.voiceBtn.borderColor = {r=1.0, g=0.45, b=0.45, a=1.0}
        else
            self.voiceBtn:setTitle(LivingFixText("Falar [V]"))
            self.voiceBtn.backgroundColor = {r=0.12, g=0.38, b=0.55, a=1.0}
            self.voiceBtn.backgroundColorMouseOver = {r=0.18, g=0.50, b=0.72, a=1.0}
            self.voiceBtn.borderColor = {r=0.38, g=0.75, b=0.96, a=1.0}
        end
    end

    if self.miniTalkBtn then
        local sName = (self.survivor and self.survivor.forename) or (self.survivor and self.survivor.fullname) or "Clarice"
        if sName == "Clarice" then sName = "Clarice" end
        if self.isRecordingMic then
            self.miniTalkBtn:setTitle(LivingFixText("Gravando Voz... [V]"))
            self.miniTalkBtn.backgroundColor = {r=0.76, g=0.14, b=0.14, a=1.0}
            self.miniTalkBtn.backgroundColorMouseOver = {r=0.88, g=0.22, b=0.22, a=1.0}
            self.miniTalkBtn.borderColor = {r=1.0, g=0.48, b=0.48, a=1.0}
        elseif self.isAwaitingResponse then
            self.miniTalkBtn:setTitle(LivingFixText("Ouvindo " .. sName .. "..."))
            self.miniTalkBtn.backgroundColor = {r=0.32, g=0.26, b=0.10, a=0.98}
            self.miniTalkBtn.backgroundColorMouseOver = {r=0.42, g=0.34, b=0.14, a=1.0}
            self.miniTalkBtn.borderColor = {r=0.90, g=0.75, b=0.30, a=1.0}
        else
            self.miniTalkBtn:setTitle(LivingFixText("Falar c/ " .. sName .. " [V]"))
            self.miniTalkBtn.backgroundColor = {r=0.12, g=0.42, b=0.26, a=0.98}
            self.miniTalkBtn.backgroundColorMouseOver = {r=0.18, g=0.55, b=0.34, a=1.0}
            self.miniTalkBtn.borderColor = {r=0.42, g=0.95, b=0.62, a=1.0}
        end
    end
end

function LivingDialogueUI:setMinimizedMode(minimized)
    self.isMinimizedMode = (minimized == true)
    local titleH = self:titleBarHeight()

    if self.isMinimizedMode then
        self.expandedX = self:getX()
        self.expandedY = self:getY()
        if self.textEntry and self.textEntry:isFocused() then
            self.textEntry:unfocus()
        end

        if self.groupBtn then self.groupBtn:setVisible(false) end
        if self.invBtn then self.invBtn:setVisible(false) end
        if self.mapBtn then self.mapBtn:setVisible(false) end
        if self.muteVoiceBtn then self.muteVoiceBtn:setVisible(false) end
        if self.langBtn then self.langBtn:setVisible(false) end
        if self.minimizeBtn then self.minimizeBtn:setVisible(false) end
        if self.btnCycleRadio then self.btnCycleRadio:setVisible(false) end
        if self.radioCharButtons then
            for _, rBtn in pairs(self.radioCharButtons) do
                rBtn:setVisible(false)
            end
        end
        if self.chatText then self.chatText:setVisible(false) end
        if self.btnQuick1 then self.btnQuick1:setVisible(false) end
        if self.btnQuick2 then self.btnQuick2:setVisible(false) end
        if self.btnQuick3 then self.btnQuick3:setVisible(false) end
        if self.btnQuick4 then self.btnQuick4:setVisible(false) end
        if self.textEntry then self.textEntry:setVisible(false) end
        if self.voiceBtn then self.voiceBtn:setVisible(false) end
        if self.sendBtn then self.sendBtn:setVisible(false) end

        self:setWidth(436)
        self:setHeight(titleH + 40)
        if not self.miniPosSet then
            local sw = getCore() and getCore():getScreenWidth() or 1280
            self:setX(math.max(20, sw - 456))
            self:setY(math.max(20, 65))
            self.miniPosSet = true
        end

        self:updateVoiceButtonStyle()
        if self.miniTalkBtn then self.miniTalkBtn:setVisible(true) end
        if self.miniGroupBtn then self.miniGroupBtn:setVisible(true) end
        if self.miniInvBtn then self.miniInvBtn:setVisible(true) end
        if self.miniMaximizeBtn then self.miniMaximizeBtn:setVisible(true) end
    else
        if self.miniTalkBtn then self.miniTalkBtn:setVisible(false) end
        if self.miniGroupBtn then self.miniGroupBtn:setVisible(false) end
        if self.miniInvBtn then self.miniInvBtn:setVisible(false) end
        if self.miniMaximizeBtn then self.miniMaximizeBtn:setVisible(false) end

        self:setWidth(620)
        self:setHeight(574)
        if self.expandedX and self.expandedY then
            self:setX(self.expandedX)
            self:setY(self.expandedY)
        end

        if self.groupBtn then self.groupBtn:setVisible(true) end
        if self.invBtn then self.invBtn:setVisible(true) end
        if self.mapBtn then self.mapBtn:setVisible(true) end
        if self.muteVoiceBtn then self.muteVoiceBtn:setVisible(true) end
        if self.langBtn then self.langBtn:setVisible(true) end
        if self.minimizeBtn then self.minimizeBtn:setVisible(true) end
        if self.btnCycleRadio then self.btnCycleRadio:setVisible(true) end
        if self.chatText then self.chatText:setVisible(true) end
        if self.btnQuick1 then self.btnQuick1:setVisible(true) end
        if self.btnQuick2 then self.btnQuick2:setVisible(true) end
        if self.btnQuick3 then self.btnQuick3:setVisible(true) end
        if self.btnQuick4 then self.btnQuick4:setVisible(true) end
        if self.textEntry then self.textEntry:setVisible(true) end
        if self.voiceBtn then self.voiceBtn:setVisible(true) end
        if self.sendBtn then self.sendBtn:setVisible(true) end

        self:updateWindowTitleAndInput()
        self:updateRadioSwitcherButtons()
        self:updateQuickButtonLabels()
        self:updateVoiceButtonStyle()
        self:refreshDialogueDisplay()
    end
end

function LivingDialogueUI:collapse()
    self:setMinimizedMode(not self.isMinimizedMode)
end

function LivingDialogueUI:playPttClickSound()
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not p then return end
    if type(p.getEmitter) == "function" then
        local ok, emitter = pcall(p.getEmitter, p)
        if ok and emitter and type(emitter.playSound) == "function" then
            pcall(emitter.playSound, emitter, "TuneRadio")
        end
    end
end

function LivingDialogueUI:isElenaQuest()
    return LivingQuestState.isMainCampaignSurvivor(self.survivor)
end

LivingDialogueUI.isClementineQuest = LivingDialogueUI.isElenaQuest

-- Atualiza os rotulos dos 4 botoes rapidos de acordo com o Ato e a Fase da Campanha da Clementine
function LivingDialogueUI:updateQuickButtonLabels()
    if not self.btnQuick1 then return end

    self:styleSecondaryButton(self.btnQuick1)

    if not self:isElenaQuest() then
        local s = self.survivor
        if s and s.id == "survivor_governor_01" then
            self.btnQuick1:setTitle(LivingFixText(("Quem " .. string.char(233) .. " voc" .. string.char(234) .. "?")))
            self.btnQuick2:setTitle(LivingFixText("Fique longe da Clarice!"))
            self.btnQuick3:setTitle(LivingFixText(("Onde voc" .. string.char(234) .. " est" .. string.char(225) .. "?")))
            self.btnQuick4:setTitle(LivingFixText(("N" .. string.char(227) .. "o tenho medo!")))
            return
        end
        local tLvl = (s and s.trust and tonumber(s.trust.playerLevel)) or 25
        if tLvl < 60 then
            self.btnQuick1:setTitle(LivingFixText("Falar da Clarice"))
            self.btnQuick2:setTitle(LivingFixText(("Propor Alian" .. string.char(231) .. "a")))
            self.btnQuick3:setTitle(LivingFixText(("Situa" .. string.char(231, 227) .. "o Local")))
            self.btnQuick4:setTitle(LivingFixText("Convencer a Vir"))
        else
            self.btnQuick1:setTitle(LivingFixText("Me Siga"))
            self.btnQuick2:setTitle(LivingFixText("Fique Aqui"))
            self.btnQuick3:setTitle(LivingFixText("Se Esconda"))
            self.btnQuick4:setTitle(LivingFixText("Ataque / Defenda"))
        end
        return
    end

    local qData = LivingQuestState.getData()
    local stage = qData.stage
    local isEn = (qData.preferredLanguage == "EN")

    if self.commMode == "RADIO" then
        if stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            self.btnQuick1:setTitle(LivingFixText(isEn and "Tell: They Died" or ("Contar: Est" .. string.char(227) .. "o Mortos")))
            self.btnQuick1.backgroundColor = {r=0.48, g=0.14, b=0.14, a=0.96}
            self.btnQuick1.borderColor = {r=0.95, g=0.42, b=0.42, a=1.0}
            self.btnQuick2:setTitle(LivingFixText(isEn and "Found Their Letter" or "Achei uma Carta Deles"))
            self.btnQuick3:setTitle(LivingFixText(isEn and "Promise to Protect" or "Prometer Cuidar"))
            self.btnQuick4:setTitle(LivingFixText(isEn and "Stay Calm" or "Pedir Calma"))
        elseif stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO then
            self.btnQuick1:setTitle(LivingFixText(isEn and "Heading Back!" or "Estou Voltando!"))
            self.btnQuick2:setTitle(LivingFixText(isEn and "Comfort Clarice" or "Consolar a Clarice"))
            self.btnQuick3:setTitle(LivingFixText(isEn and "Stay Hidden" or "Continue Escondida"))
            self.btnQuick4:setTitle(LivingFixText(isEn and "Be Strong!" or "Seja Forte!"))
        elseif stage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
            self.btnQuick1:setTitle(LivingFixText(isEn and "At the Airport!" or "Cheguei no Aeroporto!"))
            self.btnQuick2:setTitle(LivingFixText(isEn and "Entering Lobby" or ("Entrando no Sagu" .. string.char(227) .. "o")))
            self.btnQuick3:setTitle(LivingFixText(isEn and "About Parents" or "Fale dos seus Pais"))
            self.btnQuick4:setTitle(LivingFixText(isEn and "Stay Hidden!" or "Fique Escondida!"))
        else
            if not qData.playerNameKnown then
                self.btnQuick1:setTitle(LivingFixText(isEn and "Where are you?" or ("Onde voc" .. string.char(234) .. " est" .. string.char(225) .. "?")))
                self.btnQuick2:setTitle(LivingFixText(isEn and "Tell my Name" or "Dizer meu Nome"))
                self.btnQuick3:setTitle(LivingFixText(isEn and "Check Prep" or "Checar Preparo"))
                self.btnQuick4:setTitle(LivingFixText(isEn and "On my way!" or "Estou a caminho!"))
            else
                self.btnQuick1:setTitle(LivingFixText(isEn and "Where are you?" or ("Onde voc" .. string.char(234) .. " est" .. string.char(225) .. "?")))
                self.btnQuick2:setTitle(LivingFixText(isEn and "How are things?" or ("Como est" .. string.char(225) .. " a" .. string.char(237) .. "?")))
                self.btnQuick3:setTitle(LivingFixText(isEn and "Check Prep" or "Checar Preparo"))
                self.btnQuick4:setTitle(LivingFixText(isEn and "On my way!" or "Estou a caminho!"))
            end
        end
    else
        if stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED and not LivingQuestState.playerCanDeliverParentsLetter(getPlayer()) then
            self.btnQuick1:setTitle(LivingFixText(isEn and "Backpack / Trade" or "Mochila / Trocar"))
            self.btnQuick2:setTitle(LivingFixText(isEn and "Training Closet" or ("Arm" .. string.char(225) .. "rio de Treino")))
            self.btnQuick3:setTitle(LivingFixText(isEn and "Check Barricades" or "Checar Barricadas"))
            self.btnQuick4:setTitle(LivingFixText(isEn and "Stay Safe" or "Ficar Segura"))
        else
            if LivingQuestState.playerCanDeliverParentsLetter(getPlayer()) then
                self.btnQuick1:setTitle(LivingFixText(isEn and "Give Parents' Letter" or "Entregar Carta dos Pais"))
                self.btnQuick1.backgroundColor = {r=0.52, g=0.34, b=0.08, a=0.98}
                self.btnQuick1.borderColor = {r=0.98, g=0.82, b=0.32, a=1.0}
            else
                self.btnQuick1:setTitle(LivingFixText(isEn and "Comfort / Talk" or "Consolar / Conversar"))
            end
            self.btnQuick2:setTitle(LivingFixText(isEn and "Backpack / Trade" or "Mochila / Trocar"))
            self.btnQuick3:setTitle(LivingFixText(isEn and "Request Bandage" or "Pedir Curativo"))
            self.btnQuick4:setTitle(LivingFixText(isEn and "Follow / Hide" or "Seguir / Esconder"))
        end
    end
end

function LivingDialogueUI:onQuickAction(slot)
    if self.isAwaitingResponse then return end
    if self.isRecordingMic then
        self.isRecordingMic = false
        self:updateVoiceButtonStyle()
        LivingBridgeClient.cancelVoiceRecording()
    end

    local p = getPlayer()
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()

    if not self:isElenaQuest() then
        if s and s.id == "survivor_governor_01" then
            if slot == 1 then self:processPlayerDialogue(("Quem " .. string.char(233) .. " voc" .. string.char(234) .. " e o que quer com a gente?"))
            elseif slot == 2 then self:processPlayerDialogue(("Fique bem longe da Clarice, seu desgra" .. string.char(231) .. "ado!"))
            elseif slot == 3 then self:processPlayerDialogue(("Se " .. string.char(233) .. " t" .. string.char(227) .. "o valente assim, diz onde voc" .. string.char(234) .. " est" .. string.char(225) .. " escondido!"))
            elseif slot == 4 then self:processPlayerDialogue(("Eu n" .. string.char(227) .. "o tenho medo das suas amea" .. string.char(231) .. "as, Comandante!")) end
            return
        end
        local tLvl = (s and s.trust and tonumber(s.trust.playerLevel)) or 25
        if tLvl < 60 then
            if slot == 1 then self:processPlayerDialogue(("Eu resgatei e estou protegendo a pequena Clarice como se fosse minha fam" .. string.char(237) .. "lia! Precisamos de pessoas honradas no nosso grupo."))
            elseif slot == 2 then self:processPlayerDialogue(("Podemos unir for" .. string.char(231) .. "as, dividir suprimentos, armas e proteger a Clarice e todo o grupo juntos!"))
            elseif slot == 3 then self:processPlayerDialogue(("Como est" .. string.char(225) .. " a situa" .. string.char(231, 227) .. "o por a" .. string.char(237) .. "? Voc" .. string.char(234) .. "s est" .. string.char(227) .. "o seguros contra os zumbis?"))
            elseif slot == 4 then self:processPlayerDialogue(("Junte-se a mim e " .. string.char(224) .. " Clarice! Prometo lealdade total para sobrevivermos juntos.")) end
        else
            if slot == 1 then
                if LivingWorldNPC and LivingWorldNPC.setCompanionOrder then LivingWorldNPC.setCompanionOrder(s.id, "Seguindo") end
                self:processPlayerDialogue(("Me siga! Vamos avan" .. string.char(231) .. "ar juntos."))
            elseif slot == 2 then
                if LivingWorldNPC and LivingWorldNPC.setCompanionOrder then LivingWorldNPC.setCompanionOrder(s.id, "Aguardando") end
                self:processPlayerDialogue(("Fique aqui vigiando esta posi" .. string.char(231, 227) .. "o at" .. string.char(233) .. " eu voltar!"))
            elseif slot == 3 then
                if LivingWorldNPC and LivingWorldNPC.setCompanionOrder then LivingWorldNPC.setCompanionOrder(s.id, "Escondida") end
                self:processPlayerDialogue(("Se esconda e fique agachado em sil" .. string.char(234) .. "ncio!"))
            elseif slot == 4 then
                if LivingWorldNPC and LivingWorldNPC.setCompanionOrder then LivingWorldNPC.setCompanionOrder(s.id, "Combate") end
                self:processPlayerDialogue("Ataque os infectados por perto! Me cubra!")
            end
        end
        return
    end

    local qData = LivingQuestState.getData()
    local stage = qData.stage
    local isEn = (qData.preferredLanguage == "EN")

    if self.commMode == "RADIO" then
        if stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            if slot == 1 then
                self:processPlayerDialogue(isEn
                    and "Clarice... are you on the radio on 102.2? I reached the Louisville Airport Lobby... I'm so sorry, little one, but I found your parents. They died, they didn't make it..."
                    or ("Clarice... voc" .. string.char(234) .. " est" .. string.char(225) .. " na escuta na 102.2? Eu entrei no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville... Sinto muito mesmo, pequena, mas encontrei seu pai e sua m" .. string.char(227) .. "e. Eles est" .. string.char(227) .. "o mortos, n" .. string.char(227) .. "o resistiram..."))
            elseif slot == 2 then
                self:processPlayerDialogue(isEn
                    and "Clarice, I'm so sorry... Ed and Cristiane passed away here at the airport lobby, and they left a farewell letter for you! I'm bringing the letter with me to hand it to you in person so you can read it."
                    or ("Clarice, sinto muito... Guilherme (Gui) e Cristiane (Cris) morreram aqui no sagu" .. string.char(227) .. "o do aeroporto, e deixaram uma carta de despedida para voc" .. string.char(234) .. "! Estou levando a carta comigo para entregar nas suas m" .. string.char(227) .. "os quando eu chegar a" .. string.char(237) .. " para voc" .. string.char(234) .. " mesma ler."))
            elseif slot == 3 then
                self:processPlayerDialogue(isEn
                    and "Clarice, your parents died before I got here... But listen to me: you're not alone! I'm leaving the airport right now to come back and protect you!"
                    or ("Clarice, infelizmente seus pais morreram antes de eu chegar... Mas escuta minha voz: voc" .. string.char(234) .. " n" .. string.char(227) .. "o est" .. string.char(225) .. " mais sozinha! Estou saindo do aeroporto agora para voltar e cuidar de voc" .. string.char(234) .. "!"))
            elseif slot == 4 then
                self:processPlayerDialogue(isEn
                    and "Clarice, stay hidden and hold the walkie-talkie tight... I'm inside the Louisville Airport Lobby and have very hard news for you."
                    or ("Clarice, fica bem escondida e segura firme o walkie-talkie... Estou aqui no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville e preciso ter uma conversa muito dif" .. string.char(237) .. "cil com voc" .. string.char(234) .. "."))
            end
        elseif stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO then
            if slot == 1 then
                self:processPlayerDialogue(isEn
                    and "Hold on, Clarice! I'm leaving the Louisville Airport right now to come back to you!"
                    or ("Aguenta firme a" .. string.char(237) .. ", Clarice! J" .. string.char(225) .. " estou saindo do Aeroporto de Louisville para voltar pra voc" .. string.char(234) .. "!"))
            elseif slot == 2 then
                self:processPlayerDialogue(isEn
                    and "I know it hurts so much to lose your parents, little one... Cry all you need, but stay quiet in hiding, I'm on my way."
                    or ("Eu sei que est" .. string.char(225) .. " doendo demais perder seus pais, pequena... Chora o que precisar, mas fica quieta no esconderijo que j" .. string.char(225) .. " estou chegando."))
            elseif slot == 3 then
                self:processPlayerDialogue(isEn
                    and "Don't leave the hideout for anything! Keep the walkie-talkie on 102.2 MHz until I open the door."
                    or ("N" .. string.char(227) .. "o saia do esconderijo por nada! Mantenha o walkie-talkie ligado na 102.2 MHz at" .. string.char(233) .. " eu abrir a porta."))
            elseif slot == 4 then
                self:processPlayerDialogue(isEn
                    and "Your parents asked in the note for you to be brave, Clarice. We're going to survive this together!"
                    or ("Seus pais pediram no bilhete para voc" .. string.char(234) .. " ser corajosa, Clarice. N" .. string.char(243) .. "s dois vamos sobreviver juntos!"))
            end
        elseif stage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
            if slot == 1 then
                self:processPlayerDialogue(isEn
                    and "Clarice, on the radio! I arrived at the Louisville International Airport, heading into the main lobby to find your parents!"
                    or ("Clarice, na escuta! Cheguei no Aeroporto Internacional de Louisville, estou entrando no sagu" .. string.char(227) .. "o principal atr" .. string.char(225) .. "s dos seus pais!"))
            elseif slot == 2 then
                self:processPlayerDialogue(isEn
                    and "I'm clearing the infected near the airport terminal! Keep hidden with the walkie-talkie on 102.2!"
                    or "Estou abrindo caminho pelos infectados no terminal do aeroporto! Continue bem escondida com o walkie-talkie na 102.2!")
            elseif slot == 3 then
                self:processPlayerDialogue(isEn
                    and "Clarice, what did your dad and mom say the last time they spoke to you from the Louisville Airport Lobby?"
                    or ("Clarice, me lembra do que seu pai e sua m" .. string.char(227) .. "e disseram na " .. string.char(250) .. "ltima vez que falaram com voc" .. string.char(234) .. " do Sagu" .. string.char(227) .. "o do Aeroporto de Louisville?"))
            elseif slot == 4 then
                self:processPlayerDialogue(isEn
                    and "Is everything safe where you're hiding, Clarice? Don't make any noise until I get back from the airport!"
                    or ("Est" .. string.char(225) .. " tudo seguro a" .. string.char(237) .. " onde voc" .. string.char(234) .. " est" .. string.char(225) .. " escondida, Clarice? N" .. string.char(227) .. "o fa" .. string.char(231) .. "a barulho at" .. string.char(233) .. " eu voltar do aeroporto!"))
            end
        else
            if slot == 1 then
                self:processPlayerDialogue(isEn
                    and "Clarice, can you give me directions to your house in Irvington? Where is it exactly?"
                    or ("Clarice, me passa refer" .. string.char(234) .. "ncias de como chegar na sua casa em Irvington! Onde ela fica exatamente?"))
            elseif slot == 2 then
                if not qData.playerNameKnown then
                    local myName = isEn and "Survivor" or "Sobrevivente"
                    if p and p:getDescriptor() then
                        local fn = p:getDescriptor():getForename()
                        if fn and string.len(fn) > 0 then myName = fn end
                    end
                    self:processPlayerDialogue(isEn
                        and ("My name is " .. myName .. "! You can call me that on the radio, Clarice.")
                        or (("Meu nome " .. string.char(233) .. " ") .. myName .. ("! Pode me chamar assim pelo r" .. string.char(225) .. "dio, Clarice.")))
                else
                    self:processPlayerDialogue(isEn
                        and "Hang in there at the house, Clarice! Are there walkers nearby? Do you have supplies?"
                        or ("Aguenta firme a" .. string.char(237) .. " na casa, Clarice! Tem zumbis rondando por perto? Voc" .. string.char(234) .. " tem suprimentos?"))
                end
            elseif slot == 3 then
                local prep = LivingQuestState.scanPlayerPreparation(p)
                local town = p and LivingQuestState.getTownAt(p:getX(), p:getY()) or "Knox County"
                if prep.isFullyPrepared then
                    self:processPlayerDialogue(isEn
                        and ("Clarice, I'm on my way in " .. town .. ". I have a fueled car, food and weapons to reach you in Irvington!")
                        or ("Clarice, estou em " .. town .. (". J" .. string.char(225) .. " tenho carro abastecido, comida e armas para chegar at" .. string.char(233) .. " voc" .. string.char(234) .. " em Irvington!")))
                else
                    local faltando = table.concat(prep.missingList or {}, "; ")
                    self:processPlayerDialogue(isEn
                        and ("Clarice, I'm on my way in " .. town .. ". Still need to gear up with: " .. faltando .. ".")
                        or ("Clarice, estou a caminho em " .. town .. ". Ainda preciso me equipar com: " .. faltando .. "."))
                end
            elseif slot == 4 then
                self:processPlayerDialogue(isEn
                    and "Don't be afraid, Clarice! Lock your doors in Irvington, I'm on my way to rescue you!"
                    or ("N" .. string.char(227) .. "o tenha medo, Clarice! Tranque bem as portas a" .. string.char(237) .. " em Irvington que eu estou a caminho para te resgatar!"))
            end
        end
    else
        -- Modo Presencial (Casa em Irvington / Estrada / Guardiao)
        if stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED and not LivingQuestState.playerCanDeliverParentsLetter(p) then
            if slot == 1 then
                if LivingInventoryUI and LivingInventoryUI.open then
                    LivingInventoryUI.open(s, nil)
                end
            elseif slot == 2 then
                self:processPlayerDialogue(("Clarice, voc" .. string.char(234) .. " falou dos livros e fitas VHS do seu pai ex-combatente. Onde fica o arm" .. string.char(225) .. "rio?"))
            elseif slot == 3 then
                local curClem = (LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena()) or nil
                local safeHouse = LivingQuestState.scanClemSafeHouse(p, curClem)
                local prep = LivingQuestState.scanPlayerPreparation(p, curClem)
                if safeHouse.isSafeHouseReady then
                    self:processPlayerDialogue(("A casa est" .. string.char(225) .. " bem fortificada! Barricamos as janelas (") .. tostring(safeHouse.barricadedCount) .. ("), o arm" .. string.char(225) .. "rio tem comida (") .. tostring(safeHouse.cabinetFood) .. (") e " .. string.char(225) .. "gua (") .. tostring(safeHouse.cabinetWater) .. ("), e voc" .. string.char(234) .. " est" .. string.char(225) .. " segura aqui dentro."))
                else
                    local faltam = table.concat(prep.missingList or {}, "; ")
                    self:processPlayerDialogue(("Clarice, antes de irmos at" .. string.char(233) .. " Louisville atr" .. string.char(225) .. "s dos seus pais, precisamos deixar voc" .. string.char(234) .. " segura aqui na casa: ") .. faltam .. ".")
                end
            elseif slot == 4 then
                local curOrder = s.state and s.state.currentOrder or "Aguardando"
                if curOrder == "Seguindo" then
                    LivingWorldNPC.setOrder("Escondida")
                    self:processPlayerDialogue("Clarice, fique bem protegida aqui dentro da casa barricada com seu walkie-talkie ligado na 102.2 MHz! Eu vou treinar e abrir caminho.")
                else
                    local okFollow = LivingWorldNPC.setOrder("Seguindo")
                    if okFollow then
                        self:processPlayerDialogue(("Vem comigo, Clarice! Fique bem perto atr" .. string.char(225) .. "s de mim e n" .. string.char(227) .. "o solte o bon" .. string.char(233) .. "."))
                    else
                        LivingSurvivorData.addMessage(s, "Clarice", false, ("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Chegue mais perto de mim primeiro para eu poder te seguir em seguran" .. string.char(231) .. "a!"))
                        self:refreshDialogueDisplay()
                    end
                end
            end
        else
            if slot == 1 then
                if LivingQuestState.playerCanDeliverParentsLetter(p) then
                    LivingQuestState.deliverParentsLetterToClem(p, s)
                    return
                end
                self:processPlayerDialogue(("Como voc" .. string.char(234) .. " est" .. string.char(225) .. " se sentindo agora, Clarice? Estou aqui do seu lado, vou cuidar de voc" .. string.char(234) .. " como fam" .. string.char(237) .. "lia."))
            elseif slot == 2 then
                if LivingInventoryUI and LivingInventoryUI.open then
                    LivingInventoryUI.open(s, nil)
                end
            elseif slot == 3 then
                self:processPlayerDialogue(("Clarice, acabei me machucando na luta. Voc" .. string.char(234) .. " consegue me ajudar a colocar um curativo?"))
            elseif slot == 4 then
                local curOrder = s.state and s.state.currentOrder or "Aguardando"
                if curOrder == "Seguindo" then
                    LivingWorldNPC.setOrder("Escondida")
                    self:processPlayerDialogue(("Clarice, fique escondida aqui em seguran" .. string.char(231) .. "a com o walkie-talkie na 102.2 MHz at" .. string.char(233) .. " eu limpar a " .. string.char(225) .. "rea e voltar."))
                else
                    local okFollow = LivingWorldNPC.setOrder("Seguindo")
                    if okFollow then
                        self:processPlayerDialogue(("Vamos juntos, Clarice! Fique logo atr" .. string.char(225) .. "s de mim."))
                    else
                        LivingSurvivorData.addMessage(s, "Clarice", false, ("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Chegue mais perto de mim primeiro para eu poder te seguir em seguran" .. string.char(231) .. "a!"))
                        self:refreshDialogueDisplay()
                    end
                end
            end
        end
    end
end

function LivingDialogueUI:truncateTextToWidth(text, maxPx, font)
    local str = tostring(text or "")
    if str == "" then return "" end
    local tm = getTextManager and getTextManager() or nil
    if tm and tm.MeasureStringX then
        local ok, w = pcall(tm.MeasureStringX, tm, font or UIFont.Small, str)
        if ok and w and w <= maxPx then
            return str
        end
        if ok and w and w > maxPx then
            local cut = string.len(str)
            while cut > 6 do
                cut = cut - 2
                local candidate = string.sub(str, 1, cut) .. "..."
                local ok2, w2 = pcall(tm.MeasureStringX, tm, font or UIFont.Small, candidate)
                if ok2 and w2 and w2 <= maxPx then
                    return candidate
                end
            end
            return string.sub(str, 1, 6) .. "..."
        end
    end
    local maxChars = math.max(12, math.floor(maxPx / 6.5))
    if string.len(str) > maxChars then
        return string.sub(str, 1, maxChars - 3) .. "..."
    end
    return str
end

function LivingDialogueUI:prerender()
    ISCollapsableWindow.prerender(self)

    if self.isRecordingMic then
        local nowMs = getTimestampMs and getTimestampMs() or (os.time() * 1000)
        if (nowMs - (self.micStartMs or nowMs)) >= 25000 then
            self:toggleVoiceRecording()
        end
    end

    if self.isMinimizedMode then
        self:updateVoiceButtonStyle()
        return
    end

    local pad = 12
    local hX = pad
    local hY = self.headerY
    local hW = self.width - (pad * 2)
    local hH = self.headerH

    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local isGovernor = (s and s.id == "survivor_governor_01")
    local qData = LivingQuestState.getData()
    local isTragicStage = (not isGovernor) and (qData.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD)

    if isGovernor then
        self:drawRect(hX, hY, hW, hH, 0.88, 0.20, 0.05, 0.06)
        self:drawRectBorder(hX, hY, hW, hH, 0.96, 0.88, 0.24, 0.24)
    elseif isTragicStage and self.commMode == "RADIO" then
        self:drawRect(hX, hY, hW, hH, 0.86, 0.22, 0.08, 0.10)
        self:drawRectBorder(hX, hY, hW, hH, 0.96, 0.85, 0.30, 0.30)
    elseif self.commMode == "RADIO" then
        self:drawRect(hX, hY, hW, hH, 0.82, 0.08, 0.15, 0.12)
        self:drawRectBorder(hX, hY, hW, hH, 0.95, 0.25, 0.62, 0.40)
    else
        self:drawRect(hX, hY, hW, hH, 0.78, 0.12, 0.14, 0.18)
        self:drawRectBorder(hX, hY, hW, hH, 0.90, 0.28, 0.32, 0.38)
    end

    local avatarX = hX + 8
    local avatarY = hY + 6
    local avatarSize = 62
    local meta = self:getCurrentRadioMeta()
    if self.commMode == "RADIO" then
        if isGovernor then
            self:drawRect(avatarX, avatarY, avatarSize, avatarSize, 0.94, 0.30, 0.06, 0.06)
            self:drawRectBorder(avatarX, avatarY, avatarSize, avatarSize, 1.0, 0.95, 0.30, 0.28)
            self:drawTextCentre(tostring(meta.freqNumber or "88.4"), avatarX + (avatarSize / 2), avatarY + 12, 1.0, 0.42, 0.38, 1.0, UIFont.Medium)
            self:drawTextCentre("MHz", avatarX + (avatarSize / 2), avatarY + 34, 0.95, 0.70, 0.65, 0.9, UIFont.Small)
        else
            self:drawRect(avatarX, avatarY, avatarSize, avatarSize, 0.92, 0.08, 0.24, 0.16)
            self:drawRectBorder(avatarX, avatarY, avatarSize, avatarSize, 1.0, 0.35, 0.85, 0.55)
            self:drawTextCentre(tostring(meta.freqNumber or "102.2"), avatarX + (avatarSize / 2), avatarY + 12, 0.45, 1.0, 0.65, 1.0, UIFont.Medium)
            self:drawTextCentre("MHz", avatarX + (avatarSize / 2), avatarY + 34, 0.70, 0.95, 0.80, 0.9, UIFont.Small)
        end
    else
        self:drawRect(avatarX, avatarY, avatarSize, avatarSize, 0.9, 0.14, 0.24, 0.38)
        self:drawRectBorder(avatarX, avatarY, avatarSize, avatarSize, 1.0, 0.42, 0.65, 0.92)
        local initials = "CL"
        if s.fullname then
            local w1, w2 = string.match(s.fullname, "^(%a)%S*%s+(%a)")
            if w1 and w2 then
                initials = string.upper(w1 .. w2)
            elseif string.len(s.fullname) >= 2 then
                initials = string.upper(string.sub(s.fullname, 1, 2))
            end
        end
        self:drawTextCentre(initials, avatarX + (avatarSize / 2), avatarY + 18, 0.9, 0.95, 1.0, 1.0, UIFont.Large)
    end

    local infoX = avatarX + avatarSize + 12
    local statsX = self.width - pad - 114
    local infoMaxW = math.max(180, statsX - infoX - 14)

    local compLoc = (s and s.id and LivingQuestState.COMPANION_LOCATIONS and LivingQuestState.COMPANION_LOCATIONS[s.id]) or nil
    local freqStr = (meta and meta.freqNumber) or (compLoc and compLoc.freqText) or "102.2"

    local modeTag = (self.commMode == "RADIO") and (("  [R" .. string.char(193) .. "DIO ") .. tostring(freqStr) .. "]") or "  [PRESENCIAL]"
    local titleLine = self:truncateTextToWidth(LivingFixText(s.fullname .. modeTag), infoMaxW, UIFont.Medium)
    if isGovernor then
        self:drawText(titleLine, infoX, hY + 6, 1.0, 0.45, 0.40, 1.0, UIFont.Medium)
    else
        self:drawText(titleLine, infoX, hY + 6, 1.0, 0.92, 0.75, 1.0, UIFont.Medium)
    end

    local subText = s.profession or "Sobrevivente"
    if isGovernor then
        subText = ("Vil" .. string.char(227) .. "o / L" .. string.char(237) .. "der Hostil | Frio, s" .. string.char(225) .. "dico e amea" .. string.char(231) .. "ador")
    elseif self:isElenaQuest() then
        local urg = LivingQuestState.getUrgencyInfo()
        if LivingQuestState.isClemAloneInHouse(qData.stage) then
            local pObj = getPlayer()
            local distMeters, distKm, dirLabel, arrow = LivingQuestState.getHouseDirectionAndDistance(pObj)
            subText = "12 anos | Irvington: " .. tostring(dirLabel) .. " " .. tostring(arrow) .. " (" .. string.format("%.1f", distKm) .. " km) | Pilhas: " .. tostring(urg.batteryPercent) .. "%"
        elseif qData.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            subText = ("12 anos | Esperando not" .. string.char(237) .. "cias dos pais no r" .. string.char(225) .. "dio 102.2 MHz!")
        elseif qData.toldClemParentsDead then
            subText = "12 anos | Protegida do Grupo | Ordem: " .. tostring(s.state and s.state.currentOrder or "Aguardando")
        elseif qData.stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED then
            subText = "12 anos | Abrigo em Irvington | Ordem: " .. tostring(s.state and s.state.currentOrder or "Aguardando")
        else
            subText = "12 anos | Buscando pais em Louisville | Ordem: " .. tostring(s.state and s.state.currentOrder or "Aguardando")
        end
    elseif compLoc then
        local pObj = getPlayer()
        local _, distKm, dirLabel, arrow = LivingQuestState.getDirectionAndDistanceToPoint(pObj, compLoc.x, compLoc.y)
        local tLvl = (s.trust and tonumber(s.trust.playerLevel)) or 25
        if tLvl >= 60 then
            subText = compLoc.role .. " | Recrutado! Ordem: " .. tostring(s.state and s.state.currentOrder or "Seguindo")
        else
            subText = compLoc.role .. " | " .. compLoc.city .. ": " .. tostring(dirLabel) .. " " .. tostring(arrow) .. " (" .. string.format("%.1f", distKm) .. " km)"
        end
    elseif s.personality and s.personality.trait then
        subText = subText .. " | " .. s.personality.trait
    end
    local cleanSub = self:truncateTextToWidth(LivingFixText(subText), infoMaxW, UIFont.Small)
    self:drawText(cleanSub, infoX, hY + 28, 0.78, 0.88, 0.94, 0.95, UIFont.Small)

    if isGovernor then
        local t = function(k, a1) return (LivingI18n and LivingI18n.t) and LivingI18n.t(k, a1) or k end
        self:drawText(t("lbl_hostile_status"), infoX, hY + 47, 1.0, 0.36, 0.36, 1.0, UIFont.Small)

        self:drawText(t("lbl_hostile_signal"), statsX, hY + 8, 1.0, 0.36, 0.36, 1.0, UIFont.Small)
        self:drawText(LivingFixText("Freq: 88.4 MHz"), statsX, hY + 27, 0.96, 0.68, 0.36, 1.0, UIFont.Small)
        self:drawText(t("lbl_threat_high"), statsX, hY + 46, 1.0, 0.42, 0.42, 1.0, UIFont.Small)
    else
        local t = function(k, a1) return (LivingI18n and LivingI18n.t) and LivingI18n.t(k, a1) or k end
        local trustLevel = (s.trust and s.trust.playerLevel) or 55
        local trustInfo = LivingSurvivorData.getTrustInfo(trustLevel)
        local trustLabel = LivingFixText(t("lbl_trust") .. ": " .. trustInfo.label .. " (" .. tostring(trustLevel) .. "%)")
        self:drawText(trustLabel, infoX, hY + 47, trustInfo.r, trustInfo.g, trustInfo.b, 1.0, UIFont.Small)

        local labelW = 165
        local tm = getTextManager and getTextManager() or nil
        if tm and tm.MeasureStringX then
            local okW, mw = pcall(tm.MeasureStringX, tm, UIFont.Small, trustLabel)
            if okW and mw then labelW = math.floor(mw) end
        end
        local barX = infoX + labelW + 10
        local barW = math.min(96, (statsX - 14) - barX)
        if barW >= 32 then
            local barY = hY + 50
            local barH = 9
            local fillW = math.floor(barW * (math.max(0, math.min(100, trustLevel)) / 100))
            self:drawRect(barX, barY, barW, barH, 0.8, 0.05, 0.06, 0.08)
            self:drawRect(barX, barY, fillW, barH, 0.95, trustInfo.r, trustInfo.g, trustInfo.b)
            self:drawRectBorder(barX, barY, barW, barH, 0.9, 0.4, 0.45, 0.5)
        end

        local n = s.needs or { hunger = 45, thirst = 40, fatigue = 50, health = 92 }
        local hr, hg, hb, ha = self:getNeedColor(n.hunger)
        self:drawText(t("lbl_hunger") .. ": " .. tostring(n.hunger) .. "%", statsX, hY + 8, hr, hg, hb, ha, UIFont.Small)
        local tr, tg, tb, ta = self:getNeedColor(n.thirst)
        self:drawText(t("lbl_thirst") .. ": " .. tostring(n.thirst) .. "%", statsX, hY + 27, tr, tg, tb, ta, UIFont.Small)
        local hpVal = tonumber(n.health) or 92
        local mr, mg, mb, ma = self:getNeedColor(100 - hpVal)
        self:drawText(t("lbl_health") .. ": " .. tostring(hpVal) .. "%", statsX, hY + 46, mr, mg, mb, ma, UIFont.Small)
    end

    local t = function(k, a1) return (LivingI18n and LivingI18n.t) and LivingI18n.t(k, a1) or k end
    local bannerY = hY + hH - 25
    self:drawRect(hX + 4, bannerY, hW - 8, 21, 0.85, 0.04, 0.06, 0.09)
    local objText = ""
    if isGovernor then
        objText = t("lbl_gov_obj")
    elseif self:isElenaQuest() then
        objText = LivingQuestState.getObjectiveBanner(getPlayer())
    else
        objText = tostring(s.state and s.state.currentOrder or "Aguardando")
    end
    local bR, bG, bB = 0.95, 0.85, 0.42
    if isGovernor or isTragicStage then
        bR, bG, bB = 1.0, 0.50, 0.46
    end
    local cleanObj = self:truncateTextToWidth(LivingFixText(t("lbl_objective") .. ": " .. objText), hW - 20, UIFont.Small)
    self:drawText(cleanObj, hX + 10, bannerY + 3, bR, bG, bB, 1.0, UIFont.Small)

    local footerY = self.height - 23
    local hint = self:isElenaQuest() and t("hint_elena") or t("hint_other")
    self:drawTextCentre(hint, self.width / 2, footerY, 0.55, 0.60, 0.65, 0.85, UIFont.Small)
end

function LivingDialogueUI:getNeedColor(val)
    local v = tonumber(val) or 50
    if v < 40 then
        return 0.4, 0.85, 0.4, 1.0
    elseif v < 70 then
        return 0.9, 0.8, 0.3, 1.0
    else
        return 0.95, 0.35, 0.35, 1.0
    end
end

function LivingDialogueUI:refreshDialogueDisplay()
    if not self.chatText then return end
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local meta = self:getCurrentRadioMeta()
    local fTxt = meta.freqText or "102.2 MHz"
    local sName = s.fullname or "Clarice"
    local text = ""
    local history = s.dialogueHistory or {}

    for _, msg in ipairs(history) do
        local cleanText = LivingFixText(msg.text or "")
        if msg.isSystemAlert then
            text = text .. " <RGB:1.0,0.45,0.40> " .. cleanText .. " <LINE> <LINE>"
        elseif msg.isPlayer then
            local youLabel = msg.sender or ((self.commMode == "RADIO") and ("Voc" .. string.char(234) .. " [" .. fTxt .. "]") or ("Voc" .. string.char(234)))
            text = text .. " <RGB:0.35,0.75,1.0> [" .. LivingFixText(youLabel) .. "]: <LINE> <RGB:1.0,1.0,1.0> " .. cleanText .. " <LINE> <LINE>"
        else
            local senderName = LivingFixText(msg.sender or sName)
            if self.commMode == "RADIO" then
                text = text .. " <RGB:0.45,0.95,0.65> [" .. senderName .. "]: <LINE> <RGB:0.90,0.96,0.92> " .. cleanText .. " <LINE> <LINE>"
            else
                text = text .. " <RGB:1.0,0.75,0.35> [" .. senderName .. "]: <LINE> <RGB:0.92,0.92,0.92> " .. cleanText .. " <LINE> <LINE>"
            end
        end
    end

    if self.isRecordingMic then
        local recMsg = (self.commMode == "RADIO")
            and ("[MICROFONE ABERTO EM " .. fTxt .. " - Fale agora com " .. sName .. " e aperte [V] para enviar c" .. string.char(226) .. "mbio...]")
            or ("[MICROFONE ABERTO - Fale com " .. sName .. " e aperte [V] para concluir...]")
        text = text .. " <RGB:1.0,0.42,0.42> " .. LivingFixText(recMsg) .. " <LINE> <LINE>"
    elseif self.isAwaitingResponse then
        local waitMsg = ""
        if self.awaitingVoiceInput then
            waitMsg = (self.commMode == "RADIO")
                and ("[Transmitindo sua voz no walkie-talkie " .. fTxt .. " e ouvindo " .. sName .. "... *chiado*]")
                or ("[Ouvindo sua voz e aguardando resposta de " .. sName .. "...]")
        else
            waitMsg = (self.commMode == "RADIO")
                and ("[Aguardando voz de " .. sName .. " na frequ" .. string.char(234) .. "ncia " .. fTxt .. "... *chiado*]")
                or ("[" .. sName .. (" est" .. string.char(225) .. " respondendo...]"))
        end
        text = text .. " <RGB:0.65,0.85,0.75> " .. LivingFixText(waitMsg) .. " <LINE> <LINE>"
    end

    self.chatText:setText(text)
    self.chatText:paginate()

    local scrollH = self.chatText:getScrollHeight()
    local viewH = self.chatText:getHeight()
    if scrollH > viewH then
        self.chatText:setYScroll(viewH - scrollH)
    else
        self.chatText:setYScroll(0)
    end
end

function LivingDialogueUI:onMouseWheel(del)
    if self.chatText then
        return self.chatText:onMouseWheel(del)
    end
    return false
end

function LivingDialogueUI:onSendSubmitted()
    if self.isAwaitingResponse then return end
    if not self.textEntry then return end
    local text = self.textEntry:getText()
    if not text or safeTrim(text) == "" then return end

    if self.isRecordingMic then
        self.isRecordingMic = false
        self:updateVoiceButtonStyle()
        LivingBridgeClient.cancelVoiceRecording()
    end

    self:processPlayerDialogue(text)
    self.textEntry:setText("")
end

function LivingDialogueUI:handleQuickPrompt(promptText)
    self:processPlayerDialogue(promptText)
end

-- Aplica a resposta recebida da IA (seja originada por texto ou por microfone)
function LivingDialogueUI:applyOnlineAIResponse(s, mode, resp, playerUtterance)
    local reply = resp.reply or "..."
    local meta = (LivingQuestState and LivingQuestState.getSurvivorRadioMeta and LivingQuestState.getSurvivorRadioMeta(s and s.id)) or self:getCurrentRadioMeta()
    local fTxt = meta.freqText or "102.2 MHz"
    local npcSender = (mode == "RADIO") and (s.fullname .. " [" .. fTxt .. "]") or s.fullname

    local preAct = resp.action or "NONE"
    local preLowerU = string.lower(playerUtterance or "")
    local wantsFollow = (preAct == "FOLLOW")
        or string.find(preLowerU, "me siga")
        or string.find(preLowerU, "vem comigo")
        or string.find(preLowerU, "venha comigo")
        or string.find(preLowerU, "me segue")
        or string.find(preLowerU, "me acompanhe")
        or string.find(preLowerU, "follow me")
        or string.find(preLowerU, "come with me")

    if self:isElenaQuest() and wantsFollow and LivingWorldNPC and LivingWorldNPC.canClementineFollowPlayer then
        local canFollow, distClem = LivingWorldNPC.canClementineFollowPlayer(getPlayer())
        if not canFollow then
            resp.action = "REFUSE"
            local lowReply = string.lower(reply or "")
            if not string.find(lowReply, "longe") and not string.find(lowReply, "perto") and not string.find(lowReply, "far") then
                local distStr = (distClem and distClem < 9000) and (" (" .. tostring(math.floor(distClem)) .. "m)") or ""
                reply = ("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim" .. distStr .. "! Chegue mais perto de mim primeiro para eu poder te seguir em seguran" .. string.char(231) .. "a!")
                resp.reply = reply
            end
        end
    end

    LivingSurvivorData.addMessage(s, npcSender, false, reply)

    if resp.learnedPlayerName and type(resp.learnedPlayerName) == "string" and string.len(resp.learnedPlayerName) > 0 then
        local qData = LivingQuestState.getData()
        if not qData.playerNameKnown or qData.playerName ~= resp.learnedPlayerName then
            LivingQuestState.setPlayerName(resp.learnedPlayerName)
            LivingSurvivorData.addMessage(
                s,
                ("Intera" .. string.char(231, 227) .. "o"),
                false,
                "[Clarice agora sabe seu nome: " .. resp.learnedPlayerName .. "]",
                true
            )
        end
    end

    if resp.language and (resp.language == "EN" or resp.language == "PT") then
        local qData = LivingQuestState.getData()
        qData.preferredLanguage = resp.language
    end

    local td = tonumber(resp.trustDelta) or 0
    local isAngryOffTopic = (resp.offTopic == true) or (resp.mood == "ANGRY") or (td <= -4)

    local prevTrust = (s.trust and tonumber(s.trust.playerLevel)) or 55
    if td ~= 0 then
        s.trust.playerLevel = math.max(0, math.min(100, prevTrust + td))
        LivingQuestState.syncSurvivorToSave(s)
    end

    if not self:isElenaQuest() and prevTrust < 60 and s.trust.playerLevel >= 60 then
        s.state = s.state or {}
        s.state.currentOrder = "Seguindo"
        LivingQuestState.syncSurvivorToSave(s)
        LivingQuestState.checkAct3Progression()
        if LivingRadioClient and LivingRadioClient.syncUnlockedPresetsToNearbyRadios then
            LivingRadioClient.syncUnlockedPresetsToNearbyRadios(getPlayer())
        end
        local recruitMsg = ("[Recrutamento Conclu" .. string.char(237) .. "do]: ") .. tostring(s.fullname) .. (" agora confia em voc" .. string.char(234) .. " (") .. tostring(s.trust.playerLevel) .. "%) e se juntou ao seu grupo!"
        if s.id == "survivor_kenny_01" then
            recruitMsg = recruitMsg .. (" [Novo Sinal no R" .. string.char(225) .. "dio 98.6 MHz]: Casal Daniel e Hannah desbloqueado na Cl" .. string.char(237) .. "nica de Riverside (6438, 5268)!")
        elseif s.id == "survivor_glenn_01" or s.id == "survivor_maggie_01" then
            recruitMsg = ("[Recrutamento do Casal]: Daniel e Hannah agora confiam em voc" .. string.char(234) .. " e entraram juntos para o seu grupo! [Novo Sinal no R" .. string.char(225) .. "dio 107.4 MHz]: Xerife Marcus Vance desbloqueado na Delegacia de West Point (11907, 6946)!")
        elseif s.id == "survivor_rick_01" then
            recruitMsg = recruitMsg .. (" [Ato III Completo]: Todos os sobreviventes de Living Survivors AI est" .. string.char(227) .. "o unidos com voc" .. string.char(234) .. " e a Clarice!")
        end
        LivingSurvivorData.addMessage(s, "Ato III", false, recruitMsg, true)
    end

    if td < 0 then
        local alertMsg = isAngryOffTopic
            and LivingFixText("[! " .. tostring(s.fullname) .. (" ficou irritado(a) com o assunto fora de hora! Confian" .. string.char(231) .. "a ") .. tostring(td) .. "% -> Atual: " .. tostring(s.trust.playerLevel) .. "%]")
            or LivingFixText(("[! Confian" .. string.char(231) .. "a de ") .. tostring(s.fullname) .. " caiu em " .. tostring(td) .. "% -> Atual: " .. tostring(s.trust.playerLevel) .. "%]")
        LivingSurvivorData.addMessage(s, "Sistema", false, alertMsg, true)
    end

    -- Atualiza psicologia humana viva (estresse, moral, discordancia e sentimentos recentes)
    if LivingPsychology and type(LivingPsychology.applyInteractionFeedback) == "function" and s and s.id then
        LivingPsychology.applyInteractionFeedback(s.id, resp.stressDelta, resp.moraleDelta, resp.disagreed == true or resp.action == "REFUSE", resp.feelingNote)
    end

    local act = resp.action or "NONE"
    local isRefusalOrDisagreement = (act == "REFUSE") or (resp.disagreed == true)
    if isRefusalOrDisagreement and LivingWorldNPC and type(LivingWorldNPC.findSurvivorChar) == "function" then
        local npcCh = LivingWorldNPC.findSurvivorChar(s.id)
        if npcCh and type(npcCh.isDead) == "function" and not npcCh:isDead() then
            LivingWorldNPC.playVisualAnimation(npcCh, "ALifeNoThanks", "no_thanks", 1000)
        end
    end

    local lowerU = string.lower(playerUtterance or "")
    -- NUNCA sobrescreve "REFUSE": se o NPC discordou/recusou por sentimentos humanos proprios, respeita a recusa!
    if (act == "NONE" or not act or act == "") and not isRefusalOrDisagreement then
        if (string.find(lowerU, "entra") or string.find(lowerU, "entre") or string.find(lowerU, "sobe") or string.find(lowerU, "get in") or string.find(lowerU, "hop in"))
            and (string.find(lowerU, "carro") or string.find(lowerU, "veiculo") or string.find(lowerU, ("ve" .. string.char(237) .. "culo")) or string.find(lowerU, "car") or string.find(lowerU, "truck") or string.find(lowerU, "van")) then
            act = "ENTER_VEHICLE"
        elseif (string.find(lowerU, "sai") or string.find(lowerU, "saia") or string.find(lowerU, "desce") or string.find(lowerU, "get out") or string.find(lowerU, "step out"))
            and (string.find(lowerU, "carro") or string.find(lowerU, "veiculo") or string.find(lowerU, ("ve" .. string.char(237) .. "culo")) or string.find(lowerU, "car") or string.find(lowerU, "truck") or string.find(lowerU, "van")) then
            act = "EXIT_VEHICLE"
        elseif string.find(lowerU, "me siga") or string.find(lowerU, "vem comigo") or string.find(lowerU, "venha comigo") or string.find(lowerU, "venha ate") or string.find(lowerU, ("venha at" .. string.char(233))) or string.find(lowerU, "vem ate") or string.find(lowerU, "vem aqui") or string.find(lowerU, "me segue") or string.find(lowerU, "me acompanhe") or string.find(lowerU, "follow me") or string.find(lowerU, "come with me") or string.find(lowerU, "come here") then
            act = "FOLLOW"
        elseif string.find(lowerU, "fique aqui") or string.find(lowerU, "fica aqui") or string.find(lowerU, "espera aqui") or string.find(lowerU, "espere aqui") or string.find(lowerU, "stay here") or string.find(lowerU, "wait here") then
            act = "WAIT"
        elseif string.find(lowerU, "ataca") or string.find(lowerU, "ataque") or string.find(lowerU, "luta") or string.find(lowerU, "defenda") or string.find(lowerU, "mata") or string.find(lowerU, "attack") or string.find(lowerU, "fight") then
            act = "ATTACK"
        elseif string.find(lowerU, "se esconda") or string.find(lowerU, "esconda") or string.find(lowerU, "fica escondid") or string.find(lowerU, "fique escondid") or string.find(lowerU, "se proteja") or string.find(lowerU, "hide") then
            act = "HIDE"
        elseif string.find(lowerU, "se abaixe") or string.find(lowerU, "abaixe") or string.find(lowerU, "abaixa") or string.find(lowerU, "agacha") or string.find(lowerU, "modo furtivo") or string.find(lowerU, "crouch") or string.find(lowerU, "sneak") then
            act = "CROUCH"
        elseif string.find(lowerU, "silencio") or string.find(lowerU, ("sil" .. string.char(234) .. "ncio")) or string.find(lowerU, "quieta") or string.find(lowerU, "quieto") or string.find(lowerU, "shh") or string.find(lowerU, "be quiet") or string.find(lowerU, "silence") then
            act = "SILENCE"
        elseif string.find(lowerU, "suprimento") or string.find(lowerU, "vasculhe") or string.find(lowerU, "vasculha") or string.find(lowerU, "procure comida") or string.find(lowerU, "scavenge") or string.find(lowerU, "loot") then
            act = "SCAVENGE"
        elseif string.find(lowerU, "curativo") or string.find(lowerU, "ferid") or string.find(lowerU, "sangrando") or string.find(lowerU, "heal") or string.find(lowerU, "first aid") then
            act = "HEAL"
        end
    end

    if self:isElenaQuest() and mode == "RADIO" then
        LivingQuestState.advanceAfterFirstContactReply()

        -- Verifica se o jogador acabou de contar pelo radio que os pais dela (Ed e Diana) estao mortos!
        if LivingQuestState.checkDidPlayerRevealParentsDeath(playerUtterance, resp) then
            local justMarked = LivingQuestState.markToldClemParentsDead()
            if justMarked then
                s.trust.playerLevel = math.min(100, (s.trust.playerLevel or 55) + 6)
                LivingQuestState.syncSurvivorToSave(s)
                LivingSurvivorData.addMessage(
                    s,
                    "Campanha",
                    false,
                    ("[Ato II Conclu" .. string.char(237) .. "do no R" .. string.char(225) .. "dio]: Voc" .. string.char(234) .. " contou a verdade para a Clarice sobre Guilherme (Gui) e Cristiane (Cris). Saia do Sagu" .. string.char(227) .. "o do Aeroporto de Louisville com vida e volte para proteg" .. string.char(234) .. "-la!"),
                    true
                )
            end
        end

        if not self.isMinimizedMode and LivingRadioClient and LivingRadioClient.emitRadioSpeech then
            if isAngryOffTopic then
                LivingRadioClient.emitRadioSpeech("[102.2 MHz] Clarice: " .. reply, 1.0, 0.42, 0.35)
            else
                LivingRadioClient.emitRadioSpeech("[102.2 MHz] Clarice: " .. reply, 0.55, 0.95, 0.65)
            end
        end
    end

    if not self:isElenaQuest() then
        local p = getPlayer()
        if s and s.id == "survivor_governor_01" then
            if not self.isMinimizedMode and LivingRadioClient and LivingRadioClient.emitRadioSpeech then
                LivingRadioClient.emitRadioSpeech("[88.4 MHz - HOSTIL] O Comandante: " .. reply, 1.0, 0.22, 0.22)
            end
            LivingQuestState.markGovernorContactAndCutRadio()
            self:playPttClickSound()
            LivingSurvivorData.addMessage(s, ("Sistema de R" .. string.char(225) .. "dio"), false, ("[Sinal encerrado - O Comandante desligou o r" .. string.char(225) .. "dio e n" .. string.char(227) .. "o vai mais responder hoje.]"), true)
            self:updateVoiceButtonStyle()
            if not self.isMinimizedMode then
                self:updateRadioSwitcherButtons()
                self:updateQuickButtonLabels()
            end
            self:refreshDialogueDisplay()
            return
        end
        local compLoc = LivingQuestState.COMPANION_LOCATIONS and LivingQuestState.COMPANION_LOCATIONS[s.id] or nil
        if not self.isMinimizedMode and mode == "RADIO" and LivingRadioClient and LivingRadioClient.emitRadioSpeech then
            local fTxt = (compLoc and compLoc.freqText) or ("R" .. string.char(225) .. "dio")
            LivingRadioClient.emitRadioSpeech("[" .. fTxt .. "] " .. tostring(s.fullname) .. ": " .. reply, 0.85, 0.92, 0.55)
        end

        local canOrder = ((s.trust and tonumber(s.trust.playerLevel)) or 25) >= 60
        if canOrder and LivingWorldNPC and LivingWorldNPC.setCompanionOrder then
            if act == "FOLLOW" then
                LivingWorldNPC.setCompanionOrder(s.id, "Seguindo")
            elseif act == "WAIT" or act == "STAY" then
                LivingWorldNPC.setCompanionOrder(s.id, "Aguardando")
            elseif act == "HIDE" then
                LivingWorldNPC.setCompanionOrder(s.id, "Escondida")
            elseif act == "CROUCH" or act == "SNEAK" then
                LivingWorldNPC.setCompanionOrder(s.id, "Furtivo")
            elseif act == "SILENCE" or act == "QUIET" then
                LivingWorldNPC.setCompanionOrder(s.id, "Silencio")
            elseif act == "ATTACK" or act == "DEFEND" then
                LivingWorldNPC.setCompanionOrder(s.id, "Combate")
            elseif (act == "HEAL" or act == "HELP") and p then
                LivingWorldNPC.performFirstAid(p)
            end
        end

        if not self.isMinimizedMode and mode ~= "RADIO" and LivingWorldNPC and LivingWorldNPC.sayCompanionOverhead then
            LivingWorldNPC.sayCompanionOverhead(s.id, tostring(s.fullname) .. ": " .. reply)
        end
    else
        local p = getPlayer()
        local clem = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena()

        if act == "ENTER_VEHICLE" then
            if LivingWorldNPC and LivingWorldNPC.enterVehicle then
                LivingWorldNPC.enterVehicle(p, clem)
            end
        elseif act == "EXIT_VEHICLE" then
            if LivingWorldNPC and LivingWorldNPC.exitVehicle then
                LivingWorldNPC.exitVehicle(p, clem)
            end
        elseif act == "FOLLOW" then
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Seguindo")
            end
        elseif act == "WAIT" or act == "STAY" then
            s.state.currentOrder = "Aguardando"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Aguardando")
            end
        elseif act == "ATTACK" or act == "DEFEND" then
            s.state.currentOrder = "Combate"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Combate")
            end
        elseif act == "HIDE" then
            s.state.currentOrder = "Escondida"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Escondida")
            end
        elseif act == "CROUCH" or act == "SNEAK" then
            s.state.currentOrder = "Furtivo"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Furtivo")
            end
        elseif act == "SILENCE" or act == "QUIET" then
            s.state.currentOrder = "Silencio"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Silencio")
            end
        elseif act == "SCAVENGE" or act == "LOOT" then
            if LivingWorldNPC and LivingWorldNPC.orderScavengeSupplies then
                LivingWorldNPC.orderScavengeSupplies(clem, p)
            end
        elseif act == "RECEIVE_SUPPLIES" then
            if self:isElenaQuest() then
                LivingQuestState.deliverSuppliesToElena(p, s, "FOOD_WATER")
            end
        elseif act == "REFUSE" then
            if clem and LivingWorldNPC and LivingWorldNPC.stopMove then
                LivingWorldNPC.stopMove(clem)
                if p and type(clem.faceThisObject) == "function" then
                    pcall(clem.faceThisObject, clem, p)
                end
                if LivingWorldNPC.playVisualAnimation then
                    LivingWorldNPC.playVisualAnimation(clem, "ALifeNoThanks", "no_thanks", 1100)
                end
            end
        elseif act == "HEAL" or act == "HELP" or act == "HEAL_PLAYER" then
            if clem and p and LivingWorldNPC and LivingWorldNPC.performFirstAid then
                LivingWorldNPC.performFirstAid(p)
            end
        elseif act == "PATROL" then
            s.state.currentOrder = "Patrulhar"
            if LivingWorldNPC and LivingWorldNPC.setOrder then
                LivingWorldNPC.setOrder("Patrulhar")
            end
        end

        if not self.isMinimizedMode and mode ~= "RADIO" and LivingWorldNPC and LivingWorldNPC.sayOverhead then
            LivingWorldNPC.sayOverhead(reply)
        end
    end

    self:updateVoiceButtonStyle()
    if not self.isMinimizedMode then
        self:updateRadioSwitcherButtons()
        self:updateQuickButtonLabels()
    end
    self:refreshDialogueDisplay()
end

function LivingDialogueUI:toggleVoiceRecording()
    if self.isAwaitingResponse then return end

    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local mode = self.commMode or "RADIO"
    local meta = self:getCurrentRadioMeta()
    local fTxt = meta.freqText or "102.2 MHz"

    if not self.isRecordingMic then
        if s and s.id == "survivor_governor_01" and not LivingQuestState.canGovernorContactToday() then
            self:playPttClickSound()
            LivingSurvivorData.addMessage(s, ("Sistema de R" .. string.char(225) .. "dio"), false, ("[88.4 MHz - Apenas est" .. string.char(225) .. "tica... O Comandante desligou o transmissor e n" .. string.char(227) .. "o est" .. string.char(225) .. " respondendo hoje.]"), true)
            self:refreshDialogueDisplay()
            return
        end
        LivingBridgeClient.stopVoicePlayback()
        if mode == "RADIO" then
            self:playPttClickSound()
            if self:isElenaQuest() then
                LivingQuestState.markRadioContactMade()
            end
        end
        self.isRecordingMic = true
        self.micStartMs = getTimestampMs and getTimestampMs() or (os.time() * 1000)
        self:updateVoiceButtonStyle()
        LivingBridgeClient.startVoiceRecording()
        self:refreshDialogueDisplay()
    else
        if mode == "RADIO" then
            self:playPttClickSound()
        end
        self.isRecordingMic = false
        self.isAwaitingResponse = true
        self.awaitingVoiceInput = true
        self:updateVoiceButtonStyle()
        self:refreshDialogueDisplay()

        LivingBridgeClient.stopAndSendVoiceRequest(s, mode,
            function(resp)
                self.isAwaitingResponse = false
                self.awaitingVoiceInput = false

                local transcript = safeTrim(resp.playerTranscript or "")
                if transcript == "" then
                    transcript = ("[Transmiss" .. string.char(227) .. "o de voz]")
                end
                local qData = LivingQuestState.getData()
                local nameTag = (qData and qData.playerNameKnown and qData.playerName and string.len(qData.playerName) > 0)
                    and (" (" .. qData.playerName .. ")")
                    or ""
                local playerLabel = (mode == "RADIO") and (("Voc" .. string.char(234)) .. nameTag .. " - Voz " .. fTxt) or (("Voc" .. string.char(234)) .. nameTag .. " - Voz")
                LivingSurvivorData.addMessage(s, playerLabel, true, transcript)

                self:applyOnlineAIResponse(s, mode, resp, transcript)
            end,
            function(reason)
                self.isAwaitingResponse = false
                self.awaitingVoiceInput = false
                local errMsg = ("[Servidor de Voz Offline] Inicie o servidor bridge-server (Node.js) para usar o microfone e ouvir as vozes dos sobreviventes no r" .. string.char(225) .. "dio.")
                LivingSurvivorData.addMessage(s, ("Sistema de R" .. string.char(225) .. "dio"), false, errMsg, true)
                self:refreshDialogueDisplay()
            end
        )
    end
end

function LivingDialogueUI:processPlayerDialogue(playerText)
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local mode = self.commMode or "RADIO"
    local meta = self:getCurrentRadioMeta()
    local fTxt = meta.freqText or "102.2 MHz"

    if self:isElenaQuest() and mode ~= "RADIO" and LivingQuestState.playerCanDeliverParentsLetter(getPlayer()) then
        local lowP = string.lower(playerText or "")
        if string.find(lowP, "carta", 1, true) or string.find(lowP, "bilhete", 1, true) or string.find(lowP, "leia", 1, true) then
            LivingQuestState.deliverParentsLetterToClem(getPlayer(), s)
            return
        end
    end

    if self:isElenaQuest() and mode == "RADIO" then
        LivingQuestState.markRadioContactMade()
    end

    local qData = LivingQuestState.getData()
    local nameTag = (qData and qData.playerNameKnown and qData.playerName and string.len(qData.playerName) > 0)
        and (" (" .. qData.playerName .. ")")
        or ""
    local playerLabel = (mode == "RADIO") and (("Voc" .. string.char(234)) .. nameTag .. " - " .. fTxt) or (("Voc" .. string.char(234)) .. nameTag)
    LivingSurvivorData.addMessage(s, playerLabel, true, playerText)

    -- REGRA DO VILAO (O GOVERNADOR - 88.4 MHz):
    -- 1) Se ja falou hoje (dentro de 24h no jogo), ele NAO responde - apenas estatica!
    -- 2) Se disponivel hoje (Opcao B - Hibrido): 50% corte seco imediato ("Cale a boca, idiota" / "Nao quero falar agora") + voz grave,
    --    ou 50% 1 resposta curta hostil da IA, e nos dois casos DESLIGA O RADIO na cara do jogador por 24h!
    if s and s.id == "survivor_governor_01" then
        if not LivingQuestState.canGovernorContactToday() then
            LivingSurvivorData.addMessage(s, ("Sistema de R" .. string.char(225) .. "dio"), false, ("[88.4 MHz - Apenas est" .. string.char(225) .. "tica... O Comandante desligou o transmissor e n" .. string.char(227) .. "o est" .. string.char(225) .. " respondendo hoje.]"), true)
            self:refreshDialogueDisplay()
            return
        end

        local roll = (type(ZombRand) == "function" and ZombRand(100)) or 25
        if roll < 50 then
            local brushOff = LivingFixText(LivingQuestState.getRandomGovernorBrushOff())
            LivingQuestState.markGovernorContactAndCutRadio()
            LivingSurvivorData.addMessage(s, "O Comandante [88.4 MHz]", false, brushOff)
            LivingSurvivorData.addMessage(s, ("Sistema de R" .. string.char(225) .. "dio"), false, ("[Sinal encerrado - O Comandante desligou o r" .. string.char(225) .. "dio e parou de responder.]"), true)
            self:playPttClickSound()
            if LivingRadioClient and LivingRadioClient.emitRadioSpeech then
                LivingRadioClient.emitRadioSpeech("[88.4 MHz - HOSTIL] O Comandante: " .. brushOff, 1.0, 0.22, 0.22)
            end
            if LivingBridgeClient and LivingBridgeClient.sendProactiveVoice then
                LivingBridgeClient.sendProactiveVoice(brushOff, "ANGRY", "RADIO", s)
            end
            self:refreshDialogueDisplay()
            return
        end
    end

    self.isAwaitingResponse = true
    self.awaitingVoiceInput = false
    self:refreshDialogueDisplay()

    LivingBridgeClient.sendDialogueRequest(s, playerText, mode,
        function(resp)
            self.isAwaitingResponse = false
            self:applyOnlineAIResponse(s, mode, resp, playerText)
        end,
        function(reason)
            self.isAwaitingResponse = false
            local reply = self:generateSimulatedResponse(playerText, s, mode)
            local npcSender = (mode == "RADIO") and (s.fullname .. " [" .. fTxt .. "]") or s.fullname
            LivingSurvivorData.addMessage(s, npcSender, false, reply)

            if self:isElenaQuest() and mode == "RADIO" then
                LivingQuestState.advanceAfterFirstContactReply()
                if LivingQuestState.checkDidPlayerRevealParentsDeath(playerText, nil) then
                    LivingQuestState.markToldClemParentsDead()
                end
                if LivingRadioClient and LivingRadioClient.emitRadioSpeech then
                    LivingRadioClient.emitRadioSpeech("[102.2 MHz] Clarice: " .. reply, 0.55, 0.95, 0.65)
                end
            elseif mode == "RADIO" and LivingRadioClient and LivingRadioClient.emitRadioSpeech then
                LivingRadioClient.emitRadioSpeech("[" .. fTxt .. "] " .. tostring(s.fullname) .. ": " .. reply, 0.85, 0.92, 0.55)
            elseif LivingWorldNPC and LivingWorldNPC.sayOverhead then
                LivingWorldNPC.sayOverhead(reply)
            end

            self:updateRadioSwitcherButtons()
            self:updateQuickButtonLabels()
            self:refreshDialogueDisplay()
        end
    )
end

-- Simulador Offline fiel a Lore da Clementine (12 anos, Irvington -> Louisville)
function LivingDialogueUI:generateSimulatedResponse(msg, s, mode)
    local lower = string.lower(msg or "")
    local p = getPlayer()

    if not self:isElenaQuest() and s then
        if s.id == "survivor_governor_01" then
            LivingQuestState.markGovernorContactAndCutRadio()
            return LivingFixText(LivingQuestState.getRandomGovernorBrushOff())
        end
        local prevTrust = (s.trust and tonumber(s.trust.playerLevel)) or 25
        local gain = (string.find(lower, "clementine") or string.find(lower, "clem") or string.find(lower, "famil") or string.find(lower, "proteg") or string.find(lower, "ajuda") or string.find(lower, "grupo")) and 18 or 12
        s.trust.playerLevel = math.min(100, prevTrust + gain)
        LivingQuestState.syncSurvivorToSave(s)
        local nowTrust = s.trust.playerLevel
        if prevTrust < 60 and nowTrust >= 60 then
            LivingWorldNPC.setCompanionOrder(s.id, "Seguindo")
        end

        if s.id == "survivor_kenny_01" then
            if nowTrust >= 60 then
                return LivingFixText(("Voc" .. string.char(234) .. " cuidou da pequena Clarice como se fosse sua filha... Isso me lembra o meu filho. T" .. string.char(244) .. " fechado com voc" .. string.char(234) .. ", parceiro! E escuta: ouvi na 98.6 MHz o casal Daniel e Hannah pedindo ajuda na Cl" .. string.char(237) .. "nica de Riverside!"))
            end
            return LivingFixText(("Aqui " .. string.char(233) .. " o Frank na Delegacia de Rosewood. Ainda preciso ter certeza de que posso confiar em voc" .. string.char(234) .. " (") .. tostring(nowTrust) .. ("%/60%). Me conta: quem voc" .. string.char(234) .. " est" .. string.char(225) .. " protegendo neste fim de mundo?"))
        elseif s.id == "survivor_glenn_01" then
            if nowTrust >= 60 then
                return LivingFixText(("Se a Clarice e o Frank confiam em voc" .. string.char(234) .. ", ent" .. string.char(227) .. "o a Hannah e eu tamb" .. string.char(233) .. "m confiamos! Estamos no seu grupo agora! E ouvimos o xerife Marcus Vance na 107.4 MHz l" .. string.char(225) .. " na Delegacia de West Point!"))
            end
            return LivingFixText(("Eu sou o Daniel e estou protegendo a Hannah aqui na Cl" .. string.char(237) .. "nica de Riverside. Prove pra gente que seu grupo " .. string.char(233) .. " seguro (") .. tostring(nowTrust) .. ("%/60%) e n" .. string.char(243) .. "s iremos com voc" .. string.char(234) .. "!"))
        elseif s.id == "survivor_maggie_01" then
            if nowTrust >= 60 then
                return LivingFixText(("Voc" .. string.char(234) .. " tem honra e protege a pequena Clarice. O Daniel e eu vamos com voc" .. string.char(234) .. " - serei a m" .. string.char(233) .. "dica do seu grupo! Procure tamb" .. string.char(233) .. "m o xerife Marcus Vance na 107.4 MHz em West Point!"))
            end
            return LivingFixText(("Sou a Hannah. O Daniel e eu j" .. string.char(225) .. " vimos gente ruim demais na estrada (") .. tostring(nowTrust) .. ("%/60%). Me conven" .. string.char(231) .. "a de que podemos confiar a nossa vida a voc" .. string.char(234) .. "!"))
        elseif s.id == "survivor_rick_01" then
            if nowTrust >= 60 then
                return LivingFixText(("Voc" .. string.char(234) .. " protegeu a Clarice e uniu pessoas boas ao seu redor. Meu rev" .. string.char(243) .. "lver e minha vida est" .. string.char(227) .. "o com o seu grupo agora, irm" .. string.char(227) .. "o. Vamos sobreviver juntos!"))
            end
            return LivingFixText("Sou Marcus Vance na Delegacia de West Point (" .. tostring(nowTrust) .. ("%/60%). Me responda com sinceridade: quantos infectados voc" .. string.char(234) .. " matou, quantas pessoas matou e por qu" .. string.char(234) .. "?"))
        end
    end

    if self:isElenaQuest() and mode == "RADIO" then
        local qData = LivingQuestState.getData()
        local stage = qData.stage
        local prep = LivingQuestState.scanPlayerPreparation(p)

        if stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
            if LivingQuestState.checkDidPlayerRevealParentsDeath(msg, nil) then
                return ("*solu" .. string.char(231) .. "o desesperado*... N-N" .. string.char(195) .. "O!! Por favor, me diz que " .. string.char(233) .. " mentira!! Meu pai e minha m" .. string.char(227) .. "e n" .. string.char(227) .. "o podem estar mortos a" .. string.char(237) .. " no sagu" .. string.char(227) .. "o do aeroporto!! *chorando muito, sem conseguir respirar*... Primeiro a minha bab" .. string.char(225) .. " morreu na casa, e agora o papai e a mam" .. string.char(227) .. "e... Eles prometeram que voltavam pra mim! *solu" .. string.char(231) .. "ando* Por favor... sai desse aeroporto vivo e volta pra mim, voc" .. string.char(234) .. " " .. string.char(233) .. " a " .. string.char(250) .. "nica fam" .. string.char(237) .. "lia que me restou no mundo!")
            end
            return ("Al" .. string.char(244) .. "?! Voc" .. string.char(234) .. " entrou no Sagu" .. string.char(227) .. "o do Aeroporto Internacional de Louisville?! Por favor, me diz que voc" .. string.char(234) .. " achou meu pai e minha m" .. string.char(227) .. "e vivos! O que aconteceu a" .. string.char(237) .. "?!")
        elseif stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO then
            return ("*solu" .. string.char(231) .. "ando baixinho no r" .. string.char(225) .. "dio*... Ainda est" .. string.char(225) .. " doendo tanto lembrar do papai e da mam" .. string.char(227) .. "e... Mas vou ficar quietinha aqui escondida como voc" .. string.char(234) .. " pediu. Por favor, volta logo pra mim!")
        elseif stage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
            return ("Estou ouvindo pelo walkie-talkie! Toma muito cuidado com os monstros no Aeroporto de Louisville! A " .. string.char(250) .. "ltima vez que falei com meus pais eles tinham acabado de pousar e estavam no sagu" .. string.char(227) .. "o principal do aeroporto!")
        elseif stage == LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND or stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED then
            if string.find(lower, "me siga") or string.find(lower, "vem") or string.find(lower, "seguir") then
                local okFollow = LivingWorldNPC.setOrder("Seguindo")
                if not okFollow then
                    return LivingFixText(("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Chegue mais perto de mim primeiro para eu poder te seguir em seguran" .. string.char(231) .. "a!"))
                end
                return LivingFixText(("T" .. string.char(225) .. " bom! J" .. string.char(225) .. " estou indo andando bem pertinho atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!"))
            elseif string.find(lower, "escond") then
                LivingWorldNPC.setOrder("Escondida")
                return LivingFixText("Vou ficar bem escondida e quietinha aqui com o walkie-talkie na 102.2 MHz!")
            elseif string.find(lower, "fica") or string.find(lower, "espera") then
                LivingWorldNPC.setOrder("Aguardando")
                return LivingFixText(("Combinado! Vou esperar voc" .. string.char(234) .. " aqui mesmo sem sair do lugar."))
            end
            return LivingFixText(("Estou na escuta na 102.2 MHz! J" .. string.char(225) .. " estamos juntos e seguros agora, pode contar comigo pro que precisar! C" .. string.char(226) .. "mbio!"))
        end

        if string.find(lower, "me siga") or string.find(lower, "vem comigo") or string.find(lower, "seguir") then
            LivingWorldNPC.setOrder("Seguindo")
            return LivingFixText(("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Vem at" .. string.char(233) .. " aqui perto de mim primeiro para eu poder te seguir!"))
        elseif string.find(lower, "onde") or string.find(lower, "casa") or string.find(lower, "irvington") or string.find(lower, "local") or string.find(lower, "referencia") or string.find(lower, ("refer" .. string.char(234) .. "ncia")) then
            return LivingFixText(("Eu tenho 12 anos e moro no sub" .. string.char(250) .. "rbio sul de Irvington, na " .. string.char(250) .. "ltima casa da rua arborizada perto da minha casa na " .. string.char(225) .. "rvore no quintal (1978, 14382)! Eu fiquei com a minha bab" .. string.char(225) .. " quando meus pais estavam voltando de viagem de Louisville, mas a bab" .. string.char(225) .. " morreu e eu fiquei sozinha trancada dentro da casa!"))
        elseif string.find(lower, "pai") or string.find(lower, "mae") or string.find(lower, ("m" .. string.char(227) .. "e")) or string.find(lower, "baba") or string.find(lower, ("bab" .. string.char(225))) then
            return LivingFixText(("Meus pais estavam voltando de viagem pelo Sagu" .. string.char(227) .. "o do Aeroporto de Louisville e eu fiquei em casa com a minha bab" .. string.char(225) .. "... mas a bab" .. string.char(225) .. " morreu quando os monstros atacaram e eu me tranquei sozinha aqui dentro! Por favor, vem me tirar de Irvington!"))
        elseif string.find(lower, "monstro") or string.find(lower, "zumbi") or string.find(lower, "perto") then
            return LivingFixText("Tem monstros rondando o quintal e batendo na cerca! Eu tenho 12 anos e estou segurando o walkie-talkie com muito medo... Vem logo!")
        else
            return LivingFixText(("Estou segurando o walkie-talkie que meu pai me deu na 102.2 MHz! Tenho 12 anos, minha bab" .. string.char(225) .. " morreu e fiquei sozinha na minha casa em Irvington, vem me buscar por favor! C" .. string.char(226) .. "mbio!"))
        end
    end

    if string.find(lower, "armario") or string.find(lower, ("arm" .. string.char(225) .. "rio")) or string.find(lower, "livro") or string.find(lower, "vhs") or string.find(lower, "pai") or string.find(lower, "militar") or string.find(lower, "exercito") or string.find(lower, ("ex" .. string.char(233) .. "rcito")) or string.find(lower, "combatente") or string.find(lower, "baba") or string.find(lower, ("bab" .. string.char(225))) then
        return LivingFixText(("Eu fiquei com a minha bab" .. string.char(225) .. " quando meus pais estavam voltando de viagem pelo Aeroporto de Louisville, mas a bab" .. string.char(225) .. " morreu e eu fiquei sozinha dentro da casa... Meu pai " .. string.char(233) .. " ex-combatente do Ex" .. string.char(233) .. "rcito, tem livros no arm" .. string.char(225) .. "rio e fitas VHS que v" .. string.char(227) .. "o te ajudar! Voc" .. string.char(234) .. " promete procurar meus pais no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville?"))
    elseif string.find(lower, "barric") or string.find(lower, "porta") or string.find(lower, "janela") or string.find(lower, "segur") or string.find(lower, "casa") then
        local safeHouse = LivingQuestState.scanClemSafeHouse(p, nil)
        if safeHouse and safeHouse.isSafeHouseReady then
            return LivingFixText(("A casa est" .. string.char(225) .. " bem segura agora! Voc" .. string.char(234) .. " barricou as janelas e deixou " .. string.char(225) .. "gua e comida no arm" .. string.char(225) .. "rio pra mim. Me sinto protegida aqui dentro enquanto voc" .. string.char(234) .. " vai!"))
        else
            return LivingFixText(("Ainda estou com medo dos monstros invadirem... Por favor, barrica bem as janelas e portas com t" .. string.char(225) .. "buas e deixa bastante comida e garrafas de " .. string.char(225) .. "gua nos arm" .. string.char(225) .. "rios antes de partir!"))
        end
    elseif string.find(lower, "agua") or string.find(lower, (string.char(225) .. "gua")) or string.find(lower, "comida") then
        return LivingFixText("Muito obrigada! Eu estava com tanta fome e sede... Agora me sinto bem mais forte!")
    elseif string.find(lower, "curativo") or string.find(lower, "machuc") or string.find(lower, "ferid") then
        if p and LivingWorldNPC and LivingWorldNPC.performFirstAid then
            LivingWorldNPC.performFirstAid(p)
        end
        return LivingFixText(("Deixa eu te ajudar! Minha m" .. string.char(227) .. "e me ensinou a enrolar atadura direitinho. Eu n" .. string.char(227) .. "o posso perder voc" .. string.char(234) .. "!"))
    elseif string.find(lower, "escond") or string.find(lower, "radio") or string.find(lower, ("r" .. string.char(225) .. "dio")) or string.find(lower, "fica") then
        LivingWorldNPC.setOrder("Escondida")
        return LivingFixText(("T" .. string.char(225) .. " bom! Vou ficar bem quietinha e segura aqui dentro da casa com meu walkie-talkie ligado na 102.2 MHz!"))
    elseif string.find(lower, "vem") or string.find(lower, "seguir") or string.find(lower, "junto") or string.find(lower, "me siga") then
        local okFollow = LivingWorldNPC.setOrder("Seguindo")
        if not okFollow then
            return LivingFixText(("Eu n" .. string.char(227) .. "o consigo ir at" .. string.char(233) .. " a" .. string.char(237) .. " sozinha, voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Chegue mais perto de mim primeiro para eu poder te seguir!"))
        end
        return LivingFixText(("Estou indo andando bem pertinho atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!"))
    end

    return LivingFixText(("Estou aqui com voc" .. string.char(234) .. "! Lembra de treinar com os livros e fitas do papai no arm" .. string.char(225) .. "rio e deixar a casa bem barricada, t" .. string.char(225) .. " bom?"))
end

function LivingDialogueUI:close()
    if self.isRecordingMic then
        self.isRecordingMic = false
        LivingBridgeClient.cancelVoiceRecording()
    end
    if self.textEntry and self.textEntry:isFocused() then
        self.textEntry:unfocus()
    end
    self:setVisible(false)
    self:removeFromUIManager()
    LivingDialogueUI.instance = nil
end

function LivingDialogueUI.openDialogue(survivor, forcedMode)
    local p = getPlayer()
    local targetSurvivor = survivor or LivingSurvivorData.getOrCreateMock()
    local mode = forcedMode

    if not mode then
        if LivingQuestState.isMainCampaignSurvivor(targetSurvivor) then
            local clem3D = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena()
            local status = LivingRadioClient.getCommunicationStatus(p, clem3D)
            if not status.canTalk then
                LivingPlayerSay(p, status.reason)
                return nil
            end
            mode = status.mode
        else
            mode = "FACE_TO_FACE"
        end
    end

    if LivingQuestState.isMainCampaignSurvivor(targetSurvivor) and mode == "RADIO" then
        LivingQuestState.markRadioContactMade()
        LivingQuestState.applyUrgencyToSurvivor(targetSurvivor)
    end

    if LivingDialogueUI.instance then
        LivingDialogueUI.instance:close()
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local winW = 620
    local winH = 574
    local winX = math.max(50, math.floor((sw - winW) / 2))
    local winY = math.max(30, math.floor((sh - winH) / 2))

    local ui = LivingDialogueUI:new(winX, winY, winW, winH)
    ui.survivor = targetSurvivor
    ui.commMode = mode
    ui:initialise()
    ui:addToUIManager()
    LivingDialogueUI.instance = ui
    return ui
end

function LivingDialogueUI.openRadioDialogue()
    local s = LivingSurvivorData.getOrCreateMock()
    return LivingDialogueUI.openDialogue(s, "RADIO")
end

function LivingDialogueUI.toggleDialogue()
    if LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:close()
    else
        LivingDialogueUI.openDialogue()
    end
end

-- =========================================================================
-- PAINEL TATICO "FALAR COM TODOS" (ORDENS EM GRUPO P/ NPCS PROXIMOS <= 18m)
-- =========================================================================

LivingSquadCommandUI = ISCollapsableWindow:derive("LivingSquadCommandUI")
LivingSquadCommandUI.instance = nil

function LivingDialogueUI:applyLanguageLabels()
    if not LivingI18n or not LivingI18n.t then return end
    local t = LivingI18n.t
    if self.groupBtn then self.groupBtn:setTitle(t("btn_talk_all")) end
    if self.invBtn then self.invBtn:setTitle(t("btn_backpack")) end
    if self.mapBtn then self.mapBtn:setTitle(t("btn_map")) end
    if self.langBtn then self.langBtn:setTitle(t("lang_btn")) end
    if self.minimizeBtn then self.minimizeBtn:setTitle(t("btn_minimize")) end
    if self.miniGroupBtn then self.miniGroupBtn:setTitle(t("btn_all_mini")) end
    if self.miniInvBtn then self.miniInvBtn:setTitle(t("btn_backpack")) end
    if self.miniMaximizeBtn then self.miniMaximizeBtn:setTitle(t("btn_maximize")) end
    if self.btnCycleRadio then self.btnCycleRadio:setTitle(t("btn_cycle_radio")) end
    if self.sendBtn then
        self.sendBtn:setTitle((self.commMode == "RADIO") and t("btn_transmit") or t("btn_send"))
    end
    if self.muteVoiceBtn then
        self.muteVoiceBtn:setTitle(LivingBridgeClient.voiceEnabled and t("btn_voice_on") or t("btn_voice_off"))
    end
    if self.voiceBtn and not self.isRecordingMic then
        self.voiceBtn:setTitle(t("btn_talk_mic"))
    end
end

function LivingSquadCommandUI:new(x, y, width, height)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = (LivingI18n and LivingI18n.t) and LivingI18n.t("squad_title") or LivingFixText("Falar com Todos")
    o.resizable = false
    o.moveWithMouse = true
    o.backgroundColor = {r=0.07, g=0.08, b=0.10, a=0.96}
    o.borderColor = {r=0.92, g=0.58, b=0.22, a=1.0}
    o.lastFeedback = ""
    return o
end

function LivingSquadCommandUI:createChildren()
    ISCollapsableWindow.createChildren(self)

    local function t(k, a1) return (LivingI18n and LivingI18n.t) and LivingI18n.t(k, a1) or k end
    local titleH = self:titleBarHeight()
    local pad = 12
    local curY = titleH + 60 -- Espaco para o cabecalho ao vivo dos NPCs proximos
    local innerW = self.width - (pad * 2)

    local commands = {
        { key = "Seguindo",    label = t("cmd_follow"),    bg = {0.14, 0.40, 0.24}, bd = {0.42, 0.90, 0.56} },
        { key = "Aguardando",  label = t("cmd_stay"),      bg = {0.18, 0.28, 0.42}, bd = {0.45, 0.72, 0.96} },
        { key = "Combate",     label = t("cmd_attack"),    bg = {0.56, 0.14, 0.14}, bd = {1.00, 0.42, 0.42} },
        { key = "Recuar",      label = t("cmd_retreat"),   bg = {0.58, 0.30, 0.08}, bd = {1.00, 0.68, 0.28} },
        { key = "Silencio",    label = t("cmd_silence"),   bg = {0.22, 0.22, 0.34}, bd = {0.58, 0.58, 0.86} },
        { key = "Furtivo",     label = t("cmd_stealth"),   bg = {0.16, 0.26, 0.30}, bd = {0.42, 0.76, 0.84} },
        { key = "Escondida",   label = t("cmd_hide"),      bg = {0.26, 0.20, 0.32}, bd = {0.68, 0.52, 0.88} },
        { key = "Vasculhar",   label = t("cmd_scavenge"),  bg = {0.24, 0.34, 0.14}, bd = {0.62, 0.86, 0.38} },
        { key = "EntrarCarro", label = t("cmd_enter_car"), bg = {0.14, 0.32, 0.36}, bd = {0.40, 0.82, 0.90} },
        { key = "SairCarro",   label = t("cmd_exit_car"),  bg = {0.34, 0.24, 0.14}, bd = {0.86, 0.64, 0.38} },
        { key = "Curar",       label = t("cmd_heal"),      bg = {0.42, 0.14, 0.26}, bd = {0.95, 0.45, 0.68} },
        { key = "Status",      label = t("cmd_status"),    bg = {0.20, 0.22, 0.26}, bd = {0.55, 0.62, 0.70} }
    }

    local cols = 3
    local gapX = 8
    local gapY = 8
    local btnW = math.floor((innerW - (gapX * (cols - 1))) / cols)
    local btnH = 28

    for idx, cmd in ipairs(commands) do
        local col = (idx - 1) % cols
        local row = math.floor((idx - 1) / cols)
        local bx = pad + col * (btnW + gapX)
        local by = curY + row * (btnH + gapY)

        local btn = ISButton:new(bx, by, btnW, btnH, LivingFixText(cmd.label), self, function(panel)
            local res = LivingWorldNPC.issueGroupOrder(cmd.key, getPlayer())
            if res and res.count > 0 then
                panel.lastFeedback = LivingFixText("Ordem '" .. cmd.label .. "' enviada para: " .. table.concat(res.names, ", "))
            else
                panel.lastFeedback = LivingFixText(("Nenhum NPC pr" .. string.char(243) .. "ximo (chegue a at" .. string.char(233) .. " 18m)!"))
            end
        end)
        btn:initialise()
        btn:instantiate()
        btn.font = UIFont.Small
        btn.backgroundColor = {r=cmd.bg[1], g=cmd.bg[2], b=cmd.bg[3], a=0.95}
        btn.backgroundColorMouseOver = {
            r=math.min(1.0, cmd.bg[1] + 0.14),
            g=math.min(1.0, cmd.bg[2] + 0.14),
            b=math.min(1.0, cmd.bg[3] + 0.14),
            a=1.0
        }
        btn.borderColor = {r=cmd.bd[1], g=cmd.bd[2], b=cmd.bd[3], a=1.0}
        self:addChild(btn)
    end

    local inputY = curY + (4 * (btnH + gapY)) + 6
    local sendW = 122
    local entryW = innerW - sendW - 6

    self.groupEntry = ISTextEntryBox:new("", pad, inputY, entryW, 28)
    self.groupEntry.font = UIFont.Small
    self.groupEntry:initialise()
    self.groupEntry:instantiate()
    self.groupEntry.backgroundColor = {r=0.03, g=0.04, b=0.06, a=0.96}
    self.groupEntry.borderColor = {r=0.45, g=0.50, b=0.58, a=1.0}
    self.groupEntry:setMultipleLine(false)
    self.groupEntry.onCommandEntered = function()
        self:onSubmitGroupSpeech()
    end
    self:addChild(self.groupEntry)

    self.groupSendBtn = ISButton:new(pad + entryW + 6, inputY, sendW, 28, LivingFixText("Falar p/ Todos"), self, function(panel)
        panel:onSubmitGroupSpeech()
    end)
    self.groupSendBtn:initialise()
    self.groupSendBtn:instantiate()
    self.groupSendBtn.font = UIFont.Small
    self.groupSendBtn.backgroundColor = {r=0.56, g=0.28, b=0.08, a=1.0}
    self.groupSendBtn.backgroundColorMouseOver = {r=0.74, g=0.38, b=0.12, a=1.0}
    self.groupSendBtn.borderColor = {r=1.0, g=0.68, b=0.28, a=1.0}
    self:addChild(self.groupSendBtn)
end

function LivingSquadCommandUI:onSubmitGroupSpeech()
    if not self.groupEntry then return end
    local txt = self.groupEntry:getText() or ""
    txt = string.gsub(txt, "^%s*(.-)%s*$", "%1")
    if txt == "" then return end
    self.groupEntry:setText("")
    local res = LivingWorldNPC.speakToNearbyGroup(txt, getPlayer())
    if res and res.count > 0 then
        self.lastFeedback = LivingFixText("Enviado para (" .. tostring(res.count) .. "): " .. table.concat(res.names, ", "))
    else
        self.lastFeedback = LivingFixText(("Nenhum NPC pr" .. string.char(243) .. "ximo (chegue a at" .. string.char(233) .. " 18m)!"))
    end
end

function LivingSquadCommandUI:prerender()
    ISCollapsableWindow.prerender(self)
    local titleH = self:titleBarHeight()
    local pad = 12
    local boxY = titleH + 6
    local boxW = self.width - (pad * 2)
    local boxH = 48

    self:drawRect(pad, boxY, boxW, boxH, 0.88, 0.11, 0.12, 0.15)
    self:drawRectBorder(pad, boxY, boxW, boxH, 0.95, 0.88, 0.56, 0.22)

    local nearby = LivingWorldNPC and LivingWorldNPC.getNearbyGroupSurvivors and LivingWorldNPC.getNearbyGroupSurvivors(getPlayer()) or {}
    if #nearby > 0 then
        local labels = {}
        for _, entry in ipairs(nearby) do
            table.insert(labels, entry.name .. " (" .. string.format("%.1f", entry.dist) .. "m)")
        end
        local headerTxt = LivingFixText(("Ouvindo agora (" .. tostring(#nearby) .. " pr" .. string.char(243) .. "ximo(s)):"))
        self:drawText(headerTxt, pad + 8, boxY + 5, 0.45, 0.95, 0.58, 1.0, UIFont.Small)
        local listTxt = table.concat(labels, ", ")
        if string.len(listTxt) > 68 then listTxt = string.sub(listTxt, 1, 65) .. "..." end
        self:drawText(LivingFixText(listTxt), pad + 8, boxY + 24, 0.92, 0.94, 0.98, 1.0, UIFont.Small)
    else
        self:drawText(LivingFixText(("Nenhum sobrevivente do grupo est" .. string.char(225) .. " pr" .. string.char(243) .. "ximo agora!")), pad + 8, boxY + 6, 1.0, 0.42, 0.42, 1.0, UIFont.Small)
        self:drawText(LivingFixText(("Aproxime-se a at" .. string.char(233) .. " 18 metros dos seus companheiros para dar ordens em grupo.")), pad + 8, boxY + 24, 0.78, 0.80, 0.84, 0.95, UIFont.Small)
    end

    if self.lastFeedback and self.lastFeedback ~= "" then
        local fb = self.lastFeedback
        if string.len(fb) > 70 then fb = string.sub(fb, 1, 67) .. "..." end
        self:drawTextCentre(fb, self.width / 2, self.height - 20, 0.96, 0.82, 0.42, 1.0, UIFont.Small)
    else
        self:drawTextCentre(LivingFixText(("Digite uma ordem livre abaixo ou clique em um comando t" .. string.char(225) .. "tico acima.")), self.width / 2, self.height - 20, 0.58, 0.62, 0.68, 0.90, UIFont.Small)
    end
end

function LivingSquadCommandUI:close()
    if self.groupEntry and self.groupEntry:isFocused() then
        self.groupEntry:unfocus()
    end
    self:setVisible(false)
    self:removeFromUIManager()
    LivingSquadCommandUI.instance = nil
end

function LivingSquadCommandUI.open()
    if LivingSquadCommandUI.instance and LivingSquadCommandUI.instance:getIsVisible() then
        LivingSquadCommandUI.instance:bringToTop()
        return LivingSquadCommandUI.instance
    end
    if LivingSquadCommandUI.instance then
        LivingSquadCommandUI.instance:close()
    end
    local sw = getCore() and getCore():getScreenWidth() or 1280
    local sh = getCore() and getCore():getScreenHeight() or 720
    local winW = 492
    local winH = 296
    local winX = math.max(30, math.floor((sw - winW) / 2))
    local winY = math.max(30, math.floor((sh - winH) / 2))

    local ui = LivingSquadCommandUI:new(winX, winY, winW, winH)
    ui:initialise()
    ui:addToUIManager()
    LivingSquadCommandUI.instance = ui
    return ui
end

function LivingSquadCommandUI.toggle()
    if LivingSquadCommandUI.instance and LivingSquadCommandUI.instance:getIsVisible() then
        LivingSquadCommandUI.instance:close()
    else
        LivingSquadCommandUI.open()
    end
end

-- =========================================================================
-- SELETOR DE IDIOMA EM JOGO (PT-BR / ENGLISH / ESPANOL)
-- =========================================================================

LivingLanguageUI = ISCollapsableWindow:derive("LivingLanguageUI")
LivingLanguageUI.instance = nil

function LivingLanguageUI:new(x, y, width, height)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = (LivingI18n and LivingI18n.t) and LivingI18n.t("lang_title") or "Language / Idioma"
    o.resizable = false
    o.moveWithMouse = true
    o.backgroundColor = {r=0.07, g=0.08, b=0.11, a=0.96}
    o.borderColor = {r=0.68, g=0.54, b=0.98, a=1.0}
    return o
end

function LivingLanguageUI:createChildren()
    ISCollapsableWindow.createChildren(self)
    local titleH = self:titleBarHeight()
    local pad = 14
    local innerW = self.width - (pad * 2)
    local curLang = (LivingI18n and LivingI18n.getLang and LivingI18n.getLang()) or "PT"

    local langs = {
        { code = "PT", label = LivingFixText(("Portugu" .. string.char(234) .. "s (Brasil)  [PT-BR]")) },
        { code = "EN", label = "English  [EN]" },
        { code = "ES", label = LivingFixText(("Espa" .. string.char(241) .. "ol  [ES]")) }
    }

    for i, item in ipairs(langs) do
        local by = titleH + 12 + ((i - 1) * 40)
        local isSel = (curLang == item.code)
        local titleStr = isSel and ("> " .. item.label .. " <") or item.label
        local btn = ISButton:new(pad, by, innerW, 32, titleStr, self, function(win)
            if LivingI18n and LivingI18n.setLang then
                LivingI18n.setLang(item.code)
            end
            win:close()
        end)
        btn:initialise()
        btn:instantiate()
        btn.font = UIFont.Small
        if isSel then
            btn.backgroundColor = {r=0.22, g=0.44, b=0.28, a=0.98}
            btn.backgroundColorMouseOver = {r=0.28, g=0.56, b=0.36, a=1.0}
            btn.borderColor = {r=0.48, g=0.96, b=0.62, a=1.0}
        else
            btn.backgroundColor = {r=0.16, g=0.18, b=0.26, a=0.96}
            btn.backgroundColorMouseOver = {r=0.26, g=0.28, b=0.40, a=1.0}
            btn.borderColor = {r=0.52, g=0.56, b=0.72, a=1.0}
        end
        self:addChild(btn)
    end
end

function LivingLanguageUI:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingLanguageUI.instance == self then
        LivingLanguageUI.instance = nil
    end
end

function LivingLanguageUI.open()
    if LivingLanguageUI.instance then
        LivingLanguageUI.instance:close()
    end
    local sw = getCore() and getCore():getScreenWidth() or 1280
    local sh = getCore() and getCore():getScreenHeight() or 720
    local w, h = 290, 166
    local ui = LivingLanguageUI:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
    ui:initialise()
    ui:addToUIManager()
    LivingLanguageUI.instance = ui
    return ui
end

function LivingLanguageUI.toggle()
    if LivingLanguageUI.instance and LivingLanguageUI.instance:getIsVisible() then
        LivingLanguageUI.instance:close()
    else
        LivingLanguageUI.open()
    end
end
