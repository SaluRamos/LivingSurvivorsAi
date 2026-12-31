-- Registry for manually enabled NPC activities.
-- Animation names and action variables mirror the Build 42 player action graph.

LivingWorldNPC = LivingWorldNPC or {}
LivingNpcActivities = LivingNpcActivities or {}

local Activities = LivingNpcActivities
local ActorLib = LivingWorldNPC.ActorLib

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function nowMs()
    if LivingWorldNPC._internal and type(LivingWorldNPC._internal.getNowMs) == "function" then
        local ok, value = pcall(LivingWorldNPC._internal.getNowMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time and os.time() or 0) * 1000
end

local function copyParams(source, defaults)
    local out = {}
    for key, defaultValue in pairs(defaults or {}) do
        local value = type(source) == "table" and source[key] or nil
        if type(defaultValue) == "number" then
            value = tonumber(value) or defaultValue
            out[key] = value
        elseif type(defaultValue) == "string" then
            out[key] = (type(value) == "string" and value ~= "") and value or defaultValue
        else
            out[key] = value ~= nil and value or defaultValue
        end
    end
    return out
end

local function getConfig(survivor, id)
    if type(survivor.npcActivities) ~= "table" then survivor.npcActivities = {} end
    local definition = Activities.definitionsById[id]
    if not definition then return nil end
    local current = survivor.npcActivities[id]
    if type(current) ~= "table" then current = {} end
    current.enabled = current.enabled == true
    current.params = copyParams(current.params, definition.defaultParams)
    survivor.npcActivities[id] = current
    return current
end

local function objectDescription(object)
    if not object then return "" end
    local parts = {}
    pcall(function()
        if object.getObjectName then table.insert(parts, tostring(object:getObjectName() or "")) end
    end)
    pcall(function()
        local sprite = object.getSprite and object:getSprite() or nil
        if sprite and sprite.getName then table.insert(parts, tostring(sprite:getName() or "")) end
    end)
    pcall(function()
        if object.getClass then table.insert(parts, tostring(object:getClass() or "")) end
    end)
    return lower(table.concat(parts, " "))
end

local function squareObjects(square)
    local out = {}
    if not square then return out end
    local objects = nil
    pcall(function() objects = square:getObjects() end)
    if not objects then return out end
    local ok, size = pcall(function() return objects:size() end)
    if not ok then return out end
    for index = 0, size - 1 do
        local object = nil
        pcall(function() object = objects:get(index) end)
        if object then table.insert(out, object) end
    end
    return out
end

local function getSquare(x, y, z)
    if type(getCell) ~= "function" then return nil end
    local ok, cell = pcall(getCell)
    if not ok or not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local good, square = pcall(cell.getGridSquare, cell, math.floor(x), math.floor(y), math.floor(z))
    return good and square or nil
end

local function withinRadius(char, object, radius)
    local x, y, z = nil, nil, nil
    pcall(function()
        if object.getX then x = object:getX() end
        if object.getY then y = object:getY() end
        if object.getZ then z = object:getZ() end
    end)
    if x == nil and object.getSquare then
        pcall(function()
            local square = object:getSquare()
            if square then x, y, z = square:getX() + 0.5, square:getY() + 0.5, square:getZ() end
        end)
    end
    if x == nil then return nil end
    local dz = math.abs((tonumber(char:getZ()) or 0) - (tonumber(z) or 0))
    if dz > 0.75 then return nil end
    local dx = x - (tonumber(char:getX()) or 0)
    local dy = y - (tonumber(char:getY()) or 0)
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > (tonumber(radius) or 0) then return nil end
    return distance
end

local function findObject(char, radius, predicate)
    if not char or type(predicate) ~= "function" then return nil end
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(tonumber(radius) or 1))
    local best, bestDistance = nil, math.huge
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square then
                for _, object in ipairs(squareObjects(square)) do
                    local distance = withinRadius(char, object, radius)
                    if distance and predicate(object, square) and distance < bestDistance then
                        best, bestDistance = object, distance
                    end
                end
            end
        end
    end
    return best
end

local function isItemBroken(item)
    if not item then return true end
    local broken = false
    pcall(function()
        if type(item.isBroken) == "function" and item:isBroken() == true then
            broken = true
        elseif type(item.getCondition) == "function" and type(item.getConditionMax) == "function" then
            local cMax = tonumber(item:getConditionMax()) or 0
            local c = tonumber(item:getCondition()) or 0
            if cMax > 0 and c <= 0 then
                broken = true
            end
        end
    end)
    return broken
end

local function hasItem(char, predicate)
    local inventory = nil
    pcall(function() inventory = char:getInventory() end)
    if not inventory then return nil end
    local items = nil
    pcall(function() items = inventory:getItems() end)
    if not items then return nil end
    local ok, count = pcall(function() return items:size() end)
    if not ok then return nil end
    local containers = {}
    for index = 0, count - 1 do
        local item = nil
        pcall(function() item = items:get(index) end)
        if item then
            if predicate(item) then return item end
            pcall(function()
                if type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() == true then
                    local sub = type(item.getItemContainer) == "function" and item:getItemContainer() or nil
                    if sub then table.insert(containers, sub) end
                end
            end)
        end
    end
    for _, subInv in ipairs(containers) do
        local subItems = nil
        pcall(function() subItems = subInv:getItems() end)
        if subItems then
            local okSub, subCount = pcall(function() return subItems:size() end)
            if okSub then
                for si = 0, subCount - 1 do
                    local sItem = nil
                    pcall(function() sItem = subItems:get(si) end)
                    if sItem and predicate(sItem) then return sItem end
                end
            end
        end
    end
    return nil
end

local function hasTag(item, tagName)
    if not item or type(item.hasTag) ~= "function" or not ItemTag then return false end
    local tag = ItemTag[tagName]
    if tag == nil then return false end
    local ok, found = pcall(item.hasTag, item, tag)
    return ok and found == true
end

local function isAxe(item)
    if not item or isItemBroken(item) then return false end
    if hasTag(item, "CHOP_TREE") then return true end
    local ok, damage = pcall(function() return item and item.getTreeDamage and item:getTreeDamage() end)
    return ok and (tonumber(damage) or 0) > 0
end

local function isFishingRod(item)
    if not item or isItemBroken(item) then return false end
    if hasTag(item, "FISHING_ROD") then return true end
    local text = ""
    pcall(function()
        text = tostring((item.getFullType and item:getFullType()) or (item.getType and item:getType()) or "")
    end)
    return string.find(lower(text), "fishingrod", 1, true) ~= nil
end

local function hasBandage(item)
    if hasTag(item, "BANDAGE") then return true end
    local text = ""
    pcall(function()
        text = tostring((item.getFullType and item:getFullType()) or (item.getType and item:getType()) or "")
    end)
    text = lower(text)
    return string.find(text, "bandage", 1, true) ~= nil
        or string.find(text, "rippedsheets", 1, true) ~= nil
        or string.find(text, "rippedcloth", 1, true) ~= nil
end

local function hasWound(survivor)
    local health = survivor and survivor.health or nil
    return type(health) == "table"
        and ((tonumber(health.hp) or 100) < 100 or (type(health.wounds) == "table" and #health.wounds > 0))
end

local function isWaterSquare(square)
    local ok, water = pcall(function() return square and square.isWater and square:isWater() end)
    return ok and water == true
end

local function hasAdjacentStandableShore(square)
    if not square then return false end
    local sx, sy, sz = square:getX(), square:getY(), square:getZ()
    local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
    for ox = -1, 1 do
        for oy = -1, 1 do
            if ox ~= 0 or oy ~= 0 then
                local adj = getSquare(sx + ox, sy + oy, sz)
                if adj and not isWaterSquare(adj) then
                    if not standFn or standFn(adj) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function findWaterSquare(char, radius)
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(tonumber(radius) or 1))
    local bestShore, bestShoreDist = nil, math.huge
    local bestAny, bestAnyDist = nil, math.huge
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square and isWaterSquare(square) then
                local dx, dy = (x + 0.5) - cx, (y + 0.5) - cy
                local distance = math.sqrt(dx * dx + dy * dy)
                if distance <= radius then
                    if hasAdjacentStandableShore(square) then
                        if distance < bestShoreDist then
                            bestShore, bestShoreDist = square, distance
                        end
                    elseif distance < bestAnyDist then
                        bestAny, bestAnyDist = square, distance
                    end
                end
            end
        end
    end
    return bestShore or bestAny
end

local function findVehicle(char, radius)
    if type(getCell) ~= "function" then return nil end
    local ok, cell = pcall(getCell)
    if not ok or not cell or type(cell.getVehicles) ~= "function" then return nil end
    local okVehicles, vehicles = pcall(cell.getVehicles, cell)
    if not okVehicles or not vehicles then return nil end
    local okSize, count = pcall(function() return vehicles:size() end)
    if not okSize then return nil end
    local best, bestDistance = nil, math.huge
    for index = 0, count - 1 do
        local vehicle = nil
        pcall(function() vehicle = vehicles:get(index) end)
        local distance = vehicle and withinRadius(char, vehicle, radius) or nil
        if distance and distance < bestDistance then
            best, bestDistance = vehicle, distance
        end
    end
    return best
end

local function isFurnitureCandidate(object)
    return ActorLib and type(ActorLib.isFurnitureSpriteCandidate) == "function"
        and ActorLib.isFurnitureSpriteCandidate(object) == true
end

local function resolveSeat(char, object)
    if not ActorLib or type(ActorLib.resolveFurnitureSeatPlan) ~= "function" then return nil end
    local ok, plan = pcall(ActorLib.resolveFurnitureSeatPlan, char, object)
    return ok and plan or nil
end

local function findSeatNearObject(char, target, radius, toiletOnly)
    if not target then return nil end
    if toiletOnly then
        if isFurnitureCandidate(target) then return resolveSeat(char, target) end
        return nil
    end
    local tx, ty, tz = nil, nil, nil
    pcall(function()
        local square = target:getSquare()
        if square then tx, ty, tz = square:getX(), square:getY(), square:getZ() end
    end)
    if tx == nil then return nil end
    local seatRange = math.max(2, math.min(4, math.floor((tonumber(radius) or 4) / 2)))
    local bestPlan, bestDistance = nil, math.huge
    for x = tx - seatRange, tx + seatRange do
        for y = ty - seatRange, ty + seatRange do
            local square = getSquare(x, y, tz)
            for _, object in ipairs(squareObjects(square)) do
                if isFurnitureCandidate(object) then
                    local plan = resolveSeat(char, object)
                    if plan then
                        local dx, dy = (tonumber(plan.seatX) or x) - tx, (tonumber(plan.seatY) or y) - ty
                        local distance = math.sqrt(dx * dx + dy * dy)
                        if distance < bestDistance then
                            bestPlan, bestDistance = plan, distance
                        end
                    end
                end
            end
        end
    end
    return bestPlan
end

local function findContainerObject(char, radius)
    return findObject(char, radius, function(object)
        local container = nil
        pcall(function() if object.getContainer then container = object:getContainer() end end)
        if not container then return false end
        local items = nil
        pcall(function() items = container:getItems() end)
        if not items then return false end
        local ok, count = pcall(function() return items:size() end)
        return ok and count > 0
    end)
end

local function currentSquare(char)
    local ok, square = pcall(function() return char:getCurrentSquare() end)
    if ok and square then return square end
    return getSquare(char:getX(), char:getY(), char:getZ())
end

local function startBumpAnimation(char, bumpType, hideWeapon)
    if not char or type(bumpType) ~= "string" or bumpType == "" then return end
    local md = char.getModData and char:getModData() or nil
    if md then
        md.livingActivityBumpType = bumpType
        md.livingActivityHideWeapon = (hideWeapon == true)
    end
    pcall(function()
        local bh = char.getPathFindBehavior2 and char:getPathFindBehavior2() or nil
        if bh then pcall(function() bh:cancel() end) end
        if char.setMoving then char:setMoving(false) end
        if char.setRunning then char:setRunning(false) end
        if char.setHideWeaponModel then char:setHideWeaponModel(hideWeapon == true) end
        if char.setBumpFall then char:setBumpFall(false) end
        if char.setBumpDone then char:setBumpDone(false) end
        char:setVariable("ALifeActor", true)
        if hideWeapon == true then
            char:setVariable("ALifeWeaponHeld", false)
            char:setVariable("ALifeAimWalk", false)
        end
        char:setVariable("BumpFall", false)
        char:setVariable("BumpDone", false)
        char:setVariable("BumpAnimFinished", false)
        char:setVariable("bMoving", false)
        char:setVariable("bPathfind", false)
        char:setVariable("BumpType", bumpType)
        if char.setBumpType then char:setBumpType(bumpType) end
        if BumpedState and char.changeState and char.getCurrentState
            and char:getCurrentState() ~= BumpedState.instance() then
            char:changeState(BumpedState.instance())
        end
    end)
end

local function stopBumpAnimation(char)
    if not char then return end
    local md = char.getModData and char:getModData() or nil
    if md then
        md.livingActivityBumpType = nil
        md.livingActivityHideWeapon = nil
    end
    pcall(function()
        if char.setHideWeaponModel then char:setHideWeaponModel(false) end
        if char.clearVariable then char:clearVariable("BumpType") else char:setVariable("BumpType", "") end
        char:setVariable("BumpDone", true)
        char:setVariable("BumpAnimFinished", true)
        char:setVariable("BumpFall", false)
        if char.setBumpType then char:setBumpType("") end
        if BumpedState and ZombieIdleState and char.changeState and char.getCurrentState
            and char:getCurrentState() == BumpedState.instance() then
            char:changeState(ZombieIdleState.instance())
        end
    end)
end

local function activityCondition(definition, char, survivor, params)
    if type(definition.condition) ~= "function" then
        return nil, "atividade sem condição de início"
    end
    return definition.condition(char, survivor, params)
end

local function resolveBumpType(definition, params, target, survivor)
    if type(definition.getBumpType) == "function" then
        return definition.getBumpType(params, target, survivor)
    end
    return definition.bumpType
end

local equipActivityItem

local definitions = {
    {
        id = "fishing", label = "Pescar", bumpType = "ALifeFishingIdle", targetKind = "water",
        conditionText = "Vara de pesca equipada ou no inventário e água no raio.",
        defaultParams = { durationSec = 20, searchRadius = 8 }
    },
    {
        id = "exercise", label = "Exercitar-se", targetKind = "none",
        conditionText = "Sem combate ativo. O tipo de exercício escolhe o clipe do jogador.",
        defaultParams = { durationSec = 20, exerciseType = "squats" }
    },
    {
        id = "wash_sink", label = "Lavar-se na pia", bumpType = "ALifeWashFace", targetKind = "sink",
        conditionText = "Pia dentro do raio configurado.",
        defaultParams = { durationSec = 12, searchRadius = 4 }
    },
    {
        id = "mechanics", label = "Mecânica no capô", bumpType = "ALifeVehicleWorkMid", targetKind = "vehicle",
        conditionText = "Veículo dentro do raio configurado.",
        defaultParams = { durationSec = 18, searchRadius = 5 }
    },
    {
        id = "scavenge", label = "Coletar recursos", bumpType = "ALifeGroundGather", targetKind = "outdoors",
        conditionText = "NPC em área externa.",
        defaultParams = { durationSec = 18 }
    },
    {
        id = "chop_tree", label = "Cortar árvore", bumpType = "ALifeChopTree", targetKind = "tree",
        conditionText = "Machado disponível e árvore dentro do raio.",
        defaultParams = { durationSec = 20, searchRadius = 10 }
    },
    {
        id = "watch_tv", label = "Assistir TV", targetKind = "television_seat", requiresSeat = true,
        conditionText = "TV e assento com SeatingData próximos.",
        defaultParams = { durationSec = 30, searchRadius = 8 }
    },
    {
        id = "cook", label = "Cozinhar", bumpType = "ALifeCook", targetKind = "cooking_surface",
        conditionText = "Fogão, forno ou churrasqueira dentro do raio.",
        defaultParams = { durationSec = 18, searchRadius = 4 }
    },
    {
        id = "self_treat", label = "Tratar ferimentos", targetKind = "bandage",
        conditionText = "Ferimento registrado e atadura ou tecido rasgado no inventário.",
        defaultParams = { durationSec = 12 }
    },
    {
        id = "toilet", label = "Usar o banheiro", targetKind = "toilet_seat", requiresSeat = true,
        conditionText = "Vaso sanitário com assento compatível com SeatingData.",
        defaultParams = { durationSec = 15, searchRadius = 5 }
    },
    {
        id = "loot_house", label = "Lotear casas", targetKind = "container",
        conditionText = "Recipiente com itens dentro do raio.",
        defaultParams = { durationSec = 12, searchRadius = 5 }
    },
    {
        id = "transfer_items", label = "Transferir itens", bumpType = "ALifeSearchMid", targetKind = "inventory",
        conditionText = "Inventário do NPC contém pelo menos um item.",
        defaultParams = { durationSec = 8 }
    }
}

local function stopActivitySound(char, soundRef)
    if not char or soundRef == nil then return end
    pcall(function()
        if type(char.stopOrTriggerSound) == "function" then
            char:stopOrTriggerSound(soundRef)
        elseif type(char.getEmitter) == "function" then
            local em = char:getEmitter()
            if em and type(em.stopSound) == "function" then
                em:stopSound(soundRef)
            end
        end
    end)
end

local function playActivitySound(char, soundName)
    if not char or type(soundName) ~= "string" or soundName == "" then return nil end
    local ref = nil
    pcall(function()
        if type(char.playSound) == "function" then
            ref = char:playSound(soundName)
        elseif type(char.getEmitter) == "function" then
            local em = char:getEmitter()
            if em and type(em.playSound) == "function" then
                ref = em:playSound(soundName)
            end
        end
    end)
    return ref
end

local function createCaughtFishForNpc(char, survivorId, waterSquare)
    local fishItem = nil
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(survivorId) or {}
    local fishLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Pesca"]) or 0)))

    pcall(function()
        if type(Fishing) == "table" and type(Fishing.fishes) == "table" and #Fishing.fishes > 0 then
            local wx = (waterSquare and waterSquare.getX and waterSquare:getX()) or math.floor(char:getX())
            local wy = (waterSquare and waterSquare.getY and waterSquare:getY()) or math.floor(char:getY())
            local isRiver = (type(Fishing.isRiver) == "function") and Fishing.isRiver(wx, wy) or true
            local sizeLimit = (type(Fishing.Utils) == "table" and type(Fishing.Utils.skillSizeLimit) == "table")
                and (tonumber(Fishing.Utils.skillSizeLimit[fishLvl]) or 1.9) or 1.9
            local candidates = {}
            for _, cfg in ipairs(Fishing.fishes) do
                local okLoc = (isRiver and cfg.isRiver) or ((not isRiver) and cfg.isLake) or true
                if okLoc and (tonumber(cfg.maxWeight) or 99) <= math.max(1.5, sizeLimit) then
                    table.insert(candidates, cfg)
                end
            end
            if #candidates == 0 then candidates = Fishing.fishes end
            local pickIdx = (ZombRand and ZombRand(#candidates) + 1) or math.random(1, #candidates)
            local chosen = candidates[pickIdx]
            if chosen and type(Fishing.Fish) == "table" and type(Fishing.Fish.new) == "function"
                and type(Fishing.Fish.createFish) == "function" then
                local fishObj = Fishing.Fish:new(char, nil, false, wx, wy)
                fishObj.fishingLvl = fishLvl
                fishItem = fishObj:createFish(chosen)
            elseif chosen and chosen.itemType and type(instanceItem) == "function" then
                fishItem = instanceItem(chosen.itemType)
            end
        end
    end)

    if not fishItem and type(instanceItem) == "function" then
        local fallbacks = { "Base.Bluegill", "Base.YellowPerch", "Base.WhiteCrappie", "Base.SmallmouthBass", "Base.LargemouthBass" }
        local pickIdx = (ZombRand and ZombRand(#fallbacks) + 1) or math.random(1, #fallbacks)
        pcall(function() fishItem = instanceItem(fallbacks[pickIdx]) end)
    end
    return fishItem
end

local function startFishingCycle(char, state, params, now)
    local remainingMs = math.max(4000, (tonumber(state.npcActivityEndsAtMs) or (now + 20000)) - now)
    local cycleMs = math.min(remainingMs, math.max(5500, math.min(12000, (tonumber(params and params.durationSec) or 20) * 1000)))
    local castMs = math.min(1400, math.floor(cycleMs * 0.20))
    local pullMs = math.min(2200, math.floor(cycleMs * 0.30))
    local idleMs = math.max(1200, cycleMs - castMs - pullMs)
    state.fishingData = {
        stage = "cast",
        splashDone = false,
        splashAtMs = now + math.floor(castMs * 0.72),
        idleAtMs = now + castMs,
        pullAtMs = now + castMs + idleMs,
        catchAtMs = now + castMs + idleMs + pullMs,
        soundRef = playActivitySound(char, "CastFishingLine")
    }
    state.npcActivityBumpType = "ALifeFishingCast"
end

local function isStandingTree(object)
    if not object then return false end
    local okTree = false
    pcall(function()
        local isTree = (type(instanceof) == "function" and instanceof(object, "IsoTree") == true)
        if not isTree then return end
        local idxOk = (type(object.getObjectIndex) ~= "function") or (object:getObjectIndex() >= 0)
        local hpOk = (type(object.getHealth) ~= "function") or (object:getHealth() > 0)
        okTree = idxOk and hpOk
    end)
    return okTree
end

local activityBehaviors = {
    fishing = {
        condition = function(char, _, params)
            if not hasItem(char, isFishingRod) then return nil, "requer vara de pesca no inventário" end
            local water = findWaterSquare(char, params.searchRadius)
            if not water then return nil, "requer água dentro do raio" end
            return water
        end,
        onStart = function(char, state, params)
            equipActivityItem(char, state, hasItem(char, isFishingRod))
            startFishingCycle(char, state, params, nowMs())
        end,
        onUpdate = function(char, state, params, target)
            local rod = hasItem(char, isFishingRod)
            if not rod then
                local md = char.getModData and char:getModData() or nil
                local sid = md and md.livingSurvivorId or nil
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            equipActivityItem(char, state, rod)
            if target and target.getX and target.getY and type(char.faceLocation) == "function" then
                pcall(char.faceLocation, char, target:getX() + 0.5, target:getY() + 0.5)
            end
            local fd = state.fishingData
            if not fd then
                startFishingCycle(char, state, params, nowMs())
                return
            end
            local now = nowMs()
            if fd.stage == "cast" then
                if (not fd.splashDone) and now >= (fd.splashAtMs or 0) then
                    fd.splashDone = true
                    if target and type(target.startWaterSplash) == "function" then
                        pcall(target.startWaterSplash, target, true, 0, 0)
                    end
                end
                if now >= (fd.idleAtMs or 0) then
                    stopActivitySound(char, fd.soundRef)
                    fd.soundRef = nil
                    fd.stage = "idle"
                    state.npcActivityBumpType = "ALifeFishingIdle"
                end
            elseif fd.stage == "idle" then
                if now >= (fd.pullAtMs or 0) then
                    fd.stage = "pull"
                    state.npcActivityBumpType = "ALifeFishingPull"
                    if target and type(target.startWaterSplash) == "function" then
                        pcall(target.startWaterSplash, target, true, 0, 0)
                    end
                    fd.soundRef = playActivitySound(char, "ReelFishingLineSlow")
                end
            elseif fd.stage == "pull" then
                if now >= (fd.catchAtMs or 0) then
                    stopActivitySound(char, fd.soundRef)
                    fd.soundRef = nil
                    playActivitySound(char, "PickUpFish")
                    local md = char.getModData and char:getModData() or nil
                    local sid = md and md.livingSurvivorId or nil
                    local fishItem = createCaughtFishForNpc(char, sid, target)
                    if fishItem then
                        pcall(function()
                            local inv = char:getInventory()
                            if inv and type(inv.AddItem) == "function" then
                                inv:AddItem(fishItem)
                            end
                        end)
                        local fishName = "Peixe"
                        pcall(function()
                            fishName = tostring((fishItem.getDisplayName and fishItem:getDisplayName()) or (fishItem.getName and fishItem:getName()) or "Peixe")
                        end)
                        if sid then
                            if type(LivingWorldNPC.saveNpcInventory) == "function" then
                                LivingWorldNPC.saveNpcInventory(char, sid)
                            end
                            if type(LivingWorldNPC.addNpcSkillXp) == "function" then
                                LivingWorldNPC.addNpcSkillXp(sid, "Pesca", 2)
                            end
                            if type(LivingWorldNPC.sayNpcOverhead) == "function" then
                                LivingWorldNPC.sayNpcOverhead(sid, "+1 " .. fishName)
                            end
                        end
                    end
                    local rem = (tonumber(state.npcActivityEndsAtMs) or 0) - now
                    if rem >= 5500 then
                        startFishingCycle(char, state, params, now)
                    else
                        fd.stage = "done"
                        state.npcActivityBumpType = "ALifeFishingIdle"
                    end
                end
            end
        end,
        onStop = function(char, state)
            if state and state.fishingData then
                stopActivitySound(char, state.fishingData.soundRef)
                state.fishingData = nil
            end
        end
    },
    exercise = {
        condition = function() return true end,
        getBumpType = function(params)
            local byExercise = {
                squats = "ALifeExerciseSquats",
                pushups = "ALifeExercisePushups",
                situp = "ALifeExerciseSitup",
                burpees = "ALifeExerciseBurpees"
            }
            return byExercise[string.lower(tostring(params.exerciseType or "squats"))] or "ALifeExerciseSquats"
        end,
        onStart = function(char, _, params)
            pcall(function()
                char:setVariable("ExerciseType", params.exerciseType or "squats")
                char:setVariable("ExerciseStarted", true)
                char:setVariable("ExerciseEnded", false)
            end)
        end
    },
    wash_sink = {
        condition = function(char, _, params)
            local sink = findObject(char, params.searchRadius, function(object)
                local name = objectDescription(object)
                return string.find(name, "sink", 1, true) ~= nil
                    or string.find(name, "sinks", 1, true) ~= nil
                    or string.find(name, "washbasin", 1, true) ~= nil
                    or string.find(name, "lavatorio", 1, true) ~= nil
            end)
            if not sink then return nil, "requer pia próxima" end
            return sink
        end
    },
    mechanics = {
        condition = function(char, _, params)
            local vehicle = findVehicle(char, params.searchRadius)
            if not vehicle then return nil, "requer veículo próximo" end
            return vehicle
        end
    },
    scavenge = {
        condition = function(char)
            local square = currentSquare(char)
            local outside = nil
            pcall(function() if square and square.isOutside then outside = square:isOutside() end end)
            if outside == false then return nil, "requer área externa" end
            return true
        end
    },
    chop_tree = {
        condition = function(char, _, params)
            if not hasItem(char, isAxe) then return nil, "requer machado" end
            local tree = findObject(char, params.searchRadius, function(object)
                return isStandingTree(object)
            end)
            if not tree then return nil, "requer árvore próxima" end
            return tree
        end,
        onStart = function(char, state, _, target)
            local axe = hasItem(char, isAxe)
            equipActivityItem(char, state, axe)
            pcall(function() char:setVariable("ChopTreeSpeed", 1.0) end)
            state.chopTreeData = {
                tree = target,
                axe = axe,
                nextSwingMs = nowMs() + 900
            }
        end,
        onUpdate = function(char, state, _, target)
            local md = char.getModData and char:getModData() or nil
            local sid = md and md.livingSurvivorId or nil
            local td = state.chopTreeData
            local tree = (td and td.tree) or target
            if not isStandingTree(tree) then
                if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                    LivingWorldNPC.saveNpcInventory(char, sid)
                end
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                    state.npcActivityCooldowns.chop_tree = nowMs() + 1200
                end
                return
            end

            local axe = (td and td.axe and not isItemBroken(td.axe)) and td.axe or hasItem(char, isAxe)
            if not axe then
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            if td then td.axe = axe end
            equipActivityItem(char, state, axe)
            if type(char.faceThisObject) == "function" then
                pcall(char.faceThisObject, char, tree)
            end

            local now = nowMs()
            -- Mantém a atividade ativa até a árvore cair
            state.npcActivityEndsAtMs = now + 5000

            if td and now >= (td.nextSwingMs or 0) then
                local skills = (sid and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(sid) or {}
                local axeLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Machados"]) or 0)))
                td.nextSwingMs = now + math.max(950, 1550 - (axeLvl * 50))
                pcall(function()
                    if type(tree.WeaponHit) == "function" then
                        tree:WeaponHit(char, axe)
                    end
                end)
                if sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    LivingWorldNPC.addNpcSkillXp(sid, "Machados", 1)
                    LivingWorldNPC.addNpcSkillXp(sid, "Manutencao", 1)
                end
                if not isStandingTree(tree) then
                    if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                        LivingWorldNPC.saveNpcInventory(char, sid)
                    end
                    if sid then
                        LivingWorldNPC.stopNpcActivity(sid, state)
                        state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                        state.npcActivityCooldowns.chop_tree = now + 1200
                    end
                end
            end
        end,
        onStop = function(_, state)
            if state then state.chopTreeData = nil end
        end
    },
    watch_tv = {
        condition = function(char, _, params)
            local tv = findObject(char, params.searchRadius, function(object)
                local name = objectDescription(object)
                local isTv = false
                pcall(function() isTv = instanceof and instanceof(object, "IsoTelevision") or false end)
                return isTv or string.find(name, "television", 1, true) ~= nil
                    or string.find(name, "tv", 1, true) ~= nil
            end)
            if not tv then return nil, "requer televisão próxima" end
            local plan = findSeatNearObject(char, tv, params.searchRadius, false)
            if not plan then return nil, "requer assento utilizável perto da TV" end
            return { object = tv, seatPlan = plan }
        end
    },
    cook = {
        condition = function(char, _, params)
            local surface = findObject(char, params.searchRadius, function(object)
                local name = objectDescription(object)
                return string.find(name, "stove", 1, true) ~= nil
                    or string.find(name, "oven", 1, true) ~= nil
                    or string.find(name, "bbq", 1, true) ~= nil
                    or string.find(name, "microwave", 1, true) ~= nil
                    or string.find(name, "appliances_cooking", 1, true) ~= nil
            end)
            if not surface then return nil, "requer fogão, forno ou churrasqueira próxima" end
            return surface
        end
    },
    self_treat = {
        condition = function(char, survivor)
            if not hasWound(survivor) then return nil, "sem ferimentos para tratar" end
            local bandage = hasItem(char, hasBandage)
            if not bandage then return nil, "requer atadura ou tecido rasgado" end
            return bandage
        end,
        getBumpType = function(_, _, survivor)
            local wound = survivor and survivor.health and survivor.health.wounds and survivor.health.wounds[1] or nil
            local part = lower(wound and wound.part or "")
            if string.find(part, "cabeca", 1, true) or string.find(part, "head", 1, true) then return "ALifeHeadDressing" end
            if string.find(part, "braco", 1, true) or string.find(part, "arm", 1, true) then return "ALifeBandageArm" end
            if string.find(part, "torso", 1, true) or string.find(part, "abdomen", 1, true) then return "ALifeBandageBody" end
            return "ALifeBandage"
        end,
        onStart = function(char, state, _, target) equipActivityItem(char, state, target) end
    },
    toilet = {
        condition = function(char, _, params)
            local toilet = findObject(char, params.searchRadius, function(object)
                local name = objectDescription(object)
                return string.find(name, "toilet", 1, true) ~= nil
                    or string.find(name, "wc", 1, true) ~= nil
            end)
            if not toilet then return nil, "requer vaso sanitário próximo" end
            local plan = findSeatNearObject(char, toilet, params.searchRadius, true)
            if not plan then return nil, "vaso sem assento compatível com seating data" end
            return { object = toilet, seatPlan = plan }
        end
    },
    loot_house = {
        condition = function(char, _, params)
            local containerObject = findContainerObject(char, params.searchRadius)
            if not containerObject then return nil, "requer recipiente com itens próximo" end
            return containerObject
        end,
        getBumpType = function(_, target)
            local container = nil
            pcall(function() if target and target.getContainer then container = target:getContainer() end end)
            local position = ""
            pcall(function() if container and container.getContainerPosition then position = lower(container:getContainerPosition()) end end)
            if string.find(position, "low", 1, true) then return "ALifeSearchLow" end
            if string.find(position, "high", 1, true) then return "ALifeSearchHigh" end
            return "ALifeSearchMid"
        end
    },
    transfer_items = {
        condition = function(char)
            local item = hasItem(char, function() return true end)
            if not item then return nil, "inventário vazio" end
            return item
        end,
        onStart = function(char, state, _, target) equipActivityItem(char, state, target) end
    }
}

Activities.definitions = {}
Activities.definitionsById = {}
Activities.definitionIndexById = {}
function LivingWorldNPC.registerNpcActivity(definition)
    if type(definition) ~= "table" or type(definition.id) ~= "string" or definition.id == "" then
        return false
    end
    if type(definition.label) ~= "string" or definition.label == "" then return false end
    if type(definition.defaultParams) ~= "table" then definition.defaultParams = { durationSec = 12 } end
    local index = Activities.definitionIndexById[definition.id]
    if not index then
        table.insert(Activities.definitions, definition)
        index = #Activities.definitions
        Activities.definitionIndexById[definition.id] = index
    else
        Activities.definitions[index] = definition
    end
    Activities.definitionsById[definition.id] = definition
    return true
end

for _, definition in ipairs(definitions) do
    local behavior = activityBehaviors[definition.id]
    if behavior then
        for key, value in pairs(behavior) do definition[key] = value end
    end
    LivingWorldNPC.registerNpcActivity(definition)
end

function LivingWorldNPC.getNpcActivityDefinitions()
    return Activities.definitions
end

function LivingWorldNPC.getNpcActivityConfig(survivorId, activityId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not survivor then return nil end
    return getConfig(survivor, activityId)
end

function LivingWorldNPC.setNpcActivityEnabled(survivorId, activityId, enabled)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local config = survivor and getConfig(survivor, activityId) or nil
    if not config then return false end
    config.enabled = enabled == true
    LivingSurvivorData.syncToSave(survivor)
    local state = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if not config.enabled and state and state.npcActivityId == activityId then
        LivingWorldNPC.stopNpcActivity(survivorId, state)
    end
    return true
end

function LivingWorldNPC.setNpcActivityParams(survivorId, activityId, values)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local config = survivor and getConfig(survivor, activityId) or nil
    local definition = Activities.definitionsById[activityId]
    if not config or not definition or type(values) ~= "table" then return false end
    for key, defaultValue in pairs(definition.defaultParams) do
        if values[key] ~= nil then
            if type(defaultValue) == "number" then
                local value = tonumber(values[key])
                if value then config.params[key] = value end
            elseif type(defaultValue) == "string" then
                config.params[key] = tostring(values[key])
            end
        end
    end
    config.params = copyParams(config.params, definition.defaultParams)
    config.params.durationSec = math.max(3, math.min(300, tonumber(config.params.durationSec) or 12))
    config.params.searchRadius = math.max(0, math.min(30, tonumber(config.params.searchRadius) or 0))
    local exerciseType = string.lower(tostring(config.params.exerciseType or "squats"))
    local validExerciseTypes = { squats = true, pushups = true, situp = true, burpees = true }
    if not validExerciseTypes[exerciseType] then exerciseType = "squats" end
    if definition.id == "exercise" then config.params.exerciseType = exerciseType end
    LivingSurvivorData.syncToSave(survivor)
    return true
end

function LivingWorldNPC.hasEnabledNpcActivity(survivorId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not survivor then return false end
    for _, definition in ipairs(definitions) do
        local config = getConfig(survivor, definition.id)
        if config and config.enabled then return true end
    end
    return false
end

local function clearAnimation(char)
    if not char then return end
    stopBumpAnimation(char)
    pcall(function()
        char:setVariable("ExerciseEnded", true)
        char:setVariable("FishingFinished", true)
        if char.clearVariable then
            char:clearVariable("FishingStage")
            char:clearVariable("ExerciseType")
            char:clearVariable("ExerciseStarted")
        end
        if char.resetEquippedHandsModels then char:resetEquippedHandsModels() end
    end)
end

function LivingWorldNPC.stopNpcActivity(survivorId, state)
    state = state or (LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId])
    if not state then return false end
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    if char then
        local definition = Activities.definitionsById[state.npcActivityId]
        if definition and type(definition.onStop) == "function" then
            pcall(definition.onStop, char, state, state.npcActivityParams, state.npcActivityTarget)
        end
        if ActorLib and type(ActorLib.cancelMove) == "function" then
            pcall(ActorLib.cancelMove, char)
        end
        clearAnimation(char)
        if state.npcActivityHandCaptured and type(char.setPrimaryHandItem) == "function" then
            pcall(char.setPrimaryHandItem, char, state.npcActivityPreviousPrimaryHandItem)
            pcall(function()
                if char.resetEquippedHandsModels then char:resetEquippedHandsModels() end
            end)
        end
        if ActorLib and type(ActorLib.clearPoseLock) == "function" then
            pcall(ActorLib.clearPoseLock, char)
        end
    end
    state.npcActivityId = nil
    state.npcActivityPhase = nil
    state.npcActivityApproachStartedAtMs = nil
    state.npcActivityApproachDeadlineMs = nil
    state.npcActivityStartedAtMs = nil
    state.npcActivityEndsAtMs = nil
    state.npcActivityTarget = nil
    state.npcActivityParams = nil
    state.npcActivitySeatPlan = nil
    state.npcActivityBumpType = nil
    state.npcActivityPreviousPrimaryHandItem = nil
    state.npcActivityHandCaptured = nil
    state.npcActivityRestCleared = nil
    return true
end

local function clearRestForActivity(char, state)
    if state.npcActivityRestCleared then return end
    if type(LivingWorldNPC.clearNpcRestState) == "function" then
        pcall(LivingWorldNPC.clearNpcRestState, state, char)
    end
    state.npcActivityRestCleared = true
end

local function findBestAdjacentStandable(char, tx, ty, tz, avoidWater)
    local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
    local floorZ = math.floor((tonumber(tz) or 0) + 0.5)
    local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
    local bestSq, bestDist = nil, math.huge
    local offsets = {
        { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }
    }
    for _, off in ipairs(offsets) do
        local sq = getSquare(tx + off[1], ty + off[2], floorZ)
        if sq and (not avoidWater or not isWaterSquare(sq)) and (not standFn or standFn(sq)) then
            local ax, ay = sq:getX() + 0.5, sq:getY() + 0.5
            local d = math.sqrt((ax - cx)^2 + (ay - cy)^2)
            if d < bestDist then
                bestSq, bestDist = sq, d
            end
        end
    end
    return bestSq, bestDist
end

local function getApproachPosition(char, target, definition)
    if target == nil or target == true then return nil end
    local seatPlan = (type(target) == "table") and target.seatPlan or nil
    if seatPlan then
        local plan = seatPlan
        local x, y, z = tonumber(plan.approachX), tonumber(plan.approachY), tonumber(plan.approachZ)
        if x and y and z then
            local dx, dy = x - (tonumber(char:getX()) or 0), y - (tonumber(char:getY()) or 0)
            return x, y, z, math.sqrt(dx * dx + dy * dy)
        end
    end
    local square = nil
    pcall(function()
        if target.getSquare then
            square = target:getSquare()
        elseif target.getX and target.getY and target.getZ then
            square = target
        end
    end)
    if not square then return nil end
    local tx, ty, tz = nil, nil, nil
    pcall(function() tx, ty, tz = square:getX() + 0.5, square:getY() + 0.5, square:getZ() end)
    if tx == nil then return nil end
    local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
    local dx, dy = tx - cx, ty - cy
    local distance = math.sqrt(dx * dx + dy * dy)
    local targetKind = tostring(definition and definition.targetKind or "")
    if targetKind == "water" or targetKind == "tree" then
        if distance <= 1.55 then
            return nil, nil, nil, distance
        end
        local adjSq = findBestAdjacentStandable(char, square:getX(), square:getY(), tz, targetKind == "water")
        if adjSq then
            return adjSq:getX() + 0.5, adjSq:getY() + 0.5, tz, distance
        end
    end
    if distance <= 1.5 then return nil, nil, nil, distance end
    local scale = math.max(0, (distance - 1.1) / distance)
    return cx + dx * scale, cy + dy * scale, tz, distance
end

local function approachActivityTarget(char, survivorId, state, definition, target)
    clearRestForActivity(char, state)
    if ActorLib and type(ActorLib.isPoseLocked) == "function" and ActorLib.isPoseLocked(char)
        and type(ActorLib.clearPoseLock) == "function" then
        pcall(ActorLib.clearPoseLock, char)
    end
    local x, y, z, distance = getApproachPosition(char, target, definition)
    if not x or not y or not z or (tonumber(distance) or 0) <= 1.5 then
        if LivingWorldNPC.stopMove then pcall(LivingWorldNPC.stopMove, char) end
        state.npcActivityId = nil
        state.npcActivityPhase = nil
        state.npcActivityApproachStartedAtMs = nil
        state.npcActivityApproachDeadlineMs = nil
        state.npcActivityTarget = nil
        return false
    end
    if state.npcActivityId ~= definition.id or state.npcActivityPhase ~= "approach" then
        state.npcActivityId = definition.id
        state.npcActivityPhase = "approach"
        state.npcActivityTarget = target
        state.npcActivityApproachStartedAtMs = nowMs()
        state.npcActivityApproachDeadlineMs = nowMs() + 30000
    end
    state.mode = "activity"
    if type(LivingWorldNPC.issueMove) == "function" then
        pcall(LivingWorldNPC.issueMove, char, x, y, z, false)
    end
    return true
end

equipActivityItem = function(char, state, item)
    if not char or not item or type(char.setPrimaryHandItem) ~= "function" then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    pcall(function()
        local itemContainer = type(item.getContainer) == "function" and item:getContainer() or nil
        if inv and itemContainer and itemContainer ~= inv then
            if type(itemContainer.Remove) == "function" then itemContainer:Remove(item) end
            if type(inv.AddItem) == "function" then inv:AddItem(item) end
        end
    end)
    local current = nil
    pcall(function() current = char:getPrimaryHandItem() end)
    if current == item then return end
    if not state.npcActivityHandCaptured then
        state.npcActivityPreviousPrimaryHandItem = current
        state.npcActivityHandCaptured = true
    end
    pcall(char.setPrimaryHandItem, char, item)
    pcall(function()
        if char.resetEquippedHandsModels then char:resetEquippedHandsModels() end
    end)
end

local function beginActivity(char, survivorId, survivor, state, definition, params, target)
    clearRestForActivity(char, state)
    if ActorLib and type(ActorLib.clearPoseLock) == "function" then
        pcall(ActorLib.clearPoseLock, char)
    end
    if definition.requiresSeat then
        local seatPlan = target and target.seatPlan or nil
        if not seatPlan or not ActorLib or type(ActorLib.enterFurnitureSit) ~= "function" then return false end
        if not ActorLib.enterFurnitureSit(char, seatPlan) then return false end
        state.npcActivitySeatPlan = seatPlan
    else
        state.npcActivitySeatPlan = nil
        if type(LivingWorldNPC.stopMove) == "function" then
            pcall(LivingWorldNPC.stopMove, char)
        elseif ActorLib and type(ActorLib.cancelMove) == "function" then
            pcall(ActorLib.cancelMove, char)
        end
    end

    local now = nowMs()
    state.npcActivityId = definition.id
    state.npcActivityStartedAtMs = now
    state.npcActivityEndsAtMs = now + (tonumber(params.durationSec) or 12) * 1000
    state.npcActivityTarget = target
    state.npcActivityParams = params
    state.npcActivityBumpType = resolveBumpType(definition, params, target, survivor)
    state.npcActivityPhase = "running"
    state.mode = "activity"
    local faceTarget = target
    if type(target) == "table" and target.object then faceTarget = target.object end
    if faceTarget and faceTarget ~= true then
        local faced = false
        local isWorldObject = false
        if type(instanceof) == "function" then
            local ok, result = pcall(instanceof, faceTarget, "IsoObject")
            isWorldObject = ok and result == true
        else
            local targetKind = tostring(definition.targetKind or "")
            local hasSquareMethod = false
            pcall(function() hasSquareMethod = type(faceTarget.getSquare) == "function" end)
            isWorldObject = targetKind ~= "inventory" and targetKind ~= "bandage" and hasSquareMethod
        end
        if isWorldObject and type(char.faceThisObject) == "function" then
            faced = pcall(char.faceThisObject, char, faceTarget)
        end
        if not faced and type(char.faceLocation) == "function" then
            pcall(function()
                if faceTarget.getX and faceTarget.getY then
                    char:faceLocation(faceTarget:getX() + 0.5, faceTarget:getY() + 0.5)
                end
            end)
        end
    end
    if type(definition.onStart) == "function" then
        pcall(definition.onStart, char, state, params, target, survivor)
    end
    if state.npcActivityBumpType then
        startBumpAnimation(char, state.npcActivityBumpType, definition.id == "exercise")
    end
    return true
end

local function maintainActivity(char, state, definition)
    if type(definition.onUpdate) == "function" then
        pcall(definition.onUpdate, char, state, state.npcActivityParams, state.npcActivityTarget)
    end
    if not state.npcActivityId then return end
    if state.npcActivityBumpType then
        startBumpAnimation(char, state.npcActivityBumpType, definition.id == "exercise")
    end
    if definition.id == "exercise" then
        pcall(function() char:setVariable("ExerciseEnded", false) end)
    end
    if state.npcActivitySeatPlan and ActorLib and type(ActorLib.applyPoseLockFrame) == "function" then
        local ok, lock = pcall(ActorLib.getPoseLock, char)
        if ok and lock then pcall(ActorLib.applyPoseLockFrame, char, lock) end
    end
end

function LivingWorldNPC.stepNpcActivities(char, survivorId, survivor, state)
    if not char or not survivor or not state then return false end
    local activeId = state.npcActivityId
    local now = nowMs()
    if activeId then
        local definition = Activities.definitionsById[activeId]
        local config = definition and getConfig(survivor, activeId) or nil
        if not definition or not config or not config.enabled then
            LivingWorldNPC.stopNpcActivity(survivorId, state)
        elseif state.npcActivityPhase == "approach" then
            if now >= (tonumber(state.npcActivityApproachDeadlineMs) or 0) then
                state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                state.npcActivityCooldowns[activeId] = now + 5000
                LivingWorldNPC.stopNpcActivity(survivorId, state)
                return false
            end
            local target, reason = activityCondition(definition, char, survivor, config.params)
            if not target then
                state.npcActivityReasons = state.npcActivityReasons or {}
                state.npcActivityReasons[activeId] = reason or "condição indisponível"
                LivingWorldNPC.stopNpcActivity(survivorId, state)
                return false
            end
            if approachActivityTarget(char, survivorId, state, definition, target) then return true end
            if beginActivity(char, survivorId, survivor, state, definition, config.params, target) then return true end
            return false
        elseif now >= (tonumber(state.npcActivityEndsAtMs) or 0) then
            LivingWorldNPC.stopNpcActivity(survivorId, state)
            state.npcActivityCooldowns = state.npcActivityCooldowns or {}
            state.npcActivityCooldowns[activeId] = now + 2500
            state.npcActivityCursor = ((Activities.definitionIndexById[activeId] or 0) % #definitions) + 1
            return false
        else
            maintainActivity(char, state, definition)
            return true
        end
    end

    state.npcActivityCooldowns = state.npcActivityCooldowns or {}
    local startIndex = math.max(1, math.min(#definitions, math.floor(tonumber(state.npcActivityCursor) or 1)))
    for offset = 0, #definitions - 1 do
        local definitionIndex = ((startIndex + offset - 1) % #definitions) + 1
        local definition = definitions[definitionIndex]
        local config = getConfig(survivor, definition.id)
        if config and config.enabled and now >= (tonumber(state.npcActivityCooldowns[definition.id]) or 0) then
            local target, reason = activityCondition(definition, char, survivor, config.params)
            if target then
                if approachActivityTarget(char, survivorId, state, definition, target) then
                    return true
                elseif beginActivity(char, survivorId, survivor, state, definition, config.params, target) then
                    return true
                end
            else
                state.npcActivityReasons = state.npcActivityReasons or {}
                state.npcActivityReasons[definition.id] = reason or "condição indisponível"
            end
        end
    end
    return false
end

function LivingWorldNPC.getNpcActivityStatus(survivorId, activityId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local definition = Activities.definitionsById[activityId]
    local config = survivor and getConfig(survivor, activityId) or nil
    if not survivor or not definition or not config then return "Indisponível" end
    if not config.enabled then return "Desativada" end
    local state = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if state and state.npcActivityId == activityId then
        return state.npcActivityPhase == "approach" and "Indo até o local" or "Executando"
    end
    if state and state.npcActivityId then return "Aguardando outra ação" end
    if state and state.npcActivityCooldowns
        and nowMs() < (tonumber(state.npcActivityCooldowns[activityId]) or 0) then
        return "Aguardando intervalo"
    end
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    if not char then return "Aguardando NPC no mundo" end
    local target, reason = activityCondition(definition, char, survivor, config.params)
    if not target then return "Aguardando: " .. tostring(reason or "condição") end
    return "Pronta"
end

return Activities
