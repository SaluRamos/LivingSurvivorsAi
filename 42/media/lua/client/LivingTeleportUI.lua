--[[
    Living Survivors AI (Fork) - Build 42
    Arquivo: 42/media/lua/client/LivingTeleportUI.lua
    Descricao: Janela integrada de teleporte rapido (tecla F8) listando todos os NPCs
               de living_npc_roster.json com botao Teleportar (e clique duplo) e Atualizar.
               Usa LivingWorldNPC.moveCharacterInstant quando disponivel para forcar streaming de chunks.
--]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "LivingRoster"

LivingTeleportUI = LivingTeleportUI or {}
LivingTeleportUI.TOGGLE_KEY = Keyboard.KEY_F8
LivingTeleportUI.window = nil

local function teleportPlayerToNpc(npc)
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer()
    if not player or not npc then return false end

    local tx = (tonumber(npc.x) or 0) + 0.5
    local ty = (tonumber(npc.y) or 0) + 0.5
    local tz = math.floor(tonumber(npc.z) or 0)
    -- Evita teleporte para andares fora da faixa suportada na Build 42
    if tz < -17 then tz = -17 end
    if tz > 27 then tz = 27 end

    if LivingWorldNPC and type(LivingWorldNPC.moveCharacterInstant) == "function" then
        LivingWorldNPC.moveCharacterInstant(player, tx, ty, tz)
    else
        pcall(function()
            if player.getVehicle and player:getVehicle() then
                player:getVehicle():exit(player)
            end
        end)
        pcall(function() player:setX(tx) end)
        pcall(function() player:setY(ty) end)
        pcall(function() player:setZ(tz) end)
        pcall(function() if player.setLastX then player:setLastX(tx) end end)
        pcall(function() if player.setLastY then player:setLastY(ty) end end)
        pcall(function() if player.setLastZ then player:setLastZ(tz) end end)
        pcall(function() if player.setLx then player:setLx(tx) end end)
        pcall(function() if player.setLy then player:setLy(ty) end end)
        pcall(function() if player.setLz then player:setLz(tz) end end)
    end

    local msg = "Teleportado para " .. tostring(npc.fullname or "NPC") .. " (" .. tostring(math.floor(tx)) .. ", " .. tostring(math.floor(ty)) .. ", Z=" .. tostring(tz) .. ")"
    pcall(function()
        if HaloTextHelper and HaloTextHelper.addText then
            HaloTextHelper.addText(player, msg, HaloTextHelper.getColorGreen())
        elseif player.Say then
            player:Say(msg)
        end
    end)
    print("[LivingTeleportUI] " .. msg)
    return true
end

local LSTWindow = ISCollapsableWindow:derive("LivingTeleportWindow")

function LSTWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local btnH = 28
    local headerH = 26
    local listTop = headerH + 26
    local listH = self.height - listTop - btnH - pad * 2

    self.infoLabel = ISLabel:new(pad, headerH + 4, 18, "Selecione um NPC e clique em Teleportar (F8 fecha):", 0.78, 0.86, 0.94, 1, UIFont.Small, true)
    self.infoLabel:initialise()
    self:addChild(self.infoLabel)

    self.listbox = ISScrollingListBox:new(pad, listTop, self.width - pad * 2, listH)
    self.listbox:initialise()
    self.listbox:instantiate()
    self.listbox.itemheight = 48
    self.listbox.selected = 1
    self.listbox.font = UIFont.Small
    self.listbox.drawBorder = true
    self.listbox.backgroundColor = { r = 0.05, g = 0.07, b = 0.11, a = 0.95 }
    self.listbox.borderColor = { r = 0.25, g = 0.35, b = 0.48, a = 0.8 }
    self.listbox.doDrawItem = function(listSelf, y, item, alt)
        local npc = item.item
        if listSelf.selected == item.index then
            listSelf:drawRect(0, y, listSelf:getWidth(), listSelf.itemheight - 1, 0.35, 0.22, 0.65, 0.92)
        elseif alt then
            listSelf:drawRect(0, y, listSelf:getWidth(), listSelf.itemheight - 1, 0.15, 1, 1, 1)
        end
        listSelf:drawRectBorder(0, y, listSelf:getWidth(), listSelf.itemheight, 0.2, 1, 1, 1)

        local title = tostring(npc.fullname or "Sobrevivente") .. "  (" .. tostring(npc.age or "?") .. "a - " .. tostring(npc.profession or "") .. ")  [" .. tostring(npc.freqText or "100.1 MHz") .. "]"
        local loc = tostring(npc.town or "Knox Country") .. " · " .. tostring(npc.street or "") .. "  [" .. tostring(npc.x) .. ", " .. tostring(npc.y) .. ", Z=" .. tostring(npc.z or 0) .. "]"
        local stats = string.format("Conf: %.2f  |  Amiz: %.2f  |  Rom: %.2f", tonumber(npc.trust) or 0.5, tonumber(npc.friendship) or 0.5, tonumber(npc.romance) or 0)

        listSelf:drawText(title, 10, y + 3, 0.95, 0.98, 1.0, 1.0, UIFont.Small)
        listSelf:drawText(loc, 10, y + 18, 0.98, 0.78, 0.28, 1.0, UIFont.Small)
        listSelf:drawText(stats, 10, y + 32, 0.45, 0.85, 0.72, 1.0, UIFont.Small)
        return y + listSelf.itemheight
    end
    self.listbox.onMouseDoubleClick = function(listSelf, x, y)
        local item = listSelf.items and listSelf.items[listSelf.selected]
        if item and item.item then
            teleportPlayerToNpc(item.item)
            self:close()
        end
    end
    self:addChild(self.listbox)

    local btnY = self.height - btnH - pad
    local btnW = 140
    self.tpBtn = ISButton:new(self.width - pad - btnW, btnY, btnW, btnH, "Teleportar", self, function()
        local item = self.listbox.items and self.listbox.items[self.listbox.selected]
        if item and item.item then
            teleportPlayerToNpc(item.item)
            self:close()
        end
    end)
    self.tpBtn:initialise()
    self.tpBtn:instantiate()
    self.tpBtn.backgroundColor = { r = 0.08, g = 0.45, b = 0.68, a = 1 }
    self.tpBtn.borderColor = { r = 0.35, g = 0.78, b = 0.98, a = 1 }
    self:addChild(self.tpBtn)

    self.refreshBtn = ISButton:new(pad, btnY, 120, btnH, "Atualizar", self, function()
        self:reloadNpcs()
    end)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self:addChild(self.refreshBtn)

    self:reloadNpcs()
end

function LSTWindow:reloadNpcs()
    self.listbox:clear()
    local npcs = (LivingRoster and LivingRoster.getNpcs) and LivingRoster.getNpcs(true) or {}
    for _, npc in ipairs(npcs) do
        self.listbox:addItem(tostring(npc.fullname or "NPC"), npc)
    end
    if #npcs == 0 then
        self.infoLabel:setName("Nenhum NPC encontrado em living_npc_roster.json (inicie o Bridge Server).")
    else
        self.infoLabel:setName(tostring(#npcs) .. " NPC(s) carregados do Bridge. Clique em Teleportar (F8 fecha):")
    end
end

function LSTWindow:new(x, y, width, height)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = "Living Survivors (Fork) - Teleporte para NPCs (F8)"
    o.resizable = true
    o.pin = true
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.08, a = 0.94 }
    return o
end

function LivingTeleportUI.toggleWindow()
    local win = LivingTeleportUI.window
    if win and win:isVisible() then
        win:setVisible(false)
        win:removeFromUIManager()
        LivingTeleportUI.window = nil
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w, h = 580, 440
    win = LSTWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
    win:initialise()
    win:addToUIManager()
    LivingTeleportUI.window = win
end

local function onKeyPressed(key)
    if key ~= LivingTeleportUI.TOGGLE_KEY then return end
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer()
    if not player then return end
    LivingTeleportUI.toggleWindow()
end

Events.OnKeyPressed.Add(onKeyPressed)
print("[LivingTeleportUI] Integrado ao LivingSurvivorsAI-Fork! Pressione F8 para abrir o teleporte.")
