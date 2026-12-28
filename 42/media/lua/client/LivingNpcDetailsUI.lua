--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcDetailsUI.lua
    Descricao: Janela "Inspecionar NPC" no estilo Character Info do PZ com 3 abas:
      - Informacoes: relacionamento, switches (Seguir, Imortalidade, canBeInfected) e raios customizaveis;
      - Habilidades: categorias estilo PZ com barra de 10 blocos dourados (Forca=5, Aptidao Fisica=5, demais=0);
      - Saude: barra vertical de vida (apenas nesta aba), estado geral, 16 partes do corpo e Curar Tudo.
    Nota: o inventario do NPC e acessado por proximidade no painel nativo de Loot do PZ.
--]]

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTickBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "LivingRoster"
require "LivingRelationshipEnums"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingNpcMapPrint"
require "LivingBridgeClient"

LivingNpcDetailsUI = LivingNpcDetailsUI or {}
LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
LivingNpcDetailsUI.window = nil

local SKILL_GROUPS = {
    { header = "Agricultura", skills = { "Abate", "Agricultura", "Cuidados com Animais" } },
    { header = "Combate - Armas de Fogo", skills = { "Pontaria", "Recarga" } },
    { header = "Combate - Corpo a Corpo", skills = { "Contundentes Curtos", "Contundentes Longos", "Lancas", "Laminas Curtas", "Laminas Longas", "Machados", "Manutencao" } },
    { header = "Fabricacao", skills = { "Alvenaria", "Carpintaria", "Ceramica", "Costura", "Culinaria", "Eletrica", "Entalhamento", "Ferraria", "Lascamento", "Mecanica", "Soldagem", "Vidraria" } },
    { header = "Fisica", skills = { "Agilidade", "Aptidao Fisica", "Corrida", "Discricao", "Forca", "Furtividade" } },
    { header = "Sobrevivencia", skills = { "Armadilhas", "Coleta", "Pesca", "Primeiros Socorros", "Rastreamento" } }
}

local function trimTextToWidth(text, font, maxW)
    local s = tostring(text or "")
    local tm = getTextManager and getTextManager() or nil
    if not tm or type(tm.MeasureStringX) ~= "function" or not maxW or maxW <= 20 then
        return s
    end
    if tm:MeasureStringX(font or UIFont.Small, s) <= maxW then
        return s
    end
    while string.len(s) > 4 and tm:MeasureStringX(font or UIFont.Small, s .. "...") > maxW do
        s = string.sub(s, 1, string.len(s) - 1)
    end
    return s .. "..."
end

local MapCanvasPanel = ISPanel:derive("LivingNpcMapCanvas")

function MapCanvasPanel:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.scene = nil
    o.mapMode = "combined"
    o.panX = 0
    o.panY = 0
    o.dragging = false
    o.dragLastX = 0
    o.dragLastY = 0
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.98 }
    o.borderColor = { r = 0.38, g = 0.44, b = 0.54, a = 0.80 }
    return o
end

function MapCanvasPanel:clampPan()
    if not self.scene then
        self.panX, self.panY = 0, 0
        return
    end
    local resPx = self.scene.resPx or self.width
    local maxPanX = math.max(0, resPx - self.width)
    local maxPanY = math.max(0, resPx - self.height)
    self.panX = math.max(0, math.min(maxPanX, self.panX or 0))
    self.panY = math.max(0, math.min(maxPanY, self.panY or 0))
end

function MapCanvasPanel:resetPan()
    if not self.scene then
        self.panX, self.panY = 0, 0
        return
    end
    local resPx = self.scene.resPx or self.width
    self.panX = math.max(0, math.floor((resPx - self.width) * 0.5))
    self.panY = math.max(0, math.floor((resPx - self.height) * 0.5))
    self:clampPan()
end

function MapCanvasPanel:onMouseDown(x, y)
    self.dragging = true
    self.dragLastX = x
    self.dragLastY = y
    return true
end

function MapCanvasPanel:onMouseMove(dx, dy)
    if not self.dragging or not self.scene then return end
    local resPx = self.scene.resPx or self.width
    if resPx <= self.width and resPx <= self.height then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    self.panX = (self.panX or 0) - (mx - (self.dragLastX or mx))
    self.panY = (self.panY or 0) - (my - (self.dragLastY or my))
    self.dragLastX = mx
    self.dragLastY = my
    self:clampPan()
end

function MapCanvasPanel:onMouseUp(x, y)
    self.dragging = false
    return true
end

function MapCanvasPanel:onMouseUpOutside(x, y)
    self.dragging = false
end

function MapCanvasPanel:render()
    ISPanel.render(self)
    self:setStencilRect(0, 0, self.width, self.height)
    if self.scene and LivingNpcMapPrint and type(LivingNpcMapPrint.renderSceneInPanel) == "function" then
        self:clampPan()
        local resPx = self.scene.resPx or self.width
        local ox = (resPx <= self.width) and math.floor((self.width - resPx) * 0.5) or (-self.panX)
        local oy = (resPx <= self.height) and math.floor((self.height - resPx) * 0.5) or (-self.panY)
        LivingNpcMapPrint.renderSceneInPanel(self, self.scene, ox, oy, self.mapMode)
    else
        self:drawTextCentre("Sem print capturada. Clique em 'Tirar Print' abaixo.", math.floor(self.width / 2), math.floor(self.height / 2) - 8, 0.72, 0.78, 0.86, 0.95, UIFont.Small)
    end
    self:clearStencilRect()
    self:drawRectBorder(0, 0, self.width, self.height, 0.75, 0.38, 0.44, 0.54)
end

local DetailsWindow = ISCollapsableWindow:derive("LivingNpcDetailsWindow")

-- Slider horizontal simples (0.00 .. 1.00) compativel com qualquer versao do PZ B42
local StatusSlider = ISPanel:derive("LivingNpcStatusSlider")

function StatusSlider:new(x, y, width, height, value, barColor, onCommit, onChange)
    local o = ISPanel.new(self, x, y, width, height)
    o.value = math.max(0.0, math.min(1.0, tonumber(value) or 0.0))
    o.dragging = false
    o.barColor = barColor or { r = 0.32, g = 0.78, b = 0.96 }
    o.onCommit = onCommit
    o.onChange = onChange
    o.background = false
    return o
end

function StatusSlider:setValue(v)
    self.value = math.max(0.0, math.min(1.0, tonumber(v) or 0.0))
end

function StatusSlider:updateFromMouse(x)
    local frac = math.max(0.0, math.min(1.0, (tonumber(x) or 0) / math.max(1, self.width)))
    local nextVal = math.floor(frac * 100 + 0.5) / 100
    local changed = math.abs((self.value or 0) - nextVal) >= 0.005
    self.value = nextVal
    return changed
end

function StatusSlider:onMouseDown(x, y)
    self.dragging = true
    self:updateFromMouse(x)
    if type(self.onChange) == "function" then
        self.onChange(self.value)
    end
    return true
end

function StatusSlider:onMouseMove(dx, dy)
    if self.dragging then
        local mx = self:getMouseX()
        if self:updateFromMouse(mx) and type(self.onChange) == "function" then
            self.onChange(self.value)
        end
    end
end

function StatusSlider:onMouseMoveOutside(dx, dy)
    if self.dragging then
        local mx = self:getMouseX()
        if self:updateFromMouse(mx) and type(self.onChange) == "function" then
            self.onChange(self.value)
        end
    end
end

function StatusSlider:onMouseUp(x, y)
    if self.dragging then
        self.dragging = false
        self:updateFromMouse(x)
        if type(self.onCommit) == "function" then
            self.onCommit(self.value)
        end
    end
    return true
end

function StatusSlider:onMouseUpOutside(x, y)
    if self.dragging then
        self.dragging = false
        if type(self.onCommit) == "function" then
            self.onCommit(self.value)
        end
    end
end

function StatusSlider:prerender()
    local trackY = math.floor(self.height / 2) - 2
    self:drawRect(0, trackY, self.width, 4, 0.90, 0.16, 0.16, 0.20)
    local fillW = math.floor(self.width * self.value)
    if fillW > 0 then
        self:drawRect(0, trackY, fillW, 4, 0.95, self.barColor.r, self.barColor.g, self.barColor.b)
    end
    local knobX = math.max(0, math.min(self.width - 8, fillW - 4))
    self:drawRect(knobX, math.floor(self.height / 2) - 6, 8, 12, 0.98, 0.92, 0.94, 0.98)
end

local function getPanicTierColor(panicVal)
    local p = tonumber(panicVal) or 0
    if p >= 80.0 then return 0.96, 0.24, 0.24 end
    if p >= 65.0 then return 0.98, 0.44, 0.22 end
    if p >= 30.0 then return 0.98, 0.68, 0.25 end
    if p >= 6.0 then return 0.94, 0.88, 0.40 end
    return 0.56, 0.78, 0.90
end

local PanicBar = ISUIElement:derive("LivingPanicBar")

function PanicBar:new(x, y, w, h)
    local o = ISUIElement.new(self, x, y, w, h)
    o.value = 0.0
    o.panicPct = 0
    return o
end

function PanicBar:setPanic(pct)
    local clamped = math.max(0, math.min(100, tonumber(pct) or 0))
    self.panicPct = clamped
    self.value = clamped / 100.0
end

function PanicBar:prerender()
    self:drawRect(0, 0, self.width, self.height, 0.92, 0.10, 0.11, 0.14)
    local fillW = math.floor((self.width - 2) * (self.value or 0))
    if fillW > 0 then
        local r, g, b = getPanicTierColor(self.panicPct or 0)
        self:drawRect(1, 1, fillW, math.max(1, self.height - 2), 0.95, r, g, b)
    end
    self:drawRectBorder(0, 0, self.width, self.height, 0.85, 0.36, 0.40, 0.48)
end

local function formatScoreWithLabel(score, label)
    local sTxt = string.format("%.2f", tonumber(score) or 0)
    if label and label ~= "" then
        return sTxt .. "  (" .. tostring(label) .. ")"
    end
    return sTxt
end

function DetailsWindow:refreshPanicWidgets()
    local panicVal = (type(LivingWorldNPC.getNpcPanic) == "function")
        and LivingWorldNPC.getNpcPanic(self.npcId)
        or 0.0
    local pct = math.floor((tonumber(panicVal) or 0) + 0.5)
    local label = (type(LivingWorldNPC.getNpcPanicLabel) == "function")
        and LivingWorldNPC.getNpcPanicLabel(panicVal)
        or "Calmo"
    local r, g, b = getPanicTierColor(panicVal)
    if self.panicLbl then
        self.panicLbl:setName(string.format("Panico:     %d%%  (%s)", pct, tostring(label)))
        self.panicLbl:setColor(r, g, b, 1.0)
    end
    if self.panicBar then
        self.panicBar:setPanic(panicVal)
    end
end

local function buildNpcInfoHeaderText(s, maxW)
    if not s then return "Sobrevivente" end
    local age = tonumber(s.age) or 30
    local nick = (type(s.nickname) == "string" and s.nickname ~= "") and (' "' .. s.nickname .. '"') or ""
    local rawTitle = tostring(s.fullname or "Sobrevivente") .. nick .. "  (" .. tostring(age) .. " anos - " .. tostring(s.profession or "Sobrevivente") .. ")"
    local tm = getTextManager and getTextManager() or nil
    if maxW and tm and type(tm.MeasureStringX) == "function" then
        local font = UIFont.Small
        while string.len(rawTitle) > 12 and tm:MeasureStringX(font, rawTitle) > maxW do
            rawTitle = string.sub(rawTitle, 1, string.len(rawTitle) - 4) .. "..."
        end
    end
    return rawTitle
end

function DetailsWindow:refreshStatusLabels(skipExtraPanels)
    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if not s then return end
    if type(LivingSurvivorData.refreshEnumLabels) == "function" then
        LivingSurvivorData.refreshEnumLabels(s, false)
    end

    if self.nameLbl then
        self.nameLbl:setName(buildNpcInfoHeaderText(s, self.width - 28))
    end
    local winNick = (type(s.nickname) == "string" and s.nickname ~= "") and (" [" .. s.nickname .. "]") or ""
    self.title = "Inspecionar NPC - " .. tostring(s.fullname or "Sobrevivente") .. winNick

    if self.trustLbl then
        self.trustLbl:setName("Confianca:  " .. formatScoreWithLabel(s.trustScore, s.trustLabel))
    end
    if self.friendLbl then
        self.friendLbl:setName("Amizade:    " .. formatScoreWithLabel(s.friendshipScore, s.friendshipLabel))
    end
    if self.romanceLbl then
        self.romanceLbl:setName("Romance:    " .. formatScoreWithLabel(s.romanceScore, s.romanceLabel))
    end
    self:refreshPanicWidgets()
    if skipExtraPanels then
        return
    end
    if self.trustSlider and not self.trustSlider.dragging then
        self.trustSlider:setValue(s.trustScore)
    end
    if self.friendSlider and not self.friendSlider.dragging then
        self.friendSlider:setValue(s.friendshipScore)
    end
    if self.romanceSlider and not self.romanceSlider.dragging then
        self.romanceSlider:setValue(s.romanceScore)
    end
    if self.followBox then
        self.followBox:setSelected(1, s.order == "Seguindo")
    end
    if self.immortalBox then
        self.immortalBox:setSelected(1, LivingWorldNPC.isNpcImmortal(self.npcId))
    end
    if self.combatBox then
        self.combatBox:setSelected(1, LivingWorldNPC.isNpcCombatEnabled(self.npcId))
    end
    if self.hostileBox then
        self.hostileBox:setSelected(1, LivingWorldNPC.isNpcForceHostile(self.npcId))
    end
    if self.restBox then
        self.restBox:setSelected(1, LivingWorldNPC.isNpcResting(self.npcId))
    end
    if self.infectBox then
        self.infectBox:setSelected(1, LivingWorldNPC.isNpcCanBeInfected(self.npcId))
    end
    if self.eatToCureBox then
        self.eatToCureBox:setSelected(1, LivingWorldNPC.isNpcEatToCureEnabled(self.npcId))
    end
    if self.chaseRadiusEntry then
        self.chaseRadiusEntry:setText(tostring(LivingWorldNPC.getNpcChaseSafeRadius(self.npcId)))
    end
    if self.idleRadiusEntry then
        self.idleRadiusEntry:setText(tostring(LivingWorldNPC.getNpcIdleSafeRadius(self.npcId)))
    end
    if self.wanderRadiusEntry then
        self.wanderRadiusEntry:setText(tostring(LivingWorldNPC.getNpcWanderRadius(self.npcId)))
    end
    if self.restRadiusEntry then
        self.restRadiusEntry:setText(tostring(LivingWorldNPC.getNpcRestRadius(self.npcId)))
    end
    if self.zombieSwitchEntry then
        self.zombieSwitchEntry:setText(string.format("%.2f", LivingWorldNPC.getZombieChangeTargetChance(self.npcId)))
    end

    self:refreshHealthTab()
end

function DetailsWindow:refreshHealthTab()
    local h = LivingWorldNPC.getNpcHealth(self.npcId)
    if not h then return end

    if self.healthSummaryLbl then
        local statusTxt = "OK"
        if h.knoxInfected then
            statusTxt = "INFECTADO (Knox " .. tostring(math.floor(h.infectionProgress)) .. "%)"
        elseif h.hp <= 30 then
            statusTxt = "Dano grave"
        elseif h.hp <= 60 then
            statusTxt = "Dano moderado"
        elseif h.hp < 100 then
            statusTxt = "Dano minimo"
        end
        self.healthSummaryLbl:setName(statusTxt)
        if h.knoxInfected then
            self.healthSummaryLbl:setColor(0.95, 0.35, 0.95, 1.0)
        elseif h.hp <= 30 then
            self.healthSummaryLbl:setColor(1.0, 0.32, 0.32, 1.0)
        elseif h.hp <= 60 then
            self.healthSummaryLbl:setColor(1.0, 0.78, 0.30, 1.0)
        elseif h.hp < 100 then
            self.healthSummaryLbl:setColor(0.98, 0.76, 0.76, 1.0)
        else
            self.healthSummaryLbl:setColor(0.95, 0.62, 0.68, 1.0)
        end
    end

    if self.woundListBox then
        self.woundListBox:clear()
        local byPart = {}
        local order = {}
        for _, w in ipairs(h.wounds or {}) do
            if type(w) == "table" and w.part then
                if not byPart[w.part] then
                    byPart[w.part] = {}
                    table.insert(order, w.part)
                end
                table.insert(byPart[w.part], w)
            end
        end
        for _, partName in ipairs(order) do
            self.woundListBox:addItem(partName, { part = partName, wounds = byPart[partName] })
        end
    end
end

function DetailsWindow:layoutBottomButtons(targetW, targetH)
    local pad = 16
    local w = tonumber(targetW) or self:getWidth() or 580
    local h = tonumber(targetH) or self:getHeight() or 612
    local btnY = h - 36
    local btnH = 24
    local gap = 12
    local btnW = math.floor((w - pad * 2 - gap * 4) / 5)

    local infoButtons = {
        self.saveRadiusBtn,
        self.resetBtn,
        self.killBtn,
        self.zombifyBtn,
    }
    for idx, btn in ipairs(infoButtons) do
        if btn then
            btn:setX(pad + (idx - 1) * (btnW + gap))
            btn:setY(btnY)
            btn:setWidth(btnW)
            btn:setHeight(btnH)
        end
    end

    if self.closeBtn then
        self.closeBtn:setX(w - pad - btnW)
        self.closeBtn:setY(btnY)
        self.closeBtn:setWidth(btnW)
        self.closeBtn:setHeight(btnH)
    end
    if self.healBtn then
        self.healBtn:setX(pad)
        self.healBtn:setY(btnY)
        self.healBtn:setWidth(120)
        self.healBtn:setHeight(btnH)
    end
    if self.mapCaptureBtn then
        self.mapCaptureBtn:setX(pad)
        self.mapCaptureBtn:setY(btnY)
        self.mapCaptureBtn:setWidth(120)
        self.mapCaptureBtn:setHeight(btnH)
    end
end

function DetailsWindow:getConfiguredMapOptions()
    local defRes = (LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RESOLUTION) or 560
    local minRes = (LivingNpcMapPrint and LivingNpcMapPrint.MIN_RESOLUTION) or 256
    local maxRes = (LivingNpcMapPrint and LivingNpcMapPrint.MAX_RESOLUTION) or 1920
    local defRad = (LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RADIUS) or 14
    local minRad = (LivingNpcMapPrint and LivingNpcMapPrint.MIN_RADIUS) or 4
    local maxRad = (LivingNpcMapPrint and LivingNpcMapPrint.MAX_RADIUS) or 40

    local resVal = self.mapResEntry and tonumber(self.mapResEntry:getText()) or defRes
    if not resVal then resVal = defRes end
    resVal = math.max(minRes, math.min(maxRes, math.floor(resVal + 0.5)))

    local radVal = self.mapRadiusEntry and tonumber(self.mapRadiusEntry:getText()) or defRad
    if not radVal then radVal = defRad end
    radVal = math.max(minRad, math.min(maxRad, math.floor(radVal + 0.5)))

    return resVal, radVal
end

function DetailsWindow:layoutMapControls(targetW, targetH, viewSide)
    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local contentTop = tbh + 2 + 24 + 8
    local innerW = targetW - pad * 2

    local modes = (LivingNpcMapPrint and LivingNpcMapPrint.MAP_MODES) or {}
    if self.mapModeButtons and #modes > 0 then
        local mGap = 6
        local mBtnW = math.floor((innerW - mGap * (#modes - 1)) / #modes)
        for idx, m in ipairs(modes) do
            local btn = self.mapModeButtons[m.id]
            if btn then
                btn:setX(pad + (idx - 1) * (mBtnW + mGap))
                btn:setY(contentTop)
                btn:setWidth((idx == #modes) and (innerW - (mBtnW + mGap) * (#modes - 1)) or mBtnW)
                btn:setHeight(22)
                if self.mapMode == m.id then
                    btn.backgroundColor = { r = 0.14, g = 0.38, b = 0.62, a = 0.98 }
                    btn.borderColor = { r = 0.48, g = 0.82, b = 1.0, a = 1.0 }
                else
                    btn.backgroundColor = { r = 0.08, g = 0.09, b = 0.12, a = 0.96 }
                    btn.borderColor = { r = 0.30, g = 0.34, b = 0.42, a = 0.95 }
                end
            end
        end
    end

    local cfgY = contentTop + 28
    if self.mapResLbl then
        self.mapResLbl:setX(pad)
        self.mapResLbl:setY(cfgY + 3)
    end
    if self.mapResEntry then
        self.mapResEntry:setX(pad + 96)
        self.mapResEntry:setY(cfgY)
    end
    if self.mapRadiusLbl then
        self.mapRadiusLbl:setX(pad + 168)
        self.mapRadiusLbl:setY(cfgY + 3)
    end
    if self.mapRadiusEntry then
        self.mapRadiusEntry:setX(pad + 260)
        self.mapRadiusEntry:setY(cfgY)
    end
    if self.mapResetPanBtn then
        self.mapResetPanBtn:setX(targetW - pad - 96)
        self.mapResetPanBtn:setY(cfgY)
    end

    local canvasY = cfgY + 28
    local side = tonumber(viewSide) or 460
    local canvasX = math.floor((targetW - side) * 0.5)
    if self.mapCanvas then
        self.mapCanvas:setX(canvasX)
        self.mapCanvas:setY(canvasY)
        self.mapCanvas:setWidth(side)
        self.mapCanvas:setHeight(side)
        self.mapCanvas:clampPan()
    end

    local infoY = canvasY + side + 6
    if self.mapMetaLbl then
        self.mapMetaLbl:setX(pad)
        self.mapMetaLbl:setY(infoY)
    end
    if self.mapFileLbl then
        self.mapFileLbl:setX(pad)
        self.mapFileLbl:setY(infoY + 17)
    end
    if self.mapLegendLbl then
        self.mapLegendLbl:setX(pad)
        self.mapLegendLbl:setY(infoY + 34)
    end
end

function DetailsWindow:applyWindowSizeForTab(tabName)
    local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
    local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
    local targetW = 580
    local targetH = 612
    local viewSide = 460

    if tabName == "skills" then
        targetH = math.min(680, math.max(460, sh - 80))
    elseif tabName == "map" then
        local resPx = self:getConfiguredMapOptions()
        local maxViewW = math.max(380, sw - 72)
        local maxViewH = math.max(320, sh - 246)
        viewSide = math.max(360, math.min(resPx, maxViewW, maxViewH))
        targetW = math.max(580, viewSide + 32)
        targetH = math.min(sh - 28, viewSide + 206)
    end

    self:setWidth(targetW)
    self:setHeight(targetH)
    if self:getX() + targetW > sw then
        self:setX(math.max(10, sw - targetW - 10))
    end
    if self:getY() + targetH > sh then
        self:setY(math.max(10, sh - targetH - 10))
    end

    local tabW = math.floor((targetW - 4) / 5)
    if self.tabInfoBtn then
        self.tabInfoBtn:setX(2)
        self.tabInfoBtn:setWidth(tabW)
    end
    if self.tabSkillsBtn then
        self.tabSkillsBtn:setX(2 + tabW)
        self.tabSkillsBtn:setWidth(tabW)
    end
    if self.tabHealthBtn then
        self.tabHealthBtn:setX(2 + tabW * 2)
        self.tabHealthBtn:setWidth(tabW)
    end
    if self.tabTempBtn then
        self.tabTempBtn:setX(2 + tabW * 3)
        self.tabTempBtn:setWidth(tabW)
    end
    if self.tabMapBtn then
        self.tabMapBtn:setX(2 + tabW * 4)
        self.tabMapBtn:setWidth(targetW - 4 - tabW * 4)
    end

    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local contentTop = tbh + 2 + 24 + 10
    if self.skList then
        self.skList:setWidth(targetW - pad * 2)
        self.skList:setHeight(targetH - contentTop - 44)
    end
    if tabName == "map" then
        self:layoutMapControls(targetW, targetH, viewSide)
    end
    self:layoutBottomButtons(targetW, targetH)
end

function DetailsWindow:rebuildSkillList()
    if not self.skList then return end
    self.skList:clear()
    self.collapsedGroups = self.collapsedGroups or {}
    for _, grp in ipairs(SKILL_GROUPS) do
        local isCollapsed = (self.collapsedGroups[grp.header] == true)
        self.skList:addItem(grp.header, { isHeader = true, label = grp.header, collapsed = isCollapsed })
        if not isCollapsed then
            for _, skName in ipairs(grp.skills) do
                self.skList:addItem(skName, { isHeader = false, skill = skName })
            end
        end
    end
end

function DetailsWindow:switchTab(tabName)
    self.activeTab = tabName
    self:applyWindowSizeForTab(tabName)

    local map = {
        info = self.infoControls,
        skills = self.skillControls,
        health = self.healthControls,
        temp = self.tempControls,
        map = self.mapControls
    }
    for name, list in pairs(map) do
        local vis = (name == tabName)
        for _, child in ipairs(list or {}) do
            child:setVisible(vis)
        end
    end

    local tabBtns = {
        info = self.tabInfoBtn,
        skills = self.tabSkillsBtn,
        health = self.tabHealthBtn,
        temp = self.tabTempBtn,
        map = self.tabMapBtn
    }
    for name, btn in pairs(tabBtns) do
        if btn then
            if name == tabName then
                btn.backgroundColor = { r = 0.24, g = 0.24, b = 0.26, a = 1 }
                btn.borderColor = { r = 0.72, g = 0.72, b = 0.76, a = 1 }
            else
                btn.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.96 }
                btn.borderColor = { r = 0.26, g = 0.26, b = 0.30, a = 0.9 }
            end
        end
    end

    if tabName == "health" then
        self:refreshHealthTab()
    elseif tabName == "skills" then
        self:rebuildSkillList()
    elseif tabName == "temp" then
        self:refreshTempTab()
    elseif tabName == "map" then
        self:refreshMapTab(false)
    end
end

function DetailsWindow:setMapMode(modeId)
    self.mapMode = modeId or "combined"
    if self.mapCanvas then
        self.mapCanvas.mapMode = self.mapMode
    end
    if self.activeTab == "map" then
        self:applyWindowSizeForTab("map")
    end
    self:refreshMapTab(false)
end

function DetailsWindow:refreshMapTab(captureNew)
    local resPx, radius = self:getConfiguredMapOptions()
    if self.mapResEntry then self.mapResEntry:setText(tostring(resPx)) end
    if self.mapRadiusEntry then self.mapRadiusEntry:setText(tostring(radius)) end

    if self.activeTab == "map" then
        self:applyWindowSizeForTab("map")
    end

    local cap = self.mapCapture
    if captureNew then
        cap = LivingWorldNPC.printNpcTopDownMap(self.npcId, {
            showPreview = false,
            resolution = resPx,
            radius = radius,
        })
        self.mapCapture = cap
        if self.mapCanvas then
            self.mapCanvas.scene = cap and cap.scene or nil
            self.mapCanvas.mapMode = self.mapMode or "combined"
            self.mapCanvas:resetPan()
        end
    elseif not cap and LivingNpcMapPrint and type(LivingNpcMapPrint.getLastCapture) == "function" then
        cap = LivingNpcMapPrint.getLastCapture(self.npcId)
        self.mapCapture = cap
        if self.mapCanvas then
            self.mapCanvas.scene = cap and cap.scene or nil
            self.mapCanvas.mapMode = self.mapMode or "combined"
            self.mapCanvas:resetPan()
        end
    elseif self.mapCanvas then
        self.mapCanvas.scene = cap and cap.scene or nil
        self.mapCanvas.mapMode = self.mapMode or "combined"
    end

    local maxTextW = math.max(300, (self.width or 580) - 32)
    local mode = self.mapMode or "combined"
    local modeLabels = {
        combined = "Combinado (Mundo + Zumbis + Itens)",
        render   = "Renderizacao (Graficos reais do mundo, sem teto)",
        zombies  = "Mapa de Zumbis (Ameacas, perseguicao e anel 3m)",
        items    = "Mapa de Itens (Icones no chao e em containers)",
    }

    if self.mapMetaLbl then
        if cap and cap.scene then
            local sc = cap.scene
            local c = sc.counts or {}
            local metaStr = string.format(
                "Pos (%d,%d,Z=%d) | Zumbis=%d (%d perseg.) | Itens=%d chao / %d cont. | Carros=%d",
                math.floor(sc.npcX), math.floor(sc.npcY), sc.floorZ,
                c.zombies or 0, c.chasingZombies or 0,
                c.worldItems or 0, c.containerItems or 0,
                c.vehicles or 0
            )
            self.mapMetaLbl:setName(trimTextToWidth(metaStr, UIFont.Small, maxTextW))
            self.mapMetaLbl:setColor(0.88, 0.92, 0.98, 1.0)
        elseif cap and cap.error then
            self.mapMetaLbl:setName(trimTextToWidth("Falha na captura: " .. tostring(cap.error), UIFont.Small, maxTextW))
            self.mapMetaLbl:setColor(0.98, 0.50, 0.45, 1.0)
        else
            self.mapMetaLbl:setName(trimTextToWidth("Clique em 'Tirar Print' para renderizar em memoria.", UIFont.Small, maxTextW))
            self.mapMetaLbl:setColor(0.76, 0.80, 0.88, 1.0)
        end
    end

    if self.mapFileLbl then
        local sc = cap and cap.scene or nil
        local shownRes = (sc and sc.resPx) or resPx
        local shownRad = (sc and sc.radius) or radius
        local detailStr = string.format(
            "%s | %dx%dpx | Raio: %d blocos (em memoria)",
            modeLabels[mode] or mode, shownRes, shownRes, shownRad
        )
        self.mapFileLbl:setName(trimTextToWidth(detailStr, UIFont.Small, maxTextW))
        self.mapFileLbl:setColor(0.56, 0.88, 0.98, 1.0)
    end

    if self.mapLegendLbl then
        local legendByMode = {
            combined = "Alvo=Ciano | Player=Amarelo | Aliado=Verde | Zumbi=Caveira | Itens no chao e carros em 3D",
            render   = "Renderizacao limpa dos sprites isometricos do andar atual (telhados ignorados, + = centro NPC)",
            zombies  = "Caveira Vermelha=Zumbi | Laranja+Linha=Perseguindo | Anel=3m combate | NPCs/Player destacados",
            items    = "Borda Azul=Item no chao | Borda Dourada=Container/Corpo/Carro (+N = itens extras)",
        }
        self.mapLegendLbl:setName(trimTextToWidth(legendByMode[mode] or "", UIFont.Small, maxTextW))
        self.mapLegendLbl:setColor(0.66, 0.70, 0.78, 1.0)
    end
end

function DetailsWindow:refreshTempTab()
    local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
    local info = LivingWorldNPC.getNpcTemperatureInfo(self.npcId, ch)
    if self.tempBodyLbl then
        self.tempBodyLbl:setName(string.format("Temp. Corporal: %.1f C", info.bodyTemp))
        self.tempBodyLbl:setColor(info.tint[1], info.tint[2], info.tint[3], 1.0)
    end
    if self.tempAmbLbl then
        self.tempAmbLbl:setName(string.format("Temp. Ambiente: %.1f C", info.ambient))
    end
    if self.tempInsLbl then
        self.tempInsLbl:setName(string.format("Isolamento (roupas): +%.1f C", info.insulation))
    end
    if self.tempStatusLbl then
        self.tempStatusLbl:setName("Estado: " .. tostring(info.status))
        self.tempStatusLbl:setColor(info.tint[1], info.tint[2], info.tint[3], 1.0)
    end
    if self.tempPenaltyLbl then
        self.tempPenaltyLbl:setName("Penalidade: " .. tostring(info.penalty))
    end
end

local PART_TO_TEXTURE = {
    ["Cabeca"] = "head",
    ["Pescoco"] = "neck",
    ["Torso"] = "upper_body",
    ["Braco Esq."] = "upper_arms_left",
    ["Antebraco Esq."] = "lower_arms_left",
    ["Mao Esq."] = "hand_left",
    ["Braco Dir."] = "upper_arms_right",
    ["Antebraco Dir."] = "lower_arms_right",
    ["Mao Dir."] = "hand_right",
    ["Virilha"] = "groin",
    ["Coxa Esq."] = "upper_legs_left",
    ["Canela Esq."] = "lower_legs_left",
    ["Pe Esq."] = "feet_left",
    ["Coxa Dir."] = "upper_legs_right",
    ["Canela Dir."] = "lower_legs_right",
    ["Pe Dir."] = "feet_right"
}

local function getWoundTint(w)
    if w and w.causedInfection then
        return 1.0, 0.22, 0.22
    elseif w and (w.kind == "Mordida" or w.kind == "Ferimento de bala") then
        return 0.98, 0.26, 0.24
    elseif w and (w.kind == "Fratura" or w.kind == "Corte profundo" or w.kind == "Laceracao" or w.kind == "Perfuracao") then
        return 1.0, 0.56, 0.20
    elseif w and w.kind == "Hematoma" then
        return 0.72, 0.45, 0.95
    end
    return 0.98, 0.80, 0.28
end

function DetailsWindow:prerender()
    ISCollapsableWindow.prerender(self)

    -- Silhueta do corpo do PZ com partes machucadas coloridas + barra de vida vertical APENAS na aba Saude
    if self.activeTab == "health" then
        local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        local sex = (s and s.isFemale) and "female" or "male"
        local topY = self:titleBarHeight() + 34
        local h = LivingWorldNPC.getNpcHealth(self.npcId) or { hp = 100, knoxInfected = false, wounds = {} }

        if type(getTexture) == "function" then
            local bodyTex = getTexture("media/ui/defense/" .. sex .. "_base.png")
            if bodyTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(bodyTex, 8, topY - 4, 128, 286, 0.95, 0.92, 0.92, 0.95)
            end
            -- Sobrepoe as texturas das partes do corpo feridas com cor conforme gravidade
            local drawnPart = {}
            for _, w in ipairs(h.wounds or {}) do
                if type(w) == "table" and w.part and not drawnPart[w.part] then
                    drawnPart[w.part] = true
                    local suffix = PART_TO_TEXTURE[w.part]
                    if suffix then
                        local partTex = getTexture("media/ui/defense/" .. sex .. "_" .. suffix .. ".png")
                        if partTex and type(self.drawTextureScaledAspect) == "function" then
                            local tr, tg, tb = getWoundTint(w)
                            self:drawTextureScaledAspect(partTex, 8, topY - 4, 128, 286, 0.88, tr, tg, tb)
                        end
                    end
                end
            end
        end

        local hp = math.max(0, math.min(100, tonumber(h.hp) or 100))
        local vx, vy, vw, vh = 148, topY + 2, 18, 250
        self:drawRect(vx, vy, vw, vh, 0.95, 0.08, 0.08, 0.10)
        local fillH = math.floor((vh - 2) * (hp / 100.0))
        local r, g, b = 0.92, 0.92, 0.92
        if h.knoxInfected then
            r, g, b = 0.78, 0.28, 0.85
        elseif hp <= 30 then
            r, g, b = 0.92, 0.25, 0.25
        elseif hp <= 60 then
            r, g, b = 0.95, 0.74, 0.24
        end
        if fillH > 0 then
            self:drawRect(vx + 1, vy + vh - 1 - fillH, vw - 2, fillH, 0.95, r, g, b)
        end
        self:drawRectBorder(vx, vy, vw, vh, 0.90, 0.55, 0.55, 0.58)
        local hpTxt = tostring(math.floor(hp + 0.5)) .. "%"
        self:drawTextCentre(hpTxt, vx + math.floor(vw / 2), vy + vh + 6, 0.94, 0.94, 0.96, 1.0, UIFont.Small)
    end

    -- Silhueta colorida termicamente na aba Temperatura
    if self.activeTab == "temp" then
        local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        local sex = (s and s.isFemale) and "female" or "male"
        local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
        local info = LivingWorldNPC.getNpcTemperatureInfo(self.npcId, ch)
        local topY = self:titleBarHeight() + 34
        if type(getTexture) == "function" then
            local bodyTex = getTexture("media/ui/defense/" .. sex .. "_base.png")
            if bodyTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(bodyTex, 14, topY - 4, 134, 290, 0.92, info.tint[1], info.tint[2], info.tint[3])
            end
        end
    end
end

function DetailsWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local tabY = tbh + 2
    local tabH = 24
    local contentTop = tabY + tabH + 10

    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId) or {
        fullname = "Sobrevivente",
        age = 30,
        profession = "Sobrevivente",
        trustScore = 0.5,
        friendshipScore = 0.5,
        romanceScore = 0.0
    }
    local age = tonumber(s.age) or 30
    self.infoControls = {}
    self.skillControls = {}
    self.healthControls = {}
    self.tempControls = {}
    self.mapControls = {}
    self.bodyPartLabels = {}

    -- Barra de abas posicionada abaixo da barra de titulo (sem invadir o titulo)
    local tabW = math.floor((self.width - 4) / 5)
    local function makeTab(idx, label, tabKey)
        local btn = ISButton:new(2 + (idx - 1) * tabW, tabY, tabW, tabH, label, self, function()
            self:switchTab(tabKey)
        end)
        btn:initialise()
        btn:instantiate()
        self:addChild(btn)
        return btn
    end

    self.tabInfoBtn = makeTab(1, "Informacoes", "info")
    self.tabSkillsBtn = makeTab(2, "Habilidades", "skills")
    self.tabHealthBtn = makeTab(3, "Saude", "health")
    self.tabTempBtn = makeTab(4, "Temperatura", "temp")
    self.tabMapBtn = makeTab(5, "Mapa", "map")

    -- ===== ABA INFORMACOES =====
    local iy = contentTop
    local function addInfo(widget)
        self:addChild(widget)
        table.insert(self.infoControls, widget)
    end

    local maxHeaderW = self.width - pad * 2
    local rawTitle = buildNpcInfoHeaderText(s, maxHeaderW)
    local tm = getTextManager and getTextManager() or nil
    local headerFont = UIFont.Medium
    if tm and type(tm.MeasureStringX) == "function" and tm:MeasureStringX(UIFont.Medium, rawTitle) > maxHeaderW then
        headerFont = UIFont.Small
        while string.len(rawTitle) > 12 and tm:MeasureStringX(headerFont, rawTitle) > maxHeaderW do
            rawTitle = string.sub(rawTitle, 1, string.len(rawTitle) - 4) .. "..."
        end
    end
    local nameLbl = ISLabel:new(pad, iy, 18, rawTitle, 0.96, 0.96, 0.98, 1.0, headerFont, true)
    nameLbl:initialise()
    addInfo(nameLbl)
    self.nameLbl = nameLbl
    iy = iy + 26

    local function applyStatus(field, val, commitToBridge)
        local st = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        if not st then return end
        local clamped = math.floor(math.max(0.0, math.min(1.0, tonumber(val) or 0.0)) * 100 + 0.5) / 100
        if field == "trust" then
            st.trustScore = clamped
            -- Ao subir confianca >= 0.20, limpa cooldown de ataque automaticamente
            if clamped >= 0.20 and LivingWorldNPC.aiState[self.npcId] then
                LivingWorldNPC.aiState[self.npcId].hostileAttackCooldown = 0
            end
        elseif field == "friendship" then
            st.friendshipScore = clamped
        elseif field == "romance" then
            st.romanceScore = ((tonumber(st.age) or 30) < 18) and 0.0 or clamped
        end
        LivingSurvivorData.markLocalStatusEdit(self.npcId)
        if type(LivingSurvivorData.refreshEnumLabels) == "function" then
            LivingSurvivorData.refreshEnumLabels(st, true)
        end
        if commitToBridge then
            LivingSurvivorData.syncToSave(st)
            LivingBridgeClient.sendStatusUpdate(self.npcId, st.trustScore, st.friendshipScore, st.romanceScore)
            self:refreshStatusLabels(false)
        else
            self:refreshStatusLabels(true)
        end
    end

    local sliderW = self.width - pad * 2
    self.trustLbl = ISLabel:new(pad, iy, 16, "", 0.42, 0.86, 0.98, 1.0, UIFont.Small, true)
    self.trustLbl:initialise()
    addInfo(self.trustLbl)
    iy = iy + 16
    self.trustSlider = StatusSlider:new(pad, iy, sliderW, 14, s.trustScore, { r = 0.35, g = 0.78, b = 0.98 }, function(v)
        applyStatus("trust", v, true)
    end, function(v)
        applyStatus("trust", v, false)
    end)
    self.trustSlider:initialise()
    addInfo(self.trustSlider)
    iy = iy + 18

    self.friendLbl = ISLabel:new(pad, iy, 16, "", 0.48, 0.92, 0.68, 1.0, UIFont.Small, true)
    self.friendLbl:initialise()
    addInfo(self.friendLbl)
    iy = iy + 16
    self.friendSlider = StatusSlider:new(pad, iy, sliderW, 14, s.friendshipScore, { r = 0.42, g = 0.88, b = 0.62 }, function(v)
        applyStatus("friendship", v, true)
    end, function(v)
        applyStatus("friendship", v, false)
    end)
    self.friendSlider:initialise()
    addInfo(self.friendSlider)
    iy = iy + 18

    if age >= 18 then
        self.romanceLbl = ISLabel:new(pad, iy, 16, "", 0.98, 0.62, 0.78, 1.0, UIFont.Small, true)
        self.romanceLbl:initialise()
        addInfo(self.romanceLbl)
        iy = iy + 16
        self.romanceSlider = StatusSlider:new(pad, iy, sliderW, 14, s.romanceScore, { r = 0.96, g = 0.52, b = 0.74 }, function(v)
            applyStatus("romance", v, true)
        end, function(v)
            applyStatus("romance", v, false)
        end)
        self.romanceSlider:initialise()
        addInfo(self.romanceSlider)
        iy = iy + 18
    end

    self.panicLbl = ISLabel:new(pad, iy, 16, "", 0.56, 0.78, 0.90, 1.0, UIFont.Small, true)
    self.panicLbl:initialise()
    addInfo(self.panicLbl)
    iy = iy + 16
    self.panicBar = PanicBar:new(pad, iy, sliderW, 10)
    self.panicBar:initialise()
    addInfo(self.panicBar)
    iy = iy + 16

    iy = iy + 6

    self.followBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onFollowToggle)
    self.followBox:initialise()
    self.followBox:instantiate()
    self.followBox:addOption("Seguir [F7]")
    addInfo(self.followBox)
    iy = iy + 22

    self.immortalBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onImmortalToggle)
    self.immortalBox:initialise()
    self.immortalBox:instantiate()
    self.immortalBox:addOption("Imortalidade")
    addInfo(self.immortalBox)
    iy = iy + 22

    self.combatBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onCombatToggle)
    self.combatBox:initialise()
    self.combatBox:instantiate()
    self.combatBox:addOption("Combate (atacar zumbis)")
    addInfo(self.combatBox)
    iy = iy + 22

    self.hostileBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onHostileToggle)
    self.hostileBox:initialise()
    self.hostileBox:instantiate()
    self.hostileBox:addOption("Agressivo (atacar jogador)")
    addInfo(self.hostileBox)
    iy = iy + 22

    self.restBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onRestToggle)
    self.restBox:initialise()
    self.restBox:instantiate()
    self.restBox:addOption("Descansar (sentar/deitar)")
    addInfo(self.restBox)
    iy = iy + 22

    self.infectBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onInfectToggle)
    self.infectBox:initialise()
    self.infectBox:instantiate()
    self.infectBox:addOption("Pode ser infectado (canBeInfected)")
    addInfo(self.infectBox)
    iy = iy + 22

    self.eatToCureBox = ISTickBox:new(pad, iy, self.width - pad * 2, 22, "", self, self.onEatToCureToggle)
    self.eatToCureBox:initialise()
    self.eatToCureBox:instantiate()
    self.eatToCureBox:addOption("eatToCure (250 kcal = 10% vida)")
    addInfo(self.eatToCureBox)
    iy = iy + 26

    local inputW = 72
    local inputX = self.width - pad - inputW

    local chaseLbl = ISLabel:new(pad, iy + 3, 18, "Distancia fuga perseguida (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    chaseLbl:initialise()
    addInfo(chaseLbl)
    self.chaseRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcChaseSafeRadius(self.npcId)), inputX, iy, inputW, 22)
    self.chaseRadiusEntry:initialise()
    self.chaseRadiusEntry:instantiate()
    self.chaseRadiusEntry:setOnlyNumbers(true)
    addInfo(self.chaseRadiusEntry)
    iy = iy + 26

    local idleLbl = ISLabel:new(pad, iy + 3, 18, "Distancia segura sem perseg. (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    idleLbl:initialise()
    addInfo(idleLbl)
    self.idleRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcIdleSafeRadius(self.npcId)), inputX, iy, inputW, 22)
    self.idleRadiusEntry:initialise()
    self.idleRadiusEntry:instantiate()
    self.idleRadiusEntry:setOnlyNumbers(true)
    addInfo(self.idleRadiusEntry)
    iy = iy + 26

    local radiusLbl = ISLabel:new(pad, iy + 3, 18, "Raio de vagar perdido (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    radiusLbl:initialise()
    addInfo(radiusLbl)
    self.wanderRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcWanderRadius(self.npcId)), inputX, iy, inputW, 22)
    self.wanderRadiusEntry:initialise()
    self.wanderRadiusEntry:instantiate()
    self.wanderRadiusEntry:setOnlyNumbers(true)
    addInfo(self.wanderRadiusEntry)
    iy = iy + 26

    local restRadLbl = ISLabel:new(pad, iy + 3, 18, "Alcance do descanso (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    restRadLbl:initialise()
    addInfo(restRadLbl)
    self.restRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcRestRadius(self.npcId)), inputX, iy, inputW, 22)
    self.restRadiusEntry:initialise()
    self.restRadiusEntry:instantiate()
    self.restRadiusEntry:setOnlyNumbers(true)
    addInfo(self.restRadiusEntry)
    iy = iy + 26

    local zSwitchLbl = ISLabel:new(pad, iy + 3, 18, "zombieChangeTargetChanceWhenProvocated:", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    zSwitchLbl:initialise()
    addInfo(zSwitchLbl)
    self.zombieSwitchEntry = ISTextEntryBox:new(string.format("%.2f", LivingWorldNPC.getZombieChangeTargetChance(self.npcId)), inputX, iy, inputW, 22)
    self.zombieSwitchEntry:initialise()
    self.zombieSwitchEntry:instantiate()
    addInfo(self.zombieSwitchEntry)
    iy = iy + 30

    local micHint = ISLabel:new(pad, iy, 16, "PTT: segure [V] perto do NPC | Loot: aproxime-se.", 0.65, 0.72, 0.80, 1.0, UIFont.Small, true)
    micHint:initialise()
    addInfo(micHint)

    self.saveRadiusBtn = ISButton:new(pad, self.height - 36, 96, 24, "Salvar", self, function()
        self:onSaveAll()
    end)
    self.saveRadiusBtn:initialise()
    self.saveRadiusBtn:instantiate()
    self.saveRadiusBtn.backgroundColor = { r = 0.12, g = 0.34, b = 0.56, a = 0.96 }
    self.saveRadiusBtn.borderColor = { r = 0.38, g = 0.74, b = 0.98, a = 1.0 }
    addInfo(self.saveRadiusBtn)

    self.resetBtn = ISButton:new(pad + 108, self.height - 36, 96, 24, "Resetar", self, function()
        LivingWorldNPC.resetNpcState(self.npcId)
        self:refreshStatusLabels()
    end)
    self.resetBtn:initialise()
    self.resetBtn:instantiate()
    self.resetBtn.backgroundColor = { r = 0.52, g = 0.34, b = 0.10, a = 0.96 }
    self.resetBtn.borderColor = { r = 0.94, g = 0.70, b = 0.28, a = 1.0 }
    addInfo(self.resetBtn)

    self.killBtn = ISButton:new(pad + 216, self.height - 36, 96, 24, "Matar NPC", self, function()
        LivingWorldNPC.killNpc(self.npcId)
    end)
    self.killBtn:initialise()
    self.killBtn:instantiate()
    self.killBtn.backgroundColor = { r = 0.48, g = 0.12, b = 0.12, a = 0.96 }
    self.killBtn.borderColor = { r = 0.85, g = 0.30, b = 0.30, a = 1.0 }
    addInfo(self.killBtn)

    self.zombifyBtn = ISButton:new(pad + 324, self.height - 36, 96, 24, "Zumbificar", self, function()
        LivingWorldNPC.zombifyNpc(self.npcId)
    end)
    self.zombifyBtn:initialise()
    self.zombifyBtn:instantiate()
    self.zombifyBtn.backgroundColor = { r = 0.24, g = 0.42, b = 0.16, a = 0.96 }
    self.zombifyBtn.borderColor = { r = 0.56, g = 0.88, b = 0.36, a = 1.0 }
    addInfo(self.zombifyBtn)

    -- ===== ABA HABILIDADES (fundo preto, colapsavel, quadrados alinhados a direita, estilo PZ) =====
    self.collapsedGroups = self.collapsedGroups or {}
    local skList = ISScrollingListBox:new(pad, contentTop, self.width - pad * 2, self.height - contentTop - 44)
    skList:initialise()
    skList:instantiate()
    skList.itemheight = 28
    skList.font = UIFont.Small
    skList.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.98 }
    skList.borderColor = { r = 0.22, g = 0.22, b = 0.25, a = 0.9 }
    local winRef = self
    skList.doDrawItem = function(listSelf, y, item)
        local row = item.item
        local rowH = listSelf.itemheight
        listSelf:drawRect(0, y, listSelf:getWidth(), rowH, 1.0, 0.0, 0.0, 0.0)
        if row.isHeader then
            -- Icone de colapso 20x20 com seta triangular centralizada pixel a pixel
            local boxSz = 20
            local iconX = 8
            local iconY = y + math.floor((rowH - boxSz) / 2)
            listSelf:drawRect(iconX, iconY, boxSz, boxSz, 0.95, 0.05, 0.05, 0.06)
            listSelf:drawRectBorder(iconX, iconY, boxSz, boxSz, 0.95, 0.72, 0.72, 0.76)
            local cx = iconX + math.floor(boxSz / 2)
            local cy = iconY + math.floor(boxSz / 2)
            if row.collapsed then
                -- Triangulo apontando para a direita (>)
                for step = 0, 4 do
                    local h = 9 - step * 2
                    listSelf:drawRect(cx - 2 + step, cy - math.floor(h / 2), 1, h, 0.98, 0.94, 0.94, 0.96)
                end
            else
                -- Triangulo apontando para baixo (v)
                for step = 0, 4 do
                    local w = 9 - step * 2
                    listSelf:drawRect(cx - math.floor(w / 2), cy - 2 + step, w, 1, 0.98, 0.94, 0.94, 0.96)
                end
            end
            listSelf:drawText(row.label, iconX + boxSz + 10, y + math.floor((rowH - 14) / 2), 0.96, 0.96, 0.98, 1.0, UIFont.Small)
            -- Linha fina sutil abaixo do cabecalho
            listSelf:drawRect(6, y + rowH - 1, listSelf:getWidth() - 18, 1, 0.55, 0.35, 0.35, 0.38)
        else
            local skills = LivingWorldNPC.getNpcSkills(winRef.npcId) or {}
            local lvl = math.max(0, math.min(10, tonumber(skills[row.skill]) or 0))
            local prog = (type(LivingWorldNPC.getNpcSkillProgress) == "function")
                and LivingWorldNPC.getNpcSkillProgress(winRef.npcId, row.skill)
                or nil
            local txtColor = (lvl > 0) and 0.95 or 0.55
            listSelf:drawText(row.skill, 36, y + math.floor((rowH - 14) / 2), txtColor, txtColor, txtColor, 1.0, UIFont.Small)

            -- 10 quadrados perfeitos (altura do texto) alinhados na direita da janela
            local boxSize = 14
            local gap = 3
            local totalW = 10 * boxSize + 9 * gap
            local rightMargin = 20
            local barX = listSelf:getWidth() - rightMargin - totalW
            if prog then
                local xpTxt = prog.isMax and "MAX" or (tostring(prog.xp) .. "/" .. tostring(prog.nextLevelXp) .. " XP")
                local xr = prog.isMax and 0.45 or 0.68
                local xg = prog.isMax and 0.92 or 0.74
                local xb = prog.isMax and 0.60 or 0.82
                local tm = getTextManager and getTextManager() or nil
                local xpW = (tm and type(tm.MeasureStringX) == "function") and tm:MeasureStringX(UIFont.Small, xpTxt) or (#xpTxt * 7)
                listSelf:drawText(xpTxt, barX - xpW - 10, y + math.floor((rowH - 14) / 2), xr, xg, xb, 0.95, UIFont.Small)
            end
            local boxY = y + math.floor((rowH - boxSize) / 2)
            for bIdx = 1, 10 do
                local bx = barX + (bIdx - 1) * (boxSize + gap)
                if bIdx <= lvl then
                    listSelf:drawRect(bx, boxY, boxSize, boxSize, 0.98, 0.90, 0.72, 0.25)
                else
                    listSelf:drawRect(bx, boxY, boxSize, boxSize, 0.90, 0.04, 0.04, 0.05)
                end
                listSelf:drawRectBorder(bx, boxY, boxSize, boxSize, 0.85, 0.42, 0.42, 0.46)
            end
        end
        return y + rowH
    end
    skList.onMouseUp = function(listSelf, x, y)
        ISScrollingListBox.onMouseUp(listSelf, x, y)
        local rowIdx = listSelf:rowAt(x, y)
        local item = rowIdx and listSelf.items and listSelf.items[rowIdx] or nil
        if item and item.item and item.item.isHeader then
            local hdr = item.item.label
            winRef.collapsedGroups[hdr] = not (winRef.collapsedGroups[hdr] == true)
            winRef:rebuildSkillList()
        end
    end
    self.skList = skList
    self:rebuildSkillList()
    self:addChild(skList)
    table.insert(self.skillControls, skList)

    -- ===== ABA SAUDE (silhueta PZ + barra vertical + apenas partes feridas empilhadas) =====
    local function addHealth(widget)
        self:addChild(widget)
        table.insert(self.healthControls, widget)
    end

    local hx = 184
    local hy = contentTop + 4
    local stateTitle = ISLabel:new(hx, hy, 18, "Estado Geral do Corpo", 0.94, 0.94, 0.96, 1.0, UIFont.Small, true)
    stateTitle:initialise()
    addHealth(stateTitle)
    hy = hy + 20

    self.healthSummaryLbl = ISLabel:new(hx, hy, 18, "OK", 0.95, 0.62, 0.68, 1.0, UIFont.Small, true)
    self.healthSummaryLbl:initialise()
    addHealth(self.healthSummaryLbl)
    hy = hy + 26

    local woundBox = ISScrollingListBox:new(hx, hy, self.width - hx - pad, self.height - hy - 44)
    woundBox:initialise()
    woundBox:instantiate()
    woundBox.itemheight = 58
    woundBox.font = UIFont.Small
    woundBox.drawBorder = false
    woundBox.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.0 }
    woundBox.doDrawItem = function(listSelf, y, item)
        local entry = item.item
        local wList = entry.wounds or {}
        local boxH = 26 + (#wList * 20) + 8
        local stepH = boxH + 6
        listSelf:drawRect(0, y, listSelf:getWidth() - 10, boxH, 0.92, 0.14, 0.14, 0.16)
        listSelf:drawRectBorder(0, y, listSelf:getWidth() - 10, boxH, 0.45, 0.35, 0.35, 0.40)
        listSelf:drawText(entry.part, 10, y + 6, 0.96, 0.96, 0.98, 1.0, UIFont.Small)
        for i, w in ipairs(wList) do
            local r, g, b = getWoundTint(w)
            local line = "- " .. tostring(w.kind or "Ferimento")
            if w.causedInfection then
                line = line .. " [INFECTADO]"
            end
            listSelf:drawText(line, 16, y + 27 + (i - 1) * 20, r, g, b, 1.0, UIFont.Small)
        end
        return y + stepH
    end
    self.woundListBox = woundBox
    addHealth(woundBox)

    self.healBtn = ISButton:new(pad, self.height - 36, 120, 24, "Curar Tudo", self, function()
        LivingWorldNPC.healNpc(self.npcId)
        self:refreshStatusLabels()
    end)
    self.healBtn:initialise()
    self.healBtn:instantiate()
    self.healBtn.backgroundColor = { r = 0.14, g = 0.44, b = 0.24, a = 0.96 }
    self.healBtn.borderColor = { r = 0.42, g = 0.88, b = 0.54, a = 1.0 }
    addHealth(self.healBtn)

    -- ===== ABA TEMPERATURA =====
    local function addTemp(widget)
        self:addChild(widget)
        table.insert(self.tempControls, widget)
    end
    local tx = 166
    local ty = contentTop + 12
    local tTitle = ISLabel:new(tx, ty, 18, "Temperatura do NPC", 0.96, 0.96, 0.98, 1.0, UIFont.Medium, true)
    tTitle:initialise()
    addTemp(tTitle)
    ty = ty + 30

    self.tempBodyLbl = ISLabel:new(tx, ty, 18, "", 0.35, 0.90, 0.45, 1.0, UIFont.Small, true)
    self.tempBodyLbl:initialise()
    addTemp(self.tempBodyLbl)
    ty = ty + 24

    self.tempAmbLbl = ISLabel:new(tx, ty, 18, "", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    self.tempAmbLbl:initialise()
    addTemp(self.tempAmbLbl)
    ty = ty + 24

    self.tempInsLbl = ISLabel:new(tx, ty, 18, "", 0.78, 0.84, 0.92, 1.0, UIFont.Small, true)
    self.tempInsLbl:initialise()
    addTemp(self.tempInsLbl)
    ty = ty + 28

    self.tempStatusLbl = ISLabel:new(tx, ty, 18, "", 0.35, 0.90, 0.45, 1.0, UIFont.Small, true)
    self.tempStatusLbl:initialise()
    addTemp(self.tempStatusLbl)
    ty = ty + 24

    self.tempPenaltyLbl = ISLabel:new(tx, ty, 18, "", 0.90, 0.80, 0.56, 1.0, UIFont.Small, true)
    self.tempPenaltyLbl:initialise()
    addTemp(self.tempPenaltyLbl)
    ty = ty + 36

    local tNote = ISLabel:new(tx, ty, 16, "Sem roupas = sem isolamento termico.", 0.65, 0.70, 0.78, 1.0, UIFont.Small, true)
    tNote:initialise()
    addTemp(tNote)

    -- ===== ABA MAPA (multiplos mapas estilizados em memoria com graficos do jogo) =====
    local function addMapCtrl(widget)
        self:addChild(widget)
        table.insert(self.mapControls, widget)
    end
    self.mapMode = self.mapMode or "combined"
    self.mapModeButtons = {}
    local modes = (LivingNpcMapPrint and LivingNpcMapPrint.MAP_MODES) or {
        { id = "combined", label = "Combinado" },
        { id = "render",   label = "Renderizacao" },
        { id = "zombies",  label = "Zumbis" },
        { id = "items",    label = "Itens" },
    }
    for _, m in ipairs(modes) do
        local mId = m.id
        local mBtn = ISButton:new(pad, contentTop, 100, 22, m.label, self, function()
            self:setMapMode(mId)
        end)
        mBtn:initialise()
        mBtn:instantiate()
        addMapCtrl(mBtn)
        self.mapModeButtons[mId] = mBtn
    end

    local defRes = (LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RESOLUTION) or 560
    local defRad = (LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RADIUS) or 14

    self.mapResLbl = ISLabel:new(pad, contentTop + 31, 18, "Resolucao (px):", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.mapResLbl:initialise()
    addMapCtrl(self.mapResLbl)

    self.mapResEntry = ISTextEntryBox:new(tostring(defRes), pad + 96, contentTop + 28, 60, 22)
    self.mapResEntry:initialise()
    self.mapResEntry:instantiate()
    self.mapResEntry:setOnlyNumbers(true)
    self.mapResEntry.onCommandEntered = function()
        self:refreshMapTab(true)
    end
    addMapCtrl(self.mapResEntry)

    self.mapRadiusLbl = ISLabel:new(pad + 168, contentTop + 31, 18, "Raio (blocos):", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.mapRadiusLbl:initialise()
    addMapCtrl(self.mapRadiusLbl)

    self.mapRadiusEntry = ISTextEntryBox:new(tostring(defRad), pad + 260, contentTop + 28, 48, 22)
    self.mapRadiusEntry:initialise()
    self.mapRadiusEntry:instantiate()
    self.mapRadiusEntry:setOnlyNumbers(true)
    self.mapRadiusEntry.onCommandEntered = function()
        self:refreshMapTab(true)
    end
    addMapCtrl(self.mapRadiusEntry)

    self.mapResetPanBtn = ISButton:new(self.width - pad - 96, contentTop + 28, 96, 22, "Centralizar", self, function()
        if self.mapCanvas then
            self.mapCanvas:resetPan()
        end
    end)
    self.mapResetPanBtn:initialise()
    self.mapResetPanBtn:instantiate()
    self.mapResetPanBtn.backgroundColor = { r = 0.14, g = 0.18, b = 0.24, a = 0.96 }
    self.mapResetPanBtn.borderColor = { r = 0.40, g = 0.48, b = 0.58, a = 0.95 }
    addMapCtrl(self.mapResetPanBtn)

    self.mapCanvas = MapCanvasPanel:new(pad, contentTop + 56, 460, 460)
    self.mapCanvas:initialise()
    self.mapCanvas:instantiate()
    addMapCtrl(self.mapCanvas)

    self.mapMetaLbl = ISLabel:new(pad, self.height - 88, 16, "", 0.88, 0.92, 0.98, 1.0, UIFont.Small, true)
    self.mapMetaLbl:initialise()
    addMapCtrl(self.mapMetaLbl)

    self.mapFileLbl = ISLabel:new(pad, self.height - 71, 16, "", 0.56, 0.88, 0.98, 1.0, UIFont.Small, true)
    self.mapFileLbl:initialise()
    addMapCtrl(self.mapFileLbl)

    self.mapLegendLbl = ISLabel:new(pad, self.height - 54, 14, "", 0.66, 0.70, 0.78, 1.0, UIFont.Small, true)
    self.mapLegendLbl:initialise()
    addMapCtrl(self.mapLegendLbl)

    self.mapCaptureBtn = ISButton:new(pad, self.height - 36, 120, 24, "Tirar Print", self, function()
        self:refreshMapTab(true)
    end)
    self.mapCaptureBtn:initialise()
    self.mapCaptureBtn:instantiate()
    self.mapCaptureBtn.backgroundColor = { r = 0.12, g = 0.36, b = 0.58, a = 0.96 }
    self.mapCaptureBtn.borderColor = { r = 0.42, g = 0.78, b = 0.98, a = 1.0 }
    addMapCtrl(self.mapCaptureBtn)

    -- Botao fechar comum
    self.closeBtn = ISButton:new(self.width - pad - 96, self.height - 36, 96, 24, "Fechar", self, function()
        self:close()
    end)
    self.closeBtn:initialise()
    self.closeBtn:instantiate()
    self.closeBtn.backgroundColor = { r = 0.18, g = 0.20, b = 0.25, a = 0.96 }
    self.closeBtn.borderColor = { r = 0.52, g = 0.56, b = 0.64, a = 1.0 }
    self:addChild(self.closeBtn)

    self:layoutBottomButtons(self.width, self.height)
    self:refreshStatusLabels()
    self:switchTab("info")
end

function DetailsWindow:onFollowToggle(index, selected)
    LivingWorldNPC.setFollowOrder(self.npcId, selected == true)
end

function DetailsWindow:onImmortalToggle(index, selected)
    LivingWorldNPC.setNpcImmortal(self.npcId, selected == true)
end

function DetailsWindow:onCombatToggle(index, selected)
    LivingWorldNPC.setNpcCombatEnabled(self.npcId, selected == true)
end

function DetailsWindow:onHostileToggle(index, selected)
    LivingWorldNPC.setNpcForceHostile(self.npcId, selected == true)
end

function DetailsWindow:onRestToggle(index, selected)
    LivingWorldNPC.setNpcResting(self.npcId, selected == true)
end

function DetailsWindow:onInfectToggle(index, selected)
    LivingWorldNPC.setNpcCanBeInfected(self.npcId, selected == true)
end

function DetailsWindow:onEatToCureToggle(index, selected)
    LivingWorldNPC.setNpcEatToCureEnabled(self.npcId, selected == true)
end

function DetailsWindow:onSaveAll()
    local chase = self.chaseRadiusEntry and LivingWorldNPC.setNpcChaseSafeRadius(self.npcId, self.chaseRadiusEntry:getText()) or LivingWorldNPC.getNpcChaseSafeRadius(self.npcId)
    local idle = self.idleRadiusEntry and LivingWorldNPC.setNpcIdleSafeRadius(self.npcId, self.idleRadiusEntry:getText()) or LivingWorldNPC.getNpcIdleSafeRadius(self.npcId)
    local wander = self.wanderRadiusEntry and LivingWorldNPC.setNpcWanderRadius(self.npcId, self.wanderRadiusEntry:getText()) or LivingWorldNPC.getNpcWanderRadius(self.npcId)
    local restR = self.restRadiusEntry and LivingWorldNPC.setNpcRestRadius(self.npcId, self.restRadiusEntry:getText()) or LivingWorldNPC.getNpcRestRadius(self.npcId)
    local zChance = self.zombieSwitchEntry and LivingWorldNPC.setZombieChangeTargetChance(self.npcId, self.zombieSwitchEntry:getText()) or LivingWorldNPC.getZombieChangeTargetChance(self.npcId)

    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if s then
        if self.trustSlider then
            s.trustScore = math.max(0.0, math.min(1.0, tonumber(self.trustSlider.value) or s.trustScore or 0.5))
        end
        if self.friendSlider then
            s.friendshipScore = math.max(0.0, math.min(1.0, tonumber(self.friendSlider.value) or s.friendshipScore or 0.5))
        end
        if self.romanceSlider then
            s.romanceScore = ((tonumber(s.age) or 30) < 18) and 0.0
                or math.max(0.0, math.min(1.0, tonumber(self.romanceSlider.value) or s.romanceScore or 0.0))
        end

        if self.followBox then s.order = self.followBox:isSelected(1) and "Seguindo" or "Aguardando" end
        if self.immortalBox then
            s.immortal = (self.immortalBox:isSelected(1) == true)
            LivingWorldNPC.immortalState[self.npcId] = s.immortal
        end
        if self.combatBox then s.combatEnabled = (self.combatBox:isSelected(1) == true) end
        if self.hostileBox then s.forceHostile = (self.hostileBox:isSelected(1) == true) end
        if self.restBox then s.resting = (self.restBox:isSelected(1) == true) end
        if self.infectBox then s.canBeInfected = (self.infectBox:isSelected(1) == true) end
        if self.eatToCureBox then s.eatToCure = (self.eatToCureBox:isSelected(1) == true) end

        local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
        if ch and not ch:isDead() then
            s.worldPos = {
                x = tonumber(ch:getX()) or 0,
                y = tonumber(ch:getY()) or 0,
                z = math.floor((tonumber(ch:getZ()) or 0) + 0.5),
                active = true
            }
            if type(LivingWorldNPC.saveNpcInventory) == "function" then
                LivingWorldNPC.saveNpcInventory(ch, self.npcId)
            end
        end
        LivingSurvivorData.markLocalStatusEdit(self.npcId)
        if type(LivingSurvivorData.refreshEnumLabels) == "function" then
            LivingSurvivorData.refreshEnumLabels(s, true)
        end
        LivingSurvivorData.syncToSave(s)
        LivingBridgeClient.sendStatusUpdate(self.npcId, s.trustScore, s.friendshipScore, s.romanceScore)
    end

    self:refreshStatusLabels()
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if player and type(player.Say) == "function" then
        pcall(player.Say, player, string.format("NPC salvo (fuga=%dm | calma=%dm | vagar=%dm | descanso=%dm | troca=%d%%).", chase, idle, wander, restR, math.floor(zChance * 100 + 0.5)))
    end
end

function DetailsWindow:onSaveWanderRadius()
    return self:onSaveAll()
end

function DetailsWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if self.npcId and LivingNpcDetailsUI.windows[self.npcId] == self then
        LivingNpcDetailsUI.windows[self.npcId] = nil
    end
    local nextWin = nil
    for _, w in pairs(LivingNpcDetailsUI.windows) do
        nextWin = w
        break
    end
    if LivingNpcDetailsUI.window == self then
        LivingNpcDetailsUI.window = nextWin
    end
    if not nextWin then
        LivingNpcDetailsUI.releaseCursorGuard()
        if LivingNpcDetailsUI._relockViewpointOnClose then
            LivingNpcDetailsUI._relockViewpointOnClose = nil
            local qol = rawget(_G, "ViewpointQOL")
            if type(qol) == "table" and type(qol.lockMouse) == "function" then
                pcall(qol.lockMouse)
            end
        end
    end
end

function DetailsWindow:new(x, y, width, height, npcId)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.npcId = npcId
    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    local winNick = (s and type(s.nickname) == "string" and s.nickname ~= "") and (" [" .. s.nickname .. "]") or ""
    o.title = "Inspecionar NPC - " .. tostring((s and s.fullname) or "Sobrevivente") .. winNick
    o.resizable = false
    o.pin = true
    o.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.96 }
    return o
end

function DetailsWindow:isDraggingStatusSlider()
    return (self.trustSlider and self.trustSlider.dragging == true)
        or (self.friendSlider and self.friendSlider.dragging == true)
        or (self.romanceSlider and self.romanceSlider.dragging == true)
end

function LivingNpcDetailsUI.isDraggingNpc(npcId)
    if not npcId or not LivingNpcDetailsUI.windows then return false end
    local win = LivingNpcDetailsUI.windows[npcId]
    return win and win:isVisible() and win:isDraggingStatusSlider()
end

function LivingNpcDetailsUI.refreshPanicIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win and win:isVisible() and type(win.refreshPanicWidgets) == "function" then
            win:refreshPanicWidgets()
        end
        return
    end
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() and type(win.refreshPanicWidgets) == "function" then
            win:refreshPanicWidgets()
        end
    end
end

function LivingNpcDetailsUI.refreshIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win and win:isVisible() then
            win:refreshStatusLabels()
        end
        return
    end
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() then
            win:refreshStatusLabels()
        end
    end
end

function LivingNpcDetailsUI.closeIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win then
            pcall(function() win:close() end)
        end
        return
    end
    local snapshot = {}
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        table.insert(snapshot, win)
    end
    for _, win in ipairs(snapshot) do
        pcall(function() win:close() end)
    end
end

-- Marcador invisivel registrado no UIManager enquanto a janela do NPC esta aberta.
-- Mods de camera em 1a/3a pessoa (ex.: Viewpoint) verificam UIElement.Type em GamePopups
-- para liberar o cursor do mouse e pausar o giro da camera sem alterar o Type real da janela.
function LivingNpcDetailsUI.acquireCursorGuard()
    if LivingNpcDetailsUI._cursorGuard then
        pcall(function() LivingNpcDetailsUI._cursorGuard:setVisible(true) end)
        return
    end
    local guard = ISPanel:new(0, 0, 0, 0)
    guard.Type = "ISCharacterInfoWindow"
    guard.background = false
    guard.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    guard.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    guard:initialise()
    guard:instantiate()
    guard:setVisible(true)
    guard:addToUIManager()
    LivingNpcDetailsUI._cursorGuard = guard
    local qol = rawget(_G, "ViewpointQOL")
    if type(qol) == "table" and type(qol.isViewpointActive) == "function" then
        local okAct, act = pcall(qol.isViewpointActive)
        if okAct and act == true then
            local wasCaptured = true
            if type(qol.isLookCaptured) == "function" then
                local okCap, cap = pcall(qol.isLookCaptured)
                if okCap then wasCaptured = (cap == true) end
            end
            if wasCaptured then
                LivingNpcDetailsUI._relockViewpointOnClose = true
            end
            if type(qol.unlockMouse) == "function" then
                pcall(qol.unlockMouse)
            end
        end
    end
end

function LivingNpcDetailsUI.releaseCursorGuard()
    local guard = LivingNpcDetailsUI._cursorGuard
    LivingNpcDetailsUI._cursorGuard = nil
    if guard then
        pcall(function()
            guard:setVisible(false)
            guard:removeFromUIManager()
        end)
    end
end

function LivingNpcDetailsUI.open(npcId)
    if not npcId then return end
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}

    local existing = LivingNpcDetailsUI.windows[npcId]
    if existing and existing:isVisible() then
        existing:refreshStatusLabels()
        LivingNpcDetailsUI.acquireCursorGuard()
        existing:bringToTop()
        LivingNpcDetailsUI.window = existing
        return existing
    end

    local openCount = 0
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() then
            openCount = openCount + 1
        end
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w = 580
    local h = 612
    local offset = (openCount % 6) * 28
    local x = math.max(10, math.min(sw - w - 10, math.floor((sw - w) / 2) + offset))
    local y = math.max(10, math.min(sh - h - 10, math.floor((sh - h) / 2) + offset))

    local win = DetailsWindow:new(x, y, w, h, npcId)
    win:initialise()
    win:addToUIManager()
    win:setVisible(true)
    LivingNpcDetailsUI.windows[npcId] = win
    LivingNpcDetailsUI.window = win
    LivingNpcDetailsUI.acquireCursorGuard()
    win:bringToTop()
    return win
end

return LivingNpcDetailsUI
