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

-- Calcula capacidade maxima de carga do NPC com a formula exata:
--   cargaBase = 8 + Forca (ex.: Forca 5 => 13; Forca 7 => 15)
--   para cada mochila encontrada no inventario:
--     pesoMochila = capacidade * (1 - reducaoDePeso / 100)
--     cargaTotal  = capacidade + (cargaBase - pesoMochila)
--   seleciona a mochila que permite carregar MAIS peso.
function LivingWorldNPC.calculateNpcMaxCarry(char, survivorId)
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

    return {
        baseCarry = baseCarry,
        maxCarry = math.floor(bestTotal * 10 + 0.5) / 10,
        bestBagName = bestBagName,
        bestBagCapacity = bestBagCapacity,
        bestBagReduction = bestBagReduction
    }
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
    local desiredByLoc = {}
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item then
            pcall(function()
                local isClothing = (type(item.IsClothing) == "function" and item:IsClothing() == true)
                    or (type(item.isClothing) == "function" and item:isClothing() == true)
                local isBag = (type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() == true)
                if isClothing or isBag then
                    local loc = getItemWearLocation(item)
                    if loc ~= nil then
                        desiredByLoc[loc] = item
                        local curWorn = (type(worn.getItem) == "function") and worn:getItem(loc) or nil
                        if curWorn ~= item then
                            if (not isCorpse) and type(char.setWornItem) == "function" then
                                char:setWornItem(loc, item)
                            elseif type(worn.setItem) == "function" then
                                worn:setItem(loc, item)
                            end
                            changed = true
                        end
                    end
                end
            end)
        end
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
    if not needsVisualRebuild and itemVisuals and type(itemVisuals.size) == "function" and type(worn.getItems) == "function" then
        pcall(function()
            local wList = worn:getItems()
            if wList and type(wList.size) == "function" and wList:size() ~= itemVisuals:size() then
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
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    s.inventoryItems = serializeContainerItems(inv, 0)
    LivingSurvivorData.syncToSave(s)
end

function LivingWorldNPC.restoreNpcInventory(char, survivorId)
    if not char or not survivorId then return end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s or type(s.inventoryItems) ~= "table" or #s.inventoryItems == 0 then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if items and items:size() > 0 then return end -- ja possui itens carregados
    restoreContainerItems(inv, s.inventoryItems, 0)
end

function LivingWorldNPC.getNpcCarryWeight(char)
    if not char or type(char.getInventory) ~= "function" then return 0 end
    local inv = char:getInventory()
    if not inv then return 0 end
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
