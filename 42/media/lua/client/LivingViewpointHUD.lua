--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingViewpointHUD.lua
    Descricao: HUD de interacao em primeira pessoa para o mod Viewpoint.
               Ao olhar diretamente para um NPC em primeira pessoa, exibe
               o painel flutuante ao lado da mira com [F] Inspecionar NPC,
               atalhos rapidos, barra de vida e status do NPC.
--]]

require "ISUI/ISPanel"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingNpcDetailsUI"

LivingViewpointHUD = LivingViewpointHUD or {}

local Z_SCALE = 2.4494896
local MAX_REACH = 4.2
local HIDE_GRACE_MS = 140

local _panel = nil
local _target = nil
local _lastHitMs = 0

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return os.time() * 1000
end

local function isFiniteNum(v)
    return type(v) == "number" and v == v and math.abs(v) < 10000000
end

local function getInspectKeyCode()
    return (Keyboard and Keyboard.KEY_F) or 33
end

local function getKeyDisplayLabel(keyCode, fallback)
    if Keyboard and type(Keyboard.getKeyName) == "function" and tonumber(keyCode) then
        local ok, name = pcall(Keyboard.getKeyName, tonumber(keyCode))
        if ok and type(name) == "string" and name ~= "" then
            return string.upper(name)
        end
    end
    return fallback or "E"
end

local function getViewpointStateSafe()
    local vp = rawget(_G, "Viewpoint")
    if type(vp) == "table" and type(vp.Addons) == "table" and type(vp.Addons.viewState) == "function" then
        local ok, vs = pcall(vp.Addons.viewState)
        if ok and type(vs) == "table" then
            return vs
        end
    end
    return nil
end

local function isUiBlockingHud()
    if type(isGamePaused) == "function" then
        local ok, p = pcall(isGamePaused)
        if ok and p == true then return true end
    end
    if type(MainScreen) == "table" and MainScreen.instance and MainScreen.instance.getIsVisible and MainScreen.instance:getIsVisible() then
        return true
    end
    if type(getCore) == "function" then
        local core = getCore()
        if core and type(core.isChatActive) == "function" then
            local ok, chat = pcall(core.isChatActive, core)
            if ok and chat == true then return true end
        end
    end
    if LivingNpcDetailsUI and LivingNpcDetailsUI.windows then
        for _, win in pairs(LivingNpcDetailsUI.windows) do
            if win and win.getIsVisible and win:getIsVisible() == true then
                return true
            end
        end
    end
    if LivingTeleportUI and LivingTeleportUI.window and LivingTeleportUI.window.getIsVisible and LivingTeleportUI.window:getIsVisible() == true then
        return true
    end
    local ctx = type(getPlayerContextMenu) == "function" and getPlayerContextMenu(0) or nil
    if ctx and ctx.getIsVisible and ctx:getIsVisible() == true then
        return true
    end
    local invPage = type(getPlayerInventory) == "function" and getPlayerInventory(0) or nil
    local lootPage = type(getPlayerLoot) == "function" and getPlayerLoot(0) or nil
    if (invPage and invPage.getIsVisible and invPage:getIsVisible() and not invPage.isCollapsed)
        or (lootPage and lootPage.getIsVisible and lootPage:getIsVisible() and not lootPage.isCollapsed) then
        -- Se inventario expandido esta aberto com cursor livre, nao sobrepoe HUD de mira
        local qol = rawget(_G, "ViewpointQOL")
        if type(qol) == "table" and type(qol.isCursorMode) == "function" then
            local okC, cMode = pcall(qol.isCursorMode)
            if okC and cMode == true then return true end
        end
    end
    return false
end

local function isViewpointFirstPerson(player)
    if not player or (type(player.isDead) == "function" and player:isDead()) then
        return false, nil
    end
    if type(player.getVehicle) == "function" and player:getVehicle() ~= nil then
        return false, nil
    end
    if isUiBlockingHud() then
        return false, nil
    end

    local vs = getViewpointStateSafe()
    if vs then
        if vs.on ~= true then return false, vs end
        if tostring(vs.mode or "") ~= "FIRST_PERSON" then return false, vs end
        if vs.freeCamera == true then return false, vs end
        if vs.cursorCaptured == false then return false, vs end
        return true, vs
    end

    local vp = rawget(_G, "Viewpoint")
    local qol = rawget(_G, "ViewpointQOL")
    local viewActive = false
    if type(vp) == "table" and type(vp.Loot) == "table" and type(vp.Loot.viewOn) == "function" then
        local ok, v = pcall(vp.Loot.viewOn)
        viewActive = ok and (v == true)
    elseif type(qol) == "table" and type(qol.isViewpointActive) == "function" then
        local ok, v = pcall(qol.isViewpointActive)
        viewActive = ok and (v == true)
    end
    if not viewActive then return false, nil end

    if type(qol) == "table" then
        if type(qol.isThirdPerson) == "function" then
            local ok3, tp = pcall(qol.isThirdPerson)
            if ok3 and tp == true then return false, nil end
        end
        if type(qol.hasLookCaptured) == "function" and type(qol.isLookCaptured) == "function" then
            local okH, hasC = pcall(qol.hasLookCaptured)
            if okH and hasC == true then
                local okL, cap = pcall(qol.isLookCaptured)
                if okL and cap ~= true then return false, nil end
            end
        elseif type(qol.isCursorMode) == "function" then
            local okC, cm = pcall(qol.isCursorMode)
            if okC and cm == true then return false, nil end
        end
    end

    return true, nil
end

local function computeCrosshairRay(player)
    local px, py = player:getX(), player:getY()
    local isSneak = (type(player.isSneaking) == "function" and player:isSneaking() == true)
    local pz = (player:getZ() or 0) + (isSneak and 0.46 or 0.64)

    local vp = rawget(_G, "Viewpoint")
    local m = type(vp) == "table" and vp.Mouse or nil
    if type(m) == "table" and type(m.worldX) == "function" and type(m.worldY) == "function" and type(m.worldZ) == "function" then
        local okX, wx = pcall(m.worldX)
        local okY, wy = pcall(m.worldY)
        local okZ, wz = pcall(m.worldZ)
        if okX and okY and okZ and isFiniteNum(wx) and isFiniteNum(wy) and isFiniteNum(wz) then
            local vx = wx - px
            local vy = wy - py
            local vz = (wz - pz) * Z_SCALE
            local dist = math.sqrt(vx * vx + vy * vy + vz * vz)
            if dist >= 0.05 then
                return px, py, pz, vx / dist, vy / dist, vz / dist, dist
            end
        end
    end

    -- Fallback horizontal quando mira aponta para o ceu/horizonte distante
    local lx, ly = nil, nil
    pcall(function()
        if type(player.getLookAngleRadians) == "function" then
            local ang = player:getLookAngleRadians()
            if isFiniteNum(ang) then
                lx = math.cos(ang)
                ly = math.sin(ang)
            end
        end
    end)
    if lx and ly then
        return px, py, pz, lx, ly, 0.0, nil
    end
    return nil
end

local function shouldYieldToForegroundLootPanel(player, best)
    local qol = rawget(_G, "ViewpointQOL")
    local lootShown = false
    if type(qol) == "table" and type(qol.isLootShown) == "function" then
        local ok, s = pcall(qol.isLootShown)
        lootShown = ok and (s == true)
    end
    if not lootShown then return false end

    local vpInt = rawget(_G, "ViewpointInteract")
    local tgt = (type(vpInt) == "table") and vpInt.target or nil
    if not tgt then return false end
    -- Ground atras do NPC nao deve esconder a interacao direta com o NPC
    if tgt.ground == true then return false end

    local obj = tgt.object
    if not obj or obj == player then return false end
    local sq = tgt.square
    local ox, oy = nil, nil
    if type(obj.getX) == "function" and type(obj.getY) == "function" then
        local okX, vx = pcall(obj.getX, obj)
        local okY, vy = pcall(obj.getY, obj)
        if okX and okY and isFiniteNum(vx) and isFiniteNum(vy) then
            ox, oy = vx, vy
        end
    end
    if (not ox or not oy) and sq then
        ox = sq:getX() + 0.5
        oy = sq:getY() + 0.5
    end
    if not ox or not oy then return false end
    local npcDist = tonumber(best and best.dist) or 1.0
    local horizMiss = tonumber(best and best.horizMiss) or 0.30
    local dObj = math.sqrt((ox - player:getX())^2 + (oy - player:getY())^2)
    -- So cede ao painel do Viewpoint se o objeto interativo estiver realmente a frente do NPC
    if dObj < (npcDist - 0.20) then
        return (horizMiss > 0.22) or (dObj < (npcDist - 0.35))
    end
    return false
end

local function findLookedAtNpc(player)
    local ex, ey, ez, dx, dy, dz, hitDist = computeCrosshairRay(player)
    if not ex then return nil end

    local best = nil
    local bestScore = 999999
    local ActorLib = LivingWorldNPC and LivingWorldNPC.ActorLib or nil

    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            local nx, ny, nz = ch:getX() or 0, ch:getY() or 0, ch:getZ() or 0
            if math.abs(nz - (player:getZ() or 0)) <= 1.2 then
                local isFloor = false
                pcall(function()
                    isFloor = (ch.isOnFloor and ch:isOnFloor()) or (ch.isKnockedDown and ch:isKnockedDown())
                end)
                local isSit = ActorLib and type(ActorLib.isPoseLocked) == "function" and ActorLib.isPoseLocked(ch)
                local zMin = nz - 0.08
                local zMax = nz + (isFloor and 0.38 or (isSit and 0.62 or 0.82))
                local zMid = (zMin + zMax) * 0.5

                local t3D = (nx - ex) * dx + (ny - ey) * dy + ((zMid - ez) * Z_SCALE) * dz
                if t3D >= 0.15 and t3D <= MAX_REACH then
                    if not hitDist or t3D <= (hitDist + 0.55) then
                        local rx = ex + dx * t3D
                        local ry = ey + dy * t3D
                        local rz = ez + (dz / Z_SCALE) * t3D
                        local horizMiss = math.sqrt((rx - nx)^2 + (ry - ny)^2)
                        local clampedZ = math.max(zMin, math.min(zMax, rz))
                        local vertMiss = math.abs(rz - clampedZ) * Z_SCALE

                        if horizMiss <= 0.48 and vertMiss <= 0.40 then
                            local canSee = (t3D <= 1.8) or (LivingWorldNPC.hasLineOfSight and LivingWorldNPC.hasLineOfSight(player, ch))
                            if canSee then
                                local score = horizMiss + vertMiss + (t3D * 0.04)
                                if score < bestScore then
                                    bestScore = score
                                    best = {
                                        npc = npc,
                                        char = ch,
                                        dist = t3D,
                                        horizMiss = horizMiss,
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if best and shouldYieldToForegroundLootPanel(player, best) then
        return nil
    end
    return best
end

local ViewpointNpcCard = ISPanel:derive("LivingViewpointNpcCard")

function ViewpointNpcCard:new()
    local o = ISPanel.new(self, 0, 0, 290, 120)
    o.background = false
    o.moveWithMouse = false
    o.keepOnScreen = true
    return o
end

local _tickTex = nil
local function getTickTex()
    if _tickTex == nil and type(getTexture) == "function" then
        local ok, tex = pcall(getTexture, "media/ui/inventoryPanes/Tickbox_Tick.png")
        _tickTex = (ok and tex) or false
    end
    return _tickTex or nil
end

local function drawKeyCap(self, tm, fontH, x, y, w, h, keyText)
    self:drawRect(x, y, w, h, 0.92, 0.16, 0.17, 0.21)
    self:drawRectBorder(x, y, w, h, 0.78, 0.58, 0.62, 0.68)
    local kw = (tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, keyText)) or 8
    local tx = x + math.floor((w - kw) / 2)
    local ty = y + math.floor((h - fontH) / 2)
    self:drawText(keyText, tx, ty, 0.97, 0.98, 1.0, 1.0, UIFont.Small)
end

local function measureKeyCap(tm, fontH, keyText)
    local kw = (tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, keyText)) or 8
    local capH = math.max(24, fontH + 6)
    local capW = math.max(capH, kw + 12)
    return capW, capH
end

local function drawSwitchBox(self, x, y, size, checked)
    self:drawRect(x, y, size, size, 0.88, 0.08, 0.09, 0.12)
    if checked then
        local tr, tg, tb = 0.38, 0.92, 0.52
        if type(getCore) == "function" and getCore() and type(getCore().getGoodHighlitedColor) == "function" then
            local ok, col = pcall(getCore().getGoodHighlitedColor, getCore())
            if ok and col then
                tr, tg, tb = col:getR(), col:getG(), col:getB()
            end
        end
        self:drawRectBorder(x, y, size, size, 0.85, tr, tg, tb)
        local tex = getTickTex()
        if tex then
            self:drawTextureScaledAspect(tex, x + 2, y + 2, size - 4, size - 4, 1.0, tr, tg, tb)
        else
            self:drawRect(x + 3, y + 3, size - 6, size - 6, 0.95, tr, tg, tb)
        end
    else
        self:drawRectBorder(x, y, size, size, 0.55, 0.52, 0.56, 0.62)
    end
end

function ViewpointNpcCard:prerender()
    if not _target or not _target.char or _target.char:isDead() then return end

    local npc = _target.npc
    local char = _target.char
    local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
    local isFem = (npc and npc.isFemale == true) or (s and s.isFemale == true)
    local order = (s and s.order) or "Aguardando"
    local isFollow = (order == "Seguindo")
    local combatOn = (type(LivingWorldNPC.isNpcCombatEnabled) == "function") and LivingWorldNPC.isNpcCombatEnabled(npc.id)
    local focusInfo = (type(LivingWorldNPC.getNpcCurrentFocusInfo) == "function")
        and LivingWorldNPC.getNpcCurrentFocusInfo(npc.id)
        or { kind = "none", fullText = "Nenhuma", active = false }
    local hr = (type(LivingWorldNPC.getNpcHealth) == "function") and LivingWorldNPC.getNpcHealth(npc.id) or nil
    local hpVal = math.max(0, math.min(100, math.floor((hr and tonumber(hr.hp)) or 100)))
    local isInfected = (hr and hr.knoxInfected == true)

    local carryW = (type(LivingWorldNPC.getNpcCarryWeight) == "function") and LivingWorldNPC.getNpcCarryWeight(char) or 0
    local capInfo = (type(LivingWorldNPC.calculateNpcMaxCarry) == "function") and LivingWorldNPC.calculateNpcMaxCarry(char, npc.id) or nil
    local maxW = (capInfo and tonumber(capInfo.maxCarry)) or 13
    local isOverloaded = (carryW > (maxW + 0.05))

    local inspectLabel = getKeyDisplayLabel(getInspectKeyCode(), "F")
    local followKeyCode = (LivingWorldNPC and tonumber(LivingWorldNPC.FOLLOW_TOGGLE_KEY)) or ((Keyboard and Keyboard.KEY_N) or 49)
    local followKeyLabel = getKeyDisplayLabel(followKeyCode, "N")
    local pttMod = rawget(_G, "LivingVoicePTT")
    local pttKeyCode = (type(pttMod) == "table" and tonumber(pttMod.KEY)) or ((Keyboard and Keyboard.KEY_V) or 47)
    local pttKeyLabel = getKeyDisplayLabel(pttKeyCode, "V")
    local isPttRecording = (type(pttMod) == "table" and pttMod.isRecording == true)

    local nick = (s and type(s.nickname) == "string" and s.nickname ~= "") and s.nickname or ((type(npc.nickname) == "string" and npc.nickname ~= "") and npc.nickname or "")
    local baseTitle = tostring((s and s.fullname) or npc.fullname or "Sobrevivente")
    local titleStr = (nick ~= "") and (baseTitle .. " (" .. nick .. ")") or baseTitle
    local weightStr = string.format("%.1f / %.0f", carryW, maxW)
    local statusLine = (isFollow and "Seguindo" or "Aguardando")
        .. "  |  " .. (combatOn and "Combate: ON" or "Combate: OFF")
    local focusLine = "Foco: " .. tostring((focusInfo and focusInfo.fullText) or "Nenhuma")

    local followLabel = "Seguir"
    local combatLabel = "Combate"
    local talkLabel = isPttRecording and "Gravando..." or "Falar"

    local tm = getTextManager and getTextManager() or nil
    local fontH = (tm and tm.getFontHeight and tm:getFontHeight(UIFont.Small)) or 18
    local function textW(str)
        return (tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, tostring(str))) or (string.len(tostring(str)) * 7)
    end

    local padX = 12
    local capFW, capFH = measureKeyCap(tm, fontH, inspectLabel)
    local capNW, capH = measureKeyCap(tm, fontH, followKeyLabel)
    local capTW = measureKeyCap(tm, fontH, "T")
    local capVW = measureKeyCap(tm, fontH, pttKeyLabel)
    local boxSize = math.max(15, fontH - 2)
    local switchGap = 6

    local followGroupW = capNW + 8 + boxSize + switchGap + textW(followLabel)
    local combatGroupW = capTW + 8 + boxSize + switchGap + textW(combatLabel)
    local talkGroupW = capVW + 8 + math.max(textW("Falar"), textW("Gravando..."))
    local groupGap = 16
    local footerMinW = padX + followGroupW + groupGap + combatGroupW + groupGap + talkGroupW + padX

    local headerW = 24 + textW(titleStr) + 20 + textW(weightStr) + padX * 2
    local actionMinW = padX + capFW + 10 + textW("Inspecionar NPC") + padX * 2
    local statusW = textW(statusLine) + padX * 2
    local focusW = textW(focusLine) + padX * 2
    local w = math.max(300, math.min(460, math.max(headerW, actionMinW, statusW, focusW, footerMinW)))

    local headerH = math.max(28, fontH + 10)
    local actionPadTop = 6
    local actionH = capFH + 6
    local actionPadBot = 6
    local hpBarH = 8
    local statusH = (fontH * 2) + 8 + hpBarH + 10

    local footPadY = 9
    local footerH = footPadY + capH + footPadY
    local h = headerH + actionPadTop + actionH + actionPadBot + statusH + footerH

    local core = type(getCore) == "function" and getCore() or nil
    local sw = (core and core:getScreenWidth()) or 1280
    local sh = (core and core:getScreenHeight()) or 720
    local px = math.min(sw - w - 12, math.floor(sw * 0.5) + 24)
    local py = math.max(12, math.min(sh - h - 12, math.floor(sh * 0.5) - math.floor(h * 0.38)))
    self:setX(px)
    self:setY(py)
    self:setWidth(w)
    self:setHeight(h)

    -- Fundo e borda estilo Viewpoint (MenuStyle Look: back 0.125/0.13/0.14, footer 0.065/0.068/0.075)
    self:drawRect(0, 0, w, h - footerH, 0.90, 0.125, 0.13, 0.14)
    self:drawRect(0, h - footerH, w, footerH, 0.94, 0.065, 0.068, 0.075)
    self:drawRectBorder(0, 0, w, h, 0.45, 0.52, 0.55, 0.60)

    -- Cabecalho com icone de genero + nome + peso
    local iconTex = ContainerButtonIcons and ContainerButtonIcons[isFem and "inventoryfemale" or "inventorymale"] or nil
    local titleX = padX
    local headTextY = math.floor((headerH - fontH) / 2)
    if iconTex then
        local iconY = math.floor((headerH - 16) / 2)
        self:drawTextureScaledAspect(iconTex, padX, iconY, 16, 16, 0.95, 1, 1, 1)
        titleX = padX + 22
    end
    local maxTitleW = w - titleX - padX - textW(weightStr) - 12
    local clippedTitle = titleStr
    while string.len(clippedTitle) > 6 and textW(clippedTitle) > maxTitleW do
        clippedTitle = string.sub(clippedTitle, 1, string.len(clippedTitle) - 3) .. ".."
    end
    self:drawText(clippedTitle, titleX, headTextY, 0.96, 0.97, 0.99, 1.0, UIFont.Small)
    if isOverloaded then
        self:drawTextRight(weightStr, w - padX, headTextY, 0.96, 0.42, 0.34, 1.0, UIFont.Small)
    else
        self:drawTextRight(weightStr, w - padX, headTextY, 0.72, 0.75, 0.80, 0.95, UIFont.Small)
    end
    self:drawRect(8, headerH, w - 16, 1, 0.28, 0.70, 0.74, 0.80)

    -- Acao principal destacada com tecla [F] (sempre visivel)
    local rowY = headerH + actionPadTop
    self:drawRect(6, rowY, w - 12, actionH, 0.38, 0.24, 0.42, 0.62)
    local capFY = rowY + math.floor((actionH - capFH) / 2)
    local actionTextY = capFY + math.floor((capFH - fontH) / 2)
    drawKeyCap(self, tm, fontH, padX, capFY, capFW, capFH, inspectLabel)
    self:drawText("Inspecionar NPC", padX + capFW + 10, actionTextY, 0.96, 0.98, 1.0, 1.0, UIFont.Small)

    -- Status compacto (ordem, combate) + foco atual por escrito + barra de vida
    local stY = rowY + actionH + actionPadBot
    local stTextY = stY + 2
    local sr, sg, sb = isFollow and 0.45 or 0.88, isFollow and 0.92 or 0.78, isFollow and 0.65 or 0.45
    self:drawText(statusLine, padX, stTextY, sr, sg, sb, 0.96, UIFont.Small)

    local focusTextY = stTextY + fontH + 2
    local maxFocusW = w - padX * 2
    local clippedFocus = focusLine
    while string.len(clippedFocus) > 10 and textW(clippedFocus) > maxFocusW do
        clippedFocus = string.sub(clippedFocus, 1, string.len(clippedFocus) - 3) .. ".."
    end
    local fr, fg, fb = 0.64, 0.70, 0.78
    if focusInfo and (focusInfo.kind == "fleeing" or focusInfo.kind == "hostile") then
        fr, fg, fb = 0.98, 0.46, 0.42
    elseif focusInfo and focusInfo.active then
        fr, fg, fb = 0.54, 0.88, 0.98
    end
    self:drawText(clippedFocus, padX, focusTextY, fr, fg, fb, 0.96, UIFont.Small)

    local barX = padX
    local barY = focusTextY + fontH + 5
    local barW = w - padX * 2
    self:drawRect(barX, barY, barW, hpBarH, 0.92, 0.06, 0.07, 0.09)
    local fillW = math.floor((barW - 2) * (hpVal / 100.0))
    local hrR, hrG, hrB = 0.34, 0.84, 0.46
    if isInfected then
        hrR, hrG, hrB = 0.78, 0.28, 0.85
    elseif hpVal <= 30 then
        hrR, hrG, hrB = 0.92, 0.25, 0.25
    elseif hpVal <= 60 then
        hrR, hrG, hrB = 0.95, 0.74, 0.24
    end
    if fillW > 0 then
        self:drawRect(barX + 1, barY + 1, fillW, hpBarH - 2, 0.95, hrR, hrG, hrB)
    end
    self:drawRectBorder(barX, barY, barW, hpBarH, 0.75, 0.45, 0.48, 0.54)

    -- Rodape escuro com switches (Seguir [N], Combate [T]) e Falar [V]
    local footTop = h - footerH
    self:drawRect(0, footTop, w, 1, 0.25, 0.60, 0.64, 0.70)
    local footY = footTop + footPadY
    local footTextOff = math.floor((capH - fontH) / 2)
    local boxOff = math.floor((capH - boxSize) / 2)
    local freeSpace = math.max(groupGap * 2, w - padX * 2 - followGroupW - combatGroupW - talkGroupW)
    local colGap = math.floor(freeSpace / 2)

    local followX = padX
    drawKeyCap(self, tm, fontH, followX, footY, capNW, capH, followKeyLabel)
    local followBoxX = followX + capNW + 8
    drawSwitchBox(self, followBoxX, footY + boxOff, boxSize, isFollow)
    self:drawText(followLabel, followBoxX + boxSize + switchGap, footY + footTextOff, isFollow and 0.48 or 0.78, isFollow and 0.94 or 0.74, isFollow and 0.62 or 0.58, 0.96, UIFont.Small)

    local combatX = followX + followGroupW + colGap
    drawKeyCap(self, tm, fontH, combatX, footY, capTW, capH, "T")
    local combatBoxX = combatX + capTW + 8
    drawSwitchBox(self, combatBoxX, footY + boxOff, boxSize, combatOn)
    self:drawText(combatLabel, combatBoxX + boxSize + switchGap, footY + footTextOff, combatOn and 0.48 or 0.92, combatOn and 0.94 or 0.56, combatOn and 0.62 or 0.56, 0.96, UIFont.Small)

    local talkX = combatX + combatGroupW + colGap
    drawKeyCap(self, tm, fontH, talkX, footY, capVW, capH, pttKeyLabel)
    local tr, tg, tb = isPttRecording and 0.98 or 0.58, isPttRecording and 0.36 or 0.86, isPttRecording and 0.36 or 0.98
    self:drawText(talkLabel, talkX + capVW + 8, footY + footTextOff, tr, tg, tb, 0.96, UIFont.Small)
end

local function ensurePanel()
    if _panel then return _panel end
    local panel = ViewpointNpcCard:new()
    panel:initialise()
    panel:addToUIManager()
    panel:setVisible(false)
    _panel = panel
    return panel
end

local function hidePanel()
    if _panel and _panel:isVisible() then
        _panel:setVisible(false)
    end
end

function LivingViewpointHUD.getTargetedNpcId()
    if _target and _target.npc then
        return _target.npc.id
    end
    return nil
end

local function onTick()
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    local active, _ = isViewpointFirstPerson(player)
    if not active then
        _target = nil
        hidePanel()
        return
    end

    local hit = findLookedAtNpc(player)
    local now = nowMs()
    if hit then
        _target = hit
        _lastHitMs = now
        local panel = ensurePanel()
        panel:setVisible(true)
        panel:bringToTop()
    elseif _target and (now - _lastHitMs) <= HIDE_GRACE_MS and _target.char and not _target.char:isDead() then
        if shouldYieldToForegroundLootPanel(player, _target) then
            _target = nil
            hidePanel()
        end
    else
        _target = nil
        hidePanel()
    end
end

local function onKeyPressed(key)
    if not _target or not _target.npc or not _target.char or _target.char:isDead() then return end
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    local active = isViewpointFirstPerson(player)
    if not active then return end

    local npcId = _target.npc.id
    local keyF = getInspectKeyCode()
    local keyT = (Keyboard and Keyboard.KEY_T) or 20

    if key == keyF then
        _target = nil
        hidePanel()
        LivingNpcDetailsUI.open(npcId)
    elseif key == keyT then
        if type(LivingWorldNPC.isNpcCombatEnabled) == "function" and type(LivingWorldNPC.setNpcCombatEnabled) == "function" then
            local nextState = not LivingWorldNPC.isNpcCombatEnabled(npcId)
            LivingWorldNPC.setNpcCombatEnabled(npcId, nextState)
        end
    end
end

local function onResetUi()
    _target = nil
    hidePanel()
end

Events.OnTick.Add(onTick)
Events.OnKeyPressed.Add(onKeyPressed)
if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
    Events.OnMainMenuEnter.Add(onResetUi)
end
if Events.OnPlayerDeath and type(Events.OnPlayerDeath.Add) == "function" then
    Events.OnPlayerDeath.Add(onResetUi)
end

return LivingViewpointHUD
