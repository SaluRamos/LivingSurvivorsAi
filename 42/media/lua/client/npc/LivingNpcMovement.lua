--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcMovement.lua
    Descricao: Aparencia, postura ALifeHuman, fisica, portas (abrir/fechar), navegacao e seguimento.
--]]

require "LivingJSON"
require "LivingKeybinds"
require "LivingRoster"
require "LivingSurvivorData"
local ActorLib = require "npc/LivingNpcActorLib"
require "npc/LivingNpcVehicle"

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

local function parseAppearanceColor(col, fallback)
    if type(col) ~= "table" then return fallback end
    local r = tonumber(col.r) or tonumber(col[1])
    local g = tonumber(col.g) or tonumber(col[2])
    local b = tonumber(col.b) or tonumber(col[3])
    if r == nil or g == nil or b == nil then return fallback end
    if r > 1 or g > 1 or b > 1 then
        r = r / 255.0
        g = g / 255.0
        b = b / 255.0
    end
    r = math.max(0.0, math.min(1.0, r))
    g = math.max(0.0, math.min(1.0, g))
    b = math.max(0.0, math.min(1.0, b))
    return { r, g, b }
end

function LivingWorldNPC.applyCharacterAppearance(shell, survivorId)
    if not shell or shell:isDead() then return false end
    local npc = LivingRoster.getNpcById(survivorId)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local isFem = (npc and npc.isFemale == true) or (s and s.isFemale == true) or false
    local displayName = (npc and npc.fullname) or (s and s.fullname) or "Sobrevivente"
    local visCfg = (s and type(s.visual) == "table" and s.visual)
        or (npc and type(npc.visual) == "table" and npc.visual)
        or nil

    local skinIdx
    local chestHair = false
    local skinTex
    local hairModel
    local hairCol
    local beardModel = ""
    local beardCol
    local hairStubble = false
    local beardStubble = false

    if visCfg then
        skinIdx = math.max(0, math.min(4, math.floor(tonumber(visCfg.skinIndex) or 0)))
        chestHair = (not isFem) and (visCfg.chestHair == true)
        skinTex = (isFem and "FemaleBody0" or "MaleBody0") .. tostring(skinIdx + 1) .. (chestHair and "a" or "")
        hairModel = tostring(visCfg.hairModel or "")
        hairCol = parseAppearanceColor(visCfg.hairColor, { 0.14, 0.10, 0.07 })
        beardModel = isFem and "" or tostring(visCfg.beardModel or "")
        beardCol = parseAppearanceColor(visCfg.beardColor, hairCol)
        hairStubble = (visCfg.hairStubble == true)
        beardStubble = (not isFem) and (visCfg.beardStubble == true)
    else
        local hash = 0
        local idStr = tostring(survivorId or displayName)
        for i = 1, string.len(idStr) do
            hash = (hash * 31 + string.byte(idStr, i)) % 997
        end

        skinIdx = (hash % 3) + 1
        skinTex = (isFem and "FemaleBody0" or "MaleBody0") .. tostring(skinIdx)
        local femHairs = { "Long", "Bob", "Ponytail", "Demi" }
        local maleHairs = { "Short", "OverEye", "Fabian", "CrewCut" }
        local hairList = isFem and femHairs or maleHairs
        hairModel = hairList[(hash % #hairList) + 1]
        local hairColors = {
            { 0.14, 0.10, 0.07 },
            { 0.28, 0.18, 0.11 },
            { 0.45, 0.32, 0.18 },
            { 0.09, 0.09, 0.11 }
        }
        hairCol = hairColors[(hash % #hairColors) + 1]
        beardCol = hairCol
    end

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
            if type(visual.setBodyHairIndex) == "function" then
                visual:setBodyHairIndex(chestHair and 0 or -1)
            end
            if type(visual.setSkinTextureIndex) == "function" then visual:setSkinTextureIndex(skinIdx) end
            if type(visual.setSkinTextureName) == "function" then visual:setSkinTextureName(skinTex) end
            if type(visual.removeBlood) == "function" then visual:removeBlood() end
            if type(visual.removeDirt) == "function" then visual:removeDirt() end
            if type(visual.setHairModel) == "function" then visual:setHairModel(hairModel) end
            if type(visual.setBeardModel) == "function" then visual:setBeardModel(beardModel) end
            if ImmutableColor then
                local col = ImmutableColor.new(hairCol[1], hairCol[2], hairCol[3], 1)
                if type(visual.setHairColor) == "function" then visual:setHairColor(col) end
                if type(visual.setNaturalHairColor) == "function" then visual:setNaturalHairColor(col) end
                local bCol = ImmutableColor.new(beardCol[1], beardCol[2], beardCol[3], 1)
                if type(visual.setBeardColor) == "function" then visual:setBeardColor(bCol) end
                if type(visual.setNaturalBeardColor) == "function" then visual:setNaturalBeardColor(bCol) end
            end
            if hairStubble and type(visual.addBodyVisualFromItemType) == "function" then
                local stubbleItem = isFem and "Base.F_Hair_Stubble" or "Base.M_Hair_Stubble"
                pcall(visual.addBodyVisualFromItemType, visual, stubbleItem)
            end
            if beardStubble and type(visual.addBodyVisualFromItemType) == "function" then
                pcall(visual.addBodyVisualFromItemType, visual, "Base.M_Beard_Stubble")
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

local function isInNativeFenceOrWindowState(shell)
    if not shell or shell:isDead() then return false end
    local climbing = false
    pcall(function()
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

function LivingWorldNPC.isTraversingFenceOrWindow(shell)
    if not shell or shell:isDead() then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if md and (type(md.livingWallClimb) == "table"
        or type(md.livingActiveLowClimb) == "table"
        or type(md.livingActiveWindowClimb) == "table") then
        return true
    end
    return isInNativeFenceOrWindowState(shell)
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

local function isDoorUnlockedAndUsable(door)
    if not door then return false end
    local usable = false
    pcall(function()
        if type(door.isDestroyed) == "function" and door:isDestroyed() == true then return end
        if type(door.isBarricaded) == "function" and door:isBarricaded() == true then return end
        local locked = (type(door.isLocked) == "function" and door:isLocked() == true)
            or (type(door.isLockedByKey) == "function" and door:isLockedByKey() == true)
        if locked then return end
        usable = true
    end)
    return usable
end

local function tryOpenSingleDoor(shell, door, sq, adj, recordForClose)
    if not door or not isDoorUnlockedAndUsable(door) then return false end
    local opened = false
    pcall(function()
        if type(door.IsOpen) == "function" and door:IsOpen() then
            opened = true
            return
        end
        if type(door.ToggleDoorSilent) == "function" then
            door:ToggleDoorSilent()
            opened = true
        elseif type(door.ToggleDoor) == "function" then
            door:ToggleDoor(shell)
            opened = true
        end
        if opened and recordForClose and sq and adj then
            recordDoorForClose(shell, door, sq, adj)
        end
    end)
    return opened
end

-- Abre exclusivamente portas destrancadas/nao-barricadas (NUNCA abre janelas automaticamente)
function LivingWorldNPC.tryOpenDoorAhead(shell, targetX, targetY, recordForClose)
    if not shell or shell:isDead() then return false end
    local opened = false
    pcall(function()
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then return end
        local dx = (tonumber(targetX) or shell:getX()) - shell:getX()
        local dy = (tonumber(targetY) or shell:getY()) - shell:getY()
        local dirs = math.abs(dx) >= math.abs(dy)
            and (dx >= 0 and { IsoDirections.E, IsoDirections.N, IsoDirections.S, IsoDirections.W } or { IsoDirections.W, IsoDirections.N, IsoDirections.S, IsoDirections.E })
            or (dy >= 0 and { IsoDirections.S, IsoDirections.E, IsoDirections.W, IsoDirections.N } or { IsoDirections.N, IsoDirections.E, IsoDirections.W, IsoDirections.S })

        local function scanSquareDoors(scanSq)
            if not scanSq or type(scanSq.getAdjacentSquare) ~= "function" then return end
            for _, d in ipairs(dirs) do
                local adj = scanSq:getAdjacentSquare(d)
                if adj then
                    local door = ActorLib.getDoorBetween(scanSq, adj)
                    if door and type(door.IsOpen) == "function" and not door:IsOpen() then
                        if tryOpenSingleDoor(shell, door, scanSq, adj, recordForClose) then
                            opened = true
                        end
                    end
                end
            end
        end

        scanSquareDoors(sq)
        -- Verifica tambem o quadrado imediatamente a frente para abrir portas antes que o pathfinder desvie por uma janela
        local frontSq = dirs[1] and sq:getAdjacentSquare(dirs[1]) or nil
        if frontSq and not ActorLib.hasWindowBetween(sq, frontSq) then
            scanSquareDoors(frontSq)
        end
    end)
    return opened
end

function LivingWorldNPC.maintainHumanPosture(shell, isMoving, isRunning, isSprinting)
    if not shell or shell:isDead() then return end
    if ActorLib and ActorLib.isPoseLocked(shell) then
        ActorLib.ensureHumanVariables(shell)
        return
    end
    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
            safeCall(shell, "setRunning", false)
            safeCall(shell, "setSprinting", false)
            local fenceFailureActive = md and tonumber(md.livingFenceFailUntilMs)
                and getNowMs() < tonumber(md.livingFenceFailUntilMs) or false
            pcall(function()
                fenceFailureActive = fenceFailureActive
                    or (type(shell.getVariableString) == "function" and shell:getVariableString("ClimbFenceOutcome") == "fall")
                    or (type(shell.getVariableBoolean) == "function" and shell:getVariableBoolean("ClimbFenceFlopped"))
            end)
            safeSetVar(shell, "ClimbFenceOutcome", fenceFailureActive and "fall" or "success")
            safeSetVar(shell, "ClimbWindowOutcome", "success")
            safeSetVar(shell, "ClimbFenceFlopped", fenceFailureActive == true)
            safeSetVar(shell, "ClimbWindowFlopped", false)
            safeSetVar(shell, "ALifeActor", true)
            return
        end

        local sprintingNow = (isSprinting == true)
        local runningNow = (isRunning == true) or sprintingNow
        local pace = sprintingNow and "sprint" or (runningNow and "run" or "walk")
        local sneaking = (md and md.isCrouching == true) or false
        local visuallyResting = (md and md.livingVisuallyResting == true) and (not isMoving)
        safeSetVar(shell, "ALifeSneak", sneaking)
        safeSetVar(shell, "bSneaking", sneaking)
        safeCall(shell, "setSneaking", sneaking)
        safeCall(shell, "setRunning", isMoving == true and runningNow)
        safeCall(shell, "setSprinting", isMoving == true and sprintingNow)

        local walkNum = 1.00
        local runNum = 1.00
        local sId = md and md.livingSurvivorId or nil
        if sId and type(LivingWorldNPC.getNpcMovementModifiers) == "function" then
            local mods = LivingWorldNPC.getNpcMovementModifiers(sId)
            if mods then
                walkNum = math.max(0.95, math.min(1.12, tonumber(mods.walkSpeed) or 1.00))
                runNum = math.max(0.98, math.min(1.12, tonumber(mods.runSpeed) or 1.00))
            end
        end
        local catchupBoost = (md and tonumber(md.livingFollowCatchupMul)) or 1.0
        local effRun = math.min(1.14, runNum * catchupBoost)
        local effSprint = math.min(1.16, math.max(effRun, 1.00) * 1.04)
        local walkStr = string.format("%.2f", walkNum)
        local runStr = string.format("%.2f", effRun)
        local sprintStr = string.format("%.2f", effSprint)

        safeSetVar(shell, "ALifeActor", true)
        safeSetVar(shell, "ALifePace", pace)
        safeSetVar(shell, "ALifeWalkSpeed", walkStr)
        safeSetVar(shell, "ALifeRunSpeed", runStr)
        safeSetVar(shell, "ALifeSprintSpeed", sprintStr)
        local hideActivityWeapon = (md and md.livingActivityHideWeapon == true)
        if hideActivityWeapon then
            safeSetVar(shell, "ALifeWeaponHeld", false)
            safeSetVar(shell, "ALifeAimWalk", false)
            safeCall(shell, "setHideWeaponModel", true)
        elseif ActorLib and ActorLib.applyWeaponStance then
            ActorLib.applyWeaponStance(shell, md and md.livingWeaponStance or nil)
        end

        local curState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        local inAttackAnim = false
        local inEatAnim = false
        local inActivityAnim = (md and type(md.livingActivityBumpType) == "string" and md.livingActivityBumpType ~= "")
        if md and md.livingAttackAnimUntilMs and getNowMs() < md.livingAttackAnimUntilMs then
            inAttackAnim = true
        elseif md and type(md.livingEatAction) == "table" and getNowMs() < (md.livingEatAction.finishMs or 0) then
            inEatAnim = true
        elseif (not inActivityAnim) and BumpedState ~= nil and curState == BumpedState.instance() then
            inAttackAnim = true
        end
        local inActionAnim = inAttackAnim or inEatAnim or inActivityAnim
        if md and md.livingPathBlockedUntilMs and getNowMs() < md.livingPathBlockedUntilMs then
            isMoving = false
        end

        -- Backpedaling uses the idle animation's root motion. The walking states would turn the shell.
        local pathMoving = not inActionAnim and isMoving == true and not shell:getVariableBoolean("ALifeBackpedal")
        safeSetVar(shell, "bPathfind", pathMoving)
        safeSetVar(shell, "bMoving", pathMoving)
        if inActivityAnim and md then
            local bt = md.livingActivityBumpType
            safeCall(shell, "setBumpFall", false)
            safeCall(shell, "setBumpDone", false)
            safeSetVar(shell, "BumpDone", false)
            safeSetVar(shell, "BumpAnimFinished", false)
            safeSetVar(shell, "BumpType", bt)
            safeCall(shell, "setBumpType", bt)
        elseif inAttackAnim and md then
            local bt = md.livingAttackBumpType or "ALifeAttackMelee"
            safeCall(shell, "setBumpFall", false)
            safeCall(shell, "setBumpDone", false)
            safeSetVar(shell, "BumpDone", false)
            safeSetVar(shell, "BumpAnimFinished", false)
            safeSetVar(shell, "BumpType", bt)
            safeCall(shell, "setBumpType", bt)
            safeSetVar(shell, "ALifeCombatSpeed", tonumber(md.livingWeaponStance and md.livingWeaponStance.combatSpeed) or 1.0)
        elseif not inActionAnim then
            safeSetVar(shell, "BumpDone", true)
            safeSetVar(shell, "BumpAnimFinished", true)
        end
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
        local aiming = md and md.livingWeaponStance and md.livingWeaponStance.aimWalk
        local speedModVal = aiming and 0.68 or 1.00
        safeCall(shell, "setSpeedMod", speedModVal)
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

local function isPathHeadingThroughWindow(shell)
    if not shell or type(shell.getPathFindBehavior2) ~= "function" then return false end
    local behavior = shell:getPathFindBehavior2()
    if not behavior then return false end
    local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
        or (type(shell.getSquare) == "function" and shell:getSquare())
    if not sq then return false end

    local isWin = false
    pcall(function()
        if not behavior.pathNextIsSet then return end
        local cell = type(getCell) == "function" and getCell() or nil
        if not cell then return end
        local nz = math.floor((tonumber(shell:getZ()) or 0) + 0.5)
        local nx = math.floor(tonumber(behavior.pathNextX) or sq:getX())
        local ny = math.floor(tonumber(behavior.pathNextY) or sq:getY())
        local nextSq = cell:getGridSquare(nx, ny, nz)
        if nextSq and nextSq ~= sq and ActorLib.hasWindowBetween(sq, nextSq) then
            isWin = true
            return
        end
        local stepDx = (tonumber(behavior.pathNextX) or shell:getX()) - shell:getX()
        local stepDy = (tonumber(behavior.pathNextY) or shell:getY()) - shell:getY()
        if math.abs(stepDx) > 0.05 or math.abs(stepDy) > 0.05 then
            local checkDir = nil
            if IsoDirections then
                if math.abs(stepDx) >= math.abs(stepDy) then
                    checkDir = (stepDx >= 0) and IsoDirections.E or IsoDirections.W
                else
                    checkDir = (stepDy >= 0) and IsoDirections.S or IsoDirections.N
                end
            end
            local adj = checkDir and sq:getAdjacentSquare(checkDir) or nil
            if adj and ActorLib.hasWindowBetween(sq, adj) then
                isWin = true
            end
        end
    end)
    return isWin
end

local function hasWindowEdgeOnStraightRay(cX, cY, tX, tY, floorZ)
    local dist = ActorLib.dist2D(cX, cY, tX, tY)
    if dist < 1.2 or dist > 16.0 then return false end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return false end

    local steps = math.min(18, math.max(3, math.ceil(dist * 1.5)))
    local prevX = math.floor(cX)
    local prevY = math.floor(cY)
    local prevSq = cell:getGridSquare(prevX, prevY, floorZ)
    for i = 1, steps do
        local frac = i / steps
        local sx = math.floor(cX + (tX - cX) * frac)
        local sy = math.floor(cY + (tY - cY) * frac)
        if sx ~= prevX or sy ~= prevY then
            local curSq = cell:getGridSquare(sx, sy, floorZ)
            if prevSq and curSq then
                if sx ~= prevX and sy ~= prevY then
                    local midSq1 = cell:getGridSquare(sx, prevY, floorZ)
                    local midSq2 = cell:getGridSquare(prevX, sy, floorZ)
                    if (midSq1 and (ActorLib.hasWindowBetween(prevSq, midSq1) or ActorLib.hasWindowBetween(midSq1, curSq)))
                        or (midSq2 and (ActorLib.hasWindowBetween(prevSq, midSq2) or ActorLib.hasWindowBetween(midSq2, curSq))) then
                        return true
                    end
                elseif ActorLib.hasWindowBetween(prevSq, curSq) then
                    return true
                end
            end
            prevX, prevY, prevSq = sx, sy, curSq
        end
    end
    return false
end

local function findPreferredDoorWaypoint(shell, targetX, targetY, floorZ, searchRadius)
    if not shell or shell:isDead() then return nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil end

    local cX, cY = shell:getX(), shell:getY()
    local cSqX, cSqY = math.floor(cX), math.floor(cY)
    local radius = tonumber(searchRadius) or 11
    local directDist = ActorLib.dist2D(cX, cY, targetX, targetY)
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local cooldownMap = md and md.livingRecentDoorCooldown or nil
    local now = getNowMs()

    local bestDetour = nil
    local bestScore = 999999

    local cSq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
        or (type(shell.getSquare) == "function" and shell:getSquare())
    local curRoom = nil
    pcall(function()
        if cSq and cSq.getRoom then curRoom = cSq:getRoom() end
    end)

    local function considerEdge(sqA, sqB)
        if not sqA or not sqB then return end
        local door = ActorLib.getDoorBetween(sqA, sqB)
        if not door or not isDoorUnlockedAndUsable(door) then return end
        if cooldownMap and cooldownMap[door] and now < cooldownMap[door] then return end
        if not ActorLib.isSquareWalkable(sqA) or not ActorLib.isSquareWalkable(sqB) then return end

        local rA, rB = nil, nil
        pcall(function()
            if sqA.getRoom then rA = sqA:getRoom() end
            if sqB.getRoom then rB = sqB:getRoom() end
        end)
        -- Garante acessibilidade: ao menos um lado da porta precisa estar na mesma zona/sala atual do NPC (ex.: exterior=nil)
        if (rA ~= curRoom) and (rB ~= curRoom) then return end

        local ax, ay = sqA:getX() + 0.5, sqA:getY() + 0.5
        local bx, by = sqB:getX() + 0.5, sqB:getY() + 0.5
        local dAToT = ActorLib.dist2D(ax, ay, targetX, targetY)
        local dBToT = ActorLib.dist2D(bx, by, targetX, targetY)
        local exitSq, entrySq
        if curRoom ~= nil and (rA ~= rB) then
            entrySq = (rA == curRoom) and sqA or sqB
            exitSq = (entrySq == sqA) and sqB or sqA
        else
            exitSq = (dBToT < dAToT) and sqB or sqA
            entrySq = (exitSq == sqB) and sqA or sqB
        end

        local entryX, entryY = entrySq:getX() + 0.5, entrySq:getY() + 0.5
        local exitX, exitY = exitSq:getX() + 0.5, exitSq:getY() + 0.5
        local dNpcToEntry = ActorLib.dist2D(cX, cY, entryX, entryY)
        local dExitToTarget = ActorLib.dist2D(exitX, exitY, targetX, targetY)
        if dExitToTarget > directDist + 5.5 then return end

        local totalPath = dNpcToEntry + 1.0 + dExitToTarget
        if totalPath > directDist + 16.0 then return end

        local roomBonus = (rA ~= rB) and -3.0 or 0
        local score = totalPath + roomBonus
        if score < bestScore then
            bestScore = score
            bestDetour = {
                door = door,
                entrySq = entrySq,
                exitSq = exitSq,
                targetX = exitX,
                targetY = exitY,
                targetZ = floorZ,
                midX = (entryX + exitX) * 0.5,
                midY = (entryY + exitY) * 0.5,
                pX = targetX,
                pY = targetY,
                score = totalPath,
                entryDist = dNpcToEntry,
                untilMs = now + 3500,
            }
        end
    end

    for ox = -radius, radius do
        local gx = cSqX + ox
        for oy = -radius, radius do
            local gy = cSqY + oy
            local sq = cell:getGridSquare(gx, gy, floorZ)
            if sq then
                local sqN = cell:getGridSquare(gx, gy - 1, floorZ)
                if sqN then considerEdge(sq, sqN) end
                local sqW = cell:getGridSquare(gx - 1, gy, floorZ)
                if sqW then considerEdge(sq, sqW) end
            end
        end
    end

    return bestDetour
end

local function holdNpcAfterPathFailure(shell, md, untilMs)
    if md then
        md.isMoving = false
        md.livingPathBlockedUntilMs = untilMs
        md.livingPathAttemptTargetX = nil
        md.livingPathAttemptTargetY = nil
        md.livingPathAttemptTargetZ = nil
        md.livingPathLastProgressMs = nil
    end
    pcall(function()
        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            if type(behavior.cancel) == "function" then behavior:cancel() end
            if type(behavior.reset) == "function" then behavior:reset() end
        end
        safeCall(shell, "setPath2", nil)
        safeCall(shell, "setMoving", false)
        safeSetVar(shell, "bPathfind", false)
        safeSetVar(shell, "bMoving", false)
        if PathFindState ~= nil and ZombieIdleState ~= nil and type(shell.getCurrentState) == "function"
            and shell:getCurrentState() == PathFindState.instance() then
            shell:changeState(ZombieIdleState.instance())
        end
    end)
end

function LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, isRunning, isSprinting)
    if not shell or shell:isDead() then return false end
    if ActorLib and ActorLib.isPoseLocked(shell) then return false end
    local mdPre = type(shell.getModData) == "function" and shell:getModData() or nil
    local now = getNowMs()
    if mdPre and mdPre.livingAttackAnimUntilMs and now < mdPre.livingAttackAnimUntilMs then
        return true
    end
    if type(shell.getPathFindBehavior2) ~= "function" then return false end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then return true end

    local behavior = shell:getPathFindBehavior2()
    if not behavior then return false end

    if shell:getVariableBoolean("ALifeBackpedal") then LivingWorldNPC.stopMove(shell) end

    local md = mdPre
    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local cFloorZ = math.floor((tonumber(cZ) or 0) + 0.5)
    local floorZ = math.floor((tonumber(targetZ) or 0) + 0.5)
    local routeX, routeY, routeZ = targetX, targetY, floorZ

    -- Preferencia por portas sobre janelas (e proibicao de pular janelas via PathFindBehavior2 sem acao autorizada)
    if md and cFloorZ == floorZ then
        local detour = md.livingDoorDetour
        if detour then
            local pShifted = ActorLib.dist2D(targetX, targetY, detour.pX or targetX, detour.pY or targetY) > 12.0
            local reachedExit = ActorLib.dist2D(cX, cY, detour.targetX or cX, detour.targetY or cY) <= 0.85
            if reachedExit then
                md.livingRecentDoorCooldown = md.livingRecentDoorCooldown or {}
                if detour.door then
                    md.livingRecentDoorCooldown[detour.door] = now + 4000
                end
                md.livingDoorDetour = nil
                md.livingWindowSteerUntilMs = nil
                md.lastTargetX = nil
                detour = nil
            elseif pShifted or now > (detour.untilMs or 0) or not isDoorUnlockedAndUsable(detour.door) then
                md.livingDoorDetour = nil
                detour = nil
            end
        end

        local headingWindow = isPathHeadingThroughWindow(shell)
        if not detour then
            local windowOnWay = (md.livingWindowSteerUntilMs and now < md.livingWindowSteerUntilMs)
                or headingWindow
                or hasWindowEdgeOnStraightRay(cX, cY, targetX, targetY, floorZ)
            if windowOnWay and now >= (md.livingNextDoorScanMs or 0) then
                md.livingNextDoorScanMs = now + 450
                detour = findPreferredDoorWaypoint(shell, targetX, targetY, floorZ, 11)
                if detour then
                    md.livingDoorDetour = detour
                    md.lastTargetX = nil
                end
            end
        end

        if detour then
            routeX, routeY, routeZ = detour.targetX, detour.targetY, detour.targetZ
            if ActorLib.dist2D(cX, cY, detour.midX or routeX, detour.midY or routeY) <= 2.3 then
                tryOpenSingleDoor(shell, detour.door, detour.entrySq, detour.exitSq, true)
            end
        elseif not (md.livingAllowWindowClimbUntilMs and now < md.livingAllowWindowClimbUntilMs)
            and (headingWindow or (md.livingUnauthorizedWindowMs and (now - md.livingUnauthorizedWindowMs) < 600)) then
            LivingWorldNPC.stopMove(shell)
            return false
        end
    elseif md then
        md.livingDoorDetour = nil
    end

    local targetShift = 999
    if md and md.lastTargetX and md.lastTargetY and md.lastTargetZ == routeZ then
        targetShift = math.sqrt((routeX - md.lastTargetX)^2 + (routeY - md.lastTargetY)^2)
    end

    if md and md.livingPathBlockedUntilMs then
        if now < md.livingPathBlockedUntilMs and targetShift < 0.75 then
            md.isMoving = false
            safeCall(shell, "setMoving", false)
            safeSetVar(shell, "bPathfind", false)
            safeSetVar(shell, "bMoving", false)
            return false
        end
        md.livingPathBlockedUntilMs = nil
    end

    local keepMoving = true
    local ok = pcall(function()
        local curState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        local inPathState = (PathFindState ~= nil and curState == PathFindState.instance())
            or (WalkTowardState ~= nil and curState == WalkTowardState.instance())
        local remaining = math.sqrt((routeX - cX)^2 + (routeY - cY)^2)
        local tight = md and md.livingTightApproachUntilMs and now < md.livingTightApproachUntilMs
        local stopThresh = (isRunning == true or isSprinting == true) and 0.35 or (tight and 0.14 or 0.55)
        if inPathState and remaining <= stopThresh then
            keepMoving = false
            LivingWorldNPC.stopMove(shell)
            return
        end

        local attemptMatches = md
            and md.livingPathAttemptTargetX ~= nil
            and md.livingPathAttemptTargetY ~= nil
            and md.livingPathAttemptTargetZ == routeZ
            and math.sqrt((routeX - md.livingPathAttemptTargetX)^2 + (routeY - md.livingPathAttemptTargetY)^2) < 0.75
        if inPathState and md and attemptMatches then
            local moved = math.sqrt((cX - (tonumber(md.livingPathLastX) or cX))^2
                + (cY - (tonumber(md.livingPathLastY) or cY))^2)
            if moved >= 0.12 then
                md.livingPathLastX = cX
                md.livingPathLastY = cY
                md.livingPathLastProgressMs = now
            elseif now - (tonumber(md.livingPathLastProgressMs) or now) >= 2200 then
                keepMoving = false
                holdNpcAfterPathFailure(shell, md, now + 500)
                return
            end
        elseif md then
            md.livingPathLastProgressMs = now
            md.livingPathLastX = cX
            md.livingPathLastY = cY
        end

        local aiming = md and md.livingWeaponStance and md.livingWeaponStance.aimWalk
        local repathThreshold = aiming and 0.18 or ((isRunning == true or isSprinting == true) and 3.8 or 1.0)
        if targetShift > repathThreshold or (inPathState and remaining <= 1.2 and targetShift > 1.2) or not inPathState then
            if (not inPathState) or aiming then
                behavior:cancel()
                pcall(function() behavior:reset() end)
                safeCall(shell, "setPath2", nil)
            end
            if md then
                md.lastTargetX = routeX
                md.lastTargetY = routeY
                md.lastTargetZ = routeZ
                md.livingPathAttemptTargetX = routeX
                md.livingPathAttemptTargetY = routeY
                md.livingPathAttemptTargetZ = routeZ
                md.livingPathLastProgressMs = now
                md.livingPathLastX = cX
                md.livingPathLastY = cY
            end
            behavior:pathToLocationF(routeX, routeY, routeZ)
        end
        if md then md.livingPathBlockedUntilMs = nil end

        safeCall(shell, "setTarget", nil)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setUseless", true)
        LivingWorldNPC.maintainHumanPosture(shell, true, isRunning == true, isSprinting == true)

        if type(shell.setRunning) == "function" then
            shell:setRunning(isRunning == true or isSprinting == true)
        end
        if type(shell.setSprinting) == "function" then
            shell:setSprinting(isSprinting == true)
        end
        if PathFindState ~= nil and not inPathState then
            shell:changeState(PathFindState.instance())
        end
    end)

    if md then md.isMoving = ok and keepMoving end
    return ok and keepMoving
end

function LivingWorldNPC.stopMove(shell)
    if not shell or shell:isDead() then return false end
    local ok = pcall(function()
        safeSetVar(shell, "ALifeBackpedal", false)
        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            pcall(function() behavior:cancel() end)
            pcall(function() behavior:reset() end)
        end
        safeCall(shell, "setPath2", nil)
        safeCall(shell, "setMoving", false)
        safeCall(shell, "setRunning", false)
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if md then
            md.lastTargetX = nil
            md.lastTargetY = nil
            md.lastTargetZ = nil
            md.livingPathBlockedUntilMs = nil
            md.livingPathAttemptTargetX = nil
            md.livingPathAttemptTargetY = nil
            md.livingPathAttemptTargetZ = nil
            md.livingPathLastProgressMs = nil
            md.stuckTicks = 0
            md.isMoving = false
        end
        if not (ActorLib and ActorLib.isPoseLocked(shell)) then
            LivingWorldNPC.maintainHumanPosture(shell, false, false)
            local nowStop = getNowMs()
            local inActionAnim = (md and md.livingAttackAnimUntilMs and nowStop < md.livingAttackAnimUntilMs)
                or (md and type(md.livingEatAction) == "table" and nowStop < (md.livingEatAction.finishMs or 0))
                or (md and type(md.livingActivityBumpType) == "string" and md.livingActivityBumpType ~= "")
            if (not inActionAnim) and ZombieIdleState ~= nil then
                safeCall(shell, "changeState", ZombieIdleState.instance())
            end
        end
    end)
    return ok
end

function LivingWorldNPC.stepBackpedal(shell, target, spacing)
    if ActorLib.isPoseLocked(shell) or LivingWorldNPC.isTraversingFenceOrWindow(shell) then return false end

    local x, y, z = shell:getX(), shell:getY(), shell:getZ()
    local dx, dy = target:getX() - x, target:getY() - y
    local distance = math.sqrt(dx * dx + dy * dy)
    local backingUp = shell:getVariableBoolean("ALifeBackpedal")
    if distance <= 0.01 or distance >= spacing - (backingUp and 0 or 0.12) then return false end
    dx, dy = dx / distance, dy / distance

    -- Keep the step on this floor and leave obstacle collision to the engine.
    local floorZ = math.floor(z + 0.5)
    if math.floor(target:getZ() + 0.5) ~= floorZ then return false end
    local fromX, fromY = math.floor(x), math.floor(y)
    local toX, toY = math.floor(x - dx * 0.45), math.floor(y - dy * 0.45)
    if fromX ~= toX or fromY ~= toY then
        local cell = getCell()
        local from = cell:getGridSquare(fromX, fromY, floorZ)
        local to = cell:getGridSquare(toX, toY, floorZ)
        if not from or not LivingWorldNPC.isStandableSquare(to)
            or from:testCollideAdjacent(shell, toX - fromX, toY - fromY, 0) then
            return false
        end
    end

    if not backingUp then LivingWorldNPC.stopMove(shell) end
    shell:setTargetAndCurrentDirection(dx, dy)
    safeSetVar(shell, "ALifeBackpedal", true)
    shell:getModData().isMoving = true
    return true
end

-- =========================================================================
-- ESCALADA DE MUROS ALTOS & CERCAS (COM FILA POR HISTORICO & TRAVA ANTI-LOOP)
-- =========================================================================

LivingWorldNPC._playerClimbHistory = LivingWorldNPC._playerClimbHistory or {}
LivingWorldNPC._nextClimbId = LivingWorldNPC._nextClimbId or 0

local CLIMB_HISTORY_MAX = 24
local CLIMB_HISTORY_TTL_MS = 45000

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
    if ActorLib.hasWindowBetween(sq, adj) or ActorLib.getDoorBetween(sq, adj) ~= nil then
        return false
    end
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

local function getClimbSignedProgress(x, y, climb)
    if not climb or not climb.midX or not climb.midY then return 0, 999 end
    local vx, vy = climb.vx or 0, climb.vy or 0
    local dx = (x or 0) - climb.midX
    local dy = (y or 0) - climb.midY
    local signed = dx * vx + dy * vy
    local lateral = math.abs(dx * (-vy) + dy * vx)
    return signed, lateral
end

local function pruneAndRecordPlayerClimb(entrySq, destSq, pDir, isWall, isWindow)
    if not entrySq or not pDir then return nil end
    local ex, ey, ez = entrySq:getX() + 0.5, entrySq:getY() + 0.5, entrySq:getZ()
    local dxCoord = destSq and (destSq:getX() + 0.5) or nil
    local dyCoord = destSq and (destSq:getY() + 0.5) or nil
    local vx, vy = ActorLib.dirToDelta(pDir)
    if not dxCoord or not dyCoord then
        dxCoord = ex + vx
        dyCoord = ey + vy
    end

    local now = getNowMs()
    local hist = LivingWorldNPC._playerClimbHistory or {}
    LivingWorldNPC._playerClimbHistory = hist

    -- Prune expired records
    for i = #hist, 1, -1 do
        if (now - (hist[i].ts or 0)) > CLIMB_HISTORY_TTL_MS then
            table.remove(hist, i)
        end
    end

    -- Deduplicate if same tile + direction was just captured
    local dirName = ActorLib.dirToName(pDir) or ""
    local last = hist[#hist]
    if last and math.abs(last.x - ex) < 0.2 and math.abs(last.y - ey) < 0.2
        and last.z == ez and last.dirName == dirName and (now - (last.ts or 0)) < 1500 then
        return last
    end

    LivingWorldNPC._nextClimbId = (LivingWorldNPC._nextClimbId or 0) + 1
    local rec = {
        id = LivingWorldNPC._nextClimbId,
        x = ex,
        y = ey,
        z = ez,
        destX = dxCoord,
        destY = dyCoord,
        midX = (ex + dxCoord) * 0.5,
        midY = (ey + dyCoord) * 0.5,
        vx = vx,
        vy = vy,
        dir = pDir,
        dirName = dirName,
        isTallWall = isWall == true,
        isWindow = isWindow == true,
        ts = now,
    }
    table.insert(hist, rec)
    while #hist > CLIMB_HISTORY_MAX do
        table.remove(hist, 1)
    end
    LivingWorldNPC._lastPlayerFenceClimb = rec
    return rec
end

function LivingWorldNPC.recordPlayerClimbOnUpdate(player)
    if not player or (type(player.isDead) == "function" and player:isDead()) then return end
    local isWall = false
    local isWindow = false
    local isAnyClimb = false
    pcall(function()
        local curState = (type(player.getCurrentState) == "function") and player:getCurrentState() or nil
        if ClimbOverWallState ~= nil and curState == ClimbOverWallState.instance() then
            isWall = true
            isAnyClimb = true
            return
        end
        if ClimbThroughWindowState ~= nil and curState == ClimbThroughWindowState.instance() then
            isWindow = true
            isAnyClimb = true
            return
        end
        if type(player.getActionStateName) == "function" then
            local stName = string.lower(tostring(player:getActionStateName() or ""))
            if string.find(stName, "climbwall", 1, true) then
                isWall = true
                isAnyClimb = true
            elseif string.find(stName, "climbwindow", 1, true) then
                isWindow = true
                isAnyClimb = true
            elseif string.find(stName, "climbfence", 1, true) then
                isAnyClimb = true
            end
        end
    end)

    if isAnyClimb and not LivingWorldNPC._playerWasClimbing then
        local pDir = (type(player.getDir) == "function") and player:getDir() or nil
        -- Garante direcao cardeal caso o player tenha começado o pulo em diagonal
        if pDir and IsoDirections then
            local dName = ActorLib.dirToName(pDir)
            if dName == "NE" or dName == "SE" or dName == "NW" or dName == "SW" then
                local fv = player.getForwardDirection and player:getForwardDirection() or nil
                if fv and fv.getX and fv.getY then
                    pDir = ActorLib.deltaToCardinalDir(fv:getX(), fv:getY())
                else
                    pDir = (dName == "NE" or dName == "NW") and IsoDirections.N or IsoDirections.S
                end
            end
        end
        local sq = (type(player.getCurrentSquare) == "function" and player:getCurrentSquare())
            or (type(player.getSquare) == "function" and player:getSquare())
        if pDir and sq then
            local entrySq = sq
            local destSq = (type(sq.getAdjacentSquare) == "function") and sq:getAdjacentSquare(pDir) or nil
            -- Caso o frame tenha capturado apos cruzar a borda, corrige entrySq usando o quadrado anterior
            local validHere = false
            if destSq then
                if isWindow or ActorLib.hasWindowBetween(entrySq, destSq) then
                    validHere = ActorLib.hasWindowBetween(entrySq, destSq)
                    if validHere then isWindow = true; isWall = false end
                elseif isWall then
                    validHere = isTallWallHoppableTo(entrySq, pDir, destSq, true)
                else
                    validHere = ActorLib.isLowFenceEdge(entrySq, pDir)
                end
            end
            if not destSq or not validHere then
                local backDir = oppositeIsoDir(pDir)
                local prevSq = (backDir and type(sq.getAdjacentSquare) == "function") and sq:getAdjacentSquare(backDir) or nil
                if prevSq then
                    local validPrev = false
                    if isWindow or ActorLib.hasWindowBetween(prevSq, sq) then
                        validPrev = ActorLib.hasWindowBetween(prevSq, sq)
                        if validPrev then isWindow = true; isWall = false end
                    elseif isWall then
                        validPrev = isTallWallHoppableTo(prevSq, pDir, sq, true)
                    else
                        validPrev = ActorLib.isLowFenceEdge(prevSq, pDir)
                    end
                    if validPrev then
                        entrySq = prevSq
                        destSq = sq
                    end
                end
            end
            -- Ultima tentativa em paredes/molduras de janela queimadas caso direcao estivesse levemente rotacionada
            if isWindow and (not destSq or not ActorLib.hasWindowBetween(entrySq, destSq)) and IsoDirections then
                for _, candDir in ipairs({ IsoDirections.N, IsoDirections.S, IsoDirections.W, IsoDirections.E }) do
                    local adj = sq.getAdjacentSquare and sq:getAdjacentSquare(candDir) or nil
                    if adj and ActorLib.hasWindowBetween(sq, adj) then
                        pDir = candDir
                        entrySq = sq
                        destSq = adj
                        break
                    end
                end
            end
            pruneAndRecordPlayerClimb(entrySq, destSq, pDir, isWall, isWindow)
        end
    end
    LivingWorldNPC._playerWasClimbing = isAnyClimb
end

local function markClimbCompleted(shell, climbId, edgeKey)
    if not shell or not shell.getModData then return end
    local md = shell:getModData()
    if not md then return end
    local now = getNowMs()
    md.livingFenceCooldownUntilMs = now + 750
    if climbId then
        md.livingCompletedClimbIds = md.livingCompletedClimbIds or {}
        md.livingCompletedClimbIds[climbId] = now
    end
    if edgeKey then
        md.livingLastDirectEdgeKey = edgeKey
        md.livingLastDirectEdgeMs = now
    end
end

local function syncLowClimbCompletion(shell)
    if not shell or not shell.getModData then return end
    local md = shell:getModData()
    if not md then return end
    local now = getNowMs()

    if md.livingActiveWindowClimb then
        local activeWin = md.livingActiveWindowClimb
        local traversing = isInNativeFenceOrWindowState(shell)
        local timedOut = (now - (activeWin.startedMs or 0)) > 4800
        local waitingForNativeStart = (not traversing) and (now - (activeWin.startedMs or 0)) < 650
        if (not traversing and not waitingForNativeStart) or timedOut then
            md.livingActiveWindowClimb = nil
            md.livingAllowWindowClimbUntilMs = nil
            md.livingWindowSteerUntilMs = timedOut and (now + 4500) or nil
            md.livingDoorDetour = nil
            markClimbCompleted(shell, activeWin.climbId, nil)
            if timedOut then
                ActorLib.cancelMove(shell)
                local cZ = shell:getZ()
                local fz = math.floor((cZ or 0) + 0.5)
                if activeWin.fromX and activeWin.fromY then
                    ActorLib.setPositionImmediate(shell, activeWin.fromX, activeWin.fromY, fz)
                end
            end
            ActorLib.exitActionStateToIdle(shell)
        end
    end

    if not md.livingActiveLowClimb then return end
    local traversing = isInNativeFenceOrWindowState(shell)
    if traversing then return end

    local active = md.livingActiveLowClimb
    if (now - (active.startedMs or 0)) < 500 then return end
    md.livingActiveLowClimb = nil
    markClimbCompleted(shell, active.climbId, active.edgeKey)
    -- Garante que o Outcome nao fique sujo caso tenha saido do estado de cerca
    pcall(function()
        if shell.clearVariable then
            shell:clearVariable("ClimbFenceOutcome")
            shell:clearVariable("ClimbFenceStarted")
            shell:clearVariable("ClimbFenceFinished")
        end
    end)
end

local function startScriptedTraversal(shell, dir, fromSq, toSq, opts)
    if not shell or shell:isDead() or not dir or not fromSq or not toSq or type(opts) ~= "table" then
        return false
    end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if not md then return false end
    if type(md.livingWallClimb) == "table" then return true end
    local now = getNowMs()
    if now < (md.livingFenceCooldownUntilMs or 0) then return false end

    local sx, sy, sz = fromSq:getX() + 0.5, fromSq:getY() + 0.5, fromSq:getZ()
    local ex, ey, ez = toSq:getX() + 0.5, toSq:getY() + 0.5, toSq:getZ()

    ActorLib.cancelMove(shell)
    ActorLib.clearPoseLock(shell)
    ActorLib.exitActionStateToIdle(shell)

    pcall(function()
        if type(shell.setMoving) == "function" then shell:setMoving(false) end
        if type(shell.setRunning) == "function" then shell:setRunning(false) end
        if opts.startSound and type(shell.playSound) == "function" then
            shell:playSound(opts.startSound)
        end
    end)

    ActorLib.setPositionImmediate(shell, sx, sy, sz)
    ActorLib.faceDirectionImmediate(shell, dir)
    safeSetVar(shell, "ALifeActor", true)
    safeSetVar(shell, "bMoving", false)
    safeSetVar(shell, "bPathfind", false)
    safeSetVar(shell, opts.startVar, true)
    safeSetVar(shell, opts.vaultVar, false)

    ActorLib.setPoseLock(shell, {
        mode = opts.poseMode,
        dir = dir,
        lockPosition = false,
        lockFacing = true,
        forceNonSolid = true,
        forceNonCollidable = true,
        ignoreMovement = true,
        clearMoveVars = true,
        hideWeapon = true,
    })

    md.livingWallClimb = {
        kind = opts.kind,
        startVar = opts.startVar,
        vaultVar = opts.vaultVar,
        vaultSound = opts.vaultSound,
        finishSound = opts.finishSound,
        splitT = opts.splitT or 0.44,
        midFrac = opts.midFrac or 0.38,
        startX = sx,
        startY = sy,
        endX = ex,
        endY = ey,
        z = ez,
        dir = dir,
        climbId = opts.climbId,
        edgeKey = opts.edgeKey,
        startMs = now,
        durationMs = opts.durationMs or 900,
        playedVaultSound = false,
    }
    return true
end

local function getNpcFenceWeightFailChance(shell)
    local md = shell and type(shell.getModData) == "function" and shell:getModData() or nil
    local survivorId = md and md.livingSurvivorId or nil
    if not survivorId or type(LivingWorldNPC.getNpcNutrition) ~= "function" then return 0 end
    local nutrition = LivingWorldNPC.getNpcNutrition(survivorId)
    local weight = nutrition and tonumber(nutrition.weight) or 80
    if weight >= 100 then return 20 end
    if weight > 85 then return 10 end
    if weight <= 65 then return 30 end
    return 0
end

local function rollNpcFenceWeightFailure(shell)
    local chance = getNpcFenceWeightFailChance(shell)
    if chance <= 0 then return false end
    local roll = 100
    if type(ZombRand) == "function" then
        roll = tonumber(ZombRand(100)) or roll
    else
        roll = math.random(0, 99)
    end
    return roll < chance
end

local function markNpcFenceWeightFailure(shell, md)
    local now = getNowMs()
    md.livingFenceFailUntilMs = now + 1800
    md.livingFenceCooldownUntilMs = now + 3500
    safeSetVar(shell, "ClimbFenceOutcome", "fall")
    safeSetVar(shell, "ClimbFenceFlopped", true)
    safeSetVar(shell, "ALifeActor", true)
end

function LivingWorldNPC.startNpcTallWallClimb(shell, dir, fromSq, toSq, climbId, edgeKey)
    if shell and rollNpcFenceWeightFailure(shell) then
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if md then markNpcFenceWeightFailure(shell, md) end
        return true
    end
    return startScriptedTraversal(shell, dir, fromSq, toSq, {
        kind = "wall",
        poseMode = "climb_wall",
        startVar = "ALifeClimbWallStart",
        vaultVar = "ALifeClimbWallVault",
        startSound = "ClimbOverFenceHighStart",
        vaultSound = "ClimbOverFenceHighSuccess",
        finishSound = "LandHeavy",
        durationMs = 900,
        splitT = 0.44,
        midFrac = 0.38,
        climbId = climbId,
        edgeKey = edgeKey,
    })
end

function LivingWorldNPC.updateNpcTallWallClimb(shell)
    if not shell then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local wc = md and md.livingWallClimb or nil
    if type(wc) ~= "table" then
        syncLowClimbCompletion(shell)
        return false
    end

    local startVar = wc.startVar or "ALifeClimbWallStart"
    local vaultVar = wc.vaultVar or "ALifeClimbWallVault"

    if shell:isDead() then
        md.livingWallClimb = nil
        safeSetVar(shell, startVar, false)
        safeSetVar(shell, vaultVar, false)
        ActorLib.clearPoseLock(shell)
        return false
    end

    local elapsed = math.max(0, getNowMs() - (wc.startMs or 0))
    local dur = math.max(350, tonumber(wc.durationMs) or 900)
    local t = math.min(1.0, elapsed / dur)
    local splitT = tonumber(wc.splitT) or 0.44
    local midFrac = tonumber(wc.midFrac) or 0.38

    if t < splitT then
        local subT = t / splitT
        local edgeX = wc.startX + (wc.endX - wc.startX) * (midFrac * subT)
        local edgeY = wc.startY + (wc.endY - wc.startY) * (midFrac * subT)
        ActorLib.setPositionImmediate(shell, edgeX, edgeY, wc.z)
        safeSetVar(shell, startVar, true)
        safeSetVar(shell, vaultVar, false)
    elseif t < 1.0 then
        if not wc.playedVaultSound then
            wc.playedVaultSound = true
            if wc.vaultSound and type(shell.playSound) == "function" then
                pcall(shell.playSound, shell, wc.vaultSound)
            end
        end
        local subT = (t - splitT) / math.max(0.05, 1.0 - splitT)
        local curX = wc.startX + (wc.endX - wc.startX) * (midFrac + (1.0 - midFrac) * subT)
        local curY = wc.startY + (wc.endY - wc.startY) * (midFrac + (1.0 - midFrac) * subT)
        ActorLib.setPositionImmediate(shell, curX, curY, wc.z)
        safeSetVar(shell, startVar, false)
        safeSetVar(shell, vaultVar, true)
    else
        md.livingWallClimb = nil
        md.lastTargetX = nil
        md.lastTargetY = nil
        md.lastTargetZ = nil
        md.stuckTicks = 0
        md.livingDoorDetour = nil
        md.livingWindowSteerUntilMs = nil
        safeSetVar(shell, startVar, false)
        safeSetVar(shell, vaultVar, false)
        ActorLib.clearPoseLock(shell, wc.endX, wc.endY, wc.z)
        markClimbCompleted(shell, wc.climbId, wc.edgeKey)
        pcall(function()
            if wc.finishSound and type(shell.playSound) == "function" then
                shell:playSound(wc.finishSound)
            end
        end)
        ActorLib.exitActionStateToIdle(shell)
        return false
    end

    if wc.dir then
        ActorLib.faceDirectionImmediate(shell, wc.dir)
    end
    safeSetVar(shell, "ALifeActor", true)
    safeSetVar(shell, "bMoving", false)
    safeSetVar(shell, "bPathfind", false)
    return true
end

local function startNpcLowFenceClimb(shell, dir, fromSq, toSq, climbId, edgeKey)
    if not shell or shell:isDead() or not dir or not fromSq then return false end
    local md = shell.getModData and shell:getModData() or nil
    if not md then return false end
    if getNowMs() < (md.livingFenceCooldownUntilMs or 0) then return false end
    if type(shell.climbOverFence) ~= "function" then return false end

    ActorLib.cancelMove(shell)
    ActorLib.clearPoseLock(shell)
    ActorLib.faceDirectionImmediate(shell, dir)
    safeSetVar(shell, "ClimbFenceOutcome", "success")
    safeSetVar(shell, "FenceLungeX", 0.0)
    safeSetVar(shell, "FenceLungeY", 0.0)

    local destX = toSq and (toSq:getX() + 0.5) or nil
    local destY = toSq and (toSq:getY() + 0.5) or nil
    md.livingActiveLowClimb = {
        climbId = climbId,
        edgeKey = edgeKey,
        endX = destX,
        endY = destY,
        dir = dir,
        startedMs = getNowMs(),
    }

    local callOk = pcall(function()
        shell:climbOverFence(dir)
    end)
    if callOk then
        return true
    end
    md.livingActiveLowClimb = nil
    return false
end

local function startNpcWindowClimb(shell, climb, fromSq, toSq)
    if not shell or shell:isDead() or not climb or not climb.isWindow or not fromSq or not toSq then return false end
    local md = shell.getModData and shell:getModData() or nil
    if not md then return false end
    if type(md.livingWallClimb) == "table" then return true end
    local now = getNowMs()
    if now < (md.livingFenceCooldownUntilMs or 0) then return false end

    local win, hasWin = ActorLib.getWindowBetween(fromSq, toSq)
    if not hasWin then return false end

    -- Se outro personagem estiver atravessando essa janela, espera o estado nativo liberar a passagem
    if win then
        local busy = false
        pcall(function()
            if type(win.getFirstCharacterClimbingThrough) == "function" then
                local other = win:getFirstCharacterClimbingThrough()
                if other and other ~= shell then
                    busy = true
                end
            end
        end)
        if busy then
            ActorLib.cancelMove(shell)
            return true
        end
    end

    local isNS = ((fromSq:getX() or 0) == (toSq:getX() or 0))
    local canClimb = false
    pcall(function()
        if win and type(instanceof) == "function" and instanceof(win, "IsoWindow") then
            if type(win.isBarricaded) == "function" and win:isBarricaded() == true then return end
            if type(win.isPermaLocked) == "function" and win:isPermaLocked() == true then return end
            if type(win.IsOpen) == "function" and not win:IsOpen() then
                if type(win.isLocked) == "function" and win:isLocked() == true then return end
                if type(win.ToggleWindow) == "function" then
                    pcall(win.ToggleWindow, win, shell)
                end
            end
            if type(win.canClimbThrough) == "function" and win:canClimbThrough(shell) == true then
                canClimb = true
            end
        elseif win and type(win.canClimbThrough) == "function" then
            if type(win.isBarricaded) == "function" and win:isBarricaded() == true then return end
            if win:canClimbThrough(shell) == true then
                canClimb = true
            end
        else
            -- Parede queimada com formato de janela ou moldura IsoObject (sem classe IsoWindow)
            local blocked = (type(fromSq.isWindowBlockedTo) == "function" and fromSq:isWindowBlockedTo(toSq) == true)
                or (type(toSq.isWindowBlockedTo) == "function" and toSq:isWindowBlockedTo(fromSq) == true)
            if blocked then return end
            if win and IsoWindowFrame and type(IsoWindowFrame.canClimbThrough) == "function" then
                if IsoWindowFrame.canClimbThrough(win, shell) == true then
                    canClimb = true
                    return
                end
            end
            if IsoWindow and type(IsoWindow.canClimbThroughHelper) == "function" then
                if IsoWindow.canClimbThroughHelper(shell, fromSq, toSq, isNS) == true then
                    canClimb = true
                end
            elseif not (toSq.isSolid and toSq:isSolid()) then
                canClimb = true
            end
        end
    end)
    if not canClimb then return false end

    if not win then
        return startScriptedTraversal(shell, climb.dir, fromSq, toSq, {
            kind = "window",
            poseMode = "climb_window",
            startVar = "ALifeClimbWindowStart",
            vaultVar = "ALifeClimbWindowEnd",
            startSound = "ClimbThroughWindow",
            finishSound = "LandLight",
            durationMs = 1150,
            splitT = 0.48,
            midFrac = 0.42,
            climbId = climb.id,
        })
    end

    local frameObject = false
    pcall(function()
        frameObject = IsoWindowFrame ~= nil and type(instanceof) == "function" and instanceof(win, "IsoWindowFrame")
    end)
    local activeWin = {
        climbId = climb.id,
        startedMs = now,
        fromX = fromSq:getX() + 0.5,
        fromY = fromSq:getY() + 0.5,
    }
    md.livingActiveWindowClimb = activeWin

    local callOk = pcall(function()
        if frameObject and type(shell.climbThroughWindowFrame) == "function" then
            shell:climbThroughWindowFrame(win)
        elseif type(shell.climbThroughWindow) == "function" then
            shell:climbThroughWindow(win)
        else
            error("Native window traversal is unavailable")
        end
    end)
    if callOk then
        return true
    end

    md.livingActiveWindowClimb = nil
    return startScriptedTraversal(shell, climb.dir, fromSq, toSq, {
        kind = "window",
        poseMode = "climb_window",
        startVar = "ALifeClimbWindowStart",
        vaultVar = "ALifeClimbWindowEnd",
        startSound = "ClimbThroughWindow",
        finishSound = "LandLight",
        durationMs = 1150,
        splitT = 0.48,
        midFrac = 0.42,
        climbId = climb.id,
    })
end

local function canCrossBarrierAtSquare(shell, sq, dir, allowPlayerWallFlag)
    if not sq or not dir then return false, nil, false end
    local adj = sq.getAdjacentSquare and sq:getAdjacentSquare(dir) or nil
    if not adj then return false, nil, false end

    -- Janelas e portas jamais podem ser confundidas com cercas ou muros escalaveis
    if ActorLib.hasWindowBetween(sq, adj) or ActorLib.getDoorBetween(sq, adj) ~= nil then
        return false, nil, false
    end

    local okLow = ActorLib.isLowFenceEdge(sq, dir)
    if okLow then
        return true, adj, false
    end

    if ActorLib.canClimbOverWall(shell, dir) then
        return true, adj, true
    end

    if isTallWallHoppableTo(sq, dir, adj, allowPlayerWallFlag == true) then
        return true, adj, true
    end

    if allowPlayerWallFlag == true and isEdgeBlockedBetween(sq, adj) and not adj:isSolid() and not adj:isSolidTrans() then
        return true, adj, true
    end

    return false, nil, false
end

local function findPendingClimbForNpc(shell, cX, cY, cZ, pX, pY, pZ)
    local md = shell.getModData and shell:getModData() or nil
    local completed = md and md.livingCompletedClimbIds or nil
    local hist = LivingWorldNPC._playerClimbHistory
    if not hist or #hist == 0 then return nil end

    local now = getNowMs()
    local floorZ = math.floor((cZ or 0) + 0.5)
    local floorPZ = math.floor((pZ or 0) + 0.5)

    for i = 1, #hist do
        local climb = hist[i]
        if climb and (now - (climb.ts or 0)) <= CLIMB_HISTORY_TTL_MS and climb.z == floorZ then
            if not (completed and completed[climb.id]) then
                local npcSigned = getClimbSignedProgress(cX, cY, climb)
                local playerSigned = getClimbSignedProgress(pX, pY, climb)

                if npcSigned >= 0.05 then
                    -- NPC ja esta do lado de destino desse obstaculo: marca como concluido (anti-loop absoluto)
                    if md then
                        md.livingCompletedClimbIds = md.livingCompletedClimbIds or {}
                        md.livingCompletedClimbIds[climb.id] = now
                    end
                elseif floorZ == floorPZ and playerSigned < -0.35 then
                    -- Jogador voltou para o mesmo lado que o NPC: ignora este pulo antigo
                    if md then
                        md.livingCompletedClimbIds = md.livingCompletedClimbIds or {}
                        md.livingCompletedClimbIds[climb.id] = now
                    end
                else
                    local d = ActorLib.dist2D(cX, cY, climb.x, climb.y)
                    if d <= 26.0 then
                        return climb
                    end
                end
            end
        end
    end
    return nil
end

local function findDirectBlockingEdgeToward(shell, sq, dx, dy)
    if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then
        return nil, nil, false
    end
    local candidates = {}
    if math.abs(dx) >= math.abs(dy) then
        table.insert(candidates, (dx >= 0) and IsoDirections.E or IsoDirections.W)
        if math.abs(dy) > 0.35 then
            table.insert(candidates, (dy >= 0) and IsoDirections.S or IsoDirections.N)
        end
    else
        table.insert(candidates, (dy >= 0) and IsoDirections.S or IsoDirections.N)
        if math.abs(dx) > 0.35 then
            table.insert(candidates, (dx >= 0) and IsoDirections.E or IsoDirections.W)
        end
    end

    for _, dir in ipairs(candidates) do
        local okCross, adj, isTall = canCrossBarrierAtSquare(shell, sq, dir, false)
        if okCross and adj then
            return dir, adj, isTall
        end
    end
    return nil, nil, false
end

local function tryHopFenceTowardPlayer(shell, pX, pY, pZ)
    if not shell or shell:isDead() then return false end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then return true end
    local md = shell.getModData and shell:getModData() or nil
    local now = getNowMs()
    if md and now < (md.livingFenceCooldownUntilMs or 0) then
        return false
    end

    local cX, cY = shell:getX(), shell:getY()
    local cZ = math.floor((shell:getZ() or 0) + 0.5)
    local fpZ = math.floor((pZ or 0) + 0.5)
    if cZ ~= fpZ then return false end

    local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
        or (type(shell.getSquare) == "function" and shell:getSquare())
    if not sq then return false end

    -- 1. Pulo pendente registrado pelo jogador: garante que TODOS os NPCs (inclusive o 2o/3o)
    -- atravessem na mesma direcao; para janelas, exige que o jogador tenha pulado a janela e prefere porta se existir
    local climb = findPendingClimbForNpc(shell, cX, cY, cZ, pX, pY, pZ)
    if climb and climb.dir then
        local npcSigned, lateral = getClimbSignedProgress(cX, cY, climb)
        if climb.isWindow == true then
            local doorDetour = findPreferredDoorWaypoint(shell, pX, pY, cZ, 11)
            if doorDetour then
                local winTotal = ActorLib.dist2D(cX, cY, climb.x, climb.y)
                    + ActorLib.dist2D(climb.destX or climb.x, climb.destY or climb.y, pX, pY)
                if doorDetour.score <= winTotal + 3.5 then
                    if md then md.livingDoorDetour = doorDetour end
                    return false
                end
            end
            if npcSigned < 0.05 and npcSigned >= -1.20 and lateral <= 1.25 then
                local dEntry = ActorLib.dist2D(cX, cY, climb.x, climb.y)
                local onEntryTile = (sq:getX() == math.floor(climb.x) and sq:getY() == math.floor(climb.y))
                if onEntryTile or dEntry <= 1.15 then
                    local cell = (type(getCell) == "function") and getCell() or nil
                    local entrySq = cell and cell:getGridSquare(math.floor(climb.x), math.floor(climb.y), cZ) or sq
                    local destSq = entrySq and entrySq.getAdjacentSquare and entrySq:getAdjacentSquare(climb.dir) or nil
                    if entrySq and destSq then
                        return startNpcWindowClimb(shell, climb, entrySq, destSq)
                    end
                end
            end
        elseif npcSigned < 0.02 and npcSigned >= -0.98 and lateral <= 2.5 then
            -- Tenta primeiro atravessar direto da propria casa atual do NPC (evita 2 NPCs entalarem no mesmo quadrado)
            local canSelf, selfAdj, selfTall = canCrossBarrierAtSquare(shell, sq, climb.dir, climb.isTallWall == true)
            if canSelf and selfAdj then
                if selfTall then
                    return LivingWorldNPC.startNpcTallWallClimb(shell, climb.dir, sq, selfAdj, climb.id)
                else
                    return startNpcLowFenceClimb(shell, climb.dir, sq, selfAdj, climb.id)
                end
            end

            -- Caso o NPC esteja muito proximo do ponto exato de entrada do jogador, usa entrySq
            local dEntry = ActorLib.dist2D(cX, cY, climb.x, climb.y)
            if dEntry <= 0.95 then
                local cell = (type(getCell) == "function") and getCell() or nil
                local entrySq = cell and cell:getGridSquare(math.floor(climb.x), math.floor(climb.y), cZ) or sq
                local okEntry, entryAdj, entryTall = canCrossBarrierAtSquare(shell, entrySq, climb.dir, climb.isTallWall == true)
                if okEntry and entryAdj then
                    if entryTall then
                        return LivingWorldNPC.startNpcTallWallClimb(shell, climb.dir, entrySq, entryAdj, climb.id)
                    else
                        return startNpcLowFenceClimb(shell, climb.dir, entrySq, entryAdj, climb.id)
                    end
                end
            end
        end
    end

    -- 2. Deteccao direta de cerca/muro bloqueando o caminho em direcao ao jogador (sem voltar para tras)
    local hopDir, hopAdj, isTall = findDirectBlockingEdgeToward(shell, sq, pX - cX, pY - cY)
    if hopDir and hopAdj then
        local dirName = ActorLib.dirToName(hopDir) or ""
        local revName = ActorLib.cardinalOpposite(dirName)
        local edgeKey = tostring(sq:getX()) .. ":" .. tostring(sq:getY()) .. ":" .. tostring(cZ) .. ":" .. dirName
        local revAdjKey = tostring(hopAdj:getX()) .. ":" .. tostring(hopAdj:getY()) .. ":" .. tostring(cZ) .. ":" .. revName
        local lastKey = md and md.livingLastDirectEdgeKey or nil
        local lastMs = (md and md.livingLastDirectEdgeMs) or 0
        -- Bloqueia atravessar de volta na mesma cerca/muro por 4s para nao ficar indo e voltando em loop
        if (lastKey == revAdjKey or lastKey == edgeKey) and (now - lastMs) < 4000 then
            return false
        end
        if isTall then
            return LivingWorldNPC.startNpcTallWallClimb(shell, hopDir, sq, hopAdj, nil, edgeKey)
        else
            return startNpcLowFenceClimb(shell, hopDir, sq, hopAdj, nil, edgeKey)
        end
    end

    return false
end

local FOLLOW_TRAIL_TTL_MS = 9000
local FOLLOW_TRAIL_MIN_SAMPLE_MS = 200
local FOLLOW_TRAIL_MAX_SAMPLES = 80

LivingWorldNPC._playerFollowTrail = LivingWorldNPC._playerFollowTrail or {}
LivingWorldNPC._nextPlayerFollowTrailId = LivingWorldNPC._nextPlayerFollowTrailId or 0

function LivingWorldNPC.recordPlayerFollowTrail(player)
    if not player or type(player.getX) ~= "function" or type(player.getY) ~= "function" or type(player.getZ) ~= "function" then
        return false
    end
    local now = getNowMs()
    if now - (tonumber(LivingWorldNPC._lastPlayerFollowTrailSampleMs) or 0) < FOLLOW_TRAIL_MIN_SAMPLE_MS then
        return false
    end
    local x, y, z = player:getX(), player:getY(), math.floor((player:getZ() or 0) + 0.5)
    local trail = LivingWorldNPC._playerFollowTrail
    local last = trail[#trail]
    if last and last.z == z then
        local moved = ActorLib.dist2D(x, y, last.x, last.y)
        if moved < 0.35 and now - (tonumber(last.ts) or now) < 900 then return false end
    end

    LivingWorldNPC._nextPlayerFollowTrailId = (LivingWorldNPC._nextPlayerFollowTrailId or 0) + 1
    table.insert(trail, {
        id = LivingWorldNPC._nextPlayerFollowTrailId,
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = z,
        ts = now,
    })
    LivingWorldNPC._lastPlayerFollowTrailSampleMs = now
    while #trail > FOLLOW_TRAIL_MAX_SAMPLES or (#trail > 0 and now - (tonumber(trail[1].ts) or now) > FOLLOW_TRAIL_TTL_MS) do
        table.remove(trail, 1)
    end
    return true
end

local function followTrailDistance(x, y, z, point)
    local dx, dy = x - point.x, y - point.y
    local dz = (tonumber(z) or 0) - (tonumber(point.z) or 0)
    return math.sqrt(dx * dx + dy * dy + (dz * 2.5) * (dz * 2.5))
end

local function getFollowTrailWaypoint(shell, md)
    local trail = LivingWorldNPC._playerFollowTrail
    if type(trail) ~= "table" or #trail == 0 or not md then return nil end
    local x, y, z = shell:getX(), shell:getY(), math.floor((shell:getZ() or 0) + 0.5)
    local cursor = tonumber(md.livingFollowTrailCursorId)
    local index = nil
    if cursor then
        for i = 1, #trail do
            if (tonumber(trail[i].id) or 0) >= cursor then index = i break end
        end
    end

    if not index then
        local bestIndex, bestDistance = nil, math.huge
        for i = 1, #trail do
            local distance = followTrailDistance(x, y, z, trail[i])
            if distance < bestDistance then
                bestIndex, bestDistance = i, distance
            end
        end
        if not bestIndex then return nil end
        local firstNearIndex = bestIndex
        local threshold = bestDistance + 0.85
        for i = 1, bestIndex do
            if followTrailDistance(x, y, z, trail[i]) <= threshold then
                firstNearIndex = i
                break
            end
        end
        index = firstNearIndex
    end

    while index < #trail and followTrailDistance(x, y, z, trail[index]) <= 0.95 do
        index = index + 1
    end
    local waypoint = trail[index]
    if not waypoint then return nil end
    md.livingFollowTrailCursorId = waypoint.id
    if followTrailDistance(x, y, z, waypoint) <= 0.95 and index == #trail then return nil end
    return waypoint
end

function LivingWorldNPC.stepFollowTowardPlayer(shell, p, followDist, isRunning, offsetIdx, isSprinting, canRun)
    if not shell or shell:isDead() or not p then return end
    syncLowClimbCompletion(shell)
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
        LivingWorldNPC.maintainHumanPosture(shell, true, false, false)
        return
    end
    if ActorLib and ActorLib.isPoseLocked(shell) then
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

    local sId = md and md.livingSurvivorId or nil
    local allowRun = (canRun ~= false) and not (sId and type(LivingWorldNPC.isNpcOverloaded) == "function" and LivingWorldNPC.isNpcOverloaded(shell, sId))
    local pRunning = (type(p.isRunning) == "function" and p:isRunning() == true)
    local pSprinting = (type(p.isSprinting) == "function" and p:isSprinting() == true) or (isSprinting == true)
    local pMovingFast = pRunning or pSprinting or (isRunning == true)
    local pWalking = (type(p.isPlayerMoving) == "function" and p:isPlayerMoving() == true) or false
    local baseFollowDist = tonumber(followDist) or 2.2
    local effectiveFollowDist = pMovingFast and math.min(baseFollowDist, 1.35 + ((offsetIdx or 1) - 1) * 0.25) or baseFollowDist
    local wantSprint = allowRun and (pSprinting or dist > 12.0)
    local wantRun = allowRun and (pMovingFast or dist > 3.5)

    if md then
        if wantRun and dist > 5.0 then
            md.livingFollowCatchupMul = math.min(1.08, 1.0 + ((dist - 5.0) * 0.01))
        else
            md.livingFollowCatchupMul = 1.0
        end
    end

    if dist > effectiveFollowDist or (pMovingFast and (pWalking or pRunning or pSprinting) and dist > 1.05) or dZ >= 0.8 then
        if tryHopFenceTowardPlayer(shell, pX, pY, pZ) then
            LivingWorldNPC.maintainHumanPosture(shell, true, false, false)
            return
        end

        local targetX, targetY, targetZ = pX, pY, pZ
        local usedLeadTarget = false
        if (pRunning or pSprinting or isRunning == true) and dZ < 0.8 then
            local fx, fy = nil, nil
            pcall(function()
                if type(p.getForwardDirection) == "function" then
                    local fwd = p:getForwardDirection()
                    if fwd and fwd.getX and fwd.getY then
                        fx, fy = tonumber(fwd:getX()), tonumber(fwd:getY())
                    end
                elseif type(p.getLookAngleRadians) == "function" then
                    local ang = tonumber(p:getLookAngleRadians())
                    if ang then
                        fx, fy = math.cos(ang), math.sin(ang)
                    end
                end
            end)
            if (not fx or not fy or (fx * fx + fy * fy) < 0.01) and dist > 0.01 then
                fx, fy = dx / dist, dy / dist
            end
            if fx and fy then
                local fLen = math.sqrt(fx * fx + fy * fy)
                if fLen > 0.01 then
                    fx, fy = fx / fLen, fy / fLen
                    local sideSign = (((offsetIdx or 1) % 2) == 0) and -1 or 1
                    local perpX, perpY = -fy * sideSign, fx * sideSign
                    local sideOffset = 1.2 + math.floor(((offsetIdx or 1) - 1) / 2) * 0.65
                    local leadDist = (pSprinting or dist > 6.5) and 5.2 or 4.0
                    local candX = pX + fx * leadDist + perpX * sideOffset
                    local candY = pY + fy * leadDist + perpY * sideOffset
                    local cell = type(getCell) == "function" and getCell() or nil
                    local fz = math.floor((tonumber(pZ) or 0) + 0.5)
                    local candSq = cell and cell:getGridSquare(math.floor(candX), math.floor(candY), fz) or nil
                    local npcSq = cell and cell:getGridSquare(math.floor(cX), math.floor(cY), math.floor((tonumber(cZ) or 0) + 0.5)) or nil
                    local candClear = candSq
                        and LivingWorldNPC.isStandableSquare(candSq)
                        and (not hasWindowEdgeOnStraightRay(cX, cY, candX, candY, fz))
                        and (not npcSq or npcSq == candSq or type(npcSq.isBlockedTo) ~= "function" or not npcSq:isBlockedTo(candSq))
                    if candClear then
                        targetX, targetY, targetZ = candX, candY, pZ
                        usedLeadTarget = true
                    end
                end
            end
        end

        if not usedLeadTarget then
            local targetGap = pMovingFast and 0.70 or math.max(1.0, baseFollowDist - 0.65)
            if dist > 0.01 then
                targetX = pX + ((cX - pX) / dist) * targetGap
                targetY = pY + ((cY - pY) / dist) * targetGap
            end
        end

        local pendingClimb = findPendingClimbForNpc(shell, cX, cY, math.floor((cZ or 0) + 0.5), pX, pY, pZ)
        if pendingClimb then
            local dNpcToClimb = ActorLib.dist2D(cX, cY, pendingClimb.x, pendingClimb.y)
            local dPlayerFromClimb = ActorLib.dist2D(pX, pY, pendingClimb.x, pendingClimb.y)
            local npcSigned = getClimbSignedProgress(cX, cY, pendingClimb)
            if npcSigned < 0.05 and dPlayerFromClimb <= 25.0 and (pendingClimb.isWindow == true or dNpcToClimb > 0.65) then
                if pendingClimb.isWindow == true and md then
                    md.livingAllowWindowClimbUntilMs = getNowMs() + 900
                end
                -- Janela ocupa 1 tile exato (nao aplica deslocamento lateral); cercas espalham por offsetIdx
                local latStep = ((not pendingClimb.isWindow) and (offsetIdx or 1) > 1) and (((offsetIdx % 2 == 0) and 0.65 or -0.65)) or 0
                local tx = pendingClimb.x + (-(pendingClimb.vy or 0) * latStep)
                local ty = pendingClimb.y + ((pendingClimb.vx or 0) * latStep)
                targetX, targetY, targetZ = tx, ty, pendingClimb.z
            end
        end

        LivingWorldNPC.tryOpenDoorAhead(shell, targetX, targetY, true)
        local moveAccepted = LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, wantRun, wantSprint)
        if not moveAccepted and md then
            local waypoint = getFollowTrailWaypoint(shell, md)
            if waypoint then
                local startedTrailClimb = tryHopFenceTowardPlayer(shell, waypoint.x, waypoint.y, waypoint.z)
                if startedTrailClimb then
                    LivingWorldNPC.maintainHumanPosture(shell, true, false, false)
                else
                    LivingWorldNPC.tryOpenDoorAhead(shell, waypoint.x, waypoint.y, true)
                    LivingWorldNPC.issueMove(shell, waypoint.x, waypoint.y, waypoint.z, wantRun, wantSprint)
                end
            end
        end

        local onStairs = LivingWorldNPC.isOnStairs(shell)
        if not onStairs and dZ < 0.5 and dist <= 2.8 and type(shell.faceThisObject) == "function" then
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
        if md then
            md.stuckTicks = 0
            -- Quando o NPC alcança a distância de acompanhamento, a próxima
            -- perseguição deve escolher a trilha recente novamente.
            md.livingFollowTrailCursorId = nil
        end
        if type(shell.faceThisObject) == "function" then pcall(shell.faceThisObject, shell, p) end
    end
end

-- =========================================================================
-- VEICULOS: DELEGADO AO MODULO LivingNpcVehicle (2-PORTAS / NUNCA MOTORISTA)
-- =========================================================================

function LivingWorldNPC.setFollowOrder(survivorId, shouldFollow)
    if not survivorId then return false end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local curAction = (type(LivingWorldNPC.getNpcActiveAction) == "function")
        and LivingWorldNPC.getNpcActiveAction(survivorId) or "none"
    local normalized = shouldFollow and "Seguindo" or "Aguardando"

    if type(LivingWorldNPC.setNpcAction) == "function" then
        if shouldFollow then
            local nextFollowAction = (curAction == "follow_fear" or (s and s.fearZombies == true))
                and "follow_fear" or "follow"
            LivingWorldNPC.setNpcAction(survivorId, nextFollowAction, { silent = true })
        elseif curAction == "follow" or curAction == "follow_fear" then
            LivingWorldNPC.setNpcAction(survivorId, "none", { silent = true })
        elseif s then
            s.order = "Aguardando"
            LivingSurvivorData.syncToSave(s)
        end
    elseif s then
        s.order = normalized
        LivingSurvivorData.syncToSave(s)
    end

    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    local st = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if char and not char:isDead() then
        local md = type(char.getModData) == "function" and char:getModData() or nil
        if normalized == "Seguindo" then
            if p then
                if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, p) end
                LivingWorldNPC.issueMove(char, p:getX(), p:getY(), p:getZ(), false)
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Seguindo voce.")
        else
            if type(LivingWorldNPC.exitNpcFromVehicle) == "function" and ((st and st.inVehicle) or (char.getVehicle and char:getVehicle())) then
                LivingWorldNPC.exitNpcFromVehicle(char, survivorId, p, 1)
            end
            LivingWorldNPC.stopMove(char)
            if md then
                md.anchorX = char:getX()
                md.anchorY = char:getY()
                md.anchorZ = char:getZ()
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Esperando aqui.")
        end
    end
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end

LivingWorldNPC.FOLLOW_TOGGLE_KEY = LivingKeybinds.getKeyCode("follow")

function LivingWorldNPC.toggleFollowOrderShortcut()
    local targetIds = {}

    -- 1. Se o jogador estiver olhando diretamente para um NPC em primeira pessoa (Viewpoint), alterna esse NPC
    if LivingViewpointHUD and type(LivingViewpointHUD.getTargetedNpcId) == "function" then
        local targeted = LivingViewpointHUD.getTargetedNpcId()
        if targeted then
            targetIds = { targeted }
        end
    end

    -- 2. Se houver janela "Inspecionar NPC" aberta, alterna o NPC da janela em foco
    if #targetIds == 0 and LivingNpcDetailsUI and LivingNpcDetailsUI.window
        and type(LivingNpcDetailsUI.window.getIsVisible) == "function"
        and LivingNpcDetailsUI.window:getIsVisible() == true
        and LivingNpcDetailsUI.window.npcId then
        targetIds = { LivingNpcDetailsUI.window.npcId }
    end

    -- 3. Caso contrario, alterna todos os NPCs vivos spawnados no mapa
    if #targetIds == 0 then
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            local ch = LivingWorldNPC.findExistingCompanion(npc.id)
            if ch and not ch:isDead() then
                table.insert(targetIds, npc.id)
            end
        end
    end

    if #targetIds == 0 then
        local p = type(getPlayer) == "function" and getPlayer() or nil
        if p and type(p.Say) == "function" then
            pcall(p.Say, p, "Nenhum NPC ativo para alternar Seguir. Abra a lista de NPCs com [" .. LivingKeybinds.getKeyLabel("openNpcList") .. "].")
        end
        return false
    end

    local nextFollow = false
    for _, id in ipairs(targetIds) do
        local s = LivingSurvivorData.getOrCreateSurvivor(id)
        if not s or s.order ~= "Seguindo" then
            nextFollow = true
            break
        end
    end

    for _, id in ipairs(targetIds) do
        LivingWorldNPC.setFollowOrder(id, nextFollow)
    end

    local p = type(getPlayer) == "function" and getPlayer() or nil
    if p and type(p.Say) == "function" then
        local keyLabel = LivingKeybinds.getKeyLabel("follow")
        local message = nextFollow
            and ("NPCs: Seguir ATIVADO [" .. keyLabel .. "]")
            or ("NPCs: Seguir DESATIVADO [" .. keyLabel .. "]")
        pcall(p.Say, p, message)
    end
    return true
end

local function onFollowShortcutKeyPressed(key)
    LivingWorldNPC.FOLLOW_TOGGLE_KEY = LivingKeybinds.getKeyCode("follow") or LivingWorldNPC.FOLLOW_TOGGLE_KEY
    if key ~= LivingWorldNPC.FOLLOW_TOGGLE_KEY then return end
    if type(isGamePaused) == "function" then
        local ok, paused = pcall(isGamePaused)
        if ok and paused == true then return end
    end
    if type(MainScreen) == "table" and MainScreen.instance and MainScreen.instance.getIsVisible and MainScreen.instance:getIsVisible() then
        return
    end
    if type(getCore) == "function" and getCore() and type(getCore().isChatActive) == "function" then
        local okC, chat = pcall(getCore().isChatActive, getCore())
        if okC and chat == true then return end
    end
    LivingWorldNPC.toggleFollowOrderShortcut()
end

if not LivingWorldNPC._installedFollowShortcut and Events and Events.OnKeyPressed and type(Events.OnKeyPressed.Add) == "function" then
    LivingWorldNPC._installedFollowShortcut = true
    Events.OnKeyPressed.Add(onFollowShortcutKeyPressed)
end


return LivingWorldNPC
