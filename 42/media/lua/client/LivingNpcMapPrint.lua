--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcMapPrint.lua
    Descricao: Captura e renderizacao ortografica perpendicular (90 graus top-down)
      usando as texturas/sprites reais dos pisos, overlays de chao, moveis, equipamentos,
      arvores, veiculos, itens e entidades em memoria, ignorando tetos/telhados e sem
      gravar arquivos no disco.
--]]

LivingWorldNPC = LivingWorldNPC or {}
LivingNpcMapPrint = LivingNpcMapPrint or {}

LivingNpcMapPrint.DEFAULT_RADIUS = 14
LivingNpcMapPrint.MIN_RADIUS = 4
LivingNpcMapPrint.MAX_RADIUS = 40

LivingNpcMapPrint.DEFAULT_RESOLUTION = 1024
LivingNpcMapPrint.MIN_RESOLUTION = 256
LivingNpcMapPrint.MAX_RESOLUTION = 1920

LivingNpcMapPrint.MAP_MODES = {
    { id = "combined", label = "Combinado" },
    { id = "render",   label = "Renderizacao" },
    { id = "zombies",  label = "Zumbis" },
    { id = "items",    label = "Itens" },
}

LivingNpcMapPrint._lastScenes = LivingNpcMapPrint._lastScenes or {}
LivingNpcMapPrint._uiTexCache = LivingNpcMapPrint._uiTexCache or {}

local function clampInt(val, minV, maxV, fallback)
    local n = tonumber(val)
    if not n then return fallback end
    n = math.floor(n + 0.5)
    if n < minV then return minV end
    if n > maxV then return maxV end
    return n
end

local function clampNum(val, minV, maxV)
    if val < minV then return minV end
    if val > maxV then return maxV end
    return val
end

local function getUiIconTex(path)
    if not path or type(getTexture) ~= "function" then return nil end
    local cached = LivingNpcMapPrint._uiTexCache[path]
    if cached ~= nil then
        return cached or nil
    end
    local ok, tex = pcall(getTexture, path)
    if ok and tex then
        LivingNpcMapPrint._uiTexCache[path] = tex
        return tex
    end
    LivingNpcMapPrint._uiTexCache[path] = false
    return nil
end

local function safeHasProp(props, flag)
    if not props or not flag or type(props.has) ~= "function" then
        return false
    end
    local ok, res = pcall(props.has, props, flag)
    return ok and res == true
end

local function hsvToRgb(h, s, v)
    h = (tonumber(h) or 0) % 1.0
    s = clampNum(tonumber(s) or 0, 0.0, 1.0)
    v = clampNum(tonumber(v) or 0.7, 0.0, 1.0)
    if s <= 0.001 then return v, v, v end
    local hh = h * 6.0
    local i = math.floor(hh)
    local f = hh - i
    local p = v * (1.0 - s)
    local q = v * (1.0 - s * f)
    local t = v * (1.0 - s * (1.0 - f))
    i = i % 6
    if i == 0 then return v, t, p
    elseif i == 1 then return q, v, p
    elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v
    elseif i == 4 then return t, p, v
    else return v, p, q end
end

local function getObjectTint(obj, tintR, tintG, tintB)
    local r = tonumber(tintR) or 1.0
    local g = tonumber(tintG) or 1.0
    local b = tonumber(tintB) or 1.0
    if obj and type(obj.getCustomColor) == "function" then
        local okC, cc = pcall(obj.getCustomColor, obj)
        if okC and cc then
            local cr = (type(cc.getR) == "function" and tonumber(cc:getR())) or tonumber(cc.r)
            local cg = (type(cc.getG) == "function" and tonumber(cc:getG())) or tonumber(cc.g)
            local cb = (type(cc.getB) == "function" and tonumber(cc:getB())) or tonumber(cc.b)
            if cr and cg and cb and (cr + cg + cb) > 0.02 then
                r = r * clampNum(cr, 0.15, 1.0)
                g = g * clampNum(cg, 0.15, 1.0)
                b = b * clampNum(cb, 0.15, 1.0)
            end
        end
    end
    return r, g, b
end

local function getSpriteTextureAndMetrics(spr, obj)
    if not spr then return nil end
    local dir = IsoDirections and IsoDirections.N or nil
    if obj and type(obj.getDir) == "function" then
        local okD, d = pcall(obj.getDir, obj)
        if okD and d ~= nil then
            dir = d
        end
    end
    local tex = nil
    if type(spr.getTextureForCurrentFrame) == "function" then
        if obj then
            local okT, t = pcall(spr.getTextureForCurrentFrame, spr, dir, obj)
            if okT and t then tex = t end
        end
        if not tex and dir ~= nil then
            local okT2, t2 = pcall(spr.getTextureForCurrentFrame, spr, dir)
            if okT2 and t2 then tex = t2 end
        end
        if not tex and IsoDirections and IsoDirections.N then
            local okT3, t3 = pcall(spr.getTextureForCurrentFrame, spr, IsoDirections.N)
            if okT3 and t3 then tex = t3 end
        end
    end
    if not tex and obj and type(obj.getTextureName) == "function" then
        local okN, tName = pcall(obj.getTextureName, obj)
        if okN and type(tName) == "string" and tName ~= "" then
            tex = getUiIconTex(tName)
        end
    end
    if not tex then return nil end

    local tw = (type(tex.getWidth) == "function" and tonumber(tex:getWidth())) or 0
    local th = (type(tex.getHeight) == "function" and tonumber(tex:getHeight())) or 0
    if tw <= 0 or th <= 0 then return nil end

    local origW = (type(tex.getWidthOrig) == "function" and tonumber(tex:getWidthOrig())) or tw
    local origH = (type(tex.getHeightOrig) == "function" and tonumber(tex:getHeightOrig())) or th
    local offX = (type(tex.getOffsetX) == "function" and tonumber(tex:getOffsetX())) or 0
    local offY = (type(tex.getOffsetY) == "function" and tonumber(tex:getOffsetY())) or 0

    local bareDiamond = (origH > 0 and origH <= 68 and origW > 0 and origW <= 132)
    local s2
    if bareDiamond then
        s2 = (origW <= 68) and 2.0 or 1.0
    else
        s2 = (origW > 0 and origH > 0 and origW <= 64 and origH <= 128) and 2.0 or 1.0
    end

    local pX0 = offX * s2
    local pY0 = offY * s2
    local pX1 = pX0 + tw * s2
    local pY1 = pY0 + th * s2

    local pxCenter, pyDiamondTop
    if bareDiamond then
        pxCenter = math.max(128.0, origW * s2) * 0.5
        pyDiamondTop = 0.0
    else
        local canW = math.max(128.0, origW * s2)
        local canH = math.max(256.0, origH * s2)
        pxCenter = canW * 0.5
        pyDiamondTop = canH - 64.0
    end

    return tex, pX0, pY0, pX1, pY1, tw * s2, th * s2, pxCenter, pyDiamondTop
end

-- Transforma coordenada no espaco do sprite isometrico 2x (px, py) em coordenada local do tile 90 graus (lx, ly).
-- Piso isometrico ocupa o losango [(64,192), (128,224), (64,256), (0,224)].
local function spritePxToLocalXY(px, py, pxCenter, pyDiamondTop)
    local dx = (px - pxCenter) / 64.0
    local dy = (py - pyDiamondTop) / 32.0
    return (dx + dy) * 0.5, (dy - dx) * 0.5
end

local function isDoorObj(obj)
    if not obj then return false end
    if instanceof and (instanceof(obj, "IsoDoor") or (instanceof(obj, "IsoThumpable") and type(obj.isDoor) == "function" and obj:isDoor())) then
        return true
    end
    local spr = type(obj.getSprite) == "function" and obj:getSprite() or nil
    local props = spr and type(spr.getProperties) == "function" and spr:getProperties() or nil
    if IsoFlagType and (safeHasProp(props, IsoFlagType.doorN) or safeHasProp(props, IsoFlagType.doorW)) then
        return true
    end
    local name = spr and type(spr.getName) == "function" and string.lower(tostring(spr:getName() or "")) or ""
    if string.find(name, "fixtures_doors_", 1, true) then
        return true
    end
    return false
end

local function isEdgeOpenState(obj)
    if not obj then return false end
    if type(obj.IsOpen) == "function" then
        local ok, open = pcall(obj.IsOpen, obj)
        if ok and open == true then return true end
    end
    if type(obj.isOpen) == "function" then
        local ok, open = pcall(obj.isOpen, obj)
        if ok and open == true then return true end
    end
    return false
end

local function isWindowBarricaded(obj)
    if not obj then return false end
    if type(obj.isBarricaded) == "function" then
        local ok, res = pcall(obj.isBarricaded, obj)
        if ok and res == true then return true end
    end
    return false
end

local function isCeilingOrRoofOrWallAttachment(obj, spr, props, lowerName)
    if instanceof and (instanceof(obj, "IsoCurtain") or instanceof(obj, "IsoLightSwitch")) then
        return true
    end
    if IsoFlagType and props then
        if safeHasProp(props, IsoFlagType.attachedCeiling)
            or safeHasProp(props, IsoFlagType.WallOverlay)
            or safeHasProp(props, IsoFlagType.attachedN)
            or safeHasProp(props, IsoFlagType.attachedS)
            or safeHasProp(props, IsoFlagType.attachedE)
            or safeHasProp(props, IsoFlagType.attachedW)
            or safeHasProp(props, IsoFlagType.attachedNW)
            or safeHasProp(props, IsoFlagType.attachedSE)
        then
            return true
        end
    end
    if lowerName ~= "" then
        if string.find(lowerName, "roof", 1, true)
            or string.find(lowerName, "ceiling", 1, true)
            or string.find(lowerName, "lighting_indoor", 1, true)
            or string.find(lowerName, "lighting_outdoor", 1, true)
            or string.find(lowerName, "fixtures_lighting", 1, true)
            or string.find(lowerName, "walls_decoration", 1, true)
            or string.find(lowerName, "curtain", 1, true)
            or string.find(lowerName, "blind", 1, true)
            or string.find(lowerName, "awning", 1, true)
            or string.find(lowerName, "overhang", 1, true)
            or string.find(lowerName, "eave", 1, true)
            or string.find(lowerName, "rafter", 1, true)
            or string.find(lowerName, "signs_", 1, true)
        then
            return true
        end
    end
    return false
end

local function isStructuralEdgeObject(obj, spr, props, lowerName)
    if instanceof then
        if instanceof(obj, "IsoDoor") or instanceof(obj, "IsoWindow") or instanceof(obj, "IsoWindowFrame") then
            return true
        end
        if instanceof(obj, "IsoThumpable") then
            if (type(obj.isDoor) == "function" and obj:isDoor())
                or (type(obj.isWindow) == "function" and obj:isWindow())
                or (type(obj.isHoppable) == "function" and obj:isHoppable())
                or (type(obj.isWall) == "function" and obj:isWall())
            then
                return true
            end
        end
    end
    if IsoFlagType and props then
        if safeHasProp(props, IsoFlagType.WallN)
            or safeHasProp(props, IsoFlagType.WallW)
            or safeHasProp(props, IsoFlagType.WallNW)
            or safeHasProp(props, IsoFlagType.WallSE)
            or safeHasProp(props, IsoFlagType.WallNTrans)
            or safeHasProp(props, IsoFlagType.WallWTrans)
            or safeHasProp(props, IsoFlagType.DoorWallN)
            or safeHasProp(props, IsoFlagType.DoorWallW)
            or safeHasProp(props, IsoFlagType.WindowN)
            or safeHasProp(props, IsoFlagType.windowN)
            or safeHasProp(props, IsoFlagType.WindowW)
            or safeHasProp(props, IsoFlagType.windowW)
            or safeHasProp(props, IsoFlagType.doorN)
            or safeHasProp(props, IsoFlagType.doorW)
            or safeHasProp(props, IsoFlagType.HoppableN)
            or safeHasProp(props, IsoFlagType.HoppableW)
            or safeHasProp(props, IsoFlagType.TallHoppableN)
            or safeHasProp(props, IsoFlagType.TallHoppableW)
        then
            return true
        end
    end
    if lowerName ~= "" then
        if string.sub(lowerName, 1, 6) == "walls_"
            or string.sub(lowerName, 1, 8) == "fencing_"
            or string.sub(lowerName, 1, 15) == "fixtures_doors_"
            or string.sub(lowerName, 1, 17) == "fixtures_windows_"
        then
            return true
        end
    end
    return false
end

local function isFloorLayerObject(obj, spr, props, lowerName)
    if IsoFlagType and props then
        if safeHasProp(props, IsoFlagType.solidfloor)
            or safeHasProp(props, IsoFlagType.attachedFloor)
            or safeHasProp(props, IsoFlagType.FloorOverlay)
            or safeHasProp(props, IsoFlagType.IsFloorAttached)
            or safeHasProp(props, IsoFlagType.FloorAttachmentN)
            or safeHasProp(props, IsoFlagType.FloorAttachmentS)
            or safeHasProp(props, IsoFlagType.FloorAttachmentE)
            or safeHasProp(props, IsoFlagType.FloorAttachmentW)
            or safeHasProp(props, IsoFlagType.floorS)
            or safeHasProp(props, IsoFlagType.floorE)
        then
            return true
        end
    end
    if lowerName ~= "" then
        if string.sub(lowerName, 1, 7) == "floors_"
            or string.sub(lowerName, 1, 7) == "blends_"
            or string.sub(lowerName, 1, 7) == "street_"
            or string.sub(lowerName, 1, 9) == "overlays_"
            or string.find(lowerName, "d_streetcracks", 1, true)
            or string.find(lowerName, "d_trash", 1, true)
            or string.find(lowerName, "rugs", 1, true)
            or string.find(lowerName, "blood", 1, true)
        then
            return true
        end
    end
    return false
end

local function matchesDirObject(obj, isNorthEdge)
    if not obj then return false end
    if type(obj.getNorth) == "function" then
        local okN, nVal = pcall(obj.getNorth, obj)
        if okN and nVal ~= nil then
            return (nVal == true) == isNorthEdge
        end
    end
    local spr = type(obj.getSprite) == "function" and obj:getSprite() or nil
    local props = spr and type(spr.getProperties) == "function" and spr:getProperties() or nil
    if IsoFlagType and props then
        if isNorthEdge then
            return safeHasProp(props, IsoFlagType.WallN)
                or safeHasProp(props, IsoFlagType.WallNTrans)
                or safeHasProp(props, IsoFlagType.DoorWallN)
                or safeHasProp(props, IsoFlagType.doorN)
                or safeHasProp(props, IsoFlagType.WindowN)
                or safeHasProp(props, IsoFlagType.windowN)
                or safeHasProp(props, IsoFlagType.HoppableN)
                or safeHasProp(props, IsoFlagType.TallHoppableN)
                or safeHasProp(props, IsoFlagType.WallNW)
        else
            return safeHasProp(props, IsoFlagType.WallW)
                or safeHasProp(props, IsoFlagType.WallWTrans)
                or safeHasProp(props, IsoFlagType.DoorWallW)
                or safeHasProp(props, IsoFlagType.doorW)
                or safeHasProp(props, IsoFlagType.WindowW)
                or safeHasProp(props, IsoFlagType.windowW)
                or safeHasProp(props, IsoFlagType.HoppableW)
                or safeHasProp(props, IsoFlagType.TallHoppableW)
                or safeHasProp(props, IsoFlagType.WallNW)
        end
    end
    return false
end

-- Inspeciona estritamente arestas direcionais entre sq (x, y) e seu vizinho ao Norte (x, y-1) ou Oeste (x-1, y).
-- NAO usa sq:getWall(true), cutN/cutW ou collideN/collideW, que geram barras horizontais falsas em paredes verticais.
local function inspectEdgeBetween(sq, adjSq, isNorthEdge)
    if not sq then return nil end

    -- 1. Porta direcional
    local doorObj = nil
    if adjSq and type(sq.getDoorTo) == "function" then
        local okD, d = pcall(sq.getDoorTo, sq, adjSq)
        if okD and d then doorObj = d end
    end
    if not doorObj and type(sq.getDoor) == "function" then
        local okD2, d2 = pcall(sq.getDoor, sq, isNorthEdge)
        if okD2 and d2 then doorObj = d2 end
    end
    if not doorObj and type(sq.getGarageDoor) == "function" then
        local okG, gd = pcall(sq.getGarageDoor, sq, isNorthEdge)
        if okG and gd then doorObj = gd end
    end
    if not doorObj and type(sq.getObjects) == "function" then
        local objs = sq:getObjects()
        if objs and type(objs.size) == "function" then
            for i = 0, objs:size() - 1 do
                local obj = objs:get(i)
                if isDoorObj(obj) and matchesDirObject(obj, isNorthEdge) then
                    doorObj = obj
                    break
                end
            end
        end
    end
    if doorObj then
        return "door", isEdgeOpenState(doorObj), false, false
    end

    -- 2. Janela ou moldura de janela direcional
    local winObj = nil
    if adjSq then
        if type(sq.getWindowTo) == "function" then
            local okW, w = pcall(sq.getWindowTo, sq, adjSq)
            if okW and w then winObj = w end
        end
        if not winObj and type(sq.getWindowThumpableTo) == "function" then
            local okWT, wt = pcall(sq.getWindowThumpableTo, sq, adjSq)
            if okWT and wt then winObj = wt end
        end
        if not winObj and type(sq.getWindowFrameTo) == "function" then
            local okWF, wf = pcall(sq.getWindowFrameTo, sq, adjSq)
            if okWF and wf then winObj = wf end
        end
    end
    if winObj then
        return "window", isEdgeOpenState(winObj), isWindowBarricaded(winObj), false
    end

    -- Inspeciona flags estritas dos sprites em sq
    local foundWindowObj = nil
    local foundWallObj = nil
    local foundWallName = ""
    local foundFenceObj = nil

    local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
    if objs and type(objs.size) == "function" then
        for i = 0, objs:size() - 1 do
            local obj = objs:get(i)
            local spr = obj and type(obj.getSprite) == "function" and obj:getSprite() or nil
            local props = spr and type(spr.getProperties) == "function" and spr:getProperties() or nil
            local sName = spr and type(spr.getName) == "function" and string.lower(tostring(spr:getName() or "")) or ""
            if props and IsoFlagType then
                if isNorthEdge then
                    if safeHasProp(props, IsoFlagType.WindowN) or safeHasProp(props, IsoFlagType.windowN)
                        or (instanceof and instanceof(obj, "IsoWindow") and matchesDirObject(obj, true))
                        or (instanceof and instanceof(obj, "IsoWindowFrame") and matchesDirObject(obj, true))
                    then
                        foundWindowObj = obj
                        break
                    elseif safeHasProp(props, IsoFlagType.WallN)
                        or safeHasProp(props, IsoFlagType.WallNTrans)
                        or safeHasProp(props, IsoFlagType.DoorWallN)
                        or safeHasProp(props, IsoFlagType.WallNW)
                    then
                        foundWallObj = obj
                        foundWallName = sName
                    elseif safeHasProp(props, IsoFlagType.HoppableN) or safeHasProp(props, IsoFlagType.TallHoppableN) then
                        foundFenceObj = obj
                    end
                else
                    if safeHasProp(props, IsoFlagType.WindowW) or safeHasProp(props, IsoFlagType.windowW)
                        or (instanceof and instanceof(obj, "IsoWindow") and matchesDirObject(obj, false))
                        or (instanceof and instanceof(obj, "IsoWindowFrame") and matchesDirObject(obj, false))
                    then
                        foundWindowObj = obj
                        break
                    elseif safeHasProp(props, IsoFlagType.WallW)
                        or safeHasProp(props, IsoFlagType.WallWTrans)
                        or safeHasProp(props, IsoFlagType.DoorWallW)
                        or safeHasProp(props, IsoFlagType.WallNW)
                    then
                        foundWallObj = obj
                        foundWallName = sName
                    elseif safeHasProp(props, IsoFlagType.HoppableW) or safeHasProp(props, IsoFlagType.TallHoppableW) then
                        foundFenceObj = obj
                    end
                end
            end
        end
    end

    if foundWindowObj then
        return "window", isEdgeOpenState(foundWindowObj), isWindowBarricaded(foundWindowObj), false
    end

    if foundWallObj then
        local isBurnt = string.find(foundWallName, "burnt", 1, true) ~= nil
        return "wall", false, false, isBurnt
    end

    if foundFenceObj then
        return "fence", false, false, false
    end

    -- Verifica cercas hoppable direcionais se IsoGridSquare expor isHoppableTo
    if adjSq and type(sq.isHoppableTo) == "function" then
        local okH, isHop = pcall(sq.isHoppableTo, sq, adjSq)
        if okH and isHop == true then
            return "fence", false, false, false
        end
    end

    return nil
end

local function collectContainerSummary(container)
    if not container or type(container.getItems) ~= "function" then return nil end
    local okI, items = pcall(container.getItems, container)
    if not okI or not items or type(items.size) ~= "function" then return nil end
    local count = items:size()
    if count <= 0 then return nil end
    local preview = {}
    local limit = math.min(count, 4)
    for i = 0, limit - 1 do
        table.insert(preview, items:get(i))
    end
    return { total = count, topItems = preview }
end

local function getEntityForwardXY(ch)
    local fx, fy = 0, 1
    if not ch then return fx, fy end
    if type(ch.getForwardDirection) == "function" then
        local okF, fv = pcall(function() return ch:getForwardDirection() end)
        if okF and fv then
            local vx = type(fv.getX) == "function" and tonumber(fv:getX()) or tonumber(fv.x)
            local vy = type(fv.getY) == "function" and tonumber(fv:getY()) or tonumber(fv.y)
            if vx and vy then
                local len = math.sqrt(vx * vx + vy * vy)
                if len > 0.01 then return vx / len, vy / len end
            end
        end
    elseif type(ch.getForwardVector) == "function" and Vector3f and type(Vector3f.new) == "function" then
        local okV, fv = pcall(function() return ch:getForwardVector(Vector3f.new()) end)
        if okV and fv then
            local vx = type(fv.x) == "function" and tonumber(fv:x()) or tonumber(fv.x)
            local vy = type(fv.z) == "function" and tonumber(fv:z()) or tonumber(fv.z)
            if vx and vy then
                local len = math.sqrt(vx * vx + vy * vy)
                if len > 0.01 then return vx / len, vy / len end
            end
        end
    end
    if type(ch.getDir) == "function" then
        local okD, d = pcall(ch.getDir, ch)
        if okD and d then
            if type(d.dx) == "function" and type(d.dy) == "function" then
                local vx, vy = tonumber(d:dx()), tonumber(d:dy())
                if vx and vy and (vx ~= 0 or vy ~= 0) then
                    local len = math.sqrt(vx * vx + vy * vy)
                    return vx / len, vy / len
                end
            end
        end
    end
    return fx, fy
end

function LivingNpcMapPrint.captureSceneData(survivorId, opts)
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then
        return nil, "Celula do mundo ainda nao carregada."
    end

    local savedRes = (survivorId and type(LivingWorldNPC.getNpcMapResolution) == "function")
        and LivingWorldNPC.getNpcMapResolution(survivorId)
        or LivingNpcMapPrint.DEFAULT_RESOLUTION
    local savedRad = (survivorId and type(LivingWorldNPC.getNpcMapRadius) == "function")
        and LivingWorldNPC.getNpcMapRadius(survivorId)
        or LivingNpcMapPrint.DEFAULT_RADIUS

    local radius = clampInt(opts and opts.radius, LivingNpcMapPrint.MIN_RADIUS, LivingNpcMapPrint.MAX_RADIUS, savedRad)
    local resPx = clampInt(opts and opts.resolution, LivingNpcMapPrint.MIN_RESOLUTION, LivingNpcMapPrint.MAX_RESOLUTION, savedRes)

    if survivorId then
        if opts and opts.resolution ~= nil and type(LivingWorldNPC.setNpcMapResolution) == "function" then
            resPx = LivingWorldNPC.setNpcMapResolution(survivorId, resPx)
        end
        if opts and opts.radius ~= nil and type(LivingWorldNPC.setNpcMapRadius) == "function" then
            radius = LivingWorldNPC.setNpcMapRadius(survivorId, radius)
        end
    end

    local centerX, centerY, centerZ
    if ch and not ch:isDead() then
        centerX, centerY, centerZ = ch:getX(), ch:getY(), ch:getZ()
    elseif player then
        centerX, centerY, centerZ = player:getX(), player:getY(), player:getZ()
    else
        local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
        if s and s.worldPos and s.worldPos.x then
            centerX, centerY, centerZ = tonumber(s.worldPos.x), tonumber(s.worldPos.y), tonumber(s.worldPos.z) or 0
        end
    end
    if not centerX or not centerY then
        return nil, "Posicao do NPC indisponivel."
    end

    local floorZ = math.floor((centerZ or 0) + 0.5)
    local spanTiles = radius * 2 + 1
    local tilePx = resPx / spanTiles
    local halfRes = resPx * 0.5

    local function worldToOrthoPx(wx, wy)
        local sx = halfRes + (wx - centerX) * tilePx
        local sy = halfRes + (wy - centerY) * tilePx
        return sx, sy
    end

    local minGX = math.floor(centerX) - radius - 1
    local maxGX = math.floor(centerX) + radius + 1
    local minGY = math.floor(centerY) - radius - 1
    local maxGY = math.floor(centerY) + radius + 1

    local floorQuads = {}
    local floorGridMarks = {}
    local bloodSpots = {}
    local baseProps = {}
    local surfaceProps = {}
    local treeProps = {}
    local edgeLines = {}
    local vehicles = {}
    local corpses = {}
    local worldItems = {}
    local itemContainers = {}
    local entities = {}

    local seenEdgeKeys = {}
    local seenVehicleIds = {}
    local seenCorpseIds = {}
    local totalContainerItems = 0
    local counts = {
        floors = 0,
        props = 0,
        doors = 0,
        windows = 0,
        walls = 0,
        fences = 0,
        vehicles = 0,
        zombies = 0,
        chasingZombies = 0,
        npcs = 0,
        worldItems = 0,
        containerItems = 0,
        corpses = 0,
    }

    local sqCache = {}
    for gy = minGY, maxGY do
        local row = {}
        sqCache[gy] = row
        for gx = minGX, maxGX do
            row[gx] = cell:getGridSquare(gx, gy, floorZ)
        end
    end

    local function queueFloorSpriteQuad(gx, gy, spr, obj, tintR, tintG, tintB, alpha)
        local tex, pX0, pY0, pX1, pY1, _, _, pxCenter, pyDiamondTop = getSpriteTextureAndMetrics(spr, obj)
        if not tex then return false end
        local lx0, ly0 = spritePxToLocalXY(pX0, pY0, pxCenter, pyDiamondTop)
        local lx1, ly1 = spritePxToLocalXY(pX1, pY0, pxCenter, pyDiamondTop)
        local lx2, ly2 = spritePxToLocalXY(pX1, pY1, pxCenter, pyDiamondTop)
        local lx3, ly3 = spritePxToLocalXY(pX0, pY1, pxCenter, pyDiamondTop)
        local x0, y0 = worldToOrthoPx(gx + lx0, gy + ly0)
        local x1, y1 = worldToOrthoPx(gx + lx1, gy + ly1)
        local x2, y2 = worldToOrthoPx(gx + lx2, gy + ly2)
        local x3, y3 = worldToOrthoPx(gx + lx3, gy + ly3)
        local r, g, b = getObjectTint(obj, tintR, tintG, tintB)
        table.insert(floorQuads, {
            tex = tex,
            x0 = x0, y0 = y0,
            x1 = x1, y1 = y1,
            x2 = x2, y2 = y2,
            x3 = x3, y3 = y3,
            r = r, g = g, b = b, a = tonumber(alpha) or 1.0,
        })
        return true
    end

    local function queuePropSprite(gx, gy, obj, spr, isSurface, isTree, tintR, tintG, tintB, alpha)
        local tex, pX0, pY0, pX1, pY1, tw2, th2, pxCenter, pyDiamondTop = getSpriteTextureAndMetrics(spr, obj)
        if not tex then return false end

        -- Ignora objetos presos muito acima do plano do chao/bancada (relogios, placas, luminarias altas)
        if (not isTree) and pY1 < (pyDiamondTop - 22) then
            return false
        end

        local cx, cy = worldToOrthoPx(gx + 0.5, gy + 0.5)
        local dw, dh
        if isTree then
            local aspect = clampNum(th2 / math.max(1.0, tw2), 0.78, 1.45)
            dw = tilePx * 1.48
            dh = dw * aspect
            cy = cy - tilePx * 0.14
        else
            local maxTileFrac = isSurface and 0.68 or 0.96
            local natW = clampNum(tw2 / 108.0, 0.28, maxTileFrac)
            local aspect = clampNum(th2 / math.max(1.0, tw2), 0.45, 1.25)
            dw = tilePx * natW
            dh = dw * aspect
            local maxH = tilePx * (isSurface and 0.70 or 1.06)
            if dh > maxH then
                local scale = maxH / dh
                dh = maxH
                dw = dw * scale
            end
            if isSurface then
                cy = cy - tilePx * 0.08
            else
                -- Sutil deslocamento interno pelo centro horizontal do sprite dentro do bloco
                local subX = clampNum(((pX0 + pX1) * 0.5 - pxCenter) / 128.0, -0.18, 0.18)
                cx = cx + subX * tilePx * 0.55
            end
        end

        local r, g, b = getObjectTint(obj, tintR, tintG, tintB)
        local item = {
            tex = tex,
            x = cx - dw * 0.5,
            y = cy - dh * 0.5,
            w = dw,
            h = dh,
            r = r, g = g, b = b,
            a = isTree and 0.85 or (tonumber(alpha) or 0.96),
        }
        counts.props = counts.props + 1
        if isTree then
            table.insert(treeProps, item)
        elseif isSurface then
            table.insert(surfaceProps, item)
        else
            table.insert(baseProps, item)
        end
        return true
    end

    for gy = minGY, maxGY do
        local row = sqCache[gy]
        for gx = minGX, maxGX do
            local sq = row[gx]
            if sq then
                -- Passo A: Piso base real + textura un-warped em 90 graus
                local floorObj = type(sq.getFloor) == "function" and sq:getFloor() or nil
                local floorSpr = floorObj and type(floorObj.getSprite) == "function" and floorObj:getSprite() or nil
                local sx0, sy0 = worldToOrthoPx(gx, gy)
                local hasFloor = queueFloorSpriteQuad(gx, gy, floorSpr, floorObj, 1.0, 1.0, 1.0, 1.0)
                if hasFloor then
                    counts.floors = counts.floors + 1
                    local isIndoor = not (type(sq.isOutside) == "function" and sq:isOutside())
                    table.insert(floorGridMarks, {
                        x = sx0, y = sy0, size = tilePx, isIndoor = isIndoor,
                    })
                end

                local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
                if objs and type(objs.size) == "function" then
                    for i = 0, objs:size() - 1 do
                        local obj = objs:get(i)
                        if obj and obj ~= floorObj then
                            local spr = type(obj.getSprite) == "function" and obj:getSprite() or nil
                            local props = spr and type(spr.getProperties) == "function" and spr:getProperties() or nil
                            local sName = spr and type(spr.getName) == "function" and tostring(spr:getName() or "") or ""
                            local lowerName = string.lower(sName)

                            local skipObj = isCeilingOrRoofOrWallAttachment(obj, spr, props, lowerName)
                            local isEdgeObj = (not skipObj) and isStructuralEdgeObject(obj, spr, props, lowerName)
                            if (not skipObj) and (not isEdgeObj) then
                                local isFloorOverlay = isFloorLayerObject(obj, spr, props, lowerName)
                                if isFloorOverlay then
                                    queueFloorSpriteQuad(gx, gy, spr, obj, 1.0, 1.0, 1.0, 1.0)
                                else
                                    local isTree = (instanceof and instanceof(obj, "IsoTree"))
                                        or (string.find(lowerName, "vegetation_trees", 1, true) ~= nil)
                                        or (string.find(lowerName, "trees_", 1, true) ~= nil)
                                    local isSurface = (IsoFlagType and safeHasProp(props, IsoFlagType.attachedSurface))
                                        or false
                                    queuePropSprite(gx, gy, obj, spr, isSurface, isTree, 1.0, 1.0, 1.0, 0.98)
                                end
                            end

                            -- Sprites anexados ao objeto (monitores/objetos em mesas, manchas/detalhes de chao), exceto anexos de teto/parede
                            if (not skipObj) and (not isEdgeObj) and type(obj.getAttachedAnimSprite) == "function" then
                                local okAtt, attList = pcall(obj.getAttachedAnimSprite, obj)
                                if okAtt and attList and type(attList.size) == "function" then
                                    for aIdx = 0, attList:size() - 1 do
                                        local inst = attList:get(aIdx)
                                        local aSpr = inst and ((type(inst.getParentSprite) == "function" and inst:getParentSprite()) or inst.parentSprite) or nil
                                        if aSpr then
                                            local aProps = type(aSpr.getProperties) == "function" and aSpr:getProperties() or nil
                                            local aName = type(aSpr.getName) == "function" and string.lower(tostring(aSpr:getName() or "")) or ""
                                            if not isCeilingOrRoofOrWallAttachment(obj, aSpr, aProps, aName)
                                                and not isStructuralEdgeObject(obj, aSpr, aProps, aName)
                                            then
                                                local tr = (inst.tintr ~= nil) and tonumber(inst.tintr) or 1.0
                                                local tg = (inst.tintg ~= nil) and tonumber(inst.tintg) or 1.0
                                                local tb = (inst.tintb ~= nil) and tonumber(inst.tintb) or 1.0
                                                local ta = (inst.alpha ~= nil) and tonumber(inst.alpha) or 0.96
                                                if isFloorLayerObject(obj, aSpr, aProps, aName) then
                                                    queueFloorSpriteQuad(gx, gy, aSpr, obj, tr, tg, tb, ta)
                                                else
                                                    local aSurf = (IsoFlagType and safeHasProp(aProps, IsoFlagType.attachedSurface)) or true
                                                    queuePropSprite(gx, gy, obj, aSpr, aSurf, false, tr, tg, tb, ta)
                                                end
                                            end
                                        end
                                    end
                                end
                            end

                            -- Sumario de containers para o modo Itens
                            if type(obj.getContainer) == "function" then
                                local okC, cont = pcall(obj.getContainer, obj)
                                local sum = cont and collectContainerSummary(cont) or nil
                                if sum then
                                    totalContainerItems = totalContainerItems + sum.total
                                    local ix, iy = worldToOrthoPx(gx + 0.5, gy + 0.5)
                                    table.insert(itemContainers, {
                                        sx = ix, sy = iy, total = sum.total, topItems = sum.topItems,
                                    })
                                end
                            end
                        end
                    end
                end

                if type(sq.haveBloodFloor) == "function" and sq:haveBloodFloor() then
                    table.insert(bloodSpots, {
                        x = sx0 + tilePx * 0.22,
                        y = sy0 + tilePx * 0.22,
                        w = tilePx * 0.56,
                        h = tilePx * 0.56,
                    })
                end

                -- Passo B: Arestas estruturais estritamente direcionais (Norte H / Oeste V)
                local northSq = sqCache[gy - 1] and sqCache[gy - 1][gx] or nil
                local nKind, nOpen, nBar, nBurnt = inspectEdgeBetween(sq, northSq, true)
                if nKind then
                    local key = string.format("H:%d:%d", gx, gy)
                    if not seenEdgeKeys[key] then
                        seenEdgeKeys[key] = true
                        local x1, y1 = worldToOrthoPx(gx, gy)
                        local x2, y2 = worldToOrthoPx(gx + 1, gy)
                        table.insert(edgeLines, {
                            kind = nKind, orient = "H",
                            x1 = x1, y1 = y1, x2 = x2, y2 = y2,
                            isOpen = nOpen, isBarricaded = nBar, isBurnt = nBurnt,
                        })
                        if nKind == "door" then counts.doors = counts.doors + 1
                        elseif nKind == "window" then counts.windows = counts.windows + 1
                        elseif nKind == "wall" then counts.walls = counts.walls + 1
                        else counts.fences = counts.fences + 1 end
                    end
                end

                local westSq = row[gx - 1] or nil
                local wKind, wOpen, wBar, wBurnt = inspectEdgeBetween(sq, westSq, false)
                if wKind then
                    local key = string.format("V:%d:%d", gx, gy)
                    if not seenEdgeKeys[key] then
                        seenEdgeKeys[key] = true
                        local x1, y1 = worldToOrthoPx(gx, gy)
                        local x2, y2 = worldToOrthoPx(gx, gy + 1)
                        table.insert(edgeLines, {
                            kind = wKind, orient = "V",
                            x1 = x1, y1 = y1, x2 = x2, y2 = y2,
                            isOpen = wOpen, isBarricaded = wBar, isBurnt = wBurnt,
                        })
                        if wKind == "door" then counts.doors = counts.doors + 1
                        elseif wKind == "window" then counts.windows = counts.windows + 1
                        elseif wKind == "wall" then counts.walls = counts.walls + 1
                        else counts.fences = counts.fences + 1 end
                    end
                end

                -- Passo C: Itens no chao
                local wObjs = type(sq.getWorldObjects) == "function" and sq:getWorldObjects() or nil
                if wObjs and type(wObjs.size) == "function" and wObjs:size() > 0 then
                    for wi = 0, wObjs:size() - 1 do
                        local wo = wObjs:get(wi)
                        local item = wo and type(wo.getItem) == "function" and wo:getItem() or nil
                        if item then
                            counts.worldItems = counts.worldItems + 1
                            local offX = (type(wo.getOffX) == "function" and tonumber(wo:getOffX())) or 0.5
                            local offY = (type(wo.getOffY) == "function" and tonumber(wo:getOffY())) or 0.5
                            local sx, sy = worldToOrthoPx(gx + offX, gy + offY)
                            table.insert(worldItems, {
                                item = item,
                                tex = type(item.getTex) == "function" and item:getTex() or nil,
                                sx = sx, sy = sy,
                            })
                        end
                    end
                end

                -- Passo D: Cadaveres
                local bodyList = type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
                if bodyList and type(bodyList.size) == "function" then
                    for bi = 0, bodyList:size() - 1 do
                        local body = bodyList:get(bi)
                        if body and not seenCorpseIds[body] then
                            seenCorpseIds[body] = true
                            counts.corpses = counts.corpses + 1
                            local bx, by = worldToOrthoPx(body:getX(), body:getY())
                            table.insert(corpses, { sx = bx, sy = by })
                            local cSum = type(body.getContainer) == "function" and collectContainerSummary(body:getContainer()) or nil
                            if cSum then
                                totalContainerItems = totalContainerItems + cSum.total
                                table.insert(itemContainers, {
                                    sx = bx, sy = by, total = cSum.total, topItems = cSum.topItems,
                                })
                            end
                        end
                    end
                end

                -- Passo E: Veiculos
                local veh = type(sq.getVehicleContainer) == "function" and sq:getVehicleContainer() or nil
                if veh and not seenVehicleIds[veh] then
                    seenVehicleIds[veh] = true
                    counts.vehicles = counts.vehicles + 1
                    local vx, vy = veh:getX(), veh:getY()
                    local fx, fy = getEntityForwardXY(veh)
                    local extX, extZ = 1.9, 4.4
                    pcall(function()
                        local script = type(veh.getScript) == "function" and veh:getScript() or nil
                        local ext = script and type(script.getExtents) == "function" and script:getExtents() or nil
                        if ext then
                            extX = clampNum(tonumber(ext:x()) or 1.9, 1.3, 3.0)
                            extZ = clampNum(tonumber(ext:z()) or 4.4, 2.2, 8.2)
                        end
                    end)
                    local scriptName = (type(veh.getScriptName) == "function" and string.lower(tostring(veh:getScriptName() or ""))) or ""
                    local cr, cg, cb = 0.42, 0.50, 0.62
                    if string.find(scriptName, "burnt", 1, true) then
                        cr, cg, cb = 0.20, 0.20, 0.21
                    else
                        pcall(function()
                            if type(veh.getColorHue) == "function" then
                                local hue = tonumber(veh:getColorHue())
                                local sat = tonumber(veh:getColorSaturation())
                                local val = tonumber(veh:getColorValue())
                                if hue and sat and val then
                                    cr, cg, cb = hsvToRgb(hue, sat, math.max(0.28, val))
                                end
                            end
                        end)
                    end
                    local rx, ry = -fy, fx
                    local hw = (extX * 0.5) * tilePx
                    local hl = (extZ * 0.5) * tilePx
                    local csx, csy = worldToOrthoPx(vx, vy)
                    local function vPt(lFrac, wFrac)
                        local oxP = fx * (lFrac * hl) + rx * (wFrac * hw)
                        local oyP = fy * (lFrac * hl) + ry * (wFrac * hw)
                        return csx + oxP, csy + oyP
                    end
                    local x0, y0 = vPt(1.0, -1.0)
                    local x1, y1 = vPt(1.0, 1.0)
                    local x2, y2 = vPt(-1.0, 1.0)
                    local x3, y3 = vPt(-1.0, -1.0)
                    local wx0, wy0 = vPt(0.42, -0.78)
                    local wx1, wy1 = vPt(0.42, 0.78)
                    local wx2, wy2 = vPt(-0.12, 0.78)
                    local wx3, wy3 = vPt(-0.12, -0.78)
                    local rx0, ry0 = vPt(-0.52, -0.74)
                    local rx1, ry1 = vPt(-0.52, 0.74)
                    local rx2, ry2 = vPt(-0.78, 0.74)
                    local rx3, ry3 = vPt(-0.78, -0.74)
                    table.insert(vehicles, {
                        sx = csx, sy = csy,
                        body = { x0, y0, x1, y1, x2, y2, x3, y3 },
                        windshield = { wx0, wy0, wx1, wy1, wx2, wy2, wx3, wy3 },
                        rearGlass = { rx0, ry0, rx1, ry1, rx2, ry2, rx3, ry3 },
                        r = cr, g = cg, b = cb,
                    })

                    pcall(function()
                        local nParts = type(veh.getPartCount) == "function" and veh:getPartCount() or 0
                        for pi = 0, nParts - 1 do
                            local part = veh:getPartByIndex(pi)
                            local cont = part and type(part.getItemContainer) == "function" and part:getItemContainer() or nil
                            local vSum = cont and collectContainerSummary(cont) or nil
                            if vSum then
                                totalContainerItems = totalContainerItems + vSum.total
                                table.insert(itemContainers, {
                                    sx = csx, sy = csy, total = vSum.total, topItems = vSum.topItems,
                                })
                            end
                        end
                    end)
                end
            end
        end
    end

    counts.containerItems = totalContainerItems

    -- Zumbis no raio
    local npcIdsMap = {}
    for _, n in ipairs(LivingRoster.getNpcs(false)) do
        local nc = LivingWorldNPC.findExistingCompanion(n.id)
        if nc then npcIdsMap[nc] = n end
    end

    local zList = type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    if zList and type(zList.size) == "function" then
        for i = 0, zList:size() - 1 do
            local z = zList:get(i)
            if z and not z:isDead() and not npcIdsMap[z] then
                local zx, zy, zz = z:getX(), z:getY(), z:getZ()
                local zFloor = math.floor((zz or 0) + 0.5)
                if math.abs(zFloor - floorZ) <= 1 and math.abs(zx - centerX) <= (radius + 1) and math.abs(zy - centerY) <= (radius + 1) then
                    local sx, sy = worldToOrthoPx(zx, zy)
                    local fx, fy = getEntityForwardXY(z)
                    local tgt = type(z.getTarget) == "function" and z:getTarget() or nil
                    local chasing = (tgt ~= nil) and ((tgt == player) or (npcIdsMap[tgt] ~= nil))
                    local tx, ty = nil, nil
                    if chasing then
                        tx, ty = worldToOrthoPx(tgt:getX(), tgt:getY())
                        counts.chasingZombies = counts.chasingZombies + 1
                    end
                    counts.zombies = counts.zombies + 1
                    table.insert(entities, {
                        kind = "zombie",
                        sx = sx, sy = sy, fx = fx, fy = fy,
                        chasing = chasing, targetSx = tx, targetSy = ty,
                    })
                end
            end
        end
    end

    -- NPCs aliados e NPC alvo
    for nc, nMeta in pairs(npcIdsMap) do
        if nc and not nc:isDead() then
            local nx, ny, nz = nc:getX(), nc:getY(), nc:getZ()
            if math.abs(nx - centerX) <= (radius + 2) and math.abs(ny - centerY) <= (radius + 2) then
                local sx, sy = worldToOrthoPx(nx, ny)
                local fx, fy = getEntityForwardXY(nc)
                local isTarget = (nMeta.id == survivorId)
                counts.npcs = counts.npcs + 1
                table.insert(entities, {
                    kind = isTarget and "npc_target" or "npc_ally",
                    label = nMeta.nickname or nMeta.fullname or "NPC",
                    isFemale = nMeta.isFemale == true,
                    sx = sx, sy = sy, fx = fx, fy = fy,
                })
            end
        end
    end

    -- Jogador
    if player and not player:isDead() then
        local px, py = player:getX(), player:getY()
        if math.abs(px - centerX) <= (radius + 2) and math.abs(py - centerY) <= (radius + 2) then
            local sx, sy = worldToOrthoPx(px, py)
            local fx, fy = getEntityForwardXY(player)
            table.insert(entities, {
                kind = "player",
                label = "Voce",
                sx = sx, sy = sy, fx = fx, fy = fy,
            })
        end
    end

    -- Anel tatico de 3m no plano do chao (circular em 90 graus)
    local ringPts = {}
    for seg = 0, 23 do
        local ang = (seg / 24.0) * math.pi * 2.0
        local rpx, rpy = worldToOrthoPx(centerX + math.cos(ang) * 3.0, centerY + math.sin(ang) * 3.0)
        table.insert(ringPts, { x = rpx, y = rpy })
    end

    local npcCenterSx, npcCenterSy = worldToOrthoPx(centerX, centerY)

    local vp = _G and _G["LivingViewpointTopDown"] or nil
    local vpRequested = false
    local vpError = nil
    if vp and type(vp.isAvailable) == "function" and type(vp.requestCapture) == "function" then
        if vp.isAvailable() then
            local okReq = vp.requestCapture(centerX, centerY, floorZ, radius, resPx)
            if okReq then
                vpRequested = true
            elseif type(vp.getLastError) == "function" then
                vpError = vp.getLastError()
            end
        elseif type(vp.getLastError) == "function" then
            vpError = vp.getLastError()
        end
    else
        vpError = "Viewpoint/ZombieBuddy nao detectado (usando fallback 2D)"
    end

    return {
        survivorId = survivorId,
        npcX = centerX,
        npcY = centerY,
        floorZ = floorZ,
        radius = radius,
        resPx = resPx,
        tilePx = tilePx,
        npcCenterSx = npcCenterSx,
        npcCenterSy = npcCenterSy,
        viewpointRequested = vpRequested,
        viewpointPending = vpRequested,
        viewpointTex = nil,
        viewpointError = vpError,
        floorQuads = floorQuads,
        floorGridMarks = floorGridMarks,
        bloodSpots = bloodSpots,
        baseProps = baseProps,
        surfaceProps = surfaceProps,
        treeProps = treeProps,
        vehicles = vehicles,
        edgeLines = edgeLines,
        ring3mPts = ringPts,
        corpses = corpses,
        worldItems = worldItems,
        itemContainers = itemContainers,
        entities = entities,
        counts = counts,
    }, nil
end

local function drawPolyQuad(panel, tex, x0, y0, x1, y1, x2, y2, x3, y3, r, g, b, a)
    if type(panel.drawPolygon) == "function" then
        panel:drawPolygon(tex, x0, y0, x1, y1, x2, y2, x3, y3, r, g, b, a)
    end
end

local function drawVehicleTopDown(panel, veh, worldShade, ox, oy, scale)
    local bd = veh.body
    local ws = veh.windshield
    local rg = veh.rearGlass
    if bd and type(panel.drawPolygon) == "function" then
        -- Contorno escuro do chassi
        drawPolyQuad(panel, nil,
            ox + bd[1] * scale, oy + bd[2] * scale,
            ox + bd[3] * scale, oy + bd[4] * scale,
            ox + bd[5] * scale, oy + bd[6] * scale,
            ox + bd[7] * scale, oy + bd[8] * scale,
            veh.r * worldShade, veh.g * worldShade, veh.b * worldShade, 0.96
        )
        if ws then
            drawPolyQuad(panel, nil,
                ox + ws[1] * scale, oy + ws[2] * scale,
                ox + ws[3] * scale, oy + ws[4] * scale,
                ox + ws[5] * scale, oy + ws[6] * scale,
                ox + ws[7] * scale, oy + ws[8] * scale,
                0.08 * worldShade, 0.14 * worldShade, 0.22 * worldShade, 0.96
            )
        end
        if rg then
            drawPolyQuad(panel, nil,
                ox + rg[1] * scale, oy + rg[2] * scale,
                ox + rg[3] * scale, oy + rg[4] * scale,
                ox + rg[5] * scale, oy + rg[6] * scale,
                ox + rg[7] * scale, oy + rg[8] * scale,
                0.10 * worldShade, 0.15 * worldShade, 0.22 * worldShade, 0.94
            )
        end
        if type(panel.drawLine) == "function" then
            local a = 0.92
            for i = 1, 7, 2 do
                local ni = ((i + 1) % 8) + 1
                panel:drawLine(nil,
                    ox + bd[i] * scale, oy + bd[i + 1] * scale,
                    ox + bd[ni] * scale, oy + bd[ni + 1] * scale,
                    math.max(1.2, 2.0 * scale), a, 0.05, 0.06, 0.08
                )
            end
        end
    end
end

local function edgeStyleParams(edge, scaledTilePx, edgeBoost)
    local baseThick
    local r, g, b, a = 0.96, 0.86, 0.56, 0.98
    local casePad = 1.8

    if edge.kind == "wall" then
        baseThick = clampNum(scaledTilePx * 0.20, 2.6, 8.0) * edgeBoost
        if edge.isBurnt then
            r, g, b = 0.72, 0.56, 0.36
        else
            r, g, b = 0.96, 0.86, 0.56
        end
    elseif edge.kind == "window" then
        baseThick = clampNum(scaledTilePx * 0.22, 3.0, 8.5) * edgeBoost
        r, g, b = edge.isOpen and 0.52 or 0.18, edge.isOpen and 0.95 or 0.84, 1.0
    elseif edge.kind == "door" then
        baseThick = clampNum(scaledTilePx * 0.24, 3.2, 9.0) * edgeBoost
        if edge.isOpen then
            r, g, b, a = 0.45, 0.98, 0.65, 0.84
        else
            r, g, b, a = 0.20, 0.94, 0.44, 0.98
        end
    else
        baseThick = clampNum(scaledTilePx * 0.14, 2.0, 5.5) * edgeBoost
        r, g, b = 0.96, 0.58, 0.16
        casePad = 1.2
    end
    return baseThick, r, g, b, a, casePad
end

-- Passos em duas etapas (contorno escuro unificado, depois preenchimento colorido) para emendas continuas sem "tijolos".
local function drawEdgeCasing(panel, edge, ox, oy, scale, scaledTilePx, edgeBoost)
    local baseThick, _, _, _, _, casePad = edgeStyleParams(edge, scaledTilePx, edgeBoost)
    local halfCase = baseThick * 0.5 + casePad * 0.5
    local x1 = ox + edge.x1 * scale
    local y1 = oy + edge.y1 * scale
    local x2 = ox + edge.x2 * scale
    local y2 = oy + edge.y2 * scale
    if edge.orient == "H" then
        local w = math.max(1, x2 - x1)
        panel:drawRect(x1 - halfCase * 0.6, y1 - halfCase, w + halfCase * 1.2, baseThick + casePad, 0.92, 0.04, 0.05, 0.07)
    else
        local h = math.max(1, y2 - y1)
        panel:drawRect(x1 - halfCase, y1 - halfCase * 0.6, baseThick + casePad, h + halfCase * 1.2, 0.92, 0.04, 0.05, 0.07)
    end
end

local function drawEdgeCore(panel, edge, ox, oy, scale, scaledTilePx, edgeBoost)
    local baseThick, r, g, b, a, casePad = edgeStyleParams(edge, scaledTilePx, edgeBoost)
    local halfT = baseThick * 0.5
    local halfCase = halfT + casePad * 0.5
    local x1 = ox + edge.x1 * scale
    local y1 = oy + edge.y1 * scale
    local x2 = ox + edge.x2 * scale
    local y2 = oy + edge.y2 * scale

    if edge.orient == "H" then
        local w = math.max(1, x2 - x1)
        if edge.kind == "door" and edge.isOpen then
            local jamb = math.max(2, w * 0.22)
            panel:drawRect(x1, y1 - halfT, jamb, baseThick, 0.95, 0.18, 0.80, 0.36)
            panel:drawRect(x2 - jamb, y1 - halfT, jamb, baseThick, 0.95, 0.18, 0.80, 0.36)
            if type(panel.drawLine) == "function" then
                panel:drawLine(nil, x1 + jamb * 0.5, y1, x1 + w * 0.30, y1 + scaledTilePx * 0.68, math.max(2.0, baseThick * 0.72), 0.95, 0.42, 0.98, 0.62)
            end
        else
            panel:drawRect(x1 - halfT * 0.4, y1 - halfT, w + halfT * 0.8, baseThick, a, r, g, b)
            if edge.kind == "window" and edge.isBarricaded then
                panel:drawRectBorder(x1, y1 - halfCase, w, baseThick + casePad, 0.96, 0.98, 0.52, 0.12)
            end
        end
    else
        local h = math.max(1, y2 - y1)
        if edge.kind == "door" and edge.isOpen then
            local jamb = math.max(2, h * 0.22)
            panel:drawRect(x1 - halfT, y1, baseThick, jamb, 0.95, 0.18, 0.80, 0.36)
            panel:drawRect(x1 - halfT, y2 - jamb, baseThick, jamb, 0.95, 0.18, 0.80, 0.36)
            if type(panel.drawLine) == "function" then
                panel:drawLine(nil, x1, y1 + jamb * 0.5, x1 + scaledTilePx * 0.68, y1 + h * 0.30, math.max(2.0, baseThick * 0.72), 0.95, 0.42, 0.98, 0.62)
            end
        else
            panel:drawRect(x1 - halfT, y1 - halfT * 0.4, baseThick, h + halfT * 0.8, a, r, g, b)
            if edge.kind == "window" and edge.isBarricaded then
                panel:drawRectBorder(x1 - halfCase, y1, baseThick + casePad, h, 0.96, 0.98, 0.52, 0.12)
            end
        end
    end
end

local function drawEntityPin(panel, ent, sc, ox, oy, scale, showLabels)
    if not ent then return end
    local ex = ox + ent.sx * scale
    local ey = oy + ent.sy * scale
    local scaledTilePx = (sc.tilePx or 20) * scale
    local baseScale = math.max(10, math.min(24, math.floor(scaledTilePx * 0.68)))

    if ent.kind == "zombie" then
        if ent.chasing and ent.targetSx and ent.targetSy and type(panel.drawLine) == "function" then
            panel:drawLine(nil, ex, ey, ox + ent.targetSx * scale, oy + ent.targetSy * scale, 1.5, 0.68, 1.0, 0.32, 0.22)
        end
        local haloSz = baseScale + 4
        local circleTex = getUiIconTex("media/ui/circle.png")
        local r, g, b = ent.chasing and 1.0 or 0.92, ent.chasing and 0.38 or 0.16, 0.18
        if circleTex and type(panel.drawTextureScaled) == "function" then
            panel:drawTextureScaled(circleTex, ex - haloSz * 0.5, ey - haloSz * 0.5, haloSz, haloSz, 0.85, r, g, b)
        else
            panel:drawRect(ex - 4, ey - 4, 8, 8, 0.85, r, g, b)
        end
        local skullTex = getUiIconTex("media/ui/LootableMaps/map_skull.png") or getUiIconTex("media/ui/Skull1.png")
        if skullTex and type(panel.drawTextureScaled) == "function" then
            local iconSz = math.max(9, baseScale - 2)
            panel:drawTextureScaled(skullTex, ex - iconSz * 0.5, ey - iconSz * 0.5, iconSz, iconSz, 0.98, 1.0, 0.94, 0.94)
        end
        return
    end

    local r, g, b = 0.25, 0.92, 1.0
    local badgeTex = nil
    if ent.kind == "player" then
        r, g, b = 1.0, 0.86, 0.24
        badgeTex = getUiIconTex("media/ui/LootableMaps/map_star.png")
    elseif ent.kind == "npc_target" then
        r, g, b = 0.22, 0.94, 1.0
        badgeTex = getUiIconTex("media/ui/LootableMaps/map_target.png")
    else
        r, g, b = 0.30, 0.92, 0.52
        badgeTex = getUiIconTex(ent.isFemale and "media/ui/defense/female_head.png" or "media/ui/defense/male_head.png")
    end

    if ent.fx and ent.fy and type(panel.drawLine) == "function" then
        local arrowLen = baseScale * 0.90
        panel:drawLine(nil, ex, ey, ex + ent.fx * arrowLen, ey + ent.fy * arrowLen, 2.0, 0.95, 1.0, 1.0, 1.0)
    end

    local haloSz = baseScale + 5
    local circleTex = getUiIconTex("media/ui/circle.png")
    if circleTex and type(panel.drawTextureScaled) == "function" then
        panel:drawTextureScaled(circleTex, ex - haloSz * 0.5, ey - haloSz * 0.5, haloSz, haloSz, 0.92, r, g, b)
    else
        panel:drawRect(ex - 5, ey - 5, 10, 10, 0.92, r, g, b)
    end

    if badgeTex and type(panel.drawTextureScaled) == "function" then
        local iconSz = math.max(10, baseScale)
        panel:drawTextureScaled(badgeTex, ex - iconSz * 0.5, ey - iconSz * 0.5, iconSz, iconSz, 0.98, 1.0, 1.0, 1.0)
    end

    if showLabels and ent.label and ent.label ~= "" and type(panel.drawTextCentre) == "function" then
        local short = string.sub(tostring(ent.label), 1, 14)
        panel:drawTextCentre(short, ex, ey + haloSz * 0.5 + 2, r, g, b, 0.98, UIFont.Small)
    end
end

local function drawItemThumbnail(panel, item, fallbackTex, x, y, sz)
    if item and type(panel.drawItemIcon) == "function" then
        local ok = pcall(panel.drawItemIcon, panel, item, x, y, 0.98, sz, sz)
        if ok then return end
    end
    if fallbackTex and type(panel.drawTextureScaled) == "function" then
        panel:drawTextureScaled(fallbackTex, x, y, sz, sz, 0.96, 1.0, 1.0, 1.0)
    end
end

function LivingNpcMapPrint.getLastCapture(survivorId)
    if not survivorId then return nil end
    return LivingNpcMapPrint._lastScenes[survivorId]
end

function LivingNpcMapPrint.pollViewpointCapture(sc)
    if not sc or not sc.viewpointPending then return false end
    local vp = _G and _G["LivingViewpointTopDown"] or nil
    if not vp or type(vp.consumeCapture) ~= "function" then
        sc.viewpointPending = false
        return true
    end
    local tex = vp.consumeCapture()
    if tex then
        sc.viewpointTex = tex
        sc.viewpointPending = false
        sc.viewpointError = nil
        return true
    end
    if type(vp.isBusy) == "function" and not vp.isBusy() then
        local err = type(vp.getLastError) == "function" and vp.getLastError() or nil
        if err and err ~= "" then
            sc.viewpointError = err
        end
        sc.viewpointPending = false
        return true
    end
    return false
end

function LivingNpcMapPrint.renderSceneInPanel(panel, sc, ox, oy, modeId, viewSize)
    if not panel or not sc then return end
    local vpUpdated = LivingNpcMapPrint.pollViewpointCapture(sc)
    if vpUpdated and type(panel.onCaptureUpdated) == "function" then
        panel.onCaptureUpdated(sc)
    end

    local mode = modeId or "combined"
    local resPx = sc.resPx or 1024
    local drawSide = tonumber(viewSize) or resPx
    local scale = drawSide / math.max(1, resPx)
    local scaledTilePx = (sc.tilePx or 20) * scale
    local worldShade = (mode == "zombies" or mode == "items") and 0.44 or 1.0
    local edgeBoost = (mode == "zombies" or mode == "items") and 0.88 or 1.0

    panel:drawRect(ox, oy, drawSide, drawSide, 1.0, 0.05, 0.06, 0.08)

    local hasVpTex = sc.viewpointTex and type(panel.drawTextureScaled) == "function"
    if hasVpTex then
        -- Camera 3D real do Viewpoint em 90 graus (sem teto)
        panel:drawTextureScaled(sc.viewpointTex, ox, oy, drawSide, drawSide, 1.0, worldShade, worldShade, worldShade)
    else
        -- Fallback 2D caso Viewpoint ainda esteja finalizando o frame atual ou nao esteja ativo
        for _, fq in ipairs(sc.floorQuads or {}) do
            drawPolyQuad(panel, fq.tex,
                ox + fq.x0 * scale, oy + fq.y0 * scale,
                ox + fq.x1 * scale, oy + fq.y1 * scale,
                ox + fq.x2 * scale, oy + fq.y2 * scale,
                ox + fq.x3 * scale, oy + fq.y3 * scale,
                fq.r * worldShade, fq.g * worldShade, fq.b * worldShade, fq.a or 1.0
            )
        end

        for _, bs in ipairs(sc.bloodSpots or {}) do
            panel:drawRect(ox + bs.x * scale, oy + bs.y * scale, bs.w * scale, bs.h * scale, 0.34, 0.62 * worldShade, 0.06 * worldShade, 0.06 * worldShade)
        end

        for _, gm in ipairs(sc.floorGridMarks or {}) do
            panel:drawRectBorder(ox + gm.x * scale, oy + gm.y * scale, gm.size * scale, gm.size * scale, gm.isIndoor and 0.11 or 0.05, 0.02, 0.03, 0.05)
        end

        if type(panel.drawTextureScaled) == "function" then
            for _, prop in ipairs(sc.baseProps or {}) do
                panel:drawTextureScaled(prop.tex, ox + prop.x * scale, oy + prop.y * scale, prop.w * scale, prop.h * scale,
                    prop.a, prop.r * worldShade, prop.g * worldShade, prop.b * worldShade)
            end
            for _, prop in ipairs(sc.surfaceProps or {}) do
                panel:drawTextureScaled(prop.tex, ox + prop.x * scale, oy + prop.y * scale, prop.w * scale, prop.h * scale,
                    prop.a, prop.r * worldShade, prop.g * worldShade, prop.b * worldShade)
            end
        end

        for _, veh in ipairs(sc.vehicles or {}) do
            drawVehicleTopDown(panel, veh, worldShade, ox, oy, scale)
        end

        if type(panel.drawTextureScaled) == "function" then
            for _, prop in ipairs(sc.treeProps or {}) do
                panel:drawTextureScaled(prop.tex, ox + prop.x * scale, oy + prop.y * scale, prop.w * scale, prop.h * scale,
                    prop.a, prop.r * worldShade, prop.g * worldShade, prop.b * worldShade)
            end
        end
    end

    -- Acentuacao de paredes, portas, janelas e cercas (omitida em Renderizacao pura quando ha textura 3D)
    if mode ~= "render" or not hasVpTex then
        local overlayEdgeBoost = hasVpTex and (edgeBoost * 0.65) or edgeBoost
        for _, edge in ipairs(sc.edgeLines or {}) do
            drawEdgeCasing(panel, edge, ox, oy, scale, scaledTilePx, overlayEdgeBoost)
        end
        for _, edge in ipairs(sc.edgeLines or {}) do
            drawEdgeCore(panel, edge, ox, oy, scale, scaledTilePx, overlayEdgeBoost)
        end
    end

    -- Anel tatico circular de 3m no plano do chao
    if (mode == "zombies" or mode == "combined") and sc.ring3mPts and #sc.ring3mPts >= 3 and type(panel.drawLine) == "function" then
        local pts = sc.ring3mPts
        for i = 1, #pts do
            local p1 = pts[i]
            local p2 = pts[(i % #pts) + 1]
            panel:drawLine(nil, ox + p1.x * scale, oy + p1.y * scale, ox + p2.x * scale, oy + p2.y * scale, 1.4, 0.72, 0.25, 0.90, 1.0)
        end
    end

    -- Cadaveres
    local deadTex = getUiIconTex("media/ui/LootableMaps/map_facedead.png")
    local deadSz = math.max(9, math.min(18, math.floor(scaledTilePx * 0.55)))
    if not (hasVpTex and mode == "render") then
        for _, c in ipairs(sc.corpses or {}) do
            if deadTex and type(panel.drawTextureScaled) == "function" and mode ~= "items" then
                local da = (mode == "render") and 0.62 or 0.85
                panel:drawTextureScaled(deadTex, ox + c.sx * scale - deadSz * 0.5, oy + c.sy * scale - deadSz * 0.5, deadSz, deadSz, da, 0.85, 0.80, 0.75)
            end
        end
    end

    -- Itens caidos no chao
    if mode == "items" or mode == "combined" or (mode == "render" and not hasVpTex) then
        local wItemSz = (mode == "items")
            and math.max(14, math.min(28, math.floor(scaledTilePx * 0.85)))
            or math.max(10, math.min(20, math.floor(scaledTilePx * 0.60)))
        for _, wi in ipairs(sc.worldItems or {}) do
            local ix = ox + wi.sx * scale - wItemSz * 0.5
            local iy = oy + wi.sy * scale - wItemSz * 0.5
            if mode == "items" then
                panel:drawRect(ix - 2, iy - 2, wItemSz + 4, wItemSz + 4, 0.72, 0.08, 0.14, 0.22)
                panel:drawRectBorder(ix - 2, iy - 2, wItemSz + 4, wItemSz + 4, 0.90, 0.40, 0.84, 1.0)
            end
            drawItemThumbnail(panel, wi.item, wi.tex, ix, iy, wItemSz)
        end
    end

    -- Itens em containers/corpos/carros no modo Itens
    if mode == "items" then
        local cItemSz = math.max(12, math.min(24, math.floor(scaledTilePx * 0.70)))
        for _, box in ipairs(sc.itemContainers or {}) do
            local nTop = #(box.topItems or {})
            local totalW = nTop * (cItemSz + 2) + 4
            local bx = ox + box.sx * scale - totalW * 0.5
            local by = oy + box.sy * scale - cItemSz * 0.5 - 4
            panel:drawRect(bx, by, totalW, cItemSz + 4, 0.84, 0.14, 0.12, 0.06)
            panel:drawRectBorder(bx, by, totalW, cItemSz + 4, 0.94, 0.96, 0.76, 0.26)
            for idx, it in ipairs(box.topItems) do
                drawItemThumbnail(panel, it, nil, bx + 2 + (idx - 1) * (cItemSz + 2), by + 2, cItemSz)
            end
            if box.total > nTop and type(panel.drawText) == "function" then
                panel:drawText("+" .. tostring(box.total - nTop), bx + totalW + 2, by + 2, 1.0, 0.88, 0.42, 0.98, UIFont.Small)
            end
        end
    end

    -- Entidades (Zumbis, NPCs e Player)
    if mode == "zombies" or mode == "combined" then
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind == "zombie" then
                drawEntityPin(panel, ent, sc, ox, oy, scale, false)
            end
        end
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind ~= "zombie" then
                drawEntityPin(panel, ent, sc, ox, oy, scale, mode == "zombies")
            end
        end
    elseif mode == "items" then
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind == "npc_target" or ent.kind == "player" then
                drawEntityPin(panel, ent, sc, ox, oy, scale, false)
            end
        end
    elseif mode == "render" then
        local nx = ox + (sc.npcCenterSx or resPx * 0.5) * scale
        local ny = oy + (sc.npcCenterSy or resPx * 0.5) * scale
        panel:drawRect(nx - 6, ny - 1, 13, 2, 0.90, 0.30, 0.95, 1.0)
        panel:drawRect(nx - 1, ny - 6, 2, 13, 0.90, 0.30, 0.95, 1.0)
    end

    panel:drawRectBorder(ox, oy, drawSide, drawSide, 0.72, 0.45, 0.55, 0.68)
    if type(panel.drawText) == "function" then
        panel:drawText("N ^", ox + 8, oy + 6, 0.96, 0.98, 1.0, 0.90, UIFont.Small)
        if sc.viewpointPending then
            panel:drawRect(ox + 8, oy + drawSide - 26, 240, 18, 0.78, 0.06, 0.10, 0.16)
            panel:drawText("Capturando camera 3D Viewpoint...", ox + 14, oy + drawSide - 24, 0.95, 0.62, 0.92, 1.0, UIFont.Small)
        end
    end
end

function LivingWorldNPC.printNpcTopDownMap(survivorId, opts)
    local scene, err = LivingNpcMapPrint.captureSceneData(survivorId, opts)
    if not scene then
        return { ok = false, error = err or "Falha ao capturar mapa." }
    end

    if survivorId and LivingNpcMapPrint._lastScenes[survivorId] then
        local oldScene = LivingNpcMapPrint._lastScenes[survivorId].scene
        if oldScene and oldScene.viewpointTex then
            local vp = _G and _G["LivingViewpointTopDown"] or nil
            if vp and type(vp.releaseTexture) == "function" then
                vp.releaseTexture(oldScene.viewpointTex)
            end
            oldScene.viewpointTex = nil
        end
    end

    local result = {
        ok = true,
        error = nil,
        file = nil,
        width = scene.resPx,
        height = scene.resPx,
        radius = scene.radius,
        floorZ = scene.floorZ,
        counts = scene.counts,
        scene = scene,
    }
    if survivorId then
        LivingNpcMapPrint._lastScenes[survivorId] = result
    end
    return result
end

return LivingNpcMapPrint
