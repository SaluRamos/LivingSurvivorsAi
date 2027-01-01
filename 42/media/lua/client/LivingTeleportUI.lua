--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingTeleportUI.lua
    Descricao: Atalho de LivingKeybinds.lua abre janela perguntando qual NPC da lista do servidor
               (living_npc_roster.json) deve ser spawnado ao lado do jogador.
--]]

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "LivingKeybinds"
require "LivingRoster"
require "LivingWorldNPC"
require "LivingSurvivorData"
require "LivingNpcDetailsUI"

LivingTeleportUI = LivingTeleportUI or {}
LivingTeleportUI.OPEN_LIST_KEY = LivingKeybinds.getKeyCode("openNpcList")
LivingTeleportUI.window = nil

local C_a_acute = string.char(225)
local C_a_tilde = string.char(227)
local C_e_acute = string.char(233)
local C_e_circ  = string.char(234)
local C_u_acute = string.char(250)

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
    local verb = (statusOrErr == "revived") and "ressuscitado ao seu lado (100% vida)"
        or ((statusOrErr == "moved") and "trazido para o seu lado" or "spawnado ao seu lado")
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
            report("N" .. C_a_tilde .. "o encontrei um quadrado livre ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
            return false
        end
        pcall(function()
            if player.getVehicle and player:getVehicle() then player:getVehicle():exit(player) end
        end)
        LivingWorldNPC.moveCharacterInstant(player, square:getX() + 0.5, square:getY() + 0.5, square:getZ())
        report("Voc" .. C_e_circ .. " est" .. C_a_acute .. " ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
        return true
    end

    -- The roster coordinates are the initial spawn. Prefer the persisted world
    -- position when the actor is outside the loaded cell or has not been restored.
    local savedPos = nil
    if LivingSurvivorData and type(LivingSurvivorData.getOrCreateSurvivor) == "function" then
        local survivor = LivingSurvivorData.getOrCreateSurvivor(npc.id)
        savedPos = survivor and survivor.worldPos or nil
    end

    local tx, ty, tz
    local usedLastKnownPosition = false
    if type(savedPos) == "table" then
        local savedX = tonumber(savedPos.x)
        local savedY = tonumber(savedPos.y)
        if savedX and savedY and not (savedX == 0 and savedY == 0) then
            tx = savedX
            ty = savedY
            tz = math.floor(tonumber(savedPos.z) or 0)
            usedLastKnownPosition = true
        end
    end
    if not tx or not ty then
        tx = tonumber(npc.x)
        ty = tonumber(npc.y)
        tz = math.floor(tonumber(npc.z) or 0)
    end
    if not tx or not ty or (tx == 0 and ty == 0) then
        report("O NPC n" .. C_a_tilde .. "o est" .. C_a_acute .. " no mundo e o roster n" .. C_a_tilde .. "o tem coordenadas v" .. C_a_acute .. "lidas para cri" .. C_a_acute .. "-lo.")
        return false
    end

    tx = math.floor(tx) + 0.5
    ty = math.floor(ty) + 0.5
    pcall(function()
        if player.getVehicle and player:getVehicle() then player:getVehicle():exit(player) end
    end)
    LivingWorldNPC.moveCharacterInstant(player, tx, ty, tz)
    if usedLastKnownPosition then
        report("Carregando o " .. C_u_acute .. "ltimo local conhecido de " .. tostring(npc.fullname or "NPC") .. " para encontrar o NPC...")
    else
        report("Carregando o local de spawn de " .. tostring(npc.fullname or "NPC") .. " para criar o NPC...")
    end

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
            local loadedNpc = LivingWorldNPC.findExistingCompanion(npc.id)
            if loadedNpc and not loadedNpc:isDead() then
                local npcSquare = LivingWorldNPC.findStandableNearCharacter(loadedNpc, 1)
                if npcSquare then
                    LivingWorldNPC.moveCharacterInstant(player, npcSquare:getX() + 0.5, npcSquare:getY() + 0.5, npcSquare:getZ())
                    cancelPendingTeleport()
                    report("Voc" .. C_e_circ .. " est" .. C_a_acute .. " ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
                    return
                end
                if attempts >= maxAttempts then
                    cancelPendingTeleport()
                    report("N" .. C_a_tilde .. "o encontrei um quadrado livre ao lado de " .. tostring(npc.fullname or "NPC") .. ".")
                end
                return
            end

            local spawned, statusOrErr = LivingWorldNPC.spawnNpcBesidePlayer(player, npc.id)
            if spawned then
                cancelPendingTeleport()
                local verb = (statusOrErr == "moved") and "encontrado" or "criado"
                report(tostring(npc.fullname or "NPC") .. " " .. verb .. " e voc" .. C_e_circ .. " est" .. C_a_acute .. " ao lado dele.")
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
            report("A " .. C_a_acute .. "rea do NPC n" .. C_a_tilde .. "o carregou. Tente novamente quando estiver em jogo.")
        end
    end
    pendingTeleportHandler = spawnAfterAreaLoads
    Events.OnTick.Add(spawnAfterAreaLoads)
    return true
end

local function runQuickTestCheat()
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if not player then return false end

    -- 1. Curar personagem completamente
    pcall(function()
        local bd = type(player.getBodyDamage) == "function" and player:getBodyDamage() or nil
        if bd then
            if type(bd.RestoreToFullHealth) == "function" then bd:RestoreToFullHealth() end
            if type(bd.setOverallBodyHealth) == "function" then bd:setOverallBodyHealth(100) end
            if type(bd.setInfected) == "function" then bd:setInfected(false) end
            if type(bd.setInfectionLevel) == "function" then bd:setInfectionLevel(0) end
            if type(bd.setIsFakeInfected) == "function" then bd:setIsFakeInfected(false) end
            if type(bd.setFakeInfectionLevel) == "function" then bd:setFakeInfectionLevel(0) end
            if type(bd.setFoodSicknessLevel) == "function" then bd:setFoodSicknessLevel(0) end
            if type(bd.setPoisonLevel) == "function" then bd:setPoisonLevel(0) end
            if type(bd.setWetness) == "function" then bd:setWetness(0) end
            if type(bd.setColdStrength) == "function" then bd:setColdStrength(0) end
            if type(bd.setCatchACold) == "function" then bd:setCatchACold(0) end
            if type(bd.setSneezeCoughActive) == "function" then bd:setSneezeCoughActive(0) end
            if type(bd.setHasACold) == "function" then bd:setHasACold(false) end
            if type(bd.setUnhappynessLevel) == "function" then bd:setUnhappynessLevel(0) end
            if type(bd.setBoredomLevel) == "function" then bd:setBoredomLevel(0) end
            if type(bd.setPanicReductionValue) == "function" then bd:setPanicReductionValue(100) end
            if type(bd.setTemperature) == "function" then bd:setTemperature(37.0) end
            local parts = type(bd.getBodyParts) == "function" and bd:getBodyParts() or nil
            if parts and type(parts.size) == "function" then
                for i = 0, parts:size() - 1 do
                    local bp = parts:get(i)
                    if bp then
                        pcall(function()
                            if type(bp.RestoreToFullHealth) == "function" then bp:RestoreToFullHealth() end
                            if type(bp.setBleeding) == "function" then bp:setBleeding(false) end
                            if type(bp.setBitten) == "function" then bp:setBitten(false) end
                            if type(bp.setScratched) == "function" then bp:setScratched(false, true) end
                            if type(bp.setCut) == "function" then bp:setCut(false) end
                            if type(bp.setDeepWounded) == "function" then bp:setDeepWounded(false) end
                            if type(bp.setFractureTime) == "function" then bp:setFractureTime(0) end
                            if type(bp.setBurnTime) == "function" then bp:setBurnTime(0) end
                            if type(bp.setHaveGlass) == "function" then bp:setHaveGlass(false) end
                            if type(bp.setHaveBullet) == "function" then bp:setHaveBullet(false, 0) end
                            if type(bp.setStiffness) == "function" then bp:setStiffness(0) end
                            if type(bp.setHealth) == "function" then bp:setHealth(100) end
                        end)
                    end
                end
            end
        end
    end)

    -- 2. Resetar todos os moodles e stats
    pcall(function()
        local stats = type(player.getStats) == "function" and player:getStats() or nil
        if stats then
            if type(stats.setHunger) == "function" then stats:setHunger(0) end
            if type(stats.setThirst) == "function" then stats:setThirst(0) end
            if type(stats.setFatigue) == "function" then stats:setFatigue(0) end
            if type(stats.setEndurance) == "function" then stats:setEndurance(1) end
            if type(stats.setStress) == "function" then stats:setStress(0) end
            if type(stats.setStressFromCigarettes) == "function" then stats:setStressFromCigarettes(0) end
            if type(stats.setPanic) == "function" then stats:setPanic(0) end
            if type(stats.setBoredom) == "function" then stats:setBoredom(0) end
            if type(stats.setUnhappyness) == "function" then stats:setUnhappyness(0) end
            if type(stats.setPain) == "function" then stats:setPain(0) end
            if type(stats.setSickness) == "function" then stats:setSickness(0) end
            if type(stats.setWetness) == "function" then stats:setWetness(0) end
            if type(stats.setDrunkenness) == "function" then stats:setDrunkenness(0) end
            if type(stats.setAnger) == "function" then stats:setAnger(0) end
            if type(stats.setFear) == "function" then stats:setFear(0) end
            if type(stats.setMorale) == "function" then stats:setMorale(1) end
            if type(stats.setSanity) == "function" then stats:setSanity(1) end
            if type(stats.setTripping) == "function" then stats:setTripping(false) end
        end
        local moodles = type(player.getMoodles) == "function" and player:getMoodles() or nil
        if moodles and type(moodles.Update) == "function" then
            moodles:Update()
        end
    end)

    -- 3. Remover todos os cadaveres proximos (raio 25 tiles)
    local removed = 0
    pcall(function()
        local cell = type(getCell) == "function" and getCell() or nil
        if not cell or type(cell.getGridSquare) ~= "function" then return end
        local px = math.floor(tonumber(player:getX()) or 0)
        local py = math.floor(tonumber(player:getY()) or 0)
        local pz = math.floor(tonumber(player:getZ()) or 0)
        local r = 25
        for dz = -2, 2 do
            local z = pz + dz
            if z >= 0 then
                for dx = -r, r do
                    for dy = -r, r do
                        local sq = cell:getGridSquare(px + dx, py + dy, z)
                        if sq then
                            local toRemove = {}
                            if type(sq.getDeadBodys) == "function" then
                                local list = sq:getDeadBodys()
                                if list and type(list.size) == "function" then
                                    for i = 0, list:size() - 1 do
                                        local b = list:get(i)
                                        if b then table.insert(toRemove, b) end
                                    end
                                end
                            end
                            if type(sq.getStaticMovingObjects) == "function" then
                                local objs = sq:getStaticMovingObjects()
                                if objs and type(objs.size) == "function" then
                                    for i = 0, objs:size() - 1 do
                                        local o = objs:get(i)
                                        if o and type(instanceof) == "function" and instanceof(o, "IsoDeadBody") then
                                            table.insert(toRemove, o)
                                        end
                                    end
                                end
                            end
                            for _, body in ipairs(toRemove) do
                                pcall(function()
                                    if type(sq.removeCorpse) == "function" then
                                        sq:removeCorpse(body, false)
                                    end
                                    if type(body.removeFromSquare) == "function" then body:removeFromSquare() end
                                    if type(body.removeFromWorld) == "function" then body:removeFromWorld() end
                                end)
                                removed = removed + 1
                            end
                        end
                    end
                end
            end
        end
    end)

    local msg = string.format("Cheat: curado, moodles resetados e %d cadaver(es) removido(s).", removed)
    showPlayerMessage(player, msg)
    return true
end

local SpawnWindow = ISCollapsableWindow:derive("LivingSpawnNpcWindow")

function SpawnWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 12
    local btnH = 28
    local rowGap = 8
    local headerH = 26
    local listTop = headerH + 26
    local listH = self.height - listTop - (btnH * 2 + rowGap) - pad * 2

    self.infoLabel = ISLabel:new(pad, headerH + 4, 18, "Selecione um NPC para spawnar ao lado ou teleportar at" .. C_e_acute .. " ele.", 0.78, 0.86, 0.94, 1, UIFont.Small, true)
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
        local nickPart = (type(npc.nickname) == "string" and npc.nickname ~= "") and (' "' .. npc.nickname .. '"') or ""
        local title = tostring(npc.fullname or "Sobrevivente") .. nickPart .. "  (" .. tostring(age) .. " anos - " .. tostring(npc.profession or "Sobrevivente") .. ")"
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
            spawnSelectedNpcBesidePlayer(item.item)
        end
    end
    self:addChild(self.listbox)

    -- Linha 1 (3 botoes iguais): Atualizar Lista | Spawnar ao Lado | Teleportar
    -- Linha 2 (2 botoes iguais): Abrir Janela do NPC | Curar + Moodles + Limpar
    self.refreshBtn = ISButton:new(pad, 0, 100, btnH, "Atualizar Lista", self, function()
        self:reloadNpcs()
    end)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self:addChild(self.refreshBtn)

    self.spawnBtn = ISButton:new(pad, 0, 100, btnH, "Spawnar ao Lado", self, function()
        local item = self.listbox.items and self.listbox.items[self.listbox.selected]
        if item and item.item then
            spawnSelectedNpcBesidePlayer(item.item)
        end
    end)
    self.spawnBtn:initialise()
    self.spawnBtn:instantiate()
    self.spawnBtn.backgroundColor = { r = 0.08, g = 0.45, b = 0.68, a = 1 }
    self.spawnBtn.borderColor = { r = 0.35, g = 0.78, b = 0.98, a = 1 }
    self:addChild(self.spawnBtn)

    self.teleportBtn = ISButton:new(pad, 0, 100, btnH, "Teleportar", self, function()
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

    self.inspectBtn = ISButton:new(pad, 0, 100, btnH, "Abrir Janela do NPC", self, function()
        local item = self.listbox.items and self.listbox.items[self.listbox.selected]
        if item and item.item and item.item.id then
            LivingNpcDetailsUI.open(item.item.id)
        end
    end)
    self.inspectBtn:initialise()
    self.inspectBtn:instantiate()
    self.inspectBtn.backgroundColor = { r = 0.22, g = 0.26, b = 0.44, a = 1 }
    self.inspectBtn.borderColor = { r = 0.52, g = 0.62, b = 0.96, a = 1 }
    self:addChild(self.inspectBtn)

    self.cheatBtn = ISButton:new(pad, 0, 100, btnH, "Curar + Moodles + Limpar", self, function()
        runQuickTestCheat()
    end)
    self.cheatBtn:initialise()
    self.cheatBtn:instantiate()
    self.cheatBtn.backgroundColor = { r = 0.14, g = 0.48, b = 0.24, a = 1 }
    self.cheatBtn.borderColor = { r = 0.42, g = 0.88, b = 0.52, a = 1 }
    self:addChild(self.cheatBtn)

    self:layoutButtons()
    self:reloadNpcs()
end

function SpawnWindow:layoutButtons()
    local pad = 14
    local btnH = 28
    local rowGap = 8
    local colGap = 10
    local headerH = 26
    local listTop = headerH + 26
    local innerW = math.max(360, self.width - pad * 2)
    local footerH = (btnH * 2 + rowGap) + pad * 2
    local listH = math.max(120, self.height - listTop - footerH)

    if self.infoLabel then
        self.infoLabel:setX(pad)
    end
    if self.listbox then
        self.listbox:setX(pad)
        self.listbox:setY(listTop)
        self.listbox:setWidth(innerW)
        self.listbox:setHeight(listH)
    end

    local btnRow1Y = self.height - (btnH * 2 + rowGap) - pad
    local btnRow2Y = self.height - btnH - pad

    local w1 = math.floor((innerW - colGap * 2) / 3)
    local w2 = w1
    local w3 = innerW - colGap * 2 - w1 - w2

    if self.refreshBtn then
        self.refreshBtn:setX(pad)
        self.refreshBtn:setY(btnRow1Y)
        self.refreshBtn:setWidth(w1)
    end
    if self.spawnBtn then
        self.spawnBtn:setX(pad + w1 + colGap)
        self.spawnBtn:setY(btnRow1Y)
        self.spawnBtn:setWidth(w2)
    end
    if self.teleportBtn then
        self.teleportBtn:setX(pad + w1 + colGap + w2 + colGap)
        self.teleportBtn:setY(btnRow1Y)
        self.teleportBtn:setWidth(w3)
    end

    local b1 = math.floor((innerW - colGap) / 2)
    local b2 = innerW - colGap - b1
    if self.inspectBtn then
        self.inspectBtn:setX(pad)
        self.inspectBtn:setY(btnRow2Y)
        self.inspectBtn:setWidth(b1)
    end
    if self.cheatBtn then
        self.cheatBtn:setX(pad + b1 + colGap)
        self.cheatBtn:setY(btnRow2Y)
        self.cheatBtn:setWidth(b2)
    end
end

function SpawnWindow:onResize()
    ISCollapsableWindow.onResize(self)
    self:layoutButtons()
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
        self.infoLabel:setName(tostring(#npcs) .. " NPC(s) no servidor - escolha spawnar ao lado ou teleportar.")
    end
end

function SpawnWindow:new(x, y, width, height)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = "Living Survivors - Lista de NPCs (" .. LivingKeybinds.getKeyLabel("openNpcList") .. ")"
    o.resizable = true
    o.pin = true
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.08, a = 0.94 }
    return o
end

function SpawnWindow:close()
    LivingTeleportUI.releaseCursorGuard()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingTeleportUI.window == self then
        LivingTeleportUI.window = nil
    end
end

function LivingTeleportUI.acquireCursorGuard()
    if LivingTeleportUI._cursorGuard then
        pcall(function() LivingTeleportUI._cursorGuard:setVisible(true) end)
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
    LivingTeleportUI._cursorGuard = guard
end

function LivingTeleportUI.releaseCursorGuard()
    local guard = LivingTeleportUI._cursorGuard
    LivingTeleportUI._cursorGuard = nil
    if guard then
        pcall(function()
            guard:setVisible(false)
            guard:removeFromUIManager()
        end)
    end
end

function LivingTeleportUI.toggleWindow()
    local win = LivingTeleportUI.window
    if win and win:isVisible() then
        win:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w, h = 640, 456
    win = SpawnWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h)
    win:initialise()
    win:addToUIManager()
    win:setVisible(true)
    LivingTeleportUI.acquireCursorGuard()
    win:bringToTop()
    LivingTeleportUI.window = win
end

local function onKeyPressed(key)
    LivingTeleportUI.OPEN_LIST_KEY = LivingKeybinds.getKeyCode("openNpcList") or LivingTeleportUI.OPEN_LIST_KEY
    if key ~= LivingTeleportUI.OPEN_LIST_KEY then return end
    local player = getSpecificPlayer and getSpecificPlayer(0) or getPlayer()
    if not player then return end
    LivingTeleportUI.toggleWindow()
end

Events.OnKeyPressed.Add(onKeyPressed)

return LivingTeleportUI
