--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcMapPrint.lua
    Descricao: Renderizador e exportador de mapa ortografico top-down centrado no NPC,
               lendo estritamente o andar atual (floorZ) do NPC e ignorando tetos/telhados.
               Exporta arquivo .bmp 24-bit em mod_storage via getFileOutput() e opcionalmente
               exibe pre-visualizacao ortografica em janela dentro do jogo.
--]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingNpcMapPrint = LivingNpcMapPrint or {}
LivingWorldNPC = LivingWorldNPC or {}
LivingNpcMapPrint._lastScenes = LivingNpcMapPrint._lastScenes or {}

local DEFAULT_RADIUS = 18       -- 37 x 37 tiles
local DEFAULT_TILE_PX = 12      -- 444 x 444 px (multiplo exato de 4)
local PREVIEW_TILE_PX = 10      -- 370 x 370 px na janela do jogo

local COLORS = {
    voidBg       = { 14, 16, 20 },
    grass        = { 58, 92, 48 },
    forest       = { 42, 74, 38 },
    dirt         = { 114, 92, 66 },
    gravel       = { 112, 114, 116 },
    road         = { 68, 72, 78 },
    sidewalk     = { 148, 150, 154 },
    water        = { 36, 98, 156 },
    floorWood    = { 136, 102, 68 },
    floorTile    = { 174, 178, 182 },
    floorCarpet  = { 116, 104, 128 },
    floorGarage  = { 104, 108, 112 },
    wall         = { 24, 24, 28 },
    fenceLow     = { 188, 142, 72 },
    fenceTall    = { 122, 108, 92 },
    doorOpen     = { 64, 224, 116 },
    doorClosed   = { 236, 178, 48 },
    doorLocked   = { 222, 56, 56 },
    winOpen      = { 86, 224, 255 },
    winClosed    = { 48, 146, 220 },
    winBlocked   = { 205, 62, 62 },
    stairs       = { 196, 158, 94 },
    tree         = { 26, 56, 24 },
    bed          = { 76, 96, 148 },
    chair        = { 164, 122, 72 },
    container    = { 186, 148, 86 },
    obstacle     = { 96, 98, 104 },
    vehicle      = { 64, 116, 168 },
    vehicleGlass = { 130, 194, 236 },
    corpse       = { 108, 108, 114 },
    zombie       = { 240, 48, 48 },
    zombieAggro  = { 255, 92, 64 },
    player       = { 255, 212, 48 },
    npcAlly      = { 54, 226, 122 },
    npcTarget    = { 48, 240, 255 },
    ring3m       = { 92, 188, 222 },
    white        = { 245, 248, 252 },
}

local function le16(n)
    local v = math.floor(n) % 65536
    return string.char(v % 256, math.floor(v / 256) % 256)
end

local function le32(n)
    local v = math.floor(n)
    if v < 0 then v = 0 end
    local b0 = v % 256
    v = math.floor(v / 256)
    local b1 = v % 256
    v = math.floor(v / 256)
    local b2 = v % 256
    v = math.floor(v / 256)
    local b3 = v % 256
    return string.char(b0, b1, b2, b3)
end

local function packBgr(rgb)
    return string.char(rgb[3], rgb[2], rgb[1])
end

local function getSpriteNameSafe(obj)
    if not obj then return "" end
    local name = ""
    pcall(function()
        local spr = type(obj.getSprite) == "function" and obj:getSprite() or nil
        if spr and type(spr.getName) == "function" then
            name = string.lower(tostring(spr:getName() or ""))
        elseif type(obj.getSpriteName) == "function" then
            name = string.lower(tostring(obj:getSpriteName() or ""))
        end
    end)
    return name
end

local function classifyFloorColor(sq, floorObj)
    if not sq then return COLORS.voidBg end

    local hasFloor = false
    pcall(function()
        hasFloor = (type(sq.TreatAsSolidFloor) == "function" and sq:TreatAsSolidFloor() == true)
            or (floorObj ~= nil)
    end)
    if not hasFloor then
        return COLORS.voidBg
    end

    local isWater = false
    pcall(function()
        isWater = (type(sq.getWater) == "function" and sq:getWater() ~= nil)
    end)
    local floorName = getSpriteNameSafe(floorObj)
    if isWater or string.find(floorName, "water", 1, true) then
        return COLORS.water
    end

    local zoneStr = ""
    pcall(function()
        if type(sq.getZoneType) == "function" then
            zoneStr = string.lower(tostring(sq:getZoneType() or ""))
        elseif type(sq.getZone) == "function" and sq:getZone() and sq:getZone().getType then
            zoneStr = string.lower(tostring(sq:getZone():getType() or ""))
        end
    end)

    local roomName = ""
    pcall(function()
        local rm = type(sq.getRoom) == "function" and sq:getRoom() or nil
        if rm and type(rm.getName) == "function" then
            roomName = string.lower(tostring(rm:getName() or ""))
        end
    end)

    if roomName ~= "" then
        if string.find(floorName, "carpet", 1, true) then
            return COLORS.floorCarpet
        elseif string.find(floorName, "tile", 1, true) or string.find(roomName, "kitchen", 1, true)
            or string.find(roomName, "bath", 1, true) then
            return COLORS.floorTile
        elseif string.find(floorName, "concrete", 1, true) or string.find(roomName, "garage", 1, true)
            or string.find(roomName, "storage", 1, true) then
            return COLORS.floorGarage
        elseif string.find(floorName, "wood", 1, true) or string.find(floorName, "plank", 1, true) then
            return COLORS.floorWood
        end
        return COLORS.floorWood
    end

    if string.find(floorName, "asphalt", 1, true) or string.find(floorName, "street", 1, true)
        or string.find(floorName, "road", 1, true) or string.find(zoneStr, "road", 1, true)
        or string.find(zoneStr, "highway", 1, true) then
        return COLORS.road
    elseif string.find(floorName, "sidewalk", 1, true) or string.find(floorName, "concrete", 1, true)
        or string.find(floorName, "pavement", 1, true) or string.find(floorName, "tile", 1, true) then
        return COLORS.sidewalk
    elseif string.find(floorName, "gravel", 1, true) then
        return COLORS.gravel
    elseif string.find(floorName, "dirt", 1, true) or string.find(floorName, "sand", 1, true)
        or string.find(zoneStr, "farm", 1, true) then
        return COLORS.dirt
    elseif string.find(floorName, "wood", 1, true) then
        return COLORS.floorWood
    elseif string.find(zoneStr, "forest", 1, true) or string.find(zoneStr, "deepforest", 1, true) then
        return COLORS.forest
    end

    return COLORS.grass
end

local function inspectDoorState(door)
    if not door then return nil end
    local isOpen, isLocked, isBarricaded = false, false, false
    pcall(function()
        if type(door.IsOpen) == "function" then isOpen = (door:IsOpen() == true) end
        if type(door.isLocked) == "function" then isLocked = (door:isLocked() == true) end
        if not isLocked and type(door.isLockedByKey) == "function" then
            isLocked = (door:isLockedByKey() == true)
        end
        if type(door.isBarricaded) == "function" then isBarricaded = (door:isBarricaded() == true) end
    end)
    if isBarricaded or isLocked then return "locked" end
    if isOpen then return "open" end
    return "closed"
end

local function inspectWindowState(win)
    if not win then return nil end
    local isOpen, isBroken, isBarricaded = false, false, false
    pcall(function()
        if type(win.IsOpen) == "function" then isOpen = (win:IsOpen() == true) end
        if type(win.isSmashed) == "function" then isBroken = (win:isSmashed() == true) end
        if type(win.isBarricaded) == "function" then isBarricaded = (win:isBarricaded() == true) end
    end)
    if isBarricaded then return "blocked" end
    if isOpen or isBroken then return "open" end
    return "closed"
end

local function hasPropFlag(props, flag)
    if not props or flag == nil then return false end
    local ok, res = pcall(props.has, props, flag)
    return ok and res == true
end

local function classifyEdgeOnSquare(sq, isNorthEdge)
    local edgeDoor, edgeWin, edgeWall, edgeFence = nil, nil, false, nil
    pcall(function()
        local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
        if objs and type(objs.size) == "function" then
            for i = 0, objs:size() - 1 do
                local obj = objs:get(i)
                if obj then
                    local props = type(obj.getProperties) == "function" and obj:getProperties() or nil
                    local fWall = IsoFlagType and (isNorthEdge and IsoFlagType.WallN or IsoFlagType.WallW)
                    local fWallTrans = IsoFlagType and (isNorthEdge and IsoFlagType.WallNTrans or IsoFlagType.WallWTrans)
                    local fDoor = IsoFlagType and (isNorthEdge and IsoFlagType.doorN or IsoFlagType.doorW)
                    local fDoorWall = IsoFlagType and (isNorthEdge and IsoFlagType.DoorWallN or IsoFlagType.DoorWallW)
                    local fWin = IsoFlagType and (isNorthEdge and IsoFlagType.windowN or IsoFlagType.windowW)
                    local fWinCap = IsoFlagType and (isNorthEdge and IsoFlagType.WindowN or IsoFlagType.WindowW)
                    local fHop = IsoFlagType and (isNorthEdge and IsoFlagType.HoppableN or IsoFlagType.HoppableW)
                    local fTallHop = IsoFlagType and (isNorthEdge and IsoFlagType.TallHoppableN or IsoFlagType.TallHoppableW)
                    local fCol = IsoFlagType and (isNorthEdge and IsoFlagType.collideN or IsoFlagType.collideW)

                    local matchesEdge = (hasPropFlag(props, fWall) or hasPropFlag(props, fWallTrans)
                        or hasPropFlag(props, fDoor) or hasPropFlag(props, fDoorWall)
                        or hasPropFlag(props, fWin) or hasPropFlag(props, fWinCap)
                        or hasPropFlag(props, fHop) or hasPropFlag(props, fTallHop)
                        or hasPropFlag(props, fCol))
                        or (type(obj.getNorth) == "function" and obj:getNorth() == isNorthEdge)

                    if matchesEdge then
                        local isDoor = (type(instanceof) == "function" and instanceof(obj, "IsoDoor"))
                            or (type(obj.isDoor) == "function" and obj:isDoor())
                        local isWin = (type(instanceof) == "function" and instanceof(obj, "IsoWindow"))
                        if isDoor then
                            edgeDoor = inspectDoorState(obj)
                        elseif isWin then
                            edgeWin = inspectWindowState(obj)
                        elseif hasPropFlag(props, fWin) or hasPropFlag(props, fWinCap) then
                            edgeWin = edgeWin or "open"
                        elseif hasPropFlag(props, fHop) then
                            local spName = getSpriteNameSafe(obj)
                            if string.find(spName, "window", 1, true) then
                                edgeWin = edgeWin or "open"
                            else
                                edgeFence = "low"
                            end
                        elseif hasPropFlag(props, fTallHop) then
                            edgeFence = "tall"
                        elseif hasPropFlag(props, fWall) or hasPropFlag(props, fWallTrans) or hasPropFlag(props, fDoorWall) then
                            local spName = getSpriteNameSafe(obj)
                            if string.find(spName, "fenc", 1, true) then
                                edgeFence = "tall"
                            else
                                edgeWall = true
                            end
                        end
                    end
                end
            end
        end
    end)
    return { door = edgeDoor, win = edgeWin, wall = edgeWall, fence = edgeFence }
end

local function classifyTileProp(sq)
    local propKind = nil
    pcall(function()
        if type(sq.HasTree) == "function" and sq:HasTree() == true then
            propKind = "tree"
            return
        end
        if type(sq.HasStairs) == "function" and sq:HasStairs() == true then
            propKind = "stairs"
            return
        end
        if type(sq.getVehicleContainer) == "function" and sq:getVehicleContainer() ~= nil then
            propKind = "vehicle"
            return
        end
        local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
        if objs and type(objs.size) == "function" then
            for i = 0, objs:size() - 1 do
                local obj = objs:get(i)
                if obj then
                    local props = type(obj.getProperties) == "function" and obj:getProperties() or nil
                    local isWallOrFloor = IsoFlagType and (
                        hasPropFlag(props, IsoFlagType.WallN)
                        or hasPropFlag(props, IsoFlagType.WallW)
                        or hasPropFlag(props, IsoFlagType.WallNW)
                        or hasPropFlag(props, IsoFlagType.solidfloor)
                    ) or false
                    local isDoor = (type(instanceof) == "function" and (instanceof(obj, "IsoDoor") or instanceof(obj, "IsoWindow") or instanceof(obj, "IsoCurtain")))
                    if (not isWallOrFloor) and (not isDoor) then
                        local bedFlag = (IsoFlagType and hasPropFlag(props, IsoFlagType.bed))
                            or (props and props.has and pcall(props.has, props, "IsBed") and props:has("IsBed"))
                        local sp = getSpriteNameSafe(obj)
                        local hasCont = (type(obj.getContainer) == "function" and obj:getContainer() ~= nil)
                        if bedFlag or string.find(sp, "bed", 1, true) then
                            propKind = "bed"
                            return
                        elseif string.find(sp, "chair", 1, true) or string.find(sp, "couch", 1, true)
                            or string.find(sp, "sofa", 1, true) or string.find(sp, "stool", 1, true) then
                            propKind = "chair"
                        elseif hasCont then
                            propKind = propKind or "container"
                        elseif type(sq.isSolid) == "function" and sq:isSolid() == true then
                            propKind = propKind or "obstacle"
                        end
                    end
                end
            end
        end
    end)
    return propKind
end

function LivingNpcMapPrint.captureSceneData(survivorId, opts)
    local npcId = survivorId
    local ch = npcId and LivingWorldNPC.findExistingCompanion(npcId) or nil
    if not ch or ch:isDead() then
        return nil, "NPC alvo nao esta ativo no mapa."
    end

    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then
        return nil, "IsoCell indisponivel."
    end

    local radius = math.max(8, math.min(28, math.floor(tonumber(opts and opts.radius) or DEFAULT_RADIUS)))
    local tilePx = math.max(8, math.min(16, math.floor(tonumber(opts and opts.tilePx) or DEFAULT_TILE_PX)))
    local sizeTiles = radius * 2 + 1

    local npcX = tonumber(ch:getX()) or 0
    local npcY = tonumber(ch:getY()) or 0
    local floorZ = math.floor((tonumber(ch:getZ()) or 0) + 0.5)
    local centerTileX = math.floor(npcX)
    local centerTileY = math.floor(npcY)
    local minTileX = centerTileX - radius
    local minTileY = centerTileY - radius
    local maxTileX = centerTileX + radius
    local maxTileY = centerTileY + radius

    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    local npcName = tostring((s and s.fullname) or npcId)

    -- Le estritamente o plano floorZ (z do NPC), ignorando qualquer teto/andar acima
    local tiles = {}
    local counts = { zombies = 0, npcs = 0, doors = 0, windows = 0, corpses = 0, vehicles = 0 }
    local seenVeh = {}

    for ty = 1, sizeTiles do
        local wy = minTileY + ty - 1
        local row = {}
        for tx = 1, sizeTiles do
            local wx = minTileX + tx - 1
            local sq = cell:getGridSquare(wx, wy, floorZ)
            local floorObj = sq and type(sq.getFloor) == "function" and sq:getFloor() or nil
            local floorColor = classifyFloorColor(sq, floorObj)
            local edgeN = sq and classifyEdgeOnSquare(sq, true) or { wall = false }
            local edgeW = sq and classifyEdgeOnSquare(sq, false) or { wall = false }
            local prop = sq and classifyTileProp(sq) or nil

            local hasCorpse = false
            if sq then
                pcall(function()
                    local db = type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
                    if db and type(db.size) == "function" and db:size() > 0 then
                        hasCorpse = true
                        counts.corpses = counts.corpses + db:size()
                    elseif type(sq.getDeadBody) == "function" and sq:getDeadBody() ~= nil then
                        hasCorpse = true
                        counts.corpses = counts.corpses + 1
                    end
                    local veh = type(sq.getVehicleContainer) == "function" and sq:getVehicleContainer() or nil
                    if veh and not seenVeh[veh] then
                        seenVeh[veh] = true
                        counts.vehicles = counts.vehicles + 1
                    end
                end)
            end

            if edgeN.door or edgeW.door then counts.doors = counts.doors + 1 end
            if edgeN.win or edgeW.win then counts.windows = counts.windows + 1 end

            row[tx] = {
                color = floorColor,
                edgeN = edgeN,
                edgeW = edgeW,
                prop = prop,
                hasCorpse = hasCorpse,
                sqExists = (sq ~= nil)
            }
        end
        tiles[ty] = row
    end

    local entities = {}
    local function addEntity(kind, entObj, label)
        if not entObj then return end
        local ex = tonumber(entObj:getX()) or 0
        local ey = tonumber(entObj:getY()) or 0
        local ez = math.floor((tonumber(entObj:getZ()) or 0) + 0.5)
        if ez ~= floorZ then return end
        if ex < minTileX or ex > (maxTileX + 1) or ey < minTileY or ey > (maxTileY + 1) then return end
        local ang = nil
        pcall(function()
            if type(entObj.getLookAngleRadians) == "function" then
                ang = tonumber(entObj:getLookAngleRadians())
            elseif type(entObj.getForwardDirection) == "function" and entObj:getForwardDirection() then
                local fd = entObj:getForwardDirection()
                if fd and type(fd.getDirection) == "function" then
                    ang = tonumber(fd:getDirection())
                end
            end
        end)
        local chasing = false
        if kind == "zombie" then
            pcall(function()
                chasing = (type(entObj.getTarget) == "function" and entObj:getTarget() ~= nil)
            end)
            counts.zombies = counts.zombies + 1
        elseif kind == "npc_ally" or kind == "npc_target" then
            counts.npcs = counts.npcs + 1
        end
        table.insert(entities, {
            kind = kind,
            x = ex,
            y = ey,
            angle = ang,
            chasing = chasing,
            label = label
        })
    end

    local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if p and not p:isDead() then
        addEntity("player", p, "Player")
    end

    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local other = LivingWorldNPC.findExistingCompanion(npc.id)
        if other and not other:isDead() then
            addEntity((other == ch) and "npc_target" or "npc_ally", other, npc.fullname)
        end
    end

    local zList = type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    if zList and type(zList.size) == "function" then
        for i = 0, zList:size() - 1 do
            local z = zList:get(i)
            if z and z ~= ch and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
                addEntity("zombie", z)
            end
        end
    end

    return {
        npcId = npcId,
        npcName = npcName,
        npcX = npcX,
        npcY = npcY,
        floorZ = floorZ,
        radius = radius,
        tilePx = tilePx,
        sizeTiles = sizeTiles,
        minTileX = minTileX,
        minTileY = minTileY,
        tiles = tiles,
        entities = entities,
        counts = counts,
        capturedAt = os.time and os.time() or 0
    }
end

local function edgeColorFor(edge)
    if not edge then return nil, 0 end
    if edge.door then
        if edge.door == "open" then return COLORS.doorOpen, 2
        elseif edge.door == "locked" then return COLORS.doorLocked, 3
        else return COLORS.doorClosed, 3 end
    elseif edge.win then
        if edge.win == "open" then return COLORS.winOpen, 2
        elseif edge.win == "blocked" then return COLORS.winBlocked, 3
        else return COLORS.winClosed, 2 end
    elseif edge.wall then
        return COLORS.wall, 2
    elseif edge.fence == "tall" then
        return COLORS.fenceTall, 2
    elseif edge.fence == "low" then
        return COLORS.fenceLow, 1
    end
    return nil, 0
end

local function paintRectInGrid(buf, imgW, imgH, x0, y0, rw, rh, bgrStr)
    local xStart = math.max(1, math.floor(x0))
    local xEnd = math.min(imgW, math.floor(x0 + rw - 1))
    local yStart = math.max(1, math.floor(y0))
    local yEnd = math.min(imgH, math.floor(y0 + rh - 1))
    if xStart > xEnd or yStart > yEnd then return end
    for py = yStart, yEnd do
        local rowOff = (py - 1) * imgW
        for px = xStart, xEnd do
            buf[rowOff + px] = bgrStr
        end
    end
end

local function paintCircleInGrid(buf, imgW, imgH, cx, cy, r, bgrStr)
    local rSq = r * r
    local xStart = math.max(1, math.floor(cx - r))
    local xEnd = math.min(imgW, math.ceil(cx + r))
    local yStart = math.max(1, math.floor(cy - r))
    local yEnd = math.min(imgH, math.ceil(cy + r))
    for py = yStart, yEnd do
        local dy = py - cy
        local rowOff = (py - 1) * imgW
        for px = xStart, xEnd do
            local dx = px - cx
            if (dx * dx + dy * dy) <= rSq then
                buf[rowOff + px] = bgrStr
            end
        end
    end
end

local function paintLineInGrid(buf, imgW, imgH, x1, y1, x2, y2, bgrStr)
    local steps = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1))))
    for s = 0, steps do
        local px = math.floor(x1 + (x2 - x1) * (s / steps) + 0.5)
        local py = math.floor(y1 + (y2 - y1) * (s / steps) + 0.5)
        if px >= 1 and px <= imgW and py >= 1 and py <= imgH then
            buf[(py - 1) * imgW + px] = bgrStr
        end
    end
end

function LivingNpcMapPrint.exportCaptureToBmp(scene, filename)
    if not scene or type(getFileOutput) ~= "function" then
        return false, "getFileOutput indisponivel."
    end

    local sizeTiles = scene.sizeTiles
    local tilePx = scene.tilePx
    local imgW = sizeTiles * tilePx
    local imgH = sizeTiles * tilePx
    local buf = {}

    local wallDark = packBgr(COLORS.wall)
    for ty = 1, sizeTiles do
        local rowTiles = scene.tiles[ty]
        local basePy = (ty - 1) * tilePx
        for tx = 1, sizeTiles do
            local t = rowTiles[tx]
            local basePx = (tx - 1) * tilePx
            local baseColor = t.color or COLORS.voidBg
            local bgrTile = packBgr(baseColor)
            local bgrGrid = packBgr({
                math.max(0, baseColor[1] - 10),
                math.max(0, baseColor[2] - 10),
                math.max(0, baseColor[3] - 10)
            })

            for py = 1, tilePx do
                local rowOff = (basePy + py - 1) * imgW + basePx
                for px = 1, tilePx do
                    buf[rowOff + px] = ((py == 1 or px == 1) and t.sqExists) and bgrGrid or bgrTile
                end
            end

            if t.prop == "tree" then
                paintCircleInGrid(buf, imgW, imgH, basePx + tilePx * 0.5 + 0.5, basePy + tilePx * 0.5 + 0.5, math.floor(tilePx * 0.36), packBgr(COLORS.tree))
            elseif t.prop == "stairs" then
                for sy = 2, tilePx - 2, 3 do
                    paintRectInGrid(buf, imgW, imgH, basePx + 3, basePy + sy, tilePx - 4, 2, packBgr(COLORS.stairs))
                end
            elseif t.prop == "vehicle" then
                paintRectInGrid(buf, imgW, imgH, basePx + 2, basePy + 2, tilePx - 2, tilePx - 2, packBgr(COLORS.vehicle))
            elseif t.prop == "bed" then
                paintRectInGrid(buf, imgW, imgH, basePx + 3, basePy + 3, tilePx - 4, tilePx - 4, packBgr(COLORS.bed))
            elseif t.prop == "chair" then
                paintRectInGrid(buf, imgW, imgH, basePx + 4, basePy + 4, tilePx - 6, tilePx - 6, packBgr(COLORS.chair))
            elseif t.prop == "container" then
                paintRectInGrid(buf, imgW, imgH, basePx + 3, basePy + 3, tilePx - 4, tilePx - 4, packBgr(COLORS.container))
            elseif t.prop == "obstacle" then
                paintRectInGrid(buf, imgW, imgH, basePx + 4, basePy + 4, tilePx - 6, tilePx - 6, packBgr(COLORS.obstacle))
            end

            if t.hasCorpse then
                local cStr = packBgr(COLORS.corpse)
                paintLineInGrid(buf, imgW, imgH, basePx + 3, basePy + 3, basePx + tilePx - 2, basePy + tilePx - 2, cStr)
                paintLineInGrid(buf, imgW, imgH, basePx + tilePx - 2, basePy + 3, basePx + 3, basePy + tilePx - 2, cStr)
            end

            local colN, thickN = edgeColorFor(t.edgeN)
            if colN and thickN > 0 then
                paintRectInGrid(buf, imgW, imgH, basePx + 1, basePy + 1, tilePx, thickN, packBgr(colN))
            end
            local colW, thickW = edgeColorFor(t.edgeW)
            if colW and thickW > 0 then
                paintRectInGrid(buf, imgW, imgH, basePx + 1, basePy + 1, thickW, tilePx, packBgr(colW))
            end
        end
    end

    -- Anel tatico sutil de 3 metros em volta do NPC central
    local targetCx = (scene.npcX - scene.minTileX) * tilePx + 1
    local targetCy = (scene.npcY - scene.minTileY) * tilePx + 1
    local ringR = 3.0 * tilePx
    local ringStr = packBgr(COLORS.ring3m)
    for deg = 0, 355, 6 do
        local rad = deg * math.pi / 180.0
        local rx = math.floor(targetCx + math.cos(rad) * ringR + 0.5)
        local ry = math.floor(targetCy + math.sin(rad) * ringR + 0.5)
        if rx >= 1 and rx <= imgW and ry >= 1 and ry <= imgH then
            buf[(ry - 1) * imgW + rx] = ringStr
        end
    end

    local whiteStr = packBgr(COLORS.white)
    for _, ent in ipairs(scene.entities or {}) do
        local ex = (ent.x - scene.minTileX) * tilePx + 1
        local ey = (ent.y - scene.minTileY) * tilePx + 1
        local col = COLORS.zombie
        local rad = 3
        if ent.kind == "npc_target" then
            col = COLORS.npcTarget
            rad = 5
            paintCircleInGrid(buf, imgW, imgH, ex, ey, rad + 1, wallDark)
        elseif ent.kind == "npc_ally" then
            col = COLORS.npcAlly
            rad = 4
            paintCircleInGrid(buf, imgW, imgH, ex, ey, rad + 1, wallDark)
        elseif ent.kind == "player" then
            col = COLORS.player
            rad = 4
            paintCircleInGrid(buf, imgW, imgH, ex, ey, rad + 1, wallDark)
        elseif ent.chasing then
            col = COLORS.zombieAggro
        end
        paintCircleInGrid(buf, imgW, imgH, ex, ey, rad, packBgr(col))
        if ent.angle and (ent.kind == "npc_target" or ent.kind == "npc_ally" or ent.kind == "player") then
            local fx = ex + math.cos(ent.angle) * (rad + 4)
            local fy = ey + math.sin(ent.angle) * (rad + 4)
            paintLineInGrid(buf, imgW, imgH, ex, ey, fx, fy, whiteStr)
        end
    end

    local rawRowBytes = imgW * 3
    local padCount = (4 - (rawRowBytes % 4)) % 4
    local padStr = (padCount > 0) and string.rep("\0", padCount) or ""
    local pixelDataBytes = (rawRowBytes + padCount) * imgH
    local totalFileBytes = 54 + pixelDataBytes

    local header = "BM"
        .. le32(totalFileBytes)
        .. le16(0) .. le16(0)
        .. le32(54)
        .. le32(40)
        .. le32(imgW) .. le32(imgH)
        .. le16(1) .. le16(24)
        .. le32(0) .. le32(pixelDataBytes)
        .. le32(2835) .. le32(2835)
        .. le32(0) .. le32(0)

    local okWrite, errMsg = pcall(function()
        local out = getFileOutput(filename)
        if not out then
            error("getFileOutput retornou nil para " .. tostring(filename))
        end
        out:writeBytes(header)
        for py = imgH, 1, -1 do
            local rowOff = (py - 1) * imgW
            local rowChunks = {}
            for px = 1, imgW do
                rowChunks[px] = buf[rowOff + px] or "\0\0\0"
            end
            if padCount > 0 then
                rowChunks[imgW + 1] = padStr
            end
            out:writeBytes(table.concat(rowChunks))
        end
        if type(out.flush) == "function" then out:flush() end
        if type(endFileOutput) == "function" then
            endFileOutput()
        elseif type(out.close) == "function" then
            out:close()
        end
    end)

    if not okWrite then
        pcall(function()
            if type(endFileOutput) == "function" then endFileOutput() end
        end)
        return false, tostring(errMsg)
    end
    return true, nil
end

local MapPreviewWindow = ISCollapsableWindow:derive("LivingNpcMapPreviewWindow")

function MapPreviewWindow:new(x, y, width, height, scene, fileName)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.scene = scene
    o.fileName = fileName or "living_npc_map_latest.bmp"
    o.title = "Mapa Ortografico (Sem Teto) - " .. tostring((scene and scene.npcName) or "NPC")
    o.resizable = false
    o.pin = true
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.96 }
    return o
end

function MapPreviewWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local pad = 12
    local mapSide = (self.scene and self.scene.sizeTiles or 37) * PREVIEW_TILE_PX

    local infoY = tbh + pad + mapSide + 8
    self.metaLbl = ISLabel:new(pad, infoY, 16, "", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.metaLbl:initialise()
    self:addChild(self.metaLbl)

    self.fileLbl = ISLabel:new(pad, infoY + 18, 16, "", 0.62, 0.84, 0.98, 1.0, UIFont.Small, true)
    self.fileLbl:initialise()
    self:addChild(self.fileLbl)

    self.refreshBtn = ISButton:new(pad, self.height - 34, 132, 24, "Atualizar Print", self, function()
        if self.scene and self.scene.npcId then
            local updated = LivingWorldNPC.printNpcTopDownMap(self.scene.npcId, { showPreview = true })
            if updated and updated.scene then
                self.scene = updated.scene
                self.fileName = updated.file or self.fileName
                self:updateMetaLabels()
            end
        end
    end)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self.refreshBtn.backgroundColor = { r = 0.12, g = 0.34, b = 0.56, a = 0.96 }
    self.refreshBtn.borderColor = { r = 0.38, g = 0.74, b = 0.98, a = 1.0 }
    self:addChild(self.refreshBtn)

    self.closeBtn = ISButton:new(self.width - pad - 90, self.height - 34, 90, 24, "Fechar", self, function()
        self:close()
    end)
    self.closeBtn:initialise()
    self.closeBtn:instantiate()
    self:addChild(self.closeBtn)

    self:updateMetaLabels()
end

function MapPreviewWindow:updateMetaLabels()
    if not self.scene then return end
    local s = self.scene
    local c = s.counts or {}
    if self.metaLbl then
        self.metaLbl:setName(string.format(
            "Pos (%d, %d, Z=%d) | Zumbis=%d | NPCs=%d | Portas=%d | Janelas=%d",
            math.floor(s.npcX), math.floor(s.npcY), s.floorZ,
            c.zombies or 0, c.npcs or 0, c.doors or 0, c.windows or 0
        ))
    end
    if self.fileLbl then
        self.fileLbl:setName("BMP salvo em mod_storage: " .. tostring(self.fileName or ""))
    end
end

function LivingNpcMapPrint.getLastCapture(survivorId)
    if not survivorId then return nil end
    return LivingNpcMapPrint._lastScenes[survivorId]
end

function LivingNpcMapPrint.renderSceneInPanel(panel, sc, ox, oy, tilePx)
    if not panel or not sc then return end
    local tp = tonumber(tilePx) or PREVIEW_TILE_PX
    local side = sc.sizeTiles * tp

    panel:drawRect(ox - 1, oy - 1, side + 2, side + 2, 0.95, 0.02, 0.02, 0.03)

    for ty = 1, sc.sizeTiles do
        local rowTiles = sc.tiles[ty]
        local ry = oy + (ty - 1) * tp
        for tx = 1, sc.sizeTiles do
            local t = rowTiles[tx]
            local rx = ox + (tx - 1) * tp
            local c = t.color or COLORS.voidBg
            panel:drawRect(rx, ry, tp, tp, 1.0, c[1] / 255, c[2] / 255, c[3] / 255)
            if t.sqExists then
                panel:drawRectBorder(rx, ry, tp, tp, 0.14, 0, 0, 0)
            end
            if t.prop == "tree" then
                panel:drawRect(rx + 2, ry + 2, tp - 4, tp - 4, 0.92, COLORS.tree[1] / 255, COLORS.tree[2] / 255, COLORS.tree[3] / 255)
            elseif t.prop == "stairs" then
                panel:drawRect(rx + 2, ry + 2, tp - 4, tp - 4, 0.90, COLORS.stairs[1] / 255, COLORS.stairs[2] / 255, COLORS.stairs[3] / 255)
            elseif t.prop == "vehicle" then
                panel:drawRect(rx + 1, ry + 1, tp - 2, tp - 2, 0.95, COLORS.vehicle[1] / 255, COLORS.vehicle[2] / 255, COLORS.vehicle[3] / 255)
            elseif t.prop == "bed" then
                panel:drawRect(rx + 2, ry + 2, tp - 4, tp - 4, 0.92, COLORS.bed[1] / 255, COLORS.bed[2] / 255, COLORS.bed[3] / 255)
            elseif t.prop == "chair" then
                panel:drawRect(rx + 3, ry + 3, tp - 6, tp - 6, 0.92, COLORS.chair[1] / 255, COLORS.chair[2] / 255, COLORS.chair[3] / 255)
            elseif t.prop == "container" then
                panel:drawRect(rx + 2, ry + 2, tp - 4, tp - 4, 0.92, COLORS.container[1] / 255, COLORS.container[2] / 255, COLORS.container[3] / 255)
            elseif t.prop == "obstacle" then
                panel:drawRect(rx + 3, ry + 3, tp - 6, tp - 6, 0.90, COLORS.obstacle[1] / 255, COLORS.obstacle[2] / 255, COLORS.obstacle[3] / 255)
            end
            if t.hasCorpse then
                panel:drawRect(rx + 3, ry + 3, 4, 4, 0.90, COLORS.corpse[1] / 255, COLORS.corpse[2] / 255, COLORS.corpse[3] / 255)
            end
            local colN, thickN = edgeColorFor(t.edgeN)
            if colN and thickN > 0 then
                panel:drawRect(rx, ry, tp, thickN, 1.0, colN[1] / 255, colN[2] / 255, colN[3] / 255)
            end
            local colW, thickW = edgeColorFor(t.edgeW)
            if colW and thickW > 0 then
                panel:drawRect(rx, ry, thickW, tp, 1.0, colW[1] / 255, colW[2] / 255, colW[3] / 255)
            end
        end
    end

    for _, ent in ipairs(sc.entities or {}) do
        local ex = ox + (ent.x - sc.minTileX) * tp
        local ey = oy + (ent.y - sc.minTileY) * tp
        local col = COLORS.zombie
        local sz = 5
        if ent.kind == "npc_target" then
            col = COLORS.npcTarget
            sz = 8
        elseif ent.kind == "npc_ally" then
            col = COLORS.npcAlly
            sz = 7
        elseif ent.kind == "player" then
            col = COLORS.player
            sz = 7
        elseif ent.chasing then
            col = COLORS.zombieAggro
        end
        local half = math.floor(sz / 2)
        panel:drawRect(ex - half - 1, ey - half - 1, sz + 2, sz + 2, 0.9, 0.05, 0.05, 0.08)
        panel:drawRect(ex - half, ey - half, sz, sz, 1.0, col[1] / 255, col[2] / 255, col[3] / 255)
        if ent.angle and (ent.kind == "npc_target" or ent.kind == "npc_ally" or ent.kind == "player") then
            local fx = math.floor(ex + math.cos(ent.angle) * (half + 4) + 0.5)
            local fy = math.floor(ey + math.sin(ent.angle) * (half + 4) + 0.5)
            panel:drawRect(fx - 1, fy - 1, 3, 3, 0.98, 0.96, 0.98, 1.0)
        end
    end

    panel:drawRectBorder(ox - 1, oy - 1, side + 2, side + 2, 0.65, 0.45, 0.55, 0.68)
    panel:drawText("N ^", ox + 6, oy + 4, 0.96, 0.98, 1.0, 0.92, UIFont.Small)
end

function MapPreviewWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local sc = self.scene
    if not sc then return end
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    LivingNpcMapPrint.renderSceneInPanel(self, sc, 12, tbh + 8, PREVIEW_TILE_PX)
end

function MapPreviewWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingNpcMapPrint._previewWin == self then
        LivingNpcMapPrint._previewWin = nil
    end
end

function LivingNpcMapPrint.openPreviewWindow(scene, fileName)
    if not scene then return nil end
    if LivingNpcMapPrint._previewWin then
        pcall(function() LivingNpcMapPrint._previewWin:close() end)
    end

    local mapSide = scene.sizeTiles * PREVIEW_TILE_PX
    local w = mapSide + 24
    local h = mapSide + 114
    local core = type(getCore) == "function" and getCore() or nil
    local sw = (core and core:getScreenWidth()) or 1280
    local sh = (core and core:getScreenHeight()) or 720
    local x = math.max(12, math.floor((sw - w) / 2))
    local y = math.max(12, math.floor((sh - h) / 2))

    local win = MapPreviewWindow:new(x, y, w, h, scene, fileName)
    win:initialise()
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    LivingNpcMapPrint._previewWin = win
    return win
end

function LivingWorldNPC.printNpcTopDownMap(survivorId, opts)
    local scene, err = LivingNpcMapPrint.captureSceneData(survivorId, opts)
    if not scene then
        return { ok = false, error = err or "Falha ao capturar mapa." }
    end

    local safeId = string.gsub(tostring(survivorId or "npc"), "[^%w_%-]", "_")
    local fileName = (opts and opts.filename) or ("living_npc_map_" .. safeId .. ".bmp")
    local okBmp, bmpErr = LivingNpcMapPrint.exportCaptureToBmp(scene, fileName)
    if okBmp and fileName ~= "living_npc_map_latest.bmp" then
        pcall(LivingNpcMapPrint.exportCaptureToBmp, scene, "living_npc_map_latest.bmp")
    end

    if (not opts or opts.showPreview ~= false) then
        LivingNpcMapPrint.openPreviewWindow(scene, fileName)
    end

    local result = {
        ok = okBmp,
        error = bmpErr,
        file = fileName,
        width = scene.sizeTiles * scene.tilePx,
        height = scene.sizeTiles * scene.tilePx,
        floorZ = scene.floorZ,
        counts = scene.counts,
        scene = scene
    }
    if survivorId then
        LivingNpcMapPrint._lastScenes[survivorId] = result
    end
    return result
end

return LivingNpcMapPrint
