--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcCombat.lua
    Descricao: Combate, aggro de zumbis, linha de visao, imortalidade, morte real, guarda Visceral e hostilidade.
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

function LivingWorldNPC._internal.getNowMs()
    if type(getTimestampMs) == "function" then
        return getTimestampMs()
    end
    return os.time() * 1000
end

local function driveZombieTowardNpc(z, npcChar)
    if not z or not npcChar or z:isDead() or npcChar:isDead() then return end
    local nX, nY, nZ = npcChar:getX(), npcChar:getY(), math.floor((npcChar:getZ() or 0) + 0.5)
    pcall(function()
        if type(z.setTarget) == "function" then z:setTarget(npcChar) end
        if type(z.setUseless) == "function" then z:setUseless(false) end
        if type(z.pathToLocationF) == "function" then
            z:pathToLocationF(nX, nY, nZ)
        elseif type(z.getPathFindBehavior2) == "function" then
            local b = z:getPathFindBehavior2()
            if b then b:pathToLocationF(nX, nY, nZ) end
        end
        if WalkTowardState ~= nil and type(z.getCurrentState) == "function" and type(z.changeState) == "function" then
            local cur = z:getCurrentState()
            if cur == ZombieIdleState.instance() then
                z:changeState(WalkTowardState.instance())
            end
        end
    end)
end

function LivingWorldNPC.attractNearbyZombiesToNpc(char, radius)
    if not char or char:isDead() then return end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return end
    local zList = cell:getZombieList()
    if not zList then return end
    local nX, nY, nZ = char:getX(), char:getY(), char:getZ()
    local maxDistSq = (radius or 18.0) * (radius or 18.0)
    for i = 0, zList:size() - 1 do
        local z = zList:get(i)
        if z and z ~= char and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
            local dz = math.abs((z:getZ() or 0) - (nZ or 0))
            if dz < 1.0 then
                local dx = (z:getX() or 0) - nX
                local dy = (z:getY() or 0) - nY
                if (dx * dx + dy * dy) <= maxDistSq then
                    local zKey = tostring(z)
                    local customT = LivingWorldNPC._zombieCustomTarget[zKey]
                    local engTarget = nil
                    pcall(function()
                        if type(z.getTarget) == "function" then engTarget = z:getTarget() end
                    end)
                    if (not customT and not engTarget) or customT == char then
                        LivingWorldNPC._zombieCustomTarget[zKey] = char
                        driveZombieTowardNpc(z, char)
                    end
                end
            end
        end
    end
end

function LivingWorldNPC.updateZombieTargetSwitching(npcChar, player, survivorId)
    if not npcChar or npcChar:isDead() or not player or player:isDead() then return end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return end
    local zList = cell:getZombieList()
    if not zList then return end

    local nowMs = getNowMs()
    local nX, nY, nZ = npcChar:getX(), npcChar:getY(), npcChar:getZ()
    local pX, pY, pZ = player:getX(), player:getY(), player:getZ()
    local maxScanSq = 22.0 * 22.0

    for i = 0, zList:size() - 1 do
        local z = zList:get(i)
        if z and z ~= npcChar and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
            local zX, zY, zZ = z:getX() or 0, z:getY() or 0, z:getZ() or 0
            local dzN = math.abs(zZ - (nZ or 0))
            local dzP = math.abs(zZ - (pZ or 0))
            if dzN < 1.0 and dzP < 1.0 then
                local dNpcSq = (zX - nX)^2 + (zY - nY)^2
                local dPlaSq = (zX - pX)^2 + (zY - pY)^2
                if dNpcSq <= maxScanSq or dPlaSq <= maxScanSq then
                    local zKey = tostring(z)
                    local curTarget = LivingWorldNPC._zombieCustomTarget[zKey]
                    if not curTarget then
                        pcall(function()
                            if type(z.getTarget) == "function" then curTarget = z:getTarget() end
                        end)
                    end
                    if curTarget == npcChar or curTarget == player then
                        local lastMs = LivingWorldNPC._zombieSwitchCooldowns[zKey] or 0
                        if (nowMs - lastMs) >= 5000 then
                            local dNpc = math.sqrt(dNpcSq)
                            local dPla = math.sqrt(dPlaSq)
                            local candidate = nil
                            if curTarget == npcChar and dPla < (dNpc - 0.35) then
                                candidate = player
                            elseif curTarget == player and dNpc < (dPla - 0.35) then
                                candidate = npcChar
                            end
                            if candidate then
                                LivingWorldNPC._zombieSwitchCooldowns[zKey] = nowMs
                                local switchChance = LivingWorldNPC.getZombieChangeTargetChance(survivorId)
                                local roll = (ZombRand and ZombRand(1000)) or math.random(0, 999)
                                if (roll / 1000.0) < switchChance then
                                    LivingWorldNPC._zombieCustomTarget[zKey] = candidate
                                    if candidate == npcChar then
                                        driveZombieTowardNpc(z, npcChar)
                                    else
                                        pcall(function()
                                            if type(z.setTarget) == "function" then z:setTarget(player) end
                                        end)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end


-- =========================================================================
-- IMORTALIDADE & ESCUDO CONTRA ZUMBIS / FOGO AMIGO
-- =========================================================================

function LivingWorldNPC.isNpcImmortal(survivorId)
    if not survivorId then return true end
    if LivingWorldNPC.immortalState[survivorId] == nil then
        local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
        LivingWorldNPC.immortalState[survivorId] = (s == nil or s.immortal ~= false)
    end
    return LivingWorldNPC.immortalState[survivorId] == true
end

function LivingWorldNPC.clearZombieAggroOnNpc(char)
    if not char or char:isDead() then return end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return end
    local zList = cell:getZombieList()
    if not zList then return end
    local nX, nY = char:getX(), char:getY()
    for i = 0, zList:size() - 1 do
        local z = zList:get(i)
        if z and z ~= char and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
            local isTargeting = false
            pcall(function()
                if type(z.getTarget) == "function" and z:getTarget() == char then
                    isTargeting = true
                end
            end)
            if isTargeting then
                pcall(function()
                    if type(z.setTarget) == "function" then z:setTarget(nil) end
                    if type(z.setAttackTarget) == "function" then z:setAttackTarget(nil) end
                    if type(z.setPath2) == "function" then z:setPath2(nil) end
                    if type(z.AllowRepathDelay) == "number" then z.AllowRepathDelay = 60 end
                end)
            else
                local dx = (z:getX() or 0) - nX
                local dy = (z:getY() or 0) - nY
                if (dx * dx + dy * dy) <= 16.0 then
                    pcall(function()
                        if type(z.getTarget) == "function" and z:getTarget() == char then
                            z:setTarget(nil)
                        end
                    end)
                end
            end
        end
    end
end

function LivingWorldNPC.findZombieThreatState(char, chaseRadius, idleRadius)
    if not char or char:isDead() then
        return { threatened = false, chased = false, nearestDist = 999, repulseX = 0, repulseY = 0, safeRadius = idleRadius or 8 }
    end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then
        return { threatened = false, chased = false, nearestDist = 999, repulseX = 0, repulseY = 0, safeRadius = idleRadius or 8 }
    end
    local zList = cell:getZombieList()
    if not zList then
        return { threatened = false, chased = false, nearestDist = 999, repulseX = 0, repulseY = 0, safeRadius = idleRadius or 8 }
    end

    local cR = tonumber(chaseRadius) or LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS
    local iR = tonumber(idleRadius) or LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS
    local scanR = math.max(cR, iR) + 4.0
    local scanRSq = scanR * scanR
    local nX, nY, nZ = char:getX(), char:getY(), char:getZ()

    local repulseX, repulseY = 0.0, 0.0
    local nearestDist = 999.0
    local chaserCount = 0

    for i = 0, zList:size() - 1 do
        local z = zList:get(i)
        if z and z ~= char and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
            local dz = math.abs((z:getZ() or 0) - (nZ or 0))
            if dz < 1.0 then
                local zx, zy = z:getX() or 0, z:getY() or 0
                local dx = nX - zx
                local dy = nY - zy
                local dSq = dx * dx + dy * dy
                if dSq <= scanRSq then
                    local dist = math.sqrt(dSq)
                    if dist < nearestDist then nearestDist = dist end

                    local isChasing = false
                    pcall(function()
                        if type(z.getTarget) == "function" and z:getTarget() == char then
                            isChasing = true
                        end
                    end)
                    if isChasing and dist <= cR + 3.0 then
                        chaserCount = chaserCount + 1
                    end

                    -- Repulsao ponderada pelo inverso da distancia para fugir suavemente de hordas
                    local safeForThis = isChasing and cR or iR
                    if dist <= safeForThis + 2.0 then
                        local inv = 1.0 / math.max(0.5, dist)
                        repulseX = repulseX + (dx * inv) * inv
                        repulseY = repulseY + (dy * inv) * inv
                    end
                end
            end
        end
    end

    local chased = (chaserCount > 0)
    local activeSafeRadius = chased and cR or iR
    local rLen = math.sqrt(repulseX * repulseX + repulseY * repulseY)
    if rLen > 0.001 then
        repulseX = repulseX / rLen
        repulseY = repulseY / rLen
    end

    return {
        threatened = (nearestDist <= activeSafeRadius),
        shouldStopFlee = (nearestDist > activeSafeRadius + 3.0),
        chased = chased,
        chaserCount = chaserCount,
        nearestDist = nearestDist,
        repulseX = repulseX,
        repulseY = repulseY,
        safeRadius = activeSafeRadius
    }
end

-- Superioridade numerica tatica em raio curto (padrao 3m):
-- Se houver ao menos 1 zumbi no raio de 3m E a quantidade de zumbis for menor que
-- a quantidade de aliados proximos (NPCs vivos nao-hostis + jogador), NPCs com
-- combate ativo atacam automaticamente sem esperar o jogador bater primeiro.
function LivingWorldNPC.getCombatAdvantageState(char, player, radius)
    local out = {
        zombieCount = 0,
        allyCount = 0,
        hasAdvantage = false,
        outnumberedOrEven = false
    }
    if not char or char:isDead() then return out end

    local r = tonumber(radius) or 3.0
    local rSq = r * r
    local allyScopeSq = 10.0 * 10.0
    local cX, cY, cZ = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0

    local allyCount = 0
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local other = LivingWorldNPC.findExistingCompanion(npc.id)
        if other and not other:isDead() then
            local inVeh = (type(other.getVehicle) == "function") and (other:getVehicle() ~= nil)
            if not inVeh then
                local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
                local trust = (s and tonumber(s.trustScore)) or 0.5
                local hostile = (type(LivingWorldNPC.isNpcForceHostile) == "function") and LivingWorldNPC.isNpcForceHostile(npc.id)
                if (not hostile) and trust >= 0.20 then
                    if other == char then
                        allyCount = allyCount + 1
                    else
                        local oz = tonumber(other:getZ()) or 0
                        if math.abs(oz - cZ) < 1.0 then
                            local dx = (tonumber(other:getX()) or 0) - cX
                            local dy = (tonumber(other:getY()) or 0) - cY
                            if (dx * dx + dy * dy) <= allyScopeSq then
                                allyCount = allyCount + 1
                            end
                        end
                    end
                end
            end
        end
    end
    if allyCount < 1 and not ((type(char.getVehicle) == "function") and (char:getVehicle() ~= nil)) then
        allyCount = 1
    end

    local playerIncluded = false
    local pX, pY, pZ = 0, 0, 0
    if player and not (type(player.isDead) == "function" and player:isDead()) then
        local pInVeh = (type(player.getVehicle) == "function") and (player:getVehicle() ~= nil)
        if not pInVeh then
            pX = tonumber(player:getX()) or 0
            pY = tonumber(player:getY()) or 0
            pZ = tonumber(player:getZ()) or 0
            if math.abs(pZ - cZ) < 1.0 then
                local dpx = pX - cX
                local dpy = pY - cY
                if (dpx * dpx + dpy * dpy) <= allyScopeSq then
                    allyCount = allyCount + 1
                    playerIncluded = true
                end
            end
        end
    end

    local cell = type(getCell) == "function" and getCell() or nil
    local zList = cell and type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    local zombieCount = 0
    if zList then
        for i = 0, zList:size() - 1 do
            local z = zList:get(i)
            if z and z ~= char and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
                local zz = tonumber(z:getZ()) or 0
                if math.abs(zz - cZ) < 1.0 then
                    local zx = tonumber(z:getX()) or 0
                    local zy = tonumber(z:getY()) or 0
                    local nearNpc = ((zx - cX)^2 + (zy - cY)^2) <= rSq
                    local nearPlayer = playerIncluded and (((zx - pX)^2 + (zy - pY)^2) <= rSq)
                    if nearNpc or nearPlayer then
                        zombieCount = zombieCount + 1
                    end
                end
            end
        end
    end

    out.zombieCount = zombieCount
    out.allyCount = allyCount
    out.hasAdvantage = (zombieCount >= 1) and (zombieCount < allyCount)
    out.outnumberedOrEven = (zombieCount >= allyCount)
    return out
end

function LivingWorldNPC.hasLineOfSight(charA, charB)
    if not charA or not charB then return false end
    local x0, y0, z0 = tonumber(charA:getX()) or 0, tonumber(charA:getY()) or 0, tonumber(charA:getZ()) or 0
    local x1, y1, z1 = tonumber(charB:getX()) or 0, tonumber(charB:getY()) or 0, tonumber(charB:getZ()) or 0
    local fz0, fz1 = math.floor(z0 + 0.5), math.floor(z1 + 0.5)
    if fz0 ~= fz1 then return false end

    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return false end

    local ix0, iy0 = math.floor(x0), math.floor(y0)
    local ix1, iy1 = math.floor(x1), math.floor(y1)
    if ix0 == ix1 and iy0 == iy1 then return true end

    if LosUtil and type(LosUtil.lineClear) == "function" then
        local ok, res = pcall(LosUtil.lineClear, cell, ix0, iy0, fz0, ix1, iy1, fz1, false)
        if ok and res ~= nil then
            local resStr = tostring(res)
            if string.find(resStr, "Blocked") then
                return false
            elseif string.find(resStr, "Clear") then
                return true
            end
        end
    end

    local dx = x1 - x0
    local dy = y1 - y0
    local dist = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1, math.ceil(dist * 2))
    local prevSq = cell:getGridSquare(ix0, iy0, fz0)
    if not prevSq then return false end

    for i = 1, steps do
        local t = i / steps
        local sx = math.floor(x0 + dx * t)
        local sy = math.floor(y0 + dy * t)
        local sq = cell:getGridSquare(sx, sy, fz0)
        if not sq then return false end
        if sq ~= prevSq then
            local blocked = false
            local ok, res = pcall(function()
                if type(prevSq.isBlockedTo) == "function" then
                    return prevSq:isBlockedTo(sq)
                end
                return false
            end)
            if ok and res == true then
                blocked = true
            end
            if blocked then return false end
            prevSq = sq
        end
    end
    return true
end

function LivingWorldNPC.killNpc(survivorId, shell)
    if not survivorId then return false end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.isDead = true
        s.order = "Aguardando"
        s.resting = false
        local h = ensureHealthRecord(s)
        if h then h.hp = 0 end
        local root = LivingSurvivorData.getSaveRoot()
        if root and root.npcs and root.npcs[survivorId] and type(root.npcs[survivorId].worldPos) == "table" then
            root.npcs[survivorId].worldPos.active = false
        end
        LivingSurvivorData.syncToSave(s)
    end

    -- Reativa o Visceral para que possa agir normalmente sobre o cadaver real do NPC
    if LivingWorldNPC._visceralMutedByNpc then
        LivingWorldNPC._visceralMutedByNpc = false
        pcall(function()
            if Visceral and type(Visceral.setEnabled) == "function" then
                Visceral.setEnabled(true)
            end
        end)
    end

    if LivingWorldNPC._overheadBubbles then
        LivingWorldNPC._overheadBubbles[survivorId] = nil
    end
    if LivingWorldNPC._lastPlayerHitMs then
        LivingWorldNPC._lastPlayerHitMs[survivorId] = nil
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.closeIfOpen) == "function" then
        LivingNpcDetailsUI.closeIfOpen(survivorId)
    end

    local ch = shell or LivingWorldNPC.findExistingCompanion(survivorId)
    LivingWorldNPC.companions[survivorId] = nil

    -- Salva o inventario exato do NPC vivo antes de matar para replicar no cadaver
    if ch and type(LivingWorldNPC.saveNpcInventory) == "function" then
        LivingWorldNPC.saveNpcInventory(ch, survivorId)
    end
    local sAfter = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    LivingWorldNPC._pendingCorpseLoot = LivingWorldNPC._pendingCorpseLoot or {}
    if sAfter and type(sAfter.inventoryItems) == "table" then
        LivingWorldNPC._pendingCorpseLoot[survivorId] = sAfter.inventoryItems
    end

    if ch then
        pcall(function()
            local md = type(ch.getModData) == "function" and ch:getModData() or nil
            if md then
                md.livingImmortal = false
                md.livingAllowDeath = true
            end
            if type(ch.setInvulnerable) == "function" then ch:setInvulnerable(false) end
            if type(ch.setNoDamage) == "function" then ch:setNoDamage(false) end
            if type(ch.setHealth) == "function" then ch:setHealth(0.0) end
            if type(ch.Kill) == "function" then
                ch:Kill(nil)
            elseif type(ch.die) == "function" then
                ch:die()
            end
        end)
    end
    return true
end

function LivingWorldNPC.zombifyNpc(survivorId, shell)
    if not survivorId then return false end
    local ch = shell or LivingWorldNPC.findExistingCompanion(survivorId)
    if (not ch or (type(ch.isDead) == "function" and ch:isDead())) then
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer() or nil)
        if p and type(LivingWorldNPC.spawnNpcBesidePlayer) == "function" then
            ch = LivingWorldNPC.spawnNpcBesidePlayer(p, survivorId)
        end
    end

    LivingWorldNPC._pendingZombify = LivingWorldNPC._pendingZombify or {}
    LivingWorldNPC._pendingZombify[survivorId] = true

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local npcName = (s and s.fullname) or "Sobrevivente"

    local okKill = LivingWorldNPC.killNpc(survivorId, ch)
    if okKill then
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer() or nil)
        if p and type(p.Say) == "function" then
            pcall(p.Say, p, tostring(npcName) .. " se transformou em zumbi!")
        end
    end
    return okKill
end

function LivingWorldNPC.applyImmortalShield(shell, cancelHitState)
    if not shell then return end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if md and md.livingAllowDeath == true then return end
    local sId = md and md.livingSurvivorId or nil
    if sId then
        local s = LivingSurvivorData.getOrCreateSurvivor(sId)
        if s and (s.isDead == true or (s.health and (tonumber(s.health.hp) or 100) <= 0)) then
            return
        end
    end
    local immortal = (sId == nil) or LivingWorldNPC.isNpcImmortal(sId)

    pcall(function()
        if md then md.livingImmortal = immortal end
        -- Mantem o HP nativo do shell IsoZombie sempre alto enquanto a vida do mod (s.health.hp) for > 0,
        -- mesmo com imortalidade desligada. A morte real so acontece em LivingWorldNPC.killNpc quando hp <= 0.
        if type(shell.isDead) == "function" and not shell:isDead() then
            if type(shell.setHealth) == "function" then shell:setHealth(100.0) end
        end
    end)
end

function LivingWorldNPC.setNpcImmortal(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    LivingWorldNPC.immortalState[survivorId] = flag
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.immortal = flag
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and not ch:isDead() then
        LivingWorldNPC.applyImmortalShield(ch, true)
        LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Imortalidade: LIGADA" or "Imortalidade: DESLIGADA")
    end
    return flag
end

-- =========================================================================
-- HOOKS DE PROTECAO DA ENGINE (ANTI-SUSTO, PROJECT ALIFE GUARD, FOGO AMIGO)
-- =========================================================================

function LivingWorldNPC.onPlayerUpdateCalmNearSurvivors(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or (type(p.isDead) == "function" and p:isDead()) then return end

    local pX, pY = p:getX(), p:getY()
    local survivorNear = false
    for _, comp in pairs(LivingWorldNPC.companions) do
        if comp and type(comp.isDead) == "function" and not comp:isDead() then
            local d = (pX - comp:getX())^2 + (pY - comp:getY())^2
            if d <= 324.0 then
                survivorNear = true
                break
            end
        end
    end
    if not survivorNear then return end

    local bd = type(p.getBodyDamage) == "function" and p:getBodyDamage() or nil
    if bd and type(bd.setOldNumZombiesVisible) == "function" then
        bd:setOldNumZombiesVisible(1000)
    end
    if type(p.getTimeSinceLastStab) == "function" and type(p.setTimeSinceLastStab) == "function" then
        if (tonumber(p:getTimeSinceLastStab()) or 0) > 350 then
            p:setTimeSinceLastStab(350)
        end
    end
    local emitter = type(p.getEmitter) == "function" and p:getEmitter() or nil
    if emitter and type(emitter.stopSoundByName) == "function" then
        emitter:stopSoundByName("ZombieSurprisedPlayer")
    end
end

local function updateVisceralGuardForPlayer(player)
    if not Visceral or type(Visceral.setEnabled) ~= "function" then return end
    if not player or (type(player.isDead) == "function" and player:isDead()) then
        if LivingWorldNPC._visceralMutedByNpc then
            LivingWorldNPC._visceralMutedByNpc = false
            pcall(Visceral.setEnabled, true)
        end
        return
    end

    local shouldMute = false
    local pX, pY, pZ = player:getX(), player:getY(), tonumber(player:getZ()) or 0
    local nowMs = getNowMs()

    -- Mantem mutado brevemente logo apos um golpe do jogador em um NPC vivo
    for sId, lastHit in pairs(LivingWorldNPC._lastPlayerHitMs or {}) do
        if (nowMs - (lastHit or 0)) < 600 then
            local s = LivingSurvivorData.getOrCreateSurvivor(sId)
            local hpVal = (s and s.health and tonumber(s.health.hp)) or 100
            if (not s or s.isDead ~= true) and hpVal > 0 then
                shouldMute = true
                break
            end
        end
    end

    -- Se o jogador estiver atacando/mirando perto de um NPC vivo, desliga Visceral preventivamente
    if not shouldMute then
        local isAimingOrAttacking = false
        pcall(function()
            isAimingOrAttacking = (type(player.isAiming) == "function" and player:isAiming() == true)
                or (type(player.isAttacking) == "function" and player:isAttacking() == true)
                or (type(player.isShoving) == "function" and player:isShoving() == true)
        end)
        if isAimingOrAttacking then
            for _, npc in ipairs(LivingRoster.getNpcs(false)) do
                local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
                local hpVal = (s and s.health and tonumber(s.health.hp)) or 100
                if (not s or s.isDead ~= true) and hpVal > 0 then
                    local ch = LivingWorldNPC.findExistingCompanion(npc.id)
                    if ch and not ch:isDead() then
                        local dz = math.abs(pZ - (tonumber(ch:getZ()) or 0))
                        local d = math.sqrt((pX - ch:getX())^2 + (pY - ch:getY())^2)
                        if dz < 0.8 and d <= 4.0 then
                            shouldMute = true
                            break
                        end
                    end
                end
            end
        end
    end

    if shouldMute and not LivingWorldNPC._visceralMutedByNpc then
        LivingWorldNPC._visceralMutedByNpc = true
        pcall(Visceral.setEnabled, false)
    elseif (not shouldMute) and LivingWorldNPC._visceralMutedByNpc then
        LivingWorldNPC._visceralMutedByNpc = false
        pcall(Visceral.setEnabled, true)
    end
end

LivingWorldNPC._playerCombatUntilMs = LivingWorldNPC._playerCombatUntilMs or 0
LivingWorldNPC._lastPlayerCombatMs = LivingWorldNPC._lastPlayerCombatMs or 0

function LivingWorldNPC.markPlayerEnteredCombat(player, windowMs)
    local now = getNowMs()
    local dur = tonumber(windowMs) or 5500
    local nextUntil = now + dur
    if nextUntil > (LivingWorldNPC._playerCombatUntilMs or 0) then
        LivingWorldNPC._playerCombatUntilMs = nextUntil
    end
    LivingWorldNPC._lastPlayerCombatMs = now
end

function LivingWorldNPC.recordPlayerCombatOnUpdate(player)
    if not player then return false end
    local dead = false
    pcall(function()
        if type(player.isDead) == "function" and player:isDead() == true then dead = true end
    end)
    if dead then
        LivingWorldNPC._playerCombatUntilMs = 0
        return false
    end

    local now = getNowMs()
    local attacking = false
    local aiming = false
    pcall(function()
        attacking = (type(player.IsInMeleeAttack) == "function" and player:IsInMeleeAttack() == true)
            or (type(player.isAttacking) == "function" and player:isAttacking() == true)
            or (type(player.isAttackStarted) == "function" and player:isAttackStarted() == true)
            or (type(player.isShoving) == "function" and player:isShoving() == true)
        aiming = (type(player.isAiming) == "function" and player:isAiming() == true)
    end)

    if attacking then
        LivingWorldNPC.markPlayerEnteredCombat(player, 5500)
        return true
    end

    -- Se o jogador JA iniciou combate recentemente e continua mirando, mantem a janela de combate ativa
    if aiming and (LivingWorldNPC._playerCombatUntilMs or 0) > now then
        local ext = now + 3000
        if ext > LivingWorldNPC._playerCombatUntilMs then
            LivingWorldNPC._playerCombatUntilMs = ext
        end
        return true
    end

    return (LivingWorldNPC._playerCombatUntilMs or 0) > now
end

function LivingWorldNPC.isPlayerInCombat(player)
    if player then
        return LivingWorldNPC.recordPlayerCombatOnUpdate(player)
    end
    return (LivingWorldNPC._playerCombatUntilMs or 0) > getNowMs()
end

function LivingWorldNPC.installProtectionHooks()
    if ProjectALife and ProjectALife.ActorRegistry then
        local reg = ProjectALife.ActorRegistry
        reg.records = type(reg.records) == "table" and reg.records or {}
        if type(reg.read) == "function" and not reg.livingGuardedRead then
            local origRead = reg.read
            reg.read = function(uid, ...)
                if LivingWorldNPC.isLivingSurvivorUid(uid) then
                    return reg.records[uid] or { uid = uid, generation = 1, revision = 1, lifecycle = "active" }
                end
                return origRead(uid, ...)
            end
            reg.livingGuardedRead = true
        end
        if type(reg.peek) == "function" and not reg.livingGuardedPeek then
            local origPeek = reg.peek
            reg.peek = function(uid, ...)
                if LivingWorldNPC.isLivingSurvivorUid(uid) then
                    return reg.records[uid] or { uid = uid, generation = 1, revision = 1, lifecycle = "active" }
                end
                return origPeek(uid, ...)
            end
            reg.livingGuardedPeek = true
        end
    end

    if ProjectALife and ProjectALife.Executor then
        local exec = ProjectALife.Executor
        if type(exec.observe) == "function" and not exec.livingGuardedObserve then
            local origObserve = exec.observe
            exec.observe = function(shell, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) then return end
                return origObserve(shell, ...)
            end
            exec.livingGuardedObserve = true
        end
        if type(exec.reapStray) == "function" and not exec.livingGuardedReap then
            local origReap = exec.reapStray
            exec.reapStray = function(shell, uid, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) or LivingWorldNPC.isLivingSurvivorUid(uid) then
                    return false, "living_survivor_protected"
                end
                return origReap(shell, uid, ...)
            end
            exec.livingGuardedReap = true
        end
    end

    if ProjectALife and ProjectALife.AIFence then
        local fence = ProjectALife.AIFence
        if type(fence.untrack) == "function" and not fence.livingGuardedUntrack then
            local origUntrack = fence.untrack
            fence.untrack = function(shell, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) and not (type(shell.isDead) == "function" and shell:isDead()) then
                    return false
                end
                return origUntrack(shell, ...)
            end
            fence.livingGuardedUntrack = true
        end
        if type(fence.releaseBody) == "function" and not fence.livingGuardedRelease then
            local origRelease = fence.releaseBody
            fence.releaseBody = function(shell, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) and not (type(shell.isDead) == "function" and shell:isDead()) then
                    return false
                end
                return origRelease(shell, ...)
            end
            fence.livingGuardedRelease = true
        end
    end

    if not LivingWorldNPC._installedFishingGuard and Fishing and Fishing.Handler and type(Fishing.Handler.handleFishing) == "function" then
        LivingWorldNPC._installedFishingGuard = true
        local origHandleFishing = Fishing.Handler.handleFishing
        Fishing.Handler.handleFishing = function(player, primaryHandItem)
            if not player or LivingWorldNPC.isLivingSurvivorShell(player) or type(player.getPlayerNum) ~= "function" then
                return
            end
            return origHandleFishing(player, primaryHandItem)
        end
    end

    if not LivingWorldNPC._installedZombieUpdate and Events and Events.OnZombieUpdate and type(Events.OnZombieUpdate.Add) == "function" then
        LivingWorldNPC._installedZombieUpdate = true
        Events.OnZombieUpdate.Add(function(shell)
            if LivingWorldNPC.isLivingSurvivorShell(shell) then
                LivingWorldNPC.applyImmortalShield(shell, false)
                if type(LivingWorldNPC.updateNpcTallWallClimb) == "function" then
                    LivingWorldNPC.updateNpcTallWallClimb(shell)
                end
                if LivingWorldNPC.ActorLib and type(LivingWorldNPC.ActorLib.onZombieUpdate) == "function" then
                    LivingWorldNPC.ActorLib.onZombieUpdate(shell)
                end
                local md = type(shell.getModData) == "function" and shell:getModData() or nil
                if md and md.livingSurvivorId and type(LivingWorldNPC.syncNpcVehiclePos) == "function" then
                    LivingWorldNPC.syncNpcVehiclePos(shell, md.livingSurvivorId)
                end
                if type(LivingWorldNPC.updateIsometricVisibility) == "function" then
                    LivingWorldNPC.updateIsometricVisibility(shell)
                end
            elseif LivingWorldNPC._zombieCustomTarget then
                -- Mantem zumbis que escolheram um NPC perseguindo-o persistentemente a cada update,
                -- impedindo a IA nativa do IsoZombie de voltar imediatamente para o jogador.
                local zKey = tostring(shell)
                local forcedTarget = LivingWorldNPC._zombieCustomTarget[zKey]
                if forcedTarget then
                    if shell:isDead() or forcedTarget:isDead() then
                        LivingWorldNPC._zombieCustomTarget[zKey] = nil
                    elseif LivingWorldNPC.isLivingSurvivorShell(forcedTarget) then
                        local curT = nil
                        pcall(function()
                            if type(shell.getTarget) == "function" then curT = shell:getTarget() end
                        end)
                        if curT ~= forcedTarget then
                            driveZombieTowardNpc(shell, forcedTarget)
                        end
                    end
                end
            end
        end)
    end

    if not LivingWorldNPC._installedFriendlyFire and Events then
        LivingWorldNPC._installedFriendlyFire = true
        if Events.OnPlayerUpdate and type(Events.OnPlayerUpdate.Add) == "function" then
            Events.OnPlayerUpdate.Add(function(player)
                updateVisceralGuardForPlayer(player)
                if type(LivingWorldNPC.recordPlayerClimbOnUpdate) == "function" then
                    LivingWorldNPC.recordPlayerClimbOnUpdate(player)
                end
                if type(LivingWorldNPC.recordPlayerCombatOnUpdate) == "function" then
                    LivingWorldNPC.recordPlayerCombatOnUpdate(player)
                end
            end)
        end
        if Events.OnWeaponSwingHitPoint and type(Events.OnWeaponSwingHitPoint.Add) == "function" then
            Events.OnWeaponSwingHitPoint.Add(function(wielder, handWeapon)
                local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                    or (type(getPlayer) == "function" and getPlayer() or nil)
                if p and wielder == p then
                    LivingWorldNPC.markPlayerEnteredCombat(p, 5500)
                end
            end)
        end
        if Events.OnPlayerAttackFinished and type(Events.OnPlayerAttackFinished.Add) == "function" then
            Events.OnPlayerAttackFinished.Add(function(playerObj, weapon)
                local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                    or (type(getPlayer) == "function" and getPlayer() or nil)
                if p and playerObj == p then
                    LivingWorldNPC.markPlayerEnteredCombat(p, 5000)
                end
            end)
        end
        if Events.OnHitZombie and type(Events.OnHitZombie.Add) == "function" then
            Events.OnHitZombie.Add(function(zombie, character, bodyPart, handWeapon)
                if LivingWorldNPC.isLivingSurvivorShell(zombie) then
                    if Visceral and type(Visceral.setEnabled) == "function" then
                        LivingWorldNPC._visceralMutedByNpc = true
                        pcall(Visceral.setEnabled, false)
                    end
                    LivingWorldNPC.handlePlayerHitNpc(zombie, character, handWeapon)
                    LivingWorldNPC.applyImmortalShield(zombie, true)
                else
                    local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                        or (type(getPlayer) == "function" and getPlayer() or nil)
                    if p and character == p then
                        LivingWorldNPC.markPlayerEnteredCombat(p, 6000)
                    end
                end
            end)
        end
        if Events.OnWeaponHitCharacter and type(Events.OnWeaponHitCharacter.Add) == "function" then
            Events.OnWeaponHitCharacter.Add(function(wielder, target, handWeapon)
                if LivingWorldNPC.isLivingSurvivorShell(target) then
                    if Visceral and type(Visceral.setEnabled) == "function" then
                        LivingWorldNPC._visceralMutedByNpc = true
                        pcall(Visceral.setEnabled, false)
                    end
                    LivingWorldNPC.handlePlayerHitNpc(target, wielder, handWeapon)
                    LivingWorldNPC.applyImmortalShield(target, true)
                elseif target and not LivingWorldNPC.isLivingSurvivorShell(target) then
                    local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                        or (type(getPlayer) == "function" and getPlayer() or nil)
                    if p and wielder == p then
                        LivingWorldNPC.markPlayerEnteredCombat(p, 6000)
                    end
                end
            end)
        end
        if Events.OnDeadBodySpawn and type(Events.OnDeadBodySpawn.Add) == "function" then
            Events.OnDeadBodySpawn.Add(function(corpse)
                if not corpse then return end
                local isDupNpcCorpse = false
                pcall(function()
                    local md = type(corpse.getModData) == "function" and corpse:getModData() or nil
                    if md and md.livingZombifiedCorpse == true then
                        -- Cadaver de um NPC zumbificado que morreu em combate: deve permanecer no chao normalmente.
                        return
                    end
                    if md and (md.livingSurvivorId ~= nil or md.isLivingSurvivor == true or md.ProjectALifeOwned == true or md.ProjectALifeActor == true or LivingWorldNPC.isLivingSurvivorUid(md.ProjectALifeUID)) then
                        -- Se a morte foi real (HP zerou / permitido morrer), copia inventario exato e NAO interfere no Visceral
                        if md.livingAllowDeath == true then
                            local deadId = md.livingSurvivorId
                            if deadId then
                                local savedItems = (LivingWorldNPC._pendingCorpseLoot and LivingWorldNPC._pendingCorpseLoot[deadId]) or nil
                                if not savedItems then
                                    local sd = LivingSurvivorData.getOrCreateSurvivor(deadId)
                                    savedItems = sd and sd.inventoryItems or nil
                                end
                                local inv = type(corpse.getContainer) == "function" and corpse:getContainer() or nil
                                if inv then
                                    pcall(function()
                                        if type(inv.removeAllItems) == "function" then
                                            inv:removeAllItems()
                                        end
                                        if type(inv.getItems) == "function" then
                                            local items = inv:getItems()
                                            for i = items:size() - 1, 0, -1 do
                                                inv:Remove(items:get(i))
                                            end
                                        end
                                        -- Marca como ja explorado/saqueado para impedir o ItemPicker de gerar loot aleatorio de zumbi
                                        -- (Carteira, Jujubas, Larvas, etc.) quando o jogador abrir o cadaver.
                                        if type(inv.setExplored) == "function" then inv:setExplored(true) end
                                        if type(inv.setHasBeenLooted) == "function" then inv:setHasBeenLooted(true) end
                                    end)
                                    if type(savedItems) == "table" and #savedItems > 0 then
                                        if type(LivingWorldNPC.restoreContainerItems) == "function" then
                                            LivingWorldNPC.restoreContainerItems(inv, savedItems, 0)
                                        end
                                        if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                                            LivingWorldNPC.syncWornClothesFromInventory(corpse, true)
                                        end
                                    end
                                end
                                if LivingWorldNPC._pendingCorpseLoot then
                                    LivingWorldNPC._pendingCorpseLoot[deadId] = nil
                                end

                                -- Se foi solicitada zumbificacao, converte o cadaver real em zumbi hostil
                                -- removendo todas as tags ALife/NPC antes do reanimate() copiar o modData.
                                if LivingWorldNPC._pendingZombify and LivingWorldNPC._pendingZombify[deadId] then
                                    LivingWorldNPC._pendingZombify[deadId] = nil
                                    pcall(function()
                                        md.livingSurvivorId = nil
                                        md.isLivingSurvivor = nil
                                        md.livingSurvivorName = nil
                                        md.livingSurvivorRole = nil
                                        md.livingImmortal = nil
                                        md.livingAllowDeath = nil
                                        md.ProjectALifeOwned = nil
                                        md.ProjectALifeActor = nil
                                        md.ProjectALifeUID = nil
                                        md.ProjectALifeGeneration = nil
                                        md.ProjectALifeFactionId = nil
                                        md.livingPoseLock = nil
                                        md.livingWeaponStance = nil
                                        md.livingActiveLowClimb = nil
                                        md.livingWallClimb = nil
                                        md.livingDoorDetour = nil
                                        md.livingActiveWindowClimb = nil
                                        md.livingAllowWindowClimbUntilMs = nil
                                        md.livingZombifiedCorpse = true
                                        if type(corpse.setFakeDead) == "function" then corpse:setFakeDead(false) end
                                        if type(corpse.reanimateNow) == "function" then
                                            corpse:reanimateNow()
                                        elseif type(corpse.reanimate) == "function" then
                                            corpse:reanimate()
                                        end
                                    end)
                                end
                            end
                            return
                        end
                        local sId = md.livingSurvivorId
                        if sId == nil then
                            isDupNpcCorpse = true
                        else
                            local s = LivingSurvivorData.getOrCreateSurvivor(sId)
                            local hpVal = (s and s.health and tonumber(s.health.hp)) or 100
                            if (s and s.isDead == true) or hpVal <= 0 then
                                return
                            end
                            local alive = LivingWorldNPC.findExistingCompanion(sId)
                            if (alive and not alive:isDead()) or LivingWorldNPC.isNpcImmortal(sId) then
                                isDupNpcCorpse = true
                            end
                        end
                    end

                    if isDupNpcCorpse then
                        local sq = type(corpse.getSquare) == "function" and corpse:getSquare() or nil
                        if sq and type(sq.removeCorpse) == "function" then
                            sq:removeCorpse(corpse, false)
                        end
                        if type(corpse.removeFromSquare) == "function" then corpse:removeFromSquare() end
                        if type(corpse.removeFromWorld) == "function" then corpse:removeFromWorld() end
                    end
                end)
            end)
        end
    end

    if not LivingWorldNPC._installedCalmUpdate and Events and Events.OnPlayerUpdate and type(Events.OnPlayerUpdate.Add) == "function" then
        LivingWorldNPC._installedCalmUpdate = true
        Events.OnPlayerUpdate.Add(LivingWorldNPC.onPlayerUpdateCalmNearSurvivors)
    end
end

LivingWorldNPC._lastPlayerHitMs = LivingWorldNPC._lastPlayerHitMs or {}
LivingWorldNPC._lastRosterSync = LivingWorldNPC._lastRosterSync or {}
LivingWorldNPC._rosterPollCounter = LivingWorldNPC._rosterPollCounter or 0


function LivingWorldNPC.isNpcForceHostile(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return (s and s.forceHostile == true) or false
end

function LivingWorldNPC.setNpcForceHostile(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.forceHostile = flag
        LivingSurvivorData.syncToSave(s)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Agressividade: LIGADA" or "Agressividade: DESLIGADA")
    return flag
end

function LivingWorldNPC.isNpcCombatEnabled(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return true end
    return s.combatEnabled ~= false
end

function LivingWorldNPC.setNpcCombatEnabled(survivorId, enabled)
    if not survivorId then return true end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.combatEnabled = flag
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and not ch:isDead() and not flag then
        pcall(function()
            local md = ch.getModData and ch:getModData() or nil
            if md and md.livingWeaponStance then
                md.livingWeaponStance.aimWalk = false
            end
        end)
    end
    local st = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if (not flag) and st and st.mode == "combat" then
        st.mode = "normal"
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Combate: ATIVADO" or "Combate: DESATIVADO (apenas foge)")
    return flag
end

-- =========================================================================
-- SELECAO DE ARMAS, MUNICAO & COMBATE CONTRA ZUMBIS
-- Regras:
--   - Sempre prefere arma branca, priorizando a categoria em que tem MAIOR habilidade.
--   - So usa arma de fogo se tiver municao E estiver em extremo perigo (> 5 zumbis perseguindo).
-- =========================================================================

local EXTREME_DANGER_CHASERS = 5

local function hasWeaponCat(weapon, key)
    local cat = WeaponCategory and WeaponCategory[key] or nil
    if not cat or not weapon then return false end
    local ok, res = pcall(function()
        if type(weapon.isOfWeaponCategory) == "function" then
            return weapon:isOfWeaponCategory(cat) == true
        end
        return false
    end)
    return ok and res == true
end

local function classifyMeleeSkill(weapon)
    if not weapon then return nil, "melee", "1hand" end
    if hasWeaponCat(weapon, "SPEAR") then
        return "Lancas", "polearm", "2hand"
    elseif hasWeaponCat(weapon, "AXE") then
        local twoH = false
        pcall(function() twoH = weapon.isTwoHandWeapon and weapon:isTwoHandWeapon() == true end)
        return "Machados", "melee", twoH and "2hand" or "1hand"
    elseif hasWeaponCat(weapon, "LONG_BLADE") then
        local twoH = false
        pcall(function() twoH = weapon.isTwoHandWeapon and weapon:isTwoHandWeapon() == true end)
        return "Laminas Longas", "melee", twoH and "2hand" or "1hand"
    elseif hasWeaponCat(weapon, "SMALL_BLADE") then
        return "Laminas Curtas", "melee", "knife"
    elseif hasWeaponCat(weapon, "BLUNT") then
        local twoH = false
        pcall(function() twoH = weapon.isTwoHandWeapon and weapon:isTwoHandWeapon() == true end)
        return "Contundentes Longos", "melee", twoH and "2hand" or "1hand"
    elseif hasWeaponCat(weapon, "SMALL_BLUNT") or hasWeaponCat(weapon, "IMPROVISED") then
        return "Contundentes Curtos", "melee", "1hand"
    end

    local catsStr, subCat, fullType = "", "", ""
    pcall(function()
        if weapon.getCategories then catsStr = string.lower(tostring(weapon:getCategories() or "")) end
        if weapon.getSubCategory then subCat = string.lower(tostring(weapon:getSubCategory() or "")) end
        if weapon.getFullType then fullType = string.lower(tostring(weapon:getFullType() or "")) end
    end)
    local joined = catsStr .. " " .. subCat .. " " .. fullType
    local twoH = false
    pcall(function() twoH = weapon.isTwoHandWeapon and weapon:isTwoHandWeapon() == true end)

    if string.find(joined, "spear") then
        return "Lancas", "polearm", "2hand"
    elseif string.find(joined, "axe") then
        return "Machados", "melee", twoH and "2hand" or "1hand"
    elseif string.find(joined, "longblade") or (twoH and string.find(joined, "blade")) then
        return "Laminas Longas", "melee", twoH and "2hand" or "1hand"
    elseif string.find(joined, "smallblade") or string.find(joined, "knife") or string.find(joined, "dagger") then
        return "Laminas Curtas", "melee", "knife"
    elseif string.find(joined, "blunt") and twoH then
        return "Contundentes Longos", "melee", "2hand"
    else
        return "Contundentes Curtos", "melee", twoH and "2hand" or "1hand"
    end
end

local function isFirearmTwoHanded(weapon)
    if not weapon then return false end
    local twoH = false
    pcall(function()
        if weapon.isTwoHandWeapon and weapon:isTwoHandWeapon() == true then twoH = true end
        local sub = weapon.getSubCategory and string.lower(tostring(weapon:getSubCategory() or "")) or ""
        if string.find(sub, "rifle") or string.find(sub, "shotgun") or string.find(sub, "firearm_long") then
            twoH = true
        elseif string.find(sub, "handgun") or string.find(sub, "pistol") or string.find(sub, "revolver") then
            twoH = false
        end
    end)
    return twoH
end

local function resolveAmmoKey(ammoObjOrStr)
    if ammoObjOrStr == nil then return nil end
    if type(ammoObjOrStr) == "string" then return ammoObjOrStr end
    local key = nil
    pcall(function()
        if ammoObjOrStr.getItemKey then
            key = tostring(ammoObjOrStr:getItemKey())
        elseif ammoObjOrStr.toString then
            key = tostring(ammoObjOrStr:toString())
        else
            key = tostring(ammoObjOrStr)
        end
    end)
    return key
end

local function isFirearmLoaded(weapon)
    if not weapon then return false end
    local loaded = false
    pcall(function()
        local chamber = weapon.isRoundChambered and weapon:isRoundChambered() == true
        local cnt = weapon.getCurrentAmmoCount and (tonumber(weapon:getCurrentAmmoCount()) or 0) or 0
        loaded = chamber or (cnt > 0)
    end)
    return loaded
end

local function findCompatibleMagazineInInv(inv, weapon)
    if not inv or not weapon then return nil end
    local magType = nil
    pcall(function()
        if weapon.getMagazineType then magType = weapon:getMagazineType() end
    end)
    if not magType or magType == "" then return nil end

    local items = inv.getItems and inv:getItems() or nil
    if not items or not items.size then return nil end
    local bestMag, bestCount = nil, 0
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            pcall(function()
                local ft = it.getFullType and it:getFullType() or ""
                if ft == magType or string.find(tostring(ft), tostring(magType), 1, true) then
                    local cnt = it.getCurrentAmmoCount and (tonumber(it:getCurrentAmmoCount()) or 0) or 0
                    if cnt > bestCount then
                        bestCount = cnt
                        bestMag = it
                    end
                end
            end)
        end
    end
    return bestMag, bestCount
end

local function findLooseAmmoInInv(inv, weapon)
    if not inv or not weapon then return nil end
    local rawAmmo = nil
    pcall(function()
        if weapon.getAmmoType then rawAmmo = weapon:getAmmoType() end
    end)
    local ammoKey = resolveAmmoKey(rawAmmo)
    if not ammoKey or ammoKey == "" then return nil end

    local items = inv.getItems and inv:getItems() or nil
    if not items or not items.size then return nil end
    local count = 0
    local foundList = {}
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            pcall(function()
                local ft = it.getFullType and tostring(it:getFullType() or "") or ""
                local itType = it.getType and tostring(it:getType() or "") or ""
                if ft == ammoKey or itType == ammoKey then
                    count = count + 1
                    table.insert(foundList, it)
                end
            end)
        end
    end
    return foundList, count
end

local function hasUsableFirearmAmmo(char, weapon)
    if not char or not weapon then return false end
    if isFirearmLoaded(weapon) then return true end
    local inv = char.getInventory and char:getInventory() or nil
    if not inv then return false end
    local mag, magCnt = findCompatibleMagazineInInv(inv, weapon)
    if mag and (magCnt or 0) > 0 then return true end
    local _, looseCnt = findLooseAmmoInInv(inv, weapon)
    return (looseCnt or 0) > 0
end

local function getBareHandsWeapon(char)
    if LivingWorldNPC._cachedBareHands then return LivingWorldNPC._cachedBareHands end
    local w = nil
    pcall(function()
        if InventoryItemFactory and InventoryItemFactory.CreateItem then
            w = InventoryItemFactory.CreateItem("Base.BareHands")
        end
    end)
    if not w and char and type(char.getInventory) == "function" then
        pcall(function()
            local inv = char:getInventory()
            if inv and inv.AddItem then
                -- fallback silencioso caso nao crie via factory
            end
        end)
    end
    LivingWorldNPC._cachedBareHands = w
    return w
end

function LivingWorldNPC.selectCombatLoadout(char, survivorId, chaserCount)
    if not char or char:isDead() then return nil end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    local skills = (survivorId and LivingWorldNPC.getNpcSkills(survivorId)) or {}

    local bestMelee, bestMeleeScore, bestMeleeInfo = nil, -1, nil
    local bestGun, bestGunScore, bestGunInfo = nil, -1, nil

    if items and type(items.size) == "function" then
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it then
                local isWep, isRanged, isBare, cond, maxCond, minDmg, maxDmg, maxHit, maxRange =
                    false, false, false, 10, 10, 0.2, 0.5, 1, 1.2
                pcall(function()
                    if type(it.IsWeapon) == "function" and it:IsWeapon() then
                        isWep = true
                    elseif type(it.isRanged) == "function" and it:isRanged() then
                        isWep = true
                    end
                    if isWep then
                        if it.isBareHands and it:isBareHands() then isBare = true end
                        local ft = it.getFullType and tostring(it:getFullType() or "") or ""
                        if ft == "Base.BareHands" then isBare = true end
                        if it.isRanged then isRanged = (it:isRanged() == true) end
                        if it.getCondition then cond = tonumber(it:getCondition()) or 10 end
                        if it.getConditionMax then maxCond = math.max(1, tonumber(it:getConditionMax()) or 10) end
                        if it.getMinDamage then minDmg = tonumber(it:getMinDamage()) or 0.2 end
                        if it.getMaxDamage then maxDmg = tonumber(it:getMaxDamage()) or 0.5 end
                        if it.getMaxHitCount then maxHit = tonumber(it:getMaxHitCount()) or 1 end
                        if it.getMaxRange then maxRange = tonumber(it:getMaxRange(char)) or tonumber(it:getMaxRange()) or 1.2 end
                    end
                end)

                if isWep and (not isBare) and cond > 0 then
                    local avgDmg = (minDmg + maxDmg) * 0.5
                    local condRatio = cond / maxCond
                    if isRanged then
                        if hasUsableFirearmAmmo(char, it) then
                            local aimLvl = tonumber(skills["Pontaria"]) or 0
                            local loadedCnt = 0
                            pcall(function()
                                loadedCnt = (tonumber(it:getCurrentAmmoCount()) or 0) + ((it.isRoundChambered and it:isRoundChambered()) and 1 or 0)
                            end)
                            local twoH = isFirearmTwoHanded(it)
                            local score = (aimLvl * 200) + (loadedCnt * 5) + (avgDmg * 25) + condRatio
                            if score > bestGunScore then
                                bestGunScore = score
                                bestGun = it
                                bestGunInfo = {
                                    mode = "firearm",
                                    weapon = it,
                                    skillName = "Pontaria",
                                    skillLevel = aimLvl,
                                    arms = twoH and "longarm" or "sidearm",
                                    grip = twoH and "2hand" or "1hand",
                                    twoHanded = twoH,
                                    maxRange = math.max(6.0, maxRange),
                                    maxHitCount = 1,
                                    avgDamage = avgDmg,
                                }
                            end
                        end
                    else
                        local skName, arms, grip = classifyMeleeSkill(it)
                        local skLvl = tonumber(skills[skName]) or 0
                        -- Prioridade maxima para a habilidade em que o NPC e melhor, desempatando por dano/alcance/condicao
                        local score = (skLvl * 1000) + (avgDmg * 25) + (maxHit * 8) + condRatio
                        if score > bestMeleeScore then
                            bestMeleeScore = score
                            bestMelee = it
                            bestMeleeInfo = {
                                mode = "melee",
                                weapon = it,
                                skillName = skName,
                                skillLevel = skLvl,
                                arms = arms,
                                grip = grip,
                                twoHanded = (grip == "2hand"),
                                maxRange = math.max(1.1, maxRange),
                                maxHitCount = math.max(1, maxHit),
                                avgDamage = avgDmg,
                            }
                        end
                    end
                end
            end
        end
    end

    -- Regra do usuario:
    -- So usa arma de fogo se houver MAIS de 5 zumbis perseguindo ele (extremo perigo) E tiver municao;
    -- em qualquer outra situacao prefere arma branca pela maior habilidade.
    local chasers = tonumber(chaserCount) or 0
    if chasers > EXTREME_DANGER_CHASERS and bestGunInfo then
        return bestGunInfo
    end
    if bestMeleeInfo then
        return bestMeleeInfo
    end

    return {
        mode = "unarmed",
        weapon = getBareHandsWeapon(char),
        skillName = "Forca",
        skillLevel = tonumber(skills["Forca"]) or 5,
        arms = "melee",
        grip = "1hand",
        twoHanded = false,
        maxRange = 1.25,
        maxHitCount = 1,
        avgDamage = 0.25,
    }
end

function LivingWorldNPC.equipBestWeaponFromInventory(char, survivorId, chaserCount, isAiming)
    if not char or char:isDead() then return nil end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if not survivorId and md then survivorId = md.livingSurvivorId end

    local loadout = LivingWorldNPC.selectCombatLoadout(char, survivorId, chaserCount or 0)
    if not loadout then return nil end

    local chosen = (loadout.mode ~= "unarmed") and loadout.weapon or nil
    local handChanged = false
    pcall(function()
        local curPrimary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
        local curSecondary = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
        if chosen then
            local is2H = loadout.twoHanded or (type(chosen.isTwoHandWeapon) == "function" and chosen:isTwoHandWeapon())
            local wantSecondary = is2H and chosen or nil
            if curPrimary ~= chosen or curSecondary ~= wantSecondary then
                if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
                if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(chosen) end
                if is2H and type(char.setSecondaryHandItem) == "function" then
                    char:setSecondaryHandItem(chosen)
                end
                handChanged = true
            end
        else
            if curPrimary ~= nil or curSecondary ~= nil then
                if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(nil) end
                if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
                handChanged = true
            end
        end
        if handChanged and type(char.resetModelNextFrame) == "function" then
            char:resetModelNextFrame()
        end
        if type(char.setNoTeeth) == "function" then char:setNoTeeth(true) end
    end)

    if md then
        md.livingWeaponStance = {
            weaponHeld = (chosen ~= nil),
            aimWalk = (isAiming == true),
            arms = loadout.arms or "melee",
            grip = loadout.grip or "1hand",
            combatSpeed = "1.0",
        }
        if LivingWorldNPC.ActorLib and LivingWorldNPC.ActorLib.applyWeaponStance then
            LivingWorldNPC.ActorLib.applyWeaponStance(char, md.livingWeaponStance)
        end
    end
    return loadout
end

local function reloadFirearmFromInventory(char, weapon, st)
    if not char or not weapon then return false end
    local inv = char.getInventory and char:getInventory() or nil
    if not inv then return false end

    local reloaded = false
    pcall(function()
        local clipSize = (weapon.getClipSize and tonumber(weapon:getClipSize())) or (weapon.getMaxAmmo and tonumber(weapon:getMaxAmmo())) or 8
        local mag, magCnt = findCompatibleMagazineInInv(inv, weapon)
        if mag and (magCnt or 0) > 0 then
            local transfer = math.min(clipSize, magCnt)
            if mag.setCurrentAmmoCount then mag:setCurrentAmmoCount(magCnt - transfer) end
            if weapon.setContainsClip then weapon:setContainsClip(true) end
            if weapon.setCurrentAmmoCount then weapon:setCurrentAmmoCount(transfer) end
            if weapon.haveChamber and weapon:haveChamber() and weapon.setRoundChambered then
                weapon:setRoundChambered(true)
            end
            reloaded = true
        else
            local looseList, looseCnt = findLooseAmmoInInv(inv, weapon)
            if looseList and looseCnt > 0 then
                local need = math.min(clipSize, looseCnt)
                for i = 1, need do
                    local bullet = looseList[i]
                    if bullet and inv.Remove then inv:Remove(bullet) end
                end
                if weapon.setCurrentAmmoCount then weapon:setCurrentAmmoCount(need) end
                if weapon.haveChamber and weapon:haveChamber() and weapon.setRoundChambered then
                    weapon:setRoundChambered(true)
                end
                reloaded = true
            end
        end
        if reloaded then
            local snd = (weapon.getInsertAmmoSound and weapon:getInsertAmmoSound())
                or (weapon.getRackSound and weapon:getRackSound())
            if snd and snd ~= "" and char.playSound then
                char:playSound(snd)
            end
            if st then
                st.nextCombatSwingMs = getNowMs() + 1100
            end
        end
    end)
    return reloaded
end

local function consumeFirearmRound(weapon)
    if not weapon then return false end
    local consumed = false
    pcall(function()
        local cur = weapon.getCurrentAmmoCount and (tonumber(weapon:getCurrentAmmoCount()) or 0) or 0
        local chamber = weapon.isRoundChambered and weapon:isRoundChambered() == true
        local perShot = (weapon.getAmmoPerShoot and tonumber(weapon:getAmmoPerShoot())) or 1
        perShot = math.max(1, perShot)

        if chamber then
            if weapon.setRoundChambered then weapon:setRoundChambered(false) end
            consumed = true
            local extra = math.min(cur, perShot - 1)
            local rem = math.max(0, cur - extra)
            if weapon.haveChamber and weapon:haveChamber() and rem > 0 and weapon.setRoundChambered then
                rem = rem - 1
                weapon:setRoundChambered(true)
            end
            if weapon.setCurrentAmmoCount then weapon:setCurrentAmmoCount(rem) end
        elseif cur > 0 then
            local rem = math.max(0, cur - perShot)
            if weapon.setCurrentAmmoCount then weapon:setCurrentAmmoCount(rem) end
            consumed = true
        end
    end)
    return consumed
end

local function pickAttackBumpType(loadout, md)
    if not loadout then return "ALifeAttackMelee" end
    if loadout.mode == "firearm" then
        return (loadout.arms == "longarm") and "ALifeLongarmDischarge" or "ALifeSidearmDischarge"
    elseif loadout.mode == "unarmed" then
        local idx = ((md and md.livingPunchSeq) or 0) % 5
        if md then md.livingPunchSeq = idx + 1 end
        local list = { "ALifeAttackPunchA", "ALifeAttackPunchB", "ALifeAttackPunchC", "ALifeAttackPunchD", "ALifeAttackPunchE" }
        return list[idx + 1]
    elseif loadout.arms == "polearm" then
        local idx = ((md and md.livingSpearSeq) or 0) % 2
        if md then md.livingSpearSeq = idx + 1 end
        return (idx == 0) and "ALifeAttackSpearA" or "ALifeAttackSpearB"
    elseif loadout.grip == "knife" then
        return "ALifeBladeThrust"
    elseif loadout.grip == "2hand" then
        local idx = ((md and md.living2HSeq) or 0) % 4
        if md then md.living2HSeq = idx + 1 end
        local list = { "ALifeAttack2HA", "ALifeAttack2HB", "ALifeAttack2HC", "ALifeAttack2HD" }
        return list[idx + 1]
    else
        local idx = ((md and md.living1HSeq) or 0) % 4
        if md then md.living1HSeq = idx + 1 end
        local list = { "ALifeAttackMelee", "ALifeAttack1HB", "ALifeAttack1HC", "ALifeAttack1HD" }
        return list[idx + 1]
    end
end

local function triggerAttackAnim(char, bumpType, durationMs)
    if not char or char:isDead() then return end
    local md = char.getModData and char:getModData() or nil
    if md then
        md.livingAttackAnimUntilMs = getNowMs() + (durationMs or 520)
    end
    pcall(function()
        if char.setBumpFall then char:setBumpFall(false) end
        if char.setBumpDone then char:setBumpDone(false) end
        if char.setVariable then
            char:setVariable("ALifeActor", true)
            char:setVariable("ALifeCombatSpeed", "1.0")
            char:setVariable("BumpFall", false)
            char:setVariable("BumpDone", false)
            char:setVariable("BumpAnimFinished", false)
            char:setVariable("BumpType", bumpType)
        end
        if char.setBumpType then char:setBumpType(bumpType) end
        if BumpedState ~= nil and char.changeState then
            char:changeState(BumpedState.instance())
        end
    end)
end

local function findBestZombieTarget(char, player, maxRange)
    if not char or char:isDead() then return nil, 999 end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return nil, 999 end
    local zList = cell:getZombieList()
    if not zList then return nil, 999 end

    local cX, cY, cZ = char:getX(), char:getY(), char:getZ() or 0
    local pX = player and (tonumber(player:getX()) or nil) or nil
    local pY = player and (tonumber(player:getY()) or nil) or nil
    local pZ = player and (tonumber(player:getZ()) or nil) or nil
    local hasPlayerPos = (pX ~= nil and pY ~= nil and pZ ~= nil and math.abs(pZ - cZ) < 1.0)
    local limitSq = (maxRange or 12.0) * (maxRange or 12.0)
    local bestZ, bestScore, bestDist = nil, 999999, 999

    for i = 0, zList:size() - 1 do
        local z = zList:get(i)
        if z and z ~= char and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
            local dz = math.abs((z:getZ() or 0) - cZ)
            if dz < 0.8 then
                local zx, zy = z:getX() or 0, z:getY() or 0
                local dSq = (zx - cX)^2 + (zy - cY)^2
                if dSq <= limitSq then
                    local dist = math.sqrt(dSq)
                    local zTarget = nil
                    pcall(function() if z.getTarget then zTarget = z:getTarget() end end)
                    local score = dist
                    if zTarget == char then
                        score = score - 2.0
                    elseif player and zTarget == player then
                        score = score - 1.0
                    end
                    if hasPlayerPos and ((zx - pX)^2 + (zy - pY)^2) <= (3.5 * 3.5) then
                        score = score - 1.5
                    end
                    if score < bestScore then
                        bestScore = score
                        bestZ = z
                        bestDist = dist
                    end
                end
            end
        end
    end
    return bestZ, bestDist
end

local function hitZombieWithWeapon(char, targetZ, weapon, damageScale, knockForce)
    if not char or not targetZ or targetZ:isDead() or not weapon then return false end
    local hitOk = false
    pcall(function()
        if targetZ.Hit then
            targetZ:Hit(weapon, char, damageScale or 1.0, false, knockForce or 1.0)
            hitOk = true
        end
    end)
    return hitOk
end

function LivingWorldNPC.stepZombieCombat(char, survivorId, player, st, threat, order, followDist, playerDist)
    if not char or char:isDead() or not st or not threat then return false end
    if LivingWorldNPC.isTraversingFenceOrWindow and LivingWorldNPC.isTraversingFenceOrWindow(char) then
        return false
    end

    local now = getNowMs()
    local chasers = tonumber(threat.chaserCount) or 0
    local loadout = LivingWorldNPC.equipBestWeaponFromInventory(char, survivorId, chasers, true)
    if not loadout then return false end

    local isFirearm = (loadout.mode == "firearm")
    local scanRange = isFirearm and math.max(10.0, math.min(15.0, loadout.maxRange or 12.0)) or 13.0
    local targetZ, targetDist = findBestZombieTarget(char, player, scanRange)
    if not targetZ then
        -- Sem alvo visivel: abaixa mira de combate
        local md = char.getModData and char:getModData() or nil
        if md and md.livingWeaponStance then
            md.livingWeaponStance.aimWalk = false
        end
        return false
    end

    -- Se esta seguindo o jogador longe e nao tem zumbi colado, prioriza alcancar o jogador
    if order == "Seguindo" and player and (playerDist or 0) > 15.0 and targetDist > 3.5 then
        local md = char.getModData and char:getModData() or nil
        if md and md.livingWeaponStance then
            md.livingWeaponStance.aimWalk = false
        end
        return false
    end

    local tX, tY, tZ = targetZ:getX(), targetZ:getY(), targetZ:getZ() or char:getZ()
    local cX, cY, cZ = char:getX(), char:getY(), char:getZ() or 0
    local skills = (survivorId and LivingWorldNPC.getNpcSkills(survivorId)) or {}
    local strengthLvl = tonumber(skills["Forca"]) or 5
    local fitLvl = tonumber(skills["Aptidao Fisica"]) or 5

    st.mode = "combat"

    if isFirearm and loadout.weapon then
        local weapon = loadout.weapon
        if not isFirearmLoaded(weapon) then
            if now >= (st.nextCombatSwingMs or 0) then
                reloadFirearmFromInventory(char, weapon, st)
            end
            -- Enquanto recarrega com zumbi muito perto, afasta um pouco
            if targetDist <= 3.0 and (threat.repulseX or 0) ~= 0 then
                LivingWorldNPC.issueMove(char, cX + threat.repulseX * 5.0, cY + threat.repulseY * 5.0, cZ, true)
            else
                LivingWorldNPC.stopMove(char)
                if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, targetZ) end
            end
            return true
        end

        local fireRange = math.min(13.5, math.max(7.5, loadout.maxRange or 10.0))
        local clearLos = LivingWorldNPC.hasLineOfSight(char, targetZ)

        if targetDist > fireRange or not clearLos then
            LivingWorldNPC.tryOpenDoorAhead(char, tX, tY, true)
            LivingWorldNPC.issueMove(char, tX, tY, tZ, targetDist > 5.0)
            return true
        end

        -- Kiting leve se zumbi colar demais (< 2.0m) durante combate com arma de fogo
        if targetDist < 1.85 and (threat.repulseX or 0) ~= 0 and now < (st.nextCombatSwingMs or 0) then
            LivingWorldNPC.issueMove(char, cX + threat.repulseX * 4.0, cY + threat.repulseY * 4.0, cZ, true)
            return true
        end

        LivingWorldNPC.stopMove(char)
        if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, targetZ) end

        if now >= (st.nextCombatSwingMs or 0) then
            local recoilMs = 450
            pcall(function()
                if weapon.getRecoilDelay then
                    local rd = tonumber(weapon:getRecoilDelay(char)) or tonumber(weapon:getRecoilDelay()) or 15
                    recoilMs = math.max(380, math.min(1200, rd * 22))
                end
            end)
            st.nextCombatSwingMs = now + recoilMs

            if consumeFirearmRound(weapon) then
                local bumpType = pickAttackBumpType(loadout, char.getModData and char:getModData() or nil)
                triggerAttackAnim(char, bumpType, 420)

                pcall(function()
                    local snd = weapon.getSwingSound and weapon:getSwingSound() or nil
                    if snd and snd ~= "" and char.playSound then
                        char:playSound(snd)
                    end
                    local sRad = (weapon.getSoundRadius and tonumber(weapon:getSoundRadius())) or 35
                    local sVol = (weapon.getSoundVolume and tonumber(weapon:getSoundVolume())) or 35
                    if WorldSoundManager and WorldSoundManager.getInstance then
                        local wsm = WorldSoundManager.getInstance()
                        if wsm and wsm.addSound then
                            wsm:addSound(char, math.floor(cX), math.floor(cY), math.floor(cZ), sRad, sVol)
                        end
                    end
                    if char.startMuzzleFlash then char:startMuzzleFlash() end
                end)

                -- Chance de acerto escalada por Pontaria, distancia e panico; dano escalado pela habilidade
                local aimLvl = loadout.skillLevel or 0
                local panicVal = (type(LivingWorldNPC.getNpcPanic) == "function" and select(1, LivingWorldNPC.getNpcPanic(survivorId))) or 0
                local panicAccPenalty = math.min(0.18, (panicVal / 100.0) * 0.18)
                local hitProb = math.max(0.28, math.min(0.96, 0.58 + (aimLvl * 0.04) - (targetDist * 0.025) - panicAccPenalty))
                local roll = ((ZombRand and ZombRand(1000)) or math.random(0, 999)) / 1000.0
                local shotHit = false
                if roll <= hitProb then
                    local dmg = (type(LivingWorldNPC.computeWeaponDamage) == "function")
                        and LivingWorldNPC.computeWeaponDamage(char, survivorId, loadout)
                        or (0.85 + (aimLvl * 0.08))
                    shotHit = hitZombieWithWeapon(char, targetZ, weapon, dmg, 1.0)
                end
                if survivorId and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    if shotHit then
                        LivingWorldNPC.addNpcSkillXp(survivorId, loadout.skillName or "Pontaria", 1)
                    end
                    LivingWorldNPC.addNpcSkillXp(survivorId, "Manutencao", 1)
                end
                if type(LivingWorldNPC.applyWeaponWear) == "function" then
                    LivingWorldNPC.applyWeaponWear(char, survivorId, weapon, aimLvl)
                end
            end
        end
        return true
    end

    -- Combate corpo a corpo (ou desarmado caso sem armas brancas no inventario)
    local reach = math.max(1.35, math.min(2.25, (loadout.maxRange or 1.2) + 0.45))
    if targetDist > reach then
        LivingWorldNPC.tryOpenDoorAhead(char, tX, tY, true)
        LivingWorldNPC.issueMove(char, tX, tY, tZ, true)
        if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, targetZ) end
        return true
    end

    LivingWorldNPC.stopMove(char)
    if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, targetZ) end

    if now >= (st.nextCombatSwingMs or 0) then
        local swingMs = 740
        pcall(function()
            if loadout.weapon and loadout.weapon.getSwingTime then
                local stTime = tonumber(loadout.weapon:getSwingTime()) or 1.0
                swingMs = math.max(520, math.min(1150, math.floor(stTime * 680)))
            end
        end)
        local speedBonus = math.min(0.28, ((loadout.skillLevel or 0) * 0.02) + (fitLvl * 0.01))
        swingMs = math.floor(swingMs * (1.0 - speedBonus))
        st.nextCombatSwingMs = now + swingMs

        local bumpType = pickAttackBumpType(loadout, char.getModData and char:getModData() or nil)
        triggerAttackAnim(char, bumpType, math.min(620, swingMs - 40))

        local hitWep = loadout.weapon or getBareHandsWeapon(char)
        pcall(function()
            if hitWep and hitWep.getSwingSound and char.playSound then
                local snd = hitWep:getSwingSound()
                if snd and snd ~= "" then char:playSound(snd) end
            end
        end)

        if hitWep then
            local baseDmg = (type(LivingWorldNPC.computeWeaponDamage) == "function")
                and LivingWorldNPC.computeWeaponDamage(char, survivorId, loadout)
                or math.max(0.55, 0.70 + ((loadout.skillLevel or 0) * 0.09) + ((strengthLvl - 5) * 0.05))
            local meleeHitAny = hitZombieWithWeapon(char, targetZ, hitWep, baseDmg, 1.0)

            -- Multi-hit se a arma branca atingir mais de 1 zumbi no alcance
            local maxHits = loadout.maxHitCount or 1
            if maxHits > 1 then
                local hitsDone = 1
                local cell = type(getCell) == "function" and getCell() or nil
                local zList = cell and cell.getZombieList and cell:getZombieList() or nil
                if zList then
                    for i = 0, zList:size() - 1 do
                        if hitsDone >= maxHits then break end
                        local extraZ = zList:get(i)
                        if extraZ and extraZ ~= targetZ and extraZ ~= char and not extraZ:isDead()
                            and not LivingWorldNPC.isLivingSurvivorShell(extraZ) then
                            local dz = math.abs((extraZ:getZ() or 0) - cZ)
                            if dz < 0.8 then
                                local dExtra = math.sqrt((extraZ:getX() - cX)^2 + (extraZ:getY() - cY)^2)
                                if dExtra <= reach then
                                    if hitZombieWithWeapon(char, extraZ, hitWep, baseDmg * 0.85, 0.8) then
                                        meleeHitAny = true
                                    end
                                    hitsDone = hitsDone + 1
                                end
                            end
                        end
                    end
                end
            end

            if type(LivingWorldNPC.applyNpcAttackSkillProgressionAndWear) == "function" then
                LivingWorldNPC.applyNpcAttackSkillProgressionAndWear(char, survivorId, loadout, meleeHitAny)
            end
        end
    end
    return true
end

local function rollPlayerWeaponInjury(attacker)
    local r = (ZombRand and ZombRand(100)) or math.random(0, 99)
    local weapon = nil
    pcall(function()
        if attacker and type(attacker.getPrimaryHandItem) == "function" then
            weapon = attacker:getPrimaryHandItem()
        end
    end)

    local catType = "contundentes"
    if weapon then
        local isRanged = false
        pcall(function()
            if type(weapon.isRanged) == "function" then isRanged = (weapon:isRanged() == true) end
        end)
        if isRanged then
            catType = "tiro"
        elseif hasWeaponCat(weapon, "AXE") then
            catType = "machados"
        elseif hasWeaponCat(weapon, "LONG_BLADE") or hasWeaponCat(weapon, "SMALL_BLADE") then
            catType = "laminas"
        elseif hasWeaponCat(weapon, "SPEAR") then
            catType = "lancas"
        elseif hasWeaponCat(weapon, "BLUNT") or hasWeaponCat(weapon, "SMALL_BLUNT") then
            catType = "contundentes"
        else
            local catsStr = ""
            pcall(function()
                if type(weapon.getCategories) == "function" then
                    local c = weapon:getCategories()
                    if c ~= nil then catsStr = string.lower(tostring(c)) end
                end
            end)
            if string.find(catsStr, "axe") then
                catType = "machados"
            elseif string.find(catsStr, "blade") then
                catType = "laminas"
            elseif string.find(catsStr, "spear") then
                catType = "lancas"
            end
        end
    end

    if catType == "tiro" then
        if r < 75 then return "Ferimento de bala", 30
        elseif r < 90 then return "Fratura", 32
        else return "Corte profundo", 28 end
    elseif catType == "machados" then
        if r < 45 then return "Corte profundo", 24
        elseif r < 70 then return "Fratura", 26
        else return "Laceracao", 20 end
    elseif catType == "laminas" then
        if r < 55 then return "Corte", 16
        elseif r < 85 then return "Laceracao", 18
        else return "Arranhao", 10 end
    elseif catType == "lancas" then
        if r < 55 then return "Perfuracao", 20
        elseif r < 80 then return "Corte", 16
        else return "Arranhao", 10 end
    else -- contundentes (inclui desarmado)
        if r < 55 then return "Hematoma", 12
        elseif r < 75 then return "Fratura", 18
        else return "Arranhao", 8 end
    end
end

function LivingWorldNPC.handlePlayerHitNpc(shell, attacker, handWeapon)
    if not shell or not LivingWorldNPC.isLivingSurvivorShell(shell) then return end
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if not player then return end
    if attacker ~= nil and attacker ~= player then return end

    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local survivorId = md and md.livingSurvivorId or nil
    if not survivorId then return end

    local nowMs = getNowMs()
    local prevMs = LivingWorldNPC._lastPlayerHitMs[survivorId] or 0
    if (nowMs - prevMs) < 400 then return end
    LivingWorldNPC._lastPlayerHitMs[survivorId] = nowMs

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return end
    local age = tonumber(s.age) or 30

    -- Detecta empurrao (shove): causa dano minimo e sem ferimentos graves
    local isShove = false
    pcall(function()
        local w = handWeapon or (type(player.getPrimaryHandItem) == "function" and player:getPrimaryHandItem() or nil)
        local wType = w and type(w.getFullType) == "function" and tostring(w:getFullType()) or ""
        local onGroundNow = (type(shell.isOnFloor) == "function" and shell:isOnFloor())
            or (type(shell.isKnockedDown) == "function" and shell:isKnockedDown())
        local playerShoving = (type(player.isShoving) == "function" and player:isShoving() == true)
            or (type(player.getVariableBoolean) == "function" and player:getVariableBoolean("bShove") == true)
        if playerShoving and not onGroundNow then
            isShove = true
        elseif (not w or wType == "Base.BareHands") and not onGroundNow then
            isShove = true
        end
    end)

    if isShove then
        s.trustScore = LivingRoster.clampUnit((tonumber(s.trustScore) or 0.5) - 0.02)
        s.friendshipScore = LivingRoster.clampUnit((tonumber(s.friendshipScore) or 0.5) - 0.02)
        local h = ensureHealthRecord(s)
        local immortal = LivingWorldNPC.isNpcImmortal(survivorId)
        local nextHp = h.hp - 1
        h.hp = immortal and math.max(10, nextHp) or math.max(0, nextHp)
        LivingSurvivorData.syncToSave(s)
        if (not immortal) and h.hp <= 0 then
            LivingWorldNPC.killNpc(survivorId, shell)
            return
        end
        LivingWorldNPC.sayNpcOverhead(survivorId, "Ei! Nao me empurre!")
        if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
            LivingNpcDetailsUI.refreshIfOpen(survivorId)
        end
        return
    end

    -- Derruba confianca, amizade e romance ao ser atacado pelo jogador
    s.trustScore = LivingRoster.clampUnit((tonumber(s.trustScore) or 0.5) - 0.08)
    s.friendshipScore = LivingRoster.clampUnit((tonumber(s.friendshipScore) or 0.5) - 0.08)
    if age < 18 then
        s.romanceScore = 0.0
    else
        s.romanceScore = LivingRoster.clampUnit((tonumber(s.romanceScore) or 0.0) - 0.08)
    end

    -- Aplica dano ao NPC conforme o tipo da arma (SEM risco de infeccao Knox)
    local h = ensureHealthRecord(s)
    local immortal = LivingWorldNPC.isNpcImmortal(survivorId)
    local injuryKind, dmg = rollPlayerWeaponInjury(attacker or player)
    local partIdx = ((ZombRand and ZombRand(#LivingWorldNPC.BODY_PARTS)) or math.random(0, #LivingWorldNPC.BODY_PARTS - 1)) + 1
    local part = LivingWorldNPC.BODY_PARTS[partIdx] or "Torso"
    local nextHp = h.hp - dmg
    h.hp = immortal and math.max(10, nextHp) or math.max(0, nextHp)
    h.lastAttackKind = injuryKind .. " (" .. part .. ")"

    table.insert(h.wounds, 1, {
        part = part,
        kind = injuryKind,
        chance = 0,
        causedInfection = false,
        dmg = dmg
    })
    while #h.wounds > 16 do
        table.remove(h.wounds)
    end

    if type(LivingWorldNPC.addNpcPanic) == "function" then
        LivingWorldNPC.addNpcPanic(survivorId, 10, true)
    end
    LivingSurvivorData.syncToSave(s)
    if (not immortal) and h.hp <= 0 then
        LivingWorldNPC.killNpc(survivorId, shell)
        return
    end
    if immortal then
        LivingWorldNPC.clearNpcVisualDamage(shell)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, injuryKind .. " em " .. part .. "!")
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
end

local function isForestAt(tx, ty, tz)
    local isForest = false
    pcall(function()
        local world = type(getWorld) == "function" and getWorld() or nil
        local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
        if meta and type(meta.getZoneAt) == "function" then
            local zone = meta:getZoneAt(math.floor(tx), math.floor(ty), math.floor(tz or 0))
            if zone then
                local zType = string.lower(tostring((type(zone.getType) == "function" and zone:getType()) or ""))
                local zName = string.lower(tostring((type(zone.getName) == "function" and zone:getName()) or ""))
                if string.find(zType, "forest") or string.find(zType, "vegitation") or string.find(zType, "wood")
                    or string.find(zName, "forest") or string.find(zName, "wood") then
                    isForest = true
                end
            end
        end
        if not isForest then
            local cell = type(getCell) == "function" and getCell() or nil
            local sq = cell and cell:getGridSquare(math.floor(tx), math.floor(ty), math.floor(tz or 0)) or nil
            if sq and type(sq.HasTree) == "function" and sq:HasTree() then
                isForest = true
            end
        end
    end)
    return isForest
end

local function pickNonForestMigrationPoint(originX, originY, originZ, minDist)
    local minR = math.max(300, tonumber(minDist) or 300)
    local maxR = minR + 150
    local fz = math.floor((originZ or 0) + 0.5)
    local fallbackX, fallbackY = originX + minR, originY

    for attempt = 1, 24 do
        local angle = (ZombRand and (ZombRand(360) * math.pi / 180.0)) or (math.random() * math.pi * 2)
        local dist = minR + ((ZombRand and (ZombRand(1000) / 1000.0)) or math.random()) * (maxR - minR)
        local tx = math.floor(originX + math.cos(angle) * dist) + 0.5
        local ty = math.floor(originY + math.sin(angle) * dist) + 0.5
        if attempt == 1 then
            fallbackX, fallbackY = tx, ty
        end
        if not isForestAt(tx, ty, fz) then
            return tx, ty, fz
        end
    end
    return fallbackX, fallbackY, fz
end

function LivingWorldNPC.startPostFightMigration(survivorId, originX, originY, originZ)
    if not survivorId then return false end
    local st = LivingWorldNPC.getAiState(survivorId)
    local tx, ty, tz = pickNonForestMigrationPoint(originX, originY, originZ, 300)
    st.mode = "migrating"
    st.migrationTargetX = tx
    st.migrationTargetY = ty
    st.migrationTargetZ = tz
    st.fleeTargetX = nil
    st.fleeTargetY = nil
    st.wanderTargetX = nil
    st.wanderTargetY = nil
    st.stuckTicks = 0

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.forceHostile = false
        s.order = "Aguardando"
        s.aiState = {
            mode = st.mode,
            lastSeenPlayerX = st.lastSeenPlayerX,
            lastSeenPlayerY = st.lastSeenPlayerY,
            lastSeenPlayerZ = st.lastSeenPlayerZ,
            lostOriginX = st.lostOriginX,
            lostOriginY = st.lostOriginY,
            lostOriginZ = st.lostOriginZ,
            migrationTargetX = tx,
            migrationTargetY = ty,
            migrationTargetZ = tz
        }
        LivingSurvivorData.syncToSave(s)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, "Vou embora deste lugar...")
    return true
end

function LivingWorldNPC.stepHostileAttackOnPlayer(char, player, survivorId, trustScore, st)
    if not char or not player or player:isDead() then return end
    local cX, cY, cZ = char:getX(), char:getY(), char:getZ()
    local pX, pY, pZ = player:getX(), player:getY(), player:getZ()
    local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
    local dZ = math.abs((pZ or 0) - (cZ or 0))
    local lethal = (trustScore < 0.10) -- ODIO (nivel 2/20) ou pior = ataca ate matar

    LivingWorldNPC.equipBestWeaponFromInventory(char)
    LivingWorldNPC.tryOpenDoorAhead(char, pX, pY)
    pcall(function()
        if type(char.setTarget) == "function" then char:setTarget(player) end
        if type(char.setUseless) == "function" then char:setUseless(false) end
    end)
    LivingWorldNPC.issueMove(char, pX, pY, pZ, true)
    if type(char.faceThisObject) == "function" then
        pcall(char.faceThisObject, char, player)
    end

    if dist <= 1.55 and dZ < 0.8 and (st.hostileAttackCooldown or 0) <= 0 then
        st.hostileAttackCooldown = 30 -- ~1.5s
        -- Dispara animacao real de ataque (AttackState) estilo Project Crossed
        pcall(function()
            if type(char.setTarget) == "function" then char:setTarget(player) end
            if AttackState ~= nil and type(char.changeState) == "function" then
                char:changeState(AttackState.instance())
            end
        end)
        local attacked = false
        pcall(function()
            local bd = type(player.getBodyDamage) == "function" and player:getBodyDamage() or nil
            if bd and type(bd.getOverallBodyHealth) == "function" and type(bd.ReduceGeneralHealth) == "function" then
                local curHp = tonumber(bd:getOverallBodyHealth()) or 100
                if lethal then
                    bd:ReduceGeneralHealth(12.0)
                    attacked = true
                elseif curHp > 15.0 then
                    local dmg = math.min(10.0, curHp - 15.0)
                    if dmg > 0 then
                        bd:ReduceGeneralHealth(dmg)
                        attacked = true
                    end
                end
            end
        end)
        if attacked then
            LivingWorldNPC.sayNpcOverhead(survivorId, lethal and "Eu te odeio! Morre!" or "Afasta de mim! Ultimo aviso!")
        elseif not lethal then
            LivingWorldNPC.sayNpcOverhead(survivorId, "Nao me teste de novo!")
        end

        -- Apos matar ou quase matar o jogador (<= 18% de vida), inicia migracao >= 300m para fora de floresta
        local postHp = 100
        pcall(function()
            local bd = type(player.getBodyDamage) == "function" and player:getBodyDamage() or nil
            if bd and type(bd.getOverallBodyHealth) == "function" then
                postHp = tonumber(bd:getOverallBodyHealth()) or 100
            end
        end)
        if player:isDead() or postHp <= 18.0 then
            LivingWorldNPC.startPostFightMigration(survivorId, cX, cY, cZ)
        end
    end
end


return LivingWorldNPC
