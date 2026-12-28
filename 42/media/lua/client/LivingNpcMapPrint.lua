--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcMapPrint.lua
    Descricao: Renderizador estilizado em memoria com graficos reais do jogo (projecao isometrica
               estritamente no andar atual floorZ, ignorando tetos/telhados).
               Suporta multiplos mapas/camadas:
                 - "combined" : Mundo + Zumbis + Itens + NPCs/Player
                 - "render"   : Somente renderizacao do mundo (pisos, paredes, moveis, arvores, carros)
                 - "zombies"  : Mapa tatico de zumbis (ameacas, linha de perseguicao, anel 3m, NPCs/Player)
                 - "items"    : Mapa de itens no chao e em containers/corpos/porta-malas (icones reais)
               Permite configurar resolucao em pixels e raio em blocos do jogo.
               NAO grava arquivos em disco.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingNpcMapPrint = LivingNpcMapPrint or {}
LivingWorldNPC = LivingWorldNPC or {}
LivingNpcMapPrint._lastScenes = LivingNpcMapPrint._lastScenes or {}

LivingNpcMapPrint.DEFAULT_RADIUS = 14
LivingNpcMapPrint.MIN_RADIUS = 4
LivingNpcMapPrint.MAX_RADIUS = 40

LivingNpcMapPrint.DEFAULT_RESOLUTION = 560
LivingNpcMapPrint.MIN_RESOLUTION = 256
LivingNpcMapPrint.MAX_RESOLUTION = 1920

LivingNpcMapPrint.MAP_MODES = {
    { id = "combined", label = "Combinado" },
    { id = "render",   label = "Renderizacao" },
    { id = "zombies",  label = "Zumbis" },
    { id = "items",    label = "Itens" },
}

local function clampInt(v, minV, maxV, fallback)
    local n = tonumber(v)
    if not n then return fallback end
    n = math.floor(n + 0.5)
    if n < minV then n = minV end
    if n > maxV then n = maxV end
    return n
end

local function hsbToRgb(h, s, v)
    h = (tonumber(h) or 0) % 1.0
    s = math.max(0.0, math.min(1.0, tonumber(s) or 0))
    v = math.max(0.0, math.min(1.0, tonumber(v) or 0.7))
    if s <= 0.001 then
        return v, v, v
    end
    local i = math.floor(h * 6.0)
    local f = (h * 6.0) - i
    local p = v * (1.0 - s)
    local q = v * (1.0 - s * f)
    local t = v * (1.0 - s * (1.0 - f))
    local m = i % 6
    if m == 0 then return v, t, p
    elseif m == 1 then return q, v, p
    elseif m == 2 then return p, v, t
    elseif m == 3 then return p, q, v
    elseif m == 4 then return t, p, v
    else return v, p, q end
end

local function hasPropFlag(props, flag)
    if not props or flag == nil then return false end
    local ok, res = pcall(props.has, props, flag)
    return ok and res == true
end

local function getSpriteNameSafe(spr)
    if not spr then return "" end
    local ok, name = pcall(spr.getName, spr)
    if ok and name then
        return string.lower(tostring(name))
    end
    return ""
end

local function getObjectTint(obj, spr)
    local r, g, b, a = 1.0, 1.0, 1.0, 1.0
    pcall(function()
        if obj and type(obj.getCustomColor) == "function" then
            local cc = obj:getCustomColor()
            if cc then
                local cr, cg, cb = tonumber(cc:getR()), tonumber(cc:getG()), tonumber(cc:getB())
                if cr and cg and cb and (cr > 0.01 or cg > 0.01 or cb > 0.01) then
                    r, g, b = cr, cg, cb
                    return
                end
            end
        end
        if spr and type(spr.getTintMod) == "function" then
            local tm = spr:getTintMod()
            if tm then
                local tr, tg, tb = tonumber(tm:getR()), tonumber(tm:getG()), tonumber(tm:getB())
                if tr and tg and tb and (tr > 0.01 or tg > 0.01 or tb > 0.01) then
                    r, g, b = tr, tg, tb
                end
            end
        end
    end)
    return math.max(0.1, math.min(1.0, r)), math.max(0.1, math.min(1.0, g)), math.max(0.1, math.min(1.0, b)), a
end

local function getSpriteTextureSafe(spr, dir)
    if not spr then return nil end
    local tex = nil
    local ok, res = pcall(function()
        return spr:getTextureForCurrentFrame(dir or (IsoDirections and IsoDirections.N))
    end)
    if ok and res then
        tex = res
    else
        pcall(function()
            tex = spr:getTextureForCurrentFrame(IsoDirections and IsoDirections.N)
        end)
    end
    return tex
end

local function buildSpriteDrawCmd(tex, tileCenterX, tileCenterY, tileW, objOffX, objOffY, r, g, b, a)
    if not tex then return nil end
    local tw, th, origW, origH, tOffX, tOffY = 0, 0, 128, 256, 0, 0
    local okDim = pcall(function()
        tw = tonumber(tex:getWidth()) or 0
        th = tonumber(tex:getHeight()) or 0
        origW = tonumber(tex:getWidthOrig()) or tw
        origH = tonumber(tex:getHeightOrig()) or th
        tOffX = tonumber(tex:getOffsetX()) or 0
        tOffY = tonumber(tex:getOffsetY()) or 0
    end)
    if not okDim or tw <= 0 or th <= 0 then
        return nil
    end

    local scale = tileW / 128.0
    local texScale = (origW == 64 and origH == 128) and 2.0 or 1.0
    local sprScale = scale * texScale

    local anchorX, anchorY
    if origW > 128 or origH > 256 then
        -- Sprites jumbo (ex.: arvores grandes): centraliza na largura e alinha base ao chao
        anchorX = origW * 0.5
        anchorY = origH - 32.0
    else
        anchorX = (tonumber(objOffX) or 64.0) / texScale
        anchorY = ((tonumber(objOffY) or 192.0) + 32.0) / texScale
    end

    local px = tileCenterX - (anchorX - tOffX) * sprScale
    local py = tileCenterY - (anchorY - tOffY) * sprScale
    local pw = tw * sprScale
    local ph = th * sprScale

    return {
        tex = tex,
        px = px,
        py = py,
        pw = pw,
        ph = ph,
        r = r or 1.0,
        g = g or 1.0,
        b = b or 1.0,
        a = a or 1.0,
    }
end

local function worldToCanvasIso(wx, wy, camX, camY, resPx, tileW, tileH)
    local dx = wx - camX
    local dy = wy - camY
    local sx = (resPx * 0.5) + (dx - dy) * (tileW * 0.5)
    local sy = (resPx * 0.5) + (dx + dy) * (tileH * 0.5)
    return sx, sy
end

local function isGroundObject(obj, idx, floorObj, sprName)
    if idx == 0 or (floorObj ~= nil and obj == floorObj) then
        return true
    end
    local props = obj and type(obj.getProperties) == "function" and obj:getProperties() or nil
    if IsoFlagType then
        if hasPropFlag(props, IsoFlagType.solidfloor)
            or hasPropFlag(props, IsoFlagType.floorOverlay) then
            return true
        end
    end
    if sprName ~= "" then
        if string.find(sprName, "floors_", 1, true)
            or string.find(sprName, "blends_natural", 1, true)
            or string.find(sprName, "blends_street", 1, true)
            or string.find(sprName, "street_decoration", 1, true)
            or string.find(sprName, "overlay_blood", 1, true)
            or string.find(sprName, "overlay_grime_floor", 1, true) then
            return true
        end
    end
    return false
end

local function buildVehicleVisual(veh, camX, camY, resPx, tileW, tileH)
    local vx, vy, vz = 0, 0, 0
    local halfW, halfL, height = 0.9, 2.05, 1.35
    local fx, fy = 0.0, 1.0
    local vr, vg, vb = 0.42, 0.54, 0.68

    pcall(function()
        vx = tonumber(veh:getX()) or 0
        vy = tonumber(veh:getY()) or 0
        vz = tonumber(veh:getZ()) or 0
        local script = type(veh.getScript) == "function" and veh:getScript() or nil
        local ext = script and type(script.getExtents) == "function" and script:getExtents() or nil
        if ext then
            halfW = math.max(0.55, (tonumber(ext:x()) or 1.8) * 0.5)
            halfL = math.max(1.1, (tonumber(ext:z()) or 4.1) * 0.5)
            height = math.max(0.8, tonumber(ext:y()) or 1.35)
        end
        if type(veh.getForwardVector) == "function" and Vector3f then
            local fv = veh:getForwardVector(Vector3f.new())
            if fv then
                local x2 = tonumber(fv:x()) or 0
                local y2 = tonumber(fv:z()) or 1
                local len = math.sqrt(x2 * x2 + y2 * y2)
                if len > 0.001 then
                    fx = x2 / len
                    fy = y2 / len
                end
            end
        end
        if type(veh.getColorHue) == "function" then
            vr, vg, vb = hsbToRgb(veh:getColorHue(), veh:getColorSaturation(), veh:getColorValue())
        end
    end)

    local rx, ry = -fy, fx
    local function cornerPt(fwdSign, rightSign, elevPx)
        local wx = vx + fx * (halfL * fwdSign) + rx * (halfW * rightSign)
        local wy = vy + fy * (halfL * fwdSign) + ry * (halfW * rightSign)
        local sx, sy = worldToCanvasIso(wx, wy, camX, camY, resPx, tileW, tileH)
        return { x = sx, y = sy - (elevPx or 0) }
    end

    local liftPx = height * tileW * 0.42
    local gFL = cornerPt( 1, -1, 0)
    local gFR = cornerPt( 1,  1, 0)
    local gBR = cornerPt(-1,  1, 0)
    local gBL = cornerPt(-1, -1, 0)

    local rFL = cornerPt( 0.55, -0.82, liftPx)
    local rFR = cornerPt( 0.55,  0.82, liftPx)
    local rBR = cornerPt(-0.62,  0.82, liftPx)
    local rBL = cornerPt(-0.62, -0.82, liftPx)

    local hFL = cornerPt( 1.0, -0.92, liftPx * 0.56)
    local hFR = cornerPt( 1.0,  0.92, liftPx * 0.56)
    local hBR = cornerPt(-1.0,  0.92, liftPx * 0.56)
    local hBL = cornerPt(-1.0, -0.92, liftPx * 0.56)

    local cx, cy = worldToCanvasIso(vx, vy, camX, camY, resPx, tileW, tileH)
    return {
        depth = vx + vy,
        x = vx,
        y = vy,
        z = vz,
        cx = cx,
        cy = cy - liftPx * 0.45,
        r = vr,
        g = vg,
        b = vb,
        ground = { gFL, gFR, gBR, gBL },
        body = { hFL, hFR, hBR, hBL },
        roof = { rFL, rFR, rBR, rBL },
        frontWindshield = { hFL, hFR, rFR, rFL },
        scriptName = (veh.getScriptName and tostring(veh:getScriptName() or "Veiculo")) or "Veiculo"
    }
end

local function collectContainerItems(container, outList, seenItems)
    if not container then return 0 end
    local added = 0
    pcall(function()
        local items = type(container.getItems) == "function" and container:getItems() or nil
        if items and type(items.size) == "function" then
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it and not (seenItems and seenItems[it]) then
                    if seenItems then seenItems[it] = true end
                    table.insert(outList, it)
                    added = added + 1
                end
            end
        end
    end)
    return added
end

local function itemDisplayScore(item)
    if not item then return 0 end
    local score = 1
    pcall(function()
        if type(instanceof) == "function" then
            if instanceof(item, "HandWeapon") then
                score = item.isRanged and item:isRanged() and 10 or 8
            elseif instanceof(item, "InventoryContainer") then
                score = 7
            elseif instanceof(item, "Food") then
                score = 5
            elseif instanceof(item, "DrainableComboItem") then
                score = 4
            end
        end
    end)
    return score
end

local function pickTopRepresentativeItems(items, maxCount)
    if not items or #items == 0 then return {} end
    local copy = {}
    for _, it in ipairs(items) do
        table.insert(copy, { item = it, score = itemDisplayScore(it) })
    end
    table.sort(copy, function(a, b) return a.score > b.score end)
    local out = {}
    for i = 1, math.min(maxCount or 2, #copy) do
        table.insert(out, copy[i].item)
    end
    return out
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

    local radius = clampInt(opts and opts.radius, LivingNpcMapPrint.MIN_RADIUS, LivingNpcMapPrint.MAX_RADIUS, LivingNpcMapPrint.DEFAULT_RADIUS)
    local resPx = clampInt(opts and opts.resolution, LivingNpcMapPrint.MIN_RESOLUTION, LivingNpcMapPrint.MAX_RESOLUTION, LivingNpcMapPrint.DEFAULT_RESOLUTION)

    local tileW = resPx / (radius * 1.45)
    local tileH = tileW * 0.5

    local npcX = tonumber(ch:getX()) or 0
    local npcY = tonumber(ch:getY()) or 0
    local floorZ = math.floor((tonumber(ch:getZ()) or 0) + 0.5)
    local camX = npcX
    local camY = npcY

    local centerTileX = math.floor(npcX)
    local centerTileY = math.floor(npcY)
    local scanPad = math.ceil(radius * 2.35) + 3

    local minWx, maxWx = centerTileX - scanPad, centerTileX + scanPad
    local minWy, maxWy = centerTileY - scanPad, centerTileY + scanPad

    pcall(function()
        local cm = type(cell.getChunkMap) == "function" and cell:getChunkMap(0) or nil
        if cm then
            local cxMin = cm.getWorldXMinTiles and cm:getWorldXMinTiles()
            local cyMin = cm.getWorldYMinTiles and cm:getWorldYMinTiles()
            local cW = cell.getWidthInTiles and cell:getWidthInTiles()
            local cH = cell.getHeightInTiles and cell:getHeightInTiles()
            if cxMin and cW then
                minWx = math.max(minWx, cxMin)
                maxWx = math.min(maxWx, cxMin + cW - 1)
            end
            if cyMin and cH then
                minWy = math.max(minWy, cyMin)
                maxWy = math.min(maxWy, cyMin + cH - 1)
            end
        end
    end)

    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    local npcName = tostring((s and s.fullname) or npcId)

    local floorDraws = {}
    local objectItems = {}
    local vehicles = {}
    local corpses = {}
    local worldItems = {}
    local itemContainers = {}
    local seenVehicles = {}
    local seenContItems = {}
    local counts = {
        zombies = 0,
        chasingZombies = 0,
        npcs = 0,
        doors = 0,
        windows = 0,
        corpses = 0,
        vehicles = 0,
        worldItems = 0,
        containerItems = 0,
        containers = 0,
    }

    local marginX = tileW * 1.8
    local marginTop = tileH * 3.0
    local marginBottom = tileH * 8.0

    for wy = minWy, maxWy do
        for wx = minWx, maxWx do
            local sx, sy = worldToCanvasIso(wx + 0.5, wy + 0.5, camX, camY, resPx, tileW, tileH)
            if sx >= -marginX and sx <= (resPx + marginX)
                and sy >= -marginTop and sy <= (resPx + marginBottom) then
                local sq = cell:getGridSquare(wx, wy, floorZ)
                if sq then
                    local tileDepth = wx + wy
                    local floorObj = type(sq.getFloor) == "function" and sq:getFloor() or nil
                    local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
                    local squareContItems = {}
                    local objOrder = 0

                    if objs and type(objs.size) == "function" then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if obj and not (type(instanceof) == "function" and instanceof(obj, "IsoDeadBody")) then
                                objOrder = objOrder + 1
                                pcall(function()
                                    if (type(instanceof) == "function" and instanceof(obj, "IsoDoor"))
                                        or (type(obj.isDoor) == "function" and obj:isDoor()) then
                                        counts.doors = counts.doors + 1
                                    elseif type(instanceof) == "function" and instanceof(obj, "IsoWindow") then
                                        counts.windows = counts.windows + 1
                                    end
                                end)

                                local spr = type(obj.getSprite) == "function" and obj:getSprite() or nil
                                local sprName = getSpriteNameSafe(spr)
                                local dir = (type(obj.getDir) == "function" and obj:getDir()) or (IsoDirections and IsoDirections.N)
                                local objOffX = (type(obj.getOffsetX) == "function" and obj:getOffsetX()) or 64.0
                                local objOffY = (type(obj.getOffsetY) == "function" and obj:getOffsetY()) or 192.0
                                local isTree = (type(instanceof) == "function" and instanceof(obj, "IsoTree"))
                                local isGround = isGroundObject(obj, i, floorObj, sprName)
                                local alpha = isTree and 0.90 or 1.0

                                if spr then
                                    local tex = getSpriteTextureSafe(spr, dir)
                                    if tex then
                                        local r, g, b, _ = getObjectTint(obj, spr)
                                        local cmd = buildSpriteDrawCmd(tex, sx, sy, tileW, objOffX, objOffY, r, g, b, alpha)
                                        if cmd then
                                            if isGround then
                                                table.insert(floorDraws, cmd)
                                            else
                                                table.insert(objectItems, {
                                                    kind = "sprite",
                                                    depth = tileDepth,
                                                    sub = objOrder,
                                                    cmd = cmd
                                                })
                                            end
                                        end
                                    end
                                end

                                -- Overlay sprite (ex.: prateleiras com itens, musgo, rachaduras)
                                pcall(function()
                                    local ovSpr = type(obj.getOverlaySprite) == "function" and obj:getOverlaySprite() or nil
                                    if ovSpr then
                                        local ovTex = getSpriteTextureSafe(ovSpr, dir)
                                        if ovTex then
                                            local ovCol = type(obj.getOverlaySpriteColor) == "function" and obj:getOverlaySpriteColor() or nil
                                            local r, g, b = 1.0, 1.0, 1.0
                                            if ovCol then
                                                r = tonumber(ovCol:getR()) or 1.0
                                                g = tonumber(ovCol:getG()) or 1.0
                                                b = tonumber(ovCol:getB()) or 1.0
                                            end
                                            local cmd = buildSpriteDrawCmd(ovTex, sx, sy, tileW, objOffX, objOffY, r, g, b, alpha)
                                            if cmd then
                                                if isGround then
                                                    table.insert(floorDraws, cmd)
                                                else
                                                    objOrder = objOrder + 1
                                                    table.insert(objectItems, { kind = "sprite", depth = tileDepth, sub = objOrder, cmd = cmd })
                                                end
                                            end
                                        end
                                    end
                                end)

                                -- Attached anim sprites (ex.: cortinas, sangue, detalhes de parede)
                                pcall(function()
                                    local att = type(obj.getAttachedAnimSprite) == "function" and obj:getAttachedAnimSprite() or nil
                                    if att and type(att.size) == "function" then
                                        for ai = 0, att:size() - 1 do
                                            local inst = att:get(ai)
                                            local pSpr = inst and type(inst.getParentSprite) == "function" and inst:getParentSprite() or nil
                                            if pSpr then
                                                local aTex = getSpriteTextureSafe(pSpr, dir)
                                                if aTex then
                                                    local r = (inst.getTintR and tonumber(inst:getTintR())) or 1.0
                                                    local g = (inst.getTintG and tonumber(inst:getTintG())) or 1.0
                                                    local b = (inst.getTintB and tonumber(inst:getTintB())) or 1.0
                                                    local aa = (inst.alpha and tonumber(inst.alpha)) or 1.0
                                                    local cmd = buildSpriteDrawCmd(aTex, sx, sy, tileW, objOffX, objOffY, r, g, b, aa * alpha)
                                                    if cmd then
                                                        if isGround then
                                                            table.insert(floorDraws, cmd)
                                                        else
                                                            objOrder = objOrder + 1
                                                            table.insert(objectItems, { kind = "sprite", depth = tileDepth, sub = objOrder, cmd = cmd })
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end)

                                -- Containers do objeto
                                pcall(function()
                                    if type(obj.getContainer) == "function" then
                                        local cont = obj:getContainer()
                                        if cont then
                                            collectContainerItems(cont, squareContItems, seenContItems)
                                        end
                                    end
                                    if type(obj.getSecondaryContainer) == "function" then
                                        local cont2 = obj:getSecondaryContainer()
                                        if cont2 then
                                            collectContainerItems(cont2, squareContItems, seenContItems)
                                        end
                                    end
                                end)
                            end
                        end
                    end

                    -- Itens caidos diretamente no chao
                    pcall(function()
                        local wObjs = type(sq.getWorldObjects) == "function" and sq:getWorldObjects() or nil
                        if wObjs and type(wObjs.size) == "function" then
                            for wi = 0, wObjs:size() - 1 do
                                local wo = wObjs:get(wi)
                                local it = wo and type(wo.getItem) == "function" and wo:getItem() or nil
                                if it then
                                    local ix = (type(wo.getWorldPosX) == "function" and wo:getWorldPosX()) or (wx + 0.5)
                                    local iy = (type(wo.getWorldPosY) == "function" and wo:getWorldPosY()) or (wy + 0.5)
                                    local isx, isy = worldToCanvasIso(ix, iy, camX, camY, resPx, tileW, tileH)
                                    counts.worldItems = counts.worldItems + 1
                                    table.insert(worldItems, {
                                        item = it,
                                        tex = it.getTex and it:getTex() or nil,
                                        sx = isx,
                                        sy = isy,
                                        depth = ix + iy,
                                        name = (it.getDisplayName and tostring(it:getDisplayName() or "")) or ""
                                    })
                                end
                            end
                        end
                    end)

                    -- Cadaveres e itens dentro deles
                    pcall(function()
                        local dbs = type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
                        if dbs and type(dbs.size) == "function" then
                            for di = 0, dbs:size() - 1 do
                                local db = dbs:get(di)
                                if db then
                                    local dx = tonumber(db:getX()) or (wx + 0.5)
                                    local dy = tonumber(db:getY()) or (wy + 0.5)
                                    local dsx, dsy = worldToCanvasIso(dx, dy, camX, camY, resPx, tileW, tileH)
                                    counts.corpses = counts.corpses + 1
                                    table.insert(corpses, { sx = dsx, sy = dsy, depth = dx + dy })
                                    if type(db.getContainer) == "function" and db:getContainer() then
                                        collectContainerItems(db:getContainer(), squareContItems, seenContItems)
                                    end
                                end
                            end
                        end
                    end)

                    if #squareContItems > 0 then
                        counts.containers = counts.containers + 1
                        counts.containerItems = counts.containerItems + #squareContItems
                        table.insert(itemContainers, {
                            sx = sx,
                            sy = sy,
                            total = #squareContItems,
                            topItems = pickTopRepresentativeItems(squareContItems, 2),
                        })
                    end

                    -- Veiculo estacionado no quadrado
                    pcall(function()
                        local veh = type(sq.getVehicleContainer) == "function" and sq:getVehicleContainer() or nil
                        if veh and not seenVehicles[veh] then
                            seenVehicles[veh] = true
                            local vz = math.floor((tonumber(veh:getZ()) or 0) + 0.5)
                            if vz == floorZ then
                                counts.vehicles = counts.vehicles + 1
                                local vVis = buildVehicleVisual(veh, camX, camY, resPx, tileW, tileH)
                                table.insert(vehicles, vVis)
                                table.insert(objectItems, { kind = "vehicle", depth = vVis.depth, sub = 900, veh = vVis })

                                -- Itens no porta-malas / assentos / porta-luvas
                                local vContItems = {}
                                if type(veh.getPartCount) == "function" and type(veh.getPartByIndex) == "function" then
                                    for pi = 0, veh:getPartCount() - 1 do
                                        local part = veh:getPartByIndex(pi)
                                        local pCont = part and type(part.getItemContainer) == "function" and part:getItemContainer() or nil
                                        if pCont then
                                            collectContainerItems(pCont, vContItems, seenContItems)
                                        end
                                    end
                                end
                                if #vContItems > 0 then
                                    counts.containers = counts.containers + 1
                                    counts.containerItems = counts.containerItems + #vContItems
                                    table.insert(itemContainers, {
                                        sx = vVis.cx,
                                        sy = vVis.cy,
                                        total = #vContItems,
                                        topItems = pickTopRepresentativeItems(vContItems, 2),
                                        isVehicle = true,
                                    })
                                end
                            end
                        end
                    end)
                end
            end
        end
    end

    -- Entidades (Player, NPCs, Zumbis) no plano floorZ
    local entities = {}
    local function addEntity(kind, entObj, label, isFemale)
        if not entObj then return end
        local ex = tonumber(entObj:getX()) or 0
        local ey = tonumber(entObj:getY()) or 0
        local ez = math.floor((tonumber(entObj:getZ()) or 0) + 0.5)
        if ez ~= floorZ then return end
        local esx, esy = worldToCanvasIso(ex, ey, camX, camY, resPx, tileW, tileH)
        if esx < -tileW or esx > (resPx + tileW) or esy < -tileH * 2 or esy > (resPx + tileH * 2) then
            return
        end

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
        local fx, fy = nil, nil
        if ang then
            local tx, ty = worldToCanvasIso(ex + math.cos(ang) * 0.9, ey + math.sin(ang) * 0.9, camX, camY, resPx, tileW, tileH)
            local ddx, ddy = tx - esx, ty - esy
            local len = math.sqrt(ddx * ddx + ddy * ddy)
            if len > 0.001 then
                fx, fy = ddx / len, ddy / len
            end
        end

        local chasing, targetSx, targetSy = false, nil, nil
        if kind == "zombie" then
            pcall(function()
                local tgt = type(entObj.getTarget) == "function" and entObj:getTarget() or nil
                if tgt then
                    chasing = true
                    counts.chasingZombies = counts.chasingZombies + 1
                    local tsx, tsy = worldToCanvasIso(tonumber(tgt:getX()) or ex, tonumber(tgt:getY()) or ey, camX, camY, resPx, tileW, tileH)
                    targetSx, targetSy = tsx, tsy
                end
            end)
            counts.zombies = counts.zombies + 1
        elseif kind == "npc_ally" or kind == "npc_target" then
            counts.npcs = counts.npcs + 1
        end

        table.insert(entities, {
            kind = kind,
            x = ex,
            y = ey,
            sx = esx,
            sy = esy,
            fx = fx,
            fy = fy,
            chasing = chasing,
            targetSx = targetSx,
            targetSy = targetSy,
            label = label,
            isFemale = isFemale == true,
            depth = ex + ey,
        })
    end

    local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if p and not p:isDead() then
        local pFemale = false
        pcall(function() pFemale = (type(p.isFemale) == "function" and p:isFemale() == true) end)
        addEntity("player", p, "Player", pFemale)
    end

    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local other = LivingWorldNPC.findExistingCompanion(npc.id)
        if other and not other:isDead() then
            local sOther = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            addEntity((other == ch) and "npc_target" or "npc_ally", other, npc.fullname, sOther and sOther.isFemale)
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

    -- Ordenacao do pintor (back-to-front isometrico: menor x+y primeiro)
    table.sort(objectItems, function(a, b)
        if math.abs(a.depth - b.depth) > 0.001 then
            return a.depth < b.depth
        end
        return (a.sub or 0) < (b.sub or 0)
    end)

    -- Anel tatico isometrico de 3 metros centrado no NPC alvo
    local ring3mPts = {}
    for deg = 0, 345, 15 do
        local rad = deg * math.pi / 180.0
        local rpx, rpy = worldToCanvasIso(npcX + math.cos(rad) * 3.0, npcY + math.sin(rad) * 3.0, camX, camY, resPx, tileW, tileH)
        table.insert(ring3mPts, { x = rpx, y = rpy })
    end

    local npcCenterSx, npcCenterSy = worldToCanvasIso(npcX, npcY, camX, camY, resPx, tileW, tileH)

    return {
        npcId = npcId,
        npcName = npcName,
        npcX = npcX,
        npcY = npcY,
        npcCenterSx = npcCenterSx,
        npcCenterSy = npcCenterSy,
        floorZ = floorZ,
        radius = radius,
        resPx = resPx,
        tileW = tileW,
        tileH = tileH,
        floorDraws = floorDraws,
        objectItems = objectItems,
        vehicles = vehicles,
        corpses = corpses,
        worldItems = worldItems,
        itemContainers = itemContainers,
        entities = entities,
        ring3mPts = ring3mPts,
        counts = counts,
        capturedAt = os.time and os.time() or 0,
    }
end

local function drawQuadPoly(panel, pts, r, g, b, a, offX, offY)
    if not pts or #pts < 4 or type(panel.drawPolygon) ~= "function" then return end
    panel:drawPolygon(
        nil,
        pts[1].x + offX, pts[1].y + offY,
        pts[2].x + offX, pts[2].y + offY,
        pts[3].x + offX, pts[3].y + offY,
        pts[4].x + offX, pts[4].y + offY,
        r, g, b, a
    )
end

local function drawVehicleIsometric(panel, v, worldShade, offX, offY)
    if not v then return end
    local r = v.r * worldShade
    local g = v.g * worldShade
    local b = v.b * worldShade
    -- Sombra no chao
    drawQuadPoly(panel, v.ground, 0.04, 0.05, 0.07, 0.45 * worldShade, offX, offY)
    -- Corpo inferior / laterais
    drawQuadPoly(panel, v.body, r * 0.72, g * 0.72, b * 0.72, 0.94, offX, offY)
    -- Teto / capo
    drawQuadPoly(panel, v.roof, math.min(1.0, r * 1.05), math.min(1.0, g * 1.05), math.min(1.0, b * 1.05), 0.96, offX, offY)
    -- Parabrisa dianteiro
    drawQuadPoly(panel, v.frontWindshield, 0.14 * worldShade, 0.22 * worldShade, 0.30 * worldShade, 0.92, offX, offY)
end

local function getUiIconTex(path)
    if type(getTexture) ~= "function" then return nil end
    return getTexture(path)
end

local function drawEntityPin(panel, ent, sc, ox, oy, showLabels)
    if not ent then return end
    local ex = ox + ent.sx
    local ey = oy + ent.sy
    local baseScale = math.max(12, math.min(24, math.floor(sc.tileW * 0.62)))

    if ent.kind == "zombie" then
        if ent.chasing and ent.targetSx and ent.targetSy and type(panel.drawLine) == "function" then
            panel:drawLine(nil, ex, ey, ox + ent.targetSx, oy + ent.targetSy, 1.5, 0.65, 1.0, 0.32, 0.22)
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
            local iconSz = math.max(10, baseScale - 2)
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
        local arrowLen = baseScale * 0.85
        panel:drawLine(nil, ex, ey, ex + ent.fx * arrowLen, ey + ent.fy * arrowLen, 2.0, 0.95, 1.0, 1.0, 1.0)
    end

    local haloSz = baseScale + 6
    local circleTex = getUiIconTex("media/ui/circle.png")
    if circleTex and type(panel.drawTextureScaled) == "function" then
        panel:drawTextureScaled(circleTex, ex - haloSz * 0.5, ey - haloSz * 0.5, haloSz, haloSz, 0.92, r, g, b)
    else
        panel:drawRect(ex - 5, ey - 5, 10, 10, 0.92, r, g, b)
    end

    if badgeTex and type(panel.drawTextureScaled) == "function" then
        local iconSz = math.max(12, baseScale)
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

function LivingNpcMapPrint.renderSceneInPanel(panel, sc, ox, oy, modeId)
    if not panel or not sc then return end
    local mode = modeId or "combined"
    local resPx = sc.resPx or 560
    local worldShade = (mode == "zombies" or mode == "items") and 0.34 or 1.0

    -- Fundo base isometrico escuro
    panel:drawRect(ox, oy, resPx, resPx, 1.0, 0.05, 0.06, 0.08)

    -- Passo 1: pisos e marcacoes no chao (z == floorZ)
    if type(panel.drawTextureScaled) == "function" then
        for _, cmd in ipairs(sc.floorDraws or {}) do
            panel:drawTextureScaled(
                cmd.tex,
                ox + cmd.px,
                oy + cmd.py,
                cmd.pw,
                cmd.ph,
                cmd.a,
                cmd.r * worldShade,
                cmd.g * worldShade,
                cmd.b * worldShade
            )
        end
    end

    -- Anel tatico de 3m no chao (apenas em Zumbis e Combinado)
    if (mode == "zombies" or mode == "combined") and sc.ring3mPts and #sc.ring3mPts >= 3 and type(panel.drawLine) == "function" then
        local pts = sc.ring3mPts
        for i = 1, #pts do
            local p1 = pts[i]
            local p2 = pts[(i % #pts) + 1]
            panel:drawLine(nil, ox + p1.x, oy + p1.y, ox + p2.x, oy + p2.y, 1.2, 0.65, 0.25, 0.88, 1.0)
        end
    end

    -- Passo 2: paredes, portas, janelas, moveis, arvores e veiculos ordenados back-to-front
    for _, entry in ipairs(sc.objectItems or {}) do
        if entry.kind == "sprite" and entry.cmd and type(panel.drawTextureScaled) == "function" then
            local cmd = entry.cmd
            panel:drawTextureScaled(
                cmd.tex,
                ox + cmd.px,
                oy + cmd.py,
                cmd.pw,
                cmd.ph,
                cmd.a,
                cmd.r * worldShade,
                cmd.g * worldShade,
                cmd.b * worldShade
            )
        elseif entry.kind == "vehicle" and entry.veh then
            drawVehicleIsometric(panel, entry.veh, worldShade, ox, oy)
        end
    end

    -- Cadaveres discretos
    local deadTex = getUiIconTex("media/ui/LootableMaps/map_facedead.png")
    local deadSz = math.max(10, math.min(18, math.floor(sc.tileW * 0.45)))
    for _, c in ipairs(sc.corpses or {}) do
        if deadTex and type(panel.drawTextureScaled) == "function" and mode ~= "items" then
            local da = (mode == "render") and 0.55 or 0.78
            panel:drawTextureScaled(deadTex, ox + c.sx - deadSz * 0.5, oy + c.sy - deadSz * 0.5, deadSz, deadSz, da, 0.82, 0.78, 0.74)
        end
    end

    -- Itens caidos no chao (no mundo ou em mapa de Itens/Combinado)
    if mode == "render" or mode == "items" or mode == "combined" then
        local wItemSz = (mode == "items")
            and math.max(16, math.min(30, math.floor(sc.tileW * 0.78)))
            or math.max(12, math.min(22, math.floor(sc.tileW * 0.55)))
        for _, wi in ipairs(sc.worldItems or {}) do
            local ix = ox + wi.sx - wItemSz * 0.5
            local iy = oy + wi.sy - wItemSz * 0.5
            if mode == "items" then
                panel:drawRect(ix - 2, iy - 2, wItemSz + 4, wItemSz + 4, 0.72, 0.08, 0.14, 0.22)
                panel:drawRectBorder(ix - 2, iy - 2, wItemSz + 4, wItemSz + 4, 0.90, 0.40, 0.84, 1.0)
            end
            drawItemThumbnail(panel, wi.item, wi.tex, ix, iy, wItemSz)
        end
    end

    -- Mapa dedicado de Itens: exibe loot em containers, corpos e veiculos
    if mode == "items" then
        local cItemSz = math.max(14, math.min(24, math.floor(sc.tileW * 0.65)))
        for _, box in ipairs(sc.itemContainers or {}) do
            local nTop = #(box.topItems or {})
            local totalW = nTop * (cItemSz + 2) + 4
            local bx = ox + box.sx - totalW * 0.5
            local by = oy + box.sy - cItemSz * 0.5 - 4
            panel:drawRect(bx, by, totalW, cItemSz + 4, 0.82, 0.14, 0.12, 0.06)
            panel:drawRectBorder(bx, by, totalW, cItemSz + 4, 0.92, 0.96, 0.76, 0.26)
            for idx, it in ipairs(box.topItems) do
                drawItemThumbnail(panel, it, nil, bx + 2 + (idx - 1) * (cItemSz + 2), by + 2, cItemSz)
            end
            if box.total > nTop and type(panel.drawText) == "function" then
                panel:drawText("+" .. tostring(box.total - nTop), bx + totalW + 2, by + 2, 1.0, 0.88, 0.42, 0.98, UIFont.Small)
            end
        end
    end

    -- Entidades (NPCs, Player e Zumbis)
    if mode == "zombies" or mode == "combined" then
        -- Desenha primeiro zumbis, depois aliados/player/alvo para nunca esconder os vivos
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind == "zombie" then
                drawEntityPin(panel, ent, sc, ox, oy, false)
            end
        end
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind ~= "zombie" then
                drawEntityPin(panel, ent, sc, ox, oy, mode == "zombies")
            end
        end
    elseif mode == "items" then
        -- Em Itens, mostra apenas pin discreto do NPC/Player para referencia espacial
        for _, ent in ipairs(sc.entities or {}) do
            if ent.kind == "npc_target" or ent.kind == "player" then
                drawEntityPin(panel, ent, sc, ox, oy, false)
            end
        end
    elseif mode == "render" then
        -- Em Renderizacao pura, apenas uma discreta mira central no NPC sem poluir o cenario
        local nx = ox + (sc.npcCenterSx or resPx * 0.5)
        local ny = oy + (sc.npcCenterSy or resPx * 0.5)
        panel:drawRect(nx - 4, ny - 1, 9, 2, 0.75, 0.30, 0.95, 1.0)
        panel:drawRect(nx - 1, ny - 4, 2, 9, 0.75, 0.30, 0.95, 1.0)
    end

    panel:drawRectBorder(ox, oy, resPx, resPx, 0.72, 0.45, 0.55, 0.68)
    if type(panel.drawText) == "function" then
        panel:drawText("N ^", ox + 8, oy + 6, 0.96, 0.98, 1.0, 0.85, UIFont.Small)
    end
end

function LivingWorldNPC.printNpcTopDownMap(survivorId, opts)
    local scene, err = LivingNpcMapPrint.captureSceneData(survivorId, opts)
    if not scene then
        return { ok = false, error = err or "Falha ao capturar mapa." }
    end

    -- Apenas em memoria (sem salvar arquivos em disco)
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
