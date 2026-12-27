--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcRest.lua
    Descricao: Modo de descanso usando LivingNpcActorLib + SeatingManager (B42).
      - Caminha sempre ate o tile walkable na frente/lado da cadeira (nunca no tile solido da cadeira).
      - Usa SeatingManager:getTranslation + setSittingOnFurniture + SitOnFurnitureStarted
        para alinhar altura e assento exatamente como o player (sem sentar no ar).
      - Delega trava de 60 FPS para ActorLib.onZombieUpdate (sem tremor/vibracao).
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"
local ActorLib = require "npc/LivingNpcActorLib"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end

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

function LivingWorldNPC.clearNpcRestState(st, char)
    if st then
        st.restTargetX = nil
        st.restTargetY = nil
        st.restTargetZ = nil
        st.restFurnitureName = nil
        st.restFurnitureObj = nil
        st.restPlan = nil
        st.restPhase = nil
        st.restWalkStartMs = nil
        st.restPrevX = nil
        st.restPrevY = nil
        st.restStuckSinceMs = nil
        st.restActionName = nil
        st.restActionUntilMs = nil
        st.restActionNextMs = nil
    end
    if char and not char:isDead() then
        LivingWorldNPC._internal.stopNpcRestVisual(char)
    end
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
        st.restTriggeredByPlayer = false
        st.idleStartedMs = getNowMs()
        st.idleAnchorX = nil
        st.idleAnchorY = nil
        st.idleAnchorZ = nil
    end
    LivingWorldNPC.clearNpcRestState(st, (not flag) and ch or nil)
    if ch and not ch:isDead() and not flag then
        LivingWorldNPC._internal.applyNpcStandUp(ch)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Vou descansar um pouco." or "De volta em pe!")
    return flag
end

local function isRestSpotReservedByOthers(tx, ty, tz, seatX, seatY, selfChar, minPlayerChebyshev)
    local selfMd = (selfChar and type(selfChar.getModData) == "function") and selfChar:getModData() or nil
    local selfId = selfMd and selfMd.livingSurvivorId or nil
    local checkX = seatX or tx
    local checkY = seatY or ty
    local floorZ = math.floor((tonumber(tz) or 0) + 0.5)

    local p = (type(getPlayer) == "function") and getPlayer() or nil
    if p and (not (type(p.isDead) == "function" and p:isDead())) then
        local pz = math.floor((tonumber(p:getZ()) or 0) + 0.5)
        if pz == floorZ then
            local dx = math.abs((tonumber(p:getX()) or 0) - checkX)
            local dy = math.abs((tonumber(p:getY()) or 0) - checkY)
            local d = math.sqrt(dx * dx + dy * dy)
            -- PlayerSitOnFurnitureState.isVisibleZombieNearby acorda o jogador apenas
            -- no anel de 1 tile ao redor do jogador. Para moveis, >= 1.55 tiles basta;
            -- para chao, mantém uma margem confortavel.
            local limit = minPlayerChebyshev or 1.55
            if d < limit then
                return true
            end
        end
    end

    for otherId, st in pairs(LivingWorldNPC.aiState or {}) do
        if otherId ~= selfId and st then
            local ox = (st.restPlan and st.restPlan.seatX) or st.restTargetX
            local oy = (st.restPlan and st.restPlan.seatY) or st.restTargetY
            local oz = (st.restPlan and st.restPlan.seatZ) or st.restTargetZ
            if ox and oy and math.floor((tonumber(oz) or 0) + 0.5) == floorZ then
                local d = ActorLib.dist2D(ox, oy, checkX, checkY)
                if d <= 0.75 then
                    return true
                end
            end
        end
    end

    for otherId, comp in pairs(LivingWorldNPC.companions or {}) do
        if otherId ~= selfId and comp and comp ~= selfChar and not comp:isDead() then
            local oz = math.floor((tonumber(comp:getZ()) or 0) + 0.5)
            if oz == floorZ then
                local d = ActorLib.dist2D(tonumber(comp:getX()) or 0, tonumber(comp:getY()) or 0, checkX, checkY)
                if d <= 0.65 then
                    return true
                end
            end
        end
    end
    return false
end

function LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, player, selfChar)
    local floorZ = math.floor((tonumber(cZ) or 0) + 0.5)
    local px = player and tonumber(player:getX()) or cX
    local py = player and tonumber(player:getY()) or cY

    local function spotValid(x, y)
        local cell = type(getCell) == "function" and getCell() or nil
        if not cell then return true end
        local sq = cell:getGridSquare(math.floor(x), math.floor(y), floorZ)
        if not ActorLib.isSquareWalkable(sq) then return false end
        return not isRestSpotReservedByOthers(x, y, floorZ, x, y, selfChar, 2.2)
    end

    -- Se a posicao atual do NPC ja e livre, walkable e longe o suficiente do player, fica nela
    if spotValid(cX, cY) then
        local sq = type(getCell) == "function" and getCell():getGridSquare(math.floor(cX), math.floor(cY), floorZ) or nil
        if sq then
            return sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
        end
        return cX, cY, floorZ
    end

    -- Procura o quadrado walkable livre mais proximo entre 2.3 e 4.0 tiles ao redor do player
    local dx, dy = cX - px, cY - py
    local baseAng = (dx * dx + dy * dy >= 0.01) and math.atan2(dy, dx) or 0
    for r = 2.4, 4.2, 0.8 do
        for step = 0, 7 do
            local ang = baseAng + (step * math.pi / 4.0)
            local tx = px + math.cos(ang) * r
            local ty = py + math.sin(ang) * r
            local cell = type(getCell) == "function" and getCell() or nil
            local sq = cell and cell:getGridSquare(math.floor(tx), math.floor(ty), floorZ) or nil
            if sq and ActorLib.isSquareWalkable(sq) then
                local sx, sy, sz = sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ()
                if not isRestSpotReservedByOthers(sx, sy, sz, sx, sy, selfChar, 2.2) then
                    return sx, sy, sz
                end
            end
        end
    end

    local sqFallback = type(LivingWorldNPC.findSafeSquareNear) == "function"
        and LivingWorldNPC.findSafeSquareNear(cX, cY, floorZ) or nil
    if sqFallback and ActorLib.isSquareWalkable(sqFallback) then
        return sqFallback:getX() + 0.5, sqFallback:getY() + 0.5, sqFallback:getZ()
    end
    return cX, cY, floorZ
end

local function classifyFurnitureLabel(obj)
    local sp = obj and obj.getSprite and obj:getSprite() or nil
    local spName = (sp and sp.getName and string.lower(tostring(sp:getName() or ""))) or ""
    local props = sp and sp.getProperties and sp:getProperties() or nil
    local gn, cn = "", ""
    if props and props.get then
        pcall(function()
            gn = string.lower(tostring(props:get("GroupName") or ""))
            cn = string.lower(tostring(props:get("CustomName") or ""))
        end)
    end
    local combined = gn .. " " .. cn .. " " .. spName
    if string.find(combined, "couch") or string.find(combined, "sofa") or string.find(combined, "loveseat") then
        return "sofa"
    elseif string.find(combined, "armchair") or string.find(combined, "recliner") then
        return "poltrona"
    end
    return "cadeira"
end

-- Retorna: approachX, approachY, approachZ, matchedName, obj, seatPlan
function LivingWorldNPC._internal.findNearbyRestFurniture(char, radius)
    if not char then return nil, nil, nil, nil, nil, nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil, nil, nil, nil, nil, nil end

    local cx, cy = math.floor(char:getX()), math.floor(char:getY())
    local cz = math.floor((char:getZ() or 0) + 0.5)
    local r = radius or 14

    local bestPlan = nil
    local bestLabel = nil
    local bestDistSq = 999999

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
                            local plan = ActorLib.resolveFurnitureSeatPlan(char, obj, function(fx, fy, fz, sx, sy)
                                return isRestSpotReservedByOthers(fx + 0.5, fy + 0.5, fz, sx, sy, char, 1.45)
                            end)
                            if plan then
                                bestDistSq = dSq
                                bestPlan = plan
                                bestLabel = classifyFurnitureLabel(obj)
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    if not bestPlan then
        return nil, nil, nil, nil, nil, nil
    end
    return bestPlan.approachX, bestPlan.approachY, bestPlan.approachZ, bestLabel, bestPlan.obj, bestPlan
end

function LivingWorldNPC._internal.applyNpcRestVisual(char, furnitureName, furnitureObj, targetX, targetY, targetZ, seatPlan)
    if not char or char:isDead() then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if md then md.livingVisuallyResting = true end

    safeSetVar(char, "isResting", true)
    safeSetVar(char, "ALifeActor", true)

    if seatPlan and seatPlan.obj and furnitureName ~= "chao" and furnitureName ~= "cama" then
        ActorLib.enterFurnitureSit(char, seatPlan)
    elseif furnitureName == "cama" then
        ActorLib.enterGroundSit(char, targetX or char:getX(), targetY or char:getY(), targetZ or char:getZ(), char:getDir())
        pcall(function()
            if char.setOnFloor then char:setOnFloor(true) end
            safeSetVar(char, "bOnFloor", true)
            safeSetVar(char, "Lying", true)
            safeSetVar(char, "ALifeSitGround", false)
            if ZombieOnGroundState ~= nil and char.changeState then
                char:changeState(ZombieOnGroundState.instance())
            end
        end)
    else
        local sx = targetX or char:getX()
        local sy = targetY or char:getY()
        local sz = targetZ or char:getZ()
        -- Olha levemente para o jogador / para fora ao sentar no chao
        local p = type(getPlayer) == "function" and getPlayer() or nil
        local dir = char.getDir and char:getDir() or (IsoDirections and IsoDirections.S)
        if p then
            local _, dName = ActorLib.deltaToCardinalDir(p:getX() - sx, p:getY() - sy)
            dir = ActorLib.stringToDir(dName) or dir
        end
        ActorLib.enterGroundSit(char, sx, sy, sz, dir)
    end
end

function LivingWorldNPC._internal.stopNpcRestVisual(char)
    if not char then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    local wasResting = (md and md.livingVisuallyResting == true) or ActorLib.isPoseLocked(char)
    if md then md.livingVisuallyResting = false end

    if wasResting then
        local lock = ActorLib.getPoseLock(char)
        if lock and (lock.mode == "sit_furniture" or lock.mode == "sit_ground" or lock.mode == "rest_action") then
            ActorLib.clearPoseLock(char, lock.approachX or lock.x, lock.approachY or lock.y, lock.approachZ or lock.z)
        else
            ActorLib.clearActionAnimVars(char)
        end
    end

    pcall(function()
        if type(char.setSitOnGround) == "function" then char:setSitOnGround(false) end
        if type(char.setOnFloor) == "function" and wasResting then char:setOnFloor(false) end
        if type(char.clearVariable) == "function" then
            char:clearVariable("ALifeRestAction")
        else
            safeSetVar(char, "ALifeRestAction", "")
        end
        safeSetVar(char, "isResting", false)
        safeSetVar(char, "SitGround", false)
        safeSetVar(char, "Sitting", false)
        safeSetVar(char, "Lying", false)
        if wasResting then
            safeSetVar(char, "bOnFloor", false)
        end
    end)
end

local function randRangeMs(minMs, maxMs)
    local span = math.max(1, maxMs - minMs)
    local r = (ZombRand and ZombRand(span + 1)) or math.random(0, span)
    return minMs + r
end

local function getRestFacingDir(sx, sy, player, char, plan)
    if plan and (plan.facingDir or plan.facingStr) then
        return plan.facingDir or plan.facingStr
    end
    local dir = char and char.getDir and char:getDir() or (IsoDirections and IsoDirections.S)
    if player and sx and sy then
        local _, dName = ActorLib.deltaToCardinalDir(player:getX() - sx, player:getY() - sy)
        dir = ActorLib.stringToDir(dName) or dir
    end
    return dir
end

local function pickNextRestAction(isGround, panic)
    local r = (ZombRand and ZombRand(100)) or math.random(0, 99)
    -- Com panico moderado+, NPC tende a fumar ou aquecer as maos para acalmar os nervos
    if (tonumber(panic) or 0) >= 20.0 and r < 42 then
        return "smoke", randRangeMs(7500, 11000)
    end
    if isGround then
        if r < 22 then return "doze", randRangeMs(7000, 11000) end
        if r < 40 then return "warm_hands", randRangeMs(6500, 10000) end
        if r < 58 then return "smoke", randRangeMs(7500, 11000) end
        if r < 72 then return "read_book", randRangeMs(8000, 12000) end
        if r < 82 then return "read_news", randRangeMs(7000, 10500) end
        if r < 89 then return "yawn", 3400 end
        if r < 94 then return "write_journal", randRangeMs(7000, 10000) end
        if r < 97 then return "look_photo", randRangeMs(5500, 8000) end
        return "tea_sip", randRangeMs(6000, 9000)
    else
        -- Cadeira / movel
        if r < 26 then return "smoke", randRangeMs(7500, 11000) end
        if r < 48 then return "read_book", randRangeMs(8000, 12000) end
        if r < 64 then return "read_news", randRangeMs(7000, 10500) end
        if r < 74 then return "yawn", 3400 end
        if r < 84 then return "write_journal", randRangeMs(7000, 10000) end
        if r < 92 then return "tea_sip", randRangeMs(6000, 9000) end
        return "look_photo", randRangeMs(5500, 8000)
    end
end

local function restoreRestingSitPose(char, st, p)
    if not char or not st then return end
    if st.restPlan and st.restPlan.obj and st.restFurnitureName ~= "chao" and st.restFurnitureName ~= "cama" then
        ActorLib.enterFurnitureSit(char, st.restPlan)
    else
        local sx = st.restTargetX or char:getX()
        local sy = st.restTargetY or char:getY()
        local sz = st.restTargetZ or char:getZ()
        local dir = getRestFacingDir(sx, sy, p, char, nil)
        ActorLib.enterGroundSit(char, sx, sy, sz, dir)
    end
end

function LivingWorldNPC._internal.stepNpcRestAction(char, npc, s, st, p, nowMs)
    if not char or not st or not s then return end
    if st.restFurnitureName == "cama" then return end

    local isGround = (st.restFurnitureName == "chao" or not st.restPlan or not st.restPlan.obj)
    if not st.restActionNextMs then
        st.restActionNextMs = nowMs + randRangeMs(4500, 9500)
        return
    end

    if st.restActionName then
        if nowMs >= (st.restActionUntilMs or 0) then
            st.restActionName = nil
            st.restActionUntilMs = nil
            st.restActionNextMs = nowMs + randRangeMs(9000, 16500)
            restoreRestingSitPose(char, st, p)
        end
        return
    end

    if nowMs < (st.restActionNextMs or 0) then
        return
    end

    local panic = tonumber(s.panic) or 0
    local action, durMs = pickNextRestAction(isGround, panic)
    local lock = ActorLib.getPoseLock(char)
    if isGround and (action == "doze" or action == "warm_hands") and lock and lock.mode == "sit_ground" then
        lock.restAction = action
        lock.hideWeapon = true
        st.restActionName = action
        st.restActionUntilMs = nowMs + durMs
        return
    end

    -- Acoes de pe/em frente a cadeira ou levantando brevemente do ponto no chao
    local ax = (st.restPlan and st.restPlan.approachX) or st.restTargetX or char:getX()
    local ay = (st.restPlan and st.restPlan.approachY) or st.restTargetY or char:getY()
    local az = (st.restPlan and st.restPlan.approachZ) or st.restTargetZ or char:getZ()
    local dir = getRestFacingDir(ax, ay, p, char, st.restPlan)
    if ActorLib.enterRestAction(char, action, ax, ay, az, dir) then
        st.restActionName = action
        st.restActionUntilMs = nowMs + durMs
        if action == "smoke" then
            pcall(function()
                if type(char.playSound) == "function" then
                    char:playSound("Lighter")
                end
            end)
        end
    else
        st.restActionNextMs = nowMs + 5000
    end
end

function LivingWorldNPC._internal.applyNpcStandUp(char)
    if not char then return end
    LivingWorldNPC._internal.stopNpcRestVisual(char)
    pcall(function()
        if type(char.setOnFloor) == "function" then char:setOnFloor(false) end
        if type(char.setKnockedDown) == "function" then char:setKnockedDown(false) end
        if type(char.setCrawler) == "function" then char:setCrawler(false) end
        if type(char.setFallOnFront) == "function" then char:setFallOnFront(false) end
        if type(char.setStaggerBack) == "function" then char:setStaggerBack(false) end
        if type(char.setHitReaction) == "function" then char:setHitReaction("") end
        if type(char.setHitForce) == "function" then char:setHitForce(0.0) end
        if type(char.setCollidable) == "function" then char:setCollidable(true) end
        if type(char.setSolid) == "function" then char:setSolid(true) end
        if type(char.setIgnoreMovement) == "function" then char:setIgnoreMovement(false) end
        if ZombieIdleState ~= nil and type(char.changeState) == "function" then
            char:changeState(ZombieIdleState.instance())
        end
    end)
end

-- Unificado para os modos Seguindo e Aguardando: caminha ate quadrado livre (approach)
-- sem andar em circulos, e senta perfeitamente alinhado via ActorLib.
function LivingWorldNPC.updateNpcRestBehavior(char, npc, s, st, p, order, cX, cY, cZ, restRadius)
    if not char or char:isDead() or not st then return false end
    local nowMs = getNowMs()

    -- Se ja esta sentado em movel/chao (ou em acao de descanso) e o movel ainda existe, deixa ActorLib (60 FPS) manter a pose sem tremer
    if st.restPhase == "sitting" then
        local lock = ActorLib.getPoseLock(char)
        if lock and lock.active and (lock.mode == "sit_furniture" or lock.mode == "sit_ground" or lock.mode == "rest_action") then
            if lock.objectInvalidated then
                -- Movel foi desmontado/destruido enquanto NPC sentava: reavalia
                LivingWorldNPC.clearNpcRestState(st, char)
            else
                LivingWorldNPC._internal.stepNpcRestAction(char, npc, s, st, p, nowMs)
                return true
            end
        end
    end

    -- Escolhe destino inicial de descanso (quadrado livre de abordagem da cadeira OU ponto livre no chao)
    if not st.restTargetX then
        local ax, ay, az, fName, fObj, plan = LivingWorldNPC._internal.findNearbyRestFurniture(char, restRadius or 14)
        if ax and ay and plan then
            st.restTargetX = ax
            st.restTargetY = ay
            st.restTargetZ = az
            st.restFurnitureName = fName
            st.restFurnitureObj = fObj
            st.restPlan = plan
        else
            local gx, gy, gz = LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, p, char)
            st.restTargetX = gx
            st.restTargetY = gy
            st.restTargetZ = gz
            st.restFurnitureName = "chao"
            st.restFurnitureObj = nil
            st.restPlan = nil
        end
        st.restPhase = "walking"
        st.restWalkStartMs = nowMs
        st.restPrevX = cX
        st.restPrevY = cY
        st.restStuckSinceMs = nil
    end

    local distRest = ActorLib.dist2D(cX, cY, st.restTargetX, st.restTargetY)
    local dzRest = math.abs((st.restTargetZ or cZ) - cZ)

    -- Chegou no tile de abordagem do movel ou no ponto do chao -> senta de verdade!
    if distRest <= 0.75 and dzRest < 0.8 then
        st.restPhase = "sitting"
        LivingWorldNPC.stopMove(char)
        if order ~= "Seguindo" then
            local md = type(char.getModData) == "function" and char:getModData() or nil
            if md then
                md.anchorX = st.restTargetX
                md.anchorY = st.restTargetY
                md.anchorZ = st.restTargetZ or cZ
            end
        end
        LivingWorldNPC._internal.applyNpcRestVisual(
            char,
            st.restFurnitureName,
            st.restFurnitureObj,
            st.restTargetX,
            st.restTargetY,
            st.restTargetZ or cZ,
            st.restPlan
        )
        return false
    end

    -- Detecta se travou tentando alcancar a cadeira (em vez de andar em circulos ou teleportar no ar!)
    local stepMoved = ActorLib.dist2D(cX, cY, st.restPrevX or cX, st.restPrevY or cY)
    st.restPrevX = cX
    st.restPrevY = cY
    if stepMoved < 0.06 then
        if not st.restStuckSinceMs then st.restStuckSinceMs = nowMs end
    else
        st.restStuckSinceMs = nil
    end

    local walkElapsed = nowMs - (st.restWalkStartMs or nowMs)
    local stuckMs = st.restStuckSinceMs and (nowMs - st.restStuckSinceMs) or 0

    if walkElapsed >= 5500 or stuckMs >= 2000 then
        -- Falhou ao alcancar cadeira (caminho bloqueado por outra mesa/NPC):
        -- NUNCA teleporta no ar perto da cadeira! Muda limpo para sentar no chao no tile walkable mais proximo.
        if st.restFurnitureName ~= "chao" then
            local gx, gy, gz = LivingWorldNPC.pickRestSpotAwayFromPlayer(cX, cY, cZ, p, char)
            st.restTargetX = gx
            st.restTargetY = gy
            st.restTargetZ = gz
            st.restFurnitureName = "chao"
            st.restFurnitureObj = nil
            st.restPlan = nil
            st.restWalkStartMs = nowMs
            st.restStuckSinceMs = nil
            distRest = ActorLib.dist2D(cX, cY, gx, gy)
            if distRest <= 1.1 then
                st.restPhase = "sitting"
                LivingWorldNPC.stopMove(char)
                LivingWorldNPC._internal.applyNpcRestVisual(char, "chao", nil, cX, cY, cZ, nil)
                return false
            end
        else
            -- Ja estava tentando ir para ponto no chao e travou: senta aqui mesmo onde tem chao valido
            local curSq = char.getCurrentSquare and char:getCurrentSquare() or nil
            if curSq and ActorLib.isSquareWalkable(curSq) then
                st.restTargetX, st.restTargetY, st.restTargetZ = cX, cY, cZ
                st.restPhase = "sitting"
                LivingWorldNPC.stopMove(char)
                LivingWorldNPC._internal.applyNpcRestVisual(char, "chao", nil, cX, cY, cZ, nil)
                return false
            end
        end
    end

    LivingWorldNPC.updatePendingCloseDoors(char, p)
    LivingWorldNPC.tryOpenDoorAhead(char, st.restTargetX, st.restTargetY, true)
    local isRun = (distRest > 2.2)
    LivingWorldNPC.issueMove(char, st.restTargetX, st.restTargetY, st.restTargetZ or cZ, isRun)
    return isRun
end

return LivingWorldNPC
