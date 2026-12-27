--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcMovement.lua
    Descricao: Aparencia, postura ALifeHuman, fisica, portas (abrir/fechar), navegacao e seguimento.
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

function LivingWorldNPC._internal.safeCall(obj, methodName, ...)
    if obj and type(obj[methodName]) == "function" then
        return pcall(obj[methodName], obj, ...)
    end
    return false
end

function LivingWorldNPC._internal.safeSetVar(shell, name, val)
    if not shell then return end
    if type(shell.SetVariable) == "function" then
        pcall(shell.SetVariable, shell, name, tostring(val))
    end
    if type(shell.setVariable) == "function" then
        pcall(shell.setVariable, shell, name, tostring(val))
        if type(val) == "boolean" then
            pcall(shell.setVariable, shell, name, val)
        end
    end
end

function LivingWorldNPC.resetFallPhysics(char)
    if not char then return end
    pcall(function()
        if type(char.setFallTime) == "function" then char:setFallTime(0) end
        if type(char.setLastFallSpeed) == "function" then char:setLastFallSpeed(0) end
        if type(char.setbFalling) == "function" then char:setbFalling(false) end
    end)
end

function LivingWorldNPC.moveCharacterInstant(char, x, y, z)
    if not char then return false end
    local fx = tonumber(x) or 0
    local fy = tonumber(y) or 0
    local fz = math.floor(tonumber(z) or 0)

    LivingWorldNPC.resetFallPhysics(char)

    local moved = false
    if type(char.teleportTo) == "function" then
        local ok = pcall(char.teleportTo, char, fx, fy, fz)
        if ok then moved = true end
    end

    if not moved then
        pcall(function()
            if type(char.setX) == "function" then char:setX(fx) end
            if type(char.setY) == "function" then char:setY(fy) end
            if type(char.setZ) == "function" then char:setZ(fz) end
            if type(char.setLx) == "function" then char:setLx(fx) end
            if type(char.setLy) == "function" then char:setLy(fy) end
            if type(char.setLz) == "function" then char:setLz(fz) end
        end)
    end

    LivingWorldNPC.resetFallPhysics(char)
    return true
end

local function isCharAliveInCurrentCell(char)
    if not char then return false end
    local alive = false
    pcall(function()
        if type(char.isDead) == "function" and char:isDead() then
            alive = false
            return
        end
        local curCell = (type(getCell) == "function") and getCell() or nil
        if not curCell then
            alive = false
            return
        end
        if type(char.getCell) == "function" and char:getCell() ~= curCell then
            alive = false
            return
        end
        if type(char.getSquare) == "function" and not char:getSquare() then
            alive = false
            return
        end
        if type(curCell.getZombieList) == "function" then
            local zList = curCell:getZombieList()
            if zList and type(zList.contains) == "function" then
                alive = (zList:contains(char) == true)
                return
            end
        end
        alive = true
    end)
    return alive
end

function LivingWorldNPC.isLivingSurvivorShell(shell)
    if not shell then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(md) == "table" then
        if md.isLivingSurvivor == true or md.livingSurvivorId ~= nil then
            return true
        end
        local uid = tostring(md.ProjectALifeUID or "")
        if string.sub(uid, 1, 7) == "palife_" then
            return true
        end
    end
    return false
end

function LivingWorldNPC.isLivingSurvivorUid(uid)
    return type(uid) == "string" and string.sub(uid, 1, 7) == "palife_"
end

function LivingWorldNPC.findExistingCompanion(survivorId)
    if not survivorId then return nil end
    local cached = LivingWorldNPC.companions[survivorId]
    if cached then
        if isCharAliveInCurrentCell(cached) then
            return cached
        end
        LivingWorldNPC.companions[survivorId] = nil
    end

    if type(getCell) == "function" and getCell() then
        local zList = getCell():getZombieList()
        if zList then
            for i = 0, zList:size() - 1 do
                local z = zList:get(i)
                if z and type(z.getModData) == "function" then
                    local md = z:getModData()
                    if md and md.livingSurvivorId == survivorId and not z:isDead() then
                        LivingWorldNPC.companions[survivorId] = z
                        return z
                    end
                end
            end
        end
    end
    LivingWorldNPC.companions[survivorId] = nil
    return nil
end

function LivingWorldNPC.isStandableSquare(sq)
    if not sq then return false end
    local okFloor = false
    local free = false
    pcall(function()
        okFloor = (type(sq.TreatAsSolidFloor) == "function" and sq:TreatAsSolidFloor() == true)
        if type(sq.isFree) == "function" then
            free = (sq:isFree(false) == true)
        else
            local blocked = (type(sq.isSolid) == "function" and sq:isSolid() == true)
                or (type(sq.isSolidTrans) == "function" and sq:isSolidTrans() == true)
            free = not blocked
        end
    end)
    return okFloor and free
end

function LivingWorldNPC.findSafeSquareNear(baseX, baseY, baseZ)
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local bx = math.floor(tonumber(baseX) or 0)
    local by = math.floor(tonumber(baseY) or 0)
    local bz = math.floor(tonumber(baseZ) or 0)
    local probe = cell:getGridSquare(bx, by, bz)

    for r = 0, 12 do
        for dx = -r, r do
            for dy = -r, r do
                if r == 0 or math.abs(dx) == r or math.abs(dy) == r then
                    local sq = cell:getGridSquare(bx + dx, by + dy, bz)
                    if sq and LivingWorldNPC.isStandableSquare(sq) then
                        return sq
                    end
                end
            end
        end
    end
    return probe
end

function LivingWorldNPC.findStandableNearCharacter(targetChar, offsetIndex)
    if not targetChar then return nil end
    local pX = math.floor(targetChar:getX() or 0)
    local pY = math.floor(targetChar:getY() or 0)
    local pZ = math.floor(targetChar:getZ() or 0)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil end

    local candidates = {
        { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 },
        { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 },
        { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }
    }
    local startIdx = ((tonumber(offsetIndex) or 1) - 1) % #candidates + 1
    local pSq = type(targetChar.getSquare) == "function" and targetChar:getSquare() or nil
    for i = 0, #candidates - 1 do
        local off = candidates[(startIdx + i - 1) % #candidates + 1]
        local sq = cell:getGridSquare(pX + off[1], pY + off[2], pZ)
        if sq and LivingWorldNPC.isStandableSquare(sq) then
            local blocked = false
            if pSq and type(pSq.isBlockedTo) == "function" then
                pcall(function() blocked = (pSq:isBlockedTo(sq) == true) end)
            end
            if not blocked then
                return sq
            end
        end
    end
    return pSq
end


-- =========================================================================
-- APARENCIA HUMANA LIMPA & POSTURA HUMANA (ALifeHuman)
-- =========================================================================

local function resolveItemBodyLocation(item)
    if not item then return nil end
    if type(item.getBodyLocation) == "function" then
        local ok, loc = pcall(item.getBodyLocation, item)
        if ok and loc ~= nil and loc ~= "" then return loc end
    end
    if type(item.canBeEquipped) == "function" then
        local ok, loc = pcall(item.canBeEquipped, item)
        if ok and loc ~= nil and loc ~= "" then return loc end
    end
    return nil
end

function LivingWorldNPC.applyCharacterAppearance(shell, survivorId)
    if not shell or shell:isDead() then return false end
    local npc = LivingRoster.getNpcById(survivorId)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local isFem = (npc and npc.isFemale == true) or (s and s.isFemale == true) or false
    local displayName = (npc and npc.fullname) or (s and s.fullname) or "Sobrevivente"

    local hash = 0
    local idStr = tostring(survivorId or displayName)
    for i = 1, string.len(idStr) do
        hash = (hash * 31 + string.byte(idStr, i)) % 997
    end

    local skinIdx = (hash % 3) + 1
    local skinTex = (isFem and "FemaleBody0" or "MaleBody0") .. tostring(skinIdx)
    local femHairs = { "Long", "Bob", "Ponytail", "Demi" }
    local maleHairs = { "Short", "OverEye", "Fabian", "CrewCut" }
    local hairList = isFem and femHairs or maleHairs
    local hairModel = hairList[(hash % #hairList) + 1]
    local hairColors = {
        { 0.14, 0.10, 0.07 },
        { 0.28, 0.18, 0.11 },
        { 0.45, 0.32, 0.18 },
        { 0.09, 0.09, 0.11 }
    }
    local hairCol = hairColors[(hash % #hairColors) + 1]
    local shirtTints = {
        { 0.28, 0.42, 0.56 },
        { 0.30, 0.44, 0.32 },
        { 0.52, 0.28, 0.26 },
        { 0.42, 0.38, 0.52 }
    }
    local shirtTint = shirtTints[((hash + 1) % #shirtTints) + 1]

    local outfit = {
        { items = { "Base.Shirt_Denim", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = shirtTint },
        { items = { "Base.Trousers_Denim" }, tint = { 0.20, 0.26, 0.36 } },
        { items = { "Base.Shoes_BlackBoots", "Base.Shoes_TrainerTINT" }, tint = { 0.16, 0.16, 0.18 } },
        { items = { "Base.Bag_Schoolbag", "Base.Bag_SurvivorBag" }, tint = { 0.28, 0.28, 0.30 } }
    }

    pcall(function()
        if type(shell.setFemaleEtc) == "function" then
            shell:setFemaleEtc(isFem)
        elseif type(shell.setFemale) == "function" then
            shell:setFemale(isFem)
        end
        if type(shell.SetName) == "function" then shell:SetName(displayName) end
        if type(shell.setZombieRotStage) == "function" then shell:setZombieRotStage(0) end
        if type(shell.setDressInRandomOutfit) == "function" then shell:setDressInRandomOutfit(false) end
        if type(shell.setPersistentOutfitID) == "function" then shell:setPersistentOutfitID(0, true) end
        if type(shell.setSkeleton) == "function" then shell:setSkeleton(false) end

        local visual = (type(shell.getHumanVisual) == "function" and shell:getHumanVisual())
            or (type(shell.getVisual) == "function" and shell:getVisual())
        if visual then
            if type(visual.clear) == "function" then visual:clear() end
            if type(visual.setZombieRotStage) == "function" then visual:setZombieRotStage(0) end
            if type(visual.setSkinTextureIndex) == "function" then visual:setSkinTextureIndex(skinIdx) end
            if type(visual.setSkinTextureName) == "function" then visual:setSkinTextureName(skinTex) end
            if type(visual.removeBlood) == "function" then visual:removeBlood() end
            if type(visual.removeDirt) == "function" then visual:removeDirt() end
            if type(visual.setHairModel) == "function" then visual:setHairModel(hairModel) end
            if type(visual.setBeardModel) == "function" then visual:setBeardModel("") end
            if ImmutableColor then
                local col = ImmutableColor.new(hairCol[1], hairCol[2], hairCol[3], 1)
                if type(visual.setHairColor) == "function" then visual:setHairColor(col) end
                if type(visual.setNaturalHairColor) == "function" then visual:setNaturalHairColor(col) end
            end
        end

        local itemVisuals = type(shell.getItemVisuals) == "function" and shell:getItemVisuals() or nil
        local wornItems = type(shell.getWornItems) == "function" and shell:getWornItems() or nil
        if itemVisuals and type(itemVisuals.clear) == "function" then itemVisuals:clear() end
        if type(shell.clearWornItems) == "function" then
            pcall(shell.clearWornItems, shell)
        elseif wornItems and type(wornItems.clear) == "function" then
            pcall(wornItems.clear, wornItems)
        end

        if type(shell.onWornItemsChanged) == "function" then pcall(shell.onWornItemsChanged, shell) end
        if type(shell.resetModelNextFrame) == "function" then shell:resetModelNextFrame() end
    end)

    if LivingWorldNPC.syncWornClothesFromInventory then
        LivingWorldNPC.syncWornClothesFromInventory(shell, false)
    end
    LivingWorldNPC.applyImmortalShield(shell, true)
    return true
end

function LivingWorldNPC.isTraversingFenceOrWindow(shell)
    if not shell or shell:isDead() then return false end
    local climbing = false
    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if md and type(md.livingWallClimb) == "table" then
            climbing = true
            return
        end
        if type(shell.getActionStateName) == "function" then
            local stName = string.lower(tostring(shell:getActionStateName() or ""))
            if string.find(stName, "climbfence", 1, true)
                or string.find(stName, "climbwindow", 1, true)
                or string.find(stName, "climbwall", 1, true) then
                climbing = true
                return
            end
        end
        if type(shell.getCurrentState) == "function" then
            local curSt = shell:getCurrentState()
            if (ClimbOverFenceState ~= nil and curSt == ClimbOverFenceState.instance())
                or (ClimbThroughWindowState ~= nil and curSt == ClimbThroughWindowState.instance())
                or (ClimbOverWallState ~= nil and curSt == ClimbOverWallState.instance()) then
                climbing = true
            end
        end
    end)
    return climbing
end

function LivingWorldNPC.isOnStairs(shell)
    if not shell or shell:isDead() then return false end
    local onStairs = false
    pcall(function()
        local z = tonumber(shell:getZ()) or 0
        if math.abs(z - math.floor(z + 0.5)) > 0.04 then
            onStairs = true
            return
        end
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        if sq and type(sq.HasStairs) == "function" and sq:HasStairs() == true then
            onStairs = true
        end
    end)
    return onStairs
end

local pendingCloseDoors = setmetatable({}, { __mode = "k" })

local function recordDoorForClose(shell, door, sq, adj)
    if not shell or not door or not sq or not adj then return end
    local list = pendingCloseDoors[shell]
    if not list then
        list = {}
        pendingCloseDoors[shell] = list
    end
    for _, entry in ipairs(list) do
        if entry.door == door then
            return
        end
    end
    table.insert(list, {
        door = door,
        x = (sq:getX() + adj:getX()) * 0.5 + 0.5,
        y = (sq:getY() + adj:getY()) * 0.5 + 0.5,
        z = sq:getZ(),
        openTicks = 0
    })
end

function LivingWorldNPC.updatePendingCloseDoors(shell, player)
    if not shell then return end
    local list = pendingCloseDoors[shell]
    if not list or #list == 0 then return end
    if shell:isDead() then
        pendingCloseDoors[shell] = nil
        return
    end

    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local pX = player and player:getX() or nil
    local pY = player and player:getY() or nil
    local pZ = player and player:getZ() or nil

    for i = #list, 1, -1 do
        local entry = list[i]
        local remove = false
        entry.openTicks = (entry.openTicks or 0) + 1

        pcall(function()
            local door = entry.door
            if not door then
                remove = true
                return
            end
            if type(door.isDestroyed) == "function" and door:isDestroyed() == true then
                remove = true
                return
            end
            if type(door.IsOpen) ~= "function" or not door:IsOpen() then
                remove = true
                return
            end
            if entry.openTicks > 600 then
                remove = true
                return
            end

            local npcDist = math.sqrt((cX - entry.x)^2 + (cY - entry.y)^2)
            local npcDz = math.abs((cZ or 0) - (entry.z or 0))
            if npcDist > 10.0 and npcDz < 0.8 then
                remove = true
                return
            end

            local playerClear = true
            if pX and pY then
                local pDist = math.sqrt((pX - entry.x)^2 + (pY - entry.y)^2)
                local pDz = math.abs((pZ or 0) - (entry.z or 0))
                if pDist < 1.25 and pDz < 0.8 then
                    playerClear = false
                end
            end

            local npcClear = (npcDist >= 1.35 or npcDz >= 0.8)
            if npcClear and playerClear then
                local barricaded = (type(door.isBarricaded) == "function" and door:isBarricaded() == true)
                if not barricaded then
                    if type(door.ToggleDoorSilent) == "function" then
                        door:ToggleDoorSilent()
                    elseif type(door.ToggleDoor) == "function" then
                        door:ToggleDoor(shell)
                    end
                end
                remove = true
            end
        end)

        if remove then
            table.remove(list, i)
        end
    end

    if #list == 0 then
        pendingCloseDoors[shell] = nil
    end
end

function LivingWorldNPC.tryOpenDoorAhead(shell, targetX, targetY, recordForClose)
    if not shell or shell:isDead() then return false end
    local opened = false
    pcall(function()
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then return end
        local dx = (tonumber(targetX) or shell:getX()) - shell:getX()
        local dy = (tonumber(targetY) or shell:getY()) - shell:getY()
        local dirs = math.abs(dx) > math.abs(dy)
            and (dx >= 0 and { IsoDirections.E, IsoDirections.N, IsoDirections.S } or { IsoDirections.W, IsoDirections.N, IsoDirections.S })
            or (dy >= 0 and { IsoDirections.S, IsoDirections.E, IsoDirections.W } or { IsoDirections.N, IsoDirections.E, IsoDirections.W })
        for _, d in ipairs(dirs) do
            local adj = sq:getAdjacentSquare(d)
            if adj then
                if type(sq.getDoorTo) == "function" then
                    local door = sq:getDoorTo(adj)
                    if door and type(door.IsOpen) == "function" and not door:IsOpen() then
                        local locked = (type(door.isLocked) == "function" and door:isLocked() == true)
                            or (type(door.isBarricaded) == "function" and door:isBarricaded() == true)
                        if not locked then
                            local didOpen = false
                            if type(door.ToggleDoorSilent) == "function" then
                                door:ToggleDoorSilent()
                                didOpen = true
                            elseif type(door.ToggleDoor) == "function" then
                                door:ToggleDoor(shell)
                                didOpen = true
                            end
                            if didOpen then
                                opened = true
                                if recordForClose then
                                    recordDoorForClose(shell, door, sq, adj)
                                end
                            end
                        end
                    end
                end
                if type(sq.getWindowTo) == "function" then
                    local win = sq:getWindowTo(adj)
                    if win and type(win.IsOpen) == "function" and not win:IsOpen() then
                        local locked = (type(win.isLocked) == "function" and win:isLocked() == true)
                            or (type(win.isBarricaded) == "function" and win:isBarricaded() == true)
                        if not locked and type(win.ToggleWindow) == "function" then
                            pcall(win.ToggleWindow, win, shell)
                            if win:IsOpen() then
                                opened = true
                            end
                        end
                    end
                end
            end
        end
    end)
    return opened
end

function LivingWorldNPC.maintainHumanPosture(shell, isMoving, isRunning)
    if not shell or shell:isDead() then return end
    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
            safeCall(shell, "setRunning", false)
            safeCall(shell, "setSprinting", false)
            safeSetVar(shell, "ClimbFenceOutcome", "success")
            safeSetVar(shell, "ClimbWindowOutcome", "success")
            safeSetVar(shell, "ClimbFenceFlopped", false)
            safeSetVar(shell, "ClimbWindowFlopped", false)
            safeSetVar(shell, "ALifeActor", true)
            return
        end

        local pace = isRunning and "run" or "walk"
        local sneaking = (md and md.isCrouching == true) or false
        local visuallyResting = (md and md.livingVisuallyResting == true) and (not isMoving)
        safeSetVar(shell, "ALifeSneak", sneaking)
        safeSetVar(shell, "bSneaking", sneaking)
        safeCall(shell, "setSneaking", sneaking)

        safeSetVar(shell, "ALifeActor", true)
        safeSetVar(shell, "ALifePace", pace)
        safeSetVar(shell, "ALifeWalkSpeed", "1.04")
        safeSetVar(shell, "ALifeRunSpeed", "1.02")
        safeSetVar(shell, "ALifeSprintSpeed", "1.02")
        safeSetVar(shell, "bPathfind", isMoving == true)
        safeSetVar(shell, "bMoving", isMoving == true)
        safeSetVar(shell, "BumpDone", true)
        safeSetVar(shell, "BumpAnimFinished", true)
        safeSetVar(shell, "BumpFall", false)
        safeSetVar(shell, "bCrawler", false)
        safeSetVar(shell, "bCrawling", false)
        if not visuallyResting then
            safeSetVar(shell, "bOnFloor", false)
        end
        safeSetVar(shell, "Attack", false)
        safeSetVar(shell, "AttackStarted", false)

        if ProjectALife and ProjectALife.AIFence then
            ProjectALife.AIFence.owned[shell] = true
            ProjectALife.AIFence.fenced[shell] = true
            ProjectALife.AIFence.rejected[shell] = nil
        end

        local desc = type(shell.getDescriptor) == "function" and shell:getDescriptor() or nil
        if desc and type(desc.setVoicePrefix) == "function" then
            desc:setVoicePrefix("ALifeSilentBank")
        end
        local emitter = type(shell.getEmitter) == "function" and shell:getEmitter() or nil
        if emitter and type(emitter.stopSoundByName) == "function" then
            emitter:stopSoundByName("ZombieVoice")
            emitter:stopSoundByName("ZombieSurprisedPlayer")
        end

        safeCall(shell, "setWalkType", "ALifeHuman")
        safeCall(shell, "setZombieWalkType", "ALifeHuman")
        safeCall(shell, "setSpeedMod", 1.02)
        safeCall(shell, "setUseless", true)
        safeCall(shell, "setNoTeeth", true)
        safeCall(shell, "setCrawler", false)
        safeCall(shell, "setBecomeCrawler", false)
        safeCall(shell, "setCanWalk", true)
        safeCall(shell, "setFakeDead", false)
        safeCall(shell, "setForceFakeDead", false)
        safeCall(shell, "setReanimate", false)
        safeCall(shell, "setTarget", nil)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setCanShout", false)
        safeCall(shell, "setSilent", true)
        safeCall(shell, "setNoGroan", true)

        if type(md) == "table" then
            local checkCount = tonumber(md.appearanceCheckCount) or 0
            local needRedress = (checkCount < 4)
            local vis = (type(shell.getHumanVisual) == "function" and shell:getHumanVisual())
                or (type(shell.getVisual) == "function" and shell:getVisual())
            if vis then
                if type(vis.removeBlood) == "function" then vis:removeBlood() end
                if type(vis.removeDirt) == "function" then vis:removeDirt() end
                if type(vis.getSkinTexture) == "function" then
                    local curSkin = tostring(vis:getSkinTexture() or "")
                    if string.find(curSkin, "Zed") or curSkin == "" then
                        needRedress = true
                    end
                end
            end
            if needRedress and md.livingSurvivorId then
                md.appearanceCheckCount = checkCount + 1
                LivingWorldNPC.applyCharacterAppearance(shell, md.livingSurvivorId)
            end
        end

        local currState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        if currState then
            local stStr = tostring(currState)
            if string.find(stStr, "Lunge") or string.find(stStr, "TurnAlerted")
                or string.find(stStr, "Attack") or string.find(stStr, "EatBody")
                or string.find(stStr, "Stagger") or string.find(stStr, "FaceTarget") then
                if ZombieIdleState ~= nil then
                    safeCall(shell, "changeState", ZombieIdleState.instance())
                    safeCall(shell, "setTarget", nil)
                end
            end
        end
    end)
end

-- =========================================================================
-- MOVIMENTACAO (SEGUIR / PARAR)
-- =========================================================================

function LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, isRunning)
    if not shell or shell:isDead() then return false end
    if type(shell.getPathFindBehavior2) ~= "function" then return false end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then return true end

    local behavior = shell:getPathFindBehavior2()
    if not behavior then return false end

    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local floorZ = math.floor((tonumber(targetZ) or 0) + 0.5)
    local targetShift = 999
    if md and md.lastTargetX and md.lastTargetY and md.lastTargetZ == floorZ then
        targetShift = math.sqrt((targetX - md.lastTargetX)^2 + (targetY - md.lastTargetY)^2)
    end

    local ok = pcall(function()
        local curState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        local inPathState = (PathFindState ~= nil and curState == PathFindState.instance())
            or (WalkTowardState ~= nil and curState == WalkTowardState.instance())

        if targetShift > 2.5 or not inPathState then
            behavior:cancel()
            pcall(function() behavior:reset() end)
            safeCall(shell, "setPath2", nil)
            if md then
                md.lastTargetX = targetX
                md.lastTargetY = targetY
                md.lastTargetZ = floorZ
            end
            behavior:pathToLocationF(targetX, targetY, floorZ)
        end

        safeCall(shell, "setTarget", nil)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setUseless", true)
        LivingWorldNPC.maintainHumanPosture(shell, true, isRunning == true)

        if type(shell.setRunning) == "function" then
            shell:setRunning(isRunning == true)
        end
        if PathFindState ~= nil and not inPathState then
            shell:changeState(PathFindState.instance())
        end
    end)

    if ok and md then md.isMoving = true end
    return ok
end

function LivingWorldNPC.stopMove(shell)
    if not shell or shell:isDead() then return false end
    local ok = pcall(function()
        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            pcall(function() behavior:cancel() end)
            pcall(function() behavior:reset() end)
        end
        safeCall(shell, "setMoving", false)
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if md then
            md.lastTargetX = nil
            md.lastTargetY = nil
            md.lastTargetZ = nil
            md.stuckTicks = 0
            md.isMoving = false
        end
        LivingWorldNPC.maintainHumanPosture(shell, false, false)
        if ZombieIdleState ~= nil then
            safeCall(shell, "changeState", ZombieIdleState.instance())
        end
    end)
    return ok
end

local function isEdgeBlockedBetween(sq, adj)
    local blocked = false
    pcall(function()
        if type(sq.isBlockedTo) == "function" and sq:isBlockedTo(adj) == true then
            blocked = true
        end
    end)
    return blocked
end

local function isTallWallHoppableTo(sq, dir, adj, allowAbleCheck)
    if not sq or not dir or not adj then return false end
    -- Padrao estrito: so aceita objeto real de muro pulavel entre os quadrados.
    -- O caminho permissivo (isPlayerAbleToHopWallTo + bloqueio) so e usado com allowAbleCheck=true,
    -- ou seja, quando o PROPRIO jogador acabou de pular ali (paredes de construcao tambem bloqueiam
    -- e causavam pulos falsos).
    local hop = false
    pcall(function()
        if type(sq.getWallHoppableTo) == "function" and sq:getWallHoppableTo(adj) ~= nil then
            hop = true
            return
        end
        if allowAbleCheck == true
            and type(sq.isPlayerAbleToHopWallTo) == "function"
            and sq:isPlayerAbleToHopWallTo(dir, adj) == true
            and isEdgeBlockedBetween(sq, adj) then
            hop = true
        end
    end)
    return hop
end

local function oppositeIsoDir(dir)
    if not IsoDirections or not dir then return nil end
    if dir == IsoDirections.N then return IsoDirections.S end
    if dir == IsoDirections.S then return IsoDirections.N end
    if dir == IsoDirections.E then return IsoDirections.W end
    if dir == IsoDirections.W then return IsoDirections.E end
    return nil
end

-- Captura em tempo real (OnPlayerUpdate, 60 FPS) quando o jogador pula um muro alto ou cerca.
-- ClimbOverWallState nao era detectado antes (so climbfence/climbwindow), por isso muros altos falhavam.
function LivingWorldNPC.recordPlayerClimbOnUpdate(player)
    if not player or (type(player.isDead) == "function" and player:isDead()) then return end
    local isWall = false
    local isAnyClimb = false
    pcall(function()
        if ClimbOverWallState ~= nil and type(player.getCurrentState) == "function" and player:getCurrentState() == ClimbOverWallState.instance() then
            isWall = true
            isAnyClimb = true
            return
        end
        if type(player.getActionStateName) == "function" then
            local stName = string.lower(tostring(player:getActionStateName() or ""))
            if string.find(stName, "climbwall", 1, true) then
                isWall = true
                isAnyClimb = true
            elseif string.find(stName, "climbfence", 1, true) or string.find(stName, "climbwindow", 1, true) then
                isAnyClimb = true
            end
        end
    end)

    if isAnyClimb and not LivingWorldNPC._playerWasClimbing then
        local pDir = (type(player.getDir) == "function") and player:getDir() or nil
        local sq = (type(player.getCurrentSquare) == "function" and player:getCurrentSquare())
            or (type(player.getSquare) == "function" and player:getSquare())
        if pDir and sq then
            local entrySq = sq
            local destSq = (type(sq.getAdjacentSquare) == "function") and sq:getAdjacentSquare(pDir) or nil
            -- Caso o frame tenha capturado apos cruzar a borda, corrige entrySq usando o quadrado anterior
            if isWall and (not destSq or not isTallWallHoppableTo(entrySq, pDir, destSq)) then
                local backDir = oppositeIsoDir(pDir)
                local prevSq = (backDir and type(sq.getAdjacentSquare) == "function") and sq:getAdjacentSquare(backDir) or nil
                if prevSq and isTallWallHoppableTo(prevSq, pDir, sq) then
                    entrySq = prevSq
                    destSq = sq
                end
            end
            LivingWorldNPC._lastPlayerFenceClimb = {
                x = entrySq:getX() + 0.5,
                y = entrySq:getY() + 0.5,
                z = entrySq:getZ(),
                destX = destSq and (destSq:getX() + 0.5) or nil,
                destY = destSq and (destSq:getY() + 0.5) or nil,
                dir = pDir,
                isTallWall = isWall,
                ts = getNowMs()
            }
        end
    end
    LivingWorldNPC._playerWasClimbing = isAnyClimb
end

-- ClimbOverWallState faz cast direto para IsoPlayer no Java (causaria ClassCastException em IsoZombie).
-- Por isso executamos a escalada de muro alto em 60 FPS com as animacoes nativas do player
-- (Bob_ClimbFence_Start + Bob_ClimbFence_Success via AnimSets ALifeClimbWallStart / ALifeClimbWallVault).
function LivingWorldNPC.startNpcTallWallClimb(shell, dir, fromSq, toSq)
    if not shell or shell:isDead() or not dir or not fromSq or not toSq then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if not md then return false end
    if type(md.livingWallClimb) == "table" then return true end

    local sx, sy, sz = fromSq:getX() + 0.5, fromSq:getY() + 0.5, fromSq:getZ()
    local ex, ey, ez = toSq:getX() + 0.5, toSq:getY() + 0.5, toSq:getZ()

    pcall(function()
        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            pcall(function() behavior:cancel() end)
            pcall(function() behavior:reset() end)
        end
        if type(shell.setPath2) == "function" then shell:setPath2(nil) end
        if type(shell.setMoving) == "function" then shell:setMoving(false) end
        if type(shell.setRunning) == "function" then shell:setRunning(false) end
        if type(shell.setCollidable) == "function" then shell:setCollidable(false) end
        if type(shell.setBlockMovement) == "function" then shell:setBlockMovement(false) end
        if type(shell.setDir) == "function" then shell:setDir(dir) end
        if type(dir.ToVector) == "function" and type(shell.setForwardDirection) == "function" then
            local v = dir:ToVector()
            if v then shell:setForwardDirection(v) end
        end
        if ZombieIdleState ~= nil and type(shell.changeState) == "function" then
            shell:changeState(ZombieIdleState.instance())
        end
        if type(shell.playSound) == "function" then
            shell:playSound("ClimbOverFenceHighStart")
        end
    end)

    LivingWorldNPC.moveCharacterInstant(shell, sx, sy, sz)
    safeSetVar(shell, "ALifeActor", true)
    safeSetVar(shell, "bMoving", false)
    safeSetVar(shell, "bPathfind", false)
    safeSetVar(shell, "ALifeClimbWallStart", true)
    safeSetVar(shell, "ALifeClimbWallVault", false)

    md.livingWallClimb = {
        startX = sx,
        startY = sy,
        endX = ex,
        endY = ey,
        z = ez,
        dir = dir,
        startMs = getNowMs(),
        durationMs = 920,
        playedVaultSound = false
    }
    return true
end

function LivingWorldNPC.updateNpcTallWallClimb(shell)
    if not shell then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local wc = md and md.livingWallClimb or nil
    if type(wc) ~= "table" then return false end

    if shell:isDead() then
        md.livingWallClimb = nil
        safeSetVar(shell, "ALifeClimbWallStart", false)
        safeSetVar(shell, "ALifeClimbWallVault", false)
        return false
    end

    local elapsed = math.max(0, getNowMs() - (wc.startMs or 0))
    local dur = math.max(300, tonumber(wc.durationMs) or 920)
    local t = math.min(1.0, elapsed / dur)

    if t < 0.45 then
        -- Fase 1: subindo e puxando o corpo no muro alto
        local subT = t / 0.45
        local edgeX = wc.startX + (wc.endX - wc.startX) * (0.38 * subT)
        local edgeY = wc.startY + (wc.endY - wc.startY) * (0.38 * subT)
        LivingWorldNPC.moveCharacterInstant(shell, edgeX, edgeY, wc.z)
        safeSetVar(shell, "ALifeClimbWallStart", true)
        safeSetVar(shell, "ALifeClimbWallVault", false)
    elseif t < 1.0 then
        -- Fase 2: passando por cima do muro alto e descendo do outro lado
        if not wc.playedVaultSound then
            wc.playedVaultSound = true
            pcall(function()
                if type(shell.playSound) == "function" then
                    shell:playSound("ClimbOverFenceHighSuccess")
                end
            end)
        end
        local subT = (t - 0.45) / 0.55
        local curX = wc.startX + (wc.endX - wc.startX) * (0.38 + 0.62 * subT)
        local curY = wc.startY + (wc.endY - wc.startY) * (0.38 + 0.62 * subT)
        LivingWorldNPC.moveCharacterInstant(shell, curX, curY, wc.z)
        safeSetVar(shell, "ALifeClimbWallStart", false)
        safeSetVar(shell, "ALifeClimbWallVault", true)
    else
        -- Aterrissagem limpa do outro lado do muro alto
        md.livingWallClimb = nil
        md.lastTargetX = nil
        md.lastTargetY = nil
        md.lastTargetZ = nil
        LivingWorldNPC.moveCharacterInstant(shell, wc.endX, wc.endY, wc.z)
        safeSetVar(shell, "ALifeClimbWallStart", false)
        safeSetVar(shell, "ALifeClimbWallVault", false)
        pcall(function()
            if type(shell.setCollidable) == "function" then shell:setCollidable(true) end
            if type(shell.setBlockMovement) == "function" then shell:setBlockMovement(true) end
            if type(shell.playSound) == "function" then shell:playSound("LandHeavy") end
            if ZombieIdleState ~= nil and type(shell.changeState) == "function" then
                shell:changeState(ZombieIdleState.instance())
            end
        end)
        return false
    end

    pcall(function()
        if type(shell.setCollidable) == "function" then shell:setCollidable(false) end
        if type(shell.setBlockMovement) == "function" then shell:setBlockMovement(false) end
        if wc.dir and type(shell.setDir) == "function" then shell:setDir(wc.dir) end
        safeSetVar(shell, "ALifeActor", true)
        safeSetVar(shell, "bMoving", false)
        safeSetVar(shell, "bPathfind", false)
    end)
    return true
end

local function findHoppableFenceDirToward(sq, dx, dy)
    if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then
        return nil, nil, false
    end
    local candidates = {}
    if math.abs(dx) >= math.abs(dy) then
        table.insert(candidates, (dx >= 0) and IsoDirections.E or IsoDirections.W)
        if dy ~= 0 then table.insert(candidates, (dy >= 0) and IsoDirections.S or IsoDirections.N) end
    else
        table.insert(candidates, (dy >= 0) and IsoDirections.S or IsoDirections.N)
        if dx ~= 0 then table.insert(candidates, (dx >= 0) and IsoDirections.E or IsoDirections.W) end
    end
    for _, dir in ipairs(candidates) do
        local adj = sq:getAdjacentSquare(dir)
        if adj then
            local okLow, hopLow = pcall(function()
                return type(sq.isHoppableTo) == "function" and sq:isHoppableTo(adj) == true
                    and type(sq.getHoppableTo) == "function" and sq:getHoppableTo(adj) ~= nil
            end)
            if okLow and hopLow then
                return dir, adj, false
            end
            if isTallWallHoppableTo(sq, dir, adj) then
                return dir, adj, true
            end
        end
    end
    return nil, nil, false
end

local function tryHopFenceTowardPlayer(shell, pX, pY, pZ)
    if not shell or shell:isDead() then return false end
    local cX, cY, cZ = shell:getX(), shell:getY(), math.floor((shell:getZ() or 0) + 0.5)
    local fpZ = math.floor((pZ or 0) + 0.5)
    if cZ ~= fpZ then return false end

    local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
        or (type(shell.getSquare) == "function" and shell:getSquare())
    if not sq then return false end

    -- 1. Prioriza o ponto exato do muro/cerca que o jogador acabou de pular (ate 30s)
    local climb = LivingWorldNPC._lastPlayerFenceClimb
    if climb and climb.dir and climb.z == cZ and (getNowMs() - (climb.ts or 0)) <= 30000 then
        local dc = math.sqrt((cX - climb.x)^2 + (cY - climb.y)^2)
        if dc <= 1.15 then
            local cell = (type(getCell) == "function") and getCell() or nil
            local entrySq = cell and cell:getGridSquare(math.floor(climb.x), math.floor(climb.y), cZ) or sq
            local adj = (entrySq and type(entrySq.getAdjacentSquare) == "function") and entrySq:getAdjacentSquare(climb.dir) or nil
            if entrySq and adj then
                if isTallWallHoppableTo(entrySq, climb.dir, adj, climb.isTallWall == true)
                    or (climb.isTallWall and isEdgeBlockedBetween(entrySq, adj)) then
                    return LivingWorldNPC.startNpcTallWallClimb(shell, climb.dir, entrySq, adj)
                end
                local okLow, canLow = pcall(function()
                    return type(entrySq.isHoppableTo) == "function" and entrySq:isHoppableTo(adj) == true
                        and ((type(entrySq.getHoppableTo) == "function" and entrySq:getHoppableTo(adj) ~= nil)
                            or isEdgeBlockedBetween(entrySq, adj))
                end)
                if okLow and canLow and type(shell.climbOverFence) == "function" then
                    pcall(function()
                        if type(shell.setDir) == "function" then shell:setDir(climb.dir) end
                        shell:climbOverFence(climb.dir)
                    end)
                    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
                        return true
                    end
                end
            end
        end
    end

    -- 2. Se o NPC estiver encostado em cerca baixa OU muro alto pulavel na direcao do jogador
    local hopDir, hopAdj, isTall = findHoppableFenceDirToward(sq, pX - cX, pY - cY)
    if hopDir and hopAdj then
        if isTall then
            return LivingWorldNPC.startNpcTallWallClimb(shell, hopDir, sq, hopAdj)
        elseif type(shell.climbOverFence) == "function" then
            pcall(function()
                if type(shell.setDir) == "function" then shell:setDir(hopDir) end
                shell:climbOverFence(hopDir)
            end)
            if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
                return true
            end
        end
    end

    return false
end

function LivingWorldNPC.stepFollowTowardPlayer(shell, p, followDist, isRunning, offsetIdx)
    if not shell or shell:isDead() or not p then return end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
        LivingWorldNPC.maintainHumanPosture(shell, true, false)
        return
    end

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local dx = pX - cX
    local dy = pY - cY
    local dist = math.sqrt(dx * dx + dy * dy)
    local dZ = math.abs((pZ or 0) - (cZ or 0))
    local md = type(shell.getModData) == "function" and shell:getModData() or nil

    if dist > 75.0 then
        local nearSq = LivingWorldNPC.findStandableNearCharacter(p, offsetIdx or 1)
        if nearSq then
            LivingWorldNPC.moveCharacterInstant(shell, nearSq:getX() + 0.5, nearSq:getY() + 0.5, nearSq:getZ())
        end
        return
    end

    LivingWorldNPC.updatePendingCloseDoors(shell, p)

    if dist > followDist or dZ >= 0.8 then
        if tryHopFenceTowardPlayer(shell, pX, pY, pZ) then
            LivingWorldNPC.maintainHumanPosture(shell, true, false)
            return
        end
        -- Se o jogador acabou de pular um muro/cerca, primeiro anda ate a entrada do muro
        -- em vez de tentar dar a volta inteira por tras dele.
        local targetX, targetY, targetZ = pX, pY, pZ
        local climb = LivingWorldNPC._lastPlayerFenceClimb
        if climb and climb.z == math.floor((cZ or 0) + 0.5) and (getNowMs() - (climb.ts or 0)) <= 30000 then
            local dNpcToClimb = math.sqrt((cX - climb.x)^2 + (cY - climb.y)^2)
            local dPlayerFromClimb = math.sqrt((pX - climb.x)^2 + (pY - climb.y)^2)
            -- So guia o NPC ate a entrada do muro se o NPC ainda estiver do lado da entrada
            -- (mais perto de climb.x/y do que de destX/destY)
            local onEntrySide = true
            if climb.destX and climb.destY then
                local dNpcToDest = math.sqrt((cX - climb.destX)^2 + (cY - climb.destY)^2)
                if dNpcToDest < (dNpcToClimb - 0.15) then
                    onEntrySide = false
                end
            end
            if onEntrySide and dNpcToClimb > 0.75 and dPlayerFromClimb <= 25.0 then
                targetX, targetY, targetZ = climb.x, climb.y, climb.z
            end
        end
        LivingWorldNPC.tryOpenDoorAhead(shell, targetX, targetY, true)
        LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, isRunning)

        local onStairs = LivingWorldNPC.isOnStairs(shell)
        if not onStairs and dZ < 0.5 and type(shell.faceThisObject) == "function" then
            pcall(shell.faceThisObject, shell, p)
        end

        if md then
            local moved = 999
            if md.lastFollowX and md.lastFollowY then
                local dzMoved = math.abs((cZ or 0) - (md.lastFollowZ or cZ or 0)) * 2.5
                moved = math.sqrt((cX - md.lastFollowX)^2 + (cY - md.lastFollowY)^2) + dzMoved
            end
            md.lastFollowX = cX
            md.lastFollowY = cY
            md.lastFollowZ = cZ

            md.stuckTicks = (moved < 0.025) and ((md.stuckTicks or 0) + 1) or 0
            -- Evita teleportar o NPC prematuramente em escadas (so destrava se realmente travar por muito tempo
            -- fora da escada e em um quadrado com chao solido para nao cair pelo vao).
            if (not onStairs) and dZ >= 0.8 and (md.stuckTicks or 0) >= 80 then
                local nearSq = LivingWorldNPC.findStandableNearCharacter(p, offsetIdx or 1)
                local hasSolidFloor = false
                if nearSq then
                    pcall(function()
                        hasSolidFloor = (type(nearSq.isSolidFloor) == "function" and nearSq:isSolidFloor())
                            or (type(nearSq.TreatAsSolidFloor) == "function" and nearSq:TreatAsSolidFloor())
                    end)
                end
                if nearSq and hasSolidFloor then
                    LivingWorldNPC.moveCharacterInstant(shell, nearSq:getX() + 0.5, nearSq:getY() + 0.5, nearSq:getZ())
                end
                md.stuckTicks = 0
            end
        end
    else
        LivingWorldNPC.stopMove(shell)
        if md then md.stuckTicks = 0 end
        if type(shell.faceThisObject) == "function" then pcall(shell.faceThisObject, shell, p) end
    end
end

-- =========================================================================
-- VEICULOS: ENTRAR, ACOMPANHAR E SAIR DO CARRO JUNTO COM O JOGADOR
-- =========================================================================

local function isSeatTakenByAnotherNpc(vehicle, seatIdx, selfSurvivorId)
    for otherId, st in pairs(LivingWorldNPC.aiState or {}) do
        if otherId ~= selfSurvivorId and st and st.inVehicle == vehicle and st.vehicleSeat == seatIdx then
            return true
        end
    end
    return false
end

local function findFreePassengerSeat(vehicle, survivorId)
    if not vehicle or type(vehicle.getMaxPassengers) ~= "function" then return nil end
    local maxP = tonumber(vehicle:getMaxPassengers()) or 0
    for seatIdx = 1, maxP - 1 do
        local occupied = false
        pcall(function()
            if type(vehicle.isSeatOccupied) == "function" and vehicle:isSeatOccupied(seatIdx) == true then
                occupied = true
            end
        end)
        if not occupied and not isSeatTakenByAnotherNpc(vehicle, seatIdx, survivorId) then
            return seatIdx
        end
    end
    return nil
end

local function getVehicleSeatWorldPos(vehicle, seatIdx, posName)
    if not vehicle or not seatIdx then return nil, nil, nil end
    local wx, wy, wz = nil, nil, nil
    pcall(function()
        if type(vehicle.getPassengerPosition) == "function" and type(vehicle.getPassengerPositionWorldPos) == "function" then
            local pos = vehicle:getPassengerPosition(seatIdx, posName or "inside")
            if pos and Vector3f and type(Vector3f.new) == "function" then
                local out = Vector3f.new()
                local res = vehicle:getPassengerPositionWorldPos(pos, out)
                if res then
                    wx, wy, wz = res:x(), res:y(), res:z()
                end
            end
        end
    end)
    if not wx then
        pcall(function()
            wx = vehicle:getX()
            wy = vehicle:getY()
            wz = vehicle:getZ()
        end)
    end
    return wx, wy, wz
end

function LivingWorldNPC.syncNpcVehiclePos(char, survivorId)
    if not char or char:isDead() or not survivorId then return false end
    local st = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if not st or not st.inVehicle or not st.vehicleSeat then return false end
    local vehicle = st.inVehicle

    local usedNativePos = false
    pcall(function()
        if type(vehicle.setCharacterPosition) == "function" then
            vehicle:setCharacterPosition(char, st.vehicleSeat, "inside")
            usedNativePos = true
        end
    end)
    if not usedNativePos then
        local wx, wy, wz = getVehicleSeatWorldPos(vehicle, st.vehicleSeat, "inside")
        if wx and wy then
            LivingWorldNPC.moveCharacterInstant(char, wx, wy, wz or 0)
        end
    end

    pcall(function()
        if type(char.setCollidable) == "function" then char:setCollidable(false) end
        if type(char.setBlockMovement) == "function" then char:setBlockMovement(false) end
        if type(char.setMoving) == "function" then char:setMoving(false) end
        if type(char.setRunning) == "function" then char:setRunning(false) end
        if type(char.setPath2) == "function" then char:setPath2(nil) end
        if (not usedNativePos) and type(vehicle.getDir) == "function" then
            local vDir = vehicle:getDir()
            if vDir and type(char.setDir) == "function" then
                char:setDir(vDir)
            end
        end
        safeSetVar(char, "ALifeActor", true)
        safeSetVar(char, "ALifeDrivingSeated", true)
        safeSetVar(char, "ALifeSitFurniture", false)
        safeSetVar(char, "ALifeSitGround", false)
        safeSetVar(char, "bMoving", false)
        safeSetVar(char, "bPathfind", false)
        safeSetVar(char, "bOnFloor", false)
    end)
    return true
end

function LivingWorldNPC.exitNpcFromVehicle(char, survivorId, fallbackPlayer, offsetIdx)
    local st = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if not st or not st.inVehicle then return false end
    local vehicle = st.inVehicle
    local seatIdx = st.vehicleSeat
    local engineEntered = st.vehicleEngineEntered
    st.inVehicle = nil
    st.vehicleSeat = nil
    st.vehicleEngineEntered = nil

    if not char or char:isDead() then return true end
    local exitedNative = false
    if engineEntered then
        pcall(function()
            if type(vehicle.exit) == "function" and type(vehicle.getCharacter) == "function" and vehicle:getCharacter(seatIdx) == char then
                vehicle:exit(char)
                exitedNative = true
            end
        end)
    end
    if not exitedNative then
        local ox, oy, oz = getVehicleSeatWorldPos(vehicle, seatIdx, "outside")
        if ox and oy then
            LivingWorldNPC.moveCharacterInstant(char, ox, oy, oz or 0)
        elseif fallbackPlayer then
            local sq = LivingWorldNPC.findStandableNearCharacter(fallbackPlayer, offsetIdx or 1)
            if sq then
                LivingWorldNPC.moveCharacterInstant(char, sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ())
            end
        end
    end

    pcall(function()
        safeSetVar(char, "ALifeDrivingSeated", false)
        if type(char.setCollidable) == "function" then char:setCollidable(true) end
        if type(char.setBlockMovement) == "function" then char:setBlockMovement(true) end
        if ZombieIdleState ~= nil and type(char.changeState) == "function" then
            char:changeState(ZombieIdleState.instance())
        end
    end)
    return true
end

function LivingWorldNPC.stepNpcVehicleFollow(char, survivorId, player, order, offsetIdx)
    if not char or char:isDead() or not survivorId or not player then return false end
    local st = LivingWorldNPC.getAiState(survivorId)
    local pVehicle = (type(player.getVehicle) == "function") and player:getVehicle() or nil

    if pVehicle and order == "Seguindo" then
        if st.inVehicle ~= pVehicle then
            if st.inVehicle then
                LivingWorldNPC.exitNpcFromVehicle(char, survivorId, player, offsetIdx)
            end
            local seatIdx = findFreePassengerSeat(pVehicle, survivorId)
            if not seatIdx then
                return false
            end
            local dVeh = math.sqrt((char:getX() - pVehicle:getX())^2 + (char:getY() - pVehicle:getY())^2)
            local dzVeh = math.abs((char:getZ() or 0) - (pVehicle:getZ() or 0))
            if dVeh > 5.5 or dzVeh >= 0.8 then
                LivingWorldNPC.tryOpenDoorAhead(char, pVehicle:getX(), pVehicle:getY(), true)
                LivingWorldNPC.issueMove(char, pVehicle:getX(), pVehicle:getY(), pVehicle:getZ(), true)
                return true
            end
            stopNpcRestVisual(char)
            local engineEntered = false
            pcall(function()
                if type(pVehicle.enter) == "function" then
                    pVehicle:enter(seatIdx, char)
                    if type(pVehicle.getCharacter) == "function" and pVehicle:getCharacter(seatIdx) == char then
                        engineEntered = true
                    end
                end
            end)
            st.inVehicle = pVehicle
            st.vehicleSeat = seatIdx
            st.vehicleEngineEntered = engineEntered
            local md = type(char.getModData) == "function" and char:getModData() or nil
            if md then md.livingVisuallyResting = false end
        end
        return LivingWorldNPC.syncNpcVehiclePos(char, survivorId)
    elseif st.inVehicle then
        LivingWorldNPC.exitNpcFromVehicle(char, survivorId, player, offsetIdx)
    end
    return false
end

function LivingWorldNPC.setFollowOrder(survivorId, shouldFollow)
    if not survivorId then return false end
    local normalized = shouldFollow and "Seguindo" or "Aguardando"
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.order = normalized
        LivingSurvivorData.syncToSave(s)
    end

    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if char and not char:isDead() then
        local md = type(char.getModData) == "function" and char:getModData() or nil
        if normalized == "Seguindo" then
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
            if p then
                if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, p) end
                LivingWorldNPC.issueMove(char, p:getX(), p:getY(), p:getZ(), false)
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Seguindo voce.")
        else
            LivingWorldNPC.stopMove(char)
            if md then
                md.anchorX = char:getX()
                md.anchorY = char:getY()
                md.anchorZ = char:getZ()
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Esperando aqui.")
        end
    end
    return true
end


return LivingWorldNPC
