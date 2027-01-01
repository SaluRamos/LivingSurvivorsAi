--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcRest.lua
    Descricao: Modo de descanso usando LivingNpcActorLib + SeatingManager (B42).
      - Caminha sempre ate o tile walkable na frente/lado da cadeira (nunca no tile solido da cadeira).
      - Usa SeatingManager:getTranslation + setSittingOnFurniture + SitOnFurnitureStarted
        para alinhar altura e assento exatamente como o player (sem sentar no ar).
      - Delega trava de 60 FPS para ActorLib.onZombieUpdate (sem tremor/vibracao).
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"
local ActorLib = require "npc/LivingNpcActorLib"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end

function LivingWorldNPC.isPlayerRestingOrSleeping(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or (type(p.isDead) == "function" and p:isDead()) then return false end
    local resting = false
    pcall(function()
        if (type(p.isAsleep) == "function" and p:isAsleep() == true)
            or (type(p.isResting) == "function" and p:isResting() == true)
            or (type(p.isSittingOnFurniture) == "function" and p:isSittingOnFurniture() == true)
            or (type(p.isSitOnGround) == "function" and p:isSitOnGround() == true) then
            resting = true
        end
    end)
    return resting
end

function LivingWorldNPC.isNpcResting(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return (s and s.resting == true) or false
end

function LivingWorldNPC.clearNpcRestState(st, char)
    if st and st.restActionName and type(LivingWorldNPC._internal.endRestActionItem) == "function" then
        LivingWorldNPC._internal.endRestActionItem(char, st)
    end
    if st then
        st.restTargetX = nil
        st.restTargetY = nil
        st.restTargetZ = nil
        st.restFurnitureName = nil
        st.restFurnitureObj = nil
        st.restPlan = nil
        st.restPhase = nil
        st.restWalkStartMs = nil
        st.restPrevX = nil
        st.restPrevY = nil
        st.restStuckSinceMs = nil
        st.restActionName = nil
        st.restActionUntilMs = nil
        st.restActionNextMs = nil
        st.manualRestAction = nil
    end
    if char and not char:isDead() then
        LivingWorldNPC._internal.stopNpcRestVisual(char)
    end
end

function LivingWorldNPC.setNpcResting(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    if type(LivingWorldNPC.setNpcAction) == "function" then
        if flag then
            LivingWorldNPC.setNpcAction(survivorId, "rest", { silent = true })
        elseif LivingWorldNPC.getNpcActiveAction(survivorId) == "rest" then
            LivingWorldNPC.setNpcAction(survivorId, "none", { silent = true })
        end
        LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Vou descansar um pouco." or "De volta em pe!")
        return flag
    end
    if flag and type(LivingWorldNPC.clearOtherNpcActions) == "function" then
        LivingWorldNPC.clearOtherNpcActions(survivorId, "rest")
    end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.resting = flag
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    local st = LivingWorldNPC.aiState[survivorId]
    if st then
        st.restTriggeredByPlayer = false
        st.idleStartedMs = getNowMs()
        st.idleAnchorX = nil
        st.idleAnchorY = nil
        st.idleAnchorZ = nil
    end
    LivingWorldNPC.clearNpcRestState(st, (not flag) and ch or nil)
    if ch and not ch:isDead() and not flag then
        LivingWorldNPC._internal.applyNpcStandUp(ch)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Vou descansar um pouco." or "De volta em pe!")
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return flag
end

local function isRestSpotReservedByOthers(tx, ty, tz, seatX, seatY, selfChar, minPlayerChebyshev)
    local selfMd = (selfChar and type(selfChar.getModData) == "function") and selfChar:getModData() or nil
    local selfId = selfMd and selfMd.livingSurvivorId or nil
    local checkX = seatX or tx
    local checkY = seatY or ty
    local floorZ = math.floor((tonumber(tz) or 0) + 0.5)

    local p = (type(getPlayer) == "function") and getPlayer() or nil
    if p and (not (type(p.isDead) == "function" and p:isDead())) then
        local pz = math.floor((tonumber(p:getZ()) or 0) + 0.5)
        if pz == floorZ then
            local dx = math.abs((tonumber(p:getX()) or 0) - checkX)
            local dy = math.abs((tonumber(p:getY()) or 0) - checkY)
            local d = math.sqrt(dx * dx + dy * dy)
            -- PlayerSitOnFurnitureState.isVisibleZombieNearby acorda o jogador apenas
            -- no anel de 1 tile ao redor do jogador. Para moveis, >= 1.55 tiles basta;
            -- para chao, mantém uma margem confortavel.
            local limit = minPlayerChebyshev or 1.55
            if d < limit then
                return true
            end
        end
    end

    for otherId, st in pairs(LivingWorldNPC.aiState or {}) do
        if otherId ~= selfId and st then
            local ox = (st.restPlan and st.restPlan.seatX) or st.restTargetX
            local oy = (st.restPlan and st.restPlan.seatY) or st.restTargetY
            local oz = (st.restPlan and st.restPlan.seatZ) or st.restTargetZ
            if ox and oy and math.floor((tonumber(oz) or 0) + 0.5) == floorZ then
                local d = ActorLib.dist2D(ox, oy, checkX, checkY)
                if d <= 0.75 then
                    return true
                end
            end
        end
    end

    for otherId, comp in pairs(LivingWorldNPC.companions or {}) do
        if otherId ~= selfId and comp and comp ~= selfChar and not comp:isDead() then
            local oz = math.floor((tonumber(comp:getZ()) or 0) + 0.5)
            if oz == floorZ then
                local d = ActorLib.dist2D(tonumber(comp:getX()) or 0, tonumber(comp:getY()) or 0, checkX, checkY)
                if d <= 0.65 then
                    return true
                end
            end
        end
    end
    return false
end

function LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, player, selfChar)
    local floorZ = math.floor((tonumber(cZ) or 0) + 0.5)
    local px = player and tonumber(player:getX()) or cX
    local py = player and tonumber(player:getY()) or cY

    local function isReachableFloorCandidate(fromSq, toSq)
        if not fromSq or not toSq then return true end
        if fromSq:getZ() ~= toSq:getZ() then return false end
        local cell = type(getCell) == "function" and getCell() or nil
        if cell and LosUtil and type(LosUtil.lineClear) == "function" and LosUtil.TestResults then
            local okLos, res = pcall(LosUtil.lineClear, cell,
                fromSq:getX(), fromSq:getY(), fromSq:getZ(),
                toSq:getX(), toSq:getY(), toSq:getZ(), false)
            if okLos and res then
                if res ~= LosUtil.TestResults.Clear and res ~= LosUtil.TestResults.ClearThroughOpenDoor then
                    return false
                end
            end
        end
        return true
    end

    local function spotValid(x, y, fromSq)
        local cell = type(getCell) == "function" and getCell() or nil
        if not cell then return true end
        local sq = cell:getGridSquare(math.floor(x), math.floor(y), floorZ)
        if not ActorLib.isSquareWalkable(sq) then return false end
        if fromSq and not isReachableFloorCandidate(fromSq, sq) then return false end
        return not isRestSpotReservedByOthers(x, y, floorZ, x, y, selfChar, 2.2)
    end

    local selfSq = (selfChar and type(selfChar.getCurrentSquare) == "function" and selfChar:getCurrentSquare())
        or (type(getCell) == "function" and getCell() and getCell():getGridSquare(math.floor(cX), math.floor(cY), floorZ))
        or nil

    -- Se a posicao atual do NPC ja e livre, walkable e longe o suficiente do player, fica nela
    if spotValid(cX, cY, nil) then
        local sq = type(getCell) == "function" and getCell():getGridSquare(math.floor(cX), math.floor(cY), floorZ) or nil
        if sq then
            return sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
        end
        return cX, cY, floorZ
    end

    -- Procura o quadrado walkable livre mais proximo e visivel (sem atravessar paredes/janelas) ao redor do NPC/player
    local dx, dy = cX - px, cY - py
    local baseAng = (dx * dx + dy * dy >= 0.01) and math.atan2(dy, dx) or 0
    for r = 2.4, 4.2, 0.8 do
        for step = 0, 7 do
            local ang = baseAng + (step * math.pi / 4.0)
            local tx = px + math.cos(ang) * r
            local ty = py + math.sin(ang) * r
            local cell = type(getCell) == "function" and getCell() or nil
            local sq = cell and cell:getGridSquare(math.floor(tx), math.floor(ty), floorZ) or nil
            if sq and ActorLib.isSquareWalkable(sq) and isReachableFloorCandidate(selfSq, sq) then
                local sx, sy, sz = sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
                if not isRestSpotReservedByOthers(sx, sy, sz, sx, sy, selfChar, 2.2) then
                    return sx, sy, sz
                end
            end
        end
    end

    if selfSq and ActorLib.isSquareWalkable(selfSq) then
        return selfSq:getX() + 0.5, selfSq:getY() + 0.5, selfSq:getZ()
    end

    local sqFallback = type(LivingWorldNPC.findSafeSquareNear) == "function"
        and LivingWorldNPC.findSafeSquareNear(cX, cY, floorZ) or nil
    if sqFallback and ActorLib.isSquareWalkable(sqFallback) and isReachableFloorCandidate(selfSq, sqFallback) then
        return sqFallback:getX() + 0.5, sqFallback:getY() + 0.5, sqFallback:getZ()
    end
    return cX, cY, floorZ
end

local function classifyFurnitureLabel(obj)
    local sp = obj and obj.getSprite and obj:getSprite() or nil
    local spName = (sp and sp.getName and string.lower(tostring(sp:getName() or ""))) or ""
    local props = sp and sp.getProperties and sp:getProperties() or nil
    local gn, cn, bedType = "", "", ""
    if props and props.get then
        pcall(function()
            gn = string.lower(tostring(props:get("GroupName") or ""))
            cn = string.lower(tostring(props:get("CustomName") or ""))
            bedType = string.lower(tostring(props:get("BedType") or ""))
        end)
    end
    local combined = gn .. " " .. cn .. " " .. spName
    if bedType ~= "" or string.find(combined, "bed") or string.find(combined, "cama") or string.find(combined, "mattress") then
        return "cama"
    elseif string.find(combined, "couch") or string.find(combined, "sofa") or string.find(combined, "loveseat") then
        return "sofa"
    elseif string.find(combined, "armchair") or string.find(combined, "recliner") then
        return "poltrona"
    end
    return "cadeira"
end

local function isLineOfSightClearWithoutWindow(cell, fromSq, toSq)
    if not cell or not fromSq or not toSq then return false end
    if fromSq:getZ() ~= toSq:getZ() then return false end
    if fromSq == toSq then return true end
    if not (LosUtil and type(LosUtil.lineClear) == "function" and LosUtil.TestResults) then
        return true
    end
    local okLos, res = pcall(LosUtil.lineClear, cell,
        fromSq:getX(), fromSq:getY(), fromSq:getZ(),
        toSq:getX(), toSq:getY(), toSq:getZ(), false)
    if not okLos or not res then
        return false
    end
    return (res == LosUtil.TestResults.Clear or res == LosUtil.TestResults.ClearThroughOpenDoor)
end

local function isDoorUsableForRestEdge(door, sqA, sqB, allowClosedInteriorDoor)
    if not door then return false end
    local usable = false
    pcall(function()
        if type(door.isDestroyed) == "function" and door:isDestroyed() == true then return end
        if type(door.isBarricaded) == "function" and door:isBarricaded() == true then return end
        local locked = (type(door.isLocked) == "function" and door:isLocked() == true)
            or (type(door.isLockedByKey) == "function" and door:isLockedByKey() == true)
        if locked then return end
        if type(door.IsOpen) == "function" and door:IsOpen() == true then
            usable = true
            return
        end
        if allowClosedInteriorDoor then
            local bA = sqA and sqA.getBuilding and sqA:getBuilding() or nil
            local bB = sqB and sqB.getBuilding and sqB:getBuilding() or nil
            if bA ~= nil and bA == bB then
                usable = true
            end
        end
    end)
    return usable
end

local function canReachRestSquareNoWindow(cell, startSq, targetSq, maxSteps)
    if not cell or not startSq or not targetSq then return false end
    if startSq:getZ() ~= targetSq:getZ() then return false end
    if startSq == targetSq then return true end

    local sx, sy, sz = startSq:getX(), startSq:getY(), startSq:getZ()
    local tx, ty = targetSq:getX(), targetSq:getY()
    if (math.abs(tx - sx) + math.abs(ty - sy)) > maxSteps then
        return false
    end

    local dirs = IsoDirections and {
        { dir = IsoDirections.N, dx = 0, dy = -1 },
        { dir = IsoDirections.S, dx = 0, dy = 1 },
        { dir = IsoDirections.W, dx = -1, dy = 0 },
        { dir = IsoDirections.E, dx = 1, dy = 0 },
    } or {
        { dir = nil, dx = 0, dy = -1 },
        { dir = nil, dx = 0, dy = 1 },
        { dir = nil, dx = -1, dy = 0 },
        { dir = nil, dx = 1, dy = 0 },
    }

    local visited = {}
    local function keyOf(x, y) return tostring(x) .. ":" .. tostring(y) end
    visited[keyOf(sx, sy)] = true

    local queue = { { sq = startSq, steps = 0 } }
    local head = 1
    local visitCount = 0
    local maxVisits = 240

    while head <= #queue do
        local cur = queue[head]
        head = head + 1
        local sqA = cur.sq
        if cur.steps < maxSteps then
            local ax, ay = sqA:getX(), sqA:getY()
            for _, d in ipairs(dirs) do
                local nx, ny = ax + d.dx, ay + d.dy
                local nKey = keyOf(nx, ny)
                if not visited[nKey] and math.abs(nx - sx) <= maxSteps and math.abs(ny - sy) <= maxSteps then
                    local sqB = cell:getGridSquare(nx, ny, sz)
                    if sqB and (sqB == targetSq or ActorLib.isSquareWalkable(sqB)) then
                        if not ActorLib.hasWindowBetween(sqA, sqB) then
                            local door = ActorLib.getDoorBetween(sqA, sqB)
                            local canStep = false
                            if door then
                                canStep = isDoorUsableForRestEdge(door, sqA, sqB, true)
                            elseif ActorLib.canStepBetween(sqA, sqB) then
                                if not (d.dir and ActorLib.isLowFenceEdge(sqA, d.dir)) then
                                    canStep = true
                                end
                            end
                            if canStep then
                                if sqB == targetSq then
                                    return true
                                end
                                visited[nKey] = true
                                visitCount = visitCount + 1
                                if visitCount <= maxVisits then
                                    table.insert(queue, { sq = sqB, steps = cur.steps + 1 })
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function isRestFurnitureVisibleAndReachable(char, cell, charSq, objSq, approachSq, maxSteps)
    if not cell or not charSq or not objSq or not approachSq then return false end
    -- Verifica primeiro se ha caminho real a pe sem atravessar janelas, cercas ou portas trancadas/externas
    local reachableNoWindow = canReachRestSquareNoWindow(cell, charSq, approachSq, maxSteps)
    if not reachableNoWindow then
        return false
    end

    -- Se esta dentro da mesma sala ou no campo de visao direto (sem janela fechada/vidro nem parede no caminho), permite
    local losApproach = isLineOfSightClearWithoutWindow(cell, charSq, approachSq)
    local losObj = isLineOfSightClearWithoutWindow(cell, charSq, objSq)
    if losApproach and (losObj or ActorLib.canStepBetween(approachSq, objSq)) then
        return true
    end

    local okRoom, sameRoomOrBuilding = pcall(function()
        local rChar = charSq.getRoom and charSq:getRoom() or nil
        local rApproach = approachSq.getRoom and approachSq:getRoom() or nil
        if rChar ~= nil and rApproach ~= nil and rChar == rApproach then
            return true
        end
        local bChar = charSq.getBuilding and charSq:getBuilding() or nil
        local bApproach = approachSq.getBuilding and approachSq:getBuilding() or nil
        return (bChar ~= nil and bApproach ~= nil and bChar == bApproach)
    end)
    if okRoom and sameRoomOrBuilding then
        return true
    end
    return false
end

-- Retorna: approachX, approachY, approachZ, matchedName, obj, seatPlan
function LivingWorldNPC._internal.findNearbyRestFurniture(char, radius)
    if not char then return nil, nil, nil, nil, nil, nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil, nil, nil, nil, nil, nil end

    local cx, cy = math.floor(char:getX()), math.floor(char:getY())
    local cz = math.floor((char:getZ() or 0) + 0.5)
    local charSq = (type(char.getCurrentSquare) == "function" and char:getCurrentSquare())
        or cell:getGridSquare(cx, cy, cz)
    if not charSq then return nil, nil, nil, nil, nil, nil end

    local r = tonumber(radius) or 14
    local rSq = r * r
    local tileR = math.max(1, math.ceil(r))
    local maxPathSteps = math.min(28, math.max(10, math.ceil(r * 1.5) + 4))

    local candidates = {}
    for dx = -tileR, tileR do
        for dy = -tileR, tileR do
            if (dx * dx + dy * dy) <= rSq then
                local sq = cell:getGridSquare(cx + dx, cy + dy, cz)
                if sq and type(sq.getObjects) == "function" then
                    local objs = sq:getObjects()
                    if objs and type(objs.size) == "function" then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if not ActorLib.isToiletObject(obj) then
                                local plan = ActorLib.resolveFurnitureSeatPlan(char, obj, function(fx, fy, fz, sx, sy)
                                    return isRestSpotReservedByOthers(fx + 0.5, fy + 0.5, fz, sx, sy, char, 1.45)
                                end, true)
                                if plan then
                                    table.insert(candidates, {
                                        sq = sq,
                                        plan = plan,
                                        label = classifyFurnitureLabel(obj)
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if #candidates == 0 then
        return nil, nil, nil, nil, nil, nil
    end

    for i = #candidates, 2, -1 do
        local j = (ZombRand and (ZombRand(i) + 1)) or math.random(1, i)
        candidates[i], candidates[j] = candidates[j], candidates[i]
    end

    for _, cand in ipairs(candidates) do
        if isRestFurnitureVisibleAndReachable(char, cell, charSq, cand.sq, cand.plan.approachSq, maxPathSteps) then
            local p = cand.plan
            return p.approachX, p.approachY, p.approachZ, cand.label, p.obj, p
        end
    end

    return nil, nil, nil, nil, nil, nil
end

function LivingWorldNPC._internal.applyNpcRestVisual(char, furnitureName, furnitureObj, targetX, targetY, targetZ, seatPlan)
    if not char or char:isDead() then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if md then md.livingVisuallyResting = true end

    safeSetVar(char, "isResting", true)
    safeSetVar(char, "ALifeActor", true)

    if seatPlan and seatPlan.obj and furnitureName ~= "chao" then
        ActorLib.enterFurnitureSit(char, seatPlan)
    elseif furnitureName == "cama" then
        ActorLib.enterGroundSit(char, targetX or char:getX(), targetY or char:getY(), targetZ or char:getZ(), char:getDir())
        pcall(function()
            if char.setOnFloor then char:setOnFloor(true) end
            safeSetVar(char, "bOnFloor", true)
            safeSetVar(char, "Lying", true)
            safeSetVar(char, "ALifeSitGround", false)
            if ZombieOnGroundState ~= nil and char.changeState then
                char:changeState(ZombieOnGroundState.instance())
            end
        end)
    else
        local sx = targetX or char:getX()
        local sy = targetY or char:getY()
        local sz = targetZ or char:getZ()
        -- Olha levemente para o jogador / para fora ao sentar no chao
        local p = type(getPlayer) == "function" and getPlayer() or nil
        local dir = char.getDir and char:getDir() or (IsoDirections and IsoDirections.S)
        if p then
            local _, dName = ActorLib.deltaToCardinalDir(p:getX() - sx, p:getY() - sy)
            dir = ActorLib.stringToDir(dName) or dir
        end
        ActorLib.enterGroundSit(char, sx, sy, sz, dir)
    end
end

function LivingWorldNPC._internal.stopNpcRestVisual(char)
    if not char then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    local wasResting = (md and md.livingVisuallyResting == true) or ActorLib.isPoseLocked(char)
    if md then md.livingVisuallyResting = false end

    if wasResting then
        local lock = ActorLib.getPoseLock(char)
        if lock and (lock.mode == "sit_furniture" or lock.mode == "sit_ground" or lock.mode == "rest_action") then
            ActorLib.clearPoseLock(char, lock.approachX or lock.x, lock.approachY or lock.y, lock.approachZ or lock.z)
        else
            ActorLib.clearActionAnimVars(char)
        end
    end

    pcall(function()
        if type(char.setSitOnGround) == "function" then char:setSitOnGround(false) end
        if type(char.setOnFloor) == "function" and wasResting then char:setOnFloor(false) end
        if type(char.clearVariable) == "function" then
            char:clearVariable("ALifeRestAction")
        else
            safeSetVar(char, "ALifeRestAction", "")
        end
        safeSetVar(char, "isResting", false)
        safeSetVar(char, "SitGround", false)
        safeSetVar(char, "Sitting", false)
        safeSetVar(char, "Lying", false)
        if wasResting then
            safeSetVar(char, "bOnFloor", false)
        end
    end)
end

local function randRangeMs(minMs, maxMs)
    local span = math.max(1, maxMs - minMs)
    local r = (ZombRand and ZombRand(span + 1)) or math.random(0, span)
    return minMs + r
end

local function getRestFacingDir(sx, sy, player, char, plan)
    if plan and (plan.facingDir or plan.facingStr) then
        return plan.facingDir or plan.facingStr
    end
    local dir = char and char.getDir and char:getDir() or (IsoDirections and IsoDirections.S)
    if player and sx and sy then
        local _, dName = ActorLib.deltaToCardinalDir(player:getX() - sx, player:getY() - sy)
        dir = ActorLib.stringToDir(dName) or dir
    end
    return dir
end

local REST_ACTION_DEFAULT_STATIC_MODELS = {
    smoke = "Cigarette_Lit",
    read_book = "Book"
}

local function createTemporaryRestItem(inv, fullType)
    if not inv or not fullType or fullType == "" then return nil end
    local created = nil
    pcall(function()
        if type(instanceItem) == "function" then
            created = instanceItem(fullType)
        end
    end)
    if not created then
        pcall(function()
            if InventoryItemFactory and type(InventoryItemFactory.CreateItem) == "function" then
                created = InventoryItemFactory.CreateItem(fullType)
            end
        end)
    end
    if created and type(inv.AddItem) == "function" then
        local okAdd = pcall(function() inv:AddItem(created) end)
        if okAdd then return created end
    end
    local addedByStr = nil
    pcall(function()
        if type(inv.AddItem) == "function" then
            addedByStr = inv:AddItem(fullType)
        end
    end)
    return addedByStr
end

local function findRestActionItem(char, action, createIfMissing)
    local inv = char and type(char.getInventory) == "function" and char:getInventory() or nil
    if inv then
        local items = type(inv.getItems) == "function" and inv:getItems() or nil
        if items and type(items.size) == "function" and type(items.get) == "function" then
            for i = 0, items:size() - 1 do
                local item = items:get(i)
                if item then
                    local fullType = type(item.getFullType) == "function" and tostring(item:getFullType() or "") or ""
                    local matches = false
                    if action == "smoke" then
                        pcall(function()
                            matches = (ItemTag and ItemTag.SMOKABLE and item:hasTag(ItemTag.SMOKABLE) == true)
                                or string.find(string.lower(fullType), "cigarette", 1, true) ~= nil
                                or string.find(string.lower(fullType), "cigar", 1, true) ~= nil
                        end)
                    else
                        pcall(function()
                            matches = string.find(string.lower(fullType), "book", 1, true) ~= nil
                        end)
                    end
                    if matches then return item, false end
                end
            end
        end
    end

    if not createIfMissing or not inv then
        return nil, false
    end

    local fullType = (action == "smoke") and "Base.CigaretteSingle" or "Base.Book"
    local created = createTemporaryRestItem(inv, fullType)
    if created then return created, true end
    return nil, false
end

local function setPublicJavaField(object, fieldName, value)
    if not object or type(fieldName) ~= "string" or fieldName == "" then return false end
    if type(object) == "table" then
        local ok = pcall(function() object[fieldName] = value end)
        if not ok then return false end
        local readOk, current = pcall(function() return object[fieldName] end)
        if not readOk then return true end
        return tostring(current or "") == tostring(value or "")
    end
    if fieldName == "overrideSecondaryHandModel" then
        local vp = _G and _G["LivingViewpointTopDown"] or nil
        if vp and type(vp.setOverrideSecondaryHandModel) == "function" then
            local ok, applied = pcall(function()
                return vp.setOverrideSecondaryHandModel(object, value ~= nil and tostring(value) or "")
            end)
            return ok and applied == true
        end
    end
    return false
end

local function beginRestActionItem(char, st, action)
    if not char or not st or (action ~= "smoke" and action ~= "read_book") then return end
    if st.restActionHandsCaptured then return end
    local item, temporary = findRestActionItem(char, action, false)

    local staticModel = nil
    if item then
        pcall(function()
            if type(item.getStaticModel) == "function" then
                staticModel = tostring(item:getStaticModel() or "")
            end
        end)
    end
    if not staticModel or staticModel == "" then
        staticModel = REST_ACTION_DEFAULT_STATIC_MODELS[action]
    end
    if not staticModel or staticModel == "" then
        st.restActionItemRetryAtMs = getNowMs() + 1000
        return
    end

    st.restActionItemRetryAtMs = nil
    st.restActionOriginalPrimary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
    st.restActionOriginalSecondary = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
    st.restActionHideHandFlagsCaptured = true
    st.restActionOriginalHideHandL = type(char.isHideEquippedHandL) == "function" and char:isHideEquippedHandL() or false
    st.restActionOriginalHideHandR = type(char.isHideEquippedHandR) == "function" and char:isHideEquippedHandR() or false
    local gotOriginalOverride = false
    local originalOverride = nil
    local vp = _G and _G["LivingViewpointTopDown"] or nil
    if vp and type(vp.getOverrideSecondaryHandModel) == "function" then
        gotOriginalOverride, originalOverride = pcall(function() return vp.getOverrideSecondaryHandModel(char) end)
    end
    st.restActionOriginalOverrideCaptured = gotOriginalOverride
    st.restActionOriginalOverrideSecondaryModel = gotOriginalOverride and originalOverride or nil
    st.restActionStaticModel = staticModel
    st.restActionItem = item
    st.restActionItemTemporary = temporary

    local applied = pcall(function()
        if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(nil) end
        -- ModelManager only renders generic food/literature hand items while an action
        -- has overrideHandModels enabled. NPC activities have no BaseAction, so use the
        -- IsoGameCharacter static-model override that ModelManager attaches to Prop2.
        if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
        if not setPublicJavaField(char, "overrideSecondaryHandModel", staticModel) then
            if not item then
                item, temporary = findRestActionItem(char, action, true)
                st.restActionItem = item
                st.restActionItemTemporary = temporary
            end
            if item and type(char.setSecondaryHandItem) == "function" then
                char:setSecondaryHandItem(item)
            else
                error("Could not set the NPC secondary-hand model override")
            end
        end
        -- Build 42 renders held items through the equipped-hand model slots.
        -- Clear both independent hand masks in addition to hideWeaponModel.
        if type(char.setHideEquippedHandL) == "function" then char:setHideEquippedHandL(false) end
        if type(char.setHideEquippedHandR) == "function" then char:setHideEquippedHandR(false) end
        -- Os NPCs usam as animacoes em camadas do AnimSet zombie/idle.
        -- ALifeRestAction escolhe fumar/ler enquanto a postura sentada continua ativa.
        char:setVariable("ALifeRestAction", action)
        if type(char.setHideWeaponModel) == "function" then char:setHideWeaponModel(false) end
        if type(char.resetEquippedHandsModels) == "function" then
            char:resetEquippedHandsModels()
        elseif type(char.resetModelNextFrame) == "function" then
            char:resetModelNextFrame()
        end
    end)
    if applied then
        st.restActionHandsCaptured = true
        -- resetEquippedHandsModels() is ignored while the NPC has no active model.
        -- Retry after the action has had a frame to settle, then keep waiting until
        -- the model becomes active so the first activation also gets its hand prop.
        st.restActionModelRefreshPending = true
        st.restActionModelRefreshAtMs = getNowMs() + 100
    else
        pcall(function()
            if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(st.restActionOriginalPrimary) end
            if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(st.restActionOriginalSecondary) end
            if gotOriginalOverride then setPublicJavaField(char, "overrideSecondaryHandModel", originalOverride) end
            if type(char.setHideEquippedHandL) == "function" then char:setHideEquippedHandL(st.restActionOriginalHideHandL == true) end
            if type(char.setHideEquippedHandR) == "function" then char:setHideEquippedHandR(st.restActionOriginalHideHandR == true) end
            if type(char.resetEquippedHandsModels) == "function" then char:resetEquippedHandsModels() end
        end)
        st.restActionOriginalPrimary = nil
        st.restActionOriginalSecondary = nil
        st.restActionHideHandFlagsCaptured = nil
        st.restActionOriginalHideHandL = nil
        st.restActionOriginalHideHandR = nil
        st.restActionOriginalOverrideCaptured = nil
        st.restActionOriginalOverrideSecondaryModel = nil
        st.restActionStaticModel = nil
        st.restActionItem = nil
        st.restActionItemTemporary = nil
        st.restActionModelRefreshPending = nil
        st.restActionModelRefreshAtMs = nil
        st.restActionItemRetryAtMs = getNowMs() + 1000
    end
end

local function stopManualRestActionBump(char, st)
    if not st or st.restActionBumpActive ~= true then return end
    st.restActionBumpActive = nil
    if not char then return end
    pcall(function()
        if type(char.clearVariable) == "function" then
            char:clearVariable("BumpType")
        else
            char:setVariable("BumpType", "")
        end
        if type(char.setBumpDone) == "function" then char:setBumpDone(true) end
        if type(char.setBumpFall) == "function" then char:setBumpFall(false) end
        char:setVariable("BumpDone", true)
        char:setVariable("BumpFall", false)
        char:setVariable("BumpAnimFinished", true)
        if BumpedState ~= nil and ZombieIdleState ~= nil
            and type(char.getCurrentState) == "function"
            and char:getCurrentState() == BumpedState.instance()
            and type(char.changeState) == "function" then
            char:changeState(ZombieIdleState.instance())
        end
    end)
end

local function startManualRestActionBump(char, st, action)
    local bumpType = action == "smoke" and "ALifeTobaccoBreak" or "ALifeReadBook"
    pcall(function()
        if type(char.setBumpFall) == "function" then char:setBumpFall(false) end
        if type(char.setBumpDone) == "function" then char:setBumpDone(false) end
        char:setVariable("ALifeActor", true)
        char:setVariable("BumpFall", false)
        char:setVariable("BumpDone", false)
        char:setVariable("BumpAnimFinished", false)
        char:setVariable("BumpType", bumpType)
        if type(char.setBumpType) == "function" then char:setBumpType(bumpType) end
        if BumpedState ~= nil and type(char.changeState) == "function"
            and type(char.getCurrentState) == "function"
            and char:getCurrentState() ~= BumpedState.instance() then
            char:changeState(BumpedState.instance())
        end
        st.restActionBumpActive = true
    end)
end

local function endRestActionItem(char, st)
    if not st then return end
    stopManualRestActionBump(char, st)
    if char then
        pcall(function()
            if type(char.setEating) == "function" then char:setEating(false) end
            if type(char.setReading) == "function" then char:setReading(false) end
            if type(char.clearVariable) == "function" then
                char:clearVariable("FoodType")
                char:clearVariable("ReadType")
                char:clearVariable("ALifeRestAction")
            else
                char:setVariable("FoodType", "")
                char:setVariable("ReadType", "")
                char:setVariable("ALifeRestAction", "")
            end
            if st.restActionHandsCaptured then
                if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(st.restActionOriginalPrimary) end
                if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(st.restActionOriginalSecondary) end
            end
            if st.restActionOriginalOverrideCaptured then
                setPublicJavaField(char, "overrideSecondaryHandModel", st.restActionOriginalOverrideSecondaryModel)
            end
            if st.restActionHideHandFlagsCaptured then
                if type(char.setHideEquippedHandL) == "function" then
                    char:setHideEquippedHandL(st.restActionOriginalHideHandL == true)
                end
                if type(char.setHideEquippedHandR) == "function" then
                    char:setHideEquippedHandR(st.restActionOriginalHideHandR == true)
                end
            end
            if type(char.resetEquippedHandsModels) == "function" then
                char:resetEquippedHandsModels()
            elseif type(char.resetModelNextFrame) == "function" then
                char:resetModelNextFrame()
            end
        end)
        if st.restActionItemTemporary and st.restActionItem then
            pcall(function()
                local inv = type(char.getInventory) == "function" and char:getInventory() or nil
                if inv and type(inv.Remove) == "function" then inv:Remove(st.restActionItem) end
            end)
        end
    end
    st.restActionHandsCaptured = nil
    st.restActionOriginalPrimary = nil
    st.restActionOriginalSecondary = nil
    st.restActionHideHandFlagsCaptured = nil
    st.restActionOriginalHideHandL = nil
    st.restActionOriginalHideHandR = nil
    st.restActionOriginalOverrideCaptured = nil
    st.restActionOriginalOverrideSecondaryModel = nil
    st.restActionStaticModel = nil
    st.restActionItem = nil
    st.restActionItemTemporary = nil
    st.restActionModelRefreshPending = nil
    st.restActionModelRefreshAtMs = nil
    st.restActionItemRetryAtMs = nil
end
LivingWorldNPC._internal.endRestActionItem = endRestActionItem
local restoreRestingSitPose

local function applyManualRestAction(char, st, action)
    if not char or not st or not action then return false end
    if type(LivingWorldNPC.stopMove) == "function" then LivingWorldNPC.stopMove(char) end
    local lock = ActorLib.getPoseLock(char)
    if lock and (lock.mode == "sit_ground" or lock.mode == "sit_furniture") then
        stopManualRestActionBump(char, st)
        lock.restAction = action
        lock.hideWeapon = false
        ActorLib.applyPoseLockFrame(char, lock)
    else
        if not lock or lock.mode ~= "rest_action" then
            local dir = char.getDir and char:getDir() or (IsoDirections and IsoDirections.S)
            if not ActorLib.enterRestAction(char, action, char:getX(), char:getY(), char:getZ(), dir, false) then
                return false
            end
        else
            lock.restAction = action
            lock.hideWeapon = false
            ActorLib.applyPoseLockFrame(char, lock)
        end
        lock = ActorLib.getPoseLock(char)
        if lock then
            lock.restAction = action
            lock.hideWeapon = false
            ActorLib.applyPoseLockFrame(char, lock)
        end
        startManualRestActionBump(char, st, action)
    end
    st.manualRestAction = action
    st.restActionName = action
    st.restActionUntilMs = nil
    beginRestActionItem(char, st, action)
    return true
end
LivingWorldNPC._internal.applyManualRestAction = applyManualRestAction

function LivingWorldNPC.setNpcRestActivity(survivorId, action, enabled)
    if not survivorId or (action ~= "smoke" and action ~= "read_book") then return false end
    local active = enabled == true
    if type(LivingWorldNPC.setNpcAction) == "function" then
        if active then
            return LivingWorldNPC.setNpcAction(survivorId, action, { silent = true })
        elseif LivingWorldNPC.getNpcActiveAction(survivorId) == action then
            return LivingWorldNPC.setNpcAction(survivorId, "none", { silent = true })
        end
    end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local st = LivingWorldNPC.getAiState(survivorId)
    if not s or not st then return false end

    if active and type(LivingWorldNPC.clearOtherNpcActions) == "function" then
        LivingWorldNPC.clearOtherNpcActions(survivorId, action)
    end

    if action == "smoke" then
        s.smokingActive = active
        if active then s.readingActive = false end
    else
        s.readingActive = active
        if active then s.smokingActive = false end
    end
    LivingSurvivorData.syncToSave(s)

    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    if not char then
        st.manualRestAction = active and action or nil
        if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
            LivingNpcDetailsUI.refreshIfOpen(survivorId)
        end
        return true
    end

    local ok = true
    if active then
        if st.restActionName and st.restActionName ~= action then
            endRestActionItem(char, st)
            st.restActionName = nil
        end
        ok = applyManualRestAction(char, st, action)
    elseif st.manualRestAction == action or st.restActionName == action then
        endRestActionItem(char, st)
        st.manualRestAction = nil
        st.restActionName = nil
        st.restActionUntilMs = nil
        local lock = ActorLib.getPoseLock(char)
        if lock and (lock.mode == "sit_ground" or lock.mode == "sit_furniture") then
            lock.restAction = nil
            lock.hideWeapon = false
            ActorLib.applyPoseLockFrame(char, lock)
            if s.resting == true then
                restoreRestingSitPose(char, st, (type(getPlayer) == "function" and getPlayer()) or nil)
            end
        elseif lock and lock.mode == "rest_action" then
            if type(ActorLib.clearPoseLock) == "function" then ActorLib.clearPoseLock(char) end
            if type(LivingWorldNPC._internal.stopNpcRestVisual) == "function" then
                LivingWorldNPC._internal.stopNpcRestVisual(char)
            end
        end
    end
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return ok
end

function LivingWorldNPC.stepNpcManualActivity(char, survivorId, s, st)
    if not char or not s or not st then return false end
    local action = (s.readingActive == true and "read_book")
        or (s.smokingActive == true and "smoke") or nil
    if not action then return false end
    if st.manualRestAction ~= action or st.restActionName ~= action then
        if st.restActionName and st.restActionName ~= action then
            endRestActionItem(char, st)
            st.restActionName = nil
        end
        return applyManualRestAction(char, st, action)
    end
    local lock = ActorLib.getPoseLock(char)
    if lock and (lock.mode == "sit_ground" or lock.mode == "sit_furniture") then
        stopManualRestActionBump(char, st)
        lock.restAction = action
        lock.hideWeapon = false
        ActorLib.applyPoseLockFrame(char, lock)
    else
        if not lock or lock.mode ~= "rest_action" then
            return applyManualRestAction(char, st, action)
        end
        lock.restAction = action
        lock.hideWeapon = false
        ActorLib.applyPoseLockFrame(char, lock)
        startManualRestActionBump(char, st, action)
    end
    local nowMs = getNowMs()
    if st.restActionModelRefreshPending and nowMs >= (st.restActionModelRefreshAtMs or 0) then
        local canCheckActiveModel = type(char.hasActiveModel) == "function"
        local activeModel = not canCheckActiveModel
        if canCheckActiveModel then
            pcall(function() activeModel = char:hasActiveModel() == true end)
        end
        if activeModel then
            pcall(function()
                if type(char.resetEquippedHandsModels) == "function" then
                    char:resetEquippedHandsModels()
                elseif type(char.resetModelNextFrame) == "function" then
                    char:resetModelNextFrame()
                end
            end)
            st.restActionModelRefreshPending = nil
            st.restActionModelRefreshAtMs = nil
        else
            st.restActionModelRefreshAtMs = nowMs + 250
        end
    end
    if not st.restActionHandsCaptured and nowMs >= (st.restActionItemRetryAtMs or 0) then
        beginRestActionItem(char, st, action)
    elseif st.restActionHandsCaptured and st.restActionStaticModel then
        local vp = _G and _G["LivingViewpointTopDown"] or nil
        if vp and type(vp.getOverrideSecondaryHandModel) == "function" then
            local okCur, curModel = pcall(vp.getOverrideSecondaryHandModel, char)
            if okCur and tostring(curModel or "") ~= tostring(st.restActionStaticModel) then
                if setPublicJavaField(char, "overrideSecondaryHandModel", st.restActionStaticModel) then
                    pcall(function()
                        if type(char.setHideEquippedHandL) == "function" then char:setHideEquippedHandL(false) end
                        if type(char.setHideEquippedHandR) == "function" then char:setHideEquippedHandR(false) end
                        if type(char.setHideWeaponModel) == "function" then char:setHideWeaponModel(false) end
                        if type(char.resetEquippedHandsModels) == "function" then
                            char:resetEquippedHandsModels()
                        elseif type(char.resetModelNextFrame) == "function" then
                            char:resetModelNextFrame()
                        end
                    end)
                end
            end
        end
    end
    return true
end

local function pickNextRestAction(isGround, panic)
    local r = (ZombRand and ZombRand(100)) or math.random(0, 99)
    -- Com panico moderado+, NPC tende a fumar ou aquecer as maos para acalmar os nervos
    if (tonumber(panic) or 0) >= 20.0 and r < 42 then
        return "smoke", randRangeMs(7500, 11000)
    end
    if isGround then
        if r < 22 then return "doze", randRangeMs(7000, 11000) end
        if r < 40 then return "warm_hands", randRangeMs(6500, 10000) end
        if r < 58 then return "smoke", randRangeMs(7500, 11000) end
        if r < 72 then return "read_book", randRangeMs(8000, 12000) end
        if r < 82 then return "read_news", randRangeMs(7000, 10500) end
        if r < 89 then return "yawn", 3400 end
        if r < 94 then return "write_journal", randRangeMs(7000, 10000) end
        if r < 97 then return "look_photo", randRangeMs(5500, 8000) end
        return "tea_sip", randRangeMs(6000, 9000)
    else
        -- Cadeira / movel
        if r < 26 then return "smoke", randRangeMs(7500, 11000) end
        if r < 48 then return "read_book", randRangeMs(8000, 12000) end
        if r < 64 then return "read_news", randRangeMs(7000, 10500) end
        if r < 74 then return "yawn", 3400 end
        if r < 84 then return "write_journal", randRangeMs(7000, 10000) end
        if r < 92 then return "tea_sip", randRangeMs(6000, 9000) end
        return "look_photo", randRangeMs(5500, 8000)
    end
end

restoreRestingSitPose = function(char, st, p)
    if not char or not st then return end
    if st.restPlan and st.restPlan.obj and st.restFurnitureName ~= "chao" then
        ActorLib.enterFurnitureSit(char, st.restPlan)
    else
        local sx = st.restTargetX or char:getX()
        local sy = st.restTargetY or char:getY()
        local sz = st.restTargetZ or char:getZ()
        local dir = getRestFacingDir(sx, sy, p, char, nil)
        ActorLib.enterGroundSit(char, sx, sy, sz, dir)
    end
end

function LivingWorldNPC._internal.stepNpcRestAction(char, npc, s, st, p, nowMs)
    if not char or not st or not s then return end
    if st.restFurnitureName == "cama" and not (st.restPlan and st.restPlan.obj) then return end

    local isGround = (st.restFurnitureName == "chao" or not st.restPlan or not st.restPlan.obj)
    if not st.restActionNextMs then
        st.restActionNextMs = nowMs + randRangeMs(1000, 2500)
        return
    end

    if st.restActionName then
        if nowMs >= (st.restActionUntilMs or 0) then
            endRestActionItem(char, st)
            st.restActionName = nil
            st.restActionUntilMs = nil
            st.restActionNextMs = nowMs + randRangeMs(9000, 16500)
            restoreRestingSitPose(char, st, p)
        end
        return
    end

    if nowMs < (st.restActionNextMs or 0) then
        return
    end

    local panic = tonumber(s.panic) or 0
    local action, durMs = pickNextRestAction(isGround, panic)
    -- Fumar/ler agora sao acoes explicitas da aba do NPC, nunca escolhidas aleatoriamente.
    if action == "smoke" then
        action, durMs = "warm_hands", randRangeMs(6500, 10000)
    elseif action == "read_book" then
        action, durMs = "yawn", 3400
    end
    local lock = ActorLib.getPoseLock(char)
    if lock and (lock.mode == "sit_ground" or lock.mode == "sit_furniture") then
        lock.restAction = action
        lock.hideWeapon = true
        st.restActionName = action
        st.restActionUntilMs = nowMs + durMs
        beginRestActionItem(char, st, action)
        return
    end

    -- Acoes de pe/em frente a cadeira ou levantando brevemente do ponto no chao
    local ax = (st.restPlan and st.restPlan.approachX) or st.restTargetX or char:getX()
    local ay = (st.restPlan and st.restPlan.approachY) or st.restTargetY or char:getY()
    local az = (st.restPlan and st.restPlan.approachZ) or st.restTargetZ or char:getZ()
    local dir = getRestFacingDir(ax, ay, p, char, st.restPlan)
    if ActorLib.enterRestAction(char, action, ax, ay, az, dir) then
        st.restActionName = action
        st.restActionUntilMs = nowMs + durMs
        beginRestActionItem(char, st, action)
    else
        st.restActionNextMs = nowMs + 5000
    end
end

function LivingWorldNPC._internal.applyNpcStandUp(char)
    if not char then return end
    LivingWorldNPC._internal.stopNpcRestVisual(char)
    pcall(function()
        if type(char.setOnFloor) == "function" then char:setOnFloor(false) end
        if type(char.setKnockedDown) == "function" then char:setKnockedDown(false) end
        if type(char.setCrawler) == "function" then char:setCrawler(false) end
        if type(char.setFallOnFront) == "function" then char:setFallOnFront(false) end
        if type(char.setStaggerBack) == "function" then char:setStaggerBack(false) end
        if type(char.setHitReaction) == "function" then char:setHitReaction("") end
        if type(char.setHitForce) == "function" then char:setHitForce(0.0) end
        if type(char.setCollidable) == "function" then char:setCollidable(true) end
        if type(char.setSolid) == "function" then char:setSolid(true) end
        if type(char.setIgnoreMovement) == "function" then char:setIgnoreMovement(false) end
        if ZombieIdleState ~= nil and type(char.changeState) == "function" then
            char:changeState(ZombieIdleState.instance())
        end
    end)
end

-- Unificado para os modos Seguindo e Aguardando: caminha ate quadrado livre (approach)
-- sem andar em circulos, e senta perfeitamente alinhado via ActorLib.
function LivingWorldNPC.updateNpcRestBehavior(char, npc, s, st, p, order, cX, cY, cZ, restRadius)
    if not char or char:isDead() or not st then return false end
    local nowMs = getNowMs()

    -- Se ja esta sentado em movel/chao (ou em acao de descanso) e o movel ainda existe, deixa ActorLib (60 FPS) manter a pose sem tremer
    if st.restPhase == "sitting" then
        local lock = ActorLib.getPoseLock(char)
        if lock and lock.active and (lock.mode == "sit_furniture" or lock.mode == "sit_ground" or lock.mode == "rest_action") then
            if lock.objectInvalidated then
                -- Movel foi desmontado/destruido enquanto NPC sentava: reavalia
                LivingWorldNPC.clearNpcRestState(st, char)
            else
                LivingWorldNPC._internal.stepNpcRestAction(char, npc, s, st, p, nowMs)
                return true
            end
        end
    end

    -- Escolhe destino inicial de descanso (quadrado livre de abordagem da cadeira OU ponto livre no chao)
    if not st.restTargetX then
        local ax, ay, az, fName, fObj, plan = LivingWorldNPC._internal.findNearbyRestFurniture(char, restRadius or 14)
        if ax and ay and plan then
            st.restTargetX = ax
            st.restTargetY = ay
            st.restTargetZ = az
            st.restFurnitureName = fName
            st.restFurnitureObj = fObj
            st.restPlan = plan
        else
            local gx, gy, gz = LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, p, char)
            st.restTargetX = gx
            st.restTargetY = gy
            st.restTargetZ = gz
            st.restFurnitureName = "chao"
            st.restFurnitureObj = nil
            st.restPlan = nil
        end
        st.restPhase = "walking"
        st.restWalkStartMs = nowMs
        st.restPrevX = cX
        st.restPrevY = cY
        st.restStuckSinceMs = nil
    end

    local distRest = ActorLib.dist2D(cX, cY, st.restTargetX, st.restTargetY)
    local dzRest = math.abs((st.restTargetZ or cZ) - cZ)

    -- Chegou no tile de abordagem do movel ou no ponto do chao -> senta de verdade!
    if distRest <= 0.75 and dzRest < 0.8 then
        st.restPhase = "sitting"
        LivingWorldNPC.stopMove(char)
        if order ~= "Seguindo" then
            local md = type(char.getModData) == "function" and char:getModData() or nil
            if md then
                md.anchorX = st.restTargetX
                md.anchorY = st.restTargetY
                md.anchorZ = st.restTargetZ or cZ
            end
        end
        LivingWorldNPC._internal.applyNpcRestVisual(
            char,
            st.restFurnitureName,
            st.restFurnitureObj,
            st.restTargetX,
            st.restTargetY,
            st.restTargetZ or cZ,
            st.restPlan
        )
        return false
    end

    -- Detecta se travou tentando alcancar a cadeira (em vez de andar em circulos ou teleportar no ar!)
    local stepMoved = ActorLib.dist2D(cX, cY, st.restPrevX or cX, st.restPrevY or cY)
    st.restPrevX = cX
    st.restPrevY = cY
    if stepMoved < 0.06 then
        if not st.restStuckSinceMs then st.restStuckSinceMs = nowMs end
    else
        st.restStuckSinceMs = nil
    end

    local walkElapsed = nowMs - (st.restWalkStartMs or nowMs)
    local stuckMs = st.restStuckSinceMs and (nowMs - st.restStuckSinceMs) or 0

    if walkElapsed >= 14000 or stuckMs >= 2200 then
        -- Falhou ao alcancar cadeira (caminho bloqueado por outra mesa/NPC):
        -- NUNCA teleporta no ar perto da cadeira! Muda limpo para sentar no chao no tile walkable mais proximo.
        if st.restFurnitureName ~= "chao" then
            local gx, gy, gz = LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, p, char)
            st.restTargetX = gx
            st.restTargetY = gy
            st.restTargetZ = gz
            st.restFurnitureName = "chao"
            st.restFurnitureObj = nil
            st.restPlan = nil
            st.restWalkStartMs = nowMs
            st.restStuckSinceMs = nil
            distRest = ActorLib.dist2D(cX, cY, gx, gy)
            if distRest <= 1.1 then
                st.restPhase = "sitting"
                LivingWorldNPC.stopMove(char)
                LivingWorldNPC._internal.applyNpcRestVisual(char, "chao", nil, cX, cY, cZ, nil)
                return false
            end
        else
            -- Ja estava tentando ir para ponto no chao e travou: senta aqui mesmo onde tem chao valido
            local curSq = char.getCurrentSquare and char:getCurrentSquare() or nil
            if curSq and ActorLib.isSquareWalkable(curSq) then
                st.restTargetX, st.restTargetY, st.restTargetZ = cX, cY, cZ
                st.restPhase = "sitting"
                LivingWorldNPC.stopMove(char)
                LivingWorldNPC._internal.applyNpcRestVisual(char, "chao", nil, cX, cY, cZ, nil)
                return false
            end
        end
    end

    LivingWorldNPC.updatePendingCloseDoors(char, p)
    LivingWorldNPC.tryOpenDoorAhead(char, st.restTargetX, st.restTargetY, true)
    local isRun = (distRest > 2.2)
    local moveOk = LivingWorldNPC.issueMove(char, st.restTargetX, st.restTargetY, st.restTargetZ or cZ, isRun)
    if moveOk == false and st.restFurnitureName ~= "chao" then
        -- Caminho bloqueado por janela ou obstaculo nao autorizavel: desiste do movel na hora e senta no chao visivel
        local gx, gy, gz = LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, p, char)
        st.restTargetX = gx
        st.restTargetY = gy
        st.restTargetZ = gz
        st.restFurnitureName = "chao"
        st.restFurnitureObj = nil
        st.restPlan = nil
        st.restWalkStartMs = nowMs
        st.restStuckSinceMs = nil
        if ActorLib.dist2D(cX, cY, gx, gy) <= 1.1 then
            st.restPhase = "sitting"
            LivingWorldNPC.stopMove(char)
            LivingWorldNPC._internal.applyNpcRestVisual(char, "chao", nil, cX, cY, cZ, nil)
        end
        return false
    end
    return isRun
end

return LivingWorldNPC
