--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingContextMenu.lua
    Descricao: Clique direito no NPC exibe apenas a opcao "Inspecionar NPC".
--]]

require "LivingRoster"
require "LivingNpcDetailsUI"
require "LivingWorldNPC"

LivingContextMenu = {}

local function extractNpcIdFromObject(obj)
    if not obj or type(obj.getModData) ~= "function" then return nil end
    local md = obj:getModData()
    if md and (md.isLivingSurvivor == true or md.livingSurvivorId) and md.livingSurvivorId then
        return tostring(md.livingSurvivorId)
    end
    return nil
end

local function findNpcIdByScreenPick(playerNum, playerObj)
    if type(isoToScreenX) ~= "function" or type(isoToScreenY) ~= "function" then return nil end
    if type(getMouseX) ~= "function" or type(getMouseY) ~= "function" then return nil end

    local mx = getMouseX()
    local my = getMouseY()
    local pZ = math.floor(((playerObj and playerObj:getZ()) or 0) + 0.5)
    local zoom = 1.0
    if type(getCore) == "function" then
        local core = getCore()
        if core and type(core.getZoom) == "function" then
            local ok, z = pcall(core.getZoom, core, playerNum)
            if ok and tonumber(z) and tonumber(z) > 0 then
                zoom = tonumber(z)
            end
        end
    end

    local halfW = 28 / zoom
    local headH = 115 / zoom
    local footPad = 14 / zoom

    local bestId = nil
    local bestDistSq = 999999999
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            local cX, cY, cZ = ch:getX(), ch:getY(), ch:getZ()
            if math.abs(math.floor((cZ or 0) + 0.5) - pZ) <= 1 then
                local ok, sx = pcall(isoToScreenX, playerNum, cX, cY, cZ)
                local ok2, sy = pcall(isoToScreenY, playerNum, cX, cY, cZ)
                if ok and ok2 and sx and sy then
                    if mx >= (sx - halfW) and mx <= (sx + halfW)
                        and my >= (sy - headH) and my <= (sy + footPad) then
                        local dx = mx - sx
                        local dy = my - (sy - headH * 0.45)
                        local dSq = dx * dx + dy * dy
                        if dSq < bestDistSq then
                            bestDistSq = dSq
                            bestId = npc.id
                        end
                    end
                end
            end
        end
    end
    return bestId
end

function LivingContextMenu.onPreFillWorldObjectContextMenu(playerNum, context, worldobjects, test)
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end

    local npcId = nil

    for _, obj in ipairs(worldobjects or {}) do
        npcId = extractNpcIdFromObject(obj)
        if npcId then break end
    end

    -- Camera isometrica: checa hitbox na tela (tronco/cabeca do NPC costumam ficar acima do tile clicado)
    if not npcId then
        npcId = findNpcIdByScreenPick(playerNum, playerObj)
    end

    -- Fallback: verifica o quadrado clicado e a vizinhanca 3x3
    if not npcId and worldobjects and worldobjects[1] and type(worldobjects[1].getSquare) == "function" then
        local sq = worldobjects[1]:getSquare()
        if sq then
            local cell = type(getCell) == "function" and getCell() or nil
            local baseX, baseY, baseZ = sq:getX(), sq:getY(), sq:getZ()
            local offsets = {
                { 0, 0 },
                { 1, 1 }, { 0, 1 }, { 1, 0 },
                { -1, 0 }, { 0, -1 }, { -1, -1 },
                { 1, -1 }, { -1, 1 }
            }
            for _, off in ipairs(offsets) do
                local checkSq = (off[1] == 0 and off[2] == 0) and sq
                    or (cell and cell:getGridSquare(baseX + off[1], baseY + off[2], baseZ) or nil)
                if checkSq and type(checkSq.getMovingObjects) == "function" then
                    local moving = checkSq:getMovingObjects()
                    if moving then
                        for i = 0, moving:size() - 1 do
                            npcId = extractNpcIdFromObject(moving:get(i))
                            if npcId then break end
                        end
                    end
                end
                if npcId then break end
            end
        end
    end

    if not npcId then return end

    if test then
        if ISWorldObjectContextMenu and type(ISWorldObjectContextMenu.setTest) == "function" then
            return ISWorldObjectContextMenu.setTest()
        end
        return true
    end

    context:addOption("Inspecionar NPC", playerObj, function()
        LivingNpcDetailsUI.open(npcId)
    end)
end

if Events.OnPreFillWorldObjectContextMenu then
    Events.OnPreFillWorldObjectContextMenu.Add(LivingContextMenu.onPreFillWorldObjectContextMenu)
end

return LivingContextMenu
