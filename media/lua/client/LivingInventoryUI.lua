--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingInventoryUI.lua
    Descricao: Janela Interativa de Inventario & Troca de Itens (Dar e Receber Itens)
               + Sistema de Vida (Saude / Curar Ferimentos), Fome e Sede para TODOS os
               personagens (Clementine, Kenny, Glenn Rhee, Maggie Greene e Rick Grimes).
--]]

require "LivingJSON"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "LivingSurvivorData"
require "LivingQuestState"
require "LivingWorldNPC"

LivingInventoryUI = ISCollapsableWindow:derive("LivingInventoryUI")
LivingInventoryUI.instance = nil

function LivingInventoryUI:initialise()
    ISCollapsableWindow.initialise(self)
    self.resizable = false
    self.backgroundColor = { r = 0.07, g = 0.08, b = 0.11, a = 0.96 }
    self.borderColor = { r = 0.30, g = 0.36, b = 0.45, a = 1.0 }
    self:updateWindowTitle()
end

function LivingInventoryUI:updateWindowTitle()
    local sName = (self.survivor and self.survivor.fullname) or "Clarice"
    self:setTitle(LivingFixText(("Invent" .. string.char(225) .. "rio e Cuidados - ") .. sName))
end

function LivingInventoryUI:styleButton(btn, r, g, b)
    btn.font = UIFont.Small
    btn.backgroundColor = { r = r or 0.14, g = g or 0.24, b = b or 0.34, a = 0.96 }
    btn.backgroundColorMouseOver = {
        r = math.min(1.0, (r or 0.14) + 0.10),
        g = math.min(1.0, (g or 0.24) + 0.12),
        b = math.min(1.0, (b or 0.34) + 0.14),
        a = 1.0
    }
    btn.borderColor = {
        r = math.min(1.0, (r or 0.14) + 0.28),
        g = math.min(1.0, (g or 0.24) + 0.32),
        b = math.min(1.0, (b or 0.34) + 0.36),
        a = 1.0
    }
end

function LivingInventoryUI:getNeedColor(val)
    local v = tonumber(val) or 35
    if v < 35 then
        return 0.35, 0.90, 0.45
    elseif v < 68 then
        return 0.95, 0.82, 0.30
    else
        return 0.98, 0.35, 0.35
    end
end

function LivingInventoryUI:getHealthColor(hp)
    local v = tonumber(hp) or 90
    if v >= 75 then
        return 0.35, 0.92, 0.48
    elseif v >= 45 then
        return 0.96, 0.80, 0.28
    else
        return 1.0, 0.32, 0.32
    end
end

function LivingInventoryUI:resolveTargetChar()
    local sId = (self.survivor and self.survivor.id) or "survivor_clementine_01"
    if LivingWorldNPC and type(LivingWorldNPC.findSurvivorChar) == "function" then
        local found = LivingWorldNPC.findSurvivorChar(sId)
        if found and not found:isDead() then
            self.npcChar = found
            return found
        end
    end
    if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
        self.npcChar = LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or self.npcChar
    elseif LivingWorldNPC and LivingWorldNPC.findExistingCompanion then
        self.npcChar = LivingWorldNPC.findExistingCompanion(sId) or self.npcChar
    end
    return self.npcChar
end

function LivingInventoryUI:switchTargetSurvivor(survivorId)
    local sId = survivorId or "survivor_clementine_01"
    local targetS = LivingSurvivorData.getOrCreateSurvivor(sId)
    self.survivor = targetS
    self.npcChar = nil
    self:resolveTargetChar()
    self:updateWindowTitle()
    self:updateCharacterSwitchButtons()
    self:refreshInventoryLists()
end

function LivingInventoryUI:createChildren()
    ISCollapsableWindow.createChildren(self)

    local titleH = self:titleBarHeight()
    local pad = 12
    local curY = titleH + 6
    local contentW = self.width - (pad * 2)

    -- 1. Barra de Selecao Rapida de Personagens (Todos os 5 personagens: Clem, Kenny, Glenn, Maggie, Rick)
    self.charSwitchButtons = {}
    local allChars = {
        { id = "survivor_clementine_01", label = "Clarice" },
        { id = "survivor_kenny_01",      label = "Frank" },
        { id = "survivor_glenn_01",      label = "Daniel" },
        { id = "survivor_maggie_01",     label = "Hannah" },
        { id = "survivor_rick_01",       label = "Marcus Vance" }
    }
    local gap = 6
    local eachW = math.floor((contentW - (gap * (#allChars - 1))) / #allChars)
    for idx, ch in ipairs(allChars) do
        local bx = pad + (idx - 1) * (eachW + gap)
        local bw = (idx == #allChars) and (pad + contentW - bx) or eachW
        local btn = ISButton:new(bx, curY, bw, 24, LivingFixText(ch.label), self, function(ui)
            ui:switchTargetSurvivor(ch.id)
        end)
        btn:initialise()
        btn:instantiate()
        self:styleButton(btn, 0.13, 0.16, 0.22)
        self:addChild(btn)
        self.charSwitchButtons[ch.id] = btn
    end

    curY = curY + 30

    -- 2. Painel de Status de Vida (Saude), Fome e Sede do Personagem
    self.statusPanelY = curY
    self.statusPanelH = 68
    curY = curY + self.statusPanelH + 8

    -- 3. Botoes Rapidos de Cuidado (Agua, Comida, Curar Vida do Personagem, Pedir Curativo p/ Jogador)
    local careGap = 6
    local careW = math.floor((contentW - (careGap * 3)) / 4)
    local careH = 27

    self.btnGiveWater = ISButton:new(pad, curY, careW, careH, LivingFixText(("Dar " .. string.char(193) .. "gua (-Sede)")), self, function(ui)
        ui:onQuickCare("WATER")
    end)
    self.btnGiveWater:initialise()
    self.btnGiveWater:instantiate()
    self:styleButton(self.btnGiveWater, 0.10, 0.34, 0.48)
    self:addChild(self.btnGiveWater)

    self.btnGiveFood = ISButton:new(pad + careW + careGap, curY, careW, careH, LivingFixText("Dar Comida (-Fome)"), self, function(ui)
        ui:onQuickCare("FOOD")
    end)
    self.btnGiveFood:initialise()
    self.btnGiveFood:instantiate()
    self:styleButton(self.btnGiveFood, 0.38, 0.28, 0.10)
    self:addChild(self.btnGiveFood)

    self.btnHealSurvivor = ISButton:new(pad + (careW + careGap) * 2, curY, careW, careH, LivingFixText("Tratar Vida (+Sa" .. string.char(250) .. "de)"), self, function(ui)
        ui:onQuickCare("HEAL_NPC")
    end)
    self.btnHealSurvivor:initialise()
    self.btnHealSurvivor:instantiate()
    self:styleButton(self.btnHealSurvivor, 0.14, 0.42, 0.24)
    self:addChild(self.btnHealSurvivor)

    local lastCareW = pad + contentW - (pad + (careW + careGap) * 3)
    self.btnHealPlayer = ISButton:new(pad + (careW + careGap) * 3, curY, lastCareW, careH, LivingFixText("Curar a Mim"), self, function(ui)
        ui:onQuickCare("HEAL_PLAYER")
    end)
    self.btnHealPlayer:initialise()
    self.btnHealPlayer:instantiate()
    self:styleButton(self.btnHealPlayer, 0.34, 0.16, 0.26)
    self:addChild(self.btnHealPlayer)

    curY = curY + careH + 26
    self.listsTopY = curY

    -- 4. Listas Duplas Lado a Lado: [Seu Inventario] <---> [Mochila do Personagem]
    local colGap = 14
    local colW = math.floor((contentW - colGap) / 2)
    local listH = 248

    self.playerList = ISScrollingListBox:new(pad, curY, colW, listH)
    self.playerList:initialise()
    self.playerList:instantiate()
    self.playerList.itemheight = 24
    self.playerList.selected = 1
    self.playerList.joypadParent = self
    self.playerList.font = UIFont.Small
    self.playerList.doDrawItem = self.drawInventoryListItem
    self.playerList.drawBorder = true
    self.playerList.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.95 }
    self.playerList.borderColor = { r = 0.24, g = 0.30, b = 0.38, a = 1.0 }
    self.playerList:setOnMouseDoubleClick(self, self.onGiveSelectedItem)
    self:addChild(self.playerList)

    local rightX = pad + colW + colGap
    self.npcList = ISScrollingListBox:new(rightX, curY, colW, listH)
    self.npcList:initialise()
    self.npcList:instantiate()
    self.npcList.itemheight = 24
    self.npcList.selected = 1
    self.npcList.joypadParent = self
    self.npcList.font = UIFont.Small
    self.npcList.doDrawItem = self.drawInventoryListItem
    self.npcList.drawBorder = true
    self.npcList.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.95 }
    self.npcList.borderColor = { r = 0.24, g = 0.38, b = 0.30, a = 1.0 }
    self.npcList:setOnMouseDoubleClick(self, self.onTakeSelectedItem)
    self:addChild(self.npcList)

    curY = curY + listH + 8

    -- 5. Botoes de Transferencia (Dar Item -> / <- Receber Item)
    self.btnGiveItem = ISButton:new(pad, curY, colW, 30, LivingFixText("Dar Item Selecionado ->"), self, function(ui)
        ui:onGiveSelectedItem()
    end)
    self.btnGiveItem:initialise()
    self.btnGiveItem:instantiate()
    self:styleButton(self.btnGiveItem, 0.14, 0.42, 0.26)
    self:addChild(self.btnGiveItem)

    self.btnTakeItem = ISButton:new(rightX, curY, colW, 30, LivingFixText("<- Receber / Pegar Item Selecionado"), self, function(ui)
        ui:onTakeSelectedItem()
    end)
    self.btnTakeItem:initialise()
    self.btnTakeItem:instantiate()
    self:styleButton(self.btnTakeItem, 0.16, 0.32, 0.48)
    self:addChild(self.btnTakeItem)

    self:updateCharacterSwitchButtons()
    self:refreshInventoryLists()
end

function LivingInventoryUI:drawInventoryListItem(y, item, alt)
    local a = 0.95
    if self.selected == item.index then
        self:drawRect(0, y, self:getWidth(), self.itemheight - 1, 0.45, 0.20, 0.55, 0.78)
    elseif alt then
        self:drawRect(0, y, self:getWidth(), self.itemheight - 1, 0.20, 0.12, 0.15, 0.20)
    end
    self:drawRectBorder(0, y, self:getWidth(), self.itemheight, 0.25, 0.3, 0.35, 0.4)

    local data = item.item or {}
    local tagColor = data.tagColor or { r = 0.75, g = 0.85, b = 0.95 }
    local label = LivingFixText(item.text or "")
    self:drawText(label, 8, y + 3, tagColor.r, tagColor.g, tagColor.b, a, self.font)
    return y + self.itemheight
end

function LivingInventoryUI:updateCharacterSwitchButtons()
    if not self.charSwitchButtons then return end
    local curId = (self.survivor and self.survivor.id) or "survivor_clementine_01"
    if curId == "survivor_elena_01" then curId = "survivor_clementine_01" end

    for sId, btn in pairs(self.charSwitchButtons) do
        if sId == curId then
            self:styleButton(btn, 0.14, 0.45, 0.26)
        else
            self:styleButton(btn, 0.12, 0.15, 0.20)
        end
    end
end

local function getCategoryTagAndColor(kind)
    if kind == "WATER" then
        return ("[" .. string.char(193) .. "gua] "), { r = 0.45, g = 0.88, b = 1.0 }
    elseif kind == "FOOD" then
        return "[Comida] ", { r = 1.0, g = 0.84, b = 0.42 }
    elseif kind == "MEDICAL" then
        return ("[M" .. string.char(233) .. "dico] "), { r = 0.48, g = 0.98, b = 0.58 }
    elseif kind == "WEAPON" then
        return "[Arma] ", { r = 1.0, g = 0.55, b = 0.48 }
    elseif kind == "AMMO" then
        return ("[Muni" .. string.char(231, 227) .. "o] "), { r = 0.95, g = 0.72, b = 0.38 }
    elseif kind == "BOOK" then
        return "[Livro/VHS] ", { r = 0.78, g = 0.72, b = 1.0 }
    elseif kind == "TOOL" then
        return "[Equip.] ", { r = 0.75, g = 0.90, b = 0.85 }
    end
    return "[Item] ", { r = 0.88, g = 0.90, b = 0.92 }
end

function LivingInventoryUI:refreshInventoryLists()
    if not self.playerList or not self.npcList then return end

    local prevPlayerSel = self.playerList.selected or 1
    local prevNpcSel = self.npcList.selected or 1

    self.playerList:clear()
    self.npcList:clear()

    local p = getPlayer()
    local char = self:resolveTargetChar()
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()

    -- 1. Preenche lista de itens do Jogador
    if p and type(p.getInventory) == "function" then
        local inv = p:getInventory()
        local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
        if items and type(items.size) == "function" and type(items.get) == "function" then
            local pPrim = type(p.getPrimaryHandItem) == "function" and p:getPrimaryHandItem() or nil
            local pSec = type(p.getSecondaryHandItem) == "function" and p:getSecondaryHandItem() or nil
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it then
                    local itCat = (type(it.getCategory) == "function" and tostring(it:getCategory() or "")) or ""
                    local isWorn = (type(p.isEquippedClothing) == "function" and p:isEquippedClothing(it) == true)
                        or (type(it.isEquipped) == "function" and it:isEquipped() == true and itCat == "Clothing")
                    if not isWorn then
                        local kind = (LivingQuestState and LivingQuestState.classifyTransferItem and LivingQuestState.classifyTransferItem(it)) or "OTHER"
                        local tag, col = getCategoryTagAndColor(kind)
                        local dName = (type(it.getDisplayName) == "function" and it:getDisplayName())
                            or (type(it.getName) == "function" and it:getName())
                            or "Item"
                        local eqSuffix = ((pPrim == it or pSec == it) and " (Em M" .. string.char(227) .. "os)") or ""
                        self.playerList:addItem(LivingFixText(tag .. tostring(dName) .. eqSuffix), {
                            invItem = it,
                            kind = kind,
                            tagColor = col
                        })
                    end
                end
            end
        end
    end

    -- 2. Preenche lista de itens na Mochila do Personagem (sincronizando com o corpo 3D ou lista salva)
    if char and type(char.isDead) == "function" and not char:isDead() and type(char.getInventory) == "function" then
        if LivingQuestState and LivingQuestState.ensureSurvivorInventoryPopulated then
            LivingQuestState.ensureSurvivorInventoryPopulated(s, char)
        end
        local cInv = char:getInventory()
        local cItems = cInv and type(cInv.getItems) == "function" and cInv:getItems() or nil
        if cItems and type(cItems.size) == "function" and type(cItems.get) == "function" then
            local prim = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
            for i = 0, cItems:size() - 1 do
                local it = cItems:get(i)
                if it then
                    local kind = (LivingQuestState and LivingQuestState.classifyTransferItem and LivingQuestState.classifyTransferItem(it)) or "OTHER"
                    local tag, col = getCategoryTagAndColor(kind)
                    local dName = (type(it.getDisplayName) == "function" and it:getDisplayName())
                        or (type(it.getName) == "function" and it:getName())
                        or "Item"
                    local eqTag = (prim == it) and " [Equipado]" or ""
                    self.npcList:addItem(LivingFixText(tag .. tostring(dName) .. eqTag), {
                        invItem = it,
                        kind = kind,
                        tagColor = col
                    })
                end
            end
        end
    else
        local savedList = (s and type(s.savedInventory) == "table" and s.savedInventory) or nil
        if not savedList or #savedList == 0 then
            local sId = (s and s.id) or "survivor_clementine_01"
            if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
                savedList = {
                    { fullType = "Base.WalkieTalkie3", name = "Walkie-Talkie (102.2 MHz)", kind = "TOOL" },
                    { fullType = "Base.Bandage", name = "Atadura / Curativo", kind = "MEDICAL" },
                    { fullType = "Base.Bandage", name = "Atadura / Curativo", kind = "MEDICAL" },
                    { fullType = "Base.AlcoholWipes", name = "Len" .. string.char(231) .. "os com " .. string.char(193) .. "lcool", kind = "MEDICAL" },
                    { fullType = "Base.WaterBottle", name = "Garrafa de " .. string.char(193) .. "gua", kind = "WATER" },
                    { fullType = "Base.Crisps", name = "Pacote de Salgadinhos", kind = "FOOD" },
                    { fullType = "Base.BallPeenHammer", name = "Martelo", kind = "WEAPON" }
                }
            else
                savedList = {
                    { fullType = "Base.WalkieTalkie4", name = "Walkie-Talkie T" .. string.char(225) .. "tico", kind = "TOOL" },
                    { fullType = "Base.Bandage", name = "Atadura", kind = "MEDICAL" },
                    { fullType = "Base.WaterBottle", name = "Garrafa de " .. string.char(193) .. "gua", kind = "WATER" },
                    { fullType = "Base.CannedBeans", name = "Feij" .. string.char(227) .. "o Enlatado", kind = "FOOD" }
                }
            end
            if s then s.savedInventory = savedList end
        end
        for _, entry in ipairs(savedList) do
            local tag, col = getCategoryTagAndColor(entry.kind or "OTHER")
            self.npcList:addItem(LivingFixText(tag .. tostring(entry.name or entry.fullType or "Item")), {
                savedEntry = entry,
                kind = entry.kind or "OTHER",
                tagColor = col
            })
        end
    end

    if #self.playerList.items > 0 then
        self.playerList.selected = math.max(1, math.min(prevPlayerSel, #self.playerList.items))
    end
    if #self.npcList.items > 0 then
        self.npcList.selected = math.max(1, math.min(prevNpcSel, #self.npcList.items))
    end
end

function LivingInventoryUI:checkProximityBeforeTrade()
    local p = getPlayer()
    local char = self:resolveTargetChar()
    local sName = (self.survivor and self.survivor.fullname) or "Clarice"
    if not p then return false, nil end
    if char and type(char.isDead) == "function" and not char:isDead() then
        local dist = math.sqrt((p:getX() - char:getX())^2 + (p:getY() - char:getY())^2)
        if dist > 16.0 then
            self.lastFeedback = LivingFixText(("Voc" .. string.char(234) .. " est" .. string.char(225) .. " longe de ") .. sName .. " (" .. tostring(math.floor(dist)) .. "m)! Aproxime-se (<= 16m) para trocar itens.")
            LivingPlayerSay(p, self.lastFeedback)
            return false, nil
        end
        return true, char
    end
    -- Se o personagem ainda nao estiver carregado no chunk 3D, permite trocar usando o inventario sincronizado!
    return true, nil
end

function LivingInventoryUI:onGiveSelectedItem()
    local okProx, char = self:checkProximityBeforeTrade()
    if not okProx then return end

    local selIdx = self.playerList and self.playerList.selected or 0
    local row = self.playerList and self.playerList.items and self.playerList.items[selIdx] or nil
    if not row or not row.item or not row.item.invItem then
        self.lastFeedback = LivingFixText("Selecione um item do seu invent" .. string.char(225) .. "rio na lista da esquerda para entregar!")
        return
    end

    local p = getPlayer()
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local ok, speech = LivingQuestState.giveItemToSurvivor(p, s, char, row.item.invItem)
    if ok then
        self.lastFeedback = LivingFixText(speech or "Item entregue com sucesso!")
    else
        self.lastFeedback = LivingFixText(speech or "N" .. string.char(227) .. "o foi poss" .. string.char(237) .. "vel entregar o item.")
    end
    self:refreshInventoryLists()
end

function LivingInventoryUI:onTakeSelectedItem()
    local okProx, char = self:checkProximityBeforeTrade()
    if not okProx then return end

    local selIdx = self.npcList and self.npcList.selected or 0
    local row = self.npcList and self.npcList.items and self.npcList.items[selIdx] or nil
    local targetItem = row and row.item and (row.item.invItem or row.item.savedEntry) or nil
    if not targetItem then
        self.lastFeedback = LivingFixText("Selecione um item da mochila do personagem na lista da direita para pegar!")
        return
    end

    local p = getPlayer()
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local ok, speech = LivingQuestState.takeItemFromSurvivor(p, s, char, targetItem)
    if ok then
        self.lastFeedback = LivingFixText(speech or "Item recebido com sucesso!")
    else
        self.lastFeedback = LivingFixText(speech or "N" .. string.char(227) .. "o foi poss" .. string.char(237) .. "vel pegar o item.")
    end
    self:refreshInventoryLists()
end

function LivingInventoryUI:onQuickCare(actionType)
    local okProx, char = self:checkProximityBeforeTrade()
    if not okProx then return end

    local p = getPlayer()
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()

    if actionType == "WATER" then
        local ok, msg = LivingQuestState.feedOrHydrateSurvivor(p, s, char, "WATER")
        self.lastFeedback = LivingFixText(msg or "")
    elseif actionType == "FOOD" then
        local ok, msg = LivingQuestState.feedOrHydrateSurvivor(p, s, char, "FOOD")
        self.lastFeedback = LivingFixText(msg or "")
    elseif actionType == "HEAL_NPC" then
        local ok, msg = LivingQuestState.treatSurvivorWounds(p, s, char)
        self.lastFeedback = LivingFixText(msg or "")
    elseif actionType == "HEAL_PLAYER" then
        if LivingWorldNPC and LivingWorldNPC.performFirstAid then
            LivingWorldNPC.performFirstAid(p, s.id)
            self.lastFeedback = LivingFixText((s.fullname or "Clarice") .. " aplicou primeiros socorros nos seus ferimentos!")
        end
    end

    self:refreshInventoryLists()
end

function LivingInventoryUI:prerender()
    ISCollapsableWindow.prerender(self)

    local pad = 12
    local contentW = self.width - (pad * 2)
    local s = self.survivor or LivingSurvivorData.getOrCreateMock()
    local n = (s and s.needs) or { hunger = 35, thirst = 30, fatigue = 30, health = 95 }
    local char = self:resolveTargetChar()

    local pY = self.statusPanelY
    local pH = self.statusPanelH
    self:drawRect(pad, pY, contentW, pH, 0.86, 0.10, 0.13, 0.18)
    self:drawRectBorder(pad, pY, contentW, pH, 0.95, 0.30, 0.42, 0.55)

    local sName = s.fullname or "Clarice"
    local proxStatus = " [FORA DE ALCANCE]"
    local p = getPlayer()
    if p and char and not char:isDead() then
        local dist = math.sqrt((p:getX() - char:getX())^2 + (p:getY() - char:getY())^2)
        if dist <= 10.0 then
            proxStatus = " [PERTO: " .. string.format("%.1f", dist) .. "m - PRONTO P/ TROCAR ITENS]"
        else
            proxStatus = " [LONGE: " .. tostring(math.floor(dist)) .. "m - APROXIME-SE!]"
        end
    end

    self:drawText(LivingFixText(sName .. " - " .. tostring(s.profession or "Sobrevivente") .. proxStatus), pad + 10, pY + 6, 1.0, 0.92, 0.72, 1.0, UIFont.Medium)

    -- Barras Visuais de VIDA (SAUDE), FOME e SEDE
    local barY = pY + 34
    local segW = math.floor((contentW - 36) / 3)

    -- 1. Barra de VIDA (Saude)
    local hpVal = math.max(0, math.min(100, math.floor(tonumber(n.health) or 92)))
    local hr, hg, hb = self:getHealthColor(hpVal)
    local hpTag = (hpVal < 85) and " (FERIDO - TRATE!)" or " (Saud" .. string.char(225) .. "vel)"
    self:drawText(LivingFixText(("Vida / Sa" .. string.char(250) .. "de: ") .. tostring(hpVal) .. "%" .. hpTag), pad + 10, barY - 2, hr, hg, hb, 1.0, UIFont.Small)
    self:drawRect(pad + 10, barY + 15, segW - 14, 10, 0.85, 0.05, 0.06, 0.08)
    self:drawRect(pad + 10, barY + 15, math.floor((segW - 14) * (hpVal / 100)), 10, 0.96, hr, hg, hb)
    self:drawRectBorder(pad + 10, barY + 15, segW - 14, 10, 0.9, 0.4, 0.45, 0.5)

    -- 2. Barra de SEDE
    local thVal = math.max(0, math.min(100, math.floor(tonumber(n.thirst) or 30)))
    local tr, tg, tb = self:getNeedColor(thVal)
    local thX = pad + 12 + segW
    local thTag = (thVal >= 45) and " (Com Sede!)" or " (Hidratado)"
    self:drawText(LivingFixText("Sede: " .. tostring(thVal) .. "%" .. thTag), thX, barY - 2, tr, tg, tb, 1.0, UIFont.Small)
    self:drawRect(thX, barY + 15, segW - 14, 10, 0.85, 0.05, 0.06, 0.08)
    self:drawRect(thX, barY + 15, math.floor((segW - 14) * (thVal / 100)), 10, 0.96, tr, tg, tb)
    self:drawRectBorder(thX, barY + 15, segW - 14, 10, 0.9, 0.4, 0.45, 0.5)

    -- 3. Barra de FOME
    local huVal = math.max(0, math.min(100, math.floor(tonumber(n.hunger) or 35)))
    local fr, fg, fb = self:getNeedColor(huVal)
    local huX = pad + 14 + (segW * 2)
    local huTag = (huVal >= 45) and " (Com Fome!)" or " (Alimentado)"
    self:drawText(LivingFixText("Fome: " .. tostring(huVal) .. "%" .. huTag), huX, barY - 2, fr, fg, fb, 1.0, UIFont.Small)
    self:drawRect(huX, barY + 15, segW - 14, 10, 0.85, 0.05, 0.06, 0.08)
    self:drawRect(huX, barY + 15, math.floor((segW - 14) * (huVal / 100)), 10, 0.96, fr, fg, fb)
    self:drawRectBorder(huX, barY + 15, segW - 14, 10, 0.9, 0.4, 0.45, 0.5)

    -- Titulos das duas colunas de inventario
    local colGap = 14
    local colW = math.floor((contentW - colGap) / 2)
    local headerListY = self.listsTopY - 19
    self:drawText(LivingFixText(("SEU INVENT" .. string.char(193) .. "RIO (Duplo-Clique p/ Dar ->)")), pad + 2, headerListY, 0.65, 0.85, 1.0, 1.0, UIFont.Small)
    self:drawText(LivingFixText("MOCHILA DE " .. string.upper(sName) .. " (Duplo-Clique p/ Pegar <-)"), pad + colW + colGap + 2, headerListY, 0.55, 0.98, 0.72, 1.0, UIFont.Small)

    -- Rodape de feedback
    local footerY = self.height - 23
    local fbText = self.lastFeedback or LivingFixText("Dica: Entregue " .. string.char(225) .. "gua, comida, curativos, armas ou pegue itens da mochila de " .. sName .. "!")
    self:drawTextCentre(fbText, self.width / 2, footerY, 0.95, 0.88, 0.55, 0.95, UIFont.Small)
end

function LivingInventoryUI:close()
    self:setVisible(false)
    self:removeFromUIManager()
    LivingInventoryUI.instance = nil
end

function LivingInventoryUI.open(survivor, npcChar)
    local targetS = survivor or LivingSurvivorData.getOrCreateMock()
    if LivingInventoryUI.instance then
        LivingInventoryUI.instance:close()
    end

    local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
    local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
    local winW = 680
    local winH = 490
    local winX = math.max(40, math.floor((sw - winW) / 2))
    local winY = math.max(30, math.floor((sh - winH) / 2))

    local ui = LivingInventoryUI:new(winX, winY, winW, winH)
    ui.survivor = targetS
    ui.npcChar = npcChar
    ui:initialise()
    ui:addToUIManager()
    LivingInventoryUI.instance = ui
    return ui
end

function LivingInventoryUI.refreshIfVisible()
    if LivingInventoryUI.instance and LivingInventoryUI.instance:getIsVisible() then
        LivingInventoryUI.instance:refreshInventoryLists()
    end
end
