--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcRest.lua
    Descricao: Modo de descanso, busca de moveis (cama/sofa/poltrona/cadeira) e animacoes de sentar/deitar/levantar.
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

function LivingWorldNPC.setNpcResting(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.resting = flag
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    local st = LivingWorldNPC.aiState[survivorId]
    if st then
        st.restTargetX = nil
        st.restTargetY = nil
        st.restTargetZ = nil
        st.restFurnitureName = nil
        st.restFurnitureObj = nil
        st.restTriggeredByPlayer = false
        st.idleStartedMs = getNowMs()
        st.idleAnchorX = nil
        st.idleAnchorY = nil
        st.idleAnchorZ = nil
    end
    if ch and not ch:isDead() and not flag then
        pcall(function()
            if type(ch.setSitOnGround) == "function" then ch:setSitOnGround(false) end
            if type(ch.setOnFloor) == "function" then ch:setOnFloor(false) end
            if type(ch.setVariable) == "function" then
                ch:setVariable("isResting", false)
                ch:setVariable("SitGround", false)
                ch:setVariable("Sitting", false)
                ch:setVariable("Lying", false)
                ch:setVariable("ALifeSitFurniture", false)
                ch:setVariable("ALifeSitGround", false)
            end
        end)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Vou descansar um pouco." or "De volta em pe!")
    return flag
end

local function isRestTileOccupied(tx, ty, tz, selfChar)
    local selfMd = (selfChar and type(selfChar.getModData) == "function") and selfChar:getModData() or nil
    local selfId = selfMd and selfMd.livingSurvivorId or nil

    local p = (type(getPlayer) == "function") and getPlayer() or nil
    if p and (not (type(p.isDead) == "function" and p:isDead())) then
        local pz = math.floor((tonumber(p:getZ()) or 0) + 0.5)
        if pz == tz then
            local dx = (tonumber(p:getX()) or 0) - tx
            local dy = (tonumber(p:getY()) or 0) - ty
            -- O PlayerSitOnFurnitureState do PZ levanta o jogador se houver um IsoZombie visivel nos
            -- quadrados vizinhos; por isso NPCs nunca devem descansar encostados no jogador.
            if (dx * dx + dy * dy) <= (2.0 * 2.0) then
                return true
            end
        end
    end

    for otherId, st in pairs(LivingWorldNPC.aiState or {}) do
        if otherId ~= selfId and st and st.restTargetX and st.restTargetY then
            local oz = math.floor((tonumber(st.restTargetZ) or 0) + 0.5)
            if oz == tz then
                local dx = st.restTargetX - tx
                local dy = st.restTargetY - ty
                if (dx * dx + dy * dy) <= (0.55 * 0.55) then
                    return true
                end
            end
        end
    end

    for otherId, comp in pairs(LivingWorldNPC.companions or {}) do
        if otherId ~= selfId and comp and comp ~= selfChar and not comp:isDead() then
            local oz = math.floor((tonumber(comp:getZ()) or 0) + 0.5)
            if oz == tz then
                local dx = (tonumber(comp:getX()) or 0) - tx
                local dy = (tonumber(comp:getY()) or 0) - ty
                if (dx * dx + dy * dy) <= (0.65 * 0.65) then
                    return true
                end
            end
        end
    end
    return false
end

-- Ponto de descanso no chao longe do jogador (>= 3 tiles): evita que o NPC (IsoZombie visivel)
-- encoste no jogador sentado/dormindo, o que faz o PZ levanta-lo automaticamente.
function LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, player)
    if not player then return cX, cY, cZ end
    local px, py = tonumber(player:getX()) or cX, tonumber(player:getY()) or cY
    local dx, dy = cX - px, cY - py
    local d = math.sqrt(dx * dx + dy * dy)
    if d >= 3.0 then return cX, cY, cZ end
    if d < 0.05 then dx, dy, d = 1.0, 0.0, 1.0 end
    local tx = px + (dx / d) * 3.2
    local ty = py + (dy / d) * 3.2
    local sq = nil
    if type(LivingWorldNPC.findSafeSquareNear) == "function" then
        sq = LivingWorldNPC.findSafeSquareNear(tx, ty, cZ)
    end
    if sq then
        return sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
    end
    return tx, ty, cZ
end

function LivingWorldNPC._internal.findNearbyRestFurniture(char, radius)
    if not char then return nil, nil, nil, nil, nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil, nil, nil, nil, nil end
    local cx, cy, cz = math.floor(char:getX()), math.floor(char:getY()), math.floor((char:getZ() or 0) + 0.5)
    local r = radius or 14
    local bestDistSq = 999999
    local bx, by, bz, bName, bObj = nil, nil, nil, nil, nil

    for dx = -r, r do
        for dy = -r, r do
            local dSq = dx * dx + dy * dy
            if dSq < bestDistSq then
                local sq = cell:getGridSquare(cx + dx, cy + dy, cz)
                if sq and type(sq.getObjects) == "function" then
                    local objs = sq:getObjects()
                    if objs and type(objs.size) == "function" then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if obj and type(obj.getSprite) == "function" then
                                local sp = obj:getSprite()
                                local spName = ""
                                if sp and type(sp.getName) == "function" then
                                    spName = string.lower(tostring(sp:getName() or ""))
                                end
                                local props = sp and type(sp.getProperties) == "function" and sp:getProperties() or nil
                                local cn, gn = "", ""
                                local isSeatProp = false
                                local isBedProp = false
                                if props then
                                    if type(props.Val) == "function" then
                                        cn = string.lower(tostring(props:Val("CustomName") or ""))
                                        gn = string.lower(tostring(props:Val("GroupName") or ""))
                                    end
                                    if type(props.Is) == "function" then
                                        pcall(function()
                                            if props:Is("IsChair") or props:Is("IsSeat") then isSeatProp = true end
                                            if props:Is("Bed") then isBedProp = true end
                                        end)
                                    end
                                end
                                local combined = gn .. " " .. cn .. " " .. spName
                                local matched = nil
                                if isBedProp or string.find(combined, "bed") or string.find(combined, "mattress") or string.find(spName, "furniture_bedding") then
                                    matched = "cama"
                                elseif string.find(combined, "couch") or string.find(combined, "sofa") then
                                    matched = "sofa"
                                elseif string.find(combined, "armchair") then
                                    matched = "poltrona"
                                elseif isSeatProp or string.find(combined, "chair") or string.find(combined, "stool") or string.find(combined, "bench") or string.find(spName, "furniture_seating") then
                                    matched = "cadeira"
                                end
                                if matched then
                                    local candX, candY = cx + dx + 0.5, cy + dy + 0.5
                                    if not isRestTileOccupied(candX, candY, cz, char) then
                                        bestDistSq = dSq
                                        bx, by, bz, bName, bObj = candX, candY, cz, matched, obj
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return bx, by, bz, bName, bObj
end

local function stringToIsoDirection(raw)
    if not raw or not IsoDirections then return nil end
    local s = string.upper(tostring(raw))
    if s == "N" or s == "NORTH" then return IsoDirections.N end
    if s == "S" or s == "SOUTH" then return IsoDirections.S end
    if s == "E" or s == "EAST" then return IsoDirections.E end
    if s == "W" or s == "WEST" then return IsoDirections.W end
    if s == "NE" then return IsoDirections.NE end
    if s == "NW" then return IsoDirections.NW end
    if s == "SE" then return IsoDirections.SE end
    if s == "SW" then return IsoDirections.SW end
    return IsoDirections[s]
end

local function resolveFurnitureFacingDir(furnitureObj)
    if not furnitureObj then return nil end
    local dir = nil
    pcall(function()
        if SeatingManager and type(SeatingManager.getInstance) == "function" then
            local sm = SeatingManager.getInstance()
            if sm and type(sm.getFacingDirection) == "function" then
                local d = sm:getFacingDirection(furnitureObj)
                if d ~= nil then
                    dir = stringToIsoDirection(d) or d
                end
            end
        end
    end)
    if not dir then
        pcall(function()
            if type(furnitureObj.getFacing) == "function" then
                local f = furnitureObj:getFacing()
                if f ~= nil then
                    dir = stringToIsoDirection(f) or f
                end
            end
        end)
    end
    return dir
end

local function applyFacingDirStrict(char, seatDir)
    if not char or not seatDir then return end
    pcall(function()
        if type(char.setDir) == "function" then
            char:setDir(seatDir)
        end
        if type(char.faceDirection) == "function" then
            char:faceDirection(seatDir)
        end
        if type(seatDir.ToVector) == "function" and type(char.setForwardDirection) == "function" then
            local v = seatDir:ToVector()
            if v then char:setForwardDirection(v) end
        end
    end)
end

function LivingWorldNPC._internal.applyNpcRestVisual(char, furnitureName, furnitureObj, targetX, targetY, targetZ)
    if not char or char:isDead() then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    local alreadyResting = md and md.livingVisuallyResting == true
    if md then md.livingVisuallyResting = true end

    pcall(function()
        if type(char.setMoving) == "function" then char:setMoving(false) end
        if type(char.setRunning) == "function" then char:setRunning(false) end
        if type(char.setVariable) == "function" then
            char:setVariable("isResting", true)
            char:setVariable("bMoving", false)
            char:setVariable("bPathfind", false)
            char:setVariable("ALifeActor", true)
        end

        if furnitureName == "cama" then
            if type(char.setSitOnGround) == "function" then char:setSitOnGround(false) end
            if type(char.setOnFloor) == "function" then char:setOnFloor(true) end
            safeSetVar(char, "ALifeSitFurniture", false)
            safeSetVar(char, "ALifeSitGround", false)
            if type(char.setVariable) == "function" then
                char:setVariable("bOnFloor", true)
                char:setVariable("Lying", true)
                char:setVariable("SitGround", false)
                char:setVariable("Sitting", false)
            end
            if (not alreadyResting) and ZombieOnGroundState ~= nil and type(char.changeState) == "function" then
                char:changeState(ZombieOnGroundState.instance())
            end
        elseif furnitureName == "cadeira" or furnitureName == "sofa" or furnitureName == "poltrona" then
            -- Calcula o centro exato do movel (ou tile alvo) e desliga colisao enquanto sentada
            -- para a fisica do PZ nao empurrar o IsoZombie para fora da cadeira (efeito vai-e-vem).
            local sx, sy, sz = targetX, targetY, targetZ or char:getZ()
            if furnitureObj and type(furnitureObj.getSquare) == "function" then
                local fSq = furnitureObj:getSquare()
                if fSq then
                    sx = fSq:getX() + 0.5
                    sy = fSq:getY() + 0.5
                    sz = fSq:getZ()
                end
            end
            if type(char.setCollidable) == "function" then char:setCollidable(false) end
            if type(char.setBlockMovement) == "function" then char:setBlockMovement(false) end
            if type(char.setPath2) == "function" then char:setPath2(nil) end
            if sx and sy and type(LivingWorldNPC.moveCharacterInstant) == "function" then
                local drift = math.sqrt((char:getX() - sx)^2 + (char:getY() - sy)^2)
                local dzDrift = math.abs((char:getZ() or 0) - (sz or 0))
                if (not alreadyResting) or drift > 0.04 or dzDrift > 0.1 then
                    LivingWorldNPC.moveCharacterInstant(char, sx, sy, sz)
                end
            end
            -- Sempre aponta para a frente do movel (SeatingManager retorna String "N"/"S"/"E"/"W" -> IsoDirections)
            local seatDir = resolveFurnitureFacingDir(furnitureObj)
            if seatDir then
                applyFacingDirStrict(char, seatDir)
            end
            if type(char.setSitOnGround) == "function" then char:setSitOnGround(false) end
            if type(char.setOnFloor) == "function" then char:setOnFloor(false) end
            -- Animacao nativa de sentar do player (Bob_SatChair) via AnimSet ALifeSitFurniture
            safeSetVar(char, "ALifeSitFurniture", true)
            safeSetVar(char, "ALifeSitGround", false)
            if type(char.setVariable) == "function" then
                char:setVariable("SitGround", false)
                char:setVariable("Sitting", true)
                char:setVariable("Lying", false)
                char:setVariable("bOnFloor", false)
            end
            if (not alreadyResting) and ZombieIdleState ~= nil and type(char.changeState) == "function" then
                char:changeState(ZombieIdleState.instance())
            end
        else
            -- Sentar no chao: animacao nativa do player (Bob_SitGround_Idle) via AnimSet ALifeSitGround
            if type(char.setSitOnGround) == "function" then char:setSitOnGround(true) end
            if type(char.setOnFloor) == "function" then char:setOnFloor(false) end
            safeSetVar(char, "ALifeSitFurniture", false)
            safeSetVar(char, "ALifeSitGround", true)
            if type(char.setVariable) == "function" then
                char:setVariable("SitGround", true)
                char:setVariable("Sitting", true)
                char:setVariable("Lying", false)
                char:setVariable("bOnFloor", false)
            end
            if (not alreadyResting) and ZombieIdleState ~= nil and type(char.changeState) == "function" then
                char:changeState(ZombieIdleState.instance())
            end
        end
    end)
end

function LivingWorldNPC._internal.stopNpcRestVisual(char)
    if not char then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    local wasResting = (md and md.livingVisuallyResting == true) or false
    if md then md.livingVisuallyResting = false end
    pcall(function()
        if type(char.isSitOnGround) == "function" and char:isSitOnGround() then wasResting = true end
        if type(char.isOnFloor) == "function" and char:isOnFloor() then wasResting = true end
        if type(char.getVariableBoolean) == "function" then
            if char:getVariableBoolean("isResting") or char:getVariableBoolean("SitGround")
                or char:getVariableBoolean("Sitting") or char:getVariableBoolean("Lying")
                or char:getVariableBoolean("ALifeSitFurniture") or char:getVariableBoolean("ALifeSitGround") then
                wasResting = true
            end
        end
        if type(char.setSitOnGround) == "function" then char:setSitOnGround(false) end
        if type(char.setOnFloor) == "function" and wasResting then char:setOnFloor(false) end
        if wasResting then
            if type(char.setCollidable) == "function" then char:setCollidable(true) end
            if type(char.setBlockMovement) == "function" then char:setBlockMovement(true) end
        end
        safeSetVar(char, "ALifeSitFurniture", false)
        safeSetVar(char, "ALifeSitGround", false)
        if type(char.setVariable) == "function" then
            char:setVariable("isResting", false)
            char:setVariable("SitGround", false)
            char:setVariable("Sitting", false)
            char:setVariable("Lying", false)
            if wasResting then char:setVariable("bOnFloor", false) end
        end
        if wasResting and type(char.reportEvent) == "function" then
            char:reportEvent("EventGetUp")
        end
    end)
end

function LivingWorldNPC._internal.applyNpcStandUp(char)
    if not char then return end
    pcall(function()
        if type(char.setOnFloor) == "function" then char:setOnFloor(false) end
        if type(char.setKnockedDown) == "function" then char:setKnockedDown(false) end
        if type(char.setCrawler) == "function" then char:setCrawler(false) end
        if type(char.setFallOnFront) == "function" then char:setFallOnFront(false) end
        if type(char.setStaggerBack) == "function" then char:setStaggerBack(false) end
        if type(char.setHitReaction) == "function" then char:setHitReaction("") end
        if type(char.setHitForce) == "function" then char:setHitForce(0.0) end
        if type(char.setCollidable) == "function" then char:setCollidable(true) end
        if type(char.setBlockMovement) == "function" then char:setBlockMovement(true) end
        if ZombieGetUpState ~= nil and type(char.changeState) == "function" then
            char:changeState(ZombieGetUpState.instance())
        elseif ZombieIdleState ~= nil and type(char.changeState) == "function" then
            char:changeState(ZombieIdleState.instance())
        end
        if type(char.resetModelNextFrame) == "function" then char:resetModelNextFrame() end
    end)
end


return LivingWorldNPC
