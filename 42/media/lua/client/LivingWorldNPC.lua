--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingWorldNPC.lua
    Descricao: Orquestrador central dos NPCs do roster do servidor.
      Submodulos em 42/media/lua/client/npc/:
        - LivingNpcInventory.lua  (habilidades, carga e inventario)
        - LivingNpcHealth.lua     (saude, temperatura, ferimentos e cura)
        - LivingNpcRest.lua       (descanso em moveis e chao)
        - LivingNpcCombat.lua     (combate, ameacas, imortalidade, morte e guarda Visceral)
        - LivingNpcMovement.lua   (aparencia, postura, portas e seguimento)
        - LivingNpcSpawn.lua      (spawn e restauracao 3D)
--]]

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC._internal = LivingWorldNPC._internal or {}

local getNowMs = function(...) return LivingWorldNPC._internal.getNowMs(...) end
local ensureHealthRecord = function(...) return LivingWorldNPC._internal.ensureHealthRecord(...) end
local safeCall = function(...) return LivingWorldNPC._internal.safeCall(...) end
local safeSetVar = function(...) return LivingWorldNPC._internal.safeSetVar(...) end
local clearNpcRestState = function(...)
    if LivingWorldNPC.clearNpcRestState then
        return LivingWorldNPC.clearNpcRestState(...)
    end
    return LivingWorldNPC._internal.stopNpcRestVisual(...)
end



-- Carrega submodulos (todos anexam funcoes na mesma tabela global LivingWorldNPC)
require "npc/LivingNpcInventory"
require "npc/LivingNpcSkills"
require "npc/LivingNpcHealth"
require "npc/LivingNpcRest"
require "npc/LivingNpcCombat"
require "npc/LivingNpcActorLib"
require "npc/LivingNpcActivities"
require "npc/LivingNpcVehicle"
require "npc/LivingNpcMovement"
require "npc/LivingNpcSpawn"

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC.companions = LivingWorldNPC.companions or {}
LivingWorldNPC.immortalState = LivingWorldNPC.immortalState or {}
LivingWorldNPC.immuneState = LivingWorldNPC.immuneState or {}
LivingWorldNPC.tickCounter = 0
LivingWorldNPC.followCheckInterval = 3
LivingWorldNPC.DEFAULT_WANDER_RADIUS = 100
LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS = 16
LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS = 8
LivingWorldNPC.DEFAULT_REST_RADIUS = 14
LivingWorldNPC.DEFAULT_ZOMBIE_SWITCH_CHANCE = 0.5
LivingWorldNPC.DEFAULT_ENGAGE_ZOMBIES_RADIUS_OUTNUMBERED = 3.0
LivingWorldNPC.DEFAULT_MAP_RESOLUTION = 1024
LivingWorldNPC.DEFAULT_MAP_RADIUS = 14
LivingWorldNPC.LOS_GRACE_MS = 5000
LivingWorldNPC.aiState = LivingWorldNPC.aiState or {}
LivingWorldNPC._activeZombieAttacks = LivingWorldNPC._activeZombieAttacks or {}

function LivingWorldNPC.getZombieChangeTargetChance(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local val = s and tonumber(s.zombieChangeTargetChanceWhenProvocated) or nil
    if val == nil then return LivingWorldNPC.DEFAULT_ZOMBIE_SWITCH_CHANCE end
    return math.max(0.0, math.min(1.0, val))
end

function LivingWorldNPC.setZombieChangeTargetChance(survivorId, value)
    if not survivorId then return LivingWorldNPC.DEFAULT_ZOMBIE_SWITCH_CHANCE end
    local raw = tostring(value or "0.5")
    raw = string.gsub(raw, ",", ".")
    local num = tonumber(raw)
    if num == nil then num = LivingWorldNPC.DEFAULT_ZOMBIE_SWITCH_CHANCE end
    num = math.max(0.0, math.min(1.0, math.floor(num * 100 + 0.5) / 100))
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.zombieChangeTargetChanceWhenProvocated = num
        LivingSurvivorData.syncToSave(s)
    end
    return num
end

function LivingWorldNPC.getEngageZombiesRadiusWhenOutnumbered(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local val = s and tonumber(s.engageZombiesRadiusWhenOutnumbered) or nil
    if val == nil then return LivingWorldNPC.DEFAULT_ENGAGE_ZOMBIES_RADIUS_OUTNUMBERED end
    return math.max(0.0, math.min(50.0, math.floor(val * 10 + 0.5) / 10))
end

function LivingWorldNPC.setEngageZombiesRadiusWhenOutnumbered(survivorId, value)
    if not survivorId then return LivingWorldNPC.DEFAULT_ENGAGE_ZOMBIES_RADIUS_OUTNUMBERED end
    local raw = tostring(value or tostring(LivingWorldNPC.DEFAULT_ENGAGE_ZOMBIES_RADIUS_OUTNUMBERED))
    raw = string.gsub(raw, ",", ".")
    local num = tonumber(raw)
    if num == nil then num = LivingWorldNPC.DEFAULT_ENGAGE_ZOMBIES_RADIUS_OUTNUMBERED end
    num = math.max(0.0, math.min(50.0, math.floor(num * 10 + 0.5) / 10))
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.engageZombiesRadiusWhenOutnumbered = num
        LivingSurvivorData.syncToSave(s)
    end
    return num
end

function LivingWorldNPC.getNpcMapResolution(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local val = s and tonumber(s.mapResolution) or nil
    if val == nil then return LivingWorldNPC.DEFAULT_MAP_RESOLUTION end
    return math.max(256, math.min(1920, math.floor(val + 0.5)))
end

function LivingWorldNPC.setNpcMapResolution(survivorId, value)
    if not survivorId then return LivingWorldNPC.DEFAULT_MAP_RESOLUTION end
    local num = tonumber(value)
    if num == nil then num = LivingWorldNPC.DEFAULT_MAP_RESOLUTION end
    num = math.max(256, math.min(1920, math.floor(num + 0.5)))
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.mapResolution = num
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and type(ch.getModData) == "function" then
        local md = ch:getModData()
        if md then md.mapResolution = num end
    end
    return num
end

function LivingWorldNPC.getNpcMapRadius(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local val = s and tonumber(s.mapRadius) or nil
    if val == nil then return LivingWorldNPC.DEFAULT_MAP_RADIUS end
    return math.max(4, math.min(40, math.floor(val + 0.5)))
end

function LivingWorldNPC.setNpcMapRadius(survivorId, value)
    if not survivorId then return LivingWorldNPC.DEFAULT_MAP_RADIUS end
    local num = tonumber(value)
    if num == nil then num = LivingWorldNPC.DEFAULT_MAP_RADIUS end
    num = math.max(4, math.min(40, math.floor(num + 0.5)))
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.mapRadius = num
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and type(ch.getModData) == "function" then
        local md = ch:getModData()
        if md then md.mapRadius = num end
    end
    return num
end

function LivingWorldNPC.resetNpcState(survivorId)
    if not survivorId then return false end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local st = LivingWorldNPC.getAiState(survivorId)
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)

    if s then
        if type(LivingSurvivorData.applyActiveAction) == "function" then
            LivingSurvivorData.applyActiveAction(s, "none")
        else
            s.activeAction = "none"
            s.resting = false
            s.smokingActive = false
            s.readingActive = false
        end
    end
    if st then
        st.mode = "normal"
        st.fleeTargetX = nil
        st.fleeTargetY = nil
        st.fleeTargetZ = nil
        st.wanderTargetX = nil
        st.wanderTargetY = nil
        st.wanderTargetZ = nil
        st.migrationTargetX = nil
        st.migrationTargetY = nil
        st.migrationTargetZ = nil
        st.restTargetX = nil
        st.restTargetY = nil
        st.restTargetZ = nil
        st.restActionName = nil
        st.restActionUntilMs = nil
        st.restActionNextMs = nil
        st.restTriggeredByPlayer = false
        st._panicLastVisible = 0
        st._panicLastMs = nil
        st.stuckTicks = 0
        st.nextCombatSwingMs = 0
        st.attackCooldown = 0
        st.eatCooldownUntilMs = 0
    end

    if ch and not ch:isDead() then
        local ActorLib = LivingWorldNPC.ActorLib
        local md = type(ch.getModData) == "function" and ch:getModData() or nil
        if md then
            md.livingPoseLock = nil
            md.livingWallClimb = nil
            md.livingActiveLowClimb = nil
            md.livingActiveWindowClimb = nil
            md.livingAllowWindowClimbUntilMs = nil
            md.livingWindowAbortCooldownUntilMs = nil
            md.livingWindowSteerUntilMs = nil
            md.livingUnauthorizedWindowMs = nil
            md.livingDoorDetour = nil
            md.livingAttackAnimUntilMs = nil
            md.livingActivityBumpType = nil
            md.livingActivityHideWeapon = nil
            md.livingEatAction = nil
            md.livingVehicleState = nil
            md.livingVisuallyResting = nil
            md.isCrouching = false
            md.isMoving = false
            md.lastTargetX = nil
            md.lastTargetY = nil
            md.lastTargetZ = nil
            md.lastFollowX = nil
            md.lastFollowY = nil
            md.lastFollowZ = nil
            md.stuckTicks = 0
            md.livingCompletedClimbIds = {}
            md.livingLastDirectEdgeKey = nil
        end

        if ActorLib then
            if type(ActorLib.clearPoseLock) == "function" then ActorLib.clearPoseLock(ch) end
            if type(ActorLib.clearActionAnimVars) == "function" then ActorLib.clearActionAnimVars(ch) end
            if type(ActorLib.cancelMove) == "function" then ActorLib.cancelMove(ch) end
        end
        clearNpcRestState(st, ch)

        pcall(function()
            local veh = type(ch.getVehicle) == "function" and ch:getVehicle() or nil
            if veh and type(veh.exit) == "function" then
                pcall(veh.exit, veh, ch)
            end
            if type(ch.setVehicle) == "function" then ch:setVehicle(nil) end
            if type(ch.setSolid) == "function" then ch:setSolid(true) end
            if type(ch.setCollidable) == "function" then ch:setCollidable(true) end
            if type(ch.setIgnoreMovement) == "function" then ch:setIgnoreMovement(false) end
            if type(ch.setRunning) == "function" then ch:setRunning(false) end
            if type(ch.setMoving) == "function" then ch:setMoving(false) end
            if type(ch.setSprinting) == "function" then ch:setSprinting(false) end
            if type(ch.setSneaking) == "function" then ch:setSneaking(false) end
            if type(ch.setTarget) == "function" then ch:setTarget(nil) end
            if type(ch.clearAggroList) == "function" then ch:clearAggroList() end
            if type(ch.setNoTeeth) == "function" then ch:setNoTeeth(true) end
            if ActorLib and type(ActorLib.exitActionStateToIdle) == "function" then
                ActorLib.exitActionStateToIdle(ch)
            elseif ZombieIdleState ~= nil then
                if type(ch.setDefaultState) == "function" then ch:setDefaultState(ZombieIdleState.instance()) end
                if type(ch.changeState) == "function" then ch:changeState(ZombieIdleState.instance()) end
            end
        end)

        -- Garante que o NPC nao fique preso dentro de uma parede/janela/objeto apos o reset
        local sq = (type(ch.getCurrentSquare) == "function" and ch:getCurrentSquare())
            or (type(ch.getSquare) == "function" and ch:getSquare())
        local needRelocate = true
        if sq and ActorLib and type(ActorLib.isSquareWalkable) == "function" and ActorLib.isSquareWalkable(sq) then
            needRelocate = false
        end
        if needRelocate then
            local cX, cY = ch:getX(), ch:getY()
            local safeSq = (sq and ActorLib and type(ActorLib.findBestAdjacentStandSquare) == "function")
                and ActorLib.findBestAdjacentStandSquare(sq, cX, cY)
                or nil
            if not safeSq then
                local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                    or (type(getPlayer) == "function" and getPlayer() or nil)
                if p and type(LivingWorldNPC.findStandableNearCharacter) == "function" then
                    safeSq = LivingWorldNPC.findStandableNearCharacter(p, 1)
                end
            end
            if safeSq and type(LivingWorldNPC.moveCharacterInstant) == "function" then
                LivingWorldNPC.moveCharacterInstant(ch, safeSq:getX() + 0.5, safeSq:getY() + 0.5, safeSq:getZ())
            end
        end

        if type(LivingWorldNPC.maintainHumanPosture) == "function" then
            LivingWorldNPC.maintainHumanPosture(ch, false, false)
        end
        if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
            LivingWorldNPC.syncWornClothesFromInventory(ch, false)
        end
        if type(LivingWorldNPC.equipBestWeaponFromInventory) == "function" then
            LivingWorldNPC.equipBestWeaponFromInventory(ch, survivorId, 0, false)
        end
        if type(ch.resetModelNextFrame) == "function" then
            pcall(ch.resetModelNextFrame, ch)
        end
        if md then
            md.anchorX = ch:getX()
            md.anchorY = ch:getY()
            md.anchorZ = math.floor((ch:getZ() or 0) + 0.5)
        end
        if s then
            s.worldPos = { x = ch:getX(), y = ch:getY(), z = math.floor((ch:getZ() or 0) + 0.5), active = true }
        end
    end

    if s then
        LivingSurvivorData.syncToSave(s)
    end
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, "Estado resetado!")
    return true
end

local function removeDeadBodyFromWorld(body)
    if not body then return end
    pcall(function()
        local bSq = type(body.getSquare) == "function" and body:getSquare() or nil
        if bSq and type(bSq.removeCorpse) == "function" then
            bSq:removeCorpse(body, false)
        end
    end)
    pcall(function() if type(body.removeFromSquare) == "function" then body:removeFromSquare() end end)
    pcall(function() if type(body.removeFromWorld) == "function" then body:removeFromWorld() end end)
end

local function sweepAreaDeadBodies(cell, cx, cy, cz, survivorId, preExistingSet)
    if not cell or type(cell.getGridSquare) ~= "function" then return end
    local bx = math.floor(tonumber(cx) or 0)
    local by = math.floor(tonumber(cy) or 0)
    local bz = math.floor(tonumber(cz) or 0)
    local sidStr = tostring(survivorId or "")
    for dx = -2, 2 do
        for dy = -2, 2 do
            local sq = cell:getGridSquare(bx + dx, by + dy, bz)
            local list = sq and type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
            if list and type(list.size) == "function" and type(list.get) == "function" then
                for i = list:size() - 1, 0, -1 do
                    local body = list:get(i)
                    if body then
                        local bodyMd = type(body.getModData) == "function" and body:getModData() or nil
                        local matchesNpc = bodyMd and (
                            tostring(bodyMd.livingSurvivorId or "") == sidStr
                            or bodyMd.livingResetKill == true
                        )
                        if matchesNpc or (preExistingSet and not preExistingSet[body]) then
                            removeDeadBodyFromWorld(body)
                        end
                    end
                end
            end
        end
    end
end

local function snapshotAreaDeadBodies(cell, cx, cy, cz)
    local seen = {}
    if not cell or type(cell.getGridSquare) ~= "function" then return seen end
    local bx = math.floor(tonumber(cx) or 0)
    local by = math.floor(tonumber(cy) or 0)
    local bz = math.floor(tonumber(cz) or 0)
    for dx = -2, 2 do
        for dy = -2, 2 do
            local sq = cell:getGridSquare(bx + dx, by + dy, bz)
            local list = sq and type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
            if list and type(list.size) == "function" and type(list.get) == "function" then
                for i = 0, list:size() - 1 do
                    local b = list:get(i)
                    if b then seen[b] = true end
                end
            end
        end
    end
    return seen
end

-- Mata o NPC atual, limpa qualquer corpo/entidade anterior do chao e spawna um novo vivo no mesmo local.
function LivingWorldNPC.replaceNpcAtCurrentLocation(survivorId)
    if not survivorId then return false, "ID do NPC invalido" end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return false, "Dados do NPC indisponiveis" end

    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return false, "Celula do mundo indisponivel" end

    local sidStr = tostring(survivorId)
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    local strayShells = {}
    local zList = type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    if zList and type(zList.size) == "function" and type(zList.get) == "function" then
        for i = zList:size() - 1, 0, -1 do
            local z = zList:get(i)
            local zMd = z and type(z.getModData) == "function" and z:getModData() or nil
            if zMd and tostring(zMd.livingSurvivorId or "") == sidStr then
                table.insert(strayShells, z)
                if not ch then ch = z end
            end
        end
    end

    local savedPos = type(s.worldPos) == "table" and s.worldPos or nil
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)

    local x, y, z
    if ch then
        x = tonumber(ch:getX())
        y = tonumber(ch:getY())
        z = tonumber(ch:getZ())
    end
    if not x and savedPos and savedPos.x then
        x = tonumber(savedPos.x)
        y = tonumber(savedPos.y)
        z = tonumber(savedPos.z) or 0
    end
    if not x and player then
        x = tonumber(player:getX())
        y = tonumber(player:getY())
        z = tonumber(player:getZ()) or 0
    end
    if not x or not y then return false, "Posicao do NPC indisponivel" end
    z = z or 0

    local origGX, origGY, origGZ = math.floor(x), math.floor(y), math.floor(z)
    local square = type(cell.getGridSquare) == "function" and cell:getGridSquare(origGX, origGY, origGZ) or nil
    if (not square or (type(LivingWorldNPC.isStandableSquare) == "function" and not LivingWorldNPC.isStandableSquare(square)))
        and type(LivingWorldNPC.findSafeSquareNear) == "function" then
        square = LivingWorldNPC.findSafeSquareNear(x, y, z) or square
    end
    if not square then return false, "Quadrado atual do NPC indisponivel" end
    local exactTileMatch = (square:getX() == origGX and square:getY() == origGY and square:getZ() == origGZ)

    local wasDeadBefore = (s.isDead == true)
    local prevOrder = (not wasDeadBefore and s.order == "Seguindo") and "Seguindo" or "Aguardando"

    -- Consolida todas as referencias antigas (ch + duplicadas) para matar e limpar uma unica vez
    local allOldShells = {}
    local seenShells = {}
    local function pushOldShell(ent)
        if ent and not seenShells[ent] then
            seenShells[ent] = true
            table.insert(allOldShells, ent)
        end
    end
    pushOldShell(ch)
    for _, z in ipairs(strayShells) do
        pushOldShell(z)
    end

    -- Libera travas/veiculos/poses e preserva o inventario antes de matar e limpar
    local ActorLib = LivingWorldNPC.ActorLib
    if ch and not ch:isDead() and type(LivingWorldNPC.saveNpcInventory) == "function" then
        LivingWorldNPC.saveNpcInventory(ch, survivorId)
    end
    for _, oldChar in ipairs(allOldShells) do
        pcall(function()
            local veh = type(oldChar.getVehicle) == "function" and oldChar:getVehicle() or nil
            if veh and type(veh.exit) == "function" then pcall(veh.exit, veh, oldChar) end
            if ActorLib then
                if type(ActorLib.clearPoseLock) == "function" then ActorLib.clearPoseLock(oldChar) end
                if type(ActorLib.exitActionStateToIdle) == "function" then ActorLib.exitActionStateToIdle(oldChar) end
            end
            if type(oldChar.setPrimaryHandItem) == "function" then oldChar:setPrimaryHandItem(nil) end
            if type(oldChar.setSecondaryHandItem) == "function" then oldChar:setSecondaryHandItem(nil) end
            if type(oldChar.clearWornItems) == "function" then oldChar:clearWornItems() end
            local inv = type(oldChar.getInventory) == "function" and oldChar:getInventory() or nil
            if inv then
                if type(inv.removeAllItems) == "function" then inv:removeAllItems() end
                if type(inv.getItems) == "function" then
                    local items = inv:getItems()
                    for i = items:size() - 1, 0, -1 do
                        inv:Remove(items:get(i))
                    end
                end
            end
        end)
    end

    if LivingWorldNPC._pendingCorpseLoot then
        LivingWorldNPC._pendingCorpseLoot[survivorId] = nil
    end
    if LivingWorldNPC._pendingZombify then
        LivingWorldNPC._pendingZombify[survivorId] = nil
    end
    LivingWorldNPC._pendingResetCorpseClear = LivingWorldNPC._pendingResetCorpseClear or {}
    LivingWorldNPC._pendingResetCorpseClear[survivorId] = (getNowMs and getNowMs() or 0) + 8000

    -- Remove qualquer cadaver pre-existente do NPC (caso ja estivesse morto) e registra cadaveres anteriores
    sweepAreaDeadBodies(cell, x, y, z, survivorId, nil)
    local oldBodies = snapshotAreaDeadBodies(cell, x, y, z)

    -- Mata o NPC antigo e garante que o corpo nao permaneca no chao
    for _, oldChar in ipairs(allOldShells) do
        pcall(function()
            local md = type(oldChar.getModData) == "function" and oldChar:getModData() or nil
            if md then
                md.livingImmortal = false
                md.livingAllowDeath = false
                md.livingResetKill = true
            end
            if type(oldChar.setInvulnerable) == "function" then oldChar:setInvulnerable(false) end
            if type(oldChar.setNoDamage) == "function" then oldChar:setNoDamage(false) end
            if not oldChar:isDead() then
                if type(oldChar.setHealth) == "function" then oldChar:setHealth(0.0) end
                if type(oldChar.Kill) == "function" then oldChar:Kill(nil) elseif type(oldChar.die) == "function" then oldChar:die() end
            end
        end)
    end

    sweepAreaDeadBodies(cell, x, y, z, survivorId, oldBodies)
    for _, oldChar in ipairs(allOldShells) do
        pcall(function() if type(oldChar.removeFromSquare) == "function" then oldChar:removeFromSquare() end end)
        pcall(function() if type(oldChar.removeFromWorld) == "function" then oldChar:removeFromWorld() end end)
    end

    LivingWorldNPC.companions[survivorId] = nil
    if LivingWorldNPC.immortalState then
        LivingWorldNPC.immortalState[survivorId] = nil
    end
    if LivingWorldNPC.immuneState then
        LivingWorldNPC.immuneState[survivorId] = nil
    end

    local spawnX = exactTileMatch and x or (square:getX() + 0.5)
    local spawnY = exactTileMatch and y or (square:getY() + 0.5)
    local spawnZ = exactTileMatch and z or square:getZ()

    s.isDead = false
    if type(LivingSurvivorData.applyActiveAction) == "function" then
        LivingSurvivorData.applyActiveAction(s, (prevOrder == "Seguindo") and "follow" or "none")
    else
        s.resting = false
        s.order = prevOrder
    end
    s.health = { hp = 100, knoxInfected = false, infectionProgress = 0, lastAttackKind = "", wounds = {} }
    s.worldPos = { x = spawnX, y = spawnY, z = math.floor(spawnZ + 0.5), active = true }
    LivingSurvivorData.syncToSave(s)

    local replacement, err = LivingWorldNPC.instantiateNpcAtSquare(survivorId, square, nil, prevOrder ~= "Seguindo")
    if not replacement then return false, err or "Falha ao recriar NPC" end

    if exactTileMatch and type(LivingWorldNPC.moveCharacterInstant) == "function" then
        LivingWorldNPC.moveCharacterInstant(replacement, spawnX, spawnY, spawnZ)
        local repMd = type(replacement.getModData) == "function" and replacement:getModData() or nil
        if repMd and prevOrder ~= "Seguindo" then
            repMd.anchorX = spawnX
            repMd.anchorY = spawnY
            repMd.anchorZ = spawnZ
        end
        s.worldPos = { x = spawnX, y = spawnY, z = math.floor(spawnZ + 0.5), active = true }
        LivingSurvivorData.syncToSave(s)
    end

    if type(LivingWorldNPC.restoreNpcInventory) == "function" then
        LivingWorldNPC.restoreNpcInventory(replacement, survivorId)
    end
    if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
        LivingWorldNPC.syncWornClothesFromInventory(replacement, false)
    end
    if type(LivingWorldNPC.healNpc) == "function" then LivingWorldNPC.healNpc(survivorId) end
    if type(LivingWorldNPC.applyImmortalShield) == "function" then
        LivingWorldNPC.applyImmortalShield(replacement, true)
    end
    LivingWorldNPC.resetNpcState(survivorId)
    return true
end

LivingWorldNPC.BODY_PARTS = {
    "Cabeca", "Pescoco", "Torso",
    "Braco Esq.", "Antebraco Esq.", "Mao Esq.",
    "Braco Dir.", "Antebraco Dir.", "Mao Dir.",
    "Virilha",
    "Coxa Esq.", "Canela Esq.", "Pe Esq.",
    "Coxa Dir.", "Canela Dir.", "Pe Dir."
}


local function clampRadius(val, minV, maxV, fallback)
    local num = tonumber(val)
    if not num or num <= 0 then return fallback end
    return math.max(minV, math.min(maxV, math.floor(num + 0.5)))
end

function LivingWorldNPC.getNpcWanderRadius(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return clampRadius(s and s.wanderRadius, 5, 1000, LivingWorldNPC.DEFAULT_WANDER_RADIUS)
end

function LivingWorldNPC.setNpcWanderRadius(survivorId, radius)
    if not survivorId then return LivingWorldNPC.DEFAULT_WANDER_RADIUS end
    local num = clampRadius(radius, 5, 1000, LivingWorldNPC.DEFAULT_WANDER_RADIUS)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.wanderRadius = num
        LivingSurvivorData.syncToSave(s)
    end
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and type(ch.getModData) == "function" then
        local md = ch:getModData()
        if md then md.wanderRadius = num end
    end
    return num
end

function LivingWorldNPC.getNpcChaseSafeRadius(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return clampRadius(s and s.chaseSafeRadius, 2, 100, LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS)
end

function LivingWorldNPC.setNpcChaseSafeRadius(survivorId, radius)
    if not survivorId then return LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS end
    local num = clampRadius(radius, 2, 100, LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.chaseSafeRadius = num
        LivingSurvivorData.syncToSave(s)
    end
    return num
end

function LivingWorldNPC.getNpcIdleSafeRadius(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return clampRadius(s and s.idleSafeRadius, 2, 100, LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS)
end

function LivingWorldNPC.setNpcIdleSafeRadius(survivorId, radius)
    if not survivorId then return LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS end
    local num = clampRadius(radius, 2, 100, LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.idleSafeRadius = num
        LivingSurvivorData.syncToSave(s)
    end
    return num
end

function LivingWorldNPC.getNpcRestRadius(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return clampRadius(s and s.restRadius, 2, 100, LivingWorldNPC.DEFAULT_REST_RADIUS)
end

function LivingWorldNPC.setNpcRestRadius(survivorId, radius)
    if not survivorId then return LivingWorldNPC.DEFAULT_REST_RADIUS end
    local num = clampRadius(radius, 2, 100, LivingWorldNPC.DEFAULT_REST_RADIUS)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.restRadius = num
        LivingSurvivorData.syncToSave(s)
    end
    return num
end

function LivingWorldNPC.getAiState(survivorId)
    local st = LivingWorldNPC.aiState[survivorId]
    if not st then
        local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
        local saved = s and type(s.aiState) == "table" and s.aiState or nil
        st = {
            mode = (saved and saved.mode) or "normal",
            lastSeenPlayerX = saved and tonumber(saved.lastSeenPlayerX) or nil,
            lastSeenPlayerY = saved and tonumber(saved.lastSeenPlayerY) or nil,
            lastSeenPlayerZ = saved and tonumber(saved.lastSeenPlayerZ) or nil,
            lostOriginX = saved and tonumber(saved.lostOriginX) or nil,
            lostOriginY = saved and tonumber(saved.lostOriginY) or nil,
            lostOriginZ = saved and tonumber(saved.lostOriginZ) or nil,
            migrationTargetX = saved and tonumber(saved.migrationTargetX) or nil,
            migrationTargetY = saved and tonumber(saved.migrationTargetY) or nil,
            migrationTargetZ = saved and tonumber(saved.migrationTargetZ) or nil,
            fleeTargetX = nil,
            fleeTargetY = nil,
            fleeTargetZ = nil,
            fleeRepathCooldown = 0,
            wanderTargetX = nil,
            wanderTargetY = nil,
            wanderTargetZ = nil,
            attackCooldown = 0,
            infectionTick = 0,
            lastCheckX = nil,
            lastCheckY = nil,
            stuckTicks = 0
        }
        LivingWorldNPC.aiState[survivorId] = st
    end
    return st
end


function LivingWorldNPC.syncRosterStatusesLive()
    local npcs = LivingRoster.getNpcs(true)
    for _, npc in ipairs(npcs) do
        local id = npc.id
        if id then
            local editingLocally = (LivingNpcDetailsUI and type(LivingNpcDetailsUI.isDraggingNpc) == "function" and LivingNpcDetailsUI.isDraggingNpc(id))
                or (LivingSurvivorData and type(LivingSurvivorData.hasRecentLocalEdit) == "function" and LivingSurvivorData.hasRecentLocalEdit(id, 2500))
            if not editingLocally then
                local last = LivingWorldNPC._lastRosterSync[id]
                local changed = (not last)
                    or (math.abs((last.trust or -1) - (npc.trust or 0.5)) > 0.001)
                    or (math.abs((last.friendship or -1) - (npc.friendship or 0.5)) > 0.001)
                    or (math.abs((last.romance or -1) - (npc.romance or 0.0)) > 0.001)
                if changed then
                    LivingWorldNPC._lastRosterSync[id] = {
                        trust = npc.trust,
                        friendship = npc.friendship,
                        romance = npc.romance
                    }
                    local s = LivingSurvivorData.getOrCreateSurvivor(id)
                    if s then
                        local age = tonumber(s.age) or 30
                        s.trustScore = LivingRoster.normalizeScore(npc.trust, s.trustScore)
                        s.friendshipScore = LivingRoster.normalizeScore(npc.friendship, s.friendshipScore)
                        s.romanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(npc.romance, s.romanceScore)
                        if npc.trustLabel and npc.trustLabel ~= "" then s.trustLabel = npc.trustLabel end
                        if npc.friendshipLabel and npc.friendshipLabel ~= "" then s.friendshipLabel = npc.friendshipLabel end
                        if age >= 18 and npc.romanceLabel and npc.romanceLabel ~= "" then s.romanceLabel = npc.romanceLabel end
                        if type(LivingSurvivorData.refreshEnumLabels) == "function" then
                            LivingSurvivorData.refreshEnumLabels(s, false)
                        end
                        LivingSurvivorData.syncToSave(s)
                        if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                            LivingNpcDetailsUI.refreshIfOpen(id)
                        end
                    end
                end
            end
        end
    end
end

-- =========================================================================
-- EXCLUSIVIDADE MUTUA DE ACOES (19 ACOES) & FOCO ATUAL DO NPC
-- =========================================================================

local C_a_tilde = string.char(227)
local C_e_acute = string.char(233)
local C_o_tilde = string.char(245)

local EXERCISE_LABELS = {
    squats = "Agachamentos",
    pushups = "Flex" .. C_o_tilde .. "es",
    situp = "Abdominais",
    burpees = "Burpees"
}

function LivingWorldNPC.getNpcActiveAction(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return "none" end
    if type(LivingSurvivorData.getActiveAction) == "function" then
        return LivingSurvivorData.getActiveAction(s)
    end
    return tostring(s.activeAction or "none")
end

function LivingWorldNPC.setNpcAction(survivorId, actionId, opts)
    if not survivorId then return false, "ID do NPC invalido" end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return false, "Dados do NPC indisponiveis" end

    local nextAction = tostring(actionId or "none")
    if not (LivingSurvivorData.VALID_ACTIONS and LivingSurvivorData.VALID_ACTIONS[nextAction]) then
        return false, "Acao invalida"
    end

    if nextAction == "aggressive_zombies" then
        if not LivingWorldNPC.isNpcCombatEnabled(survivorId) then
            return false, "Ative 'permitir combate com zumbis' primeiro"
        end
        if LivingWorldNPC.getNpcActiveAction(survivorId) == "follow_fear" or LivingWorldNPC.isNpcFearZombies(survivorId) then
            return false, "Nao pode ativar agressivo contra zumbis com medo de zumbis ativo"
        end
    end

    local prevAction = LivingWorldNPC.getNpcActiveAction(survivorId)
    local st = LivingWorldNPC.getAiState(survivorId)
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    local aliveChar = (char and not char:isDead()) and char or nil

    if st and st.npcActivityId and st.npcActivityId ~= nextAction then
        if type(LivingWorldNPC.stopNpcActivity) == "function" then
            LivingWorldNPC.stopNpcActivity(survivorId, st)
        end
    end

    if st and (st.manualRestAction ~= nil or st.restActionName ~= nil) and st.restActionName ~= nextAction then
        if type(LivingWorldNPC._internal.endRestActionItem) == "function" then
            LivingWorldNPC._internal.endRestActionItem(aliveChar, st)
        end
        st.manualRestAction = nil
        st.restActionName = nil
        st.restActionUntilMs = nil
        if aliveChar and LivingWorldNPC.ActorLib and type(LivingWorldNPC.ActorLib.clearPoseLock) == "function" then
            local lock = LivingWorldNPC.ActorLib.getPoseLock and LivingWorldNPC.ActorLib.getPoseLock(aliveChar) or nil
            if lock and lock.mode == "rest_action" then
                LivingWorldNPC.ActorLib.clearPoseLock(aliveChar)
            end
        end
        if aliveChar and type(LivingWorldNPC._internal.stopNpcRestVisual) == "function" then
            LivingWorldNPC._internal.stopNpcRestVisual(aliveChar)
        end
    end

    if nextAction ~= "rest" then
        if st then st.restTriggeredByPlayer = false end
        if nextAction ~= "smoke" and nextAction ~= "read_book" then
            if type(LivingWorldNPC.clearNpcRestState) == "function" then
                LivingWorldNPC.clearNpcRestState(st, aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.applyNpcStandUp) == "function" then
                LivingWorldNPC._internal.applyNpcStandUp(aliveChar)
            end
        elseif st and (st.restPhase == "sitting" or st.restPhase == "walking" or st.restTargetX ~= nil) then
            if type(LivingWorldNPC.clearNpcRestState) == "function" then
                LivingWorldNPC.clearNpcRestState(st, aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.applyNpcStandUp) == "function" then
                LivingWorldNPC._internal.applyNpcStandUp(aliveChar)
            end
        end
    end

    if aliveChar and nextAction ~= "follow" and nextAction ~= "follow_fear" then
        local inVeh = (st and st.inVehicle) or (type(aliveChar.getVehicle) == "function" and aliveChar:getVehicle() ~= nil)
        if inVeh and type(LivingWorldNPC.exitNpcFromVehicle) == "function" then
            local p = (type(getPlayer) == "function" and getPlayer()) or nil
            LivingWorldNPC.exitNpcFromVehicle(aliveChar, survivorId, p, 1)
        end
    end

    if st then
        if nextAction ~= "follow_fear" and st.mode == "fleeing" then
            st.mode = "normal"
            st.fleeTargetX = nil
            st.fleeTargetY = nil
            st.fleeTargetZ = nil
            st.fleeRepathCooldown = 0
        end
        if nextAction ~= "follow" and st.mode == "evading" then
            st.mode = "normal"
            st.fleeTargetX = nil
            st.fleeTargetY = nil
            st.fleeTargetZ = nil
            st.fleeRepathCooldown = 0
        end
        if nextAction ~= "hostile_player" and st.mode == "hostile" then
            st.mode = "normal"
        end
        if nextAction ~= "aggressive_zombies" and st.mode == "combat" then
            if aliveChar and type(LivingWorldNPC.finishZombieCombat) == "function" then
                LivingWorldNPC.finishZombieCombat(aliveChar, st)
            else
                st.mode = "normal"
            end
        end
        if nextAction == "none" and (st.mode == "returning" or st.mode == "wandering" or st.mode == "activity") then
            st.mode = "normal"
            st.wanderTargetX = nil
            st.wanderTargetY = nil
            st.wanderTargetZ = nil
            st.stuckTicks = 0
        end
        if LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[nextAction] then
            if type(st.npcActivityCooldowns) == "table" then
                st.npcActivityCooldowns[nextAction] = nil
            end
            if type(st.npcActivityReasons) == "table" then
                st.npcActivityReasons[nextAction] = nil
            end
        end
    end

    if type(LivingSurvivorData.applyActiveAction) == "function" then
        LivingSurvivorData.applyActiveAction(s, nextAction)
    else
        s.activeAction = nextAction
    end

    if type(opts) == "table" and type(opts.params) == "table"
        and LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[nextAction]
        and type(LivingWorldNPC.setNpcActivityParams) == "function" then
        LivingWorldNPC.setNpcActivityParams(survivorId, nextAction, opts.params)
    end

    if aliveChar then
        local md = type(aliveChar.getModData) == "function" and aliveChar:getModData() or nil
        if nextAction == "follow" or nextAction == "follow_fear" then
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
        else
            if nextAction ~= prevAction and type(LivingWorldNPC.stopMove) == "function" then
                LivingWorldNPC.stopMove(aliveChar)
            end
            if md then
                md.isCrouching = false
                md.anchorX = aliveChar:getX()
                md.anchorY = aliveChar:getY()
                md.anchorZ = aliveChar:getZ()
            end
        end
        if (nextAction == "smoke" or nextAction == "read_book") and st
            and type(LivingWorldNPC._internal.applyManualRestAction) == "function" then
            LivingWorldNPC._internal.applyManualRestAction(aliveChar, st, nextAction)
        end
    elseif st and (nextAction == "smoke" or nextAction == "read_book") then
        st.manualRestAction = nextAction
    end

    LivingSurvivorData.syncToSave(s)
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end

function LivingWorldNPC.clearOtherNpcActions(survivorId, keepKind, keepActivityId)
    if not survivorId then return false end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local st = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    local aliveChar = (char and not char:isDead()) and char or nil

    if keepKind == "activity" and not (LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[keepActivityId]) then
        return false
    end

    -- Nota: combatEnabled e uma das 5 variaveis independentes; nunca e desativada aqui.
    if keepKind ~= "aggressive_zombies" and keepKind ~= "combat" then
        if s then
            s.aggressiveZombies = false
        end
        if st and st.mode == "combat" then
            if aliveChar and type(LivingWorldNPC.finishZombieCombat) == "function" then
                LivingWorldNPC.finishZombieCombat(aliveChar, st)
            else
                st.mode = "normal"
            end
        end
    end

    if keepKind ~= "hostile_player" then
        if s then s.forceHostile = false end
        if st and st.mode == "hostile" then st.mode = "normal" end
    end

    if keepKind ~= "follow" and keepKind ~= "follow_fear" then
        if s then
            s.order = "Aguardando"
            s.fearZombies = false
        end
        if st and (st.mode == "fleeing" or st.mode == "evading") then
            st.mode = "normal"
            st.fleeTargetX = nil
            st.fleeTargetY = nil
            st.fleeTargetZ = nil
            st.fleeRepathCooldown = 0
        end
        if aliveChar and type(LivingWorldNPC.exitNpcFromVehicle) == "function"
            and ((st and st.inVehicle) or (aliveChar.getVehicle and aliveChar:getVehicle())) then
            local p = (type(getPlayer) == "function" and getPlayer()) or nil
            LivingWorldNPC.exitNpcFromVehicle(aliveChar, survivorId, p, 1)
        end
    end

    if keepKind ~= "rest" then
        if s then s.resting = false end
        if st then st.restTriggeredByPlayer = false end
        if keepKind ~= "smoke" and keepKind ~= "read_book" then
            if type(LivingWorldNPC.clearNpcRestState) == "function" then
                LivingWorldNPC.clearNpcRestState(st, aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.applyNpcStandUp) == "function" then
                LivingWorldNPC._internal.applyNpcStandUp(aliveChar)
            end
        elseif st and (st.restPhase == "sitting" or st.restPhase == "walking" or st.restTargetX ~= nil) then
            if type(LivingWorldNPC.clearNpcRestState) == "function" then
                LivingWorldNPC.clearNpcRestState(st, aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.applyNpcStandUp) == "function" then
                LivingWorldNPC._internal.applyNpcStandUp(aliveChar)
            end
        end
    end

    if keepKind ~= "smoke" then
        if s then s.smokingActive = false end
        if st and (st.manualRestAction == "smoke" or st.restActionName == "smoke") then
            if type(LivingWorldNPC._internal.endRestActionItem) == "function" then
                LivingWorldNPC._internal.endRestActionItem(aliveChar, st)
            end
            st.manualRestAction = nil
            st.restActionName = nil
            st.restActionUntilMs = nil
            if aliveChar and LivingWorldNPC.ActorLib and type(LivingWorldNPC.ActorLib.clearPoseLock) == "function" then
                LivingWorldNPC.ActorLib.clearPoseLock(aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.stopNpcRestVisual) == "function" then
                LivingWorldNPC._internal.stopNpcRestVisual(aliveChar)
            end
        end
    end

    if keepKind ~= "read_book" then
        if s then s.readingActive = false end
        if st and (st.manualRestAction == "read_book" or st.restActionName == "read_book") then
            if type(LivingWorldNPC._internal.endRestActionItem) == "function" then
                LivingWorldNPC._internal.endRestActionItem(aliveChar, st)
            end
            st.manualRestAction = nil
            st.restActionName = nil
            st.restActionUntilMs = nil
            if aliveChar and LivingWorldNPC.ActorLib and type(LivingWorldNPC.ActorLib.clearPoseLock) == "function" then
                LivingWorldNPC.ActorLib.clearPoseLock(aliveChar)
            end
            if aliveChar and type(LivingWorldNPC._internal.stopNpcRestVisual) == "function" then
                LivingWorldNPC._internal.stopNpcRestVisual(aliveChar)
            end
        end
    end

    if keepKind ~= "activity" or keepActivityId ~= nil then
        if s and type(s.npcActivities) == "table" then
            for actId, rec in pairs(s.npcActivities) do
                if type(rec) == "table" and (keepKind ~= "activity" or actId ~= keepActivityId) then
                    rec.enabled = false
                end
            end
        end
        if st and st.npcActivityId and (keepKind ~= "activity" or st.npcActivityId ~= keepActivityId) then
            if type(LivingWorldNPC.stopNpcActivity) == "function" then
                LivingWorldNPC.stopNpcActivity(survivorId, st)
            end
        end
        if keepKind ~= "activity" and st and st.mode == "activity" then
            st.mode = "normal"
        end
    end

    if s then
        if keepKind == "activity" and type(keepActivityId) == "string"
            and LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[keepActivityId] then
            s.activeAction = keepActivityId
            s.npcActivities = s.npcActivities or {}
            s.npcActivities[keepActivityId] = s.npcActivities[keepActivityId] or { enabled = true, params = {} }
            s.npcActivities[keepActivityId].enabled = true
        elseif keepKind == "rest" or keepKind == "smoke" or keepKind == "read_book"
            or keepKind == "follow" or keepKind == "follow_fear"
            or keepKind == "hostile_player" or keepKind == "aggressive_zombies" or keepKind == "none" then
            s.activeAction = keepKind
        elseif keepKind ~= "combat" then
            s.activeAction = "none"
        end
        LivingSurvivorData.syncToSave(s)
    end
    return true
end

function LivingWorldNPC.hasSelectedNpcAction(survivorId)
    return LivingWorldNPC.getNpcActiveAction(survivorId) ~= "none"
end

function LivingWorldNPC.getNpcCurrentFocusInfo(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local st = survivorId and LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    local activeAction = LivingWorldNPC.getNpcActiveAction(survivorId)

    if st then
        if st.mode == "migrating" then
            return { kind = "migrating", label = "Indo embora", detail = nil, fullText = "Indo embora", active = true }
        elseif st.mode == "hostile" then
            return { kind = "hostile_player", label = "Agressivo (player)", detail = "atacando jogador", fullText = "Agressivo (player) - atacando jogador", active = true }
        elseif st.mode == "combat" then
            local cLabel = (activeAction == "aggressive_zombies") and "Agressivo (zumbis)" or "Combate"
            return { kind = "combat", label = cLabel, detail = "em luta", fullText = cLabel .. " (em luta)", active = true }
        elseif st.mode == "fleeing" then
            return { kind = "fleeing", label = "Fugindo", detail = "de zumbis", fullText = "Fugindo de zumbis", active = true }
        elseif st.mode == "evading" then
            return { kind = "evading", label = "Esquivando", detail = "de zumbis", fullText = "Esquivando de zumbis", active = true }
        elseif st.mode == "eating" then
            return { kind = "eating", label = "Comendo para curar", detail = nil, fullText = "Comendo para curar", active = true }
        end
    end

    if activeAction == "hostile_player" then
        return { kind = "hostile_player", label = "Agressivo (player)", detail = nil, fullText = "Agressivo (player)", active = true }
    elseif activeAction == "aggressive_zombies" then
        return { kind = "aggressive_zombies", label = "Agressivo (zumbis)", detail = nil, fullText = "Agressivo (zumbis)", active = true }
    elseif activeAction == "follow" then
        return { kind = "follow", label = "Seguir player", detail = nil, fullText = "Seguir player", active = true }
    elseif activeAction == "follow_fear" then
        return { kind = "follow_fear", label = "Seguir player (medo de zumbis)", detail = nil, fullText = "Seguir player (medo de zumbis)", active = true }
    elseif activeAction == "smoke" then
        return { kind = "smoke", label = "Fumar", detail = nil, fullText = "Fumar", active = true }
    elseif activeAction == "read_book" then
        return { kind = "read_book", label = "Ler livro", detail = nil, fullText = "Ler livro", active = true }
    elseif activeAction == "rest" then
        local detail = nil
        if st and st.restPhase == "sitting" then
            detail = tostring(st.restFurnitureName or "sentado")
        elseif st and st.restPhase == "walking" then
            detail = "indo sentar"
        end
        local full = detail and ("Descansar (" .. detail .. ")") or "Descansar"
        return { kind = "rest", label = "Descansar", detail = detail, fullText = full, active = true }
    elseif s and LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[activeAction] then
        local base = activeAction
        if type(LivingWorldNPC.getNpcActivityDefinitions) == "function" then
            for _, def in ipairs(LivingWorldNPC.getNpcActivityDefinitions()) do
                if def.id == activeAction then
                    base = tostring(def.label or def.id)
                    break
                end
            end
        end
        if activeAction == "exercise" and type(LivingWorldNPC.getNpcActivityConfig) == "function" then
            local cfg = LivingWorldNPC.getNpcActivityConfig(survivorId, "exercise")
            local exKey = string.lower(tostring(cfg and cfg.params and cfg.params.exerciseType or "squats"))
            local exLbl = EXERCISE_LABELS[exKey]
            if exLbl then
                base = base .. " (" .. exLbl .. ")"
            end
        end
        local detail = nil
        if st and st.npcActivityId == activeAction then
            if st.npcActivityPhase == "approach" then
                detail = "indo at" .. C_e_acute .. " o local"
            elseif st.npcActivityPhase == "face" then
                detail = "posicionando-se"
            else
                detail = "em andamento"
            end
        elseif st and type(st.npcActivityReasons) == "table" and st.npcActivityReasons[activeAction] then
            detail = tostring(st.npcActivityReasons[activeAction])
        end
        local full = detail and (base .. " - " .. detail) or base
        return { kind = "activity", activityId = activeAction, label = base, detail = detail, fullText = full, active = true }
    end

    return { kind = "none", label = "Nada", detail = nil, fullText = "Nada", active = false }
end


-- =========================================================================
-- LOCALIZACAO DO NPC MAIS PROXIMO (PARA MICROFONE) & FALA OVERHEAD
-- =========================================================================

function LivingWorldNPC.getFormattedGameTime()
    local out = nil
    pcall(function()
        local gt = type(getGameTime) == "function" and getGameTime() or nil
        if not gt then return end
        local h = type(gt.getHour) == "function" and tonumber(gt:getHour()) or nil
        local m = type(gt.getMinutes) == "function" and tonumber(gt:getMinutes()) or nil
        if h ~= nil and m ~= nil then
            out = string.format("%02d:%02d", math.max(0, math.min(23, math.floor(h))), math.max(0, math.min(59, math.floor(m))))
        end
    end)
    return out
end

function LivingWorldNPC.getNpcWatchStates()
    local states = {}
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            states[npc.id] = (type(LivingWorldNPC.hasNpcWristWatch) == "function" and LivingWorldNPC.hasNpcWristWatch(ch) == true)
        end
    end
    return states
end

function LivingWorldNPC.getNpcInventoryMapForPrompt()
    local inventories = {}
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() and type(LivingWorldNPC.getNpcInventoryForPrompt) == "function" then
            inventories[npc.id] = LivingWorldNPC.getNpcInventoryForPrompt(ch)
        end
    end
    return inventories
end

function LivingWorldNPC.getNearestSpawnedNpc(player, maxRange, preferredNpcId)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return nil end
    local limit = tonumber(maxRange) or 20.0
    local pX, pY, pZ = p:getX(), p:getY(), tonumber(p:getZ()) or 0

    if preferredNpcId then
        local prefChar = LivingWorldNPC.findExistingCompanion(preferredNpcId)
        if prefChar and not prefChar:isDead() then
            local d = math.sqrt((pX - prefChar:getX())^2 + (pY - prefChar:getY())^2)
            local dz = math.abs(pZ - (tonumber(prefChar:getZ()) or 0))
            if d <= limit and dz <= 1.5 then
                local s = LivingSurvivorData.getOrCreateSurvivor(preferredNpcId)
                return {
                    id = preferredNpcId,
                    fullname = (s and s.fullname) or "Sobrevivente",
                    nickname = (s and s.nickname) or "",
                    distance = d,
                    x = prefChar:getX(),
                    y = prefChar:getY(),
                    z = prefChar:getZ(),
                    hasWristWatch = (type(LivingWorldNPC.hasNpcWristWatch) == "function" and LivingWorldNPC.hasNpcWristWatch(prefChar) == true),
                    inventory = (type(LivingWorldNPC.getNpcInventoryForPrompt) == "function" and LivingWorldNPC.getNpcInventoryForPrompt(prefChar)) or {},
                    char = prefChar
                }
            end
        end
    end

    local best = nil
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            local dz = math.abs(pZ - (tonumber(ch:getZ()) or 0))
            if dz <= 1.5 then
                local d = math.sqrt((pX - ch:getX())^2 + (pY - ch:getY())^2)
                if d <= limit and (not best or d < best.distance) then
                    local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
                    best = {
                        id = npc.id,
                        fullname = npc.fullname,
                        nickname = (s and s.nickname) or npc.nickname or "",
                        distance = d,
                        x = ch:getX(),
                        y = ch:getY(),
                        z = ch:getZ(),
                        hasWristWatch = (type(LivingWorldNPC.hasNpcWristWatch) == "function" and LivingWorldNPC.hasNpcWristWatch(ch) == true),
                        inventory = (type(LivingWorldNPC.getNpcInventoryForPrompt) == "function" and LivingWorldNPC.getNpcInventoryForPrompt(ch)) or {},
                        char = ch
                    }
                end
            end
        end
    end
    return best
end

function LivingWorldNPC.getNearbyNpcIds(player, maxRange)
    local ids = {}
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return ids end
    local limit = tonumber(maxRange) or 25.0
    local pX, pY, pZ = p:getX(), p:getY(), tonumber(p:getZ()) or 0

    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            local dz = math.abs(pZ - (tonumber(ch:getZ()) or 0))
            if dz <= 1.5 then
                local d = math.sqrt((pX - ch:getX())^2 + (pY - ch:getY())^2)
                if d <= limit then
                    table.insert(ids, npc.id)
                end
            end
        end
    end
    return ids
end

LivingWorldNPC._overheadBubbles = LivingWorldNPC._overheadBubbles or {}

local function wrapBubbleText(text, maxChars)
    local lines = {}
    local cur = ""
    for word in string.gmatch(tostring(text or ""), "%S+") do
        if cur == "" then
            cur = word
        elseif (#cur + 1 + #word) <= maxChars then
            cur = cur .. " " .. word
        else
            table.insert(lines, cur)
            cur = word
        end
    end
    if cur ~= "" then table.insert(lines, cur) end
    if #lines == 0 then table.insert(lines, "") end
    return lines
end

function LivingWorldNPC.sayNpcOverhead(survivorId, text, faceTarget)
    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    if not char or char:isDead() then return end

    if faceTarget and type(char.faceThisObject) == "function" then
        pcall(char.faceThisObject, char, faceTarget)
    end

    local clean = string.gsub(tostring(text or ""), "\n", " ")
    if type(LivingFixText) == "function" then
        clean = LivingFixText(clean)
    end
    if string.len(clean) > 160 then
        clean = string.sub(clean, 1, 157) .. "..."
    end

    -- Renderiza como mensagem de radio nativa do Project Zomboid (UIFont.Dialogue + addLineChatElement)
    local rendered = false
    pcall(function()
        if type(char.addLineChatElement) == "function" then
            char:addLineChatElement(clean, 0.58, 0.90, 0.62, UIFont.Dialogue, 20.0, "radio", true, true, true, true, true, true)
            rendered = true
        end
    end)
    if not rendered then
        pcall(function()
            if type(char.Say) == "function" then
                char:Say(clean)
            end
        end)
    end
end

local function drawOverheadBubbles()
    -- Mantido como no-op: falas agora usam renderizacao nativa estilo radio (addLineChatElement)
end

if not LivingWorldNPC._installedOverheadDraw and Events and Events.OnPostUIDraw and type(Events.OnPostUIDraw.Add) == "function" then
    LivingWorldNPC._installedOverheadDraw = true
    Events.OnPostUIDraw.Add(drawOverheadBubbles)
end

-- =========================================================================
-- LOOP ONTICK
-- =========================================================================

local function pickRandomPointInRadius(originX, originY, originZ, radius)
    local r = math.max(5, tonumber(radius) or LivingWorldNPC.DEFAULT_WANDER_RADIUS)
    local minR = math.min(8, r)
    local angle = (ZombRand and (ZombRand(360) * math.pi / 180.0)) or (math.random() * math.pi * 2)
    local dist = minR + ((ZombRand and (ZombRand(1000) / 1000.0)) or math.random()) * (r - minR)
    return originX + math.cos(angle) * dist, originY + math.sin(angle) * dist, math.floor((originZ or 0) + 0.5)
end

local function updateStuckProgress(st, cX, cY)
    local moved = 999
    if st.lastCheckX and st.lastCheckY then
        moved = math.sqrt((cX - st.lastCheckX)^2 + (cY - st.lastCheckY)^2)
    end
    st.lastCheckX = cX
    st.lastCheckY = cY
    if moved < 0.08 then
        st.stuckTicks = (st.stuckTicks or 0) + 1
    else
        st.stuckTicks = 0
    end
    return st.stuckTicks
end

function LivingWorldNPC.updateIsometricVisibility(char, player)
    if not char or char:isDead() then return end
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return end

    local pNum = 0
    if type(p.getPlayerNum) == "function" then
        local ok, n = pcall(p.getPlayerNum, p)
        if ok and tonumber(n) then pNum = tonumber(n) end
    end

    -- No modo 3D do Viewpoint a oclusao real de paredes ja esconde o NPC.
    local inViewpoint3D = false
    pcall(function()
        if Viewpoint and Viewpoint.Loot and type(Viewpoint.Loot.viewOn) == "function" then
            inViewpoint3D = (Viewpoint.Loot.viewOn() == true)
        end
    end)

    local visible = true
    if not inViewpoint3D then
        visible = false
        pcall(function()
            local sq = (type(char.getCurrentSquare) == "function" and char:getCurrentSquare())
                or (type(char.getSquare) == "function" and char:getSquare())
            if sq and type(sq.isCanSee) == "function" and sq:isCanSee(pNum) == true then
                visible = true
            end
        end)
    end

    local alpha = visible and 1.0 or 0.0
    pcall(function()
        if type(char.setAlphaAndTarget) == "function" then
            char:setAlphaAndTarget(pNum, alpha)
        else
            if type(char.setTargetAlpha) == "function" then char:setTargetAlpha(pNum, alpha) end
            if type(char.setAlpha) == "function" then char:setAlpha(pNum, alpha) end
        end
    end)
end

function LivingWorldNPC.onTick()
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not p or p:isDead() then return end
    if type(LivingWorldNPC.recordPlayerFollowTrail) == "function" then
        LivingWorldNPC.recordPlayerFollowTrail(p)
    end

    LivingWorldNPC.tickCounter = LivingWorldNPC.tickCounter + 1
    if LivingWorldNPC.tickCounter < LivingWorldNPC.followCheckInterval then
        return
    end
    LivingWorldNPC.tickCounter = 0

    if type(LivingWorldNPC.restoreSpawnedNpcsAfterLoad) == "function" then
        LivingWorldNPC.restoreSpawnedNpcsAfterLoad(p)
    end

    LivingWorldNPC._rosterPollCounter = (LivingWorldNPC._rosterPollCounter or 0) + 1
    if LivingWorldNPC._rosterPollCounter >= 20 then
        LivingWorldNPC._rosterPollCounter = 0
        if type(LivingWorldNPC.syncRosterStatusesLive) == "function" then
            LivingWorldNPC.syncRosterStatusesLive()
        end
    end

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local nowTrackMs = getNowMs()
    local playerMeasuredSpeed = 0
    if LivingWorldNPC._lastPlayerTrackPos and LivingWorldNPC._lastPlayerTrackMs then
        local dtMs = math.max(16, nowTrackMs - LivingWorldNPC._lastPlayerTrackMs)
        local pdx = pX - LivingWorldNPC._lastPlayerTrackPos.x
        local pdy = pY - LivingWorldNPC._lastPlayerTrackPos.y
        playerMeasuredSpeed = (math.sqrt(pdx * pdx + pdy * pdy) * 1000) / dtMs
    end
    LivingWorldNPC._lastPlayerTrackPos = { x = pX, y = pY, z = pZ }
    LivingWorldNPC._lastPlayerTrackMs = nowTrackMs
    local playerRunningNow = (type(p.isRunning) == "function" and p:isRunning() == true)
        or (playerMeasuredSpeed >= 3.4)
    local playerSprintingNow = (type(p.isSprinting) == "function" and p:isSprinting() == true)
        or (playerMeasuredSpeed >= 6.5)
    playerRunningNow = playerRunningNow or playerSprintingNow
    for idx, npc in ipairs(LivingRoster.getNpcs(false)) do
        local char = LivingWorldNPC.findExistingCompanion(npc.id)
        if char and not char:isDead() then
            if type(LivingWorldNPC.updateNpcGrapple) == "function" then
                LivingWorldNPC.updateNpcGrapple(char)
            end
            local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            local st = LivingWorldNPC.getAiState(npc.id)
            if type(LivingWorldNPC.updateNpcMetabolism) == "function" then
                pcall(LivingWorldNPC.updateNpcMetabolism, char, npc.id)
                st.nutritionUiRefreshTick = (st.nutritionUiRefreshTick or 0) + 1
                if st.nutritionUiRefreshTick >= 10 then
                    st.nutritionUiRefreshTick = 0
                    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(npc.id)
                    end
                end
            end
            local order = (s and s.order) or "Aguardando"
            local cX, cY, cZ = char:getX(), char:getY(), char:getZ()
            local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
            local dZ = math.abs((pZ or 0) - (cZ or 0))
            local followDist = 2.2 + ((idx - 1) * 0.4)
            local md = type(char.getModData) == "function" and char:getModData() or nil
            local immortal = LivingWorldNPC.isNpcImmortal(npc.id)
            local immune = (type(LivingWorldNPC.isNpcImmune) == "function") and LivingWorldNPC.isNpcImmune(npc.id) or false

            -- Estilo Project Crossed: se esta caida/levantando, nao interfere no estado para o PZ
            -- permitir pisao (Espaco/Alt) e executar o levantar nativo sem travar no chao.
            local busyFallingOrGettingUp = md and md.livingNpcGrappleUntilMs ~= nil
            pcall(function()
                busyFallingOrGettingUp = busyFallingOrGettingUp or char:isOnFloor()
                    or char:isKnockedDown()
                    or (type(char.isGettingUp) == "function" and char:isGettingUp())
                    or (type(char.isStaggerBack) == "function" and char:isStaggerBack())
            end)
            if (not busyFallingOrGettingUp) and type(LivingWorldNPC.stepNpcVehicleFollow) == "function" and LivingWorldNPC.stepNpcVehicleFollow(char, npc.id, p, order, idx) then
                -- NPC embarcado no carro acompanhando o jogador
                if type(LivingWorldNPC.updateNpcPanicState) == "function" then
                    LivingWorldNPC.updateNpcPanicState(char, npc.id, st, false, false)
                end
                if s then
                    s.worldPos = { x = char:getX(), y = char:getY(), z = math.floor((char:getZ() or 0) + 0.5), active = true }
                end
            elseif not busyFallingOrGettingUp then

            if not immune then
                local attractR = 18.0
                if type(LivingWorldNPC.getNpcMovementModifiers) == "function" then
                    local mods = LivingWorldNPC.getNpcMovementModifiers(npc.id)
                    if mods then
                        local crouched = (md and md.isCrouching == true)
                        attractR = crouched and mods.crouchAttractRadius or mods.standAttractRadius
                    end
                end
                LivingWorldNPC.attractNearbyZombiesToNpc(char, attractR)
            end
            local restLock = LivingWorldNPC.ActorLib and LivingWorldNPC.ActorLib.getPoseLock and LivingWorldNPC.ActorLib.getPoseLock(char) or nil
            local inRestActionNow = (st.restActionName ~= nil) or (restLock and restLock.mode == "rest_action")
            local inEatRightNow = md and type(md.livingEatAction) == "table" and getNowMs() < (md.livingEatAction.finishMs or 0)
            local inActivityRightNow = (st.npcActivityId ~= nil) or (md and type(md.livingActivityBumpType) == "string" and md.livingActivityBumpType ~= "")
            if (not inEatRightNow) and (not inRestActionNow) and (not inActivityRightNow) then
                LivingWorldNPC.equipBestWeaponFromInventory(char, npc.id, 0, false)
            end
            if type(LivingWorldNPC.updateNpcPanicState) == "function" then
                LivingWorldNPC.updateNpcPanicState(
                    char,
                    npc.id,
                    st,
                    st.restActionName == "smoke",
                    st.restPhase == "sitting"
                )
            end
            LivingWorldNPC.updateZombieTargetSwitching(char, p, npc.id)

            local hasLos = LivingWorldNPC.hasLineOfSight(p, char)
            -- Subindo/descendo escadas: se o NPC esta seguindo e o jogador esta no andar adjacente e proximo,
            -- nao trata diferenca de andar como "perdeu visao" para nao abandonar a escada e sair vagando.
            local nearOnStairs = (order == "Seguindo" and dZ >= 0.7 and dZ <= 1.5 and dist <= 20.0)
            local nowMsLos = getNowMs()
            if hasLos or nearOnStairs then
                st.lastSeenPlayerX = pX
                st.lastSeenPlayerY = pY
                st.lastSeenPlayerZ = pZ
                st.lastSeenPlayerMs = nowMsLos
                if st.mode == "returning" or st.mode == "wandering" then
                    st.mode = "normal"
                    st.lostOriginX = nil
                    st.lostOriginY = nil
                    st.lostOriginZ = nil
                    st.wanderTargetX = nil
                    st.wanderTargetY = nil
                    st.wanderTargetZ = nil
                    st.stuckTicks = 0
                end
            elseif not st.lastSeenPlayerMs then
                st.lastSeenPlayerMs = nowMsLos
            end
            local lostPlayer = (not hasLos) and (not nearOnStairs) and ((nowMsLos - (st.lastSeenPlayerMs or nowMsLos)) >= (LivingWorldNPC.LOS_GRACE_MS or 5000))

            local chaseSafeR = LivingWorldNPC.getNpcChaseSafeRadius(npc.id)
            local idleSafeR = LivingWorldNPC.getNpcIdleSafeRadius(npc.id)
            local threat = LivingWorldNPC.findZombieThreatState(char, chaseSafeR, idleSafeR)
            local isRunningNow = false

            if st.fleeRepathCooldown and st.fleeRepathCooldown > 0 then
                st.fleeRepathCooldown = st.fleeRepathCooldown - 1
            end
            if st.attackCooldown and st.attackCooldown > 0 then
                st.attackCooldown = st.attackCooldown - 1
            end
            if st.hostileAttackCooldown and st.hostileAttackCooldown > 0 then
                st.hostileAttackCooldown = st.hostileAttackCooldown - 1
            end

            -- Inicia a animacao de ataque do zumbi e aplica o dano apenas quando o golpe conectar (ALifeBiteLanded)
            if (st.attackCooldown or 0) <= 0
                and type(LivingWorldNPC.canZombieAttackNpcNow) == "function" then
                local canAttack, attacker, attackerCount = LivingWorldNPC.canZombieAttackNpcNow(char, npc.id, st)
                if canAttack then
                    local started = false
                    if type(LivingWorldNPC.startZombieAttackOnNpc) == "function" then
                        started = LivingWorldNPC.startZombieAttackOnNpc(char, npc.id, attacker, attackerCount) == true
                        if started then
                            st.attackCooldown = 10 -- retentativa curta; cooldown completo (36) aplicado quando o golpe conectar
                        end
                    else
                        started = LivingWorldNPC.simulateZombieAttackOnNpc(char, npc.id, attacker, attackerCount) ~= false
                        if started then
                            st.attackCooldown = 40
                        end
                    end
                end
            end

            if not (md and md.livingNpcGrappleUntilMs) then
            -- Progressao suave da infeccao Knox (se infectado)
            local healthRec = ensureHealthRecord(s)
            if healthRec and healthRec.knoxInfected and healthRec.infectionProgress < 100 and (not immune) then
                st.infectionTick = (st.infectionTick or 0) + 1
                if st.infectionTick >= 200 then -- ~10s reais para demo/visibilidade
                    st.infectionTick = 0
                    healthRec.infectionProgress = math.min(100, healthRec.infectionProgress + 2)
                    if (not immortal) and (not immune) then
                        healthRec.hp = math.max(0, healthRec.hp - 2)
                    end
                    LivingSurvivorData.syncToSave(s)
                    if (not immortal) and (not immune) and healthRec.hp <= 0 then
                        LivingWorldNPC.killNpc(npc.id, char)
                    elseif LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(npc.id)
                    end
                end
            end

            local activeAction = LivingWorldNPC.getNpcActiveAction(npc.id)
            local combatEnabled = (type(LivingWorldNPC.isNpcCombatEnabled) == "function") and LivingWorldNPC.isNpcCombatEnabled(npc.id)
            if activeAction == "aggressive_zombies" and not combatEnabled then
                LivingWorldNPC.setNpcAction(npc.id, "none", { silent = true })
                activeAction = "none"
                s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            end

            local proxLimit = math.max(5.5, idleSafeR)
            local zombieApproaching = (threat.threatened == true)
                or ((threat.visibleCount or 0) > 0 and (threat.nearestDist or 999) <= proxLimit)
            local isStationaryTaskAction = (
                activeAction == "rest"
                or activeAction == "smoke"
                or activeAction == "read_book"
                or (LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[activeAction] == true)
            )
            if zombieApproaching and activeAction ~= "hostile_player" and activeAction ~= "aggressive_zombies" then
                local wasEatingNow = (md and type(md.livingEatAction) == "table")
                if wasEatingNow and type(LivingWorldNPC.abortNpcEatToCure) == "function" then
                    LivingWorldNPC.abortNpcEatToCure(char, npc.id)
                end
                if isStationaryTaskAction then
                    LivingWorldNPC.setNpcAction(npc.id, "none", { silent = true })
                    activeAction = "none"
                    s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
                    cX, cY, cZ = char:getX(), char:getY(), char:getZ()
                    dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
                    if md then
                        md.anchorX = cX
                        md.anchorY = cY
                        md.anchorZ = cZ
                    end
                    LivingWorldNPC.sayNpcOverhead(npc.id, "Zumbi proximo! Acao interrompida.")
                    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(npc.id)
                    end
                elseif wasEatingNow then
                    LivingWorldNPC.sayNpcOverhead(npc.id, "Zumbi proximo! Acao interrompida.")
                    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(npc.id)
                    end
                end
            end

            order = (activeAction == "follow" or activeAction == "follow_fear") and "Seguindo" or "Aguardando"

            -- Histerese: inicia fuga ao entrar no raio seguro; so para quando sair de raioSeguro + 3m
            -- Combate contra zumbis inicia se switch ligado E (jogador entrou em combate, vantagem numerica, defesa direta ou modo agressivo)
            local fearZombies = (activeAction == "follow_fear")
            local shouldFlee = fearZombies and (threat.threatened or (st.mode == "fleeing" and not threat.shouldStopFlee))
            local aggressiveZombies = (activeAction == "aggressive_zombies") and combatEnabled
            local playerInCombat = (type(LivingWorldNPC.isPlayerInCombat) == "function") and LivingWorldNPC.isPlayerInCombat(p) or false
            local engageRadius = LivingWorldNPC.getEngageZombiesRadiusWhenOutnumbered(npc.id)
            local combatAdv = combatEnabled
                and (type(LivingWorldNPC.getCombatAdvantageState) == "function")
                and LivingWorldNPC.getCombatAdvantageState(char, p, engageRadius)
                or nil
            local hasAdvantage = (combatAdv and combatAdv.hasAdvantage == true) or false
            local outnumberedOrEven = combatAdv and combatAdv.outnumberedOrEven == true
            local overcrowdedNoPlayer = (not playerInCombat) and outnumberedOrEven
            local disengageForFollow = type(LivingWorldNPC.shouldDisengageZombieCombatForFollow) == "function"
                and LivingWorldNPC.shouldDisengageZombieCombatForFollow(activeAction, playerInCombat, outnumberedOrEven, dist)
                or false
            local continueExistingFight = (st.mode == "combat")
                and (not overcrowdedNoPlayer)
                and (not disengageForFollow)
                and (threat.chased or threat.nearestDist <= 5.5)

            local trustScore = (s and tonumber(s.trustScore)) or 0.5
            local forceHostile = (activeAction == "hostile_player")
            local isMigrating = (st.mode == "migrating" and st.migrationTargetX and st.migrationTargetY)
            local isHostileToPlayer = (not isMigrating) and (forceHostile or (trustScore < 0.20))
            if type(char.getModData) == "function" then
                local npcModData = char:getModData()
                if npcModData then npcModData.livingSurvivorHostile = (isHostileToPlayer == true) end
            end

            local wantsCombat = false
            if aggressiveZombies then
                wantsCombat = ((threat.visibleCount or 0) > 0) or (threat.threatened == true)
            elseif combatEnabled and (not isHostileToPlayer) and (not disengageForFollow)
                and (activeAction == "none" or activeAction == "follow" or activeAction == "follow_fear") then
                if activeAction == "follow_fear" then
                    wantsCombat = threat.threatened and (
                        (playerInCombat and hasAdvantage and threat.nearestDist <= 6.0)
                        or (threat.chased and threat.nearestDist <= 1.8)
                    )
                else
                    wantsCombat = threat.threatened and (
                        playerInCombat
                        or hasAdvantage
                        or continueExistingFight
                        or threat.chased
                        or (threat.nearestDist <= 3.5)
                        or (st.mode == "combat" and threat.nearestDist <= 10.0)
                    )
                end
            end

            local wasInCombat = st.mode == "combat"
            local wasFleeing = (st.mode == "fleeing" or st.mode == "evading")
            local inActiveCombat = false
            if not isMigrating and not isHostileToPlayer and wantsCombat then
                inActiveCombat = LivingWorldNPC.stepZombieCombat(char, npc.id, p, st, threat, order, followDist, dist)
            end
            if wasInCombat and not inActiveCombat then
                LivingWorldNPC.finishZombieCombat(char, st)
                if order ~= "Seguindo" and md then
                    md.anchorX = cX
                    md.anchorY = cY
                    md.anchorZ = cZ
                end
            end

            local manualRestActivityRequested = (activeAction == "smoke" or activeAction == "read_book")
            local configuredActivityRequested = (LivingSurvivorData.ACTIVITY_ACTION_IDS and LivingSurvivorData.ACTIVITY_ACTION_IDS[activeAction] == true)
                and (type(LivingWorldNPC.hasEnabledNpcActivity) == "function" and LivingWorldNPC.hasEnabledNpcActivity(npc.id) == true)
                or false
            local manualActivityRequested = manualRestActivityRequested or configuredActivityRequested
            local isManualRestActive = (activeAction == "rest")
            local hasNonCombatAction = manualRestActivityRequested or configuredActivityRequested or isManualRestActive
            local isBusyForEating = isMigrating
                or isHostileToPlayer
                or inActiveCombat
                or zombieApproaching
                or manualRestActivityRequested
                or (st.npcActivityId ~= nil)
                or shouldFlee
                or (order == "Seguindo" and dist > 10.0)
                or (type(LivingWorldNPC.isTraversingFenceOrWindow) == "function" and LivingWorldNPC.isTraversingFenceOrWindow(char))

            local isEatingToCure = false
            if type(LivingWorldNPC.stepNpcEatToCure) == "function" then
                isEatingToCure = LivingWorldNPC.stepNpcEatToCure(char, npc.id, st, isBusyForEating)
                if isEatingToCure then
                    clearNpcRestState(st, char)
                end
            end

            local manualActivityBlocked = isMigrating
                or isHostileToPlayer
                or inActiveCombat
                or isEatingToCure
                or shouldFlee
                or zombieApproaching
                or (order == "Seguindo" and dist > 10.0)
                or (type(LivingWorldNPC.isTraversingFenceOrWindow) == "function" and LivingWorldNPC.isTraversingFenceOrWindow(char))
            local isManualActivity = manualActivityRequested and not manualActivityBlocked
            local holdingActivitySpot = false
            if manualActivityBlocked then
                if st.npcActivityId and type(LivingWorldNPC.stopNpcActivity) == "function" then
                    LivingWorldNPC.stopNpcActivity(npc.id, st)
                end
                if manualRestActivityRequested and (st.manualRestAction or st.restActionName == "smoke" or st.restActionName == "read_book") then
                    clearNpcRestState(st, char)
                end
            elseif isManualActivity then
                if manualRestActivityRequested and type(LivingWorldNPC.stepNpcManualActivity) == "function" then
                    if st.npcActivityId and type(LivingWorldNPC.stopNpcActivity) == "function" then
                        LivingWorldNPC.stopNpcActivity(npc.id, st)
                    end
                    isManualActivity = LivingWorldNPC.stepNpcManualActivity(char, npc.id, s, st) == true
                elseif type(LivingWorldNPC.stepNpcActivities) == "function" then
                    isManualActivity = LivingWorldNPC.stepNpcActivities(char, npc.id, s, st) == true
                    if not isManualActivity and configuredActivityRequested
                        and type(LivingWorldNPC.isNpcActivityHoldingSpot) == "function"
                        and LivingWorldNPC.isNpcActivityHoldingSpot(npc.id, st) == true then
                        holdingActivitySpot = true
                    end
                else
                    isManualActivity = false
                end
            end

            local shouldCloseEvade = (activeAction == "follow")
                and (not inActiveCombat)
                and (not isHostileToPlayer)
                and (not isMigrating)
                and ((threat.visibleCount or 0) > 0)
                and ((threat.nearestDist or 999) <= 3.2 or (st.mode == "evading" and (threat.nearestDist or 999) <= 4.0))

            if isMigrating then
                local distMig = math.sqrt((st.migrationTargetX - cX)^2 + (st.migrationTargetY - cY)^2)
                if distMig <= 5.0 then
                    st.mode = "normal"
                    st.migrationTargetX = nil
                    st.migrationTargetY = nil
                    st.migrationTargetZ = nil
                    LivingWorldNPC.stopMove(char)
                    if md then
                        md.anchorX = cX
                        md.anchorY = cY
                        md.anchorZ = cZ
                    end
                    if s then
                        s.aiState = { mode = "normal" }
                        LivingSurvivorData.syncToSave(s)
                    end
                else
                    LivingWorldNPC.tryOpenDoorAhead(char, st.migrationTargetX, st.migrationTargetY)
                    LivingWorldNPC.issueMove(char, st.migrationTargetX, st.migrationTargetY, st.migrationTargetZ or cZ, false)
                end
                if md then md.isCrouching = false end
            elseif isHostileToPlayer then
                st.mode = "hostile"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                LivingWorldNPC.stepHostileAttackOnPlayer(char, p, npc.id, trustScore, st)
                if md then md.isCrouching = false end
                isRunningNow = true
            elseif inActiveCombat then
                st.mode = "combat"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                if md then md.isCrouching = false end
                isRunningNow = false
            elseif isManualActivity or holdingActivitySpot then
                st.mode = "activity"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                if holdingActivitySpot then
                    LivingWorldNPC.stopMove(char)
                end
                isRunningNow = false
            elseif isEatingToCure then
                st.mode = "eating"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                if md then md.isCrouching = false end
            elseif shouldFlee or shouldCloseEvade then
                st.mode = shouldFlee and "fleeing" or "evading"
                local distToFleeTarget = (st.fleeTargetX and st.fleeTargetY)
                    and math.sqrt((st.fleeTargetX - cX)^2 + (st.fleeTargetY - cY)^2)
                    or 0
                local stuck = updateStuckProgress(st, cX, cY)
                local needNewFleeTarget = (not st.fleeTargetX)
                    or (distToFleeTarget <= 2.0)
                    or (stuck >= 8)
                    or ((st.fleeRepathCooldown or 0) <= 0 and threat.nearestDist < math.max(3.0, (threat.safeRadius or 8) * 0.40))

                if needNewFleeTarget then
                    local dx, dy = tonumber(threat.repulseX) or 0, tonumber(threat.repulseY) or 0
                    if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then
                        local ang = (ZombRand and (ZombRand(360) * math.pi / 180.0)) or (math.random() * math.pi * 2)
                        dx, dy = math.cos(ang), math.sin(ang)
                    else
                        local dLen = math.sqrt(dx * dx + dy * dy)
                        if dLen > 0.001 then
                            dx, dy = dx / dLen, dy / dLen
                        end
                    end

                    local followBias = (order == "Seguindo" and p ~= nil)
                    local ux, uy = 0, 0
                    if followBias and dist > 0.5 then
                        ux = (pX - cX) / dist
                        uy = (pY - cY) / dist
                    else
                        followBias = false
                    end

                    local stride = shouldFlee
                        and math.max((tonumber(threat.safeRadius) or 8.0) + 6.0, 14.0)
                        or 7.5
                    local cell = type(getCell) == "function" and getCell() or nil
                    local fz = math.floor((cZ or 0) + 0.5)
                    local angles = (stuck >= 8)
                        and { 0.96, -0.96, 1.57, -1.57, 2.09, -2.09, 0.45, -0.45 }
                        or { 0, 0.52, -0.52, 1.05, -1.05, 1.57, -1.57, 1.78, -1.78 }
                    if stuck >= 8 then
                        st.stuckTicks = 0
                    end

                    local bestRx, bestRy = dx, dy
                    local bestScore = -999999
                    for _, rad in ipairs(angles) do
                        local cs, sn = math.cos(rad), math.sin(rad)
                        local rx, ry = dx * cs - dy * sn, dx * sn + dy * cs
                        local dotRepulse = rx * dx + ry * dy
                        if dotRepulse >= -0.22 then
                            local clearImmediate = 4
                            if cell then
                                clearImmediate = 0
                                local prevSq = cell:getGridSquare(math.floor(cX), math.floor(cY), fz)
                                for step = 1, 4 do
                                    local px = cX + rx * step
                                    local py = cY + ry * step
                                    local sq = cell:getGridSquare(math.floor(px), math.floor(py), fz)
                                    if sq and (type(LivingWorldNPC.isStandableSquare) ~= "function" or LivingWorldNPC.isStandableSquare(sq)) then
                                        local blocked = false
                                        if prevSq and prevSq ~= sq and type(prevSq.isBlockedTo) == "function" then
                                            local okB, b = pcall(prevSq.isBlockedTo, prevSq, sq)
                                            blocked = (okB and b == true)
                                        end
                                        if blocked then break end
                                        clearImmediate = step
                                        prevSq = sq
                                    else
                                        break
                                    end
                                end
                            end

                            local score = clearImmediate * 0.45 + dotRepulse * 1.0
                            if followBias then
                                local dotPlayer = rx * ux + ry * uy
                                score = score + dotPlayer * 1.35
                            end
                            if clearImmediate < 2 then
                                score = score - 3.0
                            end
                            if score > bestScore then
                                bestScore = score
                                bestRx, bestRy = rx, ry
                            end
                        end
                    end

                    st.fleeTargetX = cX + bestRx * stride
                    st.fleeTargetY = cY + bestRy * stride
                    st.fleeTargetZ = cZ
                    st.fleeRepathCooldown = shouldFlee and 24 or 12
                end

                if md and md.anchorX then
                    md.anchorX = cX
                    md.anchorY = cY
                    md.anchorZ = cZ
                end

                -- Regra: perseguido por 1 ou 2 zumbis -> anda (a menos que seguindo player em corrida/distante); 3+ -> corre
                local pRunCheck = (type(p.isRunning) == "function" and p:isRunning() == true)
                local pSprintCheck = (type(p.isSprinting) == "function" and p:isSprinting() == true)
                isRunningNow = (threat.chaserCount or 0) >= 3
                    or (order == "Seguindo" and (pRunCheck or pSprintCheck or dist > 6.0))
                LivingWorldNPC.tryOpenDoorAhead(char, st.fleeTargetX, st.fleeTargetY)
                LivingWorldNPC.issueMove(char, st.fleeTargetX, st.fleeTargetY, st.fleeTargetZ or cZ, isRunningNow, pSprintCheck and order == "Seguindo")
                if md then md.isCrouching = false end
            elseif activeAction ~= "none" and activeAction ~= "aggressive_zombies" and (order ~= "Seguindo") and (not hasNonCombatAction) and lostPlayer and st.lastSeenPlayerX and st.lastSeenPlayerY then
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                -- Fora do campo de visao (raycast bloqueado)
                if st.mode ~= "wandering" then
                    st.mode = "returning"
                    local distLast = math.sqrt((st.lastSeenPlayerX - cX)^2 + (st.lastSeenPlayerY - cY)^2)
                    local stuck = updateStuckProgress(st, cX, cY)
                    if distLast <= 2.5 or stuck >= 20 then
                        -- Chegou ao ultimo ponto visto e nao encontrou o jogador: inicia vaga infinita no raio configurado
                        st.mode = "wandering"
                        st.lostOriginX = cX
                        st.lostOriginY = cY
                        st.lostOriginZ = math.floor((cZ or 0) + 0.5)
                        local radius = LivingWorldNPC.getNpcWanderRadius(npc.id)
                        st.wanderTargetX, st.wanderTargetY, st.wanderTargetZ = pickRandomPointInRadius(st.lostOriginX, st.lostOriginY, st.lostOriginZ, radius)
                        st.stuckTicks = 0
                    else
                        LivingWorldNPC.tryOpenDoorAhead(char, st.lastSeenPlayerX, st.lastSeenPlayerY)
                        LivingWorldNPC.issueMove(char, st.lastSeenPlayerX, st.lastSeenPlayerY, st.lastSeenPlayerZ or cZ, false)
                    end
                else
                    local radius = LivingWorldNPC.getNpcWanderRadius(npc.id)
                    local distTarget = (st.wanderTargetX and st.wanderTargetY)
                        and math.sqrt((st.wanderTargetX - cX)^2 + (st.wanderTargetY - cY)^2)
                        or 0
                    local stuck = updateStuckProgress(st, cX, cY)
                    if (not st.wanderTargetX) or distTarget <= 2.5 or stuck >= 25 then
                        st.wanderTargetX, st.wanderTargetY, st.wanderTargetZ = pickRandomPointInRadius(
                            st.lostOriginX or cX,
                            st.lostOriginY or cY,
                            st.lostOriginZ or cZ,
                            radius
                        )
                        st.stuckTicks = 0
                    end
                    LivingWorldNPC.tryOpenDoorAhead(char, st.wanderTargetX, st.wanderTargetY)
                    LivingWorldNPC.issueMove(char, st.wanderTargetX, st.wanderTargetY, st.wanderTargetZ or cZ, false)
                end
                if md then md.isCrouching = false end
            else
                st.mode = "normal"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                st.stuckTicks = 0
                if wasFleeing and md and md.anchorX then
                    md.anchorX = cX
                    md.anchorY = cY
                    md.anchorZ = cZ
                end

                if order == "Seguindo" then
                    clearNpcRestState(st, char)
                    st.idleStartedMs = nil
                    st.idleAnchorX = nil
                    st.idleAnchorY = nil
                    st.idleAnchorZ = nil
                    if md then
                        md.isCrouching = (type(p.isSneaking) == "function" and p:isSneaking() == true)
                    end
                    local overloadedNow = (type(LivingWorldNPC.isNpcOverloaded) == "function")
                        and (LivingWorldNPC.isNpcOverloaded(char, npc.id) == true)
                        or false
                    isRunningNow = (not overloadedNow) and (playerRunningNow or playerSprintingNow or dist > 3.5)
                    LivingWorldNPC.stepFollowTowardPlayer(char, p, followDist, isRunningNow, idx, (not overloadedNow) and playerSprintingNow, not overloadedNow)
                else
                    -- Quando activeAction == "none" ("nada"), NPC permanece parado na ancora sem auto-descansar e sem vagar.
                    local wantsRest = (activeAction == "rest")
                    if wantsRest then
                        isRunningNow = LivingWorldNPC.updateNpcRestBehavior(char, npc, s, st, p, order, cX, cY, cZ, LivingWorldNPC.getNpcRestRadius(npc.id))
                    else
                        clearNpcRestState(st, char)
                        LivingWorldNPC.stopMove(char)
                        if md then
                            md.isCrouching = false
                            if not md.anchorX or not md.anchorY then
                                md.anchorX = cX
                                md.anchorY = cY
                                md.anchorZ = cZ
                            else
                                local drift = math.sqrt((cX - md.anchorX)^2 + (cY - md.anchorY)^2)
                                if drift > 0.75 or (md.anchorZ and math.floor(cZ or 0) ~= math.floor(md.anchorZ)) then
                                    LivingWorldNPC.moveCharacterInstant(char, md.anchorX, md.anchorY, md.anchorZ or cZ)
                                end
                            end
                        end
                        if dist <= 6.0 and dZ == 0 and type(char.faceThisObject) == "function" then
                            pcall(char.faceThisObject, char, p)
                        end
                    end
                end
            end

            local legState = LivingWorldNPC.getNpcLegInjuryState(npc.id)
            local tempInfo = LivingWorldNPC.getNpcTemperatureInfo(npc.id, char)
            if tempInfo.hpDrain and (not immortal) and (not immune) then
                st.tempHpTick = (st.tempHpTick or 0) + 1
                if st.tempHpTick >= 150 then
                    st.tempHpTick = 0
                    local hr = ensureHealthRecord(s)
                    if hr then
                        hr.hp = math.max(0, hr.hp - 1)
                        LivingSurvivorData.syncToSave(s)
                        if hr.hp <= 0 then
                            LivingWorldNPC.killNpc(npc.id, char)
                        elseif LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                            LivingNpcDetailsUI.refreshIfOpen(npc.id)
                        end
                    end
                end
            end

            -- Visual de machucado / mancar (inspirado no Crossed_BodyDamage.lua)
            pcall(function()
                local hr = ensureHealthRecord(s)
                local injured = legState.limping or (hr and hr.hp <= 60)
                if type(char.setVariable) == "function" then
                    char:setVariable("isInjured", injured == true)
                end
                if legState.bothLegsSevere then
                    if type(char.setZombieWalkType) == "function" then char:setZombieWalkType("slow2") end
                elseif legState.limping or tempInfo.speedPenalty then
                    if type(char.setZombieWalkType) == "function" then char:setZombieWalkType("slow1") end
                else
                    if type(char.setZombieWalkType) == "function" then char:setZombieWalkType("ALifeHuman") end
                end
            end)

            local overloaded = (type(LivingWorldNPC.isNpcOverloaded) == "function")
                and (LivingWorldNPC.isNpcOverloaded(char, npc.id) == true)
                or false
            local effectiveFollowDist = (playerRunningNow or playerSprintingNow) and math.min(followDist, 1.35 + ((idx - 1) * 0.25)) or followDist
            local isMovingNow = (st.mode ~= "eating") and (
                (md and md.isMoving == true) or st.mode == "hostile" or st.mode == "fleeing" or st.mode == "evading" or st.mode == "returning" or st.mode == "wandering" or (order == "Seguindo" and dist > effectiveFollowDist)
            )
            if inActiveCombat then isMovingNow = md and md.isMoving == true end
            -- Unica trava de corrida: sobrecarga de inventario (suporta ate +50% alem do peso maximo)
            local canRun = not overloaded
            local runNow = canRun and (
                (st.mode == "hostile")
                or ((st.mode == "fleeing" or st.mode == "evading") and isRunningNow)
                or (isMovingNow and st.mode == "normal" and (isRunningNow or dist > 3.5 or playerRunningNow or playerSprintingNow))
            )
            local sprintNow = canRun and isMovingNow and st.mode == "normal" and order == "Seguindo" and (playerSprintingNow or dist > 12.0)
            if not (md and md.livingVisuallyResting) and not (LivingWorldNPC.ActorLib and LivingWorldNPC.ActorLib.isPoseLocked(char)) then
                LivingWorldNPC.maintainHumanPosture(char, isMovingNow, runNow, sprintNow)
                local crouchingNow = (md and md.isCrouching == true) or false
                local walkingQuietNow = isMovingNow and (not runNow) and (not crouchingNow)
                if type(LivingWorldNPC.stepNpcMovementSkillXp) == "function" then
                    LivingWorldNPC.stepNpcMovementSkillXp(char, npc.id, st, isMovingNow and runNow, walkingQuietNow, crouchingNow, cX, cY, cZ)
                end
            end
            if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                LivingWorldNPC.syncWornClothesFromInventory(char, false)
            end
            end -- sem agarrão iniciado neste tick
            end

            if s then
                s.worldPos = { x = cX, y = cY, z = math.floor((cZ or 0) + 0.5), active = true }
            end
        end
    end
end

function LivingWorldNPC.flushPersistenceToSave()
    for _, npc in ipairs(LivingRoster.getNpcs(false)) do
        local ch = LivingWorldNPC.findExistingCompanion(npc.id)
        if ch and not ch:isDead() then
            local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            if s then
                s.worldPos = {
                    x = tonumber(ch:getX()) or 0,
                    y = tonumber(ch:getY()) or 0,
                    z = math.floor((tonumber(ch:getZ()) or 0) + 0.5),
                    active = true
                }
                local st = LivingWorldNPC.aiState[npc.id]
                if st then
                    s.aiState = {
                        mode = st.mode,
                        lastSeenPlayerX = st.lastSeenPlayerX,
                        lastSeenPlayerY = st.lastSeenPlayerY,
                        lastSeenPlayerZ = st.lastSeenPlayerZ,
                        lostOriginX = st.lostOriginX,
                        lostOriginY = st.lostOriginY,
                        lostOriginZ = st.lostOriginZ,
                        migrationTargetX = st.migrationTargetX,
                        migrationTargetY = st.migrationTargetY,
                        migrationTargetZ = st.migrationTargetZ
                    }
                end
                if type(LivingWorldNPC.saveNpcInventory) == "function" then
                    LivingWorldNPC.saveNpcInventory(ch, npc.id)
                else
                    LivingSurvivorData.syncToSave(s)
                end
            end
        end
    end
end

function LivingWorldNPC.resetSessionState()
    LivingWorldNPC.companions = {}
    LivingWorldNPC.aiState = {}
    LivingWorldNPC._zombieSwitchCooldowns = {}
    LivingWorldNPC._zombieCustomTarget = {}
    LivingWorldNPC._activeZombieAttacks = {}
    LivingWorldNPC._lastPlayerFenceClimb = nil
    LivingWorldNPC._playerClimbHistory = {}
    LivingWorldNPC._nextClimbId = 0
    LivingWorldNPC.tickCounter = 0
end

-- Registra os containers dos NPCs proximos no evento nativo OnRefreshInventoryWindowContainers
-- na etapa "buttonsAdded" (ANTES do PZ restaurar o container selecionado, atualizar scrollHeight
-- e rodar refreshContainer). Assim clicar no icone do NPC mantem a selecao e exibe todos os itens.
function LivingWorldNPC.installLootContainerHook()
    if LivingWorldNPC._installedLootHook then return end
    if not (Events and Events.OnRefreshInventoryWindowContainers and type(Events.OnRefreshInventoryWindowContainers.Add) == "function") then
        return
    end
    LivingWorldNPC._installedLootHook = true

    Events.OnRefreshInventoryWindowContainers.Add(function(page, state)
        if state ~= "buttonsAdded" then return end
        if not page or page.onCharacter then return end
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(page.player or 0))
            or (type(getPlayer) == "function" and getPlayer() or nil)
        if not p or p:isDead() then return end
        local pX, pY, pZ = p:getX(), p:getY(), math.floor((p:getZ() or 0) + 0.5)
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            local ch = LivingWorldNPC.findExistingCompanion(npc.id)
            if ch and not ch:isDead() then
                local cZ = math.floor((ch:getZ() or 0) + 0.5)
                if cZ == pZ then
                    local dx = (ch:getX() or 0) - pX
                    local dy = (ch:getY() or 0) - pY
                    if (dx * dx + dy * dy) <= (3.6 * 3.6) then
                        pcall(function()
                            local inv = type(ch.getInventory) == "function" and ch:getInventory() or nil
                            if inv then
                                if type(inv.setExplored) == "function" then
                                    inv:setExplored(true)
                                end
                                if type(inv.setHasBeenLooted) == "function" then
                                    inv:setHasBeenLooted(false)
                                end
                                local capInfo = LivingWorldNPC.calculateNpcMaxCarry(ch, npc.id)
                                if type(inv.setCapacity) == "function" then
                                    inv:setCapacity(capInfo.overloadCarry or math.floor(capInfo.maxCarry * 1.5 * 10 + 0.5) / 10)
                                end
                                if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                                    LivingWorldNPC.syncWornClothesFromInventory(ch, false)
                                end
                                local label = tostring(npc.fullname or "NPC")
                                local iconTex = (type(getTexture) == "function") and getTexture("media/ui/npc_container_icon.png") or nil
                                if type(page.addContainerButton) == "function" then
                                    page:addContainerButton(inv, iconTex, label, label)
                                end
                            end
                        end)
                    end
                end
            end
        end
    end)
end

if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
    Events.OnGameStart.Add(function()
        LivingWorldNPC.installLootContainerHook()
    end)
end
LivingWorldNPC.installLootContainerHook()

LivingWorldNPC.installProtectionHooks()
if Events and Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
    Events.OnMainMenuEnter.Add(function()
        LivingWorldNPC.flushPersistenceToSave()
        LivingWorldNPC.resetSessionState()
    end)
end
if Events and Events.OnSave and type(Events.OnSave.Add) == "function" then
    Events.OnSave.Add(LivingWorldNPC.flushPersistenceToSave)
end
if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
    Events.OnGameStart.Add(function()
        LivingWorldNPC.resetSessionState()
        LivingWorldNPC.installProtectionHooks()
    end)
end
Events.OnTick.Add(LivingWorldNPC.onTick)


return LivingWorldNPC
