--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingWorldNPC.lua
    Descricao: Gerenciamento fisico 3D da Campanha da Clementine (12 anos):
               - Ato I: Spawn automatico da Clementine (com seu bone azul e mochila escolar)
                        dentro de sua casa distante em Irvington (Sudoeste, ~20 km de Louisville);
               - Ordem "Escondida" (aguardar em seguranca escutando o Walkie-Talkie 102.2 MHz);
               - Ato II: Spawn da cena tragica dos pais mortos (Ed e Diana + bilhete final)
                         no 27o andar do Edificio Bateman em Louisville quando o jogador chega la;
               - Teleportes de Debug com trava anti-queda de chunks para Irvington e Louisville.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingQuestState"

LivingWorldNPC = {}
LivingWorldNPC.elenaCharacter = nil
LivingWorldNPC.tickCounter = 0
LivingWorldNPC.followCheckInterval = 3
LivingWorldNPC.MAX_CLEM_FOLLOW_DISTANCE = 10.0
LivingWorldNPC.spawnCheckCounter = 0
LivingWorldNPC.isMoving = false
LivingWorldNPC.greetedInHouse = false
LivingWorldNPC.announcedParentsDead = false
LivingWorldNPC.pendingSafeArrival = nil
LivingWorldNPC.inVehicle = false
LivingWorldNPC.vehicleRef = nil
LivingWorldNPC.vehicleSeat = nil
LivingWorldNPC.isCrouching = false
LivingWorldNPC.quietMode = false
LivingWorldNPC.isCombatAttacking = false
LivingWorldNPC.lastAttackTime = 0
LivingWorldNPC.scavengeTargetContainer = nil
LivingWorldNPC.scavengeTargetSquare = nil
LivingWorldNPC.isScavenging = false

-- Verifica se o jogador esta perto o suficiente da Clementine (<= 10 blocos e mesmo andar/casa) para ela aceitar ME SIGA
function LivingWorldNPC.canClementineFollowPlayer(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local clem = LivingWorldNPC.findExistingElena()
    if not p or not clem or clem:isDead() then
        return false, 9999
    end
    local dx = (p:getX() or 0) - (clem:getX() or 0)
    local dy = (p:getY() or 0) - (clem:getY() or 0)
    local dist = math.sqrt(dx * dx + dy * dy)
    local dZ = math.abs((p:getZ() or 0) - (clem:getZ() or 0))
    if dist > (LivingWorldNPC.MAX_CLEM_FOLLOW_DISTANCE or 10.0) or dZ > 1.5 then
        return false, dist
    end
    return true, dist
end

-- Reseta fisica de queda em um personagem (evita cair ou quebrar pernas durante carregamento de chunks)
function LivingWorldNPC.resetFallPhysics(char)
    if not char then return end
    pcall(function()
        if type(char.setFallTime) == "function" then char:setFallTime(0) end
        if type(char.setLastFallSpeed) == "function" then char:setLastFallSpeed(0) end
        if type(char.setbFalling) == "function" then char:setbFalling(false) end
    end)
end

-- Teleporte instantaneo nativo da Build 42 (usa teleportTo para forcar streaming de chunks!)
function LivingWorldNPC.moveCharacterInstant(char, x, y, z)
    if not char then return false end
    local fx = tonumber(x) or 0
    local fy = tonumber(y) or 0
    local fz = math.floor(tonumber(z) or 0)

    LivingWorldNPC.resetFallPhysics(char)

    pcall(function()
        local curP = type(getPlayer) == "function" and getPlayer() or nil
        if char == curP and type(char.getVehicle) == "function" and char:getVehicle() then
            local veh = char:getVehicle()
            if veh and type(veh.exit) == "function" then veh:exit(char) end
        end
    end)

    if type(getPlayer) == "function" and char == getPlayer() and type(isClient) == "function" and isClient() == true then
        if type(SendCommandToServer) == "function" then
            pcall(SendCommandToServer, "/teleportto " .. tostring(math.floor(fx)) .. "," .. tostring(math.floor(fy)) .. "," .. tostring(fz))
        end
    end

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

-- Valida se um personagem em cache realmente esta vivo e presente na Cell/ZombieList ATUAL
-- (evita retornar referencias fantasma de uma sessao anterior apos deslogar e logar novamente!)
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

-- Localiza a Clementine no mundo (se ja foi spawnada na sessao/cell atual)
function LivingWorldNPC.findExistingElena()
    if LivingWorldNPC.elenaCharacter then
        if isCharAliveInCurrentCell(LivingWorldNPC.elenaCharacter) then
            return LivingWorldNPC.elenaCharacter
        else
            LivingWorldNPC.elenaCharacter = nil
        end
    end

    if type(getCell) == "function" and getCell() then
        local zList = getCell():getZombieList()
        if zList then
            for i = 0, zList:size() - 1 do
                local z = zList:get(i)
                if z and type(z.getModData) == "function" then
                    local md = z:getModData()
                    if md and (md.livingSurvivorId == "survivor_clementine_01" or md.ProjectALifeUID == "palife_clem_01" or md.ProjectALifeUID == "palife_elena_01") and not z:isDead() then
                        LivingWorldNPC.elenaCharacter = z
                        return z
                    end
                end
            end
        end
    end
    LivingWorldNPC.elenaCharacter = nil
    return nil
end

LivingWorldNPC.companions = LivingWorldNPC.companions or {}
LivingWorldNPC.invincibleState = LivingWorldNPC.invincibleState or {}

-- Controle explicito de invencibilidade por NPC (ligado por padrao para testes seguros)
function LivingWorldNPC.isNpcInvincible(survivorId)
    if not survivorId then return true end
    if LivingWorldNPC.invincibleState[survivorId] == nil then
        LivingWorldNPC.invincibleState[survivorId] = true
    end
    return LivingWorldNPC.invincibleState[survivorId] == true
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
        if z and z ~= char and not z:isDead() then
            local md = type(z.getModData) == "function" and z:getModData() or nil
            if not (md and md.isLivingSurvivor == true) then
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
end

function LivingWorldNPC.applyInvincibleFlags(char, flag)
    if not char or char:isDead() then return end
    pcall(function()
        local md = char:getModData()
        if md then md.livingInvincible = (flag == true) end
        if type(char.setInvulnerable) == "function" then char:setInvulnerable(flag == true) end
        if type(char.setNoDamage) == "function" then char:setNoDamage(flag == true) end
        if type(char.setUseless) == "function" then char:setUseless(flag == true) end
        if type(char.setGhostMode) == "function" then char:setGhostMode(flag == true) end
        if type(char.setCanAttack) == "function" and flag == true then char:setCanAttack(false) end
        if flag == true and type(char.setHealth) == "function" then char:setHealth(10.0) end
    end)
    LivingWorldNPC.applyFriendlyFireShield(char, flag == true)
    if flag == true then
        LivingWorldNPC.clearZombieAggroOnNpc(char)
    end
end

function LivingWorldNPC.setNpcInvincible(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    LivingWorldNPC.invincibleState[survivorId] = flag
    local ch = LivingWorldNPC.findExistingCompanion(survivorId)
    if ch and not ch:isDead() then
        LivingWorldNPC.applyInvincibleFlags(ch, flag)
        LivingWorldNPC.sayCompanionOverhead(survivorId, flag and "Invencibilidade: LIGADA" or "Invencibilidade: DESLIGADA")
    end
    return flag
end

function LivingWorldNPC.toggleNpcInvincible(survivorId)
    local nextVal = not LivingWorldNPC.isNpcInvincible(survivorId)
    return LivingWorldNPC.setNpcInvincible(survivorId, nextVal)
end

-- Ordens simplificadas do modo Core (apenas Seguindo e Aguardando, sem corte/combate/esconder)
function LivingWorldNPC.setSimpleOrder(survivorId, orderName)
    if not survivorId then return false end
    local normalized = (orderName == "Seguindo") and "Seguindo" or "Aguardando"
    local s = LivingSurvivorData and LivingSurvivorData.getOrCreateSurvivor and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if s then
        s.state = s.state or {}
        s.state.currentOrder = normalized
        if LivingQuestState and LivingQuestState.syncSurvivorToSave then
            LivingQuestState.syncSurvivorToSave(s)
        end
    end
    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    local p = getPlayer()
    if char and not char:isDead() then
        local md = type(char.getModData) == "function" and char:getModData() or nil
        if normalized == "Seguindo" then
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
            LivingWorldNPC.setCrouch(char, false)
            if p then
                if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, p) end
                LivingWorldNPC.issueMove(char, p:getX(), p:getY(), p:getZ(), false)
            end
            LivingWorldNPC.sayCompanionOverhead(survivorId, "Ok, estou te seguindo!")
        else
            LivingWorldNPC.stopMove(char)
            if md then
                md.anchorX = char:getX()
                md.anchorY = char:getY()
                md.anchorZ = char:getZ()
            end
            LivingWorldNPC.setCrouch(char, false)
            LivingWorldNPC.sayCompanionOverhead(survivorId, "Ok, esperando aqui.")
        end
    end
    return true
end

-- Localiza qualquer companheiro do Ato III (Frank, Daniel, Hannah, Marcus) na cell atual pelo survivorId
function LivingWorldNPC.findExistingCompanion(survivorId)
    if not survivorId then return nil end
    if survivorId == "survivor_clementine_01" or survivorId == "survivor_elena_01" then
        return LivingWorldNPC.findExistingElena()
    end

    local cached = LivingWorldNPC.companions[survivorId]
    if cached then
        if isCharAliveInCurrentCell(cached) then
            return cached
        else
            LivingWorldNPC.companions[survivorId] = nil
        end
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

LivingWorldNPC.findExistingClementine = LivingWorldNPC.findExistingElena

-- Remove o corpo 3D da Clementine do mundo
function LivingWorldNPC.removeExistingElena()
    local clem = LivingWorldNPC.findExistingElena()
    if clem then
        LivingWorldNPC.stopMove(clem)
        pcall(function()
            if type(clem.removeFromWorld) == "function" then clem:removeFromWorld() end
            if type(clem.removeFromSquare) == "function" then clem:removeFromSquare() end
        end)
    end
    LivingWorldNPC.elenaCharacter = nil
end

LivingWorldNPC.removeExistingClementine = LivingWorldNPC.removeExistingElena

-- Chama a Clementine para junto do jogador
function LivingWorldNPC.teleportElenaToPlayer(player)
    local p = player or getPlayer()
    if not p then return end
    local clem = LivingWorldNPC.findExistingElena()
    if not clem or clem:isDead() then
        return LivingWorldNPC.spawnElena(p, true)
    end
    local sq = p:getSquare()
    if sq then
        LivingWorldNPC.stopMove(clem)
        LivingWorldNPC.moveCharacterInstant(clem, sq:getX() + 0.8, sq:getY() + 0.8, sq:getZ())
        pcall(function()
            if type(clem.faceThisObject) == "function" then clem:faceThisObject(p) end
        end)
        LivingWorldNPC.sayOverhead("Clarice: Estou bem aqui do seu lado!")
    end
end

local function safeCall(obj, methodName, ...)
    if obj and type(obj[methodName]) == "function" then
        return pcall(obj[methodName], obj, ...)
    end
    return false
end

local function safeSetVar(shell, name, val)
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

-- =========================================================================
-- MOTOR DE ANIMACOES VISUAIS 3D (ATAQUE, TIRO, CURATIVO, VASCULHAR, GESTOS)
-- =========================================================================

function LivingWorldNPC.playVisualAnimation(shell, bumpType, presetId, durationMs)
    if not shell or shell:isDead() or not bumpType or bumpType == "" then return false end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local dur = tonumber(durationMs) or 900
    local pId = presetId or bumpType

    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if type(md) == "table" then
            md.animStartedMs = nowMs
            md.animUntilMs = nowMs + dur
            md.activeBumpType = bumpType
            md.activePresetId = pId
            md.ProjectALifeHeldBump = bumpType
            md.isMoving = false
        end

        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            pcall(function() behavior:cancel() end)
        end
        safeCall(shell, "setMoving", false)
        safeSetVar(shell, "bMoving", false)
        safeSetVar(shell, "bPathfind", false)
        safeSetVar(shell, "ALifeCombatSpeed", "1.18")
        safeSetVar(shell, "BumpFall", false)
        safeSetVar(shell, "BumpDone", false)
        safeSetVar(shell, "BumpAnimFinished", false)
        safeSetVar(shell, "ALifeGesture", pId)

        if ProjectALife and ProjectALife.Animations then
            pcall(function()
                if type(ProjectALife.Animations.current) == "table" then
                    ProjectALife.Animations.current[shell] = pId
                end
                if type(ProjectALife.Animations.apply) == "function" then
                    ProjectALife.Animations.apply(shell, pId, true)
                end
            end)
        end

        safeCall(shell, "setBumpFall", false)
        safeCall(shell, "setBumpType", bumpType)
        safeCall(shell, "setBumpDone", false)
        safeSetVar(shell, "BumpDone", false)
        safeSetVar(shell, "BumpAnimFinished", false)

        if ZombieIdleState ~= nil then
            safeCall(shell, "changeState", ZombieIdleState.instance())
        end
    end)
    return true
end

-- =========================================================================
-- DETECCAO E AUTO-RECUPERACAO DE CERCAS, JANELAS E ESCADAS (ANTI-BUG)
-- =========================================================================

function LivingWorldNPC.isTraversingFenceOrWindow(shell)
    if not shell or shell:isDead() then return false, nil end
    local climbing = false
    local kind = nil
    pcall(function()
        if type(shell.getActionStateName) == "function" then
            local stName = string.lower(tostring(shell:getActionStateName() or ""))
            if string.find(stName, "climbfence", 1, true) then
                climbing = true
                kind = "fence"
                return
            elseif string.find(stName, "climbwindow", 1, true) then
                climbing = true
                kind = "window"
                return
            end
        end
        if type(shell.getCurrentState) == "function" then
            local curSt = shell:getCurrentState()
            if ClimbOverFenceState ~= nil and curSt == ClimbOverFenceState.instance() then
                climbing = true
                kind = "fence"
            elseif ClimbThroughWindowState ~= nil and curSt == ClimbThroughWindowState.instance() then
                climbing = true
                kind = "window"
            end
        end
    end)
    return climbing, kind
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
            return
        end
        local cell = type(getCell) == "function" and getCell() or nil
        if cell and sq then
            local sx, sy, sz = sq:getX(), sq:getY(), sq:getZ()
            for dx = -1, 1 do
                for dy = -1, 1 do
                    local nSq = cell:getGridSquare(sx + dx, sy + dy, sz)
                    if nSq and type(nSq.HasStairs) == "function" and nSq:HasStairs() == true then
                        onStairs = true
                        return
                    end
                end
            end
        end
    end)
    return onStairs
end

function LivingWorldNPC.isNearHoppableFence(shell)
    if not shell or shell:isDead() then return false end
    local nearFence = false
    pcall(function()
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then return end
        for _, dir in ipairs({ IsoDirections.N, IsoDirections.S, IsoDirections.E, IsoDirections.W }) do
            local adj = sq:getAdjacentSquare(dir)
            if adj then
                if (type(sq.isHoppableTo) == "function" and sq:isHoppableTo(adj) == true)
                    or (type(sq.getWindowTo) == "function" and sq:getWindowTo(adj) ~= nil)
                    or (type(sq.getWindowFrameTo) == "function" and sq:getWindowFrameTo(adj) ~= nil) then
                    nearFence = true
                    return
                end
            end
        end
    end)
    return nearFence
end

function LivingWorldNPC.releaseWedgedClimb(shell, md)
    if not shell or shell:isDead() then return end
    pcall(function()
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        local dir = type(shell.getDir) == "function" and shell:getDir() or nil
        if sq and dir and type(sq.getAdjacentSquare) == "function" then
            local landing = sq:getAdjacentSquare(dir)
            if landing and LivingWorldNPC.isStandableSquare(landing) then
                local lx = landing:getX() + 0.5
                local ly = landing:getY() + 0.5
                local lz = landing:getZ()
                if type(shell.setX) == "function" then shell:setX(lx) end
                if type(shell.setY) == "function" then shell:setY(ly) end
                if type(shell.setZ) == "function" then shell:setZ(lz) end
                if type(shell.setLx) == "function" then shell:setLx(lx) end
                if type(shell.setLy) == "function" then shell:setLy(ly) end
                if type(shell.setLz) == "function" then shell:setLz(lz) end
            end
        end

        safeSetVar(shell, "ClimbFenceStarted", true)
        safeSetVar(shell, "ClimbFenceFinished", true)
        safeSetVar(shell, "ClimbWindowStarted", true)
        safeSetVar(shell, "ClimbWindowFinished", true)
        safeSetVar(shell, "ClimbingFence", false)
        safeSetVar(shell, "BlockWindow", false)
        safeSetVar(shell, "VaultOverRun", false)
        safeSetVar(shell, "VaultOverSprint", false)
        safeCall(shell, "setIgnoreMovement", false)
        safeCall(shell, "setHideWeaponModel", false)
        safeCall(shell, "setOnFloor", false)
        safeCall(shell, "setKnockedDown", false)
        safeCall(shell, "setCrawler", false)

        if ZombieIdleState ~= nil then
            safeCall(shell, "changeState", ZombieIdleState.instance())
        end
        if type(shell.resetModelNextFrame) == "function" then
            shell:resetModelNextFrame()
        end
        if md then
            md.climbStartedMs = nil
            md.lastTargetX = nil
            md.lastTargetY = nil
            md.lastTargetZ = nil
            md.stuckTicks = 0
        end
    end)
end

function LivingWorldNPC.tryOpenDoorAhead(shell, targetX, targetY)
    if not shell or shell:isDead() then return false end
    local opened = false
    pcall(function()
        local sq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
            or (type(shell.getSquare) == "function" and shell:getSquare())
        if not sq or not IsoDirections or type(sq.getAdjacentSquare) ~= "function" then return end
        local dx = (tonumber(targetX) or shell:getX()) - shell:getX()
        local dy = (tonumber(targetY) or shell:getY()) - shell:getY()
        local dirs = { IsoDirections.N, IsoDirections.S, IsoDirections.E, IsoDirections.W }
        if math.abs(dx) > math.abs(dy) then
            dirs = dx >= 0 and { IsoDirections.E, IsoDirections.N, IsoDirections.S } or { IsoDirections.W, IsoDirections.N, IsoDirections.S }
        else
            dirs = dy >= 0 and { IsoDirections.S, IsoDirections.E, IsoDirections.W } or { IsoDirections.N, IsoDirections.E, IsoDirections.W }
        end
        for _, d in ipairs(dirs) do
            local adj = sq:getAdjacentSquare(d)
            if adj and type(sq.getDoorTo) == "function" then
                local door = sq:getDoorTo(adj)
                if door and type(door.IsOpen) == "function" and not door:IsOpen() then
                    local locked = (type(door.isLocked) == "function" and door:isLocked() == true)
                        or (type(door.isBarricaded) == "function" and door:isBarricaded() == true)
                    if not locked then
                        if type(door.ToggleDoorSilent) == "function" then
                            door:ToggleDoorSilent()
                            opened = true
                        elseif type(door.ToggleDoor) == "function" then
                            door:ToggleDoor(shell)
                            opened = true
                        end
                    end
                end
            end
        end
    end)
    return opened
end

-- =========================================================================
-- MANUTENCAO CONTINUA DE POSTURA E COMPORTAMENTO HUMANO (Anti-Zumbi)
-- =========================================================================

function LivingWorldNPC.maintainHumanPosture(shell, isMoving, isRunning)
    if not shell or shell:isDead() then return end

    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)

        -- Protecao especial durante pulo de cerca / janela (evita bugar ou cair no chao como zumbi!)
        local isClimbing = LivingWorldNPC.isTraversingFenceOrWindow(shell)
        if isClimbing then
            safeCall(shell, "setRunning", false)
            safeCall(shell, "setSprinting", false)
            safeSetVar(shell, "VaultOverRun", false)
            safeSetVar(shell, "VaultOverSprint", false)
            safeSetVar(shell, "ClimbFenceOutcome", "success")
            safeSetVar(shell, "ClimbWindowOutcome", "success")
            safeSetVar(shell, "ClimbFenceFlopped", false)
            safeSetVar(shell, "ClimbWindowFlopped", false)
            safeSetVar(shell, "ALifeActor", true)
            if md then
                if not md.climbStartedMs then
                    md.climbStartedMs = nowMs
                elseif (nowMs - md.climbStartedMs) > 1750 then
                    LivingWorldNPC.releaseWedgedClimb(shell, md)
                end
            end
            return
        elseif md and md.climbStartedMs then
            md.climbStartedMs = nil
            safeCall(shell, "setIgnoreMovement", false)
            safeCall(shell, "setHideWeaponModel", false)
        end

        local inAnim = (md and md.animUntilMs and nowMs < md.animUntilMs and md.activeBumpType and md.activeBumpType ~= "")
        local charCrouching = (md and md.isCrouching == true)
            or (shell == LivingWorldNPC.elenaCharacter and LivingWorldNPC.isCrouching == true)

        -- IMPORTANTE: Nos AnimSets ALife, o agachamento usa ALifeSneak=true com ALifePace="walk" ou "run" (nunca "crouch"!)
        local pace = isRunning and "run" or "walk"
        if charCrouching then
            safeSetVar(shell, "ALifeSneak", true)
            safeSetVar(shell, "bSneaking", true)
            safeCall(shell, "setSneaking", true)
            if md then md.ProjectALifeSneakActive = true end
        else
            safeSetVar(shell, "ALifeSneak", false)
            safeSetVar(shell, "bSneaking", false)
            safeCall(shell, "setSneaking", false)
            if md then md.ProjectALifeSneakActive = nil end
        end

        local wHeld = (md and md.weaponHeld == true) or false
        local wArms = (md and md.weaponArms) or "melee"
        local wGrip = (md and md.weaponGrip) or "1hand"
        local aimWalk = (md and md.inCombatStance == true) or false

        safeSetVar(shell, "ALifeActor", true)
        safeSetVar(shell, "ALifePace", pace)
        safeSetVar(shell, "ALifeWalkSpeed", "1.04")
        safeSetVar(shell, "ALifeRunSpeed", "1.02")
        safeSetVar(shell, "ALifeSprintSpeed", "1.02")
        safeSetVar(shell, "ALifeCombatSpeed", "1.18")
        safeSetVar(shell, "ALifeWeaponHeld", wHeld)
        safeSetVar(shell, "ALifeArms", wArms)
        safeSetVar(shell, "ALifeGrip", wGrip)
        safeSetVar(shell, "ALifeAimWalk", aimWalk)
        safeSetVar(shell, "ALifeReadyCarry", wHeld)

        if inAnim then
            safeSetVar(shell, "bPathfind", false)
            safeSetVar(shell, "bMoving", false)
            safeSetVar(shell, "BumpDone", false)
            safeSetVar(shell, "BumpAnimFinished", false)
            safeSetVar(shell, "BumpFall", false)
            safeSetVar(shell, "ALifeGesture", md.activePresetId or md.activeBumpType)
            if ProjectALife and ProjectALife.Animations and type(ProjectALife.Animations.current) == "table" then
                ProjectALife.Animations.current[shell] = md.activePresetId or "combat_melee"
            end
            safeCall(shell, "setBumpType", md.activeBumpType)
            safeCall(shell, "setBumpDone", false)
        else
            if md and md.activeBumpType then
                md.activeBumpType = nil
                md.activePresetId = nil
                md.animUntilMs = nil
                md.ProjectALifeHeldBump = nil
                if ProjectALife and ProjectALife.Animations and type(ProjectALife.Animations.current) == "table" then
                    ProjectALife.Animations.current[shell] = nil
                end
                safeCall(shell, "setBumpType", "")
                safeSetVar(shell, "ALifeGesture", "")
            end
            safeSetVar(shell, "bPathfind", isMoving == true)
            safeSetVar(shell, "bMoving", isMoving == true)
            safeSetVar(shell, "BumpDone", true)
            safeSetVar(shell, "BumpAnimFinished", true)
            safeCall(shell, "setBumpDone", true)
        end

        safeSetVar(shell, "BumpFall", false)
        safeSetVar(shell, "BumpFallType", "")
        safeSetVar(shell, "bCrawler", false)
        safeSetVar(shell, "bCrawling", false)
        safeSetVar(shell, "bOnFloor", false)
        safeSetVar(shell, "FallOnFront", false)

        if not inAnim then
            safeSetVar(shell, "Attack", false)
            safeSetVar(shell, "AttackStarted", false)
            safeSetVar(shell, "AttackDidDamage", false)
            safeSetVar(shell, "AttackOutcome", "")
            safeSetVar(shell, "ShoveAnim", false)
        end

        if LivingWorldNPC.inVehicle and shell == LivingWorldNPC.elenaCharacter then
            safeSetVar(shell, "ALifeDrivingSeated", true)
            safeCall(shell, "setCollidable", false)
            safeCall(shell, "setZombiesDontAttack", true)
        end

        pcall(function()
            if ProjectALife and ProjectALife.AIFence then
                ProjectALife.AIFence.owned[shell] = true
                ProjectALife.AIFence.fenced[shell] = true
                ProjectALife.AIFence.rejected[shell] = nil
            end
            safeCall(shell, "setCanShout", false)
            local desc = type(shell.getDescriptor) == "function" and shell:getDescriptor() or nil
            if desc and type(desc.setVoicePrefix) == "function" then
                desc:setVoicePrefix("ALifeSilentBank")
            end
            local emitter = type(shell.getEmitter) == "function" and shell:getEmitter() or nil
            if emitter and type(emitter.stopSoundByName) == "function" then
                emitter:stopSoundByName("ZombieSurprisedPlayer")
                emitter:stopSoundByName("ZombieVoice")
                emitter:stopSoundByName("ZombieScratch")
                emitter:stopSoundByName("ZombieBite")
                emitter:stopSoundByName("NeckBite")
                emitter:stopSoundByName("FemaleZombieVoiceA")
                emitter:stopSoundByName("FemaleZombieVoiceB")
                emitter:stopSoundByName("FemaleZombieVoiceC")
                emitter:stopSoundByName("FemaleZombieSprinterVoiceA")
                emitter:stopSoundByName("FemaleZombieSprinterVoiceB")
                emitter:stopSoundByName("FemaleZombieBiteA")
                emitter:stopSoundByName("FemaleZombieBiteB")
                emitter:stopSoundByName("FemaleZombieBiteC")
                emitter:stopSoundByName("MaleZombieVoiceA")
                emitter:stopSoundByName("MaleZombieVoiceB")
                emitter:stopSoundByName("MaleZombieVoiceC")
                emitter:stopSoundByName("MaleZombieSprinterVoiceA")
                emitter:stopSoundByName("MaleZombieSprinterVoiceB")
                emitter:stopSoundByName("MaleZombieBiteA")
                emitter:stopSoundByName("MaleZombieBiteB")
                emitter:stopSoundByName("MaleZombieBiteC")
            end
        end)

        safeCall(shell, "setWalkType", "ALifeHuman")
        safeCall(shell, "setZombieWalkType", "ALifeHuman")
        safeCall(shell, "setSpeedMod", 1.02)

        safeCall(shell, "setUseless", true)
        safeCall(shell, "setNoTeeth", true)
        safeCall(shell, "setCrawler", false)
        safeCall(shell, "setBecomeCrawler", false)
        safeCall(shell, "setCanWalk", true)
        safeCall(shell, "setFakeDead", false)
        safeCall(shell, "setForceFakeDead", false)
        safeCall(shell, "setReanimate", false)
        safeCall(shell, "setReanimatedPlayer", false)
        safeCall(shell, "setTarget", nil)
        safeCall(shell, "setEatBodyTarget", nil, true)
        safeCall(shell, "setBodyToEat", nil)
        safeCall(shell, "setForceEatingAnimation", false)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setCanShout", false)
        safeCall(shell, "setSilent", true)
        safeCall(shell, "setNoGroan", true)
        safeCall(shell, "setHitReaction", "")
        safeCall(shell, "setStaggerBack", false)
        safeCall(shell, "setBumpFall", false)
        safeCall(shell, "setBumpStaggered", false)
        safeCall(shell, "setZombiesDontAttack", true)

        if type(md) == "table" then
            md.ProjectALifeOwned = true
            md.ProjectALifeActor = true
            md.ProjectALifePace = pace
            local sId = md.livingSurvivorId or "survivor_clementine_01"
            local checkCount = tonumber(md.appearanceCheckCount) or 0
            local needRedress = (checkCount < 5)
            pcall(function()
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
                local worn = type(shell.getItemVisuals) == "function" and shell:getItemVisuals() or nil
                if worn and type(worn.size) == "function" and worn:size() < 3 then
                    needRedress = true
                end
            end)
            if needRedress and type(LivingWorldNPC.applyFixedCharacterAppearance) == "function" then
                md.appearanceCheckCount = checkCount + 1
                LivingWorldNPC.applyFixedCharacterAppearance(shell, sId)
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
                    safeCall(shell, "clearAggroList")
                end
            end
        end
    end)
end

-- =========================================================================
-- MOTOR DE MOVIMENTACAO CAMINHANDO / CORRENDO (SEM TELETRANSPORTE!)
-- =========================================================================

function LivingWorldNPC.findStandableNearCharacter(targetChar, offsetIndex)
    if not targetChar then return nil end
    local pX = math.floor(targetChar:getX() or 0)
    local pY = math.floor(targetChar:getY() or 0)
    local pZ = math.floor(targetChar:getZ() or 0)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil end

    local candidates = {
        { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 },
        { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 },
        { -2, 0 }, { 2, 0 }, { 0, 2 }, { 0, -2 }
    }
    local startIdx = ((tonumber(offsetIndex) or 1) - 1) % #candidates + 1
    for i = 0, #candidates - 1 do
        local off = candidates[(startIdx + i - 1) % #candidates + 1]
        local sq = cell:getGridSquare(pX + off[1], pY + off[2], pZ)
        if sq and LivingWorldNPC.isStandableSquare(sq) then
            return sq
        end
    end
    return targetChar:getSquare()
end

function LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, isRunning)
    if not shell or shell:isDead() then return false end
    if type(shell.getPathFindBehavior2) ~= "function" then return false end

    -- Se o personagem estiver pulando uma cerca ou janela agora, NAO interrompe o estado de pulo!
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
        return true
    end

    local behavior = shell:getPathFindBehavior2()
    if not behavior then return false end

    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if md and md.activeBumpType then
        md.activeBumpType = nil
        md.activePresetId = nil
        md.animUntilMs = nil
        md.ProjectALifeHeldBump = nil
        safeCall(shell, "setBumpType", "")
        safeCall(shell, "setBumpDone", true)
    end

    -- Arredonda Z para o andar inteiro (evita cancelar o pathfinder 20x por segundo quando o jogador sobe/desce escada!)
    local floorZ = math.floor((tonumber(targetZ) or 0) + 0.5)
    local lastTX = md and md.lastTargetX or nil
    local lastTY = md and md.lastTargetY or nil
    local lastTZ = md and md.lastTargetZ or nil
    local targetShift = 999
    if lastTX and lastTY and lastTZ == floorZ then
        targetShift = math.sqrt((targetX - lastTX)^2 + (targetY - lastTY)^2)
    end

    local nearFence = LivingWorldNPC.isNearHoppableFence(shell)
    local effectiveRun = (isRunning == true) and (not nearFence)

    local ok = pcall(function()
        local curState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        local inPathState = (PathFindState ~= nil and curState == PathFindState.instance())
            or (WalkTowardState ~= nil and curState == WalkTowardState.instance())

        -- So recalcula a rota se o destino mudou significativamente (> 1.25 blocos) ou mudou de andar
        if targetShift > 1.25 or not inPathState then
            behavior:cancel()
            pcall(function() behavior:reset() end)
            safeCall(shell, "setPath2", nil)
            if md then
                md.lastTargetX = targetX
                md.lastTargetY = targetY
                md.lastTargetZ = floorZ
            end
            behavior:pathToLocationF(targetX, targetY, floorZ)
        end

        safeCall(shell, "setTarget", nil)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setUseless", true)

        LivingWorldNPC.maintainHumanPosture(shell, true, effectiveRun)

        if effectiveRun and type(shell.setRunning) == "function" then
            shell:setRunning(true)
        elseif type(shell.setRunning) == "function" then
            shell:setRunning(false)
        end

        if PathFindState ~= nil and not inPathState then
            shell:changeState(PathFindState.instance())
        end
    end)

    if ok then
        if md then md.isMoving = true end
        if shell == LivingWorldNPC.elenaCharacter then
            LivingWorldNPC.isMoving = true
        end
    end
    return ok
end

-- Faz o personagem caminhar ou correr ate o jogador passo a passo (com suporte limpo a Cercas e Escadas!)
function LivingWorldNPC.stepFollowTowardPlayer(shell, p, followDist, isRunning, offsetIdx)
    if not shell or shell:isDead() or not p then return end
    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local dx = pX - cX
    local dy = pY - cY
    local dist = math.sqrt(dx * dx + dy * dy)
    local dZ = math.abs((pZ or 0) - (cZ or 0))
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)

    if md and md.animUntilMs and nowMs < md.animUntilMs then
        return
    end

    -- Se estiver pulando uma cerca ou janela neste instante, aguarda concluir o movimento nativo!
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
        LivingWorldNPC.maintainHumanPosture(shell, true, false)
        return
    end

    -- Apenas se o personagem ficou perdido em outro chunk descarregado (> 75 tiles), reposiciona
    if dist > 75.0 then
        local nearSq = LivingWorldNPC.findStandableNearCharacter(p, offsetIdx or 1)
        if nearSq then
            LivingWorldNPC.moveCharacterInstant(shell, nearSq:getX() + 0.5, nearSq:getY() + 0.5, nearSq:getZ())
        end
        return
    end

    if dist > followDist or dZ >= 0.8 then
        LivingWorldNPC.tryOpenDoorAhead(shell, pX, pY)
        LivingWorldNPC.issueMove(shell, pX, pY, pZ, isRunning)

        local onStairs = LivingWorldNPC.isOnStairs(shell)
            or (math.abs((pZ or 0) - math.floor((pZ or 0) + 0.5)) > 0.04)

        if not onStairs and dZ < 0.5 and type(shell.faceThisObject) == "function" then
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

            if moved < 0.025 then
                md.stuckTicks = (md.stuckTicks or 0) + 1
            else
                md.stuckTicks = 0
            end

            -- Se estiver em escada ou mudando de andar, deixa o PathFindBehavior2 usar os degraus sem puxar o X/Y p/ parede!
            if onStairs or dZ >= 0.7 then
                if (md.stuckTicks or 0) >= 24 then
                    local nearSq = LivingWorldNPC.findStandableNearCharacter(p, offsetIdx or 1)
                    if nearSq then
                        LivingWorldNPC.moveCharacterInstant(shell, nearSq:getX() + 0.5, nearSq:getY() + 0.5, nearSq:getZ())
                    end
                    md.stuckTicks = 0
                end
                return
            end

            -- No mesmo andar: se o PathFindBehavior2 travar por >= 6 checagens, contorna ou pula cerca limpa
            if (md.stuckTicks or 0) >= 6 and dist > 0.05 then
                local stepLen = isRunning and 0.20 or 0.12
                if dist - stepLen < (followDist - 0.15) then
                    stepLen = math.max(0.05, dist - (followDist - 0.15))
                end

                local baseAngle = math.atan2(dy, dx)
                local testAngles = { 0, 0.65, -0.65, 1.25, -1.25 }
                local cell = type(getCell) == "function" and getCell() or nil
                local curSq = (type(shell.getCurrentSquare) == "function" and shell:getCurrentSquare())
                    or (type(shell.getSquare) == "function" and shell:getSquare())
                local stepped = false
                local curFloor = math.floor((cZ or pZ or 0) + 0.5)

                for _, angOff in ipairs(testAngles) do
                    local ang = baseAngle + angOff
                    local nx = cX + math.cos(ang) * stepLen
                    local ny = cY + math.sin(ang) * stepLen
                    local candSq = cell and cell:getGridSquare(math.floor(nx), math.floor(ny), curFloor)
                    if candSq and LivingWorldNPC.isStandableSquare(candSq) then
                        local edgeBlocked = false
                        local edgeHoppable = false
                        if curSq and candSq ~= curSq then
                            pcall(function()
                                if type(curSq.isBlockedTo) == "function" and curSq:isBlockedTo(candSq) == true then
                                    edgeBlocked = true
                                end
                                if type(curSq.isHoppableTo) == "function" and curSq:isHoppableTo(candSq) == true then
                                    edgeHoppable = true
                                end
                            end)
                        end

                        if not edgeBlocked and not edgeHoppable then
                            pcall(function()
                                if type(shell.setX) == "function" then shell:setX(nx) end
                                if type(shell.setY) == "function" then shell:setY(ny) end
                                if type(shell.setLx) == "function" then shell:setLx(nx) end
                                if type(shell.setLy) == "function" then shell:setLy(ny) end
                            end)
                            stepped = true
                            break
                        elseif edgeHoppable and not edgeBlocked and (md.stuckTicks or 0) >= 10 then
                            -- Travessia limpa de cerca baixa se o estado nativo nao disparou
                            local hopX = candSq:getX() + 0.5
                            local hopY = candSq:getY() + 0.5
                            pcall(function()
                                if type(shell.setX) == "function" then shell:setX(hopX) end
                                if type(shell.setY) == "function" then shell:setY(hopY) end
                                if type(shell.setLx) == "function" then shell:setLx(hopX) end
                                if type(shell.setLy) == "function" then shell:setLy(hopY) end
                            end)
                            md.stuckTicks = 0
                            stepped = true
                            break
                        end
                    end
                end

                if not stepped and (md.stuckTicks or 0) >= 22 then
                    local nx = cX + (dx / dist) * stepLen
                    local ny = cY + (dy / dist) * stepLen
                    pcall(function()
                        if type(shell.setX) == "function" then shell:setX(nx) end
                        if type(shell.setY) == "function" then shell:setY(ny) end
                    end)
                    md.stuckTicks = 0
                end

                LivingWorldNPC.maintainHumanPosture(shell, true, isRunning)
                if type(shell.faceThisObject) == "function" then
                    pcall(shell.faceThisObject, shell, p)
                end
            end
        end
    else
        LivingWorldNPC.stopMove(shell)
        if md then md.stuckTicks = 0 end
        if type(shell.faceThisObject) == "function" then pcall(shell.faceThisObject, shell, p) end
    end
end

function LivingWorldNPC.stopMove(shell)
    if not shell or shell:isDead() then return false end

    local ok = pcall(function()
        local behavior = type(shell.getPathFindBehavior2) == "function" and shell:getPathFindBehavior2() or nil
        if behavior then
            pcall(function() behavior:cancel() end)
            pcall(function() behavior:reset() end)
        end
        safeCall(shell, "setMoving", false)
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if md then
            md.lastTargetX = nil
            md.lastTargetY = nil
            md.lastTargetZ = nil
            md.stuckTicks = 0
            md.isMoving = false
        end

        LivingWorldNPC.maintainHumanPosture(shell, false, false)

        safeCall(shell, "setTarget", nil)
        safeCall(shell, "setUseless", true)

        if ZombieIdleState ~= nil then
            safeCall(shell, "changeState", ZombieIdleState.instance())
        end
    end)

    if shell == LivingWorldNPC.elenaCharacter then
        LivingWorldNPC.isMoving = false
    end
    return ok
end

function LivingWorldNPC.orderMoveTo(x, y, z)
    local clem = LivingWorldNPC.findExistingElena()
    if not clem or clem:isDead() then return end

    local success = LivingWorldNPC.issueMove(clem, x + 0.5, y + 0.5, z or 0, false)
    if success then
        LivingWorldNPC.sayOverhead(("Clarice: T" .. string.char(225) .. " bom, estou indo pra l" .. string.char(225) .. "!"))
    end
end

-- =========================================================================
-- SISTEMA TATICO DE ORDENS E COMPORTAMENTOS (VEICULOS, COMBATE, FURTIVO, VASCULHAR)
-- =========================================================================

-- Protege contra o bug do FishingHandler.lua da Build 42 (OnEquipPrimary em IsoZombie)
function LivingWorldNPC.guardVanillaFishingEquip()
    if type(Fishing) == "table" and type(Fishing.Handler) == "table"
        and type(Fishing.Handler.handleFishing) == "function"
        and not Fishing.Handler.livingGuarded then
        local origHandle = Fishing.Handler.handleFishing
        Fishing.Handler.handleFishing = function(character, ...)
            if character ~= nil and type(character.isZombie) == "function" and character:isZombie() == true then
                return nil
            end
            return origHandle(character, ...)
        end
        Fishing.Handler.livingGuarded = true
    end
end

function LivingWorldNPC.safeSetHandItems(shell, primary, secondary)
    if not shell or (type(shell.isDead) == "function" and shell:isDead()) then return end
    LivingWorldNPC.guardVanillaFishingEquip()
    local function applyHands()
        local changed = false
        if type(shell.getPrimaryHandItem) == "function" and type(shell.setPrimaryHandItem) == "function" then
            if shell:getPrimaryHandItem() ~= primary then
                shell:setPrimaryHandItem(primary)
                changed = true
            end
        end
        if type(shell.getSecondaryHandItem) == "function" and type(shell.setSecondaryHandItem) == "function" then
            if shell:getSecondaryHandItem() ~= secondary then
                shell:setSecondaryHandItem(secondary)
                changed = true
            end
        end
        if changed and type(shell.resetModelNextFrame) == "function" then
            shell:resetModelNextFrame()
        end
    end
    local shield = ProjectALife and ProjectALife.EquipEventShield or nil
    if shield and type(shield.withCleanup) == "function" then
        pcall(shield.withCleanup, shell, applyHands)
    else
        pcall(applyHands)
    end
end

function LivingWorldNPC.isShellSeatedInVehicle(shell)
    if not shell then return false end
    if shell == LivingWorldNPC.elenaCharacter and LivingWorldNPC.inVehicle == true then
        return true
    end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(md) == "table" and md.inVehicle == true then
        return true
    end
    return false
end

-- Calcula a posicao 3D exata do banco do carro (com elevacao Z real do assento) e blinda contra atropelamento!
function LivingWorldNPC.syncVehicleSeatPosition(shell, vehOverride, seatOverride)
    if not shell or (type(shell.isDead) == "function" and shell:isDead()) then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local veh = vehOverride
        or (md and md.vehicleRef)
        or (shell == LivingWorldNPC.elenaCharacter and LivingWorldNPC.vehicleRef)
        or (type(shell.getVehicle) == "function" and shell:getVehicle())
        or nil
    if not veh then
        local p = type(getPlayer) == "function" and getPlayer() or nil
        if p and type(p.getVehicle) == "function" then
            veh = p:getVehicle()
        end
    end
    if not veh then return false end

    local seat = seatOverride
        or (md and tonumber(md.vehicleSeat))
        or (shell == LivingWorldNPC.elenaCharacter and tonumber(LivingWorldNPC.vehicleSeat))
        or 1

    LivingWorldNPC.safeSetHandItems(shell, nil, nil)
    if type(shell.setVehicle4TestCollision) == "function" then
        shell:setVehicle4TestCollision(nil)
    end
    safeCall(shell, "setCollidable", false)
    safeCall(shell, "setSolid", false)
    safeCall(shell, "setZombiesDontAttack", true)
    safeCall(shell, "setNoDamage", true)
    safeCall(shell, "setOnFloor", false)
    safeCall(shell, "setKnockedDown", false)
    safeCall(shell, "setCrawler", false)
    safeCall(shell, "setMoving", false)
    safeCall(shell, "setTarget", nil)
    safeCall(shell, "setPath2", nil)
    safeSetVar(shell, "bMoving", false)
    safeSetVar(shell, "bPathfind", false)
    safeSetVar(shell, "ALifeDrivingSeated", true)

    -- Garante que o personagem esta registrado no assento do veiculo e com a animacao "idle" de passageiro sentado
    local curVeh = type(shell.getVehicle) == "function" and shell:getVehicle() or nil
    local seatChar = (type(veh.getCharacter) == "function" and veh:getCharacter(seat)) or nil
    if curVeh ~= veh or seatChar ~= shell then
        if not seatChar or seatChar == shell then
            if type(veh.enterRSync) == "function" then
                pcall(veh.enterRSync, veh, seat, shell, veh)
            elseif type(veh.enter) == "function" then
                pcall(veh.enter, veh, seat, shell)
            end
        end
    end

    if type(veh.playPassengerAnim) == "function" then
        pcall(veh.playPassengerAnim, veh, seat, "idle", shell)
    end
    if type(veh.setCharacterPosition) == "function" then
        pcall(veh.setCharacterPosition, veh, shell, seat, "inside")
    end

    -- Transforma o offset 3D do banco do passageiro para coordenadas do mundo + elevacao Z do banco (ProjectALife DrivingProtection)
    if type(veh.getPassengerPosition) == "function" and type(veh.getScript) == "function" and Vector3f and type(Vector3f.new) == "function" then
        local position = veh:getPassengerPosition(seat, "inside")
        local script = veh:getScript()
        local model = (script and type(script.getModel) == "function" and script:getModel()) or nil
        if position and model and type(position.getOffset) == "function" and type(model.getOffset) == "function" and type(veh.getWorldPos) == "function" then
            local offset = position:getOffset()
            local base = model:getOffset()
            if offset and base then
                LivingWorldNPC._seatOriginVec = LivingWorldNPC._seatOriginVec or Vector3f.new()
                LivingWorldNPC._seatPointVec = LivingWorldNPC._seatPointVec or Vector3f.new()
                local origin = LivingWorldNPC._seatOriginVec
                local point = LivingWorldNPC._seatPointVec
                veh:getWorldPos(0, 0, 0, origin)
                veh:getWorldPos(base:x() + offset:x(), base:y() + offset:y(), base:z() + offset:z(), point)

                local seatX = veh:getX() + point:x() - origin:x()
                local seatY = veh:getY() + point:y() - origin:y()
                local seatZ = veh:getZ() + origin:z() + (point:z() - origin:z() + 1.5 * 0.48 - 0.7) / 2.44949
                local visualFloor = math.floor(tonumber(veh:getZ()) or 0)

                if type(shell.setX) == "function" then shell:setX(seatX) end
                if type(shell.setY) == "function" then shell:setY(seatY) end
                if type(shell.setZ) == "function" then shell:setZ(seatZ) end
                if type(shell.setLx) == "function" then shell:setLx(seatX) end
                if type(shell.setLy) == "function" then shell:setLy(seatY) end
                if type(shell.setLz) == "function" then shell:setLz(seatZ) end
                if type(shell.setNextX) == "function" then shell:setNextX(seatX); shell:setNextY(seatY) end
                if type(shell.setLastX) == "function" then shell:setLastX(seatX); shell:setLastY(seatY) end
                if type(shell.setLastZ) == "function" then shell:setLastZ(seatZ) end
                if type(shell.setFallTime) == "function" then shell:setFallTime(0) end
                if type(shell.setLastFallSpeed) == "function" then shell:setLastFallSpeed(0) end

                local cell = type(getCell) == "function" and getCell() or nil
                if cell and type(cell.getGridSquare) == "function" and type(shell.setCurrent) == "function" then
                    local sq = cell:getGridSquare(math.floor(seatX), math.floor(seatY), visualFloor)
                    if sq then shell:setCurrent(sq) end
                end
            end
        end
    end

    -- Alinha a direcao do olhar do passageiro com a frente do carro
    if Vector3f and type(Vector3f.new) == "function" and type(veh.getForwardVector) == "function" and type(shell.setForwardDirection) == "function" then
        LivingWorldNPC._vehFwdVec = LivingWorldNPC._vehFwdVec or Vector3f.new()
        local fwd = veh:getForwardVector(LivingWorldNPC._vehFwdVec)
        if fwd then
            pcall(shell.setForwardDirection, shell, fwd:x(), fwd:z())
        end
    end

    return true
end

function LivingWorldNPC.isLivingSurvivorShell(shell)
    if not shell then return false end
    if shell == LivingWorldNPC.elenaCharacter then return true end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(md) == "table" then
        if md.isLivingSurvivor == true or md.livingSurvivorId ~= nil then
            return true
        end
        local uid = tostring(md.ProjectALifeUID or "")
        if uid == "palife_clem_01" or uid == "palife_elena_01"
            or string.sub(uid, 1, 16) == "palife_survivor_" then
            return true
        end
    end
    return false
end

function LivingWorldNPC.isLivingSurvivorUid(uid)
    if type(uid) ~= "string" then return false end
    return uid == "palife_clem_01" or uid == "palife_elena_01"
        or string.sub(uid, 1, 16) == "palife_survivor_"
end

-- Impede o jogador de levar susto (som "ZombieSurprisedPlayer" e pico de Panico) ao chegar perto da Clementine ou companheiros!
function LivingWorldNPC.onPlayerUpdateCalmNearSurvivors(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or (type(p.isDead) == "function" and p:isDead()) then return end

    local clem = LivingWorldNPC.elenaCharacter
    if not clem or (type(clem.isDead) == "function" and clem:isDead()) then
        clem = nil
    end

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local survivorNear = false

    if clem then
        local d = (pX - clem:getX())^2 + (pY - clem:getY())^2
        if d <= 324.0 then -- 18 metros
            survivorNear = true
        end
    end

    if not survivorNear and type(LivingWorldNPC.companions) == "table" then
        for _, comp in pairs(LivingWorldNPC.companions) do
            if comp and type(comp.isDead) == "function" and not comp:isDead() then
                local d = (pX - comp:getX())^2 + (pY - comp:getY())^2
                if d <= 324.0 then
                    survivorNear = true
                    break
                end
            end
        end
    end

    if not survivorNear then return end

    -- 1. Trava o contador de zumbis visiveis e o timer de susto da engine Java para NUNCA disparar "ZombieSurprisedPlayer"!
    local bd = type(p.getBodyDamage) == "function" and p:getBodyDamage() or nil
    if bd and type(bd.setOldNumZombiesVisible) == "function" then
        bd:setOldNumZombiesVisible(1000)
    end
    if type(p.getTimeSinceLastStab) == "function" and type(p.setTimeSinceLastStab) == "function" then
        if (tonumber(p:getTimeSinceLastStab()) or 0) > 350 then
            p:setTimeSinceLastStab(350)
        end
    end

    -- 2. Corta instantaneamente qualquer som de susto no emissor do jogador
    local emitter = type(p.getEmitter) == "function" and p:getEmitter() or nil
    if emitter and type(emitter.stopSoundByName) == "function" then
        emitter:stopSoundByName("ZombieSurprisedPlayer")
    end

    -- 3. Zera o panico falso causado pela Clementine se nao houver zumbi hostil colado no jogador
    local stats = type(p.getStats) == "function" and p:getStats() or nil
    if stats and type(stats.getPanic) == "function" and type(stats.setPanic) == "function" then
        if (tonumber(stats:getPanic()) or 0) > 0 then
            stats:setPanic(0)
        end
    end
end

-- Instala hooks no ProjectALife (ActorRegistry + AIFence + Executor + VehicleRules) para impedir:
-- 1) que o ProjectALife delete/transforme a Clementine em zumbi ("ghostCulls" / "reapStray" / "untrack"),
function LivingWorldNPC.applyFriendlyFireShield(shell, cancelHitState)
    if not shell then return end
    pcall(function()
        if type(shell.setNoDamage) == "function" then shell:setNoDamage(true) end
        if type(shell.setAvoidDamage) == "function" then shell:setAvoidDamage(true) end
        if type(shell.isDead) == "function" and not shell:isDead() then
            if type(shell.getHealth) == "function" and type(shell.setHealth) == "function" then
                if (tonumber(shell:getHealth()) or 0) < 9.5 then
                    shell:setHealth(10.0)
                end
            elseif type(shell.setHealth) == "function" then
                shell:setHealth(10.0)
            end
        end
        if cancelHitState then
            if type(shell.setHitReaction) == "function" then shell:setHitReaction("") end
            if type(shell.setStaggerBack) == "function" then shell:setStaggerBack(false) end
            if type(shell.setKnockedDown) == "function" then shell:setKnockedDown(false) end
            if type(shell.setOnFloor) == "function" then shell:setOnFloor(false) end
            if type(shell.setCrawler) == "function" then shell:setCrawler(false) end
            if type(shell.setFallOnFront) == "function" then shell:setFallOnFront(false) end
            if type(shell.setHitForce) == "function" then shell:setHitForce(0.0) end
            if type(shell.setAttackedBy) == "function" then shell:setAttackedBy(nil) end
            if type(shell.setTarget) == "function" then shell:setTarget(nil) end
            if type(shell.setVariable) == "function" then
                shell:setVariable("hitreaction", "")
                shell:setVariable("HitReaction", "")
                shell:setVariable("bKnockedDown", false)
                shell:setVariable("bStaggerBack", false)
            end
        end
    end)
end

function LivingWorldNPC.onFriendlyFireHit(target, attacker)
    if not target or not LivingWorldNPC.isLivingSurvivorShell(target) then return end
    local isPlayerAttacker = false
    if attacker then
        if type(getPlayer) == "function" and attacker == getPlayer() then
            isPlayerAttacker = true
        elseif type(instanceof) == "function" and instanceof(attacker, "IsoPlayer") then
            isPlayerAttacker = true
        end
    end
    if not isPlayerAttacker then return end

    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local md = type(target.getModData) == "function" and target:getModData() or nil
    if md then
        md.lastPlayerFriendlyHitMs = nowMs
    end

    LivingWorldNPC.applyFriendlyFireShield(target, true)

    local lastWarn = (md and tonumber(md.lastFriendlyWarnMs)) or 0
    if (nowMs - lastWarn) >= 7000 then
        if md then md.lastFriendlyWarnMs = nowMs end
        local sId = (md and md.livingSurvivorId) or "survivor_clementine_01"
        if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
            LivingWorldNPC.sayOverhead("Clarice: Ei! Cuidado com essa arma, sou eu!")
        elseif sId == "survivor_kenny_01" then
            LivingWorldNPC.sayCompanionOverhead(sId, ("Frank: Ei parceiro, olha onde bate! N" .. string.char(227) .. "o acerta seu pr" .. string.char(243) .. "prio grupo!"))
        elseif sId == "survivor_glenn_01" then
            LivingWorldNPC.sayCompanionOverhead(sId, "Daniel: Opa! Cuidado com esse golpe, estou do seu lado!")
        elseif sId == "survivor_maggie_01" then
            LivingWorldNPC.sayCompanionOverhead(sId, "Hannah: Ei, cuidado! Quase me acertou!")
        elseif sId == "survivor_rick_01" then
            LivingWorldNPC.sayCompanionOverhead(sId, ("Marcus Vance: Aten" .. string.char(231, 227) .. "o na linha de fogo! Sou eu!"))
        end
    end
end

-- =========================================================================
-- PROTECAO CONTRA CARRO / ATROPELAMENTO / FOGO AMIGO / SUSTO
-- =========================================================================
function LivingWorldNPC.installVehicleProtectionHooks()
    LivingWorldNPC.guardVanillaFishingEquip()

    -- Registra nossos sobreviventes no ActorRegistry do Project A-Life para que o AIFence NUNCA os delete como "ghost/stray"!
    if ProjectALife and ProjectALife.ActorRegistry then
        local reg = ProjectALife.ActorRegistry
        reg.records = type(reg.records) == "table" and reg.records or {}
        local ourUids = {
            "palife_clem_01",
            "palife_elena_01",
            "palife_survivor_clementine_01",
            "palife_survivor_kenny_01",
            "palife_survivor_glenn_01",
            "palife_survivor_maggie_01",
            "palife_survivor_rick_01"
        }
        for _, uid in ipairs(ourUids) do
            if not reg.records[uid] then
                reg.records[uid] = {
                    uid = uid,
                    generation = 1,
                    revision = 1,
                    lifecycle = "active",
                    factionId = "alife_survivors"
                }
            else
                reg.records[uid].lifecycle = "active"
                reg.records[uid].generation = 1
            end
        end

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

    -- Impede o ProjectALife.Executor de deletar ("reapStray") nossos sobreviventes
    if ProjectALife and ProjectALife.Executor then
        local exec = ProjectALife.Executor
        if type(exec.observe) == "function" and not exec.livingGuardedObserve then
            local origObserve = exec.observe
            exec.observe = function(shell, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) then
                    return
                end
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

    if ProjectALife and ProjectALife.VehicleRules then
        local rules = ProjectALife.VehicleRules
        if type(rules.strike) == "function" and not rules.livingGuardedStrike then
            local origStrike = rules.strike
            rules.strike = function(shell, ...)
                if LivingWorldNPC.isShellSeatedInVehicle(shell) or LivingWorldNPC.isLivingSurvivorShell(shell) then
                    return false
                end
                return origStrike(shell, ...)
            end
            rules.livingGuardedStrike = true
        end
        if type(rules.contact) == "function" and not rules.livingGuardedContact then
            local origContact = rules.contact
            rules.contact = function(shell, ...)
                if LivingWorldNPC.isShellSeatedInVehicle(shell) or LivingWorldNPC.isLivingSurvivorShell(shell) then
                    return false
                end
                return origContact(shell, ...)
            end
            rules.livingGuardedContact = true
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
        if type(fence.lower) == "function" and not fence.livingGuardedLower then
            local origLower = fence.lower
            fence.lower = function(shell, ...)
                if LivingWorldNPC.isLivingSurvivorShell(shell) and not (type(shell.isDead) == "function" and shell:isDead()) then
                    return false
                end
                return origLower(shell, ...)
            end
            fence.livingGuardedLower = true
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
        if type(fence.onZombieUpdate) == "function" and not fence.livingGuardedVehicleUpdate then
            local origFenceUpdate = fence.onZombieUpdate
            if Events and Events.OnZombieUpdate and type(Events.OnZombieUpdate.Remove) == "function" then
                Events.OnZombieUpdate.Remove(origFenceUpdate)
            end
            fence.onZombieUpdate = function(shell, ...)
                if LivingWorldNPC.isShellSeatedInVehicle(shell) then
                    LivingWorldNPC.syncVehicleSeatPosition(shell)
                    return
                end
                if LivingWorldNPC.isLivingSurvivorShell(shell) then
                    fence.owned[shell] = true
                    fence.fenced[shell] = true
                    fence.rejected[shell] = nil
                end
                return origFenceUpdate(shell, ...)
            end
            fence.livingGuardedVehicleUpdate = true
            if Events and Events.OnZombieUpdate and type(Events.OnZombieUpdate.Add) == "function" then
                Events.OnZombieUpdate.Add(fence.onZombieUpdate)
            end
        end
    end

    if not LivingWorldNPC._installedDirectZombieUpdate and Events and Events.OnZombieUpdate and type(Events.OnZombieUpdate.Add) == "function" then
        LivingWorldNPC._installedDirectZombieUpdate = true
        Events.OnZombieUpdate.Add(function(shell)
            if LivingWorldNPC.isShellSeatedInVehicle(shell) then
                LivingWorldNPC.syncVehicleSeatPosition(shell)
            end
            if LivingWorldNPC.isLivingSurvivorShell(shell) then
                local cancelHit = false
                local md = type(shell.getModData) == "function" and shell:getModData() or nil
                local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
                if md and md.lastPlayerFriendlyHitMs and (nowMs - md.lastPlayerFriendlyHitMs) <= 800 then
                    cancelHit = true
                elseif type(shell.getAttackedBy) == "function" then
                    local okAtt, att = pcall(shell.getAttackedBy, shell)
                    if okAtt and att and ((type(getPlayer) == "function" and att == getPlayer()) or (type(instanceof) == "function" and instanceof(att, "IsoPlayer"))) then
                        cancelHit = true
                    end
                end
                LivingWorldNPC.applyFriendlyFireShield(shell, cancelHit)
            end
        end)
    end

    if not LivingWorldNPC._installedFriendlyFireHooks and Events then
        LivingWorldNPC._installedFriendlyFireHooks = true
        if Events.OnHitZombie and type(Events.OnHitZombie.Add) == "function" then
            Events.OnHitZombie.Add(function(zombie, character, bodyPartType, handWeapon)
                LivingWorldNPC.onFriendlyFireHit(zombie, character)
            end)
        end
        if Events.OnWeaponHitCharacter and type(Events.OnWeaponHitCharacter.Add) == "function" then
            Events.OnWeaponHitCharacter.Add(function(wielder, target, handWeapon, damage)
                LivingWorldNPC.onFriendlyFireHit(target, wielder)
            end)
        end
    end

    if not LivingWorldNPC._installedCalmPlayerUpdate and Events and Events.OnPlayerUpdate and type(Events.OnPlayerUpdate.Add) == "function" then
        LivingWorldNPC._installedCalmPlayerUpdate = true
        Events.OnPlayerUpdate.Add(LivingWorldNPC.onPlayerUpdateCalmNearSurvivors)
    end
end

function LivingWorldNPC.setCrouch(char, isCrouching)
    local crouchBool = (isCrouching == true)
    if not char or char == LivingWorldNPC.elenaCharacter then
        LivingWorldNPC.isCrouching = crouchBool
    end
    if not char or char:isDead() then return end
    pcall(function()
        local md = type(char.getModData) == "function" and char:getModData() or nil
        if type(md) == "table" then
            md.isCrouching = crouchBool
            md.ProjectALifeSneakActive = crouchBool or nil
        end
        safeSetVar(char, "ALifeSneak", crouchBool)
        safeSetVar(char, "bSneaking", crouchBool)
        safeSetVar(char, "ALifePace", "walk")
        if type(char.setSneaking) == "function" then
            char:setSneaking(crouchBool)
        end
    end)
end

function LivingWorldNPC.enterVehicle(player, clem)
    local p = player or getPlayer()
    local c = clem or LivingWorldNPC.findExistingElena()
    if not p or not c or c:isDead() then return false end

    LivingWorldNPC.installVehicleProtectionHooks()

    local veh = (type(p.getVehicle) == "function" and p:getVehicle())
        or (type(p.getNearVehicle) == "function" and p:getNearVehicle())

    if not veh and type(getCell) == "function" and getCell() then
        local cell = getCell()
        local pX, pY, pZ = math.floor(p:getX()), math.floor(p:getY()), math.floor(p:getZ() or 0)
        local bestDist = 7.0
        if type(cell.getGridSquare) == "function" then
            for dx = -6, 6 do
                for dy = -6, 6 do
                    local sq = cell:getGridSquare(pX + dx, pY + dy, pZ)
                    if sq and type(sq.getVehicleContainer) == "function" then
                        local v = sq:getVehicleContainer()
                        if v and type(v.getX) == "function" then
                            local d = math.sqrt((p:getX() - v:getX())^2 + (p:getY() - v:getY())^2)
                            if d < bestDist then
                                bestDist = d
                                veh = v
                            end
                        end
                    end
                end
            end
        end
    end

    if not veh then
        local isEn = false
        pcall(function()
            local q = LivingQuestState.getData()
            if q and q.preferredLanguage == "EN" then isEn = true end
        end)
        LivingWorldNPC.sayOverhead(isEn and "Clarice: There's no car nearby for me to get into!" or ("Clarice: N" .. string.char(227) .. "o tem nenhum carro aqui perto pra eu entrar!"))
        return false
    end

    local maxSeats = 4
    if type(veh.getMaxPassengers) == "function" then
        maxSeats = tonumber(veh:getMaxPassengers()) or 4
    end

    local freeSeat = -1
    for seat = 1, maxSeats - 1 do
        local installed = (type(veh.isSeatInstalled) ~= "function") or (veh:isSeatInstalled(seat) == true)
        local occupant = (type(veh.getCharacter) == "function") and veh:getCharacter(seat) or nil
        if installed and (not occupant or occupant == c) then
            freeSeat = seat
            break
        end
    end

    if freeSeat == -1 then
        freeSeat = 1
    end

    LivingWorldNPC.stopMove(c)
    LivingWorldNPC.safeSetHandItems(c, nil, nil)

    if type(c.clearVariable) == "function" then
        c:clearVariable("ALifeDrivingSeated")
        c:clearVariable("ALifeDrivingAnimDone")
    end
    safeCall(c, "setBumpDone", true)
    safeSetVar(c, "BumpDone", true)
    safeSetVar(c, "BumpAnimFinished", true)
    safeCall(c, "setBumpType", "")

    local md = type(c.getModData) == "function" and c:getModData() or nil
    if md then
        md.inVehicle = true
        md.vehicleSeat = freeSeat
        md.vehicleRef = veh
        md.vehicleId = type(veh.getId) == "function" and veh:getId() or nil
        md.anchorX = nil
        md.anchorY = nil
        md.anchorZ = nil
    end

    if c == LivingWorldNPC.elenaCharacter then
        LivingWorldNPC.inVehicle = true
        LivingWorldNPC.vehicleRef = veh
        LivingWorldNPC.vehicleSeat = freeSeat
    end

    LivingWorldNPC.syncVehicleSeatPosition(c, veh, freeSeat)
    LivingWorldNPC.setOrder("NoCarro")
    return true
end

function LivingWorldNPC.exitVehicle(player, clem)
    local p = player or getPlayer()
    local c = clem or LivingWorldNPC.findExistingElena()
    if not c or c:isDead() then return false end

    local md = type(c.getModData) == "function" and c:getModData() or nil
    local seat = (md and tonumber(md.vehicleSeat)) or tonumber(LivingWorldNPC.vehicleSeat) or 1
    local veh = (md and md.vehicleRef)
        or LivingWorldNPC.vehicleRef
        or (type(p and p.getVehicle) == "function" and p:getVehicle())
        or (type(c.getVehicle) == "function" and c:getVehicle())

    local outX, outY, outZ = nil, nil, nil
    if veh then
        -- Calcula a posicao exata do lado de fora da porta do passageiro (ProjectALife DrivingEntry.entrance)
        if type(veh.getPassengerPosition) == "function" and type(veh.getPassengerPositionWorldPos) == "function" and Vector3f and type(Vector3f.new) == "function" then
            local outPos = veh:getPassengerPosition(seat, "outside")
            if outPos then
                local wp = veh:getPassengerPositionWorldPos(outPos, Vector3f.new())
                if wp then
                    outX = wp:x()
                    outY = wp:y()
                    outZ = math.floor(tonumber(veh:getZ()) or 0)
                end
            end
        end

        if type(veh.exitRSync) == "function" then
            pcall(veh.exitRSync, veh, c)
        elseif type(veh.exit) == "function" then
            pcall(veh.exit, veh, c)
        end
    end

    if md then
        md.inVehicle = false
        md.vehicleSeat = nil
        md.vehicleRef = nil
        md.vehicleId = nil
    end

    if c == LivingWorldNPC.elenaCharacter then
        LivingWorldNPC.inVehicle = false
        LivingWorldNPC.vehicleRef = nil
        LivingWorldNPC.vehicleSeat = nil
    end

    if type(c.clearVariable) == "function" then
        c:clearVariable("ALifeDrivingSeated")
        c:clearVariable("ALifeDrivingAnimDone")
    else
        safeSetVar(c, "ALifeDrivingSeated", false)
    end
    safeCall(c, "setBumpDone", true)
    safeSetVar(c, "BumpDone", true)
    safeSetVar(c, "BumpAnimFinished", true)
    safeCall(c, "setBumpType", "")

    local targetX = outX or (p and p:getX()) or (veh and veh:getX()) or c:getX()
    local targetY = outY or (p and p:getY()) or (veh and veh:getY()) or c:getY()
    local targetZ = outZ or math.floor(tonumber((p and p:getZ()) or (veh and veh:getZ()) or c:getZ()) or 0)

    local cell = type(getCell) == "function" and getCell() or nil
    local safeSq = nil
    if outX and outY and cell then
        local doorSq = cell:getGridSquare(math.floor(outX), math.floor(outY), targetZ)
        if doorSq and LivingWorldNPC.isStandableSquare(doorSq) then
            safeSq = doorSq
        end
    end
    if not safeSq and cell then
        local offsets = { { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }, { 2, 2 }, { -2, 2 }, { 2, -2 }, { -2, -2 } }
        for _, off in ipairs(offsets) do
            local sq = cell:getGridSquare(math.floor(targetX + off[1]), math.floor(targetY + off[2]), targetZ)
            if sq and LivingWorldNPC.isStandableSquare(sq) and (not type(sq.getVehicleContainer) == "function" or not sq:getVehicleContainer()) then
                safeSq = sq
                break
            end
        end
    end

    if safeSq then
        LivingWorldNPC.moveCharacterInstant(c, safeSq:getX() + 0.5, safeSq:getY() + 0.5, safeSq:getZ())
    else
        LivingWorldNPC.moveCharacterInstant(c, targetX + 1.5, targetY + 1.5, targetZ)
    end

    safeCall(c, "setCollidable", true)
    safeCall(c, "setSolid", true)
    LivingWorldNPC.equipWeaponIfAvailable(c)
    LivingWorldNPC.maintainHumanPosture(c, false, false)

    LivingWorldNPC.setOrder("Seguindo", true)
    return true
end

function LivingWorldNPC.equipWeaponIfAvailable(shell)
    if not shell or shell:isDead() then return end
    pcall(function()
        local inv = type(shell.getInventory) == "function" and shell:getInventory() or nil
        if not inv then return end

        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        local weapon = nil
        local wCat = "melee1h"
        local wArms = "melee"
        local wGrip = "1hand"
        local isTwoHand = false
        local isFirearm = false

        local rifle = inv:FindAndReturn("Base.Shotgun")
            or inv:FindAndReturn("Base.DoubleBarrelShotgun")
            or inv:FindAndReturn("Base.AssaultRifle")
            or inv:FindAndReturn("Base.HuntingRifle")
            or inv:FindAndReturn("Base.VarmintRifle")
        local handgun = inv:FindAndReturn("Base.Revolver_Long")
            or inv:FindAndReturn("Base.Pistol")
            or inv:FindAndReturn("Base.Pistol2")
            or inv:FindAndReturn("Base.Pistol3")
            or inv:FindAndReturn("Base.Revolver")
        local melee2h = inv:FindAndReturn("Base.Crowbar")
            or inv:FindAndReturn("Base.BaseballBat")
            or inv:FindAndReturn("Base.Axe")
            or inv:FindAndReturn("Base.WoodAxe")
        local knife = inv:FindAndReturn("Base.HuntingKnife")
            or inv:FindAndReturn("Base.KitchenKnife")
        local melee1h = inv:FindAndReturn("Base.BallPeenHammer")
            or inv:FindAndReturn("Base.Hammer")
            or inv:FindAndReturn("Base.Wrench")
            or inv:FindAndReturn("Base.LugWrench")
            or inv:FindAndReturn("Base.Nightstick")

        if rifle then
            weapon = rifle
            wCat = "rifle"
            wArms = "longarm"
            wGrip = "2hand"
            isTwoHand = true
            isFirearm = true
        elseif handgun then
            weapon = handgun
            wCat = "handgun"
            wArms = "sidearm"
            wGrip = "1hand"
            isTwoHand = false
            isFirearm = true
        elseif melee2h then
            weapon = melee2h
            wCat = "melee2h"
            wArms = "melee"
            wGrip = "2hand"
            isTwoHand = true
            isFirearm = false
        elseif melee1h then
            weapon = melee1h
            wCat = "melee1h"
            wArms = "melee"
            wGrip = "1hand"
            isTwoHand = false
            isFirearm = false
        elseif knife then
            weapon = knife
            wCat = "knife"
            wArms = "melee"
            wGrip = "1hand"
            isTwoHand = false
            isFirearm = false
        end

        if weapon then
            local wantSec = isTwoHand and weapon or nil
            LivingWorldNPC.safeSetHandItems(shell, weapon, wantSec)
            if type(md) == "table" then
                md.weaponHeld = true
                md.weaponCategory = wCat
                md.weaponArms = wArms
                md.weaponGrip = wGrip
                md.weaponIsFirearm = isFirearm
                md.ProjectALifeWeaponHeld = true
                md.ProjectALifeArms = wArms
                md.ProjectALifeGrip = wGrip
            end
            safeSetVar(shell, "ALifeWeaponHeld", true)
            safeSetVar(shell, "ALifeArms", wArms)
            safeSetVar(shell, "ALifeGrip", wGrip)
            safeSetVar(shell, "ALifeReadyCarry", true)
        end
    end)
end

-- Dispara o movimento visual 3D real de ataque (golpe corpo-a-corpo ou disparo de arma de fogo)
function LivingWorldNPC.triggerCombatAttackAnimation(shell)
    if not shell or shell:isDead() then return false end
    LivingWorldNPC.equipWeaponIfAvailable(shell)

    local md = type(shell.getModData) == "function" and shell:getModData() or {}
    local wCat = md.weaponCategory or "melee1h"
    local swingIdx = ((tonumber(md.swingCycleIdx) or 0) % 3) + 1
    md.swingCycleIdx = swingIdx
    md.inCombatStance = true

    local bumpType = "ALifeAttackMelee"
    local presetId = "combat_melee"
    local durationMs = 880
    local soundName = "HammerHit"

    if wCat == "rifle" then
        bumpType = "ALifeLongarmDischarge"
        presetId = "combat_rifle"
        durationMs = 920
        soundName = "ShotgunShoot"
    elseif wCat == "handgun" then
        bumpType = "ALifeSidearmDischarge"
        presetId = "combat_handgun"
        durationMs = 820
        soundName = "PistolShoot"
    elseif wCat == "melee2h" then
        if swingIdx % 2 == 0 then
            bumpType = "ALifeAttack2HB"
            presetId = "combat_2h_b"
        else
            bumpType = "ALifeAttack2HA"
            presetId = "combat_2h_a"
        end
        durationMs = 950
        soundName = "BaseballBatHit"
    elseif wCat == "knife" then
        bumpType = "ALifeBladeThrust"
        presetId = "combat_knife"
        durationMs = 800
        soundName = "HuntingKnifeHit"
    else
        if swingIdx == 2 then
            bumpType = "ALifeAttack1HB"
            presetId = "combat_1h_b"
        elseif swingIdx == 3 then
            bumpType = "ALifeAttack1HC"
            presetId = "combat_1h_c"
        else
            bumpType = "ALifeAttackMelee"
            presetId = "combat_melee"
        end
        durationMs = 880
        soundName = "HammerHit"
    end

    safeSetVar(shell, "Attack", true)
    safeSetVar(shell, "AttackStarted", true)
    safeSetVar(shell, "ALifeAimWalk", true)
    LivingWorldNPC.playVisualAnimation(shell, bumpType, presetId, durationMs)

    pcall(function()
        local emitter = type(shell.getEmitter) == "function" and shell:getEmitter() or nil
        if emitter and type(emitter.playSound) == "function" then
            emitter:playSound(soundName)
        end
    end)

    return true
end

function LivingWorldNPC.tickCombat(shell, p)
    if not shell or shell:isDead() or not p or p:isDead() then return end

    LivingWorldNPC.equipWeaponIfAvailable(shell)
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if md then md.inCombatStance = true end

    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    -- Enquanto a animacao visual do golpe/tiro estiver rodando, mantem o personagem parado executando o golpe!
    if md and md.animUntilMs and nowMs < md.animUntilMs then
        return
    end

    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local cell = getCell()
    if not cell then return end

    local zList = cell:getZombieList()
    local nearestZ = nil
    local minDist = 10.5

    if zList then
        for i = 0, zList:size() - 1 do
            local z = zList:get(i)
            if z and not z:isDead() and z ~= shell then
                local zMd = type(z.getModData) == "function" and z:getModData() or nil
                if not zMd or not zMd.isLivingSurvivor then
                    local d = math.sqrt((cX - z:getX())^2 + (cY - z:getY())^2)
                    local dZ = math.abs((cZ or 0) - (z:getZ() or 0))
                    if d < minDist and dZ < 1.0 then
                        minDist = d
                        nearestZ = z
                    end
                end
            end
        end
    end

    local isFirearm = (md and md.weaponIsFirearm == true) or false
    local attackRange = isFirearm and 7.2 or 1.65

    if nearestZ then
        if minDist > attackRange then
            LivingWorldNPC.issueMove(shell, nearestZ:getX(), nearestZ:getY(), nearestZ:getZ(), true)
            pcall(function() shell:faceThisObject(nearestZ) end)
        else
            LivingWorldNPC.stopMove(shell)
            pcall(function() shell:faceThisObject(nearestZ) end)

            local lastAtk = (md and tonumber(md.lastAttackTime)) or LivingWorldNPC.lastAttackTime or 0
            if nowMs - lastAtk > 1050 then
                if md then md.lastAttackTime = nowMs end
                LivingWorldNPC.lastAttackTime = nowMs
                LivingWorldNPC.isCombatAttacking = true

                LivingWorldNPC.triggerCombatAttackAnimation(shell)

                pcall(function()
                    nearestZ:setHitReaction("HitReaction")
                    nearestZ:setStaggerBack(true)
                    if type(nearestZ.setBumpFall) == "function" then nearestZ:setBumpFall(false) end
                    if type(nearestZ.setBumpType) == "function" then nearestZ:setBumpType("left") end

                    local curHp = nearestZ:getHealth()
                    local dmg = isFirearm and 1.15 or 0.65
                    local isEn = false
                    pcall(function()
                        local q = LivingQuestState.getData()
                        if q and q.preferredLanguage == "EN" then isEn = true end
                    end)

                    local sName = (md and md.livingSurvivorName) or "Clarice"
                    local sId = (md and md.livingSurvivorId) or "survivor_clementine_01"

                    if curHp <= (dmg + 0.1) then
                        nearestZ:Kill(shell)
                        if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
                            LivingWorldNPC.sayOverhead(isEn and "Clarice: Got one! Knocked it down!" or "Clarice: Derrubei um monstro! Cuidado com os outros!")
                        else
                            LivingWorldNPC.sayCompanionOverhead(sId, sName .. ": Menos um infectado! Cuidado na retaguarda!")
                        end
                    else
                        nearestZ:setHealth(curHp - dmg)
                    end
                end)

                LivingWorldNPC.isCombatAttacking = false
            end
        end
    else
        LivingWorldNPC.stepFollowTowardPlayer(shell, p, 2.4, false, 1)
    end
end

function LivingWorldNPC.orderScavengeSupplies(clem, player)
    local p = player or getPlayer()
    local c = clem or LivingWorldNPC.findExistingElena()
    if not c or c:isDead() or not p then return false end

    local cell = getCell()
    if not cell then return false end

    local cX = math.floor(c:getX())
    local cY = math.floor(c:getY())
    local cZ = math.floor(c:getZ())

    local bestCont = nil
    local bestSq = nil
    local bestDist = 10.0

    for dx = -8, 8 do
        for dy = -8, 8 do
            local sq = cell:getGridSquare(cX + dx, cY + dy, cZ)
            if sq then
                local objs = sq:getObjects()
                if objs and type(objs.size) == "function" then
                    for i = 0, objs:size() - 1 do
                        local obj = objs:get(i)
                        if obj and type(obj.getContainer) == "function" then
                            local cont = obj:getContainer()
                            if cont and not cont:isEmpty() then
                                local cType = tostring(cont:getType() or ""):lower()
                                if string.find(cType, "cupboard") or string.find(cType, "counter")
                                    or string.find(cType, "shelves") or string.find(cType, "fridge")
                                    or string.find(cType, "wardrobe") or string.find(cType, "medicine")
                                    or string.find(cType, "crate") or string.find(cType, "cabinet") then
                                    local d = math.sqrt(dx * dx + dy * dy)
                                    if d < bestDist then
                                        bestDist = d
                                        bestCont = cont
                                        bestSq = sq
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    local isEn = false
    pcall(function()
        local q = LivingQuestState.getData()
        if q and q.preferredLanguage == "EN" then isEn = true end
    end)

    if not bestCont or not bestSq then
        LivingWorldNPC.playVisualAnimation(c, "ALifeSearchMid", "search_mid", 1400)
        LivingWorldNPC.sayOverhead(isEn and "Clarice: I looked around, but I don't see any cabinets or supplies nearby..." or ("Clarice: Dei uma olhada em volta, mas n" .. string.char(227) .. "o vi arm" .. string.char(225) .. "rios ou suprimentos por perto..."))
        return false
    end

    LivingWorldNPC.scavengeTargetContainer = bestCont
    LivingWorldNPC.scavengeTargetSquare = bestSq
    LivingWorldNPC.isScavenging = true
    local md = type(c.getModData) == "function" and c:getModData() or nil
    if md then md.scavengeAnimStarted = false end
    LivingWorldNPC.setOrder("Vasculhar")
    LivingWorldNPC.sayOverhead(isEn and "Clarice: I see a cabinet over there! Let me check if there's anything useful for us!" or ("Clarice: Vi um arm" .. string.char(225) .. "rio ali! Deixa eu ver se acho alguma coisa " .. string.char(250) .. "til pra gente!"))
    LivingWorldNPC.issueMove(c, bestSq:getX() + 0.5, bestSq:getY() + 0.5, bestSq:getZ(), false)
    return true
end

function LivingWorldNPC.tickScavenge(clem, p)
    if not clem or clem:isDead() or not p then return end
    local sq = LivingWorldNPC.scavengeTargetSquare
    local cont = LivingWorldNPC.scavengeTargetContainer

    if not sq or not cont then
        LivingWorldNPC.isScavenging = false
        LivingWorldNPC.setOrder("Seguindo", true)
        return
    end

    local md = type(clem.getModData) == "function" and clem:getModData() or nil
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)

    local distSq = math.sqrt((clem:getX() - (sq:getX() + 0.5))^2 + (clem:getY() - (sq:getY() + 0.5))^2)
    if distSq > 1.55 then
        LivingWorldNPC.stepFollowTowardPlayer(clem, {
            getX = function() return sq:getX() + 0.5 end,
            getY = function() return sq:getY() + 0.5 end,
            getZ = function() return sq:getZ() end
        }, 1.2, false, 1)
    else
        if md and not md.scavengeAnimStarted then
            md.scavengeAnimStarted = true
            LivingWorldNPC.stopMove(clem)
            LivingWorldNPC.playVisualAnimation(clem, "ALifeSearchMid", "search_mid", 1600)
            return
        end

        if md and md.animUntilMs and nowMs < md.animUntilMs then
            return
        end

        if md then md.scavengeAnimStarted = false end
        LivingWorldNPC.stopMove(clem)
        local items = cont:getItems()
        local foundName = nil
        local itemToTake = nil

        if items and type(items.size) == "function" then
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it then
                    local cat = tostring(it:getCategory() or ""):lower()
                    local fullType = tostring(it:getFullType() or ""):lower()
                    if cat == "food" or string.find(fullType, "water") or string.find(fullType, "bandage")
                        or string.find(fullType, "pill") or string.find(fullType, "bullet") then
                        itemToTake = it
                        foundName = it:getName() or "suprimento"
                        break
                    end
                end
            end
        end

        local cInv = clem:getInventory()
        local isEn = false
        pcall(function()
            local q = LivingQuestState.getData()
            if q and q.preferredLanguage == "EN" then isEn = true end
        end)

        if itemToTake and cInv then
            pcall(function()
                cont:Remove(itemToTake)
                cInv:AddItem(itemToTake)
            end)
            LivingWorldNPC.sayOverhead(isEn and ("Clarice: Found something: " .. tostring(foundName) .. "! Put it in my schoolbag for us!") or ("Clarice: Consegui achar: " .. tostring(foundName) .. "! Guardei na minha mochila pra gente!"))
        else
            LivingWorldNPC.sayOverhead(isEn and "Clarice: The cabinet was empty... but I'll keep my eyes open!" or ("Clarice: O arm" .. string.char(225) .. "rio estava vazio... mas vou ficar atenta!"))
        end

        LivingWorldNPC.isScavenging = false
        LivingWorldNPC.scavengeTargetContainer = nil
        LivingWorldNPC.scavengeTargetSquare = nil
        LivingWorldNPC.setOrder("Seguindo", true)
    end
end

-- Define ordem tatica (Seguindo, NoCarro, Aguardando, Escondida, Combate, Furtivo, Silencio, Vasculhar, Patrulhar)
function LivingWorldNPC.setOrder(orderName, forceAllowFollow)
    local s = LivingSurvivorData.getOrCreateMock()
    local clem = LivingWorldNPC.findExistingElena()
    local p = getPlayer()
    local isEn = false
    pcall(function()
        local q = LivingQuestState.getData()
        if q and q.preferredLanguage == "EN" then isEn = true end
    end)

    -- REGRA DE PROXIMIDADE: A Clementine SO aceita ME SIGA ("Seguindo") se o jogador estiver PERTO dela (<= 10 blocos)!
    if orderName == "Seguindo" and not forceAllowFollow then
        local canFollow, dist = LivingWorldNPC.canClementineFollowPlayer(p)
        if not canFollow then
            if clem and not clem:isDead() then
                LivingWorldNPC.stopMove(clem)
                LivingWorldNPC.playVisualAnimation(clem, "ALifeNoThanks", "no_thanks", 1100)
                LivingWorldNPC.sayOverhead(
                    isEn and "Clarice: You're too far away from me! Come closer to me first so I can follow you safely!"
                    or ("Clarice: Voc" .. string.char(234) .. " est" .. string.char(225) .. " muito longe de mim! Chegue mais perto de mim primeiro para eu poder te seguir!")
                )
            end
            if p then
                LivingPlayerSay(p, isEn
                    and "Clarice is too far away to follow you right now! Get closer to her first."
                    or ("A Clarice est" .. string.char(225) .. " longe demais para te seguir (" .. tostring(math.floor(dist)) .. "m)! Chegue mais perto dela primeiro."))
            end
            return false
        end
    end

    s.state.currentOrder = orderName
    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
        LivingQuestState.syncSurvivorToSave(s)
    end

    if orderName == "Seguindo" then
        if LivingWorldNPC.inVehicle then
            LivingWorldNPC.exitVehicle(p, clem)
        end
        if clem and type(clem.getModData) == "function" then
            local md = clem:getModData()
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
                md.stuckTicks = 0
                md.inCombatStance = false
            end
        end
        LivingWorldNPC.isCrouching = false
        LivingWorldNPC.quietMode = false
        if clem then
            LivingWorldNPC.setCrouch(clem, false)
            if p then
                local dist = math.sqrt((p:getX() - clem:getX())^2 + (p:getY() - clem:getY())^2)
                if type(clem.faceThisObject) == "function" then
                    pcall(clem.faceThisObject, clem, p)
                end
                if dist > 2.2 then
                    -- Caminha ou corre ate o jogador (SEM TELETRANSPORTAR!)
                    LivingWorldNPC.issueMove(clem, p:getX(), p:getY(), p:getZ(), dist > 5.2)
                else
                    LivingWorldNPC.playVisualAnimation(clem, "ALifeAgreeNod", "yes", 650)
                end
            end
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: Okay! I'll walk right behind you, following closely!" or ("Clarice: T" .. string.char(225) .. " bom! Vou andando bem pertinho atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!"))
        return true
    elseif orderName == "NoCarro" then
        LivingWorldNPC.sayOverhead(isEn and "Clarice: I'm in the car! Can I look out the window? Ready when you are!" or ("Clarice: Entrei no carro! Posso olhar pela janela? T" .. string.char(244) .. " pronta!"))
    elseif orderName == "Escondida" then
        if clem then
            LivingWorldNPC.stopMove(clem)
            if type(clem.getModData) == "function" then
                local md = clem:getModData()
                if md then
                    md.anchorX = clem:getX()
                    md.anchorY = clem:getY()
                    md.anchorZ = clem:getZ()
                    md.inCombatStance = false
                end
            end
            if p and type(clem.faceThisObject) == "function" then
                pcall(clem.faceThisObject, clem, p)
            end
            LivingWorldNPC.setCrouch(clem, true)
            LivingWorldNPC.playVisualAnimation(clem, "ALifeReadyKneel", "ready_kneel", 950)
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: I'll stay hidden with the walkie-talkie on 102.2 MHz! Call me on the radio!" or ("Clarice: Vou ficar bem escondida aqui com o walkie-talkie na 102.2 MHz! Me chama pelo r" .. string.char(225) .. "dio!"))
    elseif orderName == "Aguardando" then
        if clem then
            LivingWorldNPC.stopMove(clem)
            LivingWorldNPC.setCrouch(clem, false)
            if type(clem.getModData) == "function" then
                local md = clem:getModData()
                if md then
                    md.anchorX = clem:getX()
                    md.anchorY = clem:getY()
                    md.anchorZ = clem:getZ()
                    md.inCombatStance = false
                end
            end
            if p and type(clem.faceThisObject) == "function" then
                pcall(clem.faceThisObject, clem, p)
            end
            LivingWorldNPC.playVisualAnimation(clem, "ALifeAgreeNod", "yes", 650)
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: Okay, I'll wait quietly right here until you come back." or ("Clarice: Vou esperar quietinha aqui at" .. string.char(233) .. " voc" .. string.char(234) .. " voltar."))
    elseif orderName == "Combate" then
        if clem and type(clem.getModData) == "function" then
            local md = clem:getModData()
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
                md.inCombatStance = true
            end
        end
        if clem then
            LivingWorldNPC.setCrouch(clem, false)
            LivingWorldNPC.equipWeaponIfAvailable(clem)
            LivingWorldNPC.triggerCombatAttackAnimation(clem)
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: Hold on, I'll help you fight! Watch out for those walkers!" or "Clarice: Segura firme, vou te ajudar a lutar! Cuidado com os monstros!")
    elseif orderName == "Furtivo" then
        if clem and type(clem.getModData) == "function" then
            local md = clem:getModData()
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
        end
        LivingWorldNPC.setCrouch(clem, true)
        if clem and not LivingWorldNPC.isMoving then
            LivingWorldNPC.playVisualAnimation(clem, "ALifeReadyKneel", "ready_kneel", 800)
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: *whispering, crouching* Shh... I'll stay low and move silently..." or ("Clarice: *abaixada em sil" .. string.char(234) .. "ncio* Shh... vou andar bem abaixadinha..."))
    elseif orderName == "Silencio" then
        if clem and type(clem.getModData) == "function" then
            local md = clem:getModData()
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
        end
        LivingWorldNPC.quietMode = true
        LivingWorldNPC.sayOverhead(isEn and "Clarice: *whispering* ...got it, total silence." or ("Clarice: *sussurrando* ...t" .. string.char(225) .. " bom, sil" .. string.char(234) .. "ncio absoluto."))
    elseif orderName == "Vasculhar" then
        LivingWorldNPC.sayOverhead(isEn and "Clarice: I'll look around for supplies, food and water!" or ("Clarice: Vou dar uma olhada se acho comida ou rem" .. string.char(233) .. "dios por aqui!"))
    elseif orderName == "Patrulhar" then
        if clem then
            LivingWorldNPC.equipWeaponIfAvailable(clem)
            LivingWorldNPC.playVisualAnimation(clem, "ALifeSearchMid", "search_mid", 1100)
        end
        LivingWorldNPC.sayOverhead(isEn and "Clarice: I'll keep watch for any walkers!" or "Clarice: Vou ficar olhando se vem algum monstro!")
    end
    return true
end

-- Acao de Curativo Simples no Jogador (feita por Clementine, Maggie, Kenny, Glenn ou Rick com animacao ALifeBandage!)
function LivingWorldNPC.findSurvivorChar(survivorId)
    if not survivorId or survivorId == "survivor_clementine_01" or survivorId == "survivor_elena_01" then
        return LivingWorldNPC.findExistingElena()
    end
    return LivingWorldNPC.findExistingCompanion(survivorId)
end

function LivingWorldNPC.performFirstAid(player, healerSurvivorId)
    local p = player or getPlayer()
    if not p then return end

    local sId = healerSurvivorId or "survivor_clementine_01"
    local healer = LivingWorldNPC.findSurvivorChar(sId)
    if not healer or healer:isDead() then
        return
    end

    LivingWorldNPC.stopMove(healer)
    if type(healer.faceThisObject) == "function" then
        pcall(healer.faceThisObject, healer, p)
    end
    LivingWorldNPC.playVisualAnimation(healer, "ALifeBandage", "heal_bandage", 2200)

    local bodyDamage = type(p.getBodyDamage) == "function" and p:getBodyDamage() or nil
    if not bodyDamage or type(bodyDamage.getBodyParts) ~= "function" then return end

    local treated = 0
    local parts = bodyDamage:getBodyParts()
    if parts and type(parts.size) == "function" and type(parts.get) == "function" then
        for i = 0, parts:size() - 1 do
            local part = parts:get(i)
            if part then
                local isBleed = type(part.bleeding) == "function" and part:bleeding() == true
                local isCutOrScratch = (type(part.isCut) == "function" and part:isCut() == true)
                    or (type(part.scratched) == "function" and part:scratched() == true)
                    or (type(part.deepWounded) == "function" and part:deepWounded() == true)
                local isBandaged = type(part.bandaged) == "function" and part:bandaged() == true

                if isBleed then
                    if type(part.setBleeding) == "function" then part:setBleeding(false) end
                    if type(part.setBandaged) == "function" then part:setBandaged(true, 12, true, "Base.Bandage") end
                    treated = treated + 1
                elseif isCutOrScratch and not isBandaged then
                    if type(part.setBandaged) == "function" then part:setBandaged(true, 12, true, "Base.Bandage") end
                    treated = treated + 1
                end
            end
        end
    end

    local s = LivingSurvivorData.getOrCreateSurvivor(sId)
    if s and s.trust then
        s.trust.playerLevel = math.min(100, (tonumber(s.trust.playerLevel) or 55) + 5)
    end
    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
        LivingQuestState.syncSurvivorToSave(s)
    end

    local sName = (s and s.fullname) or "Clarice"
    if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
        if treated > 0 then
            LivingWorldNPC.sayOverhead(("Clarice: Minha m" .. string.char(227) .. "e me ensinou a p" .. string.char(244) .. "r curativo! Pronto, por favor toma cuidado!"))
        else
            LivingWorldNPC.sayOverhead(("Clarice: Ufa, voc" .. string.char(234) .. " n" .. string.char(227) .. "o est" .. string.char(225) .. " sangrando agora! N" .. string.char(227) .. "o me d" .. string.char(225) .. " um susto desses..."))
        end
    else
        if treated > 0 then
            LivingWorldNPC.sayCompanionOverhead(sId, sName .. (": Pronto, enfaixei seus ferimentos! Tome mais cuidado com os infectados!"))
        else
            LivingWorldNPC.sayCompanionOverhead(sId, sName .. (": Voc" .. string.char(234) .. " n" .. string.char(227) .. "o tem ferimentos abertos agora, estamos prontos para seguir!"))
        end
    end
end

-- Monitora dano real recebido de zumbis (reduzindo a Vida do personagem!) e evolucao natural de Fome e Sede
function LivingWorldNPC.tickSurvivorNeedsAndDamage(shell, survivor, p)
    if not shell or shell:isDead() or not survivor then return end
    survivor.needs = survivor.needs or { hunger = 35, thirst = 30, fatigue = 30, health = 95 }
    survivor.state = survivor.state or { currentOrder = "Aguardando" }

    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)

    -- 1. Verifica se algum zumbi hostil esta mordendo/arranhando o personagem de perto (<= 1.15m)
    if not LivingWorldNPC.inVehicle then
        local lastHit = (md and tonumber(md.lastDamageTakenMs)) or 0
        if nowMs - lastHit > 4500 then
            local cell = type(getCell) == "function" and getCell() or nil
            local zList = cell and type(cell.getZombieList) == "function" and cell:getZombieList() or nil
            if zList then
                local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
                local attackerZ = nil
                for i = 0, zList:size() - 1 do
                    local z = zList:get(i)
                    if z and not z:isDead() and z ~= shell then
                        local zMd = type(z.getModData) == "function" and z:getModData() or nil
                        if not zMd or not zMd.isLivingSurvivor then
                            local dZ = math.abs((cZ or 0) - (z:getZ() or 0))
                            if dZ < 0.8 then
                                local d = math.sqrt((cX - z:getX())^2 + (cY - z:getY())^2)
                                if d <= 1.12 then
                                    attackerZ = z
                                    break
                                end
                            end
                        end
                    end
                end

                if attackerZ then
                    if md then md.lastDamageTakenMs = nowMs end
                    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
                    if qData then qData.needsInitialized = true end

                    local curHp = tonumber(survivor.needs.health) or 92
                    local newHp = math.max(12, curHp - 11)
                    survivor.needs.health = newHp
                    survivor.state.isInjured = true

                    -- Mantem o shell vivo na engine para nao virar cadaver zumbi enquanto a Vida real do sobrevivente cai
                    if type(shell.setHealth) == "function" then
                        pcall(shell.setHealth, shell, 2.5)
                    end

                    local sId = survivor.id or "survivor_clementine_01"
                    local sName = survivor.fullname or "Clarice"
                    if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
                        LivingWorldNPC.sayOverhead(("Clarice: Ai!! Um monstro me machucou! Minha vida caiu para ") .. tostring(newHp) .. ("%, me ajuda com um curativo!"))
                    else
                        LivingWorldNPC.sayCompanionOverhead(sId, sName .. (": Fui ferido por um infectado! (Vida: ") .. tostring(newHp) .. ("%) Preciso de um curativo!"))
                    end

                    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
                        LivingQuestState.syncSurvivorToSave(survivor)
                    end
                    if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then
                        LivingInventoryUI.refreshIfVisible()
                    end
                end
            end
        end
    end

    -- 2. Evolucao gradual de Fome e Sede a cada hora do mundo no jogo
    local curWorldHour = (LivingQuestState and LivingQuestState.getWorldHours and LivingQuestState.getWorldHours()) or 0
    if md then
        if not md.lastNeedsHour then
            md.lastNeedsHour = curWorldHour
        elseif (curWorldHour - md.lastNeedsHour) >= 1.0 then
            local elapsedH = math.min(6, math.floor(curWorldHour - md.lastNeedsHour))
            md.lastNeedsHour = curWorldHour
            local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
            if qData then qData.needsInitialized = true end

            survivor.needs.hunger = math.min(96, (tonumber(survivor.needs.hunger) or 35) + (elapsedH * 2))
            survivor.needs.thirst = math.min(96, (tonumber(survivor.needs.thirst) or 30) + (elapsedH * 3))

            if survivor.needs.hunger >= 88 or survivor.needs.thirst >= 88 then
                survivor.needs.health = math.max(18, (tonumber(survivor.needs.health) or 90) - 2)
            end

            if LivingQuestState and LivingQuestState.syncSurvivorToSave then
                LivingQuestState.syncSurvivorToSave(survivor)
            end
            if LivingInventoryUI and LivingInventoryUI.refreshIfVisible then
                LivingInventoryUI.refreshIfVisible()
            end
        end
    end
end

-- Auxiliar: Equipa o primeiro item valido de uma lista de candidatos no ItemVisuals (usado p/ corpos de cena)
local function addFirstValidWornItem(worn, candidateList)
    if not worn or type(instanceItem) ~= "function" then return false end
    for _, itemType in ipairs(candidateList) do
        local ok, it = pcall(instanceItem, itemType)
        if ok and it and type(it.getVisual) == "function" then
            local iv = it:getVisual()
            if iv and type(iv.setInventoryItem) == "function" then
                iv:setInventoryItem(it)
                worn:add(iv)
                return true
            end
        end
    end
    return false
end

-- Perfis 100% FIXOS de Aparencia Humana Limpa (Sem feridas/sangue de zumbi!) e Roupas com Cores Travadas
local FIXED_APPEARANCE_PROFILES = {
    survivor_clementine_01 = {
        name = "Clarice",
        isFemale = true,
        skinIndex = 1,
        skinTexture = "FemaleBody02",
        hairModel = "Ponytail",
        beardModel = "",
        hairColor = { 0.14, 0.09, 0.06 },
        outfit = {
            { items = { "Base.Hat_BaseballCapBlue", "Base.Hat_BaseballCap" }, tint = { 0.16, 0.36, 0.74 } },
            { items = { "Base.Tshirt_WhiteLongSleeveTINT", "Base.Shirt_Denim", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = { 0.88, 0.90, 0.95 } },
            { items = { "Base.Trousers_Denim", "Base.Shorts_LongDenim" }, tint = { 0.22, 0.34, 0.54 } },
            { items = { "Base.Socks_Ankle" }, tint = { 0.90, 0.90, 0.90 } },
            { items = { "Base.Shoes_BlueTrainers", "Base.Shoes_TrainerTINT" }, tint = { 0.18, 0.34, 0.68 } },
            { items = { "Base.Bag_Schoolbag" }, tint = { 0.48, 0.28, 0.18 } }
        }
    },
    survivor_kenny_01 = {
        name = "Frank",
        isFemale = false,
        skinIndex = 1,
        skinTexture = "MaleBody02",
        hairModel = "Fabian",
        beardModel = "Long",
        hairColor = { 0.32, 0.25, 0.18 },
        outfit = {
            { items = { "Base.Hat_BaseballCap", "Base.Hat_BaseballCapArmy" }, tint = { 0.54, 0.34, 0.18 } },
            { items = { "Base.Jacket_CoatArmy", "Base.Jacket_OliveDrab" }, tint = { 0.26, 0.35, 0.22 } },
            { items = { "Base.Shirt_Lumberjack", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = { 0.32, 0.42, 0.28 } },
            { items = { "Base.Trousers_Denim" }, tint = { 0.20, 0.28, 0.42 } },
            { items = { "Base.Shoes_ArmyBoots", "Base.Shoes_BlackBoots" }, tint = { 0.18, 0.14, 0.11 } },
            { items = { "Base.Bag_ALICEpack_Army", "Base.Bag_SurvivorBag" }, tint = { 0.26, 0.34, 0.22 } }
        }
    },
    survivor_glenn_01 = {
        name = "Daniel",
        isFemale = false,
        skinIndex = 1,
        skinTexture = "MaleBody02",
        hairModel = "Short",
        beardModel = "",
        hairColor = { 0.08, 0.08, 0.10 },
        outfit = {
            { items = { "Base.Hat_BaseballCapRed", "Base.Hat_BaseballCap" }, tint = { 0.76, 0.16, 0.16 } },
            { items = { "Base.HoodieUP_WhiteTINT", "Base.Jacket_Varsity", "Base.Shirt_Denim" }, tint = { 0.24, 0.32, 0.46 } },
            { items = { "Base.Trousers_Denim" }, tint = { 0.22, 0.28, 0.38 } },
            { items = { "Base.Shoes_BlueTrainers", "Base.Shoes_TrainerTINT" }, tint = { 0.20, 0.30, 0.56 } },
            { items = { "Base.Bag_SurvivorBag", "Base.Bag_DuffelBagTINT" }, tint = { 0.24, 0.26, 0.28 } }
        }
    },
    survivor_maggie_01 = {
        name = "Hannah",
        isFemale = true,
        skinIndex = 1,
        skinTexture = "FemaleBody02",
        hairModel = "Bob",
        beardModel = "",
        hairColor = { 0.28, 0.16, 0.10 },
        outfit = {
            { items = { "Base.Shirt_Denim", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = { 0.28, 0.42, 0.32 } },
            { items = { "Base.Trousers_Denim" }, tint = { 0.20, 0.26, 0.36 } },
            { items = { "Base.Shoes_RidingBoots", "Base.Shoes_ArmyBoots", "Base.Shoes_BlackBoots" }, tint = { 0.24, 0.16, 0.12 } },
            { items = { "Base.Bag_MedicalBag", "Base.Bag_DoctorBag", "Base.Bag_SurvivorBag" }, tint = { 0.65, 0.18, 0.18 } }
        }
    },
    survivor_rick_01 = {
        name = "Marcus Vance",
        isFemale = false,
        skinIndex = 1,
        skinTexture = "MaleBody02",
        hairModel = "OverEye",
        beardModel = "Full",
        hairColor = { 0.24, 0.18, 0.13 },
        outfit = {
            { items = { "Base.Hat_Cowboy", "Base.Hat_Police" }, tint = { 0.38, 0.28, 0.18 } },
            { items = { "Base.Shirt_PoliceBlue", "Base.Shirt_OfficerWhite", "Base.Shirt_Denim" }, tint = { 0.56, 0.50, 0.40 } },
            { items = { "Base.Trousers_Police", "Base.Trousers_Denim" }, tint = { 0.20, 0.18, 0.16 } },
            { items = { "Base.Shoes_BlackBoots", "Base.Shoes_ArmyBoots" }, tint = { 0.12, 0.12, 0.12 } },
            { items = { "Base.HolsterDouble", "Base.HolsterSimple" }, tint = { 0.18, 0.14, 0.10 } }
        }
    }
}
FIXED_APPEARANCE_PROFILES.survivor_elena_01 = FIXED_APPEARANCE_PROFILES.survivor_clementine_01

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

-- Aplica corpo humano 100% saudavel (sem textura/ferida de zumbi!) e roupa/cores 100% fixas
function LivingWorldNPC.applyFixedCharacterAppearance(shell, survivorId)
    if not shell or shell:isDead() then return false end
    local prof = FIXED_APPEARANCE_PROFILES[survivorId or "survivor_clementine_01"]
    if not prof then
        local npc = LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(survivorId) or nil
        local isFem = npc and npc.isFemale == true or false
        prof = {
            name = (npc and npc.fullname) or "Sobrevivente",
            isFemale = isFem,
            skinIndex = 1,
            skinTexture = isFem and "FemaleBody01" or "MaleBody01",
            hairModel = isFem and "Long" or "Short",
            beardModel = "",
            hairColor = { 0.22, 0.16, 0.12 },
            outfit = {
                { items = { "Base.Shirt_Denim", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = isFem and { 0.34, 0.44, 0.56 } or { 0.30, 0.38, 0.32 } },
                { items = { "Base.Trousers_Denim" }, tint = { 0.20, 0.24, 0.32 } },
                { items = { "Base.Shoes_BlackBoots", "Base.Shoes_TrainerTINT" }, tint = { 0.18, 0.18, 0.18 } },
                { items = { "Base.Bag_Schoolbag", "Base.Bag_SurvivorBag" }, tint = { 0.32, 0.32, 0.34 } }
            }
        }
    end

    pcall(function()
        if type(shell.setFemaleEtc) == "function" then
            shell:setFemaleEtc(prof.isFemale == true)
        elseif type(shell.setFemale) == "function" then
            shell:setFemale(prof.isFemale == true)
        end
        if type(shell.SetName) == "function" then shell:SetName(prof.name) end
        if type(shell.setZombieRotStage) == "function" then shell:setZombieRotStage(0) end
        if type(shell.setDressInRandomOutfit) == "function" then shell:setDressInRandomOutfit(false) end
        if type(shell.setPersistentOutfitID) == "function" then shell:setPersistentOutfitID(0, true) end
        if type(shell.setSkeleton) == "function" then shell:setSkeleton(false) end
        LivingWorldNPC.applyFriendlyFireShield(shell, true)

        -- 1. Limpa completamente qualquer ferida/mordida/textura de zumbi do corpo (visual:clear() + setSkinTextureName)
        local visual = (type(shell.getHumanVisual) == "function" and shell:getHumanVisual())
            or (type(shell.getVisual) == "function" and shell:getVisual())
        if visual then
            if type(visual.clear) == "function" then visual:clear() end
            if type(visual.getSkinTexture) == "function" then visual:getSkinTexture() end
            if type(visual.setZombieRotStage) == "function" then visual:setZombieRotStage(0) end
            if type(visual.setSkinTextureIndex) == "function" then visual:setSkinTextureIndex(prof.skinIndex or 1) end
            if type(visual.setSkinTextureName) == "function" then visual:setSkinTextureName(prof.skinTexture) end
            if type(visual.removeBlood) == "function" then visual:removeBlood() end
            if type(visual.removeDirt) == "function" then visual:removeDirt() end
            if type(visual.setHairModel) == "function" then visual:setHairModel(prof.hairModel or "") end
            if type(visual.setBeardModel) == "function" then visual:setBeardModel(prof.beardModel or "") end
            if ImmutableColor and prof.hairColor then
                local col = ImmutableColor.new(prof.hairColor[1], prof.hairColor[2], prof.hairColor[3], 1)
                if type(visual.setHairColor) == "function" then visual:setHairColor(col) end
                if type(visual.setNaturalHairColor) == "function" then visual:setNaturalHairColor(col) end
                if prof.beardModel and prof.beardModel ~= "" then
                    if type(visual.setBeardColor) == "function" then visual:setBeardColor(col) end
                    if type(visual.setNaturalBeardColor) == "function" then visual:setNaturalBeardColor(col) end
                end
            end
        end

        -- 2. Equipa as pecas de roupa fixas tanto em ItemVisuals quanto em WornItems (impede roupa aleatoria!)
        local itemVisuals = type(shell.getItemVisuals) == "function" and shell:getItemVisuals() or nil
        local wornItems = type(shell.getWornItems) == "function" and shell:getWornItems() or nil
        if itemVisuals and type(itemVisuals.clear) == "function" then
            itemVisuals:clear()
        end
        if type(shell.clearWornItems) == "function" then
            pcall(shell.clearWornItems, shell)
        elseif wornItems and type(wornItems.clear) == "function" then
            pcall(wornItems.clear, wornItems)
        end

        if type(instanceItem) == "function" then
            for _, slot in ipairs(prof.outfit or {}) do
                for _, itemType in ipairs(slot.items or {}) do
                    local okIt, it = pcall(instanceItem, itemType)
                    if okIt and it and type(it.getVisual) == "function" then
                        local iv = it:getVisual()
                        if iv then
                            if type(iv.setInventoryItem) == "function" then iv:setInventoryItem(it) end
                            if type(iv.removeBlood) == "function" then iv:removeBlood() end
                            if type(iv.removeDirt) == "function" then iv:removeDirt() end
                            if type(iv.setBaseTexture) == "function" then pcall(iv.setBaseTexture, iv, 0) end
                            if type(iv.setTextureChoice) == "function" then pcall(iv.setTextureChoice, iv, 0) end
                            if type(iv.setHue) == "function" then pcall(iv.setHue, iv, 0) end
                            if slot.tint and ImmutableColor and type(ImmutableColor.new) == "function" then
                                local tCol = ImmutableColor.new(slot.tint[1], slot.tint[2], slot.tint[3], 1)
                                if type(iv.setTint) == "function" then pcall(iv.setTint, iv, tCol) end
                                if type(it.setColorRed) == "function" and type(it.setCustomColor) == "function" then
                                    pcall(function()
                                        it:setColorRed(slot.tint[1])
                                        it:setColorGreen(slot.tint[2])
                                        it:setColorBlue(slot.tint[3])
                                        it:setCustomColor(true)
                                    end)
                                end
                            end
                            if itemVisuals and type(itemVisuals.add) == "function" then
                                itemVisuals:add(iv)
                            end
                            local bodyLoc = resolveItemBodyLocation(it)
                            if bodyLoc and wornItems and type(wornItems.setItem) == "function" then
                                pcall(wornItems.setItem, wornItems, bodyLoc, it)
                            end
                            break
                        end
                    end
                end
            end
        end

        if type(shell.onWornItemsChanged) == "function" then
            pcall(shell.onWornItemsChanged, shell)
        end
        if type(shell.resetModelNextFrame) == "function" then
            shell:resetModelNextFrame()
        end
    end)
    return true
end

-- =========================================================================
-- NUCLEO DE CRIACAO 3D DA CLEMENTINE (12 ANOS - BONE AZUL DO PAI + MOCHILA)
-- =========================================================================

function LivingWorldNPC.instantiateElenaAtSquare(spawnSquare, faceTarget, greetingLine, anchorInPlace)
    if not spawnSquare then return nil, "Square nulo" end
    if type(createZombie) ~= "function" then
        print("[LivingWorldNPC] ERRO: createZombie nao disponivel no contexto atual.")
        return nil, "createZombie_unavailable"
    end

    local sX = spawnSquare:getX() + 0.5
    local sY = spawnSquare:getY() + 0.5
    local sZ = spawnSquare:getZ()

    local direction = IsoDirections and IsoDirections.S or nil
    local clem = createZombie(sX, sY, sZ, nil, 0, direction)
    if not clem then
        print("[LivingWorldNPC] ERRO: Falha ao instanciar o corpo 3D da Clarice.")
        return nil, "instantiate_failed"
    end

    local uid = "palife_clem_01"
    local md = clem:getModData()
    md.isLivingSurvivor = true
    md.livingSurvivorId = "survivor_clementine_01"
    md.livingSurvivorName = "Clarice"
    md.livingSurvivorRole = "Garota Sobrevivente (12 anos)"
    md.ProjectALifeOwned = true
    md.ProjectALifeActor = true
    md.ProjectALifeUID = uid
    md.ProjectALifeGeneration = 1
    md.ProjectALifeFactionId = "alife_survivors"
    md.appearanceCheckCount = 0
    if anchorInPlace then
        md.anchorX = sX
        md.anchorY = sY
        md.anchorZ = sZ
    end

    LivingWorldNPC.installVehicleProtectionHooks()
    if ProjectALife and ProjectALife.AIFence and type(ProjectALife.AIFence.track) == "function" then
        pcall(ProjectALife.AIFence.track, clem)
    end

    LivingWorldNPC.applyFixedCharacterAppearance(clem, "survivor_clementine_01")
    LivingWorldNPC.maintainHumanPosture(clem, false, false)

    pcall(function()
        local desc = type(clem.getDescriptor) == "function" and clem:getDescriptor() or nil
        if desc and type(desc.setVoicePrefix) == "function" then
            desc:setVoicePrefix("ALifeSilentBank")
        end
        local emitter = type(clem.getEmitter) == "function" and clem:getEmitter() or nil
        if emitter and type(emitter.stopSoundByName) == "function" then
            emitter:stopSoundByName("ZombieVoice")
        end
        if faceTarget and type(clem.faceThisObject) == "function" then
            clem:faceThisObject(faceTarget)
        end
    end)

    pcall(function()
        local inv = type(clem.getInventory) == "function" and clem:getInventory() or nil
        if inv and type(inv.AddItem) == "function" then
            if LivingQuestState and type(LivingQuestState.addSafeItemToInventory) == "function" then
                LivingQuestState.addSafeItemToInventory(inv, "Base.WalkieTalkie3")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeItemToInventory(inv, "Base.AlcoholWipes")
                LivingQuestState.addSafeWaterToInventory(inv)
                LivingQuestState.addSafeItemToInventory(inv, "Base.Crisps")
                LivingQuestState.addSafeItemToInventory(inv, "Base.BallPeenHammer")
            else
                inv:AddItem("Base.WalkieTalkie3")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.AlcoholWipes")
                inv:AddItem("Base.Crisps")
                inv:AddItem("Base.BallPeenHammer")
            end
        end
    end)

    LivingWorldNPC.elenaCharacter = clem
    LivingWorldNPC.equipWeaponIfAvailable(clem)
    if LivingQuestState and LivingQuestState.getData then
        local qData = LivingQuestState.getData()
        qData.clemWasActiveInWorld = true
        qData.clemLastX = sX
        qData.clemLastY = sY
        qData.clemLastZ = math.floor((sZ or 0) + 0.5)
    end
    if LivingQuestState and LivingQuestState.snapshotCharacterInventoryToSurvivor then
        local sClem = LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock() or nil
        LivingQuestState.snapshotCharacterInventoryToSurvivor(sClem, clem)
    end

    if greetingLine and greetingLine ~= "" then
        LivingWorldNPC.sayOverhead(greetingLine)
    end

    print("[LivingWorldNPC] [+] Clarice (12 anos) instanciada em X=" .. tostring(sX) .. ", Y=" .. tostring(sY) .. ", Z=" .. tostring(sZ))
    return clem
end

LivingWorldNPC.instantiateClementineAtSquare = LivingWorldNPC.instantiateElenaAtSquare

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

-- =========================================================================
-- ATO I: CASA DISTANTE DA CLEMENTINE EM IRVINGTON (~20 KM DE LOUISVILLE)
-- =========================================================================

function LivingWorldNPC.findClementineHouseSquare()
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local baseX = LivingQuestState.CLEM_HOUSE.x
    local baseY = LivingQuestState.CLEM_HOUSE.y

    local probe = cell:getGridSquare(baseX, baseY, 0)
    if not probe then return nil end

    -- Prioriza um quarto no 2o andar (Z=1) ou sala interna no terreo (Z=0) de uma casa residencial real
    local candidateZ = { 1, 0 }
    for _, z in ipairs(candidateZ) do
        for r = 0, 38, 2 do
            for dx = -r, r, 2 do
                for dy = -r, r, 2 do
                    if math.abs(dx) == r or math.abs(dy) == r then
                        local sq = cell:getGridSquare(baseX + dx, baseY + dy, z)
                        if sq and LivingWorldNPC.isStandableSquare(sq) then
                            local inRoom = false
                            pcall(function()
                                inRoom = (type(sq.getRoom) == "function" and sq:getRoom() ~= nil)
                            end)
                            if inRoom then
                                return sq
                            end
                        end
                    end
                end
            end
        end
    end

    -- Fallback: qualquer piso solido seguro na vizinhanca da casa
    for r = 0, 16 do
        for dx = -r, r do
            for dy = -r, r do
                local sq = cell:getGridSquare(baseX + dx, baseY + dy, 0)
                if sq and LivingWorldNPC.isStandableSquare(sq) then
                    return sq
                end
            end
        end
    end

    return nil
end

function LivingWorldNPC.tryAutoSpawnInIrvington(player)
    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE then
        return nil
    end
    local p = player or getPlayer()
    if not p then return nil end

    local existing = LivingWorldNPC.findExistingElena()
    if existing then return existing end

    local qData = LivingQuestState.getData()
    if not LivingQuestState.isClemAloneInHouse(qData.stage) then
        return nil
    end

    local distHouse = LivingQuestState.getDistanceToClemHouse(p)
    if distHouse > LivingQuestState.CLEM_HOUSE.approachRadius then
        return nil
    end

    local houseSq = LivingWorldNPC.findClementineHouseSquare()
    if not houseSq then
        return nil
    end

    local clem = LivingWorldNPC.instantiateElenaAtSquare(
        houseSq,
        p,
        ("Clarice: Tem algu" .. string.char(233) .. "m a" .. string.char(237) .. " na escada?! Por favor, " .. string.char(233) .. " voc" .. string.char(234) .. " do walkie-talkie?!"),
        true
    )

    if clem then
        qData.clemSpawnedInHouse = true
        qData.clemHouseX = houseSq:getX()
        qData.clemHouseY = houseSq:getY()
        qData.clemHouseZ = houseSq:getZ()
        local s = LivingSurvivorData.getOrCreateMock()
        s.state.currentOrder = "Aguardando"
        LivingWorldNPC.stockFatherCabinetInHouse(houseSq)
    end
    return clem
end

-- Abastece o armario da casa da Clementine com os livros de habilidade, fitas VHS taticas do pai ex-militar (Ed) e ferramentas
function LivingWorldNPC.stockFatherCabinetInHouse(houseSquare)
    local qData = LivingQuestState.getData()
    if qData.fatherCabinetStocked then return true end

    local cell = getCell()
    if not cell or not houseSquare then return false end

    local hx = houseSquare:getX()
    local hy = houseSquare:getY()
    local hz = houseSquare:getZ()

    local targetBuilding = nil
    pcall(function()
        if type(houseSquare.getBuilding) == "function" then
            targetBuilding = houseSquare:getBuilding()
        end
    end)

    local bestContainer = nil
    local fallbackContainer = nil

    for dx = -14, 14 do
        for dy = -14, 14 do
            local sq = cell:getGridSquare(hx + dx, hy + dy, hz)
            if sq then
                local inBuilding = true
                if targetBuilding then
                    pcall(function()
                        inBuilding = (type(sq.getBuilding) == "function" and sq:getBuilding() == targetBuilding)
                    end)
                end
                if inBuilding then
                    local objs = sq:getObjects()
                    if objs and type(objs.size) == "function" then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if obj and type(obj.getContainer) == "function" then
                                local cont = obj:getContainer()
                                if cont then
                                    local cType = tostring(cont:getType() or ""):lower()
                                    if string.find(cType, "wardrobe") or string.find(cType, "closet") or string.find(cType, "cabinet") or string.find(cType, "shelves") or string.find(cType, "cupboard") then
                                        bestContainer = cont
                                        break
                                    elseif not fallbackContainer then
                                        fallbackContainer = cont
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if bestContainer then break end
        end
        if bestContainer then break end
    end

    local cont = bestContainer or fallbackContainer
    if not cont then
        return false
    end

    -- 1. Livros de treinamento militar do pai (Ed)
    cont:AddItem("Base.BookAiming1")
    cont:AddItem("Base.BookAiming2")
    cont:AddItem("Base.BookCarpentry1")
    cont:AddItem("Base.BookFirstAid1")

    -- 2. Fitas VHS taticas com fitas de sobrevivencia
    local vhs1 = cont:AddItem("Base.VHS_Retail") or cont:AddItem("Base.VHS_Home")
    if vhs1 and type(vhs1.setName) == "function" then
        vhs1:setName(LivingFixText(("Fita VHS: Treinamento Militar de Guilherme (Combate e Sobreviv" .. string.char(234) .. "ncia)")))
    end

    local vhs2 = cont:AddItem("Base.VHS_Retail") or cont:AddItem("Base.VHS_Home")
    if vhs2 and type(vhs2.setName) == "function" then
        vhs2:setName(LivingFixText(("Fita VHS: T" .. string.char(225) .. "ticas de Fortifica" .. string.char(231, 227) .. "o e Carpintaria B" .. string.char(225) .. "sica")))
    end

    local vhs3 = cont:AddItem("Base.VHS_Retail") or cont:AddItem("Base.VHS_Home")
    if vhs3 and type(vhs3.setName) == "function" then
        vhs3:setName(LivingFixText("Fita VHS: Primeiros Socorros em Zona de Combate"))
    end

    -- 3. Ferramentas e suprimentos de barricada para fortificar a casa
    cont:AddItem("Base.BallPeenHammer")
    cont:AddItem("Base.NailsBox")
    for _ = 1, 4 do
        cont:AddItem("Base.Plank")
    end

    -- 4. Alimentos e agua no armario da Clementine
    cont:AddItem("Base.CannedBeans")
    cont:AddItem("Base.CannedSoup")
    if LivingQuestState and type(LivingQuestState.addSafeWaterToInventory) == "function" then
        LivingQuestState.addSafeWaterToInventory(cont)
    end

    pcall(function()
        if type(cont.setExplored) == "function" then cont:setExplored(true) end
    end)

    qData.fatherCabinetStocked = true
    print("[LivingWorldNPC] [+] Armario do pai ex-militar (Ed) abastecido com livros, fitas VHS, martelo, pregos, tabuas e suprimentos!")
    return true
end

-- =========================================================================
-- ATO II: CENA DOS PAIS MORTOS (ED E DIANA) NO SAGUAO DO AEROPORTO DE LOUISVILLE
-- =========================================================================

function LivingWorldNPC.findSkyscraperTopFloorSquare()
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local baseX = LivingQuestState.SKYSCRAPER.x
    local baseY = LivingQuestState.SKYSCRAPER.y
    local targetZ = LivingQuestState.SKYSCRAPER.z or 0
    local candidateFloors = { targetZ, 0 }

    for _, z in ipairs(candidateFloors) do
        for r = 0, 14 do
            for dx = -r, r do
                for dy = -r, r do
                    if math.abs(dx) == r or math.abs(dy) == r then
                        local sq = cell:getGridSquare(baseX + dx, baseY + dy, z)
                        if sq and LivingWorldNPC.isStandableSquare(sq) then
                            local insideRoom = false
                            pcall(function()
                                insideRoom = (type(sq.getRoom) == "function" and sq:getRoom() ~= nil)
                            end)
                            if insideRoom then
                                return sq
                            end
                        end
                    end
                end
            end
        end
    end

    for _, z in ipairs(candidateFloors) do
        for dx = -8, 8 do
            for dy = -8, 8 do
                local sq = cell:getGridSquare(baseX + dx, baseY + dy, z)
                if sq and LivingWorldNPC.isStandableSquare(sq) then
                    return sq
                end
            end
        end
    end
    return nil
end

-- Cria um cadaver humano permanente (nao reanima!) vestido como Ed ou Diana no Saguao do Aeroporto
local function createParentCorpseAt(sq, isFemale, parentName, outfitName, clothesList, extraItemType, extraItemLabel)
    if not sq or type(createZombie) ~= "function" then return false end
    local created = false

    pcall(function()
        local x = sq:getX() + 0.5
        local y = sq:getY() + 0.5
        local z = sq:getZ()
        local dir = IsoDirections and IsoDirections.S or nil
        local shell = createZombie(x, y, z, nil, 0, dir)
        if not shell then return end

        if type(shell.setFemaleEtc) == "function" then
            shell:setFemaleEtc(isFemale == true)
        elseif type(shell.setFemale) == "function" then
            shell:setFemale(isFemale == true)
        end

        if outfitName and type(shell.dressInNamedOutfit) == "function" then
            pcall(shell.dressInNamedOutfit, shell, outfitName)
        end

        local worn = type(shell.getItemVisuals) == "function" and shell:getItemVisuals() or nil
        if worn and type(worn.clear) == "function" and clothesList then
            worn:clear()
            for _, candGroup in ipairs(clothesList) do
                addFirstValidWornItem(worn, candGroup)
            end
        end

        local inv = type(shell.getInventory) == "function" and shell:getInventory() or nil
        if inv and extraItemType and type(inv.AddItem) == "function" then
            local noteItem = inv:AddItem(extraItemType)
            if noteItem and extraItemLabel and type(noteItem.setName) == "function" then
                noteItem:setName(LivingFixText(extraItemLabel))
            end
            if noteItem and isFemale and LivingQuestState and LivingQuestState.configureParentsLetterItem then
                LivingQuestState.configureParentsLetterItem(noteItem)
            end
        end

        if type(IsoDeadBody) == "table" and type(IsoDeadBody.new) == "function" then
            local corpse = IsoDeadBody.new(shell, false)
            if corpse then
                created = true
            end
        end

        if not created then
            if type(shell.setReanimate) == "function" then shell:setReanimate(false) end
            if type(shell.setFakeDead) == "function" then shell:setFakeDead(false) end
            if type(shell.Kill) == "function" then shell:Kill(nil) end
            created = true
        end

        if type(addBloodSplat) == "function" then
            pcall(addBloodSplat, sq, 6)
        end
    end)

    if not created and type(createRandomDeadBody) == "function" then
        pcall(createRandomDeadBody, sq, 5)
        created = true
    end

    return created
end

-- Spawna os corpos de Ed e Diana + Bilhete de Despedida no Saguao do Aeroporto de Louisville
function LivingWorldNPC.trySpawnParentsSceneInLouisville(player)
    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE then
        return false
    end
    local p = player or getPlayer()
    if not p then return false end

    local qData = LivingQuestState.getData()
    if qData.parentsSceneSpawned then
        return true
    end

    local distSky = LivingQuestState.getDistanceToSkyscraper(p)
    if distSky > 115 then
        return false
    end

    local topSq = LivingWorldNPC.findSkyscraperTopFloorSquare()
    if not topSq then
        return false
    end

    local cell = getCell()
    local dianaSq = topSq
    local offsets = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 } }
    for _, off in ipairs(offsets) do
        local cand = cell and cell:getGridSquare(topSq:getX() + off[1], topSq:getY() + off[2], topSq:getZ())
        if cand and LivingWorldNPC.isStandableSquare(cand) then
            dianaSq = cand
            break
        end
    end

    -- 1. Cadaver do Pai (Ed) com Walkie-Talkie sem bateria na 102.2 MHz
    local edClothes = {
        { "Base.Shirt_FormalWhite", "Base.Shirt_Denim" },
        { "Base.Trousers_Suit", "Base.Trousers_DefaultTEXTURE_TINT" },
        { "Base.Shoes_Black" }
    }
    createParentCorpseAt(
        topSq,
        false,
        "Guilherme (Pai da Clarice)",
        "OfficeWorker",
        edClothes,
        "Base.WalkieTalkie3",
        "Walkie-Talkie sem Bateria de Guilherme (102.2 MHz)"
    )

    -- 2. Cadaver da Mae (Diana) ao lado de Ed com Carta de Despedida para Clementine
    local dianaClothes = {
        { "Base.Shirt_FormalWhiteShortSleeve", "Base.Blouse_White" },
        { "Base.Skirt_Normal", "Base.Trousers_Suit" },
        { "Base.Shoes_Black" }
    }
    createParentCorpseAt(
        dianaSq,
        true,
        ("Cristiane (M" .. string.char(227) .. "e da Clarice)"),
        "OfficeWorkerSkirt",
        dianaClothes,
        "Base.Note",
        LivingQuestState.PARENTS_LETTER_ITEM_NAME
    )

    -- 3. Coloca tambem a carta visivel no chao entre eles
    pcall(function()
        if type(topSq.AddWorldInventoryItem) == "function" then
            local floorNote = topSq:AddWorldInventoryItem("Base.Note", 0.4, 0.4, 0) or topSq:AddWorldInventoryItem("Base.SheetPaper2", 0.4, 0.4, 0)
            if floorNote and LivingQuestState and LivingQuestState.configureParentsLetterItem then
                LivingQuestState.configureParentsLetterItem(floorNote)
            end
        end
    end)

    qData.parentsSceneSpawned = true
    qData.parentsBodyX = topSq:getX()
    qData.parentsBodyY = topSq:getY()
    qData.parentsBodyZ = topSq:getZ()

    print("[LivingWorldNPC] [+] Cena dos pais da Clarice (Guilherme (Gui) e Cristiane (Cris)) criada no Saguao do Aeroporto de Louisville!")
    return true
end

-- Spawn perto do jogador (Debug / Resgate de emergencia)
function LivingWorldNPC.spawnElena(player, forceRespawn)
    local p = player or getPlayer()
    if not p then return nil, "Jogador nao encontrado" end

    if forceRespawn then
        LivingWorldNPC.removeExistingElena()
    else
        local existing = LivingWorldNPC.findExistingElena()
        if existing then
            local pSq = p:getSquare()
            if pSq then
                LivingWorldNPC.stopMove(existing)
                LivingWorldNPC.moveCharacterInstant(existing, pSq:getX() + 1.0, pSq:getY() + 1.0, pSq:getZ())
                if type(existing.faceThisObject) == "function" then
                    pcall(existing.faceThisObject, existing, p)
                end
            end
            LivingWorldNPC.sayOverhead(("Clarice: J" .. string.char(225) .. " estou aqui pertinho de voc" .. string.char(234) .. "!"))
            return existing
        end
    end

    local pSquare = p:getSquare()
    if not pSquare then return nil, "Quadrado do jogador invalido" end

    local cell = getCell()
    if not cell then return nil, "Cell invalida" end

    local spawnSquare = nil
    local offsets = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, -1 } }
    for _, off in ipairs(offsets) do
        local sq = cell:getGridSquare(pSquare:getX() + off[1], pSquare:getY() + off[2], pSquare:getZ())
        if sq and not sq:isSolid() and not sq:isBlockedTo(pSquare) then
            spawnSquare = sq
            break
        end
    end
    if not spawnSquare then spawnSquare = pSquare end

    return LivingWorldNPC.instantiateElenaAtSquare(
        spawnSquare,
        p,
        ("Clarice: Oi! Por favor... voc" .. string.char(234) .. " pode me ajudar a ficar em seguran" .. string.char(231) .. "a?"),
        false
    )
end

LivingWorldNPC.spawnClementine = LivingWorldNPC.spawnElena

function LivingWorldNPC.findSafeBatemanEntranceSquare(baseX, baseY)
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local probe = cell:getGridSquare(baseX, baseY, 0)
    if not probe then return nil end

    for dy = -8, 28, 2 do
        for dx = -14, 14, 2 do
            local sq = cell:getGridSquare(baseX + dx, baseY + dy, 0)
            if sq and LivingWorldNPC.isStandableSquare(sq) then
                local outside = true
                pcall(function()
                    if type(sq.getRoom) == "function" and sq:getRoom() ~= nil then outside = false end
                end)
                if outside then
                    return sq
                end
            end
        end
    end

    for r = 0, 14 do
        for dx = -r, r do
            for dy = -r, r do
                local sq = cell:getGridSquare(baseX + dx, baseY + dy, 0)
                if sq and LivingWorldNPC.isStandableSquare(sq) then
                    return sq
                end
            end
        end
    end

    return probe
end

-- =========================================================================
-- TELEPORTES DE DEBUG COM POUSO SEGURO DE CHUNKS (IRVINGTON & AEROPORTO DE LOUISVILLE)
-- =========================================================================

function LivingWorldNPC.debugTeleportToClemHouse(player)
    local p = player or getPlayer()
    if not p then return end
    local tx = LivingQuestState.CLEM_HOUSE.x + 0.5
    local ty = LivingQuestState.CLEM_HOUSE.y + 0.5
    LivingWorldNPC.moveCharacterInstant(p, tx, ty, 0)
    LivingWorldNPC.pendingSafeArrival = {
        mode = "HOUSE",
        x = tx,
        y = ty,
        z = 0,
        ticksLeft = 450,
        settled = false,
        graceTicks = 35
    }
    LivingPlayerSay(p, "Teleportando para a casa distante da Clarice em Irvington (Sudoeste)...")
end

function LivingWorldNPC.debugTeleportToBatemanBase(player)
    local p = player or getPlayer()
    if not p then return end
    local tx = 15550.5
    local ty = 2980.5
    LivingWorldNPC.moveCharacterInstant(p, tx, ty, 0)
    LivingWorldNPC.pendingSafeArrival = {
        mode = "BASE",
        x = tx,
        y = ty,
        z = 0,
        ticksLeft = 420,
        settled = false,
        graceTicks = 30
    }
    LivingPlayerSay(p, "Teleportando para a entrada do Aeroporto Internacional de Louisville...")
end

function LivingWorldNPC.debugTeleportToBatemanTop(player)
    local p = player or getPlayer()
    if not p then return end

    -- Deixa a Clementine escondida em seguranca para que o jogador de a noticia pelo RADIO 102.2 MHz!
    local existing = LivingWorldNPC.findExistingElena()
    if existing then
        LivingWorldNPC.setOrder("Escondida")
    end

    local qData = LivingQuestState.getData()
    if qData and LivingQuestState.isClemAloneInHouse(qData.stage) then
        qData.stage = LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE
    end

    local tx = LivingQuestState.SKYSCRAPER.x + 0.5
    local ty = LivingQuestState.SKYSCRAPER.y + 1.5
    local tz = LivingQuestState.SKYSCRAPER.z or 0
    LivingWorldNPC.moveCharacterInstant(p, tx, ty, tz)
    LivingWorldNPC.pendingSafeArrival = {
        mode = "TOP",
        x = tx,
        y = ty,
        z = tz,
        ticksLeft = 480,
        settled = false,
        graceTicks = 40
    }
    LivingPlayerSay(p, ("Entrando no Sagu" .. string.char(227) .. "o do Aeroporto Internacional de Louisville em busca de Guilherme (Gui) e Cristiane (Cris)..."))
end

-- Processa pouso seguro frame-a-frame enquanto os chunks carregam do disco
function LivingWorldNPC.processSafeArrival(p)
    local arr = LivingWorldNPC.pendingSafeArrival
    if not arr or not p or p:isDead() then return end

    LivingWorldNPC.resetFallPhysics(p)

    if arr.settled then
        arr.graceTicks = (arr.graceTicks or 0) - 1
        if arr.graceTicks <= 0 then
            LivingWorldNPC.pendingSafeArrival = nil
        end
        return
    end

    arr.ticksLeft = (arr.ticksLeft or 0) - 1
    if arr.ticksLeft <= 0 then
        LivingWorldNPC.pendingSafeArrival = nil
        return
    end

    local dx = math.abs((p:getX() or 0) - arr.x)
    local dy = math.abs((p:getY() or 0) - arr.y)
    local curZ = math.floor(p:getZ() or 0)
    if dx > 4.0 or dy > 4.0 or curZ < arr.z then
        LivingWorldNPC.moveCharacterInstant(p, arr.x, arr.y, arr.z)
    end

    if arr.mode == "HOUSE" then
        local houseSq = LivingWorldNPC.findClementineHouseSquare()
        if houseSq then
            local clem = LivingWorldNPC.findExistingElena()
            if not clem then
                clem = LivingWorldNPC.instantiateElenaAtSquare(
                    houseSq,
                    p,
                    ("Clarice: Voc" .. string.char(234) .. " veio mesmo at" .. string.char(233) .. " Irvington me buscar!! Eu estava com tanto medo!"),
                    true
                )
                local qData = LivingQuestState.getData()
                qData.clemSpawnedInHouse = true
                qData.clemHouseX = houseSq:getX()
                qData.clemHouseY = houseSq:getY()
                qData.clemHouseZ = houseSq:getZ()
            end

            local cell = getCell()
            local playerSq = houseSq
            local adj = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 }, { 1, 1 }, { -1, 1 } }
            for _, off in ipairs(adj) do
                local cand = cell and cell:getGridSquare(houseSq:getX() + off[1], houseSq:getY() + off[2], houseSq:getZ())
                if cand and LivingWorldNPC.isStandableSquare(cand) then
                    playerSq = cand
                    break
                end
            end

            LivingWorldNPC.moveCharacterInstant(p, playerSq:getX() + 0.5, playerSq:getY() + 0.5, playerSq:getZ())
            LivingWorldNPC.stockFatherCabinetInHouse(houseSq)
            LivingQuestState.updateStageFromWorld(p, clem)
            if clem and type(clem.faceThisObject) == "function" then
                pcall(clem.faceThisObject, clem, p)
            end
            arr.settled = true
            LivingPlayerSay(p, "Encontrei a casa da Clarice em Irvington!")
        end
    elseif arr.mode == "TOP" then
        local topSq = LivingWorldNPC.findSkyscraperTopFloorSquare()
        if topSq then
            local cell = getCell()
            local playerSq = topSq
            local adj = {
                { 0, 2 }, { 2, 0 }, { 0, -2 }, { -2, 0 },
                { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 }
            }
            for _, off in ipairs(adj) do
                local cand = cell and cell:getGridSquare(topSq:getX() + off[1], topSq:getY() + off[2], topSq:getZ())
                if cand and LivingWorldNPC.isStandableSquare(cand) then
                    local inRoom = true
                    pcall(function()
                        if type(topSq.getRoom) == "function" and topSq:getRoom() ~= nil and type(cand.getRoom) == "function" then
                            inRoom = (cand:getRoom() ~= nil)
                        end
                    end)
                    if inRoom then
                        playerSq = cand
                        break
                    end
                end
            end

            LivingWorldNPC.moveCharacterInstant(p, playerSq:getX() + 0.5, playerSq:getY() + 0.5, playerSq:getZ())
            LivingWorldNPC.trySpawnParentsSceneInLouisville(p)
            LivingQuestState.updateStageFromWorld(p, nil)
            arr.settled = true
        end
    elseif arr.mode == "BASE" then
        local entranceSq = LivingWorldNPC.findSafeBatemanEntranceSquare(math.floor(arr.x), math.floor(arr.y))
        if entranceSq then
            LivingWorldNPC.moveCharacterInstant(p, entranceSq:getX() + 0.5, entranceSq:getY() + 0.5, 0)
            LivingQuestState.updateStageFromWorld(p, nil)
            arr.settled = true
            LivingPlayerSay(p, ("Cheguei na entrada do Aeroporto Internacional de Louisville! Vamos at" .. string.char(233) .. " o sagu" .. string.char(227) .. "o procurar os pais da Clarice."))
        end
    elseif arr.mode == "COMPANION" then
        local destSq = LivingWorldNPC.findSafeSquareNear(math.floor(arr.x), math.floor(arr.y), math.floor(arr.z or 0))
        if destSq then
            LivingWorldNPC.moveCharacterInstant(p, destSq:getX() + 1.5, destSq:getY() + 1.5, destSq:getZ())
            LivingWorldNPC.tryAutoSpawnCompanions(p)
            arr.settled = true
            if arr.announce then
                LivingPlayerSay(p, arr.announce)
            end
        end
    end
end

function LivingWorldNPC.sayOverhead(text)
    local clem = LivingWorldNPC.findExistingElena()
    if not clem or clem:isDead() then return end

    local clean = string.gsub(text or "", "\n", " ")
    if type(LivingFixText) == "function" then
        clean = LivingFixText(clean)
    end
    if string.len(clean) > 88 then
        clean = string.sub(clean, 1, 85) .. "..."
    end

    if LivingWorldNPC.quietMode then
        if not string.find(clean, "*", 1, true) then
            clean = "*sussurrando* " .. clean
        end
    end

    pcall(function()
        if type(clem.Say) == "function" then
            clem:Say(clean)
        end
    end)
end

function LivingWorldNPC.sayCompanionOverhead(survivorId, text)
    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    if not char or char:isDead() then return end

    local clean = string.gsub(text or "", "\n", " ")
    if type(LivingFixText) == "function" then
        clean = LivingFixText(clean)
    end
    if string.len(clean) > 88 then
        clean = string.sub(clean, 1, 85) .. "..."
    end

    pcall(function()
        if type(char.Say) == "function" then
            char:Say(clean)
        end
    end)
end

-- =========================================================================
-- NUCLEO DE CRIACAO 3D DOS NOVOS SOBREVIVENTES DO ATO III (KENNY, GLENN, MAGGIE, RICK)
-- =========================================================================

function LivingWorldNPC.instantiateCompanionAtSquare(survivorId, spawnSquare, faceTarget, greetingLine, anchorInPlace)
    if not spawnSquare or not survivorId then return nil, "Parametros invalidos" end
    if type(createZombie) ~= "function" then return nil, "createZombie_unavailable" end

    local existing = LivingWorldNPC.findExistingCompanion(survivorId)
    if existing and not existing:isDead() then
        return existing
    end

    local sData = LivingSurvivorData and LivingSurvivorData.getOrCreateSurvivor and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local locInfo = LivingQuestState and LivingQuestState.COMPANION_LOCATIONS and LivingQuestState.COMPANION_LOCATIONS[survivorId] or nil
    local displayName = (sData and sData.fullname) or (locInfo and locInfo.name) or "Sobrevivente"
    local roleName = (sData and sData.profession) or (locInfo and locInfo.role) or "Sobrevivente"

    local sX = spawnSquare:getX() + 0.5
    local sY = spawnSquare:getY() + 0.5
    local sZ = spawnSquare:getZ()

    local direction = IsoDirections and IsoDirections.S or nil
    local npc = createZombie(sX, sY, sZ, nil, 0, direction)
    if not npc then return nil, "instantiate_failed" end

    local uid = "palife_" .. tostring(survivorId)
    local md = npc:getModData()
    md.isLivingSurvivor = true
    md.livingSurvivorId = survivorId
    md.livingSurvivorName = displayName
    md.livingSurvivorRole = roleName
    md.ProjectALifeOwned = true
    md.ProjectALifeActor = true
    md.ProjectALifeUID = uid
    md.ProjectALifeGeneration = 1
    md.ProjectALifeFactionId = "alife_survivors"
    md.appearanceCheckCount = 0
    if anchorInPlace then
        md.anchorX = sX
        md.anchorY = sY
        md.anchorZ = sZ
    end

    LivingWorldNPC.installVehicleProtectionHooks()
    if ProjectALife and ProjectALife.AIFence and type(ProjectALife.AIFence.track) == "function" then
        pcall(ProjectALife.AIFence.track, npc)
    end

    LivingWorldNPC.applyFixedCharacterAppearance(npc, survivorId)
    LivingWorldNPC.maintainHumanPosture(npc, false, false)

    pcall(function()
        local desc = type(npc.getDescriptor) == "function" and npc:getDescriptor() or nil
        if desc and type(desc.setVoicePrefix) == "function" then
            desc:setVoicePrefix("ALifeSilentBank")
        end
        local emitter = type(npc.getEmitter) == "function" and npc:getEmitter() or nil
        if emitter and type(emitter.stopSoundByName) == "function" then
            emitter:stopSoundByName("ZombieVoice")
        end
        if faceTarget and type(npc.faceThisObject) == "function" then
            npc:faceThisObject(faceTarget)
        end
    end)

    pcall(function()
        local inv = type(npc.getInventory) == "function" and npc:getInventory() or nil
        if inv and type(inv.AddItem) == "function" then
            if LivingQuestState and type(LivingQuestState.addSafeItemToInventory) == "function" then
                LivingQuestState.addSafeItemToInventory(inv, "Base.WalkieTalkie4")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeWaterToInventory(inv)
                LivingQuestState.addSafeItemToInventory(inv, "Base.CannedBeans")
            else
                inv:AddItem("Base.WalkieTalkie4")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.CannedBeans")
            end
            if survivorId == "survivor_kenny_01" then
                inv:AddItem("Base.Shotgun")
                inv:AddItem("Base.ShotgunShellsBox")
                inv:AddItem("Base.HuntingKnife")
            elseif survivorId == "survivor_glenn_01" then
                inv:AddItem("Base.Crowbar")
                inv:AddItem("Base.Wrench")
                inv:AddItem("Base.LugWrench")
            elseif survivorId == "survivor_maggie_01" then
                inv:AddItem("Base.Pistol")
                inv:AddItem("Base.Disinfectant")
                inv:AddItem("Base.SutureNeedle")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.AlcoholWipes")
            elseif survivorId == "survivor_rick_01" then
                inv:AddItem("Base.Revolver_Long")
                inv:AddItem("Base.Pistol")
                inv:AddItem("Base.HuntingKnife")
                inv:AddItem("Base.Bullets9mmBox")
            end
        end
    end)

    LivingWorldNPC.companions[survivorId] = npc
    LivingWorldNPC.equipWeaponIfAvailable(npc)
    if LivingQuestState and LivingQuestState.getData then
        local qData = LivingQuestState.getData()
        qData.companionWorldPositions = type(qData.companionWorldPositions) == "table" and qData.companionWorldPositions or {}
        qData.companionWorldPositions[survivorId] = {
            x = sX,
            y = sY,
            z = math.floor((sZ or 0) + 0.5),
            active = true
        }
    end
    if LivingQuestState and LivingQuestState.snapshotCharacterInventoryToSurvivor then
        LivingQuestState.snapshotCharacterInventoryToSurvivor(sData, npc)
    end

    if greetingLine and greetingLine ~= "" then
        LivingWorldNPC.sayCompanionOverhead(survivorId, greetingLine)
    end

    print("[LivingWorldNPC] [+] " .. tostring(displayName) .. " (" .. tostring(roleName) .. ") instanciado em X=" .. tostring(sX) .. ", Y=" .. tostring(sY) .. ", Z=" .. tostring(sZ))
    return npc
end

function LivingWorldNPC.findSafeSquareNear(baseX, baseY, baseZ)
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local bx = math.floor(tonumber(baseX) or 0)
    local by = math.floor(tonumber(baseY) or 0)
    local bz = math.floor(tonumber(baseZ) or 0)
    local probe = cell:getGridSquare(bx, by, bz)

    for r = 0, 18 do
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

    -- Se estava em andar superior (Z > 0) e o piso exato nao carregou/bloqueou, tenta o terreo Z=0
    if bz > 0 then
        for r = 0, 14 do
            for dx = -r, r do
                for dy = -r, r do
                    if r == 0 or math.abs(dx) == r or math.abs(dy) == r then
                        local sq = cell:getGridSquare(bx + dx, by + dy, 0)
                        if sq and LivingWorldNPC.isStandableSquare(sq) then
                            return sq
                        end
                    end
                end
            end
        end
    end
    return probe
end

-- Auto-spawn dinamico: no fork custom roster spawna apenas os NPCs criados no painel web nas coordenadas (x, y, z) reais
function LivingWorldNPC.tryAutoSpawnCompanions(player)
    local p = player or getPlayer()
    if not p then return end

    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE and LivingRoster then
        local pX, pY = p:getX(), p:getY()
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            local existing = LivingWorldNPC.findExistingCompanion(npc.id)
            if not existing then
                local dist = math.sqrt((pX - npc.x)^2 + (pY - npc.y)^2)
                if dist <= 110 then
                    local sq = LivingWorldNPC.findSafeSquareNear(npc.x, npc.y, npc.z or 0)
                    if sq then
                        LivingWorldNPC.instantiateCompanionAtSquare(npc.id, sq, p, nil, true)
                    end
                end
            end
        end
        return
    end

    local qData = LivingQuestState.getData()
    -- REGRA DE OURO: Nenhum personagem novo aparece antes de achar os pais da Clem mortos e retornar para buscar a Clem!
    if qData.stage ~= LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND then
        return
    end

    LivingQuestState.checkAct3Progression()

    local pX, pY = p:getX(), p:getY()
    for _, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
        if LivingQuestState.isCompanionUnlocked(sId) then
            local existing = LivingWorldNPC.findExistingCompanion(sId)
            if not existing then
                local loc = LivingQuestState.COMPANION_LOCATIONS[sId]
                if loc then
                    local dist = math.sqrt((pX - loc.x)^2 + (pY - loc.y)^2)
                    if dist <= (loc.approachRadius or 90) then
                        local sq = LivingWorldNPC.findSafeSquareNear(loc.x, loc.y, loc.z or 0)
                        if sq then
                            local greet = nil
                            if sId == "survivor_kenny_01" then
                                greet = ("Frank: Parado a" .. string.char(237) .. ", parceiro! Tenho espingarda carregada! Quem " .. string.char(233) .. " voc" .. string.char(234) .. "?!")
                            elseif sId == "survivor_glenn_01" then
                                greet = ("Daniel: Calma a" .. string.char(237) .. "! Fique onde eu possa ver suas m" .. string.char(227) .. "os, estou protegendo a Hannah!")
                            elseif sId == "survivor_maggie_01" then
                                greet = ("Hannah: N" .. string.char(227) .. "o chegue perto sem dizer quem " .. string.char(233) .. "! O Daniel e eu n" .. string.char(227) .. "o confiamos em estranhos!")
                            elseif sId == "survivor_rick_01" then
                                greet = ("Marcus Vance: M" .. string.char(227) .. "os onde eu possa ver. Antes de baixar minha arma, tenho tr" .. string.char(234) .. "s perguntas pra voc" .. string.char(234) .. ".")
                            end
                            LivingWorldNPC.instantiateCompanionAtSquare(sId, sq, p, greet, true)
                        end
                    end
                end
            end
        end
    end
end

local function applyOrderToCompanionChar(char, orderName, p, offsetIdx)
    if not char or char:isDead() then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if orderName == "Seguindo" then
        if md then
            md.anchorX = nil
            md.anchorY = nil
            md.anchorZ = nil
            md.stuckTicks = 0
            md.inCombatStance = false
        end
        LivingWorldNPC.setCrouch(char, false)
        if p then
            local dist = math.sqrt((p:getX() - char:getX())^2 + (p:getY() - char:getY())^2)
            if type(char.faceThisObject) == "function" then
                pcall(char.faceThisObject, char, p)
            end
            if dist > 2.5 then
                -- Caminha ou corre ate o jogador sem teletransportar!
                LivingWorldNPC.issueMove(char, p:getX(), p:getY(), p:getZ(), dist > 5.5)
            else
                LivingWorldNPC.playVisualAnimation(char, "ALifeAgreeNod", "yes", 650)
            end
        end
    elseif orderName == "Combate" then
        if md then
            md.anchorX = nil
            md.anchorY = nil
            md.anchorZ = nil
            md.stuckTicks = 0
            md.inCombatStance = true
        end
        LivingWorldNPC.setCrouch(char, false)
        LivingWorldNPC.equipWeaponIfAvailable(char)
        LivingWorldNPC.triggerCombatAttackAnimation(char)
    elseif orderName == "Escondida" then
        LivingWorldNPC.stopMove(char)
        if md then
            md.anchorX = char:getX()
            md.anchorY = char:getY()
            md.anchorZ = char:getZ()
            md.inCombatStance = false
        end
        LivingWorldNPC.setCrouch(char, true)
        LivingWorldNPC.playVisualAnimation(char, "ALifeReadyKneel", "ready_kneel", 950)
    elseif orderName == "Aguardando" then
        LivingWorldNPC.stopMove(char)
        if md then
            md.anchorX = char:getX()
            md.anchorY = char:getY()
            md.anchorZ = char:getZ()
            md.inCombatStance = false
        end
        LivingWorldNPC.setCrouch(char, false)
        LivingWorldNPC.playVisualAnimation(char, "ALifeAgreeNod", "yes", 650)
    elseif orderName == "Furtivo" then
        if md then
            md.anchorX = nil
            md.anchorY = nil
            md.anchorZ = nil
        end
        LivingWorldNPC.setCrouch(char, true)
        LivingWorldNPC.playVisualAnimation(char, "ALifeReadyKneel", "ready_kneel", 800)
    end
    if p and type(char.faceThisObject) == "function" then
        pcall(char.faceThisObject, char, p)
    end
end

function LivingWorldNPC.setCompanionOrder(survivorId, orderName)
    if not survivorId or survivorId == "survivor_clementine_01" or survivorId == "survivor_elena_01" then
        return LivingWorldNPC.setOrder(orderName)
    end

    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local trustScore = (LivingRoster and LivingRoster.getTrustScore) and LivingRoster.getTrustScore(s) or 0.5
    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    local p = getPlayer()

    -- Exige confianca >= 0.55 para atender chamados e obedecer ordens!
    if trustScore < 0.55 and orderName ~= "Aguardando" then
        if char then
            LivingWorldNPC.playVisualAnimation(char, "ALifeNoThanks", "no_thanks", 1000)
        end
        LivingWorldNPC.sayCompanionOverhead(survivorId, string.format("%s: Ainda nao confio em voce (%.2f/0.55)! Converse comigo primeiro!", tostring(s.fullname), trustScore))
        return false
    end

    s.state = s.state or {}
    s.state.currentOrder = orderName
    LivingQuestState.syncSurvivorToSave(s)

    if char then
        applyOrderToCompanionChar(char, orderName, p, 2)
        LivingWorldNPC.sayCompanionOverhead(survivorId, s.fullname .. ": Entendido! Ordem: " .. tostring(orderName))
    end

    -- Se for Glenn ou Maggie, o casal obedece junto!
    local loc = LivingQuestState.COMPANION_LOCATIONS[survivorId]
    if loc and loc.partnerId then
        local partner = LivingSurvivorData.getOrCreateSurvivor(loc.partnerId)
        if partner and (partner.trust and partner.trust.playerLevel or 0) >= 60 then
            partner.state = partner.state or {}
            partner.state.currentOrder = orderName
            LivingQuestState.syncSurvivorToSave(partner)
            local pChar = LivingWorldNPC.findExistingCompanion(loc.partnerId)
            if pChar then
                applyOrderToCompanionChar(pChar, orderName, p, 3)
            end
        end
    end

    return true
end

-- =========================================================================
-- SISTEMA DE ORDENS EM GRUPO ("FALAR COM TODOS" - APENAS NPCS PROXIMOS <= 18m)
-- =========================================================================

LivingWorldNPC.GROUP_COMMAND_RANGE = 18.0

function LivingWorldNPC.getNearbyGroupSurvivors(player, maxRange)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return {} end
    local pX, pY, pZ = p:getX(), p:getY(), tonumber(p:getZ()) or 0
    local range = tonumber(maxRange) or LivingWorldNPC.GROUP_COMMAND_RANGE

    local roster = {}
    if LivingQuestState and LivingQuestState.CUSTOM_ROSTER_MODE and LivingRoster then
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            table.insert(roster, { id = npc.id, name = npc.fullname })
        end
    else
        roster = {
            { id = "survivor_clementine_01", name = "Clarice" },
            { id = "survivor_kenny_01",      name = "Frank" },
            { id = "survivor_glenn_01",      name = "Daniel" },
            { id = "survivor_maggie_01",     name = "Hannah" },
            { id = "survivor_rick_01",       name = "Marcus Vance" }
        }
    end

    local nearby = {}
    for _, entry in ipairs(roster) do
        local ch = LivingWorldNPC.findSurvivorChar(entry.id)
        if ch and type(ch.isDead) == "function" and not ch:isDead() then
            local cX, cY, cZ = ch:getX(), ch:getY(), tonumber(ch:getZ()) or 0
            local dz = math.abs(pZ - cZ)
            local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
            if dz <= 1.2 and dist <= range then
                local sObj = LivingSurvivorData.getOrCreateSurvivor(entry.id)
                local trustScore = (LivingRoster and LivingRoster.getTrustScore) and LivingRoster.getTrustScore(sObj) or 0.5
                local trust = math.floor(trustScore * 100 + 0.5)
                local canObey = trustScore >= 0.55
                table.insert(nearby, {
                    id = entry.id,
                    name = (sObj and sObj.fullname) or entry.name,
                    char = ch,
                    survivor = sObj,
                    dist = dist,
                    canObey = canObey,
                    trust = trust
                })
            end
        end
    end

    table.sort(nearby, function(a, b) return (a.dist or 999) < (b.dist or 999) end)
    return nearby
end

LivingWorldNPC.lastGroupSpokespersonId = nil

local GROUP_ORDER_REPLIES = {
    Seguindo = {
        survivor_clementine_01 = {
            ("T" .. string.char(225) .. " bom! Estou indo colada em voc" .. string.char(234) .. "!"),
            ("Beleza! Vamos todos juntos, n" .. string.char(227) .. "o fica muito longe!"),
            ("Pode deixar! J" .. string.char(225) .. " estou logo atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!")
        },
        survivor_kenny_01 = {
            "Ok, estou indo! Vamos cobrir sua retaguarda, parceiro!",
            ("Entendido! Pessoal, cola nele e olhos abertos!"),
            ("Certo, t" .. string.char(244) .. " na sua cola! Bora sair daqui!")
        },
        survivor_glenn_01 = {
            "Beleza, indo com voc" .. string.char(234) .. "! Eu fico de olho nos flancos!",
            "Copiado! Pessoal, vamos acompanhar o ritmo dele!",
            ("Certo, t" .. string.char(244) .. " indo! Se eu ver algum perigo na frente eu aviso!")
        },
        survivor_maggie_01 = {
            ("Combinado, estou logo atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!"),
            ("Ok, vamos juntos! Fiquem unidos, pessoal!"),
            ("Entendido! N" .. string.char(227) .. "o vamos perder voc" .. string.char(234) .. " de vista!")
        },
        survivor_rick_01 = {
            ("Formem fila! Seguindo voc" .. string.char(234) .. "."),
            ("Entendido. Pessoal, avancem em forma" .. string.char(231, 227) .. "o atr" .. string.char(225) .. "s dele."),
            ("Certo, estamos indo. Mantenham a guarda alta.")
        }
    },
    Aguardando = {
        survivor_clementine_01 = {
            "Certo! Vou ficar paradinha bem aqui esperando!",
            ("T" .. string.char(225) .. " bom, a gente segura aqui at" .. string.char(233) .. " voc" .. string.char(234) .. " voltar!"),
            ("Ok! N" .. string.char(227) .. "o saio daqui nem um passo!")
        },
        survivor_kenny_01 = {
            ("Beleza, mantendo posi" .. string.char(231, 227) .. "o aqui! Pode ir tranquilo!"),
            ("Ok, vamos segurar esse ponto. Qualquer coisa chama a gente!"),
            ("Entendido! Ningu" .. string.char(233) .. "m arreda o p" .. string.char(233) .. " daqui!")
        },
        survivor_glenn_01 = {
            "Pode deixar, vou vigiar esse ponto enquanto voc" .. string.char(234) .. " vai!",
            "Ok, ficando aqui! Se algum infectado aparecer eu dou conta!",
            "Beleza, esperando aqui! Volta inteiro, hein!"
        },
        survivor_maggie_01 = {
            ("Ok, vou ficar vigiando por aqui at" .. string.char(233) .. " voc" .. string.char(234) .. " chamar."),
            ("Combinado! A gente mant" .. string.char(233) .. "m a posi" .. string.char(231, 227) .. "o segura aqui!"),
            ("Certo, ficamos por aqui. Toma cuidado l" .. string.char(225) .. "!")
        },
        survivor_rick_01 = {
            ("Entendido. Guardando posi" .. string.char(231, 227) .. "o."),
            ("Pessoal, parem aqui e montem per" .. string.char(237) .. "metro."),
            ("Certo. Seguramos esse setor at" .. string.char(233) .. " sua pr" .. string.char(243) .. "xima ordem.")
        }
    },
    Combate = {
        survivor_clementine_01 = {
            "Pode deixar! Vou ajudar a acabar com esses monstros!",
            ("Estou pronta! N" .. string.char(227) .. "o vamos deixar eles chegarem perto!"),
            ("Vamos l" .. string.char(225) .. "! Vou te dar cobertura!")
        },
        survivor_kenny_01 = {
            ("Hora de limpar a " .. string.char(225) .. "rea! Acabem com esses desgra" .. string.char(231) .. "ados!"),
            ("Pode deixar comigo! N" .. string.char(227) .. "o vai sobrar um de p" .. string.char(233) .. "!"),
            ("Partiu pro combate! Pessoal, escolham seus alvos!")
        },
        survivor_glenn_01 = {
            ("Partindo pro ataque! Cuidado com os flancos, pessoal!"),
            ("Beleza, vamos derrubar todos eles antes que cerquem a gente!"),
            ("Entendido! Atacando agora!")
        },
        survivor_maggie_01 = {
            ("Estou pronta! N" .. string.char(227) .. "o deixem eles se aproximarem!"),
            ("Vamos limpar esse lugar! Protejam a Clarice!"),
            ("Certo, partindo pro ataque! Fiquem atentos!")
        },
        survivor_rick_01 = {
            ("Fogo livre! Derrubem todos os infectados!"),
            ("Ataquem em conjunto! N" .. string.char(227) .. "o deixem nenhum passar!"),
            ("Entendido. Limpando o per" .. string.char(237) .. "metro agora!")
        }
    },
    Recuar = {
        survivor_clementine_01 = {
            ("Recuando! Estou correndo de volta pra perto de voc" .. string.char(234) .. "!"),
            ("T" .. string.char(225) .. " bom, vamos sair daqui r" .. string.char(225) .. "pido!"),
            ("Voltando! Espera por mim!")
        },
        survivor_kenny_01 = {
            "Recuar! Todo mundo voltando, agora!",
            ("Saindo daqui! Pessoal, larguem eles e recuem!"),
            ("Boa ideia, tem muitos! Voltando pra voc" .. string.char(234) .. "!")
        },
        survivor_glenn_01 = {
            ("Saindo daqui! Voltando pra sua posi" .. string.char(231, 227) .. "o!"),
            ("Recuando! Todo mundo volta pro l" .. string.char(237) .. "der agora!"),
            ("Beleza, recuando r" .. string.char(225) .. "pido! Vamos sair dessa!")
        },
        survivor_maggie_01 = {
            "Recuando! Vem comigo, pessoal, r" .. string.char(225) .. "pido!",
            ("Voltando! N" .. string.char(227) .. "o fiquem pra tr" .. string.char(225) .. "s!"),
            ("Entendido, recuando agora!")
        },
        survivor_rick_01 = {
            ("Recuar! Reagrupar junto do l" .. string.char(237) .. "der agora!"),
            ("Abortar combate! Todo mundo recua em ordem!"),
            ("Recuando! Ningu" .. string.char(233) .. "m fica para tr" .. string.char(225) .. "s!")
        }
    },
    Silencio = {
        survivor_clementine_01 = {
            "Shh... vou ficar bem quietinha sem fazer barulho.",
            ("Combinado... ningu" .. string.char(233) .. "m fala nada agora."),
            "Entendido... sil" .. string.char(234) .. "ncio total."
        },
        survivor_kenny_01 = {
            ("Shh... entendido, sil" .. string.char(234) .. "ncio total."),
            ("Bico fechado, pessoal. Nem um pio."),
            ("Certo... vamos passar bem quietos.")
        },
        survivor_glenn_01 = {
            "Certo, bico fechado e passo leve.",
            ("Shh... sil" .. string.char(234) .. "ncio absoluto, pessoal."),
            "Entendido, sem fazer nenhum ru" .. string.char(237) .. "do."
        },
        survivor_maggie_01 = {
            ("Ok, sem fazer nenhum ru" .. string.char(237) .. "do."),
            ("Shh... todo mundo bem quieto agora."),
            ("Entendido. Sil" .. string.char(234) .. "ncio total.")
        },
        survivor_rick_01 = {
            ("Sil" .. string.char(234) .. "ncio no grupo. Olhos abertos."),
            ("Ningu" .. string.char(233) .. "m faz barulho. Avancem em sil" .. string.char(234) .. "ncio."),
            ("Copiado. Mantenham o sil" .. string.char(234) .. "ncio.")
        }
    },
    Furtivo = {
        survivor_clementine_01 = {
            "Me abaixando! Vamos bem devagarzinho.",
            "Ok! Andando agachada pra nenhum monstro ver a gente.",
            ("Entendido! Modo furtivo ativado!")
        },
        survivor_kenny_01 = {
            "Abaixando o perfil. Modo furtivo ativado.",
            ("Todo mundo agachado, pessoal. Devagar e sem pressa."),
            ("Certo, vamos passar despercebidos.")
        },
        survivor_glenn_01 = {
            ("Beleza, vamos sorrateiros sem chamar aten" .. string.char(231, 227) .. "o."),
            ("Agachado! Essa " .. string.char(233) .. " a minha especialidade."),
            ("Ok, pessoal, abaixem e sigam devagar!")
        },
        survivor_maggie_01 = {
            "Agachada e pronta. Vamos com calma.",
            ("Entendido, vamos bem baixinhos sem chamar aten" .. string.char(231, 227) .. "o."),
            "Ok! Todo mundo furtivo!"
        },
        survivor_rick_01 = {
            "Todo mundo abaixado. Avancem sem barulho.",
            ("Perfil baixo, pessoal. Fiquem fora da linha de vis" .. string.char(227) .. "o deles."),
            "Copiado. Modo furtivo."
        }
    },
    Escondida = {
        survivor_clementine_01 = {
            "Vou ficar bem escondidinha aqui sem me mexer!",
            ("T" .. string.char(225) .. " bom! Todo mundo escondido at" .. string.char(233) .. " passar o perigo!"),
            ("Certo! Ningu" .. string.char(233) .. "m vai achar a gente aqui!")
        },
        survivor_kenny_01 = {
            ("Abaixado e fora de vista. Ningu" .. string.char(233) .. "m vai ver a gente."),
            ("Ok, escondidos! Me chama quando a barra estiver limpa."),
            ("Entendido! Todo mundo escondido aqui!")
        },
        survivor_glenn_01 = {
            "Escondido! Me avisa quando estiver limpo.",
            ("Certo, saindo de vista agora!"),
            ("Beleza, vamos ficar escondidos e quietos aqui!")
        },
        survivor_maggie_01 = {
            ("Vou ficar escondida aqui em seguran" .. string.char(231) .. "a."),
            ("Ok, pessoal, fora de vista at" .. string.char(233) .. " ele dar o sinal!"),
            ("Combinado! Escondidos e atentos.")
        },
        survivor_rick_01 = {
            "Fora de vista. Aguardando sinal.",
            ("Todo mundo se esconde. N" .. string.char(227) .. "o se mexam at" .. string.char(233) .. " eu mandar."),
            ("Entendido. Posi" .. string.char(231, 227) .. "o oculta.")
        }
    },
    Vasculhar = {
        survivor_clementine_01 = {
            "Vou procurar comida e suprimentos aqui por perto!",
            ("Beleza! Se eu achar alguma coisa boa eu guardo na mochila!"),
            ("Deixa comigo! Tenho olhos bons pra achar suprimentos!")
        },
        survivor_kenny_01 = {
            ("Vou dar uma olhada nos arredores pra achar algo " .. string.char(250) .. "til!"),
            ("Bora vasculhar! Pessoal, peguem comida, " .. string.char(225) .. "gua e muni" .. string.char(231, 227) .. "o!"),
            ("Certo, vamos saquear o que sobrou por aqui!")
        },
        survivor_glenn_01 = {
            ("Deixa comigo, sou " .. string.char(243) .. "timo pra vasculhar!"),
            ("Beleza! Vou checar tudo por perto e ver o que encontramos!"),
            ("Pode deixar! Vamos achar bons suprimentos aqui!")
        },
        survivor_maggie_01 = {
            ("Vou procurar suprimentos e itens m" .. string.char(233) .. "dicos por aqui."),
            ("Ok! Vamos ver o que ainda d" .. string.char(225) .. " pra aproveitar nesse lugar."),
            ("Combinado, vasculhando a " .. string.char(225) .. "rea!")
        },
        survivor_rick_01 = {
            ("Vasculhando o per" .. string.char(237) .. "metro. Fiquem atentos."),
            ("Pessoal, procurem suprimentos r" .. string.char(225) .. "pido e n" .. string.char(227) .. "o se afastem demais."),
            ("Entendido. Vamos recolher tudo que for essencial.")
        }
    },
    EntrarCarro = {
        survivor_clementine_01 = {
            "Estou entrando no carro! Vamos embora!",
            ("J" .. string.char(225) .. " estou indo pro banco do passageiro!")
        },
        survivor_kenny_01 = {
            ("Bora pro carro! Pessoal, hora de cair na estrada!"),
            ("Entendido! Indo pro ve" .. string.char(237) .. "culo agora!")
        },
        survivor_glenn_01 = {
            ("Indo pro carro! Se precisar de um mec" .. string.char(226) .. "nico, t" .. string.char(244) .. " aqui!"),
            ("Beleza, acompanhando o comboio!")
        },
        survivor_maggie_01 = {
            ("Vamos pro carro! Todo mundo junto!"),
            ("Entendido, indo pro ve" .. string.char(237) .. "culo!")
        },
        survivor_rick_01 = {
            ("Pessoal, embarquem e mantenham a forma" .. string.char(231, 227) .. "o!"),
            ("Copiado. Movendo para o ve" .. string.char(237) .. "culo.")
        }
    },
    SairCarro = {
        survivor_clementine_01 = {
            "Saindo do carro! Fico bem pertinho de voc" .. string.char(234) .. "!",
            "Pronto, j" .. string.char(225) .. " desci do carro!"
        },
        survivor_kenny_01 = {
            "Fora do carro! Pessoal, chequem os arredores!",
            ("Descendo! Armas prontas, galera!")
        },
        survivor_glenn_01 = {
            "Desembarcando! Vou dar uma olhada no per" .. string.char(237) .. "metro!",
            "Fora e formando guarda!"
        },
        survivor_maggie_01 = {
            "Saindo do carro! Fiquem atentos aos lados!",
            "Pronto, estamos todos fora!"
        },
        survivor_rick_01 = {
            ("Desembarcar! Formem per" .. string.char(237) .. "metro ao redor do ve" .. string.char(237) .. "culo."),
            "Fora do carro. Olhos abertos."
        }
    },
    FalaLivre = {
        survivor_clementine_01 = {
            ("Ouvi sim! Estou bem aqui com voc" .. string.char(234) .. "!"),
            ("Pode contar com a gente! Estamos todos te ouvindo!"),
            ("Entendido! Vamos ficar juntos nessa!")
        },
        survivor_kenny_01 = {
            "Copiado, parceiro! A gente t" .. string.char(225) .. " contigo!",
            "Ouvi alto e claro! Pode contar com o grupo!",
            ("Beleza! Estamos prontos pro que der e vier!")
        },
        survivor_glenn_01 = {
            "Copiado! Todo mundo na escuta aqui!",
            ("Beleza, entendido! Vamos manter o foco!"),
            ("Certo! Qualquer coisa " .. string.char(233) .. " s" .. string.char(243) .. " dar o sinal!")
        },
        survivor_maggie_01 = {
            "Entendido! Estamos todos com voc" .. string.char(234) .. "!",
            ("Ouvimos sim! Vamos cuidar uns dos outros!"),
            ("Certo, pode contar conosco!")
        },
        survivor_rick_01 = {
            "Copiado. O grupo est" .. string.char(225) .. " pronto.",
            ("Entendido. Seguimos o seu plano."),
            ("Alto e claro. Estamos todos juntos nisso.")
        }
    }
}

local function pickRandomFromList(list)
    if not list or #list == 0 then return nil end
    if #list == 1 then return list[1] end
    local idx = 1
    if type(ZombRand) == "function" then
        idx = ZombRand(#list) + 1
    else
        idx = math.random(1, #list)
    end
    return list[idx] or list[1]
end

local function pickGroupSpokesperson(candidates)
    if not candidates or #candidates == 0 then return nil end
    if #candidates == 1 then
        LivingWorldNPC.lastGroupSpokespersonId = candidates[1].id
        return candidates[1]
    end
    -- Evita escolher exatamente o mesmo personagem duas vezes seguidas para parecer uma conversa natural de grupo!
    local pool = {}
    for _, c in ipairs(candidates) do
        if c.id ~= LivingWorldNPC.lastGroupSpokespersonId then
            table.insert(pool, c)
        end
    end
    if #pool == 0 then pool = candidates end
    local chosen = pickRandomFromList(pool)
    if chosen then
        LivingWorldNPC.lastGroupSpokespersonId = chosen.id
    end
    return chosen
end

local function pickGroupReplyText(orderKey, survivorId)
    local byOrder = GROUP_ORDER_REPLIES[orderKey]
    if byOrder and byOrder[survivorId] then
        local val = byOrder[survivorId]
        if type(val) == "table" then
            return pickRandomFromList(val)
        elseif type(val) == "string" then
            return val
        end
    end
    return ("Entendido! Ordem: " .. tostring(orderKey))
end

local function emitSpokespersonVoiceAndOverhead(chosen, replyTxt, mood, skipVoice)
    if not chosen or not replyTxt or replyTxt == "" then return end
    if chosen.id == "survivor_clementine_01" then
        LivingWorldNPC.sayOverhead("Clarice: " .. replyTxt)
    else
        LivingWorldNPC.sayCompanionOverhead(chosen.id, chosen.name .. ": " .. replyTxt)
    end

    if not skipVoice and LivingBridgeClient and type(LivingBridgeClient.sendProactiveVoice) == "function" then
        local uiBusy = (LivingDialogueUI and LivingDialogueUI.instance and (LivingDialogueUI.instance.isAwaitingResponse or LivingDialogueUI.instance.isRecordingMic))
        if not uiBusy then
            LivingBridgeClient.sendProactiveVoice(LivingFixText(replyTxt), mood or "HOPEFUL", "FACE_TO_FACE", chosen.survivor)
        end
    end
end

function LivingWorldNPC.issueGroupOrder(orderKey, player, maxRange, customShout)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return { count = 0, names = {} } end

    local nearby = LivingWorldNPC.getNearbyGroupSurvivors(p, maxRange)
    if #nearby == 0 then
        LivingPlayerSay(p, ("Nenhum sobrevivente do grupo est" .. string.char(225) .. " perto o suficiente (at" .. string.char(233) .. " 18m) para ouvir!"))
        return { count = 0, names = {} }
    end

    local shoutText = customShout
    if not shoutText or shoutText == "" then
        local defaultShouts = {
            Seguindo    = "Pessoal, me sigam!",
            Aguardando  = "Pessoal, fiquem aqui!",
            Combate     = "Pessoal, ataquem e defendam a " .. string.char(225) .. "rea!",
            Recuar      = "Pessoal, recuar! Voltem pra perto de mim agora!",
            Silencio    = ("Shh! Pessoal, fa" .. string.char(231) .. "am sil" .. string.char(234) .. "ncio total!"),
            Furtivo     = "Pessoal, todo mundo abaixado em modo furtivo!",
            Escondida   = "Pessoal, escondam-se aqui e fiquem fora de vista!",
            Vasculhar   = "Pessoal, procurem suprimentos por perto!",
            EntrarCarro = ("Pessoal, vamos pro ve" .. string.char(237) .. "culo!"),
            SairCarro   = ("Pessoal, saiam do ve" .. string.char(237) .. "culo e formem guarda!"),
            Curar       = ("Pessoal, preciso de ajuda com curativos!"),
            Status      = ("Pessoal, me passem o relat" .. string.char(243) .. "rio de situa" .. string.char(231, 227) .. "o!")
        }
        shoutText = defaultShouts[orderKey] or ("Pessoal, aten" .. string.char(231, 227) .. "o!")
    end

    LivingPlayerSay(p, "[Grupo] " .. shoutText)

    local obeyedEntries = {}
    local obeyedNames = {}
    local healerEntry = nil
    local healedOnce = false

    for idx, entry in ipairs(nearby) do
        local sId = entry.id
        local sObj = entry.survivor
        local ch = entry.char

        if ch and type(ch.faceThisObject) == "function" then
            pcall(ch.faceThisObject, ch, p)
        end

        if orderKey == "Status" then
            local hp = (sObj and sObj.needs and tonumber(sObj.needs.health)) or 95
            local ord = (sObj and sObj.state and sObj.state.currentOrder) or "Aguardando"
            local msg = ("Vida: " .. tostring(hp) .. "% | Ordem: " .. tostring(ord) .. " | Pronto!")
            if sId == "survivor_clementine_01" then
                LivingWorldNPC.sayOverhead("Clarice: " .. msg)
            else
                LivingWorldNPC.sayCompanionOverhead(sId, entry.name .. ": " .. msg)
            end
            table.insert(obeyedEntries, entry)
            table.insert(obeyedNames, entry.name)
        elseif orderKey == "Curar" then
            if not healedOnce and (sId == "survivor_maggie_01" or sId == "survivor_clementine_01") and entry.canObey then
                healedOnce = true
                healerEntry = entry
                LivingWorldNPC.performFirstAid(p)
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            elseif entry.canObey then
                LivingWorldNPC.playVisualAnimation(ch, "ALifeAgreeNod", "yes", 800)
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            end
        elseif orderKey == "EntrarCarro" then
            if sId == "survivor_clementine_01" then
                LivingWorldNPC.enterVehicle(p, ch)
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            elseif entry.canObey then
                LivingWorldNPC.setCompanionOrder(sId, "Seguindo")
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            end
        elseif orderKey == "SairCarro" then
            if sId == "survivor_clementine_01" then
                LivingWorldNPC.exitVehicle(p, ch)
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            elseif entry.canObey then
                LivingWorldNPC.setCompanionOrder(sId, "Seguindo")
                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            end
        else
            local targetOrder = (orderKey == "Recuar") and "Seguindo" or orderKey
            if entry.canObey or targetOrder == "Aguardando" then
                if sId == "survivor_clementine_01" then
                    if orderKey ~= "Silencio" then LivingWorldNPC.quietMode = false end
                    LivingWorldNPC.setOrder(targetOrder, true)
                else
                    sObj.state = sObj.state or {}
                    sObj.state.currentOrder = targetOrder
                    LivingQuestState.syncSurvivorToSave(sObj)
                    applyOrderToCompanionChar(ch, targetOrder, p, idx + 1)
                end

                local animBump = "ALifeAgreeNod"
                local animPreset = "yes"
                if orderKey == "Combate" then
                    animBump = "ALifeReadyKneel"
                    animPreset = "ready_kneel"
                elseif orderKey == "Recuar" or orderKey == "Seguindo" then
                    animBump = "ALifeWaveGreet"
                    animPreset = "wave"
                end
                LivingWorldNPC.playVisualAnimation(ch, animBump, animPreset, 850)

                table.insert(obeyedEntries, entry)
                table.insert(obeyedNames, entry.name)
            else
                LivingWorldNPC.sayCompanionOverhead(sId, entry.name .. (": Ainda n" .. string.char(227) .. "o confio o bastante (") .. tostring(entry.trust) .. "%/60%).")
            end
        end
    end

    -- Apenas UM personagem escolhido aleatoriamente entre os presentes responde em voz alta de forma natural!
    if #obeyedEntries > 0 and orderKey ~= "Status" then
        local spokesperson = nil
        local replyTxt = nil
        if orderKey == "Curar" and healerEntry then
            spokesperson = healerEntry
            replyTxt = (healerEntry.id == "survivor_maggie_01")
                and ("Deixa comigo, sou m" .. string.char(233) .. "dica! Estou cuidando dos seus ferimentos agora!")
                or ("Estou indo ajudar com os curativos! Fica parado um segundinho!")
        else
            spokesperson = pickGroupSpokesperson(obeyedEntries)
            if spokesperson then
                replyTxt = pickGroupReplyText(orderKey, spokesperson.id)
            end
        end

        if spokesperson and replyTxt then
            local mood = (orderKey == "Combate" or orderKey == "Recuar") and "SCARED" or "HOPEFUL"
            emitSpokespersonVoiceAndOverhead(spokesperson, replyTxt, mood, (orderKey == "Silencio"))

            for _, entry in ipairs(obeyedEntries) do
                if entry.survivor and LivingSurvivorData and LivingSurvivorData.addMessage then
                    LivingSurvivorData.addMessage(entry.survivor, ("Voc" .. string.char(234) .. " [Ordem ao Grupo]"), true, LivingFixText(shoutText))
                    if entry.id == spokesperson.id then
                        LivingSurvivorData.addMessage(entry.survivor, spokesperson.name, false, LivingFixText(replyTxt))
                    end
                end
            end
        end
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end

    return { count = #obeyedNames, names = obeyedNames }
end

-- =========================================================================
-- ORDENS ESPECIFICAS DE LIDERANCA EM CASA / LOCAL (COMIDA, ARMAS, PORTA, REMEDIOS)
-- =========================================================================

local function findNearestDoorSquare(char, maxRadius)
    if not char then return nil end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local cx, cy, cz = math.floor(char:getX()), math.floor(char:getY()), math.floor((tonumber(char:getZ()) or 0) + 0.5)
    local r = maxRadius or 14
    local bestSq, bestDist = nil, 9999
    for dx = -r, r do
        for dy = -r, r do
            local sq = cell:getGridSquare(cx + dx, cy + dy, cz)
            if sq and type(sq.getObjects) == "function" then
                local objs = sq:getObjects()
                if objs and type(objs.size) == "function" and type(objs.get) == "function" then
                    for i = 0, objs:size() - 1 do
                        local obj = objs:get(i)
                        if obj and type(instanceof) == "function" and instanceof(obj, "IsoDoor") then
                            local d = math.sqrt(dx * dx + dy * dy)
                            if d < bestDist then
                                bestDist = d
                                bestSq = sq
                            end
                        end
                    end
                end
            end
        end
    end
    return bestSq
end

function LivingWorldNPC.tickGuardDoor(char, p)
    if not char or char:isDead() then return end
    local md = type(char.getModData) == "function" and char:getModData() or nil
    if not md then return end

    if not md.guardDoorX or not md.guardDoorY then
        local dSq = findNearestDoorSquare(char, 14) or (p and findNearestDoorSquare(p, 14))
        if dSq then
            md.guardDoorX = dSq:getX() + 0.5
            md.guardDoorY = dSq:getY() + 0.5
            md.guardDoorZ = dSq:getZ()
        else
            md.guardDoorX = char:getX()
            md.guardDoorY = char:getY()
            md.guardDoorZ = math.floor((tonumber(char:getZ()) or 0) + 0.5)
        end
    end

    local cx, cy = char:getX(), char:getY()
    local dist = math.sqrt((cx - md.guardDoorX)^2 + (cy - md.guardDoorY)^2)
    if dist > 1.35 then
        if type(char.pathToLocationF) == "function" then
            pcall(char.pathToLocationF, char, md.guardDoorX, md.guardDoorY, md.guardDoorZ or 0)
            md.isMoving = true
        end
    else
        LivingWorldNPC.stopMove(char)
        md.isMoving = false
        LivingWorldNPC.equipWeaponIfAvailable(char)
    end
end

local DIRECTED_NAME_MAP = {
    { pattern = "clarice", id = "survivor_clementine_01", name = "Clarice" },
    { pattern = "frank",   id = "survivor_kenny_01",      name = "Frank" },
    { pattern = "daniel",  id = "survivor_glenn_01",      name = "Daniel" },
    { pattern = "hannah",  id = "survivor_maggie_01",     name = "Hannah" },
    { pattern = "marcus",  id = "survivor_rick_01",       name = "Marcus Vance" },
    { pattern = "xerife",  id = "survivor_rick_01",       name = "Marcus Vance" }
}

function LivingWorldNPC.tryExecuteDirectedOrders(rawText, player, maxRange)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return nil end

    local nearby = LivingWorldNPC.getNearbyGroupSurvivors(p, maxRange)
    if #nearby == 0 then return nil end

    local nearbyById = {}
    for _, e in ipairs(nearby) do nearbyById[e.id] = e end

    -- Divide frases compostas por virgula ou ponto-e-virgula (ex: "Clarice procure comida, Daniel vigie a porta")
    local segments = {}
    for seg in string.gmatch(tostring(rawText or ""), "[^,;]+") do
        local cleanSeg = string.gsub(seg, "^%s*(.-)%s*$", "%1")
        if cleanSeg ~= "" then table.insert(segments, cleanSeg) end
    end
    if #segments == 0 then return nil end

    local matchedNames = {}
    local spokenEntry = nil
    local spokenReply = nil

    for _, seg in ipairs(segments) do
        local low = string.lower(seg)
        local targetEntry = nil
        for _, nm in ipairs(DIRECTED_NAME_MAP) do
            if string.find(low, nm.pattern, 1, true) and nearbyById[nm.id] then
                targetEntry = nearbyById[nm.id]
                break
            end
        end

        if targetEntry and targetEntry.canObey then
            local sId = targetEntry.id
            local sObj = targetEntry.survivor
            local ch = targetEntry.char
            local md = (ch and type(ch.getModData) == "function") and ch:getModData() or nil
            local floorHint = string.find(low, "segundo andar") and " no segundo andar" or ""

            local orderToSet = nil
            local replyTxt = nil

            if string.find(low, "vigi") or string.find(low, "porta") or string.find(low, "entrada") or string.find(low, "guard") then
                orderToSet = "VigiarPorta"
                if md then md.guardDoorX = nil; md.guardDoorY = nil end
                replyTxt = ("Pode deixar, l" .. string.char(237) .. "der! Vou vigiar a porta agora e n" .. string.char(227) .. "o deixo nada passar!")
            elseif string.find(low, "arma") or string.find(low, "muni") then
                orderToSet = "Vasculhar"
                if md then md.scavengeFocus = "WEAPONS" end
                replyTxt = ("Entendido! Vou procurar armas e muni" .. string.char(231, 227) .. "o" .. floorHint .. " agora mesmo!")
            elseif string.find(low, "remed") or string.find(low, "rem" .. string.char(233) .. "d") or string.find(low, "curat") or string.find(low, "medic") or string.find(low, "atadura") then
                orderToSet = "Vasculhar"
                if md then md.scavengeFocus = "MEDICAL" end
                replyTxt = ("Pode deixar! Vou procurar rem" .. string.char(233) .. "dios e suprimentos m" .. string.char(233) .. "dicos" .. floorHint .. "!")
            elseif string.find(low, "comida") or string.find(low, "agua") or string.find(low, string.char(225) .. "gua") or string.find(low, "supriment") or string.find(low, "procur") or string.find(low, "vasculh") then
                orderToSet = "Vasculhar"
                if md then md.scavengeFocus = "FOOD_WATER" end
                replyTxt = ("Combinado! Vou procurar comida, " .. string.char(225) .. "gua e suprimentos" .. floorHint .. "!")
            elseif string.find(low, "ataq") or string.find(low, "defend") or string.find(low, "cubr") then
                orderToSet = "Combate"
                replyTxt = ("Entendido! Arma pronta, cobrindo o per" .. string.char(237) .. "metro agora!")
            elseif string.find(low, "fique") or string.find(low, "esper") or string.find(low, "aguard") then
                orderToSet = "Aguardando"
                replyTxt = ("Certo! Vou ficar aqui aguardando sua pr" .. string.char(243) .. "xima ordem!")
            elseif string.find(low, "siga") or string.find(low, "vem") or string.find(low, "comigo") then
                orderToSet = "Seguindo"
                replyTxt = ("Ok, estou indo logo atr" .. string.char(225) .. "s de voc" .. string.char(234) .. "!")
            elseif string.find(low, "silenc") or string.find(low, "quiet") then
                orderToSet = "Silencio"
                replyTxt = ("Shh... entendido, sil" .. string.char(234) .. "ncio total.")
            end

            if orderToSet then
                if sId == "survivor_clementine_01" then
                    if orderToSet ~= "Silencio" then LivingWorldNPC.quietMode = false end
                    LivingWorldNPC.setOrder(orderToSet, true)
                else
                    sObj.state = sObj.state or {}
                    sObj.state.currentOrder = orderToSet
                    LivingQuestState.syncSurvivorToSave(sObj)
                    if orderToSet ~= "VigiarPorta" then
                        applyOrderToCompanionChar(ch, orderToSet, p, 2)
                    end
                end
                if ch and type(ch.faceThisObject) == "function" then pcall(ch.faceThisObject, ch, p) end
                LivingWorldNPC.playVisualAnimation(ch, "ALifeAgreeNod", "yes", 850)
                if sObj and LivingSurvivorData and LivingSurvivorData.addMessage then
                    LivingSurvivorData.addMessage(sObj, ("Voc" .. string.char(234) .. " [L" .. string.char(237) .. "der]"), true, LivingFixText(seg))
                    LivingSurvivorData.addMessage(sObj, targetEntry.name, false, LivingFixText(replyTxt))
                end
                table.insert(matchedNames, targetEntry.name)
                spokenEntry = targetEntry
                spokenReply = replyTxt
            end
        end
    end

    if #matchedNames > 0 then
        LivingPlayerSay(p, "[L" .. string.char(237) .. "der] " .. tostring(rawText))
        if spokenEntry and spokenReply then
            emitSpokespersonVoiceAndOverhead(spokenEntry, spokenReply, "HOPEFUL", false)
        end
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
            LivingDialogueUI.instance:refreshDialogueDisplay()
        end
        return { count = #matchedNames, names = matchedNames }
    end
    return nil
end

function LivingWorldNPC.speakToNearbyGroup(rawText, player, maxRange)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return { count = 0, names = {} } end
    local txt = tostring(rawText or "")
    txt = string.gsub(txt, "^%s*(.-)%s*$", "%1")
    if txt == "" then return { count = 0, names = {} } end

    -- Primeiro verifica se o lider deu ordens especificas direcionadas por nome (ex: "Clarice procure comida, Daniel vigie a porta")
    local directedRes = LivingWorldNPC.tryExecuteDirectedOrders(txt, p, maxRange)
    if directedRes and directedRes.count > 0 then
        return directedRes
    end

    local lower = string.lower(txt)
    if string.find(lower, "recu") or string.find(lower, "voltem") or string.find(lower, "fujam") or string.find(lower, "corram") then
        return LivingWorldNPC.issueGroupOrder("Recuar", p, maxRange, txt)
    elseif string.find(lower, "ataq") or string.find(lower, "lute") or string.find(lower, "matem") or string.find(lower, "defend") or string.find(lower, "combate") then
        return LivingWorldNPC.issueGroupOrder("Combate", p, maxRange, txt)
    elseif string.find(lower, "silenc") or string.find(lower, "quiet") or string.find(lower, "shh") or string.find(lower, "calad") then
        return LivingWorldNPC.issueGroupOrder("Silencio", p, maxRange, txt)
    elseif string.find(lower, "abaix") or string.find(lower, "agach") or string.find(lower, "furtiv") then
        return LivingWorldNPC.issueGroupOrder("Furtivo", p, maxRange, txt)
    elseif string.find(lower, "escond") then
        return LivingWorldNPC.issueGroupOrder("Escondida", p, maxRange, txt)
    elseif string.find(lower, "vasculh") or string.find(lower, "procur") or string.find(lower, "supriment") then
        return LivingWorldNPC.issueGroupOrder("Vasculhar", p, maxRange, txt)
    elseif string.find(lower, "fiquem") or string.find(lower, "parem") or string.find(lower, "aguard") or string.find(lower, "esperem") then
        return LivingWorldNPC.issueGroupOrder("Aguardando", p, maxRange, txt)
    elseif string.find(lower, "sigam") or string.find(lower, "venham") or string.find(lower, "vamos") or string.find(lower, "comigo") then
        return LivingWorldNPC.issueGroupOrder("Seguindo", p, maxRange, txt)
    elseif string.find(lower, "sair do carro") or string.find(lower, "saiam do carro") then
        return LivingWorldNPC.issueGroupOrder("SairCarro", p, maxRange, txt)
    elseif string.find(lower, "carro") or string.find(lower, "veiculo") then
        return LivingWorldNPC.issueGroupOrder("EntrarCarro", p, maxRange, txt)
    elseif string.find(lower, "curat") or string.find(lower, "curem") or string.find(lower, "machuc") then
        return LivingWorldNPC.issueGroupOrder("Curar", p, maxRange, txt)
    elseif string.find(lower, "status") or string.find(lower, "relat") or string.find(lower, "como voc") then
        return LivingWorldNPC.issueGroupOrder("Status", p, maxRange, txt)
    end

    -- Fala livre para todos os NPCs proximos: todos olham e concordam, e UM deles responde aleatoriamente de forma natural!
    local nearby = LivingWorldNPC.getNearbyGroupSurvivors(p, maxRange)
    if #nearby == 0 then
        LivingPlayerSay(p, ("Nenhum sobrevivente do grupo est" .. string.char(225) .. " perto o suficiente (at" .. string.char(233) .. " 18m) para ouvir!"))
        return { count = 0, names = {} }
    end

    LivingPlayerSay(p, "[Grupo] " .. txt)
    local names = {}
    for _, entry in ipairs(nearby) do
        local ch = entry.char
        if ch and type(ch.faceThisObject) == "function" then pcall(ch.faceThisObject, ch, p) end
        LivingWorldNPC.playVisualAnimation(ch, "ALifeAgreeNod", "yes", 800)
        table.insert(names, entry.name)
    end

    local spokesperson = pickGroupSpokesperson(nearby)
    if spokesperson then
        local ack = pickGroupReplyText("FalaLivre", spokesperson.id)
        emitSpokespersonVoiceAndOverhead(spokesperson, ack, "HOPEFUL", false)
        for _, entry in ipairs(nearby) do
            if entry.survivor and LivingSurvivorData and LivingSurvivorData.addMessage then
                LivingSurvivorData.addMessage(entry.survivor, ("Voc" .. string.char(234) .. " [Para o Grupo]"), true, LivingFixText(txt))
                if entry.id == spokesperson.id then
                    LivingSurvivorData.addMessage(entry.survivor, spokesperson.name, false, LivingFixText(ack))
                end
            end
        end
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end
    return { count = #names, names = names }
end

function LivingWorldNPC.tickAllCompanions(p)
    if not p or p:isDead() then return end
    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()

    for idx, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
        local char = LivingWorldNPC.findExistingCompanion(sId)
        if char and not char:isDead() then
            local s = LivingSurvivorData.getOrCreateSurvivor(sId)
            local trust = (s.trust and tonumber(s.trust.playerLevel)) or 25
            local order = (trust >= 60 and s.state and s.state.currentOrder) or "Aguardando"

            local cX, cY, cZ = char:getX(), char:getY(), char:getZ()
            local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
            local dZ = math.abs((pZ or 0) - (cZ or 0))
            local followDist = 2.6 + (idx * 0.45)

            if order == "Combate" then
                LivingWorldNPC.tickCombat(char, p)
            elseif order == "VigiarPorta" then
                LivingWorldNPC.tickGuardDoor(char, p)
            elseif order == "Vasculhar" then
                LivingWorldNPC.tickScavenge(char, p)
            elseif order == "Seguindo" or order == "Furtivo" or order == "Silencio" then
                if order == "Furtivo" then
                    LivingWorldNPC.setCrouch(char, true)
                elseif type(p.isSneaking) == "function" and p:isSneaking() then
                    LivingWorldNPC.setCrouch(char, true)
                else
                    LivingWorldNPC.setCrouch(char, false)
                end
                local isRun = (order ~= "Furtivo") and (p:isRunning() or p:isSprinting() or dist > 6.5)
                LivingWorldNPC.stepFollowTowardPlayer(char, p, followDist, isRun, idx + 1)
            else
                LivingWorldNPC.stopMove(char)
                if order == "Escondida" then
                    LivingWorldNPC.setCrouch(char, true)
                else
                    LivingWorldNPC.setCrouch(char, false)
                end
                local md = type(char.getModData) == "function" and char:getModData() or nil
                if md and md.anchorX and md.anchorY then
                    local drift = math.sqrt((cX - md.anchorX)^2 + (cY - md.anchorY)^2)
                    if drift > 0.75 or (md.anchorZ and math.floor(cZ or 0) ~= math.floor(md.anchorZ)) then
                        LivingWorldNPC.moveCharacterInstant(char, md.anchorX, md.anchorY, md.anchorZ or cZ)
                    end
                end
                if dist <= 6.0 and dZ == 0 and type(char.faceThisObject) == "function" then
                    pcall(char.faceThisObject, char, p)
                end
            end

            local mdNow = type(char.getModData) == "function" and char:getModData() or nil
            local isMovingNow = (mdNow and mdNow.isMoving == true)
                or ((order == "Seguindo" or order == "Furtivo" or order == "Silencio") and dist > followDist)
            local runNow = isMovingNow and (order ~= "Furtivo") and (dist > 6.5 or p:isRunning() or p:isSprinting())
            LivingWorldNPC.maintainHumanPosture(char, isMovingNow, runNow)
            LivingWorldNPC.tickSurvivorNeedsAndDamage(char, s, p)

            local qd = LivingQuestState.getData()
            qd.companionWorldPositions = type(qd.companionWorldPositions) == "table" and qd.companionWorldPositions or {}
            qd.companionWorldPositions[sId] = {
                x = cX,
                y = cY,
                z = math.floor((cZ or 0) + 0.5),
                active = true
            }
        end
    end
end

-- Teleportes de Debug para testar Kenny (Rosewood), Glenn & Maggie (Riverside) e Rick (West Point)
function LivingWorldNPC.debugTeleportToCompanion(player, survivorId)
    local p = player or getPlayer()
    if not p then return end
    local loc = LivingQuestState.COMPANION_LOCATIONS[survivorId]
    if not loc then return end

    local qData = LivingQuestState.getData()
    qData.stage = LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND
    qData.parentsFoundDead = true
    qData.toldClemParentsDead = true
    if (tonumber(qData.act3Step) or 0) < (loc.unlockStep or 1) then
        qData.act3Step = loc.unlockStep or 1
    end

    LivingWorldNPC.pendingSafeArrival = {
        mode = "COMPANION",
        x = loc.x,
        y = loc.y,
        z = loc.z or 0,
        ticksLeft = 420,
        settled = false,
        graceTicks = 30,
        companionId = survivorId,
        announce = "Chegando em " .. tostring(loc.placeName) .. " (" .. tostring(loc.city) .. ") para encontrar " .. tostring(loc.name) .. "!"
    }
    LivingWorldNPC.moveCharacterInstant(p, loc.x, loc.y, loc.z or 0)
end

-- Dispara a reacao dramatica do jogador ao descobrir Ed e Diana mortos no Saguao do Aeroporto de Louisville
local function triggerParentsFoundDeadReaction(p)
    if LivingWorldNPC.announcedParentsDead then return end
    LivingWorldNPC.announcedParentsDead = true

    if LivingQuestState and LivingQuestState.giveParentsLetterToPlayer then
        LivingQuestState.giveParentsLetterToPlayer(p)
    end

    LivingPlayerSay(p, ("Meu Deus... S" .. string.char(227) .. "o Guilherme (Gui) e Cristiane (Cris), os pais da Clarice, mortos aqui no Sagu" .. string.char(227) .. "o do Aeroporto! Encontrei uma Carta de Despedida deles para entregar em m" .. string.char(227) .. "os para a Clarice!"))

    local s = LivingSurvivorData.getOrCreateMock()
    local sceneNote = ("[Sagu" .. string.char(227) .. "o do Aeroporto Internacional de Louisville]: Voc" .. string.char(234) .. " encontrou os corpos de Guilherme (Gui) e Cristiane (Cris) abra" .. string.char(231) .. "ados perto das malas de viagem e recolheu a 'Carta de Despedida dos Pais da Clarice'. Voc" .. string.char(234) .. " pode clicar com o bot" .. string.char(227) .. "o direito na carta no invent" .. string.char(225) .. "rio para l" .. string.char(234) .. "-la. Avise a Clarice pelo Walkie-Talkie (102.2 MHz) e volte at" .. string.char(233) .. " ela para ENTREGAR A CARTA EM M" .. string.char(195) .. "OS para que ela mesma a leia!")
    LivingSurvivorData.addMessage(s, "Descoberta", false, sceneNote, true)

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:updateQuickButtonLabels()
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end
end

-- =========================================================================
-- RESTAURACAO AUTOMATICA APOS SAIR E ENTRAR NO JOGO (REMOVE ZUMBI CLONE E RESTAURA A CLEM!)
-- =========================================================================

local function purgeDeserializedZombieCloneNear(x, y, z, radiusTiles)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return 0 end
    local zList = cell:getZombieList()
    if not zList or type(zList.size) ~= "function" or type(zList.get) ~= "function" then return 0 end

    local removed = 0
    local rSq = (radiusTiles or 3.5) * (radiusTiles or 3.5)
    local fz = math.floor(tonumber(z) or 0)

    for i = zList:size() - 1, 0, -1 do
        local zb = zList:get(i)
        if zb and not LivingWorldNPC.isLivingSurvivorShell(zb) then
            local dz = math.abs(math.floor(tonumber(zb:getZ()) or 0) - fz)
            if dz == 0 then
                local dx = (tonumber(zb:getX()) or 0) - x
                local dy = (tonumber(zb:getY()) or 0) - y
                if (dx * dx + dy * dy) <= rSq then
                    pcall(function()
                        if type(zb.removeFromWorld) == "function" then zb:removeFromWorld() end
                        if type(zb.removeFromSquare) == "function" then zb:removeFromSquare() end
                    end)
                    removed = removed + 1
                end
            end
        end
    end
    return removed
end

local function isActiveFollowOrder(orderName)
    return orderName == "Seguindo"
        or orderName == "Furtivo"
        or orderName == "Silencio"
        or orderName == "Combate"
        or orderName == "NoCarro"
        or orderName == "Vasculhar"
        or orderName == "VigiarPorta"
        or orderName == "Recuar"
end

function LivingWorldNPC.restoreSurvivorsAfterLoad(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or (type(p.isDead) == "function" and p:isDead()) then return end

    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return end

    local qData = LivingQuestState.getData()
    local s = LivingSurvivorData.getOrCreateMock()
    local order = (s and s.state and s.state.currentOrder) or "Aguardando"

    -- 1. Restaura a Clarice automaticamente se ela ja tinha sido spawnada na partida antes de deslogar/recarregar!
    local existingClem = LivingWorldNPC.findExistingElena()
    if not existingClem then
        local wasActive = (qData.clemWasActiveInWorld == true)
            or (qData.clemSpawnedInHouse == true)
            or (not LivingQuestState.isClemAloneInHouse(qData.stage))

        if wasActive then
            local targetX = tonumber(qData.clemLastX) or tonumber(qData.clemHouseX)
            local targetY = tonumber(qData.clemLastY) or tonumber(qData.clemHouseY)
            local targetZ = math.floor(tonumber(qData.clemLastZ) or tonumber(qData.clemHouseZ) or 0)

            local isFollowOrder = isActiveFollowOrder(order)
            local sq = nil

            if targetX and targetY then
                local distToTarget = math.sqrt((p:getX() - targetX)^2 + (p:getY() - targetY)^2)
                if distToTarget <= 75.0 then
                    sq = cell:getGridSquare(math.floor(targetX), math.floor(targetY), targetZ)
                    if not sq or not LivingWorldNPC.isStandableSquare(sq) then
                        sq = LivingWorldNPC.findSafeSquareNear(math.floor(targetX), math.floor(targetY), targetZ)
                    end
                end
            end

            -- Se a Clarice estava acompanhando o jogador (Seguindo/Combate/NoCarro/etc.) e o tile salvo
            -- nao carregou ou ficou longe, restaura com seguranca ao lado do jogador para nunca sumir!
            if not sq and isFollowOrder then
                targetX = p:getX() + 1.0
                targetY = p:getY() + 1.0
                targetZ = math.floor(tonumber(p:getZ()) or 0)
                sq = LivingWorldNPC.findSafeSquareNear(targetX, targetY, targetZ) or (type(p.getSquare) == "function" and p:getSquare() or nil)
            end

            if sq then
                -- Remove o zumbi desserializado que o Project Zomboid colocou no lugar da Clarice ao carregar o save!
                if targetX and targetY then
                    purgeDeserializedZombieCloneNear(targetX, targetY, targetZ, 4.0)
                end
                if isFollowOrder then
                    purgeDeserializedZombieCloneNear(p:getX(), p:getY(), p:getZ(), 3.2)
                end

                local anchorHere = not isFollowOrder
                local restoredClem = LivingWorldNPC.instantiateElenaAtSquare(sq, p, nil, anchorHere)
                if restoredClem then
                    if LivingQuestState and LivingQuestState.ensureSurvivorInventoryPopulated then
                        LivingQuestState.ensureSurvivorInventoryPopulated(s, restoredClem)
                    end
                    if order == "NoCarro" then
                        if type(p.getVehicle) == "function" and p:getVehicle() then
                            LivingWorldNPC.enterVehicle(p, restoredClem)
                        else
                            -- Jogador saiu do carro antes de deslogar: passa Clarice para Seguindo ao lado dele
                            s.state.currentOrder = "Seguindo"
                            LivingQuestState.syncSurvivorToSave(s)
                        end
                    elseif order == "Escondida" or order == "Furtivo" then
                        LivingWorldNPC.setCrouch(restoredClem, true)
                    end
                    print("[LivingWorldNPC] [+] Clarice restaurada automaticamente do save em X=" .. tostring(sq:getX()) .. ", Y=" .. tostring(sq:getY()) .. ", Z=" .. tostring(sq:getZ()) .. " (ordem=" .. tostring(order) .. ")")
                end
            end
        end
    end

    -- 2. Restaura tambem TODOS os companheiros do Ato III (Frank, Daniel, Hannah, Marcus) apos deslogar/recarregar
    local posTable = type(qData.companionWorldPositions) == "table" and qData.companionWorldPositions or {}
    local compDataTable = type(qData.companionsData) == "table" and qData.companionsData or {}

    for idx, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
        local pos = posTable[sId]
        local rec = compDataTable[sId]
        local isRecruited = (type(rec) == "table" and (tonumber(rec.savedTrust) or 0) >= 60)
        local wasInWorld = (type(pos) == "table" and pos.active == true and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil)

        if wasInWorld or isRecruited then
            local comp = LivingWorldNPC.findExistingCompanion(sId)
            if not comp then
                local compS = LivingSurvivorData.getOrCreateSurvivor(sId)
                local cOrder = (compS and compS.state and compS.state.currentOrder) or "Aguardando"
                local cIsFollow = isActiveFollowOrder(cOrder) and isRecruited

                local cx = wasInWorld and tonumber(pos.x) or nil
                local cy = wasInWorld and tonumber(pos.y) or nil
                local cz = wasInWorld and math.floor(tonumber(pos.z) or 0) or math.floor(tonumber(p:getZ()) or 0)

                local cSq = nil
                if cx and cy then
                    local d = math.sqrt((p:getX() - cx)^2 + (p:getY() - cy)^2)
                    if d <= 75.0 then
                        cSq = cell:getGridSquare(math.floor(cx), math.floor(cy), cz)
                        if not cSq or not LivingWorldNPC.isStandableSquare(cSq) then
                            cSq = LivingWorldNPC.findSafeSquareNear(math.floor(cx), math.floor(cy), cz)
                        end
                    end
                end

                -- Se o companheiro recrutado estava seguindo o jogador e a coordenada salva nao carregou/ficou longe,
                -- restaura ao lado do jogador para nunca desaparecer ao deslogar!
                if not cSq and cIsFollow then
                    local offX = (idx % 2 == 0) and -1.2 or 1.2
                    local offY = (idx <= 2) and 1.2 or -1.2
                    cx = p:getX() + offX
                    cy = p:getY() + offY
                    cz = math.floor(tonumber(p:getZ()) or 0)
                    cSq = LivingWorldNPC.findSafeSquareNear(cx, cy, cz) or (type(p.getSquare) == "function" and p:getSquare() or nil)
                end

                if cSq then
                    if cx and cy then
                        purgeDeserializedZombieCloneNear(cx, cy, cz, 3.5)
                    end
                    local restoredComp = LivingWorldNPC.instantiateCompanionAtSquare(sId, cSq, p, nil, not cIsFollow)
                    if restoredComp then
                        if LivingQuestState and LivingQuestState.ensureSurvivorInventoryPopulated then
                            LivingQuestState.ensureSurvivorInventoryPopulated(compS, restoredComp)
                        end
                        if cOrder == "Escondida" or cOrder == "Furtivo" then
                            LivingWorldNPC.setCrouch(restoredComp, true)
                        end
                        print("[LivingWorldNPC] [+] " .. tostring(compS and compS.fullname or sId) .. " restaurado automaticamente do save em X=" .. tostring(cSq:getX()) .. ", Y=" .. tostring(cSq:getY()) .. ", Z=" .. tostring(cSq:getZ()) .. " (ordem=" .. tostring(cOrder) .. ")")
                    end
                end
            end
        end
    end
end

-- =========================================================================
-- NARRACAO ESPONTANEA DA VISAO 3D DA CLEMENTINE (COMENTA O QUE ENXERGA NO MAPA!)
-- =========================================================================

LivingWorldNPC.envCommentary = {
    lastAnyCommentMs = 0,
    lastDangerAlertMs = 0,
    lastObservedX = 0,
    lastObservedY = 0,
    lastRoomName = "",
    categoryCooldowns = {},
    variationIndex = {}
}

LivingWorldNPC.companionRecognition = {
    lastScanMs = 0,
    lastIntroMs = 0
}

local function makeSurvivorPairKey(idA, idB)
    local a = tostring(idA or "")
    local b = tostring(idB or "")
    if a == "survivor_elena_01" then a = "survivor_clementine_01" end
    if b == "survivor_elena_01" then b = "survivor_clementine_01" end
    if a < b then
        return a .. "|" .. b
    end
    return b .. "|" .. a
end

local COMPANION_FIRST_MEETING_LINES = {
    ["survivor_clementine_01|survivor_kenny_01"] = {
        a = ("Voc" .. string.char(234) .. " " .. string.char(233) .. " o Frank?! Que bom te conhecer pessoalmente! Fico muito mais segura com voc" .. string.char(234) .. " no grupo!"),
        b = ("Ent" .. string.char(227) .. "o voc" .. string.char(234) .. " " .. string.char(233) .. " a pequena Clarice! O pessoal falou tanto de voc" .. string.char(234) .. "... Pode deixar que o tio Frank vai proteger voc" .. string.char(234) .. "!")
    },
    ["survivor_clementine_01|survivor_glenn_01"] = {
        a = ("Oi! Voc" .. string.char(234) .. " " .. string.char(233) .. " o Daniel, n" .. string.char(233) .. "? Que legal finalmente te ver por aqui!"),
        b = ("E a" .. string.char(237) .. ", Clarice! Esse bon" .. string.char(233) .. " combinou demais com voc" .. string.char(234) .. ". Vamos cuidar uns dos outros!")
    },
    ["survivor_clementine_01|survivor_maggie_01"] = {
        a = ("Hannah! Que bom te conhecer pessoalmente! Fico t" .. string.char(227) .. "o feliz de ter voc" .. string.char(234) .. " aqui com a gente!"),
        b = ("Oi, querida! Voc" .. string.char(234) .. " " .. string.char(233) .. " a Clarice, n" .. string.char(227) .. "o " .. string.char(233) .. "? Se machucar um dedo sequer, vem direto falar comigo!")
    },
    ["survivor_clementine_01|survivor_rick_01"] = {
        a = ("Voc" .. string.char(234) .. " " .. string.char(233) .. " o xerife Marcus Vance?! Agora sim parece que temos uma fam" .. string.char(237) .. "lia de verdade!"),
        b = ("Clarice... ouvi falar da sua coragem. A partir de agora voc" .. string.char(234) .. " faz parte do nosso grupo e ningu" .. string.char(233) .. "m vai tocar em voc" .. string.char(234) .. ".")
    },
    ["survivor_glenn_01|survivor_kenny_01"] = {
        a = ("Frank! " .. string.char(201) .. " bom ver outro rosto amig" .. string.char(225) .. "vel nesse apocalipse. Prazer, sou o Daniel!"),
        b = ("Prazer, Daniel! Bom ter um batedor r" .. string.char(225) .. "pido no grupo. Se precisar de refor" .. string.char(231) .. "o, pode contar comigo!")
    },
    ["survivor_kenny_01|survivor_maggie_01"] = {
        a = ("Hannah, n" .. string.char(233) .. "? Uma m" .. string.char(233) .. "dica no grupo vale ouro nesses tempos. Bem-vinda!"),
        b = ("Prazer, Frank! Vamos manter todo mundo inteiro por aqui, inclusive a pequena Clarice.")
    },
    ["survivor_kenny_01|survivor_rick_01"] = {
        a = ("Xerife Marcus Vance! Bom saber que temos um homem de palavra cobrindo a retaguarda."),
        b = ("Frank. Obrigado por ajudar a proteger a garota. Juntos temos chance de sobreviver a isso.")
    },
    ["survivor_glenn_01|survivor_maggie_01"] = {
        a = ("Ei Hannah, fica sempre perto de mim, t" .. string.char(225) .. "? N" .. string.char(227) .. "o quero te perder de vista."),
        b = ("Estou bem aqui do seu lado, Daniel. Vamos sair vivos dessa juntos.")
    },
    ["survivor_glenn_01|survivor_rick_01"] = {
        a = ("Xerife Marcus! Finalmente nos encontramos pessoalmente. Sou o Daniel!"),
        b = ("Daniel, bom trabalho trazendo seu pessoal at" .. string.char(233) .. " aqui. Vamos manter a forma" .. string.char(231, 227) .. "o.")
    },
    ["survivor_maggie_01|survivor_rick_01"] = {
        a = ("Marcus Vance! Que al" .. string.char(237) .. "vio ver que voc" .. string.char(234) .. " conseguiu se juntar ao grupo."),
        b = ("Hannah, " .. string.char(233) .. " uma honra ter voc" .. string.char(234) .. " e o Daniel conosco. Vamos cuidar uns dos outros.")
    }
}

function LivingWorldNPC.tickCompanion3DRecognition(p)
    if not p or p:isDead() then return end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local rec = LivingWorldNPC.companionRecognition
    if (nowMs - (rec.lastScanMs or 0)) < 2500 then return end
    rec.lastScanMs = nowMs
    if (nowMs - (rec.lastIntroMs or 0)) < 10000 then return end

    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if not qData then return end
    if type(qData.metSurvivorPairs) ~= "table" then
        qData.metSurvivorPairs = {}
    end

    local roster = {
        { id = "survivor_clementine_01", name = "Clarice" },
        { id = "survivor_kenny_01",      name = "Frank" },
        { id = "survivor_glenn_01",      name = "Daniel" },
        { id = "survivor_maggie_01",     name = "Hannah" },
        { id = "survivor_rick_01",       name = "Marcus Vance" }
    }

    local activeChars = {}
    for _, entry in ipairs(roster) do
        local ch = LivingWorldNPC.findSurvivorChar(entry.id)
        if ch and type(ch.isDead) == "function" and not ch:isDead() then
            table.insert(activeChars, {
                id = entry.id,
                name = entry.name,
                char = ch,
                x = ch:getX(),
                y = ch:getY(),
                z = tonumber(ch:getZ()) or 0
            })
        end
    end

    if #activeChars < 2 then return end

    for i = 1, #activeChars - 1 do
        for j = i + 1, #activeChars do
            local a = activeChars[i]
            local b = activeChars[j]
            local pairKey = makeSurvivorPairKey(a.id, b.id)
            if not qData.metSurvivorPairs[pairKey] then
                local dz = math.abs(a.z - b.z)
                local dist = math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2)
                if dz <= 0.8 and dist <= 9.0 then
                    qData.metSurvivorPairs[pairKey] = true
                    rec.lastIntroMs = nowMs

                    -- Faz os dois se olharem e acenarem ao se reconhecerem pela visao 3D!
                    if type(a.char.faceThisObject) == "function" then pcall(a.char.faceThisObject, a.char, b.char) end
                    if type(b.char.faceThisObject) == "function" then pcall(b.char.faceThisObject, b.char, a.char) end
                    LivingWorldNPC.playVisualAnimation(a.char, "ALifeWaveGreet", "wave", 1000)
                    LivingWorldNPC.playVisualAnimation(b.char, "ALifeAgreeNod", "yes", 1000)

                    -- Ordena a/b conforme o pairKey para pegar as falas certas
                    local firstObj, secondObj = a, b
                    if a.id > b.id then
                        firstObj, secondObj = b, a
                    end
                    local pairLines = COMPANION_FIRST_MEETING_LINES[pairKey]
                    local lineFirst = (pairLines and pairLines.a) or ("Prazer em te conhecer, " .. secondObj.name .. "! Bom ter voc" .. string.char(234) .. " no grupo!")
                    local lineSecond = (pairLines and pairLines.b) or ("Prazer, " .. firstObj.name .. "! Vamos sobreviver juntos!")

                    if firstObj.id == "survivor_clementine_01" then
                        LivingWorldNPC.sayOverhead("Clarice: " .. lineFirst)
                    else
                        LivingWorldNPC.sayCompanionOverhead(firstObj.id, firstObj.name .. ": " .. lineFirst)
                    end
                    if secondObj.id == "survivor_clementine_01" then
                        LivingWorldNPC.sayOverhead("Clarice: " .. lineSecond)
                    else
                        LivingWorldNPC.sayCompanionOverhead(secondObj.id, secondObj.name .. ": " .. lineSecond)
                    end

                    -- Registra o encontro na memoria/historico de ambos os personagens
                    if LivingSurvivorData and LivingSurvivorData.getOrCreateSurvivorById and LivingSurvivorData.addMessage then
                        local s1 = LivingSurvivorData.getOrCreateSurvivorById(firstObj.id)
                        local s2 = LivingSurvivorData.getOrCreateSurvivorById(secondObj.id)
                        if s1 then
                            LivingSurvivorData.addMessage(s1, firstObj.name .. " (Conhecendo " .. secondObj.name .. ")", false, LivingFixText(lineFirst))
                        end
                        if s2 then
                            LivingSurvivorData.addMessage(s2, secondObj.name .. " (Conhecendo " .. firstObj.name .. ")", false, LivingFixText(lineSecond))
                        end
                        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
                            LivingDialogueUI.instance:refreshDialogueDisplay()
                        end
                    end

                    -- Se Clementine participou do encontro, sintetiza a voz infantil dela cumprimentando o novo companheiro!
                    if LivingBridgeClient and type(LivingBridgeClient.sendProactiveVoice) == "function" then
                        local uiBusy = (LivingDialogueUI and LivingDialogueUI.instance and (LivingDialogueUI.instance.isAwaitingResponse or LivingDialogueUI.instance.isRecordingMic))
                        if not uiBusy then
                            if firstObj.id == "survivor_clementine_01" then
                                LivingBridgeClient.sendProactiveVoice(LivingFixText(lineFirst), "HOPEFUL", "FACE_TO_FACE")
                            elseif secondObj.id == "survivor_clementine_01" then
                                LivingBridgeClient.sendProactiveVoice(LivingFixText(lineSecond), "HOPEFUL", "FACE_TO_FACE")
                            end
                        end
                    end

                    print("[LivingWorldNPC] [3D] " .. firstObj.name .. " e " .. secondObj.name .. " se conheceram pela visao 3D!")
                    return
                end
            end
        end
    end
end

local function pickNextCommentVariation(category, lines)
    if not lines or #lines == 0 then return nil end
    local state = LivingWorldNPC.envCommentary
    local idx = ((tonumber(state.variationIndex[category]) or 0) % #lines) + 1
    state.variationIndex[category] = idx
    return lines[idx]
end

local ENV_SCENERY_REPEAT_HOURS = 72.0 -- 3 dias inteiros no jogo sem repetir o mesmo tipo de comentario!

local function getEnvWorldHours()
    if LivingQuestState and type(LivingQuestState.getWorldHours) == "function" then
        return LivingQuestState.getWorldHours()
    end
    if type(getGameTime) == "function" and getGameTime() and type(getGameTime().getWorldAgeHours) == "function" then
        return tonumber(getGameTime():getWorldAgeHours()) or 0
    end
    return 0
end

local function emitClementineWorldObservation(clem, s, category, lineText, mood, animBump, animPreset)
    if not clem or not lineText or lineText == "" then return end
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local state = LivingWorldNPC.envCommentary
    state.lastAnyCommentMs = nowMs
    state.categoryCooldowns[category] = nowMs
    state.lastObservedX = clem:getX()
    state.lastObservedY = clem:getY()

    -- Salva a hora exata no ModData para nao repetir este mesmo tipo de comentario por 3 dias no jogo!
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if qData then
        if type(qData.envCommentLastSpokenHour) ~= "table" then
            qData.envCommentLastSpokenHour = {}
        end
        qData.envCommentLastSpokenHour[category] = getEnvWorldHours()
    end

    LivingWorldNPC.sayOverhead("Clarice: " .. lineText)

    if animBump and not LivingWorldNPC.isMoving then
        LivingWorldNPC.playVisualAnimation(clem, animBump, animPreset or animBump, 950)
    end

    if s and LivingSurvivorData and LivingSurvivorData.addMessage then
        LivingSurvivorData.addMessage(s, "Clarice (Observando o Mapa)", false, LivingFixText(lineText))
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
            LivingDialogueUI.instance:refreshDialogueDisplay()
        end
    end

    -- Se o servidor de voz estiver ativo e livre, sintetiza a voz infantil da Clementine (Leda 1.24x) falando o que viu!
    if LivingBridgeClient and type(LivingBridgeClient.sendProactiveVoice) == "function" then
        local uiBusy = (LivingDialogueUI and LivingDialogueUI.instance and (LivingDialogueUI.instance.isAwaitingResponse or LivingDialogueUI.instance.isRecordingMic))
        if not uiBusy then
            LivingBridgeClient.sendProactiveVoice(LivingFixText(lineText), mood or "HOPEFUL", "FACE_TO_FACE")
        end
    end
end

function LivingWorldNPC.tickEnvironmentalCommentary(clem, p, s)
    if not clem or clem:isDead() or not p or p:isDead() then return end
    if LivingWorldNPC.quietMode then return end
    local order = (s and s.state and s.state.currentOrder) or "Aguardando"
    if order == "Silencio" then return end

    local cX, cY, cZ = clem:getX(), clem:getY(), math.floor(tonumber(clem:getZ()) or 0)
    local distToPlayer = math.sqrt((p:getX() - cX)^2 + (p:getY() - cY)^2)
    if distToPlayer > 13.0 then return end

    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local curWorldHours = getEnvWorldHours()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if qData and type(qData.envCommentLastSpokenHour) ~= "table" then
        qData.envCommentLastSpokenHour = {}
    end
    local spokenHours = (qData and qData.envCommentLastSpokenHour) or {}

    local state = LivingWorldNPC.envCommentary
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return end

    local function canTriggerCat(cat, minRealMs, minGameHours)
        local lastMs = tonumber(state.categoryCooldowns[cat]) or 0
        if (nowMs - lastMs) < (minRealMs or 180000) then
            return false
        end
        local reqHours = minGameHours or ENV_SCENERY_REPEAT_HOURS
        local lastHour = tonumber(spokenHours[cat])
        if lastHour ~= nil and (curWorldHours - lastHour) < reqHours then
            return false
        end
        return true
    end

    -- 1. ALERTA DE PERIGO EM TEMPO REAL: Horda de Zumbis ou Zumbis se aproximando! (Prioridade Maxima, sem spam)
    if (nowMs - (state.lastDangerAlertMs or 0)) >= 120000 and type(cell.getZombieList) == "function" then
        local zList = cell:getZombieList()
        if zList and type(zList.size) == "function" and type(zList.get) == "function" then
            local hordeCount = 0
            local closeCount = 0
            for i = 0, zList:size() - 1 do
                local z = zList:get(i)
                if z and type(z.isDead) == "function" and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
                    local dz = math.abs((tonumber(z:getZ()) or 0) - cZ)
                    if dz <= 1.2 then
                        local d = math.sqrt((cX - z:getX())^2 + (cY - z:getY())^2)
                        if d <= 17.5 then
                            hordeCount = hordeCount + 1
                            if d <= 8.5 then closeCount = closeCount + 1 end
                        end
                    end
                end
            end

            if hordeCount >= 4 and canTriggerCat("HORDE", 180000, 4.0) then
                state.lastDangerAlertMs = nowMs
                local line = pickNextCommentVariation("HORDE", {
                    ("Cuidado com aquela horda de zumbis ali na frente! S" .. string.char(227) .. "o muitos monstros juntos, n" .. string.char(227) .. "o deixa eles cercarem a gente!"),
                    ("Olha quantos monstros ali! Cuidado com aquela horda de zumbis, " .. string.char(233) .. " melhor a gente n" .. string.char(227) .. "o chegar muito perto!"),
                    ("Meu Deus, tem uma horda de zumbis logo ali (" .. tostring(hordeCount) .. " monstros)! Fica bem atento e segura firme sua arma!")
                })
                emitClementineWorldObservation(clem, s, "HORDE", line, "SCARED", "ALifeReadyKneel", "ready_kneel")
                return
            elseif closeCount >= 2 and (nowMs - (state.lastAnyCommentMs or 0)) >= 90000 and canTriggerCat("ZOMBIES_NEAR", 240000, 6.0) then
                state.lastDangerAlertMs = nowMs
                local line = pickNextCommentVariation("ZOMBIES_NEAR", {
                    ("Cuidado! Estou vendo zumbis andando bem ali na nossa frente!"),
                    ("Olha ali, tem monstros vindo na nossa dire" .. string.char(231, 227) .. "o... prepara sua arma!"),
                    ("Shh... tem infectados logo ali perto da gente, toma muito cuidado!")
                })
                emitClementineWorldObservation(clem, s, "ZOMBIES_NEAR", line, "SCARED", nil, nil)
                return
            end
        end
    end

    -- Cooldown geral para observacoes de cenario/paisagem (minimo 90s entre comentarios diferentes; mesma categoria so repete apos 3 dias no jogo!)
    if (nowMs - (state.lastAnyCommentMs or 0)) < 90000 then
        return
    end

    -- 2. Detecta entrada em um novo comodo interno (Cozinha, Quarto, Loja/Mercado, Clinica, Delegacia)
    local curSq = (type(clem.getCurrentSquare) == "function" and clem:getCurrentSquare())
        or (type(clem.getSquare) == "function" and clem:getSquare())
        or cell:getGridSquare(math.floor(cX), math.floor(cY), cZ)
    local curRoom = (curSq and type(curSq.getRoom) == "function" and curSq:getRoom()) or nil
    local roomName = string.lower(tostring((curRoom and type(curRoom.getName) == "function" and curRoom:getName()) or ""))

    if roomName ~= "" and roomName ~= state.lastRoomName and canTriggerCat("ROOM_" .. roomName, 160000) then
        state.lastRoomName = roomName
        if string.find(roomName, "kitchen") then
            local line = pickNextCommentVariation("ROOM_KITCHEN", {
                ("Entramos numa cozinha! Vamos olhar na geladeira e nos arm" .. string.char(225) .. "rios pra ver se sobrou comida ou " .. string.char(225) .. "gua!"),
                ("Olha, uma cozinha! Tomara que ainda tenha alguma lata de comida guardada nesses arm" .. string.char(225) .. "rios!")
            })
            emitClementineWorldObservation(clem, s, "ROOM_" .. roomName, line, "HOPEFUL", "ALifeSearchMid", "search_mid")
            return
        elseif string.find(roomName, "bedroom") then
            local line = pickNextCommentVariation("ROOM_BEDROOM", {
                ("Olha, um quarto com cama! Parece um lugar tranquilo se a gente precisar descansar um pouco."),
                ("Esse quarto me lembra a minha casa... Vamos ver se tem alguma coisa " .. string.char(250) .. "til no guarda-roupa!")
            })
            emitClementineWorldObservation(clem, s, "ROOM_" .. roomName, line, "HOPEFUL", nil, nil)
            return
        elseif string.find(roomName, "store") or string.find(roomName, "grocery") or string.find(roomName, "market") or string.find(roomName, "shop") then
            local line = pickNextCommentVariation("ROOM_STORE", {
                ("Nossa, uma loja! Tomara que ainda tenha sobrado suprimentos nas prateleiras pra nossa mochila!"),
                ("Olha quantas prateleiras aqui dentro! Vamos procurar comida e coisas " .. string.char(250) .. "teis pra levar!")
            })
            emitClementineWorldObservation(clem, s, "ROOM_" .. roomName, line, "HOPEFUL", "ALifeSearchMid", "search_mid")
            return
        elseif string.find(roomName, "medical") or string.find(roomName, "clinic") or string.find(roomName, "pharmacy") then
            local line = ("Estamos num posto m" .. string.char(233) .. "dico! Deve ter ataduras, desinfetante e rem" .. string.char(233) .. "dios nos arm" .. string.char(225) .. "rios daqui!")
            emitClementineWorldObservation(clem, s, "ROOM_" .. roomName, line, "HOPEFUL", nil, nil)
            return
        end
    elseif roomName == "" then
        state.lastRoomName = ""
    end

    -- 3. Escaneia a paisagem 3D ao redor da Clementine (Rio/Lago, Floresta/Arvores, Carros, Corpos no chao)
    local waterTiles = 0
    local treeTiles = 0
    local corpseCount = 0
    local spottedVehicle = nil
    local baseX, baseY = math.floor(cX), math.floor(cY)

    for dx = -10, 10, 2 do
        for dy = -10, 10, 2 do
            local sq = cell:getGridSquare(baseX + dx, baseY + dy, cZ)
            if sq then
                if (IsoFlagType and IsoFlagType.water and type(sq.Is) == "function" and sq:Is(IsoFlagType.water) == true) then
                    waterTiles = waterTiles + 1
                else
                    local floorObj = type(sq.getFloor) == "function" and sq:getFloor() or nil
                    local fSp = floorObj and type(floorObj.getSprite) == "function" and floorObj:getSprite() or nil
                    local fName = string.lower(tostring((fSp and type(fSp.getName) == "function" and fSp:getName()) or ""))
                    if string.find(fName, "water", 1, true) then
                        waterTiles = waterTiles + 1
                    end
                end

                if type(sq.HasTree) == "function" and sq:HasTree() == true then
                    treeTiles = treeTiles + 1
                end

                local bodies = type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
                if bodies and type(bodies.size) == "function" then
                    corpseCount = corpseCount + (tonumber(bodies:size()) or 0)
                end

                if not spottedVehicle and not LivingWorldNPC.inVehicle and type(sq.getVehicleContainer) == "function" then
                    local vc = sq:getVehicleContainer()
                    if vc then spottedVehicle = vc end
                end
            end
        end
    end

    -- A) Rio / Lago / Margem de Agua
    if waterTiles >= 2 and canTriggerCat("RIVER_WATER", 180000) then
        local line = pickNextCommentVariation("RIVER_WATER", {
            ("Nossa, que lindo este rio! A " .. string.char(225) .. "gua parece t" .. string.char(227) .. "o calma daqui... nem parece que o mundo virou essa loucura."),
            ("Olha a " .. string.char(225) .. "gua ali! Meu pai costumava me levar pra passear perto de um rio parecido com esse..."),
            ("Que vista bonita perto da " .. string.char(225) .. "gua... D" .. string.char(225) .. " at" .. string.char(233) .. " um pouco de paz olhar pra esse rio.")
        })
        emitClementineWorldObservation(clem, s, "RIVER_WATER", line, "HOPEFUL", "ALifeAgreeNod", "yes")
        return
    end

    -- B) Corpos / Cadaveres no caminho
    if corpseCount >= 2 and canTriggerCat("CORPSES_GROUND", 160000) then
        local line = pickNextCommentVariation("CORPSES_GROUND", {
            ("Ugh... olha aqueles corpos ca" .. string.char(237) .. "dos ali no ch" .. string.char(227) .. "o. Ainda bem que voc" .. string.char(234) .. " est" .. string.char(225) .. " aqui comigo pra me proteger."),
            ("Tem corpos ali na frente... tanta gente n" .. string.char(227) .. "o conseguiu escapar dos monstros.")
        })
        emitClementineWorldObservation(clem, s, "CORPSES_GROUND", line, "SCARED", nil, nil)
        return
    end

    -- C) Carro / Veiculo avistado na rua
    if spottedVehicle and not (type(p.getVehicle) == "function" and p:getVehicle()) and canTriggerCat("VEHICLE_SPOTTED", 170000) then
        local line = pickNextCommentVariation("VEHICLE_SPOTTED", {
            ("Olha aquele carro parado ali! Ser" .. string.char(225) .. " que ainda funciona ou tem gasolina no tanque?"),
            ("Estou vendo um ve" .. string.char(237) .. "culo logo ali na frente... bem que a gente podia olhar se tem alguma coisa no porta-malas!")
        })
        emitClementineWorldObservation(clem, s, "VEHICLE_SPOTTED", line, "HOPEFUL", nil, nil)
        return
    end

    -- D) Floresta / Bosque de Arvores (ao ar livre)
    if roomName == "" and treeTiles >= 5 and canTriggerCat("FOREST_TREES", 180000) then
        local line = pickNextCommentVariation("FOREST_TREES", {
            ("Quantas " .. string.char(225) .. "rvores por aqui! Esse bosque me lembra o quintal da minha casa na " .. string.char(225) .. "rvore em Irvington..."),
            ("Essa mata est" .. string.char(225) .. " bem fechada... fica de olho para nenhum monstro sair de tr" .. string.char(225) .. "s das " .. string.char(225) .. "rvores!"),
            ("O vento batendo nas folhas das " .. string.char(225) .. "rvores faz um barulhinho t" .. string.char(227) .. "o calmo... mas vamos continuar atentos!")
        })
        emitClementineWorldObservation(clem, s, "FOREST_TREES", line, "HOPEFUL", nil, nil)
        return
    end

    -- E) Clima (Chuva) e Horario do Dia (Anoitecer / Amanhecer)
    local isRaining = (type(RainManager) == "table" and type(RainManager.isRaining) == "function" and RainManager.isRaining() == true)
    if isRaining and roomName == "" and canTriggerCat("WEATHER_RAIN", 210000) then
        local line = pickNextCommentVariation("WEATHER_RAIN", {
            ("Come" .. string.char(231) .. "ou a chover! Vamos tomar cuidado pra n" .. string.char(227) .. "o ficar todo molhado e doente nessa chuva."),
            ("Olha essa chuva caindo... pelo menos o barulho da chuva ajuda a esconder os nossos passos dos monstros.")
        })
        emitClementineWorldObservation(clem, s, "WEATHER_RAIN", line, "SCARED", nil, nil)
        return
    end

    if type(getGameTime) == "function" and getGameTime() then
        local gt = getGameTime()
        local hour = (type(gt.getHour) == "function" and math.floor(tonumber(gt:getHour()) or 12)) or 12
        if (hour >= 20 or hour < 5) and roomName == "" and canTriggerCat("TIME_NIGHT", 240000) then
            local line = pickNextCommentVariation("TIME_NIGHT", {
                ("Est" .. string.char(225) .. " tudo t" .. string.char(227) .. "o escuro agora... n" .. string.char(227) .. "o gosto de andar no escuro, deixa eu ficar bem pertinho de voc" .. string.char(234) .. "!"),
                ("A noite caiu... vamos procurar um lugar seguro com porta trancada pra gente passar a noite?")
            })
            emitClementineWorldObservation(clem, s, "TIME_NIGHT", line, "SCARED", nil, nil)
            return
        elseif (hour >= 6 and hour <= 8) and canTriggerCat("TIME_MORNING", 260000) then
            local line = ("Olha, o dia j" .. string.char(225) .. " clareou! Conseguimos sobreviver mais uma noite juntos!")
            emitClementineWorldObservation(clem, s, "TIME_MORNING", line, "HOPEFUL", "ALifeAgreeNod", "yes")
            return
        end
    end

    -- F) Caminhando por uma rua / bairro ao ar livre
    local distMoved = math.sqrt((cX - (state.lastObservedX or 0))^2 + (cY - (state.lastObservedY or 0))^2)
    if roomName == "" and distMoved >= 16.0 and canTriggerCat("STREET_EXPLORE", 190000) then
        local line = pickNextCommentVariation("STREET_EXPLORE", {
            ("Essa rua est" .. string.char(225) .. " t" .. string.char(227) .. "o silenciosa... fico imaginando como era esse lugar antes dos monstros aparecerem."),
            ("Vamos olhar bem as casas desse caminho, pode ter comida ou ferramentas guardadas l" .. string.char(225) .. " dentro!")
        })
        emitClementineWorldObservation(clem, s, "STREET_EXPLORE", line, "HOPEFUL", nil, nil)
    end
end

-- =========================================================================
-- SISTEMA DE AUDICAO 3D EM TEMPO REAL (CLEMENTINE OUVE O MUNDO DO JOGO!)
-- =========================================================================

LivingWorldNPC.hearing = {
    recentSounds = {},
    categoryCooldowns = {},
    lastAnyReactionMs = 0,
    REPEAT_COOLDOWN_GAME_HOURS = 72.0 -- 3 dias inteiros no jogo (3 x 24h) antes de repetir o mesmo tipo de som!
}

local function directionPTFromDelta(dx, dy)
    if math.abs(dx) > math.abs(dy) then
        return (dx >= 0) and "a Leste" or "a Oeste"
    end
    return (dy >= 0) and "ao Sul" or "ao Norte"
end

function LivingWorldNPC.recordHeardSound(kind, desc, distMeters, dirText, mood, reactionLine)
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local h = LivingWorldNPC.hearing
    local soundKey = tostring(kind or "SOUND")

    -- Evita duplicar o mesmo som na memoria auditiva varias vezes no mesmo segundo
    local topEntry = h.recentSounds[1]
    if not topEntry or topEntry.kind ~= soundKey or (nowMs - (topEntry.timeMs or 0)) >= 4000 then
        table.insert(h.recentSounds, 1, {
            timeMs = nowMs,
            kind = soundKey,
            desc = desc or "barulho desconhecido",
            dist = distMeters,
            dir = dirText or ""
        })
        while #h.recentSounds > 6 do
            table.remove(h.recentSounds)
        end
    end

    if not reactionLine or reactionLine == "" then return end
    if LivingWorldNPC.quietMode then return end

    local s = LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock() or nil
    local order = (s and s.state and s.state.currentOrder) or "Aguardando"
    if order == "Silencio" then return end

    local clem = LivingWorldNPC.findExistingElena()
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not clem or clem:isDead() or not p or p:isDead() then return end

    local distP = math.sqrt((p:getX() - clem:getX())^2 + (p:getY() - clem:getY())^2)
    if distP > 18.0 then return end

    -- Filtro persistente de 3 dias no jogo (72 horas de mundo) para cada tipo de barulho:
    -- A Clementine comenta aquele barulho APENAS 1 VEZ e so volta a falar desse mesmo tipo de som depois de 3 dias no jogo!
    local curWorldHours = (LivingQuestState and type(LivingQuestState.getWorldHours) == "function" and LivingQuestState.getWorldHours()) or 0
    local qData = LivingQuestState and type(LivingQuestState.getData) == "function" and LivingQuestState.getData() or nil
    if qData then
        qData.heardSoundLastSpokenHour = type(qData.heardSoundLastSpokenHour) == "table" and qData.heardSoundLastSpokenHour or {}
        local lastSpokenHour = tonumber(qData.heardSoundLastSpokenHour[soundKey])
        if lastSpokenHour ~= nil and (curWorldHours - lastSpokenHour) < (h.REPEAT_COOLDOWN_GAME_HOURS or 72.0) then
            return
        end
    end

    if (nowMs - (h.lastAnyReactionMs or 0)) < 20000 then
        return
    end

    if qData then
        qData.heardSoundLastSpokenHour[soundKey] = curWorldHours
    end
    h.categoryCooldowns[soundKey] = nowMs
    h.lastAnyReactionMs = nowMs

    emitClementineWorldObservation(clem, s, "HEAR_" .. soundKey, reactionLine, mood or "SCARED", nil, nil)
end

function LivingWorldNPC.getRecentHeardSoundsSummary()
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local h = LivingWorldNPC.hearing
    if not h or type(h.recentSounds) ~= "table" or #h.recentSounds == 0 then
        return ("Ambiente silencioso no momento (nenhum barulho alto recente)")
    end

    local lines = {}
    for _, entry in ipairs(h.recentSounds) do
        local ageSec = math.max(0, math.floor((nowMs - (entry.timeMs or nowMs)) / 1000))
        if ageSec <= 95 then
            local locPart = ""
            if entry.dist and entry.dist > 1.5 then
                locPart = " (a " .. string.format("%.0f", entry.dist) .. "m " .. tostring(entry.dir or "") .. ")"
            elseif entry.dir and entry.dir ~= "" then
                locPart = " (" .. tostring(entry.dir) .. ")"
            end
            table.insert(lines, ("H" .. string.char(225) .. " ") .. tostring(ageSec) .. "s: " .. tostring(entry.desc) .. locPart)
            if #lines >= 3 then break end
        end
    end

    if #lines == 0 then
        return ("Ambiente silencioso no momento (nenhum barulho alto recente)")
    end
    return table.concat(lines, " | ")
end

function LivingWorldNPC.onWorldSoundHeard(x, y, z, radius, volume, source)
    local clem = LivingWorldNPC.findExistingElena()
    if not clem or (type(clem.isDead) == "function" and clem:isDead()) then return end

    local r = tonumber(radius) or 0
    local v = tonumber(volume) or 0
    if r < 14 and v < 14 then return end

    local sx = tonumber(x) or clem:getX()
    local sy = tonumber(y) or clem:getY()
    local dx = sx - clem:getX()
    local dy = sy - clem:getY()
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist > math.max(r + 10, 45) then return end

    local dir = directionPTFromDelta(dx, dy)
    local p = type(getPlayer) == "function" and getPlayer() or nil
    local isFromPlayer = (p ~= nil and source == p)

    if r >= 130 or v >= 130 then
        local desc = ("Som alt" .. string.char(237) .. "ssimo de alarme, explos" .. string.char(227) .. "o ou helic" .. string.char(243) .. "ptero")
        local line = pickNextCommentVariation("HEAR_ALARM", {
            ("Meu Deus!! Voc" .. string.char(234) .. " ouviu esse barulho alt" .. string.char(237) .. "ssimo " .. dir .. "?! Vai atrair todos os monstros pra c" .. string.char(225) .. ", vamos sair daqui!"),
            ("Que barulho horr" .. string.char(237) .. "vel " .. dir .. "! Parece um alarme ou helic" .. string.char(243) .. "ptero! Corre pra um lugar seguro!")
        })
        LivingWorldNPC.recordHeardSound("ALARM_OR_HELI", desc, dist, dir, "SCARED", line)
    elseif r >= 50 or v >= 50 then
        local desc = "Estouro ou tiro de arma de fogo alto"
        local line = pickNextCommentVariation("HEAR_LOUD", {
            ("Voc" .. string.char(234) .. " ouviu esse barulho alto " .. dir .. "?! Parece tiro! Fica alerta que os zumbis v" .. string.char(227) .. "o vir atr" .. string.char(225) .. "s do som!"),
            ("Nossa, que barulho alto " .. dir .. "! Toma cuidado, isso vai chamar os infectados da redondeza!")
        })
        LivingWorldNPC.recordHeardSound("LOUD_SHOT", desc, dist, dir, "SCARED", line)
    elseif isFromPlayer and r >= 22 then
        local desc = "Grito ou chamado alto do jogador"
        local line = pickNextCommentVariation("HEAR_SHOUT", {
            ("Ei, n" .. string.char(227) .. "o grita t" .. string.char(227) .. "o alto! Voc" .. string.char(234) .. " vai chamar todos os monstros do bairro pra cima da gente!"),
            ("Shh! Fala mais baixo, os monstros ouvem qualquer grito daqui de perto!")
        })
        LivingWorldNPC.recordHeardSound("PLAYER_SHOUT", desc, dist, "", "SCARED", line)
    elseif r >= 16 and dist <= 22.0 then
        local desc = "Barulho de vidro quebrando, porta batendo ou objeto caindo"
        local line = pickNextCommentVariation("HEAR_CRASH", {
            ("Shh! Voc" .. string.char(234) .. " ouviu esse barulho " .. dir .. "?! Parece vidro quebrando ou algu" .. string.char(233) .. "m for" .. string.char(231) .. "ando uma porta!"),
            ("Ouvi um estrondo logo ali " .. dir .. "... Fica de olho!")
        })
        LivingWorldNPC.recordHeardSound("CRASH_OR_GLASS", desc, dist, dir, "SCARED", line)
    end
end

function LivingWorldNPC.onWeaponSwingHeard(character, weapon)
    if not character or not weapon then return end
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if character ~= p then return end
    if type(weapon.isRanged) ~= "function" or weapon:isRanged() ~= true then return end

    local clem = LivingWorldNPC.findExistingElena()
    if not clem or (type(clem.isDead) == "function" and clem:isDead()) then return end
    local dist = math.sqrt((p:getX() - clem:getX())^2 + (p:getY() - clem:getY())^2)
    if dist > 26.0 then return end

    local wName = (type(weapon.getDisplayName) == "function" and weapon:getDisplayName()) or "arma de fogo"
    local desc = ("Tiro disparado por voc" .. string.char(234) .. " com " .. tostring(wName))
    local line = pickNextCommentVariation("HEAR_PLAYER_GUNSHOT", {
        ("Nossa, que tiro alto!! Meus ouvidos chegaram a zumbir... cuidado que esse barulho vai atrair mais monstros!"),
        ("Boa mira! Mas toma cuidado, esse barulho de tiro chama todos os infectados da rua!")
    })
    LivingWorldNPC.recordHeardSound("PLAYER_GUNSHOT", desc, dist, "", "SCARED", line)
end

function LivingWorldNPC.tick3DHearingSensors(clem, p, s)
    if not clem or clem:isDead() or not p or p:isDead() then return end
    local cX, cY, cZ = clem:getX(), clem:getY(), math.floor(tonumber(clem:getZ()) or 0)
    local cell = type(getCell) == "function" and getCell() or nil

    -- 1. Ouve zumbis batendo em portas ou janelas ("thump") por perto (<= 16m)
    if cell and type(cell.getZombieList) == "function" then
        local zList = cell:getZombieList()
        if zList and type(zList.size) == "function" and type(zList.get) == "function" then
            for i = 0, zList:size() - 1 do
                local z = zList:get(i)
                if z and type(z.isDead) == "function" and not z:isDead() and not LivingWorldNPC.isLivingSurvivorShell(z) then
                    local st = (type(z.getActionStateName) == "function" and string.lower(tostring(z:getActionStateName() or ""))) or ""
                    if string.find(st, "thump", 1, true) then
                        local dx = z:getX() - cX
                        local dy = z:getY() - cY
                        local d = math.sqrt(dx * dx + dy * dy)
                        if d <= 16.0 then
                            local dir = directionPTFromDelta(dx, dy)
                            local desc = "Zumbi batendo com for" .. string.char(231) .. "a em uma porta ou janela"
                            local line = pickNextCommentVariation("HEAR_THUMP", {
                                ("Shh! Voc" .. string.char(234) .. " est" .. string.char(225) .. " ouvindo essas batidas " .. dir .. "?! Tem um monstro batendo na porta ou janela!"),
                                ("Ouvi alguma coisa batendo forte na madeira " .. dir .. "... pode ser um zumbi tentando entrar!")
                            })
                            LivingWorldNPC.recordHeardSound("ZOMBIE_THUMP", desc, d, dir, "SCARED", line)
                            break
                        end
                    end
                end
            end
        end
    end

    -- 2. Ouve sirene ou alarme de veiculo ligado por perto
    local nearVeh = (type(p.getVehicle) == "function" and p:getVehicle())
        or (type(p.getNearVehicle) == "function" and p:getNearVehicle())
        or nil
    if nearVeh then
        local sirenOn = (type(nearVeh.getSirenMode) == "function" and (tonumber(nearVeh:getSirenMode()) or 0) > 0)
        local alarmOn = (type(nearVeh.isAlarmed) == "function" and nearVeh:isAlarmed() == true and type(nearVeh.getAlarmed) == "function" and nearVeh:getAlarmed() == true)
        if sirenOn or alarmOn then
            local desc = "Sirene ou alarme de carro tocando bem alto"
            local line = ("Desliga essa sirene!! Esse barulho vai atrair uma horda inteira pra cima da gente!")
            LivingWorldNPC.recordHeardSound("CAR_SIREN", desc, 3.0, "", "SCARED", line)
        end
    end

    -- 3. Ouve tempestade / trovoes fortes no clima do jogo
    if ClimateManager and type(ClimateManager.getInstance) == "function" then
        local cm = ClimateManager.getInstance()
        local wp = cm and type(cm.getWeatherPeriod) == "function" and cm:getWeatherPeriod() or nil
        if wp and type(wp.isThunderStorm) == "function" and wp:isThunderStorm() == true then
            local desc = ("Tempestade forte com trov" .. string.char(245) .. "es l" .. string.char(225) .. " fora")
            local line = pickNextCommentVariation("HEAR_THUNDER", {
                ("Ai, que susto com esse trov" .. string.char(227) .. "o!! Essa tempestade t" .. string.char(225) .. " dando muito medo..."),
                ("Ouviu esse trov" .. string.char(227) .. "o forte?! Vamos ficar debaixo de um teto seguro at" .. string.char(233) .. " passar!")
            })
            LivingWorldNPC.recordHeardSound("THUNDERSTORM", desc, 0, "", "SCARED", line)
        end
    end
end

if Events and Events.OnWorldSound and type(Events.OnWorldSound.Add) == "function" then
    Events.OnWorldSound.Add(LivingWorldNPC.onWorldSoundHeard)
end
if Events and Events.OnWeaponSwing and type(Events.OnWeaponSwing.Add) == "function" then
    Events.OnWeaponSwing.Add(LivingWorldNPC.onWeaponSwingHeard)
end

-- =========================================================================
-- LOOP DE COMPORTAMENTO EM TEMPO REAL (OnTick)
-- =========================================================================

function LivingWorldNPC.onTick()
    local p = getPlayer()
    if not p or p:isDead() then return end

    if LivingWorldNPC.pendingSafeArrival then
        LivingWorldNPC.processSafeArrival(p)
    end

    LivingWorldNPC.tickCounter = LivingWorldNPC.tickCounter + 1
    if LivingWorldNPC.tickCounter < LivingWorldNPC.followCheckInterval then
        return
    end
    LivingWorldNPC.tickCounter = 0

    -- 1. Verifica restauracao automatica do save (remove zumbi clone!), spawn da Clem em Irvington, pais em Louisville e transicoes de fase
    LivingWorldNPC.restoreSurvivorsAfterLoad(p)

    LivingWorldNPC.spawnCheckCounter = LivingWorldNPC.spawnCheckCounter + 1
    if LivingWorldNPC.spawnCheckCounter >= 5 then
        LivingWorldNPC.spawnCheckCounter = 0
        LivingWorldNPC.tryAutoSpawnInIrvington(p)
        LivingWorldNPC.trySpawnParentsSceneInLouisville(p)
        LivingWorldNPC.tryAutoSpawnCompanions(p)

        local curClem = LivingWorldNPC.findExistingElena()
        local qData = LivingQuestState.getData()
        local prevStage = qData.stage
        local wasDeadKnown = (qData.parentsFoundDead == true)
        local newStage = LivingQuestState.updateStageFromWorld(p, curClem)

        if not wasDeadKnown and qData.parentsFoundDead == true then
            triggerParentsFoundDeadReaction(p)
        end

        if prevStage ~= newStage then
            if newStage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED and not LivingWorldNPC.greetedInHouse then
                LivingWorldNPC.greetedInHouse = true
                local houseSq = (curClem and curClem:getSquare()) or LivingWorldNPC.findClementineHouseSquare()
                if houseSq then
                    LivingWorldNPC.stockFatherCabinetInHouse(houseSq)
                end
                LivingWorldNPC.sayOverhead(("Clarice: Voc" .. string.char(234) .. " veio me salvar! Minha bab" .. string.char(225) .. " morreu quando os monstros invadiram e eu me tranquei aqui... Meus pais estavam voltando de viagem pelo Aeroporto de Louisville! Meu pai " .. string.char(233) .. " ex-combatente do Ex" .. string.char(233) .. "rcito, tem livros e fitas VHS no arm" .. string.char(225) .. "rio pra te ajudar!"))
            elseif newStage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
                -- Se o jogador trouxe a Clementine junto ate o aeroporto, ela se esconde em seguranca com o radio 102.2 MHz!
                local s = LivingSurvivorData.getOrCreateMock()
                if curClem and s.state and s.state.currentOrder == "Seguindo" then
                    LivingWorldNPC.setOrder("Escondida")
                    LivingPlayerSay(p, ("Fique bem escondida a" .. string.char(237) .. " fora com o walkie-talkie na 102.2 MHz, Clarice! Eu entro no Sagu" .. string.char(227) .. "o do Aeroporto para procurar seus pais."))
                else
                    LivingPlayerSay(p, ("Aeroporto Internacional de Louisville " .. string.char(224) .. " vista... Hora de entrar no sagu" .. string.char(227) .. "o principal procurando Guilherme (Gui) e Cristiane (Cris)!"))
                end
            elseif newStage == LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND then
                LivingWorldNPC.sayOverhead(("Clarice: *fungando* Voc" .. string.char(234) .. " voltou pra mim... Ouvi no walkie-talkie um veterano chamado Frank na frequ" .. string.char(234) .. "ncia 94.8 MHz l" .. string.char(225) .. " na Delegacia de Rosewood!"))
                local sClem = LivingSurvivorData.getOrCreateMock()
                LivingSurvivorData.addMessage(
                    sClem,
                    "Ato III Desbloqueado",
                    false,
                    ("[Ato III - Passo 1/3]: Agora que voc" .. string.char(234) .. " retornou para buscar a Clarice, novos sobreviventes aparecer" .. string.char(227) .. "o aos poucos! O primeiro " .. string.char(233) .. " Frank (Veterano Militar / Armeiro) na Delegacia de Rosewood (8066, 11735 | R" .. string.char(225) .. "dio 94.8 MHz)."),
                    true
                )
            end
        end
    end

    LivingWorldNPC.tickAllCompanions(p)
    -- Mantem invencibilidade e remove aggro de zumbis para NPCs com switch ligado
    for sId, comp in pairs(LivingWorldNPC.companions or {}) do
        if comp and not comp:isDead() and LivingWorldNPC.isNpcInvincible(sId) then
            LivingWorldNPC.clearZombieAggroOnNpc(comp)
        end
    end
    LivingWorldNPC.tickCompanion3DRecognition(p)
    if LivingSocialManager and type(LivingSocialManager.tick) == "function" then
        LivingSocialManager.tick(p)
    end
    if LivingDecisionsUI and type(LivingDecisionsUI.tickAutoTriggers) == "function" then
        LivingDecisionsUI.tickAutoTriggers(p)
    end

    local clem = LivingWorldNPC.findExistingElena()
    if not clem or clem:isDead() then return end

    local s = LivingSurvivorData.getOrCreateMock()
    local qData = LivingQuestState.getData()
    local order = s.state and s.state.currentOrder or "Aguardando"

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local cX, cY, cZ = clem:getX(), clem:getY(), clem:getZ()
    local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
    local dZ = math.abs((pZ or 0) - (cZ or 0))

    -- Salva continuamente a posicao real da Clementine no ModData da partida para restaurar ao sair e entrar no jogo!
    qData.clemWasActiveInWorld = true
    qData.clemLastX = cX
    qData.clemLastY = cY
    qData.clemLastZ = math.floor((cZ or 0) + 0.5)

    -- Ancora de seguranca quando a Clem esta escondida na casa ou em abrigo esperando pelo radio
    if (LivingQuestState.isClemAloneInHouse(qData.stage) or order == "Escondida") and order ~= "Seguindo" then
        local md = type(clem.getModData) == "function" and clem:getModData() or nil
        if md and md.anchorZ and math.floor(cZ or 0) < math.floor(md.anchorZ) then
            LivingWorldNPC.moveCharacterInstant(
                clem,
                md.anchorX or cX,
                md.anchorY or cY,
                md.anchorZ
            )
        end
    end

    if order == "NoCarro" then
        local v = LivingWorldNPC.vehicleRef
            or (type(p.getVehicle) == "function" and p:getVehicle())
            or (type(clem.getVehicle) == "function" and clem:getVehicle())
            or nil
        if v then
            LivingWorldNPC.syncVehicleSeatPosition(clem, v, LivingWorldNPC.vehicleSeat or 1)
            local pInVeh = (type(p.getVehicle) == "function" and p:getVehicle() == v)
            if not pInVeh then
                local distPlayerToVeh = math.sqrt((pX - v:getX())^2 + (pY - v:getY())^2)
                if distPlayerToVeh > 5.0 then
                    LivingWorldNPC.exitVehicle(p, clem)
                end
            end
        else
            LivingWorldNPC.exitVehicle(p, clem)
        end
        LivingWorldNPC.tickSurvivorNeedsAndDamage(clem, s, p)
        return
    elseif order == "Combate" then
        LivingWorldNPC.tickCombat(clem, p)
    elseif order == "VigiarPorta" then
        LivingWorldNPC.tickGuardDoor(clem, p)
    elseif order == "Vasculhar" then
        LivingWorldNPC.tickScavenge(clem, p)
    elseif order == "Furtivo" then
        LivingWorldNPC.setCrouch(clem, true)
        LivingWorldNPC.stepFollowTowardPlayer(clem, p, 2.3, false, 1)
    elseif order == "Silencio" then
        LivingWorldNPC.quietMode = true
        local isRunning = p:isRunning() or p:isSprinting() or dist > 6.0
        LivingWorldNPC.stepFollowTowardPlayer(clem, p, 2.3, isRunning, 1)
    elseif order == "Seguindo" then
        local pVeh = type(p.getVehicle) == "function" and p:getVehicle() or nil
        if pVeh and not LivingWorldNPC.inVehicle and dist <= 5.0 then
            LivingWorldNPC.enterVehicle(p, clem)
            return
        else
            if type(p.isSneaking) == "function" and p:isSneaking() then
                LivingWorldNPC.setCrouch(clem, true)
            elseif not LivingWorldNPC.isCrouching then
                LivingWorldNPC.setCrouch(clem, false)
            end
            local isRunning = p:isRunning() or p:isSprinting() or dist > 5.8
            LivingWorldNPC.stepFollowTowardPlayer(clem, p, 2.2, isRunning, 1)
        end
    elseif order == "Aguardando" or order == "Escondida" then
        if LivingWorldNPC.isMoving then
            LivingWorldNPC.stopMove(clem)
        end
        if order == "Escondida" then
            LivingWorldNPC.setCrouch(clem, true)
        else
            LivingWorldNPC.setCrouch(clem, false)
        end
        local md = type(clem.getModData) == "function" and clem:getModData() or nil
        if md and md.anchorX and md.anchorY then
            local drift = math.sqrt((cX - md.anchorX)^2 + (cY - md.anchorY)^2)
            if drift > 0.75 or (md.anchorZ and math.floor(cZ or 0) ~= math.floor(md.anchorZ)) then
                LivingWorldNPC.moveCharacterInstant(clem, md.anchorX, md.anchorY, md.anchorZ or cZ)
            end
        end
        if dist <= 5.0 and dZ == 0 and type(clem.faceThisObject) == "function" then
            pcall(clem.faceThisObject, clem, p)
        end
    end

    local runningPace = (order == "Seguindo" and dist > 6.0) or (p:isRunning() or p:isSprinting())
    LivingWorldNPC.maintainHumanPosture(clem, LivingWorldNPC.isMoving, runningPace)
    LivingWorldNPC.tickSurvivorNeedsAndDamage(clem, s, p)
    LivingWorldNPC.tick3DHearingSensors(clem, p, s)
    LivingWorldNPC.tickEnvironmentalCommentary(clem, p, s)
end

-- Salva imediatamente a posicao real e inventario de todos os NPCs ativos no momento exato do Save do PZ
function LivingWorldNPC.flushPersistenceToSave()
    if not LivingQuestState or type(LivingQuestState.getData) ~= "function" then return end
    pcall(function()
        local qData = LivingQuestState.getData()
        local clem = LivingWorldNPC.findExistingElena()
        if clem and not clem:isDead() then
            qData.clemWasActiveInWorld = true
            qData.clemLastX = tonumber(clem:getX()) or qData.clemLastX
            qData.clemLastY = tonumber(clem:getY()) or qData.clemLastY
            qData.clemLastZ = math.floor((tonumber(clem:getZ()) or 0) + 0.5)
            local s = LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock() or nil
            if s then
                if LivingQuestState.snapshotCharacterInventoryToSurvivor then
                    LivingQuestState.snapshotCharacterInventoryToSurvivor(s, clem)
                end
                if LivingQuestState.syncSurvivorToSave then
                    LivingQuestState.syncSurvivorToSave(s)
                end
            end
        end

        qData.companionWorldPositions = type(qData.companionWorldPositions) == "table" and qData.companionWorldPositions or {}
        for _, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
            local comp = LivingWorldNPC.findExistingCompanion(sId)
            if comp and not comp:isDead() then
                qData.companionWorldPositions[sId] = {
                    x = tonumber(comp:getX()) or 0,
                    y = tonumber(comp:getY()) or 0,
                    z = math.floor((tonumber(comp:getZ()) or 0) + 0.5),
                    active = true
                }
                local compS = LivingSurvivorData and LivingSurvivorData.getOrCreateSurvivor and LivingSurvivorData.getOrCreateSurvivor(sId) or nil
                if compS then
                    if LivingQuestState.snapshotCharacterInventoryToSurvivor then
                        LivingQuestState.snapshotCharacterInventoryToSurvivor(compS, comp)
                    end
                    if LivingQuestState.syncSurvivorToSave then
                        LivingQuestState.syncSurvivorToSave(compS)
                    end
                end
            end
        end
    end)
end

-- Limpa referencias Java da sessao anterior ao deslogar ou carregar um save
-- (impede que findExistingElena/findExistingCompanion retornem fantasmas da Cell antiga!)
function LivingWorldNPC.resetSessionState()
    LivingWorldNPC.elenaCharacter = nil
    LivingWorldNPC.companions = {}
    LivingWorldNPC.inVehicle = false
    LivingWorldNPC.vehicleRef = nil
    LivingWorldNPC.vehicleSeat = nil
    LivingWorldNPC.isMoving = false
    LivingWorldNPC.isCrouching = false
    LivingWorldNPC.quietMode = false
    LivingWorldNPC.isCombatAttacking = false
    LivingWorldNPC.scavengeTargetContainer = nil
    LivingWorldNPC.scavengeTargetSquare = nil
    LivingWorldNPC.isScavenging = false
    LivingWorldNPC.pendingSafeArrival = nil
    LivingWorldNPC.greetedInHouse = false
    LivingWorldNPC.announcedParentsDead = false
    LivingWorldNPC.tickCounter = 0
    LivingWorldNPC.spawnCheckCounter = 0
end

LivingWorldNPC.installVehicleProtectionHooks()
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
        LivingWorldNPC.installVehicleProtectionHooks()
    end)
end
Events.OnTick.Add(LivingWorldNPC.onTick)
