--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingTeleportUI.lua
    Descricao: Tecla F8 abre janela perguntando qual NPC da lista do servidor
               (living_npc_roster.json) deve ser spawnado ao lado do jogador.
--]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "LivingRoster"
require "LivingWorldNPC"

LivingTeleportUI = LivingTeleportUI or {}
LivingTeleportUI.TOGGLE_KEY = (Keyboard and Keyboard.KEY_F8) or 66
LivingTeleportUI.window = nil

local function showPlayerMessage(player, message)
    print("[LivingTeleportUI] " .. tostring(message))
    if player and type(player.Say) == "function" then
        pcall(player.Say, player, tostring(message))
    end
end

local function spawnSelectedNpcBesidePlayer(npc)
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer()
    if not player or not npc then return false end

    local spawned, statusOrErr = LivingWorldNPC.spawnNpcBesidePlayer(player, npc.id)
    if not spawned then
        local errMsg = "Falha ao spawnar " .. tostring(npc.fullname or "NPC") .. ": " .. tostring(statusOrErr or "erro")
        showPlayerMessage(player, errMsg)
        return false
    end

    local sx = math.floor(tonumber(spawned:getX()) or player:getX() or 0)
    local sy = math.floor(tonumber(spawned:getY()) or player:getY() or 0)
    local sz = math.floor(tonumber(spawned:getZ()) or player:getZ() or 0)
    local verb = (statusOrErr == "moved") and "trazido para o seu lado" or "spawnado ao seu lado"
    local msg = tostring(npc.fullname or "NPC") .. " " .. verb .. " (" .. tostring(sx) .. ", " .. tostring(sy) .. ", Z=" .. tostring(sz) .. ")"
    showPlayerMessage(player, msg)
    return true
end

local pendingTeleportHandler = nil

local function cancelPendingTeleport()
    if pendingTeleportHandler and Events and Events.OnTick and Events.OnTick.Remove then
        Events.OnTick.Remove(pendingTeleportHandler)
    end
    pendingTeleportHandler = nil
end

local function teleportPlayerToNpc(npc, window)
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer()
    if not player or not npc then return false end

    cancelPendingTeleport()

    local function report(message)
        if window and window.infoLabel and (type(window.isVisible) ~= "function" or window:isVisible()) then
            window.infoLabel:setName(tostring(message))
        end
        showPlayerMessage(player, message)
    end

    local existing = LivingWorldNPC.findExistingCompanion(npc.id)
    if existing and not existing:isDead() then
        local square = LivingWorldNPC.findStandableNearCharacter(existing, 1)
        if not square then
            report("Não encontrei um quadrado livre ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
            return false
        end
        pcall(function()
            if player.getVehicle and player:getVehicle() then player:getVehicle():exit(player) end
        end)
        LivingWorldNPC.moveCharacterInstant(player, square:getX() + 0.5, square:getY() + 0.5, square:getZ())
        report("Você está ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
        return true
    end

    local tx = tonumber(npc.x)
    local ty = tonumber(npc.y)
    local tz = math.floor(tonumber(npc.z) or 0)
    if not tx or not ty or (tx == 0 and ty == 0) then
        report("O NPC não está no mundo e o roster não tem coordenadas válidas para criá-lo.")
        return false
    end

    tx = math.floor(tx) + 0.5
    ty = math.floor(ty) + 0.5
    pcall(function()
        if player.getVehicle and player:getVehicle() then player:getVehicle():exit(player) end
    end)
    LivingWorldNPC.moveCharacterInstant(player, tx, ty, tz)
    report("Carregando a área de " .. tostring(npc.fullname or "NPC") .. " para criar o NPC...")

    local attempts = 0
    local maxAttempts = 600
    local function spawnAfterAreaLoads()
        attempts = attempts + 1
        local px = math.floor(tonumber(player:getX()) or 0)
        local py = math.floor(tonumber(player:getY()) or 0)
        local pz = math.floor(tonumber(player:getZ()) or 0)
        local cell = type(getCell) == "function" and getCell() or nil
        local square = cell and cell:getGridSquare(px, py, pz) or nil
        if square and math.abs(px - math.floor(tx)) <= 2 and math.abs(py - math.floor(ty)) <= 2 then
            local spawned, statusOrErr = LivingWorldNPC.spawnNpcBesidePlayer(player, npc.id)
            if spawned then
                cancelPendingTeleport()
                local verb = (statusOrErr == "moved") and "encontrado" or "criado"
                report(tostring(npc.fullname or "NPC") .. " " .. verb .. " e você está ao lado dele.")
                return
            end
            if attempts >= maxAttempts then
                cancelPendingTeleport()
                report("Falha ao criar " .. tostring(npc.fullname or "NPC") .. ": " .. tostring(statusOrErr or "sem quadrado livre"))
            end
            return
        end
        if attempts >= maxAttempts then
            cancelPendingTeleport()
            report("A área do NPC não carregou. Tente novamente quando estiver em jogo.")
        end
    end
    pendingTeleportHandler = spawnAfterAreaLoads
    Events.OnTick.Add(spawnAfterAreaLoads)
    return true
end

local SpawnWindow = ISCollapsableWindow:derive("LivingSpawnNpcWindow")

function SpawnWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local btnH = 28
    local headerH = 26
    local listTop = headerH + 26
    local listH = self.height - listTop - btnH - pad * 2

    self.infoLabel = ISLabel:new(pad, headerH + 4, 18, "Selecione um NPC para spawnar ao lado ou teleportar até ele.", 0.78, 0.86, 0.94, 1, UIFont.Small, true)
    self.infoLabel:initialise()
    self:addChild(self.infoLabel)

    self.listbox = ISScrollingListBox:new(pad, listTop, self.width - pad * 2, listH)
    self.listbox:initialise()
    self.listbox:instantiate()
    self.listbox.itemheight = 46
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

        local age = tonumber(npc.age) or 30
        local title = tostring(npc.fullname or "Sobrevivente") .. "  (" .. tostring(age) .. " anos - " .. tostring(npc.profession or "Sobrevivente") .. ")"
        local stats = (age < 18)
            and string.format("Confianca: %.2f   |   Amizade: %.2f", tonumber(npc.trust) or 0.5, tonumber(npc.friendship) or 0.5)
            or string.format("Confianca: %.2f   |   Amizade: %.2f   |   Romance: %.2f", tonumber(npc.trust) or 0.5, tonumber(npc.friendship) or 0.5, tonumber(npc.romance) or 0)

        listSelf:drawText(title, 10, y + 5, 0.95, 0.98, 1.0, 1.0, UIFont.Small)
        listSelf:drawText(stats, 10, y + 24, 0.45, 0.88, 0.72, 1.0, UIFont.Small)
        return y + listSelf.itemheight
    end
    self.listbox.onMouseDoubleClick = function(listSelf)
        local item = listSelf.items and listSelf.items[listSelf.selected]
        if item and item.item then
            if spawnSelectedNpcBesidePlayer(item.item) then self:close() end
        end
    end
    self:addChild(self.listbox)

    local btnY = self.height - btnH - pad
    local teleportW = 142
    local spawnW = 160
    local teleportX = self.width - pad - teleportW
    local spawnX = teleportX - 8 - spawnW
    self.spawnBtn = ISButton:new(spawnX, btnY, spawnW, btnH, "Spawnar ao Lado", self, function()
        local item = self.listbox.items and self.listbox.items[self.listbox.selected]
        if item and item.item then
            if spawnSelectedNpcBesidePlayer(item.item) then self:close() end
        end
    end)
    self.spawnBtn:initialise()
    self.spawnBtn:instantiate()
    self.spawnBtn.backgroundColor = { r = 0.08, g = 0.45, b = 0.68, a = 1 }
    self.spawnBtn.borderColor = { r = 0.35, g = 0.78, b = 0.98, a = 1 }
    self:addChild(self.spawnBtn)

    self.teleportBtn = ISButton:new(teleportX, btnY, teleportW, btnH, "Teleportar", self, function()
        local item = self.listbox.items and self.listbox.items[self.listbox.selected]
        if item and item.item then
            teleportPlayerToNpc(item.item, self)
        end
    end)
    self.teleportBtn:initialise()
    self.teleportBtn:instantiate()
    self.teleportBtn.backgroundColor = { r = 0.08, g = 0.45, b = 0.68, a = 1 }
    self.teleportBtn.borderColor = { r = 0.35, g = 0.78, b = 0.98, a = 1 }
    self:addChild(self.teleportBtn)

    self.refreshBtn = ISButton:new(pad, btnY, 130, btnH, "Atualizar Lista", self, function()
        self:reloadNpcs()
    end)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self:addChild(self.refreshBtn)

    self:reloadNpcs()
end

function SpawnWindow:reloadNpcs()
    self.listbox:clear()
    local npcs = LivingRoster.getNpcs(true)
    for _, npc in ipairs(npcs) do
        self.listbox:addItem(tostring(npc.fullname or "NPC"), npc)
    end
    if #npcs == 0 then
        self.infoLabel:setName("Nenhum NPC encontrado no servidor (crie um NPC no Bridge Server).")
    else
        self.infoLabel:setName(tostring(#npcs) .. " NPC(s) no servidor — escolha spawnar ao lado ou teleportar.")
    end
end

function SpawnWindow:new(x, y, width, height)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = "Living Survivors - Spawnar / Teleportar (F8)"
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
    local w, h = 540, 410
    win = SpawnWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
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

return LivingTeleportUI
