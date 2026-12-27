-- ============================================================================
-- LivingNpcVehicle.lua
-- Player-like vehicle passenger boarding, door resolution (2-door & 4-door)
-- and synced 60-FPS passenger positioning.
-- ============================================================================

local ActorLib = require "npc/LivingNpcActorLib"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC.Vehicle = LivingWorldNPC.Vehicle or {}

local Vehicle = LivingWorldNPC.Vehicle

local function getMaxPassengers(veh)
    if not veh or not veh.getMaxPassengers then return 0 end
    local ok, maxP = pcall(function() return veh:getMaxPassengers() end)
    if ok and type(maxP) == "number" then return maxP end
    return 0
end

function Vehicle.getReservedSeatsMap(veh, selfSurvivorId)
    local reserved = {}
    if not veh then return reserved end
    for otherId, stOther in pairs(LivingWorldNPC.aiState or {}) do
        if otherId ~= selfSurvivorId and stOther then
            if stOther.inVehicle == veh and stOther.vehicleSeat and stOther.vehicleSeat >= 1 then
                reserved[stOther.vehicleSeat] = true
            elseif stOther.pendingVehicle == veh and stOther.pendingVehicleSeat and stOther.pendingVehicleSeat >= 1 then
                reserved[stOther.pendingVehicleSeat] = true
            end
        end
    end
    return reserved
end

local function isPassengerSeatAvailable(veh, seatIdx, char, reservedSeats)
    -- Hard rule: NPCs NEVER occupy the driver seat (seat 0).
    if not veh or not seatIdx or seatIdx < 1 then return false end
    if reservedSeats and reservedSeats[seatIdx] and reservedSeats[seatIdx] ~= char and reservedSeats[seatIdx] ~= true then
        return false
    elseif reservedSeats and reservedSeats[seatIdx] == true then
        return false
    end

    local okInst, installed = pcall(function()
        if veh.isSeatInstalled then return veh:isSeatInstalled(seatIdx) end
        return true
    end)
    if not okInst or not installed then return false end

    local okOcc, occupant = pcall(function() return veh:getCharacter(seatIdx) end)
    if okOcc and occupant ~= nil and occupant ~= char then
        return false
    end

    local okBusy, busy = pcall(function()
        return veh.isSeatOccupied and veh:isSeatOccupied(seatIdx)
    end)
    if okBusy and busy and occupant ~= char then
        return false
    end

    return true
end

function Vehicle.findFreePassengerSeat(veh, char, reservedSeats)
    local maxP = getMaxPassengers(veh)
    if maxP <= 1 then return nil end

    for seatIdx = 1, maxP - 1 do
        if isPassengerSeatAvailable(veh, seatIdx, char, reservedSeats) then
            return seatIdx
        end
    end
    return nil
end

local function resolveDoorWorldPosition(veh, doorSeatIdx, char)
    if not veh or doorSeatIdx == nil then return nil end
    local outPos = nil
    local okPos, pos = pcall(function()
        return veh:getPassengerPosition(doorSeatIdx, "outside")
    end)
    if okPos and pos then
        outPos = pos
    end
    if not outPos then return nil end

    local wp = nil
    if veh.getPassengerPositionWorldPos and Vector3f then
        local okWp, res = pcall(function()
            return veh:getPassengerPositionWorldPos(outPos, Vector3f.new())
        end)
        if okWp and res then wp = res end
    end

    local doorPart = nil
    if veh.getPassengerDoor then
        local okD, part = pcall(function() return veh:getPassengerDoor(doorSeatIdx) end)
        if okD then doorPart = part end
    end
    if not wp and doorPart and doorPart.getArea and veh.getAreaCenter then
        local area = doorPart:getArea()
        if area then
            local okAc, v2 = pcall(function() return veh:getAreaCenter(area) end)
            if okAc and v2 then
                local vx, vy, vz = v2:getX(), v2:getY(), veh:getZ() or 0
                wp = { x = function() return vx end, y = function() return vy end, z = function() return vz end }
            end
        end
    end
    if not wp then return nil end

    local dx, dy = wp:x(), wp:y()
    local dz = (wp.z and wp:z()) or (veh:getZ() or 0)
    local cell = getCell and getCell() or nil
    local walkX, walkY, walkZ = dx, dy, dz
    local isWalkable = true

    if cell then
        local doorSq = cell:getGridSquare(math.floor(dx), math.floor(dy), math.floor(dz))
        local standSq = ActorLib.findBestAdjacentStandSquare(
            doorSq,
            char and char:getX() or dx,
            char and char:getY() or dy
        )
        if standSq then
            walkX = standSq:getX() + 0.5
            walkY = standSq:getY() + 0.5
            walkZ = standSq:getZ()
        else
            isWalkable = false
        end
    end

    local isLocked = false
    if doorPart and doorPart.getDoor then
        local okLock, locked = pcall(function()
            local d = doorPart:getDoor()
            return d and d:isLocked() and not d:isOpen()
        end)
        isLocked = okLock and locked
    end

    return {
        doorSeatIdx = doorSeatIdx,
        doorPart = doorPart,
        doorX = dx,
        doorY = dy,
        doorZ = dz,
        walkX = walkX,
        walkY = walkY,
        walkZ = walkZ,
        walkable = isWalkable,
        locked = isLocked,
    }
end

function Vehicle.findEntryDoorForSeat(veh, targetSeatIdx, char, npcIndex)
    local maxP = getMaxPassengers(veh)
    if maxP <= 0 then return nil end

    -- Candidate order:
    -- 1. Seat's own door (when 4-door vehicle has "outside" position for this seat)
    -- 2. Front passenger door (seat 1) — ideal default for 2-door rear passengers
    -- 3. Any other seat door (including driver door seat 0 — explicitly OK per user!)
    local order = {}
    local seen = {}
    local function pushCandidate(idx)
        if idx ~= nil and idx >= 0 and idx < maxP and not seen[idx] then
            seen[idx] = true
            table.insert(order, idx)
        end
    end

    pushCandidate(targetSeatIdx)
    pushCandidate(1)
    for s = 2, maxP - 1 do
        pushCandidate(s)
    end
    pushCandidate(0)

    local best = nil
    local bestScore = 999999
    local cx = char and char:getX() or veh:getX()
    local cy = char and char:getY() or veh:getY()

    for _, dIdx in ipairs(order) do
        local info = resolveDoorWorldPosition(veh, dIdx, char)
        if info then
            local dist = ActorLib.dist2D(cx, cy, info.walkX, info.walkY)
            local score = dist
            if not info.walkable then score = score + 50 end
            if info.locked then score = score + 15 end
            if dIdx == targetSeatIdx then score = score - 0.5 end
            if dIdx == 0 then score = score + 0.35 end
            if score < bestScore then
                bestScore = score
                best = info
            end
        end
    end

    if best and npcIndex and npcIndex > 1 then
        -- Slight approach offset along vehicle forward/backward vector so 2 NPCs
        -- sharing a single door (e.g. 2-door car) don't jam against each other.
        local fwd = Vector3f and veh.getForwardVector and veh:getForwardVector(Vector3f.new()) or nil
        if fwd then
            local dirSign = (npcIndex % 2 == 0) and -1 or 1
            -- Bullet transform column 2: (X, Y_up, Z_worldGroundY)
            local fx, fz = fwd:x(), fwd:z()
            local len = math.sqrt(fx * fx + fz * fz)
            if len > 0.001 then
                local step = 0.55 * dirSign
                local cell = getCell and getCell() or nil
                if cell then
                    local ox = best.walkX + (fx / len) * step
                    local oy = best.walkY + (fz / len) * step
                    local oSq = cell:getGridSquare(math.floor(ox), math.floor(oy), math.floor(best.walkZ))
                    if ActorLib.isSquareWalkable(oSq) then
                        best.walkX = ox
                        best.walkY = oy
                    end
                end
            end
        end
    end

    return best
end

function Vehicle.tickPendingDoorClose(shell)
    if not shell or not shell.getModData then return end
    local ok, md = pcall(function() return shell:getModData() end)
    if not ok or not md or not md.livingPendingCloseDoor then return end
    local pending = md.livingPendingCloseDoor
    if ActorLib.nowMs() < (pending.closeAtMs or 0) then return end

    md.livingPendingCloseDoor = nil
    pcall(function()
        if pending.door and pending.door.isOpen and pending.door:isOpen() then
            pending.door:setOpen(false)
        end
    end)
end

local function brieflyOpenDoor(shell, doorPart)
    if not shell or not doorPart or not doorPart.getDoor then return end
    pcall(function()
        local doorObj = doorPart:getDoor()
        if doorObj and not doorObj:isOpen() and not doorObj:isLocked() then
            doorObj:setOpen(true)
            if shell.getModData then
                local md = shell:getModData()
                md.livingPendingCloseDoor = {
                    door = doorObj,
                    closeAtMs = ActorLib.nowMs() + 500,
                }
            end
        end
    end)
end

function Vehicle.boardSeat(veh, targetSeatIdx, doorInfo, shell, st)
    if not veh or not shell or not targetSeatIdx or targetSeatIdx < 1 then
        return false
    end
    if not isPassengerSeatAvailable(veh, targetSeatIdx, shell, nil) then
        return false
    end

    ActorLib.cancelMove(shell)
    ActorLib.clearPoseLock(shell)

    if doorInfo and doorInfo.doorPart then
        brieflyOpenDoor(shell, doorInfo.doorPart)
    end

    local entered = false
    pcall(function()
        local insidePos = veh:getPassengerPosition(targetSeatIdx, "inside")
        local offsetVec = insidePos and insidePos:getOffset() or (Vector3f and Vector3f.new(0, 0, 0))
        if offsetVec then
            -- Use 3-arg BaseVehicle.enter(seat, char, offset): works for ALL seats
            -- including 2-door rear seats that have no "outside" script position!
            entered = veh:enter(targetSeatIdx, shell, offsetVec)
        end
        if not entered and veh:getPassengerPosition(targetSeatIdx, "outside") ~= nil then
            entered = veh:enter(targetSeatIdx, shell)
        end
    end)

    if not entered then
        return false
    end

    pcall(function()
        if veh.setCharacterPosition then
            veh:setCharacterPosition(shell, targetSeatIdx, "inside")
        end
        if veh.playPassengerAnim then
            veh:playPassengerAnim(targetSeatIdx, "idle", shell)
        end
    end)

    local wp = Vector3f and veh.getPassengerWorldPos and veh:getPassengerWorldPos(targetSeatIdx, Vector3f.new()) or nil
    ActorLib.setPoseLock(shell, {
        mode = "in_vehicle",
        vehicle = veh,
        seatIdx = targetSeatIdx,
        x = wp and wp:x() or veh:getX(),
        y = wp and wp:y() or veh:getY(),
        z = wp and wp:z() or veh:getZ(),
        lockPosition = true,
        lockFacing = true,
        forceNonSolid = true,
        forceNonCollidable = true,
        ignoreMovement = true,
        clearMoveVars = true,
        hideWeapon = true,
    })

    if st then
        st.inVehicle = veh
        st.vehicleSeat = targetSeatIdx
        st.pendingVehicleSeat = nil
        st.vehStuckStartMs = nil
        st.lastVehAnimMs = ActorLib.nowMs()
    end

    return true
end

function Vehicle.syncPassengerPos(shell, st)
    if not shell then return false end
    Vehicle.tickPendingDoorClose(shell)

    local veh = (st and st.inVehicle) or (shell.getVehicle and shell:getVehicle())
    if not veh then return false end

    local seatIdx = st and st.vehicleSeat or (veh.getSeat and veh:getSeat(shell)) or -1
    if not seatIdx or seatIdx < 1 then
        Vehicle.exitVehicle(shell, st, "invalid_seat")
        return false
    end

    local okChar, curOccupant = pcall(function() return veh:getCharacter(seatIdx) end)
    if not okChar or (curOccupant ~= nil and curOccupant ~= shell) then
        Vehicle.exitVehicle(shell, st, "seat_lost")
        return false
    end

    local lock = ActorLib.getPoseLock(shell)
    if not lock or not lock.active or lock.mode ~= "in_vehicle" or lock.vehicle ~= veh or lock.seatIdx ~= seatIdx then
        ActorLib.setPoseLock(shell, {
            mode = "in_vehicle",
            vehicle = veh,
            seatIdx = seatIdx,
            x = veh:getX(),
            y = veh:getY(),
            z = veh:getZ(),
            lockPosition = true,
            lockFacing = true,
            forceNonSolid = true,
            forceNonCollidable = true,
            ignoreMovement = true,
            clearMoveVars = true,
            hideWeapon = true,
        })
    end

    local now = ActorLib.nowMs()
    if st and (now - (st.lastVehAnimMs or 0)) >= 1200 then
        st.lastVehAnimMs = now
        pcall(function()
            if veh.playPassengerAnim then
                veh:playPassengerAnim(seatIdx, "idle", shell)
            end
        end)
    end
    return true
end

function Vehicle.exitVehicle(shell, st, reason)
    if not shell then return end
    local veh = (st and st.inVehicle) or (shell.getVehicle and shell:getVehicle())
    local seatIdx = (st and st.vehicleSeat) or (veh and veh.getSeat and veh:getSeat(shell)) or nil

    local doorInfo = nil
    if veh then
        doorInfo = Vehicle.findEntryDoorForSeat(veh, seatIdx or 1, shell, 1)
        if doorInfo and doorInfo.doorPart then
            brieflyOpenDoor(shell, doorInfo.doorPart)
        end
        pcall(function()
            if veh.exit then veh:exit(shell) end
        end)
    end

    local exitX, exitY, exitZ = nil, nil, nil
    if doorInfo and doorInfo.walkable then
        exitX, exitY, exitZ = doorInfo.walkX, doorInfo.walkY, doorInfo.walkZ
    elseif veh then
        local cell = getCell and getCell() or nil
        if cell then
            local sq = cell:getGridSquare(math.floor(veh:getX()), math.floor(veh:getY()), math.floor(veh:getZ()))
            local adj = ActorLib.findBestAdjacentStandSquare(sq, shell:getX(), shell:getY())
            if adj then
                exitX, exitY, exitZ = adj:getX() + 0.5, adj:getY() + 0.5, adj:getZ()
            end
        end
    end

    ActorLib.clearPoseLock(shell, exitX, exitY, exitZ)

    if st then
        st.inVehicle = nil
        st.vehicleSeat = nil
        st.pendingVehicleSeat = nil
        st.vehStuckStartMs = nil
    end
end

function Vehicle.stepVehicleFollow(char, survivorId, player, order, offsetIdx)
    if not char or not player then return false end
    Vehicle.tickPendingDoorClose(char)

    local st = nil
    if not survivorId then
        local md = char.getModData and char:getModData() or nil
        survivorId = md and md.livingSurvivorId or nil
    end
    if survivorId and LivingWorldNPC.getAiState then
        st = LivingWorldNPC.getAiState(survivorId)
    end

    local pVeh = (player and player.getVehicle) and player:getVehicle() or nil
    if not pVeh or order ~= "Seguindo" then
        if (st and st.inVehicle) or (char.getVehicle and char:getVehicle()) then
            Vehicle.exitVehicle(char, st, (not pVeh) and "player_exited" or "order_changed")
        end
        if st then
            st.pendingVehicle = nil
            st.pendingVehicleSeat = nil
            st.vehStuckStartMs = nil
        end
        return false
    end

    local curVeh = (st and st.inVehicle) or (char.getVehicle and char:getVehicle())
    if curVeh then
        if curVeh == pVeh then
            Vehicle.syncPassengerPos(char, st)
            return true
        else
            Vehicle.exitVehicle(char, st, "switching_vehicle")
        end
    end

    -- Ensure NPC isn't stuck in a sitting pose lock while player got in a car
    if ActorLib.isPoseLocked(char) then
        ActorLib.clearPoseLock(char)
    end

    local reservedSeats = Vehicle.getReservedSeatsMap(pVeh, survivorId)

    -- Reserve or acquire a passenger seat >= 1 (NEVER driver seat 0)
    local targetSeat = st and st.pendingVehicleSeat or nil
    if not isPassengerSeatAvailable(pVeh, targetSeat, char, reservedSeats) then
        targetSeat = Vehicle.findFreePassengerSeat(pVeh, char, reservedSeats)
        if st then
            st.pendingVehicle = pVeh
            st.pendingVehicleSeat = targetSeat
        end
    end

    if not targetSeat then
        -- No passenger seat installed/free (e.g. 2-seater where passenger seat is taken).
        -- Never take driver seat 0; shadow safely nearby if stationary.
        local dVeh = ActorLib.dist2D(char:getX(), char:getY(), pVeh:getX(), pVeh:getY())
        if dVeh > 4.0 and LivingWorldNPC.issueMove then
            local cell = getCell and getCell() or nil
            local adj = cell and ActorLib.findBestAdjacentStandSquare(
                cell:getGridSquare(math.floor(pVeh:getX()), math.floor(pVeh:getY()), math.floor(pVeh:getZ())),
                char:getX(), char:getY()
            )
            if adj then
                LivingWorldNPC.issueMove(char, adj:getX() + 0.5, adj:getY() + 0.5, adj:getZ(), true)
            end
        end
        return true
    end

    reservedSeats[targetSeat] = true
    if st then
        st.pendingVehicle = pVeh
        st.pendingVehicleSeat = targetSeat
    end

    local doorInfo = Vehicle.findEntryDoorForSeat(pVeh, targetSeat, char, offsetIdx)
    local now = ActorLib.nowMs()
    local targetX = doorInfo and doorInfo.walkX or pVeh:getX()
    local targetY = doorInfo and doorInfo.walkY or pVeh:getY()
    local targetZ = doorInfo and doorInfo.walkZ or pVeh:getZ()
    local doorX = doorInfo and doorInfo.doorX or targetX
    local doorY = doorInfo and doorInfo.doorY or targetY

    local dToDoor = ActorLib.dist2D(char:getX(), char:getY(), doorX, doorY)
    local dToWalk = ActorLib.dist2D(char:getX(), char:getY(), targetX, targetY)
    local dVeh = ActorLib.dist2D(char:getX(), char:getY(), pVeh:getX(), pVeh:getY())
    local sameZ = math.floor(char:getZ() or 0) == math.floor(targetZ or 0)

    local vehSpeed = 0
    if pVeh.getCurrentSpeedKmHour then
        local okSpd, spd = pcall(function() return math.abs(pVeh:getCurrentSpeedKmHour() or 0) end)
        if okSpd and type(spd) == "number" then vehSpeed = spd end
    end

    -- Track approach stall (e.g. two NPCs queuing for one door on a 2-door car)
    if st then
        local moved = ActorLib.dist2D(char:getX(), char:getY(), st.vehPrevX or char:getX(), st.vehPrevY or char:getY())
        if moved < 0.08 then
            if not st.vehStuckStartMs then st.vehStuckStartMs = now end
        else
            st.vehStuckStartMs = nil
        end
        st.vehPrevX = char:getX()
        st.vehPrevY = char:getY()
    end
    local stuckMs = (st and st.vehStuckStartMs) and (now - st.vehStuckStartMs) or 0

    local closeEnoughToBoard = sameZ and (dToDoor <= 1.95 or dToWalk <= 1.45)
    local jammedNearCar = sameZ and dVeh <= 4.4 and stuckMs >= 900
    local playerDroveFar = dVeh >= 26.0 or (vehSpeed >= 12 and dVeh >= 8.0)

    if closeEnoughToBoard or jammedNearCar or playerDroveFar then
        if Vehicle.boardSeat(pVeh, targetSeat, doorInfo, char, st) then
            return true
        end
    end

    local runMode = (dVeh > 6.5 or vehSpeed > 4) and "sprint" or "run"
    if LivingWorldNPC.tryOpenDoorAhead then
        LivingWorldNPC.tryOpenDoorAhead(char, targetX, targetY, true)
    end
    if LivingWorldNPC.issueMove then
        LivingWorldNPC.issueMove(char, targetX, targetY, targetZ, runMode == "sprint" or runMode == "run")
    end
    return true
end

-- Public compatibility bindings expected by existing modules
function LivingWorldNPC.findFreePassengerSeat(veh, survivorId)
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    local reserved = Vehicle.getReservedSeatsMap(veh, survivorId)
    return Vehicle.findFreePassengerSeat(veh, char, reserved)
end

function LivingWorldNPC.stepNpcVehicleFollow(char, survivorId, player, order, offsetIdx)
    return Vehicle.stepVehicleFollow(char, survivorId, player, order, offsetIdx)
end

function LivingWorldNPC.syncNpcVehiclePos(char, survivorId)
    local st = survivorId and LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    return Vehicle.syncPassengerPos(char, st)
end

function LivingWorldNPC.exitNpcFromVehicle(char, survivorId, fallbackPlayer, offsetIdx)
    local st = survivorId and LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    return Vehicle.exitVehicle(char, st, "manual_exit")
end

return Vehicle
