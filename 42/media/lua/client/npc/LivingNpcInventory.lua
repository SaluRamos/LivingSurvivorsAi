--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcInventory.lua
    Descricao: Habilidades, capacidade de carga, serializacao e restauracao de inventario do NPC.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeCall = function(...) return LivingWorldNPC._internal.safeCall(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end
local findNearbyRestFurniture = function(...) return LivingWorldNPC._internal.findNearbyRestFurniture(...) end
local stopNpcRestVisual = function(...) return LivingWorldNPC._internal.stopNpcRestVisual(...) end
local applyNpcStandUp = function(...) return LivingWorldNPC._internal.applyNpcStandUp(...) end

function LivingWorldNPC.getNpcSkills(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return LivingSurvivorData.DEFAULT_SKILLS end
    if type(s.skills) ~= "table" then
        s.skills = {}
        for k, v in pairs(LivingSurvivorData.DEFAULT_SKILLS) do
            s.skills[k] = v
        end
    end
    return s.skills
end

local function getItemInventoryContainer(item)
    if not item then return nil end
    local container = nil
    pcall(function()
        local isInventoryContainer = type(item.IsInventoryContainer) == "function"
            and item:IsInventoryContainer() == true
        if isInventoryContainer and type(item.getItemContainer) == "function" then
            container = item:getItemContainer()
        end
    end)
    return container
end

local function snapshotContainerItems(container)
    local snapshot = {}
    if not container then return snapshot end
    pcall(function()
        local items = type(container.getItems) == "function" and container:getItems() or nil
        if items and type(items.size) == "function" and type(items.get) == "function" then
            for i = 0, items:size() - 1 do
                local item = items:get(i)
                if item then table.insert(snapshot, item) end
            end
        end
    end)
    return snapshot
end

local function emptyNestedInventoryContainers(rootInventory, nestedContainer, visited, movedItems)
    if not rootInventory or not nestedContainer or nestedContainer == rootInventory or visited[nestedContainer] then
        return
    end
    visited[nestedContainer] = true

    -- Primeiro esvazia recipientes internos para que mochilas dentro de mochilas
    -- tambem terminem vazias quando forem movidas para o inventario principal.
    local items = snapshotContainerItems(nestedContainer)
    for _, item in ipairs(items) do
        local childContainer = getItemInventoryContainer(item)
        if childContainer and childContainer ~= nestedContainer then
            emptyNestedInventoryContainers(rootInventory, childContainer, visited, movedItems)
        end

        local ok = pcall(function()
            if type(rootInventory.AddItem) == "function" then
                rootInventory:AddItem(item)
            end
        end)
        if ok then
            local currentContainer = nil
            pcall(function()
                if type(item.getContainer) == "function" then
                    currentContainer = item:getContainer()
                end
            end)
            if currentContainer == rootInventory then
                movedItems.count = movedItems.count + 1
            end
        end
    end
end

function LivingWorldNPC.emptyNpcBackpacks(char)
    local rootInventory = char and type(char.getInventory) == "function" and char:getInventory() or nil
    if not rootInventory then return 0 end

    local visited = {}
    local movedItems = { count = 0 }
    for _, item in ipairs(snapshotContainerItems(rootInventory)) do
        local nestedContainer = getItemInventoryContainer(item)
        if nestedContainer then
            emptyNestedInventoryContainers(rootInventory, nestedContainer, visited, movedItems)
        end
    end
    return movedItems.count
end

-- Calcula capacidade maxima de carga do NPC com a formula exata:
--   cargaBase = 8 + Forca (ex.: Forca 5 => 13; Forca 7 => 15)
--   para cada mochila encontrada no inventario:
--     pesoMochila = capacidade * (1 - reducaoDePeso / 100)
--     cargaTotal  = capacidade + (cargaBase - pesoMochila)
--   seleciona a mochila que permite carregar MAIS peso.
function LivingWorldNPC.calculateNpcMaxCarry(char, survivorId)
    LivingWorldNPC.emptyNpcBackpacks(char)
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    local strength = tonumber(skills and skills["Forca"]) or 5
    local baseCarry = math.max(6, 8 + strength)

    local bestTotal = baseCarry
    local bestBagName = nil
    local bestBagCapacity = 0
    local bestBagReduction = 0

    local inv = char and type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if items and type(items.size) == "function" then
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item then
                local cap, red = 0, 0
                local ok = pcall(function()
                    if type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() then
                        if type(item.getCapacity) == "function" then cap = tonumber(item:getCapacity()) or 0 end
                        if type(item.getWeightReduction) == "function" then red = tonumber(item:getWeightReduction()) or 0 end
                    elseif type(item.getItemContainer) == "function" then
                        local c = item:getItemContainer()
                        if c and type(c.getCapacity) == "function" then cap = tonumber(c:getCapacity()) or 0 end
                        if type(item.getWeightReduction) == "function" then red = tonumber(item:getWeightReduction()) or 0 end
                    end
                end)
                if ok and cap > 0 then
                    local clampedRed = math.max(0, math.min(99, red))
                    local bagEffectiveWeight = cap * (1.0 - (clampedRed / 100.0))
                    local totalCarry = cap + (baseCarry - bagEffectiveWeight)
                    if totalCarry > bestTotal then
                        bestTotal = totalCarry
                        bestBagCapacity = cap
                        bestBagReduction = clampedRed
                        pcall(function()
                            bestBagName = (type(item.getDisplayName) == "function" and item:getDisplayName())
                                or (type(item.getName) == "function" and item:getName())
                                or "Mochila"
                        end)
                    end
                end
            end
        end
    end

    local maxCarryRounded = math.floor(bestTotal * 10 + 0.5) / 10
    local overloadCarryRounded = math.floor(bestTotal * 1.5 * 10 + 0.5) / 10
    return {
        baseCarry = baseCarry,
        maxCarry = maxCarryRounded,
        overloadCarry = overloadCarryRounded,
        bestBagName = bestBagName,
        bestBagCapacity = bestBagCapacity,
        bestBagReduction = bestBagReduction
    }
end

function LivingWorldNPC.isNpcOverloaded(char, survivorId)
    if not char then return false end
    local capInfo = LivingWorldNPC.calculateNpcMaxCarry and LivingWorldNPC.calculateNpcMaxCarry(char, survivorId) or nil
    local maxCarry = (capInfo and tonumber(capInfo.maxCarry)) or 13.0
    local carry = (LivingWorldNPC.getNpcCarryWeight and tonumber(LivingWorldNPC.getNpcCarryWeight(char))) or 0
    return carry > (maxCarry + 0.05)
end

local function extractItemVisualFields(it, entry)
    if not it or type(entry) ~= "table" then return end
    pcall(function()
        local vis = type(it.getVisual) == "function" and it:getVisual() or nil
        local r, g, b = nil, nil, nil
        if vis and type(vis.getTint) == "function" then
            local tint = vis:getTint()
            if tint then
                r = (type(tint.getRedFloat) == "function" and tint:getRedFloat()) or tonumber(tint.r)
                g = (type(tint.getGreenFloat) == "function" and tint:getGreenFloat()) or tonumber(tint.g)
                b = (type(tint.getBlueFloat) == "function" and tint:getBlueFloat()) or tonumber(tint.b)
            end
        end
        if (r == nil or g == nil or b == nil) and type(it.isCustomColor) == "function" and it:isCustomColor() == true then
            r = type(it.getR) == "function" and tonumber(it:getR()) or nil
            g = type(it.getG) == "function" and tonumber(it:getG()) or nil
            b = type(it.getB) == "function" and tonumber(it:getB()) or nil
        end
        if r ~= nil and g ~= nil and b ~= nil then
            entry.tint = {
                r = math.floor(math.max(0, math.min(1, r)) * 10000 + 0.5) / 10000,
                g = math.floor(math.max(0, math.min(1, g)) * 10000 + 0.5) / 10000,
                b = math.floor(math.max(0, math.min(1, b)) * 10000 + 0.5) / 10000
            }
        end
        if vis then
            local tc = type(vis.getTextureChoice) == "function" and tonumber(vis:getTextureChoice()) or nil
            if tc ~= nil and tc >= 0 then
                entry.textureChoice = math.floor(tc)
            end
            local bt = type(vis.getBaseTexture) == "function" and tonumber(vis:getBaseTexture()) or nil
            if bt ~= nil and bt >= 0 then
                entry.baseTexture = math.floor(bt)
            end
        end
    end)
end

local function applyItemVisualFields(created, entry)
    if not created or type(entry) ~= "table" then return end
    pcall(function()
        local vis = type(created.getVisual) == "function" and created:getVisual() or nil
        if type(entry.tint) == "table" then
            local r = tonumber(entry.tint.r) or tonumber(entry.tint[1])
            local g = tonumber(entry.tint.g) or tonumber(entry.tint[2])
            local b = tonumber(entry.tint.b) or tonumber(entry.tint[3])
            if r ~= nil and g ~= nil and b ~= nil then
                if r > 1 or g > 1 or b > 1 then
                    r = r / 255.0
                    g = g / 255.0
                    b = b / 255.0
                end
                r = math.max(0.0, math.min(1.0, r))
                g = math.max(0.0, math.min(1.0, g))
                b = math.max(0.0, math.min(1.0, b))
                if type(created.setColorRed) == "function" then created:setColorRed(r) end
                if type(created.setColorGreen) == "function" then created:setColorGreen(g) end
                if type(created.setColorBlue) == "function" then created:setColorBlue(b) end
                if Color and type(created.setColor) == "function" then
                    created:setColor(Color.new(r, g, b, 1.0))
                end
                if type(created.setCustomColor) == "function" then
                    created:setCustomColor(true)
                end
                if vis and ImmutableColor and type(vis.setTint) == "function" then
                    vis:setTint(ImmutableColor.new(r, g, b, 1.0))
                end
            end
        end
        if vis then
            if entry.textureChoice ~= nil and tonumber(entry.textureChoice) ~= nil and type(vis.setTextureChoice) == "function" then
                vis:setTextureChoice(math.floor(tonumber(entry.textureChoice)))
            end
            if entry.baseTexture ~= nil and tonumber(entry.baseTexture) ~= nil and type(vis.setBaseTexture) == "function" then
                vis:setBaseTexture(math.floor(tonumber(entry.baseTexture)))
            end
        end
    end)
end

local function serializeContainerItems(inv, depth)
    if not inv or (depth or 0) > 2 then return {} end
    local out = {}
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return out end
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            local entry = nil
            pcall(function()
                local ft = type(it.getFullType) == "function" and it:getFullType() or nil
                if ft and ft ~= "" then
                    entry = { fullType = tostring(ft) }
                    if type(it.getCondition) == "function" then
                        entry.condition = tonumber(it:getCondition())
                    end
                    extractItemVisualFields(it, entry)
                    if type(it.IsInventoryContainer) == "function" and it:IsInventoryContainer() then
                        local subInv = type(it.getItemContainer) == "function" and it:getItemContainer() or nil
                        if subInv then
                            entry.subItems = serializeContainerItems(subInv, (depth or 0) + 1)
                        end
                    end
                end
            end)
            if entry then
                table.insert(out, entry)
            end
        end
    end
    return out
end

function LivingWorldNPC.restoreContainerItems(inv, savedList, depth)
    if not inv or type(savedList) ~= "table" or (depth or 0) > 2 then return end
    for _, entry in ipairs(savedList) do
        if type(entry) == "table" and entry.fullType and entry.fullType ~= "" then
            pcall(function()
                local created = type(inv.AddItem) == "function" and inv:AddItem(tostring(entry.fullType)) or nil
                if created then
                    if entry.condition ~= nil and type(created.setCondition) == "function" then
                        created:setCondition(tonumber(entry.condition) or created:getCondition())
                    end
                    applyItemVisualFields(created, entry)
                    if type(entry.subItems) == "table" and #entry.subItems > 0 then
                        local subInv = type(created.getItemContainer) == "function" and created:getItemContainer() or nil
                        if subInv then
                            LivingWorldNPC.restoreContainerItems(subInv, entry.subItems, (depth or 0) + 1)
                        end
                    end
                end
            end)
        end
    end
end

local function restoreContainerItems(inv, savedList, depth)
    return LivingWorldNPC.restoreContainerItems(inv, savedList, depth)
end

local function getItemWearLocation(item)
    if not item then return nil end
    local loc = nil
    pcall(function()
        if type(item.getBodyLocation) == "function" then
            local l = item:getBodyLocation()
            if l ~= nil and tostring(l) ~= "" then loc = l end
        end
        if loc == nil and type(item.canBeEquipped) == "function" then
            local l = item:canBeEquipped()
            if l ~= nil and tostring(l) ~= "" then loc = l end
        end
    end)
    return loc
end

function LivingWorldNPC.syncWornClothesFromInventory(char, isCorpse)
    if not char then return false end
    local inv = (type(char.getInventory) == "function" and char:getInventory())
        or (type(char.getContainer) == "function" and char:getContainer())
        or nil
    local worn = type(char.getWornItems) == "function" and char:getWornItems() or nil
    if not inv or not worn then return false end

    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return false end

    local changed = false
    local invSet = {}
    local desiredByLoc = {}
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            invSet[item] = true
            pcall(function()
                local isClothing = (type(item.IsClothing) == "function" and item:IsClothing() == true)
                    or (type(item.isClothing) == "function" and item:isClothing() == true)
                local isBag = (type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() == true)
                if isClothing or isBag then
                    local loc = getItemWearLocation(item)
                    if loc ~= nil then
                        local locKey = tostring(loc)
                        local curWornAtLoc = (type(worn.getItem) == "function") and worn:getItem(loc) or nil
                        if not desiredByLoc[locKey] then
                            desiredByLoc[locKey] = { loc = loc, item = item }
                        elseif curWornAtLoc == item then
                            desiredByLoc[locKey] = { loc = loc, item = item }
                        end
                    end
                end
            end)
        end
    end

    -- Remove pecas/mochilas/acessorios que estavam equipados mas sairam do inventario do NPC
    local toRemove = {}
    if type(worn.size) == "function" and type(worn.get) == "function" then
        for wi = 0, worn:size() - 1 do
            pcall(function()
                local wiEntry = worn:get(wi)
                local wItem = wiEntry and type(wiEntry.getItem) == "function" and wiEntry:getItem() or nil
                local wLoc = wiEntry and type(wiEntry.getLocation) == "function" and wiEntry:getLocation() or nil
                local isBandage = wiEntry and type(wiEntry.isBandageOrWound) == "function" and wiEntry:isBandageOrWound() == true
                if (not isBandage) and wItem then
                    local locKey = wLoc and tostring(wLoc) or ""
                    local desired = (locKey ~= "") and desiredByLoc[locKey] or nil
                    if (not invSet[wItem]) or (not desired) or (desired.item ~= wItem) then
                        table.insert(toRemove, { loc = wLoc, item = wItem })
                    end
                end
            end)
        end
    end

    for _, rem in ipairs(toRemove) do
        pcall(function()
            if (not isCorpse) and type(char.removeWornItem) == "function" and rem.item then
                char:removeWornItem(rem.item)
                changed = true
            elseif rem.loc and type(worn.setItem) == "function" then
                worn:setItem(rem.loc, nil)
                changed = true
            elseif rem.item and type(worn.remove) == "function" then
                worn:remove(rem.item)
                changed = true
            end
        end)
    end

    -- Equipa pecas/mochilas/acessorios presentes no inventario
    for _, entry in pairs(desiredByLoc) do
        pcall(function()
            local curWorn = (type(worn.getItem) == "function") and worn:getItem(entry.loc) or nil
            if curWorn ~= entry.item then
                if (not isCorpse) and type(char.setWornItem) == "function" then
                    char:setWornItem(entry.loc, entry.item)
                elseif type(worn.setItem) == "function" then
                    worn:setItem(entry.loc, entry.item)
                end
                changed = true
            end
        end)
    end

    -- Remove itens anexados (cinto/costas) ou armas nas maos que nao estao mais no inventario
    if not isCorpse then
        pcall(function()
            local attached = type(char.getAttachedItems) == "function" and char:getAttachedItems() or nil
            if attached and type(attached.size) == "function" and type(attached.getItemByIndex) == "function" then
                local attRemove = {}
                for ai = 0, attached:size() - 1 do
                    local attItem = attached:getItemByIndex(ai)
                    if attItem and not invSet[attItem] then
                        table.insert(attRemove, attItem)
                    end
                end
                for _, remAtt in ipairs(attRemove) do
                    if type(char.removeAttachedItem) == "function" then
                        char:removeAttachedItem(remAtt)
                        changed = true
                    elseif type(attached.remove) == "function" then
                        attached:remove(remAtt)
                        changed = true
                    end
                end
            end

            local curPrimary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
            if curPrimary and not invSet[curPrimary] then
                local ft = (type(curPrimary.getFullType) == "function") and tostring(curPrimary:getFullType()) or ""
                if ft ~= "Base.BareHands" and type(char.setPrimaryHandItem) == "function" then
                    char:setPrimaryHandItem(nil)
                    changed = true
                end
            end
            local curSecondary = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
            if curSecondary and not invSet[curSecondary] then
                local ft = (type(curSecondary.getFullType) == "function") and tostring(curSecondary:getFullType()) or ""
                if ft ~= "Base.BareHands" and type(char.setSecondaryHandItem) == "function" then
                    char:setSecondaryHandItem(nil)
                    changed = true
                end
            end
        end)
    end

    -- Verifica se o ItemVisuals esta desatualizado mesmo quando wornItems ja continha a peca
    -- (no IsoZombie do B42, onWornItemsChanged() nao reconstrui ItemVisuals sozinho).
    -- Nota: IsoDeadBody:getItemVisuals exige 1 argumento, por isso pulamos quando isCorpse == true e usamos pcall.
    local itemVisuals = nil
    if (not isCorpse) and type(char.getItemVisuals) == "function" then
        local ok, res = pcall(char.getItemVisuals, char)
        if ok then itemVisuals = res end
    end
    local needsVisualRebuild = changed
    if not needsVisualRebuild and itemVisuals and type(itemVisuals.size) == "function" then
        pcall(function()
            local wCount = (type(worn.size) == "function" and worn:size()) or 0
            if wCount ~= itemVisuals:size() then
                needsVisualRebuild = true
            end
        end)
    end

    if needsVisualRebuild then
        pcall(function()
            if itemVisuals and type(worn.getItemVisuals) == "function" then
                worn:getItemVisuals(itemVisuals)
            end
            if type(char.onWornItemsChanged) == "function" then char:onWornItemsChanged() end
            if type(char.resetModelNextFrame) == "function" then char:resetModelNextFrame() end
            if (not isCorpse) and changed and type(char.resetModel) == "function" then
                char:resetModel()
            end
            if isCorpse and type(char.invalidateRenderChunkLevel) == "function" then
                char:invalidateRenderChunkLevel(2)
            end
            if isCorpse and type(char.setInvalidateNextRender) == "function" then
                char:setInvalidateNextRender(true)
            end
        end)
    end
    return needsVisualRebuild
end

function LivingWorldNPC.saveNpcInventory(char, survivorId)
    if not char or not survivorId then return end
    LivingWorldNPC.emptyNpcBackpacks(char)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    s.inventoryItems = serializeContainerItems(inv, 0)
    LivingSurvivorData.syncToSave(s)
end

function LivingWorldNPC.restoreNpcInventory(char, survivorId)
    if not char or not survivorId then return end
    LivingWorldNPC.emptyNpcBackpacks(char)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return end
    if type(s.inventoryItems) ~= "table" or #s.inventoryItems == 0 then
        if type(s.startingInventory) == "table" and #s.startingInventory > 0
            and type(LivingSurvivorData.expandStartingInventory) == "function" then
            s.inventoryItems = LivingSurvivorData.expandStartingInventory(s.startingInventory)
        elseif s.startingInventory == nil and type(s.visual) == "table"
            and type(s.visual.clothing) == "table" and #s.visual.clothing > 0
            and type(LivingSurvivorData.expandStartingInventory) == "function" then
            s.inventoryItems = LivingSurvivorData.expandStartingInventory(s.visual.clothing)
        end
    end
    if type(s.inventoryItems) ~= "table" or #s.inventoryItems == 0 then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if items and items:size() > 0 then return end -- ja possui itens carregados
    restoreContainerItems(inv, s.inventoryItems, 0)
    LivingWorldNPC.emptyNpcBackpacks(char)
    if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
        LivingWorldNPC.syncWornClothesFromInventory(char, false)
    end
end

function LivingWorldNPC.hasNpcWristWatch(char)
    if not char or (type(char.isDead) == "function" and char:isDead()) then
        return false
    end
    local found = false
    pcall(function()
        local worn = type(char.getWornItems) == "function" and char:getWornItems() or nil
        if not worn or type(worn.size) ~= "function" or type(worn.get) ~= "function" then
            return
        end
        for wi = 0, worn:size() - 1 do
            local wiEntry = worn:get(wi)
            local wItem = wiEntry and type(wiEntry.getItem) == "function" and wiEntry:getItem() or nil
            if wItem then
                local wLoc = type(wiEntry.getLocation) == "function" and wiEntry:getLocation() or nil
                local isWristLoc = (wLoc ~= nil and string.find(string.lower(tostring(wLoc)), "wrist", 1, true) ~= nil)
                local isWatchType = (type(instanceof) == "function" and instanceof(wItem, "AlarmClockClothing") == true)
                local isWatchName = false
                if type(wItem.getFullType) == "function" then
                    local ft = string.lower(tostring(wItem:getFullType() or ""))
                    isWatchName = (string.find(ft, "watch", 1, true) ~= nil)
                end
                local isWatchTag = false
                if ItemTag and ItemTag.WATCH and type(wItem.hasTag) == "function" then
                    isWatchTag = (wItem:hasTag(ItemTag.WATCH) == true)
                end
                if isWatchType or isWatchTag or (isWristLoc and isWatchName) then
                    found = true
                    return
                end
            end
        end
    end)
    return found
end

local function collectInventoryItemsForPrompt(inv, depth, primary, secondary, worn, bagName, out)
    if not inv or (depth or 0) > 2 then return end
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return end
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            pcall(function()
                local name = (type(it.getDisplayName) == "function" and it:getDisplayName())
                    or (type(it.getName) == "function" and it:getName())
                    or (type(it.getFullType) == "function" and it:getFullType())
                    or "Item"
                local weight = 0
                if type(it.getActualWeight) == "function" then
                    weight = tonumber(it:getActualWeight()) or 0
                elseif type(it.getWeight) == "function" then
                    weight = tonumber(it:getWeight()) or 0
                end
                weight = math.floor(weight * 100 + 0.5) / 100

                local cond = type(it.getCondition) == "function" and tonumber(it:getCondition()) or nil
                local condMax = type(it.getConditionMax) == "function" and tonumber(it:getConditionMax()) or nil
                local isEquipped = (it == primary) or (it == secondary)
                    or (worn ~= nil and type(worn.contains) == "function" and worn:contains(it) == true)

                local entry = {
                    name = tostring(name),
                    weight = weight,
                    equipped = (isEquipped == true)
                }
                if cond ~= nil and condMax ~= nil and condMax > 0 then
                    entry.condition = math.max(0, math.floor(cond + 0.5))
                    entry.conditionMax = math.max(1, math.floor(condMax + 0.5))
                end
                if bagName and bagName ~= "" then
                    entry.container = tostring(bagName)
                end
                table.insert(out, entry)

                if type(it.IsInventoryContainer) == "function" and it:IsInventoryContainer() == true then
                    local subInv = type(it.getItemContainer) == "function" and it:getItemContainer() or nil
                    if subInv then
                        collectInventoryItemsForPrompt(subInv, (depth or 0) + 1, primary, secondary, worn, tostring(name), out)
                    end
                end
            end)
        end
    end
end

function LivingWorldNPC.getNpcInventoryForPrompt(char)
    local out = {}
    if not char or (type(char.isDead) == "function" and char:isDead()) then
        return out
    end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return out end
    LivingWorldNPC.emptyNpcBackpacks(char)
    local primary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
    local secondary = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
    local worn = type(char.getWornItems) == "function" and char:getWornItems() or nil
    collectInventoryItemsForPrompt(inv, 0, primary, secondary, worn, nil, out)
    return out
end

function LivingWorldNPC.getNpcCarryWeight(char)
    if not char or type(char.getInventory) ~= "function" then return 0 end
    local inv = char:getInventory()
    if not inv then return 0 end
    LivingWorldNPC.emptyNpcBackpacks(char)
    local w = 0
    pcall(function()
        if type(inv.getCapacityWeight) == "function" then
            w = tonumber(inv:getCapacityWeight()) or 0
        elseif type(inv.getContentsWeight) == "function" then
            w = tonumber(inv:getContentsWeight()) or 0
        end
    end)
    return math.floor(w * 10 + 0.5) / 10
end

-- Troca de alvo de zumbis: se o outro (player ou NPC) encurtar a distancia
-- em relacao ao alvo atual, rola 50% de chance a cada 5s por zumbi.
LivingWorldNPC._zombieSwitchCooldowns = LivingWorldNPC._zombieSwitchCooldowns or {}
LivingWorldNPC._zombieCustomTarget = LivingWorldNPC._zombieCustomTarget or {}


return LivingWorldNPC
