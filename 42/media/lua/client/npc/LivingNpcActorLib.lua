-- ============================================================================
-- LivingNpcActorLib.lua
-- Player-like actor, physics lock, navigation & world-object interaction lib
-- ============================================================================
-- Purpose:
--   PZ Build 42 SP forbids spawning literal secondary IsoPlayer instances
--   (IsoPlayer.updateInternal2 hijacks IsoPlayer.instance & IsoCamera).
--   This library drives safe IsoZombie human shells at 60 FPS using player
--   AnimSets (ALifeActor) and vanilla PZ B42 managers (SeatingManager,
--   PathFindBehavior2, IsoPlayer wall-climb rules, BaseVehicle doors/seats)
--   so NPC actions behave like a player without 20Hz-vs-60Hz tug-of-war.
-- ============================================================================

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC.ActorLib = LivingWorldNPC.ActorLib or {}

local ActorLib = LivingWorldNPC.ActorLib

local CARDINALS = { "N", "S", "W", "E" }

local DIR_DELTAS = {
    N  = { dx =  0, dy = -1 },
    NE = { dx =  1, dy = -1 },
    E  = { dx =  1, dy =  0 },
    SE = { dx =  1, dy =  1 },
    S  = { dx =  0, dy =  1 },
    SW = { dx = -1, dy =  1 },
    W  = { dx = -1, dy =  0 },
    NW = { dx = -1, dy = -1 },
}

-- ============================================================================
-- 1. Time & Direction Geometry Helpers
-- ============================================================================

function ActorLib.nowMs()
    if getTimestampMs then
        local ok, ms = pcall(getTimestampMs)
        if ok and ms then return ms end
    end
    local okGt, gt = pcall(getGameTime)
    if okGt and gt and gt.getWorldAgeHours then
        return math.floor((gt:getWorldAgeHours() or 0) * 3600000)
    end
    return 0
end

function ActorLib.dist2D(x1, y1, x2, y2)
    local dx = (x2 or 0) - (x1 or 0)
    local dy = (y2 or 0) - (y1 or 0)
    return math.sqrt(dx * dx + dy * dy)
end

function ActorLib.dirToName(dir)
    if dir == nil then return nil end
    if type(dir) == "string" then return dir end
    local ok, name = pcall(function() return dir:name() end)
    if ok and type(name) == "string" then return name end
    local okS, str = pcall(tostring, dir)
    if okS and type(str) == "string" then return str end
    return nil
end

function ActorLib.stringToDir(dirStr)
    if not dirStr then return IsoDirections and IsoDirections.S or nil end
    if type(dirStr) ~= "string" then return dirStr end
    if IsoDirections then
        if IsoDirections.fromString then
            local ok, d = pcall(function() return IsoDirections.fromString(dirStr) end)
            if ok and d then return d end
        end
        if IsoDirections[dirStr] then
            return IsoDirections[dirStr]
        end
    end
    return nil
end

function ActorLib.dirToDelta(dir)
    local name = ActorLib.dirToName(dir)
    local entry = name and DIR_DELTAS[name] or nil
    if entry then
        return entry.dx, entry.dy
    end
    return 0, 1
end

function ActorLib.dirToUnitVec(dir)
    local dx, dy = ActorLib.dirToDelta(dir)
    local len = math.sqrt(dx * dx + dy * dy)
    if len <= 0.0001 then return 0, 1 end
    return dx / len, dy / len
end

function ActorLib.cardinalRotLeft(dirStr)
    if dirStr == "N" then return "W" end
    if dirStr == "W" then return "S" end
    if dirStr == "S" then return "E" end
    if dirStr == "E" then return "N" end
    return "S"
end

function ActorLib.cardinalRotRight(dirStr)
    if dirStr == "N" then return "E" end
    if dirStr == "E" then return "S" end
    if dirStr == "S" then return "W" end
    if dirStr == "W" then return "N" end
    return "S"
end

function ActorLib.cardinalOpposite(dirStr)
    if dirStr == "N" then return "S" end
    if dirStr == "S" then return "N" end
    if dirStr == "W" then return "E" end
    if dirStr == "E" then return "W" end
    return "N"
end

function ActorLib.deltaToCardinalDir(dx, dy)
    local name
    if math.abs(dx or 0) >= math.abs(dy or 0) then
        name = ((dx or 0) >= 0) and "E" or "W"
    else
        name = ((dy or 0) >= 0) and "S" or "N"
    end
    return ActorLib.stringToDir(name), name
end

-- ============================================================================
-- 2. Character Facing & Position Application
-- ============================================================================

function ActorLib.setPositionImmediate(char, x, y, z)
    if not char then return end
    pcall(function()
        if x ~= nil then
            char:setX(x)
            if char.setLastX then char:setLastX(x) end
            if char.setNx then char:setNx(x) end
            if char.setNextX then char:setNextX(x) end
        end
        if y ~= nil then
            char:setY(y)
            if char.setLastY then char:setLastY(y) end
            if char.setNy then char:setNy(y) end
            if char.setNextY then char:setNextY(y) end
        end
        if z ~= nil then
            char:setZ(z)
            if char.setLastZ then char:setLastZ(z) end
            if char.setNz then char:setNz(z) end
        end
    end)
end

function ActorLib.faceDirectionImmediate(char, dir, vx, vy)
    if not char then return end
    local isoDir = ActorLib.stringToDir(dir)
    local lookX, lookY = vx, vy
    if (lookX == nil or lookY == nil) and isoDir then
        lookX, lookY = ActorLib.dirToUnitVec(isoDir)
    end
    pcall(function()
        if isoDir and char.setDir then
            char:setDir(isoDir)
        end
        if isoDir and char.faceDirection then
            char:faceDirection(isoDir)
        end
        if lookX ~= nil and lookY ~= nil and Vector2 and char.setForwardDirection then
            char:setForwardDirection(Vector2.new(lookX, lookY))
        end
    end)
end

-- ============================================================================
-- 3. Animation Profile & Mutually Exclusive State Variables
-- ============================================================================

local function clearWindowClimbVars(char)
    if not char then return end
    pcall(function()
        if char.clearVariable then
            char:clearVariable("ClimbWindowStarted")
            char:clearVariable("ClimbWindowEnd")
            char:clearVariable("ClimbWindowFinished")
            char:clearVariable("ClimbWindowOutcome")
            char:clearVariable("ClimbWindowGetUpBack")
            char:clearVariable("ClimbWindowGetUpFront")
            char:clearVariable("BlockWindow")
        elseif char.setVariable then
            char:setVariable("ClimbWindowStarted", false)
            char:setVariable("ClimbWindowEnd", false)
            char:setVariable("ClimbWindowFinished", false)
            char:setVariable("BlockWindow", false)
        end
        if char.setIgnoreMovement then char:setIgnoreMovement(false) end
        if char.setHideWeaponModel then char:setHideWeaponModel(false) end
        if char.setbClimbing then char:setbClimbing(false) end
    end)
end

function ActorLib.exitActionStateToIdle(char)
    if not char then return end
    pcall(function()
        if char.setStateMachineLocked then char:setStateMachineLocked(false) end
        if char.setIgnoreMovement then char:setIgnoreMovement(false) end
        if char.setHideWeaponModel then char:setHideWeaponModel(false) end
        if char.setbClimbing then char:setbClimbing(false) end
        if char.setVariable then
            char:setVariable("BlockWindow", false)
            char:setVariable("ClimbWindowFinished", true)
            char:setVariable("ClimbFenceFinished", true)
        end
        if ZombieIdleState ~= nil and char.setDefaultState then
            char:setDefaultState(ZombieIdleState.instance())
        end
        if ZombieIdleState ~= nil and char.changeState then
            char:changeState(ZombieIdleState.instance())
        end
        clearWindowClimbVars(char)
        if char.clearVariable then
            char:clearVariable("ClimbFenceStarted")
            char:clearVariable("ClimbFenceFinished")
            char:clearVariable("ClimbFenceOutcome")
        end
    end)
end

function ActorLib.clearActionAnimVars(char)
    if not char then return end
    pcall(function()
        if char.setSittingOnFurniture then char:setSittingOnFurniture(false) end
        if char.setSitOnFurnitureObject then char:setSitOnFurnitureObject(nil) end
        if char.clearVariable then
            char:clearVariable("SitOnFurnitureDirection")
            char:clearVariable("SitOnFurnitureStarted")
            char:clearVariable("SitOnFurnitureAnim")
            char:clearVariable("ALifeSitFurniture")
            char:clearVariable("ALifeSitGround")
            char:clearVariable("ALifeRestAction")
            char:clearVariable("ALifeDriving")
            char:clearVariable("ALifeDrivingSeated")
            char:clearVariable("ALifeClimbWallStart")
            char:clearVariable("ALifeClimbWallVault")
            char:clearVariable("ALifeClimbWindowStart")
            char:clearVariable("ALifeClimbWindowEnd")
            char:clearVariable("ClimbFenceStarted")
            char:clearVariable("ClimbFenceFinished")
            char:clearVariable("ClimbFenceOutcome")
            char:clearVariable("BumpType")
        else
            char:setVariable("ALifeSitFurniture", false)
            char:setVariable("ALifeSitGround", false)
            char:setVariable("ALifeRestAction", "")
            char:setVariable("ALifeDriving", false)
            char:setVariable("ALifeDrivingSeated", false)
            char:setVariable("ALifeClimbWallStart", false)
            char:setVariable("ALifeClimbWallVault", false)
            char:setVariable("ALifeClimbWindowStart", false)
            char:setVariable("ALifeClimbWindowEnd", false)
            char:setVariable("SitOnFurnitureStarted", false)
        end
        clearWindowClimbVars(char)
        if char.setHideWeaponModel then char:setHideWeaponModel(false) end
    end)
end

function ActorLib.ensureHumanVariables(char)
    if not char then return end
    pcall(function()
        char:setVariable("ALifeActor", true)
        if char.setUseless then char:setUseless(true) end
        if char.setVariable then
            char:setVariable("bCrawling", false)
        end
    end)
end

function ActorLib.cancelMove(char)
    if not char then return end
    pcall(function()
        local pfb = char.getPathFindBehavior2 and char:getPathFindBehavior2() or nil
        if pfb then
            if pfb.reset then pfb:reset() end
            if pfb.cancel then pfb:cancel() end
        end
        if char.setPath2 then char:setPath2(nil) end
        if char.setVariable then
            char:setVariable("bPathfind", false)
            char:setVariable("bMoving", false)
        end
    end)
end

-- ============================================================================
-- 4. 60-FPS Static Pose & Physics Lock (Eliminates Shaking / Separation Push)
-- ============================================================================

function ActorLib.getPoseLock(char)
    if not char or not char.getModData then return nil end
    local ok, md = pcall(function() return char:getModData() end)
    if not ok or not md then return nil end
    return md.livingPoseLock
end

function ActorLib.isPoseLocked(char)
    local lock = ActorLib.getPoseLock(char)
    return lock ~= nil and lock.active == true
end

function ActorLib.getActiveMode(char)
    local lock = ActorLib.getPoseLock(char)
    if lock and lock.active then return lock.mode end
    return nil
end

function ActorLib.setPoseLock(char, opts)
    if not char or not char.getModData then return nil end
    local ok, md = pcall(function() return char:getModData() end)
    if not ok or not md then return nil end

    local lock = {
        active = true,
        mode = (opts and opts.mode) or "static",
        x = opts and opts.x or nil,
        y = opts and opts.y or nil,
        z = opts and opts.z or nil,
        dir = opts and ActorLib.stringToDir(opts.dir) or nil,
        dirName = opts and ActorLib.dirToName(opts.dir) or nil,
        lookX = opts and opts.lookX or nil,
        lookY = opts and opts.lookY or nil,
        lockPosition = not (opts and opts.lockPosition == false),
        lockFacing = not (opts and opts.lockFacing == false),
        forceNonSolid = not (opts and opts.forceNonSolid == false),
        forceNonCollidable = not (opts and opts.forceNonCollidable == false),
        ignoreMovement = not (opts and opts.ignoreMovement == false),
        clearMoveVars = not (opts and opts.clearMoveVars == false),
        furnitureObj = opts and opts.furnitureObj or nil,
        approachX = opts and opts.approachX or nil,
        approachY = opts and opts.approachY or nil,
        approachZ = opts and opts.approachZ or nil,
        vehicle = opts and opts.vehicle or nil,
        seatIdx = opts and opts.seatIdx or nil,
        hideWeapon = opts and opts.hideWeapon == true or false,
        objectInvalidated = false,
        startedAtMs = ActorLib.nowMs(),
    }

    if not lock.dirName and lock.dir then
        lock.dirName = ActorLib.dirToName(lock.dir)
    end
    if (lock.lookX == nil or lock.lookY == nil) and lock.dir then
        lock.lookX, lock.lookY = ActorLib.dirToUnitVec(lock.dir)
    end

    md.livingPoseLock = lock
    ActorLib.applyPoseLockFrame(char, lock)
    return lock
end

function ActorLib.applyPoseLockFrame(char, lock)
    if not char or not lock or not lock.active then return end

    ActorLib.ensureHumanVariables(char)

    pcall(function()
        if lock.forceNonCollidable and char.setCollidable then
            char:setCollidable(false)
        end
        if lock.forceNonSolid and char.setSolid then
            char:setSolid(false)
        end
        if lock.ignoreMovement and char.setIgnoreMovement then
            char:setIgnoreMovement(true)
        end
        if lock.hideWeapon and char.setHideWeaponModel then
            char:setHideWeaponModel(true)
        end
    end)

    if lock.clearMoveVars then
        pcall(function()
            local pfb = char.getPathFindBehavior2 and char:getPathFindBehavior2() or nil
            if pfb and pfb.isMovingUsingPathFind and pfb:isMovingUsingPathFind() then
                if pfb.reset then pfb:reset() end
                if pfb.cancel then pfb:cancel() end
            end
            if char.getPath2 and char:getPath2() ~= nil and char.setPath2 then
                char:setPath2(nil)
            end
            char:setVariable("bPathfind", false)
            char:setVariable("bMoving", false)
        end)
    end

    if lock.mode == "sit_furniture" then
        local obj = lock.furnitureObj
        local validObj = false
        if obj then
            local okIdx, idx = pcall(function() return obj:getObjectIndex() end)
            validObj = okIdx and idx ~= nil and idx ~= -1
        end
        if not validObj then
            lock.objectInvalidated = true
        else
            pcall(function()
                if char.setSittingOnFurniture then char:setSittingOnFurniture(true) end
                if char.setSitOnFurnitureObject then char:setSitOnFurnitureObject(obj) end
                if char.setSitOnFurnitureDirection and lock.dir then
                    char:setSitOnFurnitureDirection(lock.dir)
                end
                char:setVariable("SitOnFurnitureDirection", "Front")
                char:setVariable("SitOnFurnitureStarted", true)
                char:setVariable("ALifeSitFurniture", true)
                char:setVariable("ALifeSitGround", false)
                if lock.restAction and lock.restAction ~= "" then
                    char:setVariable("ALifeRestAction", tostring(lock.restAction))
                elseif char.clearVariable then
                    char:clearVariable("ALifeRestAction")
                else
                    char:setVariable("ALifeRestAction", "")
                end
                if char.setHideWeaponModel then
                    char:setHideWeaponModel(lock.hideWeapon == true)
                end
                char:setVariable("ALifeDriving", false)
                char:setVariable("ALifeDrivingSeated", false)
            end)
        end
    elseif lock.mode == "sit_ground" then
        pcall(function()
            if char.setSittingOnFurniture then char:setSittingOnFurniture(false) end
            if char.setSitOnFurnitureObject then char:setSitOnFurnitureObject(nil) end
            char:setVariable("ALifeSitGround", true)
            char:setVariable("ALifeSitFurniture", false)
            if lock.restAction and lock.restAction ~= "" then
                char:setVariable("ALifeRestAction", tostring(lock.restAction))
            elseif char.clearVariable then
                char:clearVariable("ALifeRestAction")
            else
                char:setVariable("ALifeRestAction", "")
            end
            if char.setHideWeaponModel then
                char:setHideWeaponModel(lock.hideWeapon == true)
            end
            char:setVariable("ALifeDriving", false)
            char:setVariable("ALifeDrivingSeated", false)
        end)
    elseif lock.mode == "rest_action" then
        pcall(function()
            if char.setSittingOnFurniture then char:setSittingOnFurniture(false) end
            if char.setSitOnFurnitureObject then char:setSitOnFurnitureObject(nil) end
            if char.clearVariable then
                char:clearVariable("SitOnFurnitureDirection")
                char:clearVariable("SitOnFurnitureStarted")
            else
                char:setVariable("SitOnFurnitureStarted", false)
            end
            char:setVariable("ALifeSitFurniture", false)
            char:setVariable("ALifeSitGround", false)
            char:setVariable("ALifeDriving", false)
            char:setVariable("ALifeDrivingSeated", false)
            if lock.restAction and lock.restAction ~= "" then
                char:setVariable("ALifeRestAction", tostring(lock.restAction))
            elseif char.clearVariable then
                char:clearVariable("ALifeRestAction")
            else
                char:setVariable("ALifeRestAction", "")
            end
            if char.setHideWeaponModel then
                char:setHideWeaponModel(lock.hideWeapon == true)
            end
        end)
    elseif lock.mode == "in_vehicle" then
        local veh = lock.vehicle
        local seatIdx = lock.seatIdx
        if not veh or seatIdx == nil then
            lock.objectInvalidated = true
        else
            pcall(function()
                local curVeh = char.getVehicle and char:getVehicle() or nil
                if curVeh ~= veh and char.setVehicle then
                    char:setVehicle(veh)
                end
                if veh.getPassengerWorldPos and Vector3f then
                    local wp = veh:getPassengerWorldPos(seatIdx, Vector3f.new())
                    if wp then
                        lock.x = wp:x()
                        lock.y = wp:y()
                        lock.z = wp:z()
                    end
                end
                local lookFx, lookFy = nil, nil
                if veh.getForwardVector and Vector3f then
                    local fwd = veh:getForwardVector(Vector3f.new())
                    if fwd then
                        -- Bullet physics transform column 2: (X, Y_up, Z_worldGroundY)
                        local fx, fz = fwd:x(), fwd:z()
                        local len = math.sqrt(fx * fx + fz * fz)
                        if len > 0.001 then
                            lookFx = fx / len
                            lookFy = fz / len
                        end
                    end
                end
                if lookFx and lookFy then
                    lock.lookX = lookFx
                    lock.lookY = lookFy
                    local cDir = ActorLib.deltaToCardinalDir(lookFx, lookFy)
                    if cDir then lock.dir = cDir end
                elseif veh.getDir then
                    local vDir = veh:getDir()
                    if vDir then
                        lock.dir = vDir
                        lock.lookX, lock.lookY = ActorLib.dirToUnitVec(vDir)
                    end
                end
                char:setVariable("ALifeDriving", true)
                char:setVariable("ALifeDrivingSeated", true)
                char:setVariable("ALifeSitFurniture", false)
                char:setVariable("ALifeSitGround", false)
            end)
        end
    end

    if lock.lockPosition and lock.x and lock.y and lock.z then
        ActorLib.setPositionImmediate(char, lock.x, lock.y, lock.z)
    end
    if lock.lockFacing then
        ActorLib.faceDirectionImmediate(char, lock.dir, lock.lookX, lock.lookY)
    end
end

function ActorLib.clearPoseLock(char, restoreX, restoreY, restoreZ)
    if not char then return end
    local md = nil
    if char.getModData then
        local ok, data = pcall(function() return char:getModData() end)
        if ok then md = data end
    end
    local prevLock = md and md.livingPoseLock or nil
    if md then
        md.livingPoseLock = nil
    end

    ActorLib.clearActionAnimVars(char)

    pcall(function()
        if char.setSolid then char:setSolid(true) end
        if char.setCollidable then char:setCollidable(true) end
        if char.setIgnoreMovement then char:setIgnoreMovement(false) end
    end)

    local rx = restoreX or (prevLock and prevLock.approachX)
    local ry = restoreY or (prevLock and prevLock.approachY)
    local rz = restoreZ or (prevLock and prevLock.approachZ)
    if rx and ry and rz then
        ActorLib.setPositionImmediate(char, rx, ry, rz)
    end
end

function ActorLib.applyWeaponStance(char, stance)
    if not char then return end
    pcall(function()
        if type(stance) == "table" and stance.weaponHeld == true then
            char:setVariable("ALifeWeaponHeld", true)
            char:setVariable("ALifeAimWalk", stance.aimWalk == true)
            char:setVariable("ALifeArms", tostring(stance.arms or "melee"))
            char:setVariable("ALifeGrip", tostring(stance.grip or "1hand"))
            char:setVariable("ALifeCombatSpeed", tonumber(stance.combatSpeed) or 1.0)
        else
            char:setVariable("ALifeWeaponHeld", false)
            char:setVariable("ALifeAimWalk", false)
            char:setVariable("ALifeCombatSpeed", 1.0)
        end
    end)
end

local function silenceLivingNpcZombieVoice(char)
    if not char then return end
    pcall(function()
        local desc = char.getDescriptor and char:getDescriptor() or nil
        if desc and desc.setVoicePrefix then
            desc:setVoicePrefix("ALifeSilentBank")
        end
        if char.setHurtSound then
            char:setHurtSound("ALifeSilentBankHurt")
        end
    end)

    local emitter = nil
    local eventId = nil
    local hasEventId = false
    pcall(function()
        emitter = char.getEmitter and char:getEmitter() or nil
        eventId = char.vocalEvent
        hasEventId = eventId ~= nil and eventId ~= 0
    end)
    if hasEventId and emitter and type(emitter.stopSoundLocal) == "function" then
        pcall(function() emitter:stopSoundLocal(eventId) end)
        pcall(function() char.vocalEvent = 0 end)
    end
end

function ActorLib.onZombieUpdate(char)
    if not char then return end
    silenceLivingNpcZombieVoice(char)
    local okDead, dead = pcall(function() return char:isDead() end)
    if okDead and dead then return end

    local md = char.getModData and char:getModData() or nil

    -- Always guard zombie fence climb against zombie lunge animation/state hijack
    local okClimbing, climbing = pcall(function()
        return char.isClimbingFence and char:isClimbingFence()
    end)
    if okClimbing and climbing then
        pcall(function()
            local outcome = char.getVariableString and char:getVariableString("ClimbFenceOutcome")
            if outcome == "lunge" or outcome == "obstacle" then
                char:setVariable("ClimbFenceOutcome", "success")
            end
            char:setVariable("FenceLungeX", 0.0)
            char:setVariable("FenceLungeY", 0.0)
        end)
    end

    -- Keep active eating animation looping smoothly without bumping/falling until finished
    if md and type(md.livingEatAction) == "table" then
        local now = ActorLib.nowMs()
        if now < (md.livingEatAction.finishMs or 0) then
            pcall(function()
                if char.setBumpFall then char:setBumpFall(false) end
                if char.setBumpDone then char:setBumpDone(false) end
                char:setVariable("BumpFall", false)
                char:setVariable("BumpDone", false)
                char:setVariable("BumpAnimFinished", false)
                char:setVariable("BumpType", md.livingEatAction.bumpType or "ALifeSnackBite")
                char:setVariable("ALifeActor", true)
                char:setVariable("bMoving", false)
                char:setVariable("bPathfind", false)
            end)
        end
    end

    -- Keep active combat swing/shoot animation clean at 60 FPS without falling or losing BumpedState
    if md and md.livingAttackAnimUntilMs then
        local now = ActorLib.nowMs()
        local elapsed = now - (md.livingAttackAnimStartMs or 0)
        local finished = false
        if elapsed >= 180 then
            pcall(function()
                if char.getVariableBoolean and char:getVariableBoolean("BumpAnimFinished") then
                    finished = true
                end
            end)
        end
        if finished or now >= md.livingAttackAnimUntilMs then
            md.livingAttackAnimUntilMs = nil
            md.livingAttackAnimStartMs = nil
            md.livingAttackBumpType = nil
            pcall(function()
                if char.clearVariable then char:clearVariable("BumpType") end
                if char.setBumpDone then char:setBumpDone(true) end
                if char.setVariable then
                    char:setVariable("BumpDone", true)
                    char:setVariable("BumpAnimFinished", true)
                end
                if BumpedState ~= nil and char.getCurrentState and char:getCurrentState() == BumpedState.instance() and ZombieIdleState ~= nil then
                    char:changeState(ZombieIdleState.instance())
                end
            end)
        else
            local bt = md.livingAttackBumpType or "ALifeAttackMelee"
            pcall(function()
                if char.setMoving then char:setMoving(false) end
                if char.setRunning then char:setRunning(false) end
                if char.setBumpFall then char:setBumpFall(false) end
                if char.setBumpDone then char:setBumpDone(false) end
                if char.setVariable then
                    char:setVariable("ALifeActor", true)
                    char:setVariable("ALifeCombatSpeed", tonumber(md.livingWeaponStance and md.livingWeaponStance.combatSpeed) or 1.0)
                    char:setVariable("BumpFall", false)
                    char:setVariable("BumpDone", false)
                    char:setVariable("BumpAnimFinished", false)
                    char:setVariable("bMoving", false)
                    char:setVariable("bPathfind", false)
                    char:setVariable("BumpType", bt)
                end
                if char.setBumpType then char:setBumpType(bt) end
                if BumpedState ~= nil and char.changeState and char.getCurrentState
                    and char:getCurrentState() ~= BumpedState.instance() then
                    char:changeState(BumpedState.instance())
                end
            end)
        end
    elseif md and type(md.livingActivityBumpType) == "string" and md.livingActivityBumpType ~= "" then
        -- Keep active manual NPC activity (e.g., exercise) locked cleanly in BumpedState at 60 FPS
        local bt = md.livingActivityBumpType
        local hideWeapon = (md.livingActivityHideWeapon == true)
        pcall(function()
            local bh = char.getPathFindBehavior2 and char:getPathFindBehavior2() or nil
            if bh then pcall(function() bh:cancel() end) end
            if char.setMoving then char:setMoving(false) end
            if char.setRunning then char:setRunning(false) end
            if char.setBumpFall then char:setBumpFall(false) end
            if char.setBumpDone then char:setBumpDone(false) end
            if char.setHideWeaponModel then char:setHideWeaponModel(hideWeapon) end
            if char.setVariable then
                char:setVariable("ALifeActor", true)
                if hideWeapon then
                    char:setVariable("ALifeWeaponHeld", false)
                    char:setVariable("ALifeAimWalk", false)
                end
                char:setVariable("BumpFall", false)
                char:setVariable("BumpDone", false)
                char:setVariable("BumpAnimFinished", false)
                char:setVariable("bMoving", false)
                char:setVariable("bPathfind", false)
                char:setVariable("BumpType", bt)
            end
            if char.setBumpType then char:setBumpType(bt) end
            if BumpedState ~= nil and char.changeState and char.getCurrentState
                and char:getCurrentState() ~= BumpedState.instance() then
                char:changeState(BumpedState.instance())
            end
        end)
    end

    local lock = ActorLib.getPoseLock(char)
    if lock and lock.active then
        ActorLib.applyPoseLockFrame(char, lock)
    end
end

-- ============================================================================
-- 5. Walkability & Safe Navigation Primitives
-- ============================================================================

function ActorLib.isSquareWalkable(sq)
    if not sq then return false end
    local okFloor, hasFloor = pcall(function() return sq:TreatAsSolidFloor() end)
    if not okFloor or not hasFloor then return false end
    local okSolid, solid = pcall(function() return sq:isSolid() or sq:isSolidTrans() end)
    if okSolid and solid then return false end
    if IsoFlagType and sq.has then
        local okF, fSolid = pcall(function() return sq:has(IsoFlagType.solid) end)
        if okF and fSolid then return false end
    end
    local okVeh, hasVeh = pcall(function()
        return sq.getVehicleContainer and sq:getVehicleContainer() ~= nil
    end)
    if okVeh and hasVeh then return false end
    return true
end

function ActorLib.findBestAdjacentStandSquare(targetSq, refX, refY)
    if not targetSq then return nil end
    if ActorLib.isSquareWalkable(targetSq) then
        return targetSq
    end
    local cell = getCell and getCell() or nil
    if not cell then return nil end

    local tx, ty, tz = targetSq:getX(), targetSq:getY(), targetSq:getZ()
    local bestSq = nil
    local bestDist = 999999

    local offsets = {
        { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 },
        { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 },
    }
    for _, off in ipairs(offsets) do
        local sq = cell:getGridSquare(tx + off[1], ty + off[2], tz)
        if ActorLib.isSquareWalkable(sq) then
            local cx, cy = sq:getX() + 0.5, sq:getY() + 0.5
            local d = ActorLib.dist2D(refX or cx, refY or cy, cx, cy)
            if d < bestDist then
                bestDist = d
                bestSq = sq
            end
        end
    end
    return bestSq
end

function ActorLib.canStepBetween(fromSq, toSq)
    if not fromSq or not toSq then return false end
    if fromSq:getZ() ~= toSq:getZ() then return false end
    local okBlk, blocked = pcall(function()
        return fromSq.isBlockedTo and fromSq:isBlockedTo(toSq)
    end)
    if okBlk and blocked then return false end
    return true
end

-- ============================================================================
-- 6. Player-Like Furniture Seat Resolver (PZ B42 SeatingManager)
-- ============================================================================

function ActorLib.getFurnitureFacingAndOffset(obj)
    if not obj then return nil end
    local sprite = obj.getSprite and obj:getSprite() or nil
    if not sprite then return nil end

    local sq = obj.getSquare and obj:getSquare() or nil
    if not sq then return nil end

    local sm = nil
    if SeatingManager and SeatingManager.getInstance then
        local okSm, inst = pcall(function() return SeatingManager.getInstance() end)
        if okSm then sm = inst end
    end

    local posCount = 0
    if sm and sm.getTilePositionCount then
        local okCnt, cnt = pcall(function() return sm:getTilePositionCount(obj) end)
        if okCnt and type(cnt) == "number" then
            posCount = cnt
        end
    end

    local facingStr = nil
    if sm and posCount > 0 and sm.getFacingDirection then
        local okFace, f = pcall(function() return sm:getFacingDirection(obj) end)
        if okFace and type(f) == "string" and DIR_DELTAS[f] then
            facingStr = f
        end
    end

    if not facingStr then
        local props = sprite.getProperties and sprite:getProperties() or nil
        if props and props.get then
            local okVal, val = pcall(function() return props:get("Facing") end)
            if okVal and type(val) == "string" and DIR_DELTAS[val] then
                facingStr = val
            end
        end
    end
    if not facingStr then facingStr = "S" end

    local tx, ty = 0, 0
    local hasSeatingData = (posCount > 0)
    if hasSeatingData and sm and sm.getTranslation and Vector3f then
        local outVec = Vector3f.new()
        local okTr, res = pcall(function()
            return sm:getTranslation(sprite, facingStr, outVec)
        end)
        if okTr and res then
            local rx = tonumber(res:x()) or 0
            local ry = tonumber(res:y()) or 0
            if rx >= -0.6 and rx <= 0.6 then tx = rx end
            if ry >= -0.6 and ry <= 0.6 then ty = ry end
        end
    end

    local fx, fy, fz = sq:getX(), sq:getY(), sq:getZ()
    return {
        obj = obj,
        fx = fx,
        fy = fy,
        fz = fz,
        facingStr = facingStr,
        facingDir = ActorLib.stringToDir(facingStr),
        seatX = fx + 0.5 + tx,
        seatY = fy + 0.5 + ty,
        seatZ = fz,
        hasSeatingData = hasSeatingData,
    }
end

function ActorLib.isToiletObject(obj)
    if not obj then return false end
    local sprite = obj.getSprite and obj:getSprite() or nil
    local spriteName = string.lower(tostring((sprite and sprite.getName and sprite:getName()) or ""))
    if spriteName:find("^fixtures_bathroom_01_[0-7]$")
        or spriteName:find("^fixtures_bathroom_02_[4-7]$") then
        return true
    end
    local parts = { spriteName }
    local props = sprite and sprite.getProperties and sprite:getProperties() or nil
    if props and props.get then
        local okG, gn = pcall(function() return props:get("GroupName") end)
        if okG and type(gn) == "string" then table.insert(parts, string.lower(gn)) end
        local okC, cn = pcall(function() return props:get("CustomName") end)
        if okC and type(cn) == "string" then table.insert(parts, string.lower(cn)) end
    end
    pcall(function()
        if obj.getObjectName then table.insert(parts, string.lower(tostring(obj:getObjectName() or ""))) end
    end)
    local combined = table.concat(parts, " ")
    return combined:find("toilet", 1, true) ~= nil
        or combined:find("latrine", 1, true) ~= nil
        or combined:find("outhouse", 1, true) ~= nil
        or combined:find("urinal", 1, true) ~= nil
        or combined:find("vaso sanitario", 1, true) ~= nil
        or combined:find("privada", 1, true) ~= nil
        or combined:find(" wc ", 1, true) ~= nil
        or combined:sub(1, 3) == "wc "
end

function ActorLib.isFurnitureSpriteCandidate(obj, allowBeds)
    if not obj then return false end
    local sprite = obj.getSprite and obj:getSprite() or nil
    if not sprite then return false end
    local sm = SeatingManager and SeatingManager.getInstance and SeatingManager.getInstance() or nil
    local hasSeating = false
    if sm and sm.getTilePositionCount then
        local ok, cnt = pcall(function() return sm:getTilePositionCount(obj) end)
        hasSeating = ok and type(cnt) == "number" and cnt > 0
    end

    local props = sprite.getProperties and sprite:getProperties() or nil
    local function propHas(key)
        if not props then return false end
        if props.has then
            local ok, res = pcall(function() return props:has(key) end)
            if ok and res then return true end
        end
        if props.get then
            local okV, val = pcall(function() return props:get(key) end)
            return okV and val ~= nil and val ~= ""
        end
        return false
    end

    if propHas("IsChair") or propHas("IsCouch") or propHas("IsBench") or propHas("IsStool") then
        return true
    end
    if allowBeds == true and propHas("BedType") then
        return true
    end
    local groupName = nil
    if props and props.get then
        local okG, gn = pcall(function() return props:get("GroupName") end)
        if okG and type(gn) == "string" then groupName = string.lower(gn) end
    end
    local customName = nil
    if props and props.get then
        local okC, cn = pcall(function() return props:get("CustomName") end)
        if okC and type(cn) == "string" then customName = string.lower(cn) end
    end
    local combined = (groupName or "") .. " " .. (customName or "")
    local spriteName = string.lower(tostring((sprite.getName and sprite:getName()) or ""))
    if combined:find("chair") or combined:find("couch") or combined:find("sofa")
        or combined:find("armchair") or combined:find("stool") or combined:find("bench")
        or combined:find("pew") or combined:find("recliner") or combined:find("loveseat")
        or combined:find("toilet") or combined:find("cadeira") or combined:find("poltrona") or combined:find("banco")
        or spriteName:find("^fixtures_bathroom_01_[0-7]$") then
        return true
    end
    if allowBeds == true and (
        combined:find("bed") or combined:find("cama") or combined:find("mattress")
        or spriteName:find("furniture_bedding", 1, true)
    ) then
        return true
    end
    -- Require seating data when sprite properties only classify generic bed/seat
    if hasSeating and (allowBeds == true or not propHas("BedType")) then
        return true
    end
    return false
end

function ActorLib.resolveFurnitureApproachSquare(objSq, facingStr, refX, refY)
    if not objSq then return nil end
    local cell = getCell and getCell() or nil
    if not cell then return nil end

    local fx, fy, fz = objSq:getX(), objSq:getY(), objSq:getZ()
    local frontDx, frontDy = ActorLib.dirToDelta(facingStr)
    local leftStr = ActorLib.cardinalRotLeft(facingStr)
    local rightStr = ActorLib.cardinalRotRight(facingStr)
    local leftDx, leftDy = ActorLib.dirToDelta(leftStr)
    local rightDx, rightDy = ActorLib.dirToDelta(rightStr)

    local candidates = {
        { dx = frontDx, dy = frontDy, priority = 0 },
        { dx = leftDx,  dy = leftDy,  priority = 1 },
        { dx = rightDx, dy = rightDy, priority = 1 },
    }
    for _, off in ipairs(candidates) do
        local sq = cell:getGridSquare(fx + off.dx, fy + off.dy, fz)
        if ActorLib.isSquareWalkable(sq) and ActorLib.canStepBetween(sq, objSq) then
            return sq
        end
    end

    -- Fallback: any orthogonally adjacent standable tile
    local bestSq = nil
    local bestDist = 999999
    for _, off in ipairs({ {0,-1}, {1,0}, {0,1}, {-1,0} }) do
        local sq = cell:getGridSquare(fx + off[1], fy + off[2], fz)
        if ActorLib.isSquareWalkable(sq) and ActorLib.canStepBetween(sq, objSq) then
            local d = ActorLib.dist2D(refX or (fx + 0.5), refY or (fy + 0.5), sq:getX() + 0.5, sq:getY() + 0.5)
            if d < bestDist then
                bestDist = d
                bestSq = sq
            end
        end
    end
    if bestSq then return bestSq end

    -- Fallback diagonal for tight bathrooms if orthogonal sides are blocked by sinks/tubs
    for _, off in ipairs({ {1,-1}, {1,1}, {-1,1}, {-1,-1} }) do
        local sq = cell:getGridSquare(fx + off[1], fy + off[2], fz)
        if ActorLib.isSquareWalkable(sq) and ActorLib.canStepBetween(sq, objSq) then
            local d = ActorLib.dist2D(refX or (fx + 0.5), refY or (fy + 0.5), sq:getX() + 0.5, sq:getY() + 0.5)
            if d < bestDist then
                bestDist = d
                bestSq = sq
            end
        end
    end
    return bestSq
end

function ActorLib.resolveFurnitureSeatPlan(char, obj, isSpotReservedFn, allowBeds)
    if not char or not obj then return nil end
    if not ActorLib.isFurnitureSpriteCandidate(obj, allowBeds) then return nil end

    local okOcc, occupied = pcall(function()
        return obj.isFurnitureOccupied and obj:isFurnitureOccupied(char)
    end)
    if okOcc and occupied then return nil end

    local info = ActorLib.getFurnitureFacingAndOffset(obj)
    if not info or not info.hasSeatingData then
        -- Without PZ B42 SeatingData, Bob_SatChair cannot resolve seat height offset
        -- and appears floating in mid-air; prefer ground sit when no valid seating data exists.
        return nil
    end

    local objSq = obj:getSquare()
    local approachSq = ActorLib.resolveFurnitureApproachSquare(
        objSq, info.facingStr, char:getX(), char:getY()
    )
    if not approachSq then return nil end

    if isSpotReservedFn and isSpotReservedFn(info.fx, info.fy, info.fz, info.seatX, info.seatY) then
        return nil
    end

    info.approachSq = approachSq
    info.approachX = approachSq:getX() + 0.5
    info.approachY = approachSq:getY() + 0.5
    info.approachZ = approachSq:getZ()
    return info
end

function ActorLib.enterFurnitureSit(char, seatPlan)
    if not char or not seatPlan or not seatPlan.obj then return false end
    ActorLib.cancelMove(char)
    ActorLib.ensureHumanVariables(char)
    return ActorLib.setPoseLock(char, {
        mode = "sit_furniture",
        x = seatPlan.seatX,
        y = seatPlan.seatY,
        z = seatPlan.seatZ,
        dir = seatPlan.facingDir or seatPlan.facingStr,
        furnitureObj = seatPlan.obj,
        approachX = seatPlan.approachX,
        approachY = seatPlan.approachY,
        approachZ = seatPlan.approachZ,
        lockPosition = true,
        lockFacing = true,
        forceNonSolid = true,
        forceNonCollidable = true,
        ignoreMovement = true,
        clearMoveVars = true,
        hideWeapon = false,
    }) ~= nil
end

function ActorLib.enterGroundSit(char, x, y, z, dir)
    if not char then return false end
    ActorLib.cancelMove(char)
    ActorLib.ensureHumanVariables(char)
    local isoDir = ActorLib.stringToDir(dir) or (char.getDir and char:getDir()) or IsoDirections.S
    return ActorLib.setPoseLock(char, {
        mode = "sit_ground",
        x = x or char:getX(),
        y = y or char:getY(),
        z = z or char:getZ(),
        dir = isoDir,
        lockPosition = true,
        lockFacing = true,
        forceNonSolid = true,
        forceNonCollidable = true,
        ignoreMovement = true,
        clearMoveVars = true,
        hideWeapon = false,
    }) ~= nil
end

function ActorLib.enterRestAction(char, restAction, x, y, z, dir, hideWeapon)
    if not char or not restAction or restAction == "" then return false end
    ActorLib.cancelMove(char)
    ActorLib.ensureHumanVariables(char)
    local isoDir = ActorLib.stringToDir(dir) or (char.getDir and char:getDir()) or IsoDirections.S
    return ActorLib.setPoseLock(char, {
        mode = "rest_action",
        restAction = tostring(restAction),
        x = x or char:getX(),
        y = y or char:getY(),
        z = z or char:getZ(),
        dir = isoDir,
        lockPosition = true,
        lockFacing = true,
        forceNonSolid = true,
        forceNonCollidable = true,
        ignoreMovement = true,
        clearMoveVars = true,
        hideWeapon = hideWeapon ~= false,
    }) ~= nil
end

-- ============================================================================
-- 7. Player-Like Tall Wall & Low Fence Validation (B42 Match)
-- ============================================================================

local function hasSlopedRoofWithoutEave(sq)
    if not sq then return false end
    local ok, res = pcall(function()
        return sq.HasSlopedRoof and sq:HasSlopedRoof() and not (sq.HasEave and sq:HasEave())
    end)
    return ok and res
end

function ActorLib.getDoorBetween(sq1, sq2)
    if not sq1 or not sq2 then return nil end
    local found = nil
    pcall(function()
        if sq1.getDoorTo then
            local d = sq1:getDoorTo(sq2)
            if d and ((type(instanceof) == "function" and instanceof(d, "IsoDoor"))
                or (d.isDoor and d:isDoor())) then
                found = d
                return
            end
        end
        if sq2.getDoorTo then
            local d = sq2:getDoorTo(sq1)
            if d and ((type(instanceof) == "function" and instanceof(d, "IsoDoor"))
                or (d.isDoor and d:isDoor())) then
                found = d
                return
            end
        end
    end)
    return found
end

function ActorLib.getWindowBetween(sq1, sq2)
    if not sq1 or not sq2 then return nil, false end
    local winObj = nil
    local hasWin = false
    pcall(function()
        if sq1.getWindowTo then
            local w = sq1:getWindowTo(sq2)
            if w then winObj = w; hasWin = true; return end
        end
        if sq2.getWindowTo then
            local w = sq2:getWindowTo(sq1)
            if w then winObj = w; hasWin = true; return end
        end
        if sq1.getWindowThumpableTo then
            local w = sq1:getWindowThumpableTo(sq2)
            if w then winObj = w; hasWin = true; return end
        end
        if sq2.getWindowThumpableTo then
            local w = sq2:getWindowThumpableTo(sq1)
            if w then winObj = w; hasWin = true; return end
        end
        if sq1.getWindowFrameTo then
            local wf = sq1:getWindowFrameTo(sq2)
            if wf then winObj = wf; hasWin = true; return end
        end
        if sq2.getWindowFrameTo then
            local wf = sq2:getWindowFrameTo(sq1)
            if wf then winObj = wf; hasWin = true; return end
        end

        -- Paredes queimadas ou molduras vazias sem objeto IsoWindow: IsoWindowFrame / IsoObject com WindowN/WindowW
        local dx = (sq2:getX() or 0) - (sq1:getX() or 0)
        local dy = (sq2:getY() or 0) - (sq1:getY() or 0)
        if (math.abs(dx) + math.abs(dy)) == 1 then
            local isNS = (dx == 0)
            local edgeSq = isNS and ((dy > 0) and sq2 or sq1) or ((dx > 0) and sq2 or sq1)
            local objs = edgeSq and edgeSq.getObjects and edgeSq:getObjects() or nil
            if objs and objs.size then
                for i = 0, objs:size() - 1 do
                    local obj = objs:get(i)
                    if obj and not (type(instanceof) == "function" and instanceof(obj, "IsoDoor"))
                        and not (obj.isDoor and obj:isDoor()) then
                        local matched = false
                        if edgeSq.isWindowOrWindowFrame then
                            local okW, resW = pcall(edgeSq.isWindowOrWindowFrame, edgeSq, obj, isNS)
                            if okW and resW == true then matched = true end
                        end
                        if not matched and IsoFlagType then
                            local props = obj.getProperties and obj:getProperties() or nil
                            if props and props.has then
                                if isNS then
                                    matched = props:has(IsoFlagType.WindowN) or props:has(IsoFlagType.windowN)
                                else
                                    matched = props:has(IsoFlagType.WindowW) or props:has(IsoFlagType.windowW)
                                end
                            end
                        end
                        if matched then
                            winObj = obj
                            hasWin = true
                            return
                        end
                    end
                end
            end
        end

        if (sq1.isWindowTo and sq1:isWindowTo(sq2)) or (sq2.isWindowTo and sq2:isWindowTo(sq1)) then
            hasWin = true
        end
    end)
    return winObj, hasWin
end

function ActorLib.hasWindowBetween(sq1, sq2)
    local _, hasWin = ActorLib.getWindowBetween(sq1, sq2)
    return hasWin
end

function ActorLib.isLowFenceEdge(curSq, dir)
    if not curSq or not dir then return false end
    local dirName = ActorLib.dirToName(dir)
    if dirName ~= "N" and dirName ~= "S" and dirName ~= "W" and dirName ~= "E" then
        return false
    end
    local isoDir = ActorLib.stringToDir(dirName)
    local adjSq = curSq.getAdjacentSquare and curSq:getAdjacentSquare(isoDir) or nil
    if not adjSq then return false end

    -- Never confuse windows or doors with hoppable low fences
    if ActorLib.hasWindowBetween(curSq, adjSq) or ActorLib.getDoorBetween(curSq, adjSq) ~= nil then
        return false
    end

    local okHop = false
    if curSq.isHoppableTo then
        local ok, res = pcall(function() return curSq:isHoppableTo(adjSq) end)
        okHop = ok and res
    end
    if not okHop and IsoFlagType and curSq.has then
        local okH, hRes = pcall(function()
            if dirName == "N" then
                return curSq:has(IsoFlagType.HoppableN)
            elseif dirName == "W" then
                return curSq:has(IsoFlagType.HoppableW)
            elseif dirName == "S" then
                return adjSq:has(IsoFlagType.HoppableN)
            elseif dirName == "E" then
                return adjSq:has(IsoFlagType.HoppableW)
            end
            return false
        end)
        okHop = okH and hRes
    end
    if not okHop then return false end
    if adjSq:isSolid() or adjSq:isSolidTrans() then return false end
    return true, adjSq
end

-- Faithful Lua port of IsoPlayer.canClimbOverWall(IsoDirections) for cardinal walls
function ActorLib.canClimbOverWall(char, dir)
    if not char or not dir then return false, nil end
    local dirName = ActorLib.dirToName(dir)
    if dirName ~= "N" and dirName ~= "S" and dirName ~= "W" and dirName ~= "E" then
        return false, nil
    end

    local curSq = char.getCurrentSquare and char:getCurrentSquare() or nil
    if not curSq then return false, nil end

    local okRoof, roof = pcall(function()
        return curSq.haveRoof == true or (curSq.haveRoofFull and curSq:haveRoofFull())
    end)
    if okRoof and roof then return false, nil end

    local okBuilding, bldg = pcall(function() return curSq:getBuilding() end)
    if okBuilding and bldg ~= nil then return false, nil end

    local cell = getCell and getCell() or nil
    if not cell then return false, nil end

    local curUp = cell:getGridSquare(curSq:getX(), curSq:getY(), curSq:getZ() + 1)
    if hasSlopedRoofWithoutEave(curUp) then return false, nil end

    local isoDir = ActorLib.stringToDir(dirName)
    local adjSq = curSq.getAdjacentSquare and curSq:getAdjacentSquare(isoDir) or nil
    if not adjSq then return false, nil end
    local okAdjRoof, adjRoof = pcall(function()
        return adjSq.haveRoof == true or (adjSq.haveRoofFull and adjSq:haveRoofFull())
    end)
    if okAdjRoof and adjRoof then return false, nil end
    if adjSq:isSolid() or adjSq:isSolidTrans() then return false, nil end
    local okAdjB, adjBldg = pcall(function() return adjSq:getBuilding() end)
    if okAdjB and adjBldg ~= nil then return false, nil end

    local adjUp = cell:getGridSquare(adjSq:getX(), adjSq:getY(), adjSq:getZ() + 1)
    if hasSlopedRoofWithoutEave(adjUp) then return false, nil end

    local edgeSq = (dirName == "N" or dirName == "W") and curSq or adjSq
    local edgeUp = (dirName == "N" or dirName == "W") and curUp or adjUp
    local isNS = (dirName == "N" or dirName == "S")

    local function sqHasFlag(sq, flag)
        if not sq or not flag or not sq.has then return false end
        local ok, v = pcall(function() return sq:has(flag) end)
        return ok and v
    end
    local function sqHasObjType(sq, otype)
        if not sq or not otype or not sq.has then return false end
        local ok, v = pcall(function() return sq:has(otype) end)
        return ok and v
    end

    local canClimbGeometry = false
    if IsoFlagType then
        if sqHasFlag(edgeSq, IsoFlagType.CantClimb) then return false, nil end

        local tallHopFlag = isNS and IsoFlagType.TallHoppableN or IsoFlagType.TallHoppableW
        local collideFlag = isNS and IsoFlagType.collideN or IsoFlagType.collideW
        local hopFlag = isNS and IsoFlagType.HoppableN or IsoFlagType.HoppableW

        if tallHopFlag and sqHasFlag(edgeSq, tallHopFlag) and not sqHasFlag(edgeSq, hopFlag) then
            if not (edgeUp and sqHasFlag(edgeUp, collideFlag)) then
                canClimbGeometry = true
            end
        elseif IsoObjectType and sqHasObjType(edgeSq, IsoObjectType.wall)
            and sqHasFlag(edgeSq, collideFlag)
            and not sqHasFlag(edgeSq, hopFlag)
            and not (edgeUp and sqHasFlag(edgeUp, collideFlag)) then
            canClimbGeometry = true
        end
    end

    if not canClimbGeometry then
        return false, nil
    end

    -- Respect window climb helper when exposed by B42
    if IsoWindow and IsoWindow.canClimbThroughHelper then
        local okCan, canClimb = pcall(function()
            return IsoWindow.canClimbThroughHelper(char, curSq, adjSq, isNS)
        end)
        if okCan and not canClimb then
            return false, nil
        end
    end

    if curSq.isPlayerAbleToHopWallTo then
        local okAble, able = pcall(function() return curSq:isPlayerAbleToHopWallTo(isoDir, adjSq) end)
        if okAble and able == false then
            return false, nil
        end
    end

    return true, adjSq
end

return ActorLib
