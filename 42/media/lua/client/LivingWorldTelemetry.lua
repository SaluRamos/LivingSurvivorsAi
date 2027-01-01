-- Telemetria textual do mundo e familiaridade por NPC.
-- O bridge pode enriquecer coordenadas com pz-map-index.json.
require "LivingRoster"
require "LivingSurvivorData"

LivingWorldTelemetry = LivingWorldTelemetry or {}
LivingWorldTelemetry.SCHEMA_VERSION = 1
LivingWorldTelemetry.MAX_OBJECTS = 16
LivingWorldTelemetry.MAX_VEHICLES = 8

local C_A_acute = string.char(193)
local C_e_acute = string.char(233)
local C_e_circ  = string.char(234)
local C_i_acute = string.char(237)

local unpackValues = unpack or table.unpack

local function call(object, methodName, ...)
    if object == nil then return nil end
    local okMethod, method = pcall(function() return object[methodName] end)
    if not okMethod or type(method) ~= "function" then return nil end
    local args = { ... }
    local ok, value = pcall(function() return method(object, unpackValues(args)) end)
    if ok then return value end
    return nil
end

local function clean(value)
    local text = string.match(tostring(value or ""), "^%s*(.-)%s*$") or ""
    if text == "" or text == "nil" or text == "unknown" then return nil end
    return text
end

local function round(value, places)
    local number = tonumber(value)
    if not number then return nil end
    local factor = 10 ^ (tonumber(places) or 0)
    return math.floor(number * factor + 0.5) / factor
end

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time and os.time() or 0) * 1000
end

local function getSquare(character)
    return call(character, "getCurrentSquare") or call(character, "getSquare")
end

local function getAreaIdForSquare(square, x, y, z)
    if not square then return nil end
    local room = call(square, "getRoom")
    local building = call(room, "getBuilding") or call(square, "getBuilding")
    local def = call(building, "getDef")
    local shop = call(room, "isShop") == true or call(def, "isShop") == true
    local residence = call(def, "isResidential") == true
    local kind = (shop or residence or room ~= nil or building ~= nil) and "building" or "exterior"
    local buildingKey = tonumber(call(def, "getKeyId"))
    local bx, by = tonumber(call(def, "getX")), tonumber(call(def, "getY"))
    local bx2, by2 = tonumber(call(def, "getX2")), tonumber(call(def, "getY2"))
    if bx and by and bx2 and by2 and bx < bx2 and by < by2 then
        return string.format("building:%d:%d:%d:%d", math.floor(bx), math.floor(by), math.floor(bx2), math.floor(by2))
    elseif buildingKey and buildingKey >= 0 then
        return "building:" .. tostring(math.floor(buildingKey))
    elseif kind ~= "exterior" then
        return string.format("building:%d:%d:%d", math.floor(x / 8), math.floor(y / 8), math.floor(z + 0.5))
    end
    return string.format("outdoor:%d:%d:%d", math.floor(x / 150), math.floor(y / 150), math.floor(z + 0.5))
end

local function getLocation(character)
    local x = tonumber(call(character, "getX")) or 0
    local y = tonumber(call(character, "getY")) or 0
    local z = tonumber(call(character, "getZ")) or 0
    local square = getSquare(character)
    local room = call(square, "getRoom")
    local building = call(room, "getBuilding") or call(square, "getBuilding")
    local def = call(building, "getDef")
    local roomName = clean(call(room, "getName"))
    local zone = call(square, "getZone")
    local zoneName = clean(call(zone, "getName"))
    local zoneType = clean(call(zone, "getType"))
    local shop = call(room, "isShop") == true or call(def, "isShop") == true
    local residence = call(def, "isResidential") == true
    local kind, buildingType = "exterior", "outside"
    if shop then
        kind, buildingType = "commercial", "shop"
    elseif residence then
        kind, buildingType = "residential", "residence"
    elseif room ~= nil or building ~= nil then
        kind, buildingType = "building", "building"
    end
    local buildingKey = tonumber(call(def, "getKeyId"))
    local bx, by = tonumber(call(def, "getX")), tonumber(call(def, "getY"))
    local bx2, by2 = tonumber(call(def, "getX2")), tonumber(call(def, "getY2"))
    local areaId = getAreaIdForSquare(square, x, y, z)
    local name = zoneName
    if not name and kind == "commercial" then
        name = "Com" .. C_e_acute .. "rcio" .. ((roomName and roomName ~= "shop") and (" (" .. roomName .. ")") or "")
    elseif not name and kind == "residential" then
        name = "Resid" .. C_e_circ .. "ncia"
    elseif not name and kind == "building" then
        name = "Edif" .. C_i_acute .. "cio"
    elseif not name then
        name = zoneType and (C_A_acute .. "rea " .. zoneType) or (C_A_acute .. "rea externa")
    end
    return {
        areaId = areaId, kind = kind, name = name, buildingType = buildingType,
        roomName = roomName, zoneName = zoneName, zoneType = zoneType, buildingKey = buildingKey,
        buildingBounds = (bx and by and bx2 and by2) and { x = bx, y = by, x2 = bx2, y2 = by2 } or nil,
        x = round(x, 1), y = round(y, 1), z = math.floor(z + 0.5)
    }
end

local function familiarityLabel(count)
    if count <= 1 then return "nova" end
    if count < 4 then return "reconhecida" end
    if count < 12 then return "familiar" end
    return "muito familiar"
end

local forEachList

local function getAreaEvidence(character, targetAreaId, radiusSquares)
    local result = { playerBuilt = 0, stockedContainers = 0, groundItems = 0 }
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return result end
    local x, y = tonumber(call(character, "getX")) or 0, tonumber(call(character, "getY")) or 0
    local z = math.floor((tonumber(call(character, "getZ")) or 0) + 0.5)
    local gx, gy = math.floor(x), math.floor(y)
    local builtNames = {
        ["wooden wall"] = true, ["wooden door"] = true, ["wooden door frame"] = true,
        ["wooden window"] = true, ["wooden floor"] = true, ["wooden fence"] = true,
        ["metal wall"] = true, ["metal door"] = true, ["metal fence"] = true
    }
    for dx = -radiusSquares, radiusSquares do
        for dy = -radiusSquares, radiusSquares do
            local square = call(cell, "getGridSquare", gx + dx, gy + dy, z)
            if square then
                local sx = tonumber(call(square, "getX")) or (gx + dx)
                local sy = tonumber(call(square, "getY")) or (gy + dy)
                local sz = tonumber(call(square, "getZ")) or z
                if getAreaIdForSquare(square, sx, sy, sz) == targetAreaId then
                    forEachList(call(square, "getObjects"), function(object)
                        local name = string.lower(clean(call(object, "getName")) or "")
                        local modData = call(object, "getModData")
                        local explicitlyBuilt = type(modData) == "table" and (
                            modData.isPlayerBuilt == true or modData.playerBuilt == true or modData.LivingPlayerBuilt == true
                        )
                        if explicitlyBuilt or builtNames[name] then
                            result.playerBuilt = result.playerBuilt + 1
                        end
                        local container = call(object, "getContainer")
                        local items = call(container, "getItems")
                        local itemCount = tonumber(call(items, "size")) or tonumber(call(container, "getCount")) or 0
                        if itemCount > 0 then result.stockedContainers = result.stockedContainers + 1 end
                    end)
                    forEachList(call(square, "getWorldObjects"), function(worldObject)
                        if call(worldObject, "getItem") then result.groundItems = result.groundItems + 1 end
                    end)
                end
            end
        end
    end
    return result
end

local function updateVisitedAreas(npcId, location, capturedAt, evidence)
    if not npcId or type(LivingSurvivorData.getSaveRoot) ~= "function" then return nil end
    local root = LivingSurvivorData.getSaveRoot()
    root.npcs = type(root.npcs) == "table" and root.npcs or {}
    local rec = type(root.npcs[npcId]) == "table" and root.npcs[npcId] or {}
    root.npcs[npcId] = rec
    rec.visitedAreas = type(rec.visitedAreas) == "table" and rec.visitedAreas or {}
    local currentId = tostring(location.areaId)
    local previousId = tostring(rec.currentAreaId or "")
    local entry
    for _, area in ipairs(rec.visitedAreas) do
        if type(area) == "table" and tostring(area.areaId or "") == currentId then
            entry = area
            break
        end
    end
    if not entry then
        entry = { areaId = currentId, visitCount = 0, evidence = { playerBuilt = 0, stockedContainers = 0, groundItems = 0 } }
        table.insert(rec.visitedAreas, entry)
    end
    if previousId ~= currentId then
        entry.visitCount = (tonumber(entry.visitCount) or 0) + 1
        entry.lastVisitedAt = capturedAt
    end
    entry.name = location.name
    entry.kind = location.kind
    entry.buildingType = location.buildingType
    entry.x, entry.y, entry.z = location.x, location.y, location.z
    entry.evidence = type(entry.evidence) == "table" and entry.evidence or { playerBuilt = 0, stockedContainers = 0, groundItems = 0 }
    for key, value in pairs(evidence or {}) do
        entry.evidence[key] = math.max(tonumber(entry.evidence[key]) or 0, tonumber(value) or 0)
    end
    rec.currentAreaId = currentId

    for _, area in ipairs(rec.visitedAreas) do
        local count = math.max(0, tonumber(area.visitCount) or 0)
        -- visitCount permanece sem teto. Familiaridade é uma escala de exibição
        -- com retornos decrescentes, e não um limite para novas visitas/bases.
        area.familiarity = math.min(1, math.floor((math.log(1 + count) / math.log(33)) * 100 + 0.5) / 100)
        area.familiarityLabel = familiarityLabel(count)
        local observed = type(area.evidence) == "table" and area.evidence or {}
        local built = tonumber(observed.playerBuilt) or 0
        local containers = tonumber(observed.stockedContainers) or 0
        local groundItems = tonumber(observed.groundItems) or 0
        local evidenceScore = math.min(1, built * 0.20 + containers * 0.12 + math.min(groundItems, 10) * 0.025)
        local visitScore = math.min(1, math.log(1 + count) / math.log(21))
        area.baseConfidence = math.floor(math.min(1, evidenceScore * 0.7 + visitScore * 0.3) * 100 + 0.5) / 100
        area.baseCandidate = evidenceScore >= 0.20 or count >= 3
        area.isBase = (built >= 2 and evidenceScore >= 0.40)
            or (count >= 4 and evidenceScore >= 0.25)
            or (containers >= 3 and groundItems >= 2 and evidenceScore >= 0.45)
    end
    local copy = {}
    for _, area in ipairs(rec.visitedAreas) do
        local row = {}
        for key, value in pairs(area) do row[key] = value end
        table.insert(copy, row)
    end
    return copy
end

forEachList = function(list, callback)
    if not list then return end
    local size = tonumber(call(list, "size"))
    local okGet, getMethod = pcall(function() return list.get end)
    if size and okGet and type(getMethod) == "function" then
        for index = 0, math.min(size, 2500) - 1 do
            local value = call(list, "get", index)
            if value then callback(value) end
        end
        return
    end
    local iterator = call(list, "iterator")
    if iterator then
        local count = 0
        while count < 2500 and call(iterator, "hasNext") == true do
            local value = call(iterator, "next")
            if value then callback(value) end
            count = count + 1
        end
    end
end

local function getNpcMap()
    local map = {}
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local character = LivingWorldNPC and LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(npc.id) or nil
        if character and call(character, "isDead") ~= true then map[character] = npc end
    end
    return map
end

local function collectNearbyNpcs(center, identityMap, range)
    local output = {}
    local cx, cy, cz = tonumber(call(center, "getX")) or 0, tonumber(call(center, "getY")) or 0, tonumber(call(center, "getZ")) or 0
    local distanceFrom = identityMap[center] and "observer_npc" or "player"
    for character, npc in pairs(identityMap) do
        if character ~= center then
            local x, y, z = tonumber(call(character, "getX")) or 0, tonumber(call(character, "getY")) or 0, tonumber(call(character, "getZ")) or 0
            local dx, dy = x - cx, y - cy
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance <= range and math.abs(z - cz) <= 1.5 then
                table.insert(output, {
                    id = tostring(npc.id),
                    fullname = tostring(npc.fullname or "Sobrevivente"),
                    distance = round(distance, 1),
                    distanceFrom = distanceFrom,
                    x = round(x, 1),
                    y = round(y, 1),
                    z = round(z, 1)
                })
            end
        end
    end
    table.sort(output, function(a, b) return (a.distance or 0) < (b.distance or 0) end)
    return output
end

local function collectZombies(center, player, identityMap, range)
    local cell = type(getCell) == "function" and getCell() or nil
    local list = call(cell, "getZombieList")
    local cx, cy, cz = tonumber(call(center, "getX")) or 0, tonumber(call(center, "getY")) or 0, tonumber(call(center, "getZ")) or 0
    local px, py, pz = tonumber(call(player, "getX")) or cx, tonumber(call(player, "getY")) or cy, tonumber(call(player, "getZ")) or cz
    local out = { nearby = 0, pursuing = 0, pursuingPlayer = 0, pursuingNpc = 0, nearbyWithoutTarget = 0, closestDistance = nil }
    local counted = {}
    local function countAround(zombie, x, y, z, playerArea)
        local dx, dy = x - (playerArea and px or cx), y - (playerArea and py or cy)
        local distance = math.sqrt(dx * dx + dy * dy)
        local level = playerArea and pz or cz
        if distance > range or math.abs(z - level) > 1.5 then return end
        local target = call(zombie, "getTarget")
        local pursuesPlayer = target == player
        local pursuesNpc = identityMap[target] ~= nil
        if not counted[zombie] then
            counted[zombie] = true
            out.nearby = out.nearby + 1
            if not out.closestDistance or distance < out.closestDistance then out.closestDistance = distance end
            if pursuesPlayer then out.pursuingPlayer = out.pursuingPlayer + 1 end
            if pursuesNpc then out.pursuingNpc = out.pursuingNpc + 1 end
            if pursuesPlayer or pursuesNpc then out.pursuing = out.pursuing + 1 end
            if not pursuesPlayer and not pursuesNpc then out.nearbyWithoutTarget = out.nearbyWithoutTarget + 1 end
        end
    end
    forEachList(list, function(zombie)
        if zombie and call(zombie, "isDead") ~= true and not (LivingWorldNPC and LivingWorldNPC.isLivingSurvivorShell and LivingWorldNPC.isLivingSurvivorShell(zombie)) then
            local x, y, z = tonumber(call(zombie, "getX")) or 0, tonumber(call(zombie, "getY")) or 0, tonumber(call(zombie, "getZ")) or 0
            countAround(zombie, x, y, z, false)
            countAround(zombie, x, y, z, true)
        end
    end)
    out.closestDistance = round(out.closestDistance, 1)
    out.summary = string.format("%d zumbi(s) por perto; %d perseguindo o grupo; %d sem alvo fixado no grupo", out.nearby, out.pursuing, out.nearbyWithoutTarget)
    return out
end

local function objectName(object)
    local name = clean(call(object, "getName")) or clean(call(object, "getObjectName"))
    if name and name ~= "IsoObject" and name ~= "Object" then return name end
    local sprite = call(object, "getSprite")
    local spriteName = clean(call(sprite, "getName"))
    if spriteName then
        local tail = string.match(spriteName, "([^%.]+)$") or spriteName
        return string.gsub(tail, "_", " ")
    end
    return nil
end

local function collectObjects(center, radiusSquares)
    local output, seen = {}, {}
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return output end
    local x, y = tonumber(call(center, "getX")) or 0, tonumber(call(center, "getY")) or 0
    local z = math.floor((tonumber(call(center, "getZ")) or 0) + 0.5)
    local gx, gy = math.floor(x), math.floor(y)
    for dx = -radiusSquares, radiusSquares do
        for dy = -radiusSquares, radiusSquares do
            local square = call(cell, "getGridSquare", gx + dx, gy + dy, z)
            forEachList(call(square, "getObjects"), function(object)
                local name = objectName(object)
                if name and not seen[name] and #output < LivingWorldTelemetry.MAX_OBJECTS then
                    seen[name] = true
                    table.insert(output, name)
                end
            end)
            forEachList(call(square, "getWorldObjects"), function(worldObject)
                local item = call(worldObject, "getItem")
                local name = clean(call(item, "getDisplayName")) or clean(call(item, "getName"))
                if name and not seen[name] and #output < LivingWorldTelemetry.MAX_OBJECTS then
                    seen[name] = true
                    table.insert(output, name)
                end
            end)
            if #output >= LivingWorldTelemetry.MAX_OBJECTS then break end
        end
        if #output >= LivingWorldTelemetry.MAX_OBJECTS then break end
    end
    table.sort(output)
    return output
end

local function getFuel(vehicle)
    local tank = call(vehicle, "getPartById", "GasTank")
    local amount = tonumber(call(tank, "getContainerContentAmount"))
    local capacity = tonumber(call(tank, "getContainerCapacity"))
    local percent = amount and capacity and capacity > 0 and math.max(0, math.min(100, amount * 100 / capacity)) or nil
    return round(amount, 2), round(capacity, 2), round(percent, 1)
end

local function collectVehicles(center, player, identityMap, range)
    local output = {}
    local cell = type(getCell) == "function" and getCell() or nil
    local cx, cy, cz = tonumber(call(center, "getX")) or 0, tonumber(call(center, "getY")) or 0, tonumber(call(center, "getZ")) or 0
    forEachList(call(cell, "getVehicles"), function(vehicle)
        local x, y, z = tonumber(call(vehicle, "getX")) or 0, tonumber(call(vehicle, "getY")) or 0, tonumber(call(vehicle, "getZ")) or 0
        local dx, dy = x - cx, y - cy
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance <= range and math.abs(z - cz) <= 2 then
            local enginePart = call(vehicle, "getPartById", "Engine")
            local condition = tonumber(call(vehicle, "getEngineCondition")) or tonumber(call(enginePart, "getCondition"))
            local amount, capacity, fuelPct = getFuel(vehicle)
            local playerInside = call(player, "getVehicle") == vehicle
            local npcInside = false
            for character in pairs(identityMap) do
                if call(character, "getVehicle") == vehicle then npcInside = true break end
            end
            local occupied = call(vehicle, "hasPassenger") == true
            local name = clean(call(vehicle, "getScriptName")) or ("Ve" .. C_i_acute .. "culo")
            name = string.gsub(name, "^[^%.]+%.", "")
            name = string.gsub(name, "_", " ")
            table.insert(output, {
                name = name, distance = round(distance, 1), x = round(x, 1), y = round(y, 1), z = math.floor(z + 0.5),
                conditionPct = round(condition, 1), fuelAmount = amount, fuelCapacity = capacity, fuelPct = fuelPct,
                hasFuel = amount ~= nil and amount > 0.1, engineRunning = call(vehicle, "isEngineRunning") == true,
                drivable = call(vehicle, "isDriveable") == true, occupied = occupied,
                functional = call(vehicle, "isDriveable") == true and condition ~= nil and condition > 0,
                ownership = (playerInside or npcInside) and "grupo" or (occupied and "ocupado_por_terceiros" or "possivelmente_abandonado")
            })
        end
    end)
    table.sort(output, function(a, b) return (a.distance or 0) < (b.distance or 0) end)
    while #output > LivingWorldTelemetry.MAX_VEHICLES do table.remove(output) end
    return output
end

local function getVisitedAreaMap()
    local result = {}
    if type(LivingSurvivorData.getSaveRoot) ~= "function" then return result end
    local root = LivingSurvivorData.getSaveRoot()
    for npcId, rec in pairs(root.npcs or {}) do
        if type(rec) == "table" and type(rec.visitedAreas) == "table" then
            local areas = {}
            for _, area in ipairs(rec.visitedAreas) do
                if type(area) == "table" then
                    local copy = {}
                    for key, value in pairs(area) do copy[key] = value end
                    table.insert(areas, copy)
                end
            end
            table.sort(areas, function(a, b)
                local ac, bc = tonumber(a.visitCount) or 0, tonumber(b.visitCount) or 0
                if ac ~= bc then return ac > bc end
                return tostring(a.areaId or "") < tostring(b.areaId or "")
            end)
            result[tostring(npcId)] = areas
        end
    end
    return result
end

function LivingWorldTelemetry.collect(player, preferredNpc)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or call(p, "isDead") == true then return nil, {} end
    local identityMap = getNpcMap()
    local focus = preferredNpc and preferredNpc.char or p
    local observerId = preferredNpc and tostring(preferredNpc.id) or nil
    local capturedAt = nowMs()
    local location = getLocation(focus)
    local visitedAreas = {}
    for character, npc in pairs(identityMap) do
        local npcLocation = getLocation(character)
        local evidence = getAreaEvidence(character, tostring(npcLocation.areaId), 5)
        local areas = updateVisitedAreas(tostring(npc.id), npcLocation, capturedAt, evidence)
        if areas then visitedAreas[tostring(npc.id)] = areas end
    end
    local nearbyNpcs = collectNearbyNpcs(focus, identityMap, 22)
    local groupMembers = {
        { id = "player", fullname = clean(call(p, "getUsername")) or clean(call(p, "getFullName")) or "Jogador", role = "player" }
    }
    if preferredNpc then
        table.insert(groupMembers, { id = tostring(preferredNpc.id), fullname = tostring(preferredNpc.fullname or "Sobrevivente"), role = "npc" })
    end
    for _, npc in ipairs(nearbyNpcs) do
        table.insert(groupMembers, { id = npc.id, fullname = npc.fullname, role = "npc" })
    end
    local worldTelemetry = {
        schemaVersion = LivingWorldTelemetry.SCHEMA_VERSION,
        capturedAt = capturedAt,
        observerNpcId = observerId,
        center = { x = location.x, y = location.y, z = location.z },
        zombies = collectZombies(focus, p, identityMap, 18),
        objects = collectObjects(focus, 3),
        nearbyNpcs = nearbyNpcs,
        groupMembers = groupMembers,
        groupCount = #groupMembers,
        vehicles = collectVehicles(focus, p, identityMap, 25),
        location = location,
        familiarity = observerId and (visitedAreas[observerId] or {}) or {},
        nearbyCommercials = {}
    }
    return worldTelemetry, getVisitedAreaMap()
end

return LivingWorldTelemetry
