--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingWorldNPC.lua
    Descricao: Gerenciamento fisico 3D enxuto dos NPCs do roster do servidor:
      - Spawn ao lado do jogador (F8) e restauracao automatica ao carregar save;
      - Aparencia humana limpa (sem sangue/feridas de zumbi) e postura ALifeHuman;
      - Switch de Seguir (Seguindo / Aguardando);
      - Switch de Imortalidade (imortal, sem fogo amigo e ignorado por zumbis);
      - Balao de fala acima da cabeca e localizacao do NPC mais proximo para o microfone.
--]]

require "LivingJSON"
require "LivingRoster"
require "LivingSurvivorData"

LivingWorldNPC = LivingWorldNPC or {}
LivingWorldNPC.companions = LivingWorldNPC.companions or {}
LivingWorldNPC.immortalState = LivingWorldNPC.immortalState or {}
LivingWorldNPC.tickCounter = 0
LivingWorldNPC.followCheckInterval = 3
LivingWorldNPC.DEFAULT_WANDER_RADIUS = 100
LivingWorldNPC.DEFAULT_CHASE_SAFE_RADIUS = 16
LivingWorldNPC.DEFAULT_IDLE_SAFE_RADIUS = 8
LivingWorldNPC.DEFAULT_ZOMBIE_SWITCH_CHANCE = 0.5
LivingWorldNPC.aiState = LivingWorldNPC.aiState or {}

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
LivingWorldNPC.BODY_PARTS = {
    "Cabeca", "Pescoco", "Torso",
    "Braco Esq.", "Antebraco Esq.", "Mao Esq.",
    "Braco Dir.", "Antebraco Dir.", "Mao Dir.",
    "Virilha",
    "Coxa Esq.", "Canela Esq.", "Pe Esq.",
    "Coxa Dir.", "Canela Dir.", "Pe Dir."
}

function LivingWorldNPC.getNpcSkills(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return LivingSurvivorData.DEFAULT_SKILLS end
    if type(s.skills) ~= "table" then
        s.skills = {}
        for k, v in pairs(LivingSurvivorData.DEFAULT_SKILLS) do
            s.skills[k] = v
        end
    end
    return s.skills
end

-- Calcula capacidade maxima de carga do NPC com a formula exata:
--   cargaBase = 8 + Forca (ex.: Forca 5 => 13; Forca 7 => 15)
--   para cada mochila encontrada no inventario:
--     pesoMochila = capacidade * (1 - reducaoDePeso / 100)
--     cargaTotal  = capacidade + (cargaBase - pesoMochila)
--   seleciona a mochila que permite carregar MAIS peso.
function LivingWorldNPC.calculateNpcMaxCarry(char, survivorId)
    local skills = LivingWorldNPC.getNpcSkills(survivorId)
    local strength = tonumber(skills and skills["Forca"]) or 5
    local baseCarry = math.max(6, 8 + strength)

    local bestTotal = baseCarry
    local bestBagName = nil
    local bestBagCapacity = 0
    local bestBagReduction = 0

    local inv = char and type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if items and type(items.size) == "function" then
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item then
                local cap, red = 0, 0
                local ok = pcall(function()
                    if type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() then
                        if type(item.getCapacity) == "function" then cap = tonumber(item:getCapacity()) or 0 end
                        if type(item.getWeightReduction) == "function" then red = tonumber(item:getWeightReduction()) or 0 end
                    elseif type(item.getItemContainer) == "function" then
                        local c = item:getItemContainer()
                        if c and type(c.getCapacity) == "function" then cap = tonumber(c:getCapacity()) or 0 end
                        if type(item.getWeightReduction) == "function" then red = tonumber(item:getWeightReduction()) or 0 end
                    end
                end)
                if ok and cap > 0 then
                    local clampedRed = math.max(0, math.min(99, red))
                    local bagEffectiveWeight = cap * (1.0 - (clampedRed / 100.0))
                    local totalCarry = cap + (baseCarry - bagEffectiveWeight)
                    if totalCarry > bestTotal then
                        bestTotal = totalCarry
                        bestBagCapacity = cap
                        bestBagReduction = clampedRed
                        pcall(function()
                            bestBagName = (type(item.getDisplayName) == "function" and item:getDisplayName())
                                or (type(item.getName) == "function" and item:getName())
                                or "Mochila"
                        end)
                    end
                end
            end
        end
    end

    return {
        baseCarry = baseCarry,
        maxCarry = math.floor(bestTotal * 10 + 0.5) / 10,
        bestBagName = bestBagName,
        bestBagCapacity = bestBagCapacity,
        bestBagReduction = bestBagReduction
    }
end

local function serializeContainerItems(inv, depth)
    if not inv or (depth or 0) > 2 then return {} end
    local out = {}
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return out end
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            local entry = nil
            pcall(function()
                local ft = type(it.getFullType) == "function" and it:getFullType() or nil
                if ft and ft ~= "" then
                    entry = { fullType = tostring(ft) }
                    if type(it.getCondition) == "function" then
                        entry.condition = tonumber(it:getCondition())
                    end
                    if type(it.IsInventoryContainer) == "function" and it:IsInventoryContainer() then
                        local subInv = type(it.getItemContainer) == "function" and it:getItemContainer() or nil
                        if subInv then
                            entry.subItems = serializeContainerItems(subInv, (depth or 0) + 1)
                        end
                    end
                end
            end)
            if entry then
                table.insert(out, entry)
            end
        end
    end
    return out
end

local function restoreContainerItems(inv, savedList, depth)
    if not inv or type(savedList) ~= "table" or (depth or 0) > 2 then return end
    for _, entry in ipairs(savedList) do
        if type(entry) == "table" and entry.fullType and entry.fullType ~= "" then
            pcall(function()
                local created = type(inv.AddItem) == "function" and inv:AddItem(tostring(entry.fullType)) or nil
                if created then
                    if entry.condition ~= nil and type(created.setCondition) == "function" then
                        created:setCondition(tonumber(entry.condition) or created:getCondition())
                    end
                    if type(entry.subItems) == "table" and #entry.subItems > 0 then
                        local subInv = type(created.getItemContainer) == "function" and created:getItemContainer() or nil
                        if subInv then
                            restoreContainerItems(subInv, entry.subItems, (depth or 0) + 1)
                        end
                    end
                end
            end)
        end
    end
end

function LivingWorldNPC.saveNpcInventory(char, survivorId)
    if not char or not survivorId then return end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    s.inventoryItems = serializeContainerItems(inv, 0)
    LivingSurvivorData.syncToSave(s)
end

function LivingWorldNPC.restoreNpcInventory(char, survivorId)
    if not char or not survivorId then return end
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not s or type(s.inventoryItems) ~= "table" or #s.inventoryItems == 0 then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return end
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if items and items:size() > 0 then return end -- ja possui itens carregados
    restoreContainerItems(inv, s.inventoryItems, 0)
end

function LivingWorldNPC.getNpcCarryWeight(char)
    if not char or type(char.getInventory) ~= "function" then return 0 end
    local inv = char:getInventory()
    if not inv then return 0 end
    local w = 0
    pcall(function()
        if type(inv.getCapacityWeight) == "function" then
            w = tonumber(inv:getCapacityWeight()) or 0
        elseif type(inv.getContentsWeight) == "function" then
            w = tonumber(inv:getContentsWeight()) or 0
        end
    end)
    return math.floor(w * 10 + 0.5) / 10
end

-- Troca de alvo de zumbis: se o outro (player ou NPC) encurtar a distancia
-- em relacao ao alvo atual, rola 50% de chance a cada 5s por zumbi.
LivingWorldNPC._zombieSwitchCooldowns = LivingWorldNPC._zombieSwitchCooldowns or {}
LivingWorldNPC._zombieCustomTarget = LivingWorldNPC._zombieCustomTarget or {}

local function getNowMs()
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

local function ensureHealthRecord(s)
    if not s then return nil end
    if type(s.health) ~= "table" then
        s.health = {
            hp = 100,
            knoxInfected = false,
            infectionProgress = 0,
            lastAttackKind = "",
            wounds = {}
        }
    end
    if type(s.health.wounds) ~= "table" then
        s.health.wounds = {}
    end
    s.health.hp = math.max(0, math.min(100, tonumber(s.health.hp) or 100))
    s.health.infectionProgress = math.max(0, math.min(100, tonumber(s.health.infectionProgress) or 0))
    return s.health
end

function LivingWorldNPC.isNpcCanBeInfected(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return (s and s.canBeInfected == true) or false
end

function LivingWorldNPC.setNpcCanBeInfected(survivorId, enabled)
    if not survivorId then return false end
    local flag = (enabled == true)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.canBeInfected = flag
        LivingSurvivorData.syncToSave(s)
    end
    LivingWorldNPC.sayNpcOverhead(survivorId, flag and "Infeccao: LIGADA" or "Infeccao: DESLIGADA")
    return flag
end

function LivingWorldNPC.getNpcHealth(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    return ensureHealthRecord(s)
end

function LivingWorldNPC.healNpc(survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return nil end
    s.health = {
        hp = 100,
        knoxInfected = false,
        infectionProgress = 0,
        lastAttackKind = "",
        wounds = {}
    }
    LivingSurvivorData.syncToSave(s)
    LivingWorldNPC.sayNpcOverhead(survivorId, "Saude restaurada (100%)")
    return s.health
end

-- Probabilidades oficiais do Project Zomboid para infeccao Knox no jogador:
-- Arranhao: 7% | Laceracao: 25% | Mordida: 100%
local function rollAttackWound()
    local r = (ZombRand and ZombRand(100)) or math.random(0, 99)
    if r < 60 then
        return "Arranhao", 7, 10
    elseif r < 85 then
        return "Laceracao", 25, 22
    else
        return "Mordida", 100, 35
    end
end

function LivingWorldNPC.simulateZombieAttackOnNpc(char, survivorId)
    local s = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not s then return false end
    local h = ensureHealthRecord(s)
    local immortal = LivingWorldNPC.isNpcImmortal(survivorId)
    local canInfect = (s.canBeInfected == true)

    local kind, infectChance, baseDmg = rollAttackWound()
    local partIdx = ((ZombRand and ZombRand(#LivingWorldNPC.BODY_PARTS)) or math.random(0, #LivingWorldNPC.BODY_PARTS - 1)) + 1
    local part = LivingWorldNPC.BODY_PARTS[partIdx] or "Torso"

    local causedInfection = false
    if canInfect and not h.knoxInfected then
        local roll = (ZombRand and ZombRand(100)) or math.random(0, 99)
        if roll < infectChance then
            h.knoxInfected = true
            h.infectionProgress = math.max(h.infectionProgress, 1)
            causedInfection = true
        end
    end

    local nextHp = h.hp - baseDmg
    if immortal then
        h.hp = math.max(10, nextHp)
    else
        h.hp = math.max(0, nextHp)
    end
    h.lastAttackKind = kind .. " (" .. part .. ")"

    table.insert(h.wounds, 1, {
        part = part,
        kind = kind,
        chance = infectChance,
        causedInfection = causedInfection,
        dmg = baseDmg
    })
    while #h.wounds > 12 do
        table.remove(h.wounds)
    end

    LivingSurvivorData.syncToSave(s)

    if causedInfection then
        LivingWorldNPC.sayNpcOverhead(survivorId, kind .. " em " .. part .. "! INFECTADO!")
    else
        LivingWorldNPC.sayNpcOverhead(survivorId, kind .. " em " .. part .. " (Vida: " .. tostring(math.floor(h.hp)) .. "%)")
    end

    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end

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

function LivingWorldNPC.resetFallPhysics(char)
    if not char then return end
    pcall(function()
        if type(char.setFallTime) == "function" then char:setFallTime(0) end
        if type(char.setLastFallSpeed) == "function" then char:setLastFallSpeed(0) end
        if type(char.setbFalling) == "function" then char:setbFalling(false) end
    end)
end

function LivingWorldNPC.moveCharacterInstant(char, x, y, z)
    if not char then return false end
    local fx = tonumber(x) or 0
    local fy = tonumber(y) or 0
    local fz = math.floor(tonumber(z) or 0)

    LivingWorldNPC.resetFallPhysics(char)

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

function LivingWorldNPC.isLivingSurvivorShell(shell)
    if not shell then return false end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    if type(md) == "table" then
        if md.isLivingSurvivor == true or md.livingSurvivorId ~= nil then
            return true
        end
        local uid = tostring(md.ProjectALifeUID or "")
        if string.sub(uid, 1, 7) == "palife_" then
            return true
        end
    end
    return false
end

function LivingWorldNPC.isLivingSurvivorUid(uid)
    return type(uid) == "string" and string.sub(uid, 1, 7) == "palife_"
end

function LivingWorldNPC.findExistingCompanion(survivorId)
    if not survivorId then return nil end
    local cached = LivingWorldNPC.companions[survivorId]
    if cached then
        if isCharAliveInCurrentCell(cached) then
            return cached
        end
        LivingWorldNPC.companions[survivorId] = nil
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

function LivingWorldNPC.findSafeSquareNear(baseX, baseY, baseZ)
    if type(getCell) ~= "function" or not getCell() then return nil end
    local cell = getCell()
    local bx = math.floor(tonumber(baseX) or 0)
    local by = math.floor(tonumber(baseY) or 0)
    local bz = math.floor(tonumber(baseZ) or 0)
    local probe = cell:getGridSquare(bx, by, bz)

    for r = 0, 12 do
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
    return probe
end

function LivingWorldNPC.findStandableNearCharacter(targetChar, offsetIndex)
    if not targetChar then return nil end
    local pX = math.floor(targetChar:getX() or 0)
    local pY = math.floor(targetChar:getY() or 0)
    local pZ = math.floor(targetChar:getZ() or 0)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell then return nil end

    local candidates = {
        { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 },
        { -1, 1 }, { 1, 1 }, { -1, -1 }, { 1, -1 },
        { 2, 0 }, { -2, 0 }, { 0, 2 }, { 0, -2 }
    }
    local startIdx = ((tonumber(offsetIndex) or 1) - 1) % #candidates + 1
    local pSq = type(targetChar.getSquare) == "function" and targetChar:getSquare() or nil
    for i = 0, #candidates - 1 do
        local off = candidates[(startIdx + i - 1) % #candidates + 1]
        local sq = cell:getGridSquare(pX + off[1], pY + off[2], pZ)
        if sq and LivingWorldNPC.isStandableSquare(sq) then
            local blocked = false
            if pSq and type(pSq.isBlockedTo) == "function" then
                pcall(function() blocked = (pSq:isBlockedTo(sq) == true) end)
            end
            if not blocked then
                return sq
            end
        end
    end
    return pSq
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
                    pcall(function()
                        local curTarget = (type(z.getTarget) == "function") and z:getTarget() or nil
                        if not curTarget or curTarget == char then
                            if type(z.setTarget) == "function" then z:setTarget(char) end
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

function LivingWorldNPC.applyImmortalShield(shell, cancelHitState)
    if not shell then return end
    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local sId = md and md.livingSurvivorId or nil
    local immortal = (sId == nil) or LivingWorldNPC.isNpcImmortal(sId)

    pcall(function()
        if md then md.livingImmortal = immortal end
        if type(shell.setInvulnerable) == "function" then shell:setInvulnerable(immortal) end
        if type(shell.setNoDamage) == "function" then shell:setNoDamage(immortal) end
        if type(shell.setAvoidDamage) == "function" then shell:setAvoidDamage(immortal) end
        -- Mantem zumbis perseguindo o NPC mesmo com imortalidade ligada (apenas sem causar dano fatal)
        if type(shell.setZombiesDontAttack) == "function" then shell:setZombiesDontAttack(false) end
        if immortal and type(shell.isDead) == "function" and not shell:isDead() then
            if type(shell.setHealth) == "function" then shell:setHealth(10.0) end
        end
        if cancelHitState and immortal then
            if type(shell.setHitReaction) == "function" then shell:setHitReaction("") end
            if type(shell.setStaggerBack) == "function" then shell:setStaggerBack(false) end
            if type(shell.setKnockedDown) == "function" then shell:setKnockedDown(false) end
            if type(shell.setOnFloor) == "function" then shell:setOnFloor(false) end
            if type(shell.setCrawler) == "function" then shell:setCrawler(false) end
            if type(shell.setFallOnFront) == "function" then shell:setFallOnFront(false) end
            if type(shell.setHitForce) == "function" then shell:setHitForce(0.0) end
            if type(shell.setAttackedBy) == "function" then shell:setAttackedBy(nil) end
            if type(shell.setTarget) == "function" then shell:setTarget(nil) end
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

    if not LivingWorldNPC._installedZombieUpdate and Events and Events.OnZombieUpdate and type(Events.OnZombieUpdate.Add) == "function" then
        LivingWorldNPC._installedZombieUpdate = true
        Events.OnZombieUpdate.Add(function(shell)
            if LivingWorldNPC.isLivingSurvivorShell(shell) then
                LivingWorldNPC.applyImmortalShield(shell, false)
            end
        end)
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

-- Equipa a melhor arma do inventario do NPC no mesmo padrao do mod Project Crossed:
-- setSecondaryHandItem(nil) -> setPrimaryHandItem(item) -> setSecondaryHandItem(item) se 2 maos -> setNoTeeth(true)
function LivingWorldNPC.equipBestWeaponFromInventory(char)
    if not char or char:isDead() then return nil end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return nil end

    local bestWeapon = nil
    local bestScore = -1
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            local isWep, isRanged, maxDmg = false, false, 0
            pcall(function()
                if type(it.IsWeapon) == "function" and it:IsWeapon() then
                    isWep = true
                elseif type(it.isRanged) == "function" and it:isRanged() then
                    isWep = true
                end
                if isWep then
                    if type(it.isRanged) == "function" then isRanged = (it:isRanged() == true) end
                    if type(it.getMaxDamage) == "function" then maxDmg = tonumber(it:getMaxDamage()) or 0 end
                end
            end)
            if isWep then
                -- Prefere armas corpo a corpo para combate direto estilo Crossed
                local score = isRanged and (maxDmg * 0.5) or (maxDmg + 10)
                if score > bestScore then
                    bestScore = score
                    bestWeapon = it
                end
            end
        end
    end

    if bestWeapon then
        pcall(function()
            local curPrimary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
            local curVar = type(char.getVariableString) == "function" and char:getVariableString("Weapon") or ""
            if curPrimary ~= bestWeapon or curVar == "" then
                if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
                if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(bestWeapon) end
                if type(bestWeapon.isTwoHandWeapon) == "function" and bestWeapon:isTwoHandWeapon() then
                    if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(bestWeapon) end
                end
            end
            if type(char.setNoTeeth) == "function" then char:setNoTeeth(true) end
        end)
    end
    return bestWeapon
end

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

function LivingWorldNPC.handlePlayerHitNpc(shell, attacker)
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

    LivingSurvivorData.syncToSave(s)
    LivingWorldNPC.sayNpcOverhead(survivorId, injuryKind .. " em " .. part .. "!")
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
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
    end
end

function LivingWorldNPC.syncRosterStatusesLive()
    local npcs = LivingRoster.getNpcs(true)
    for _, npc in ipairs(npcs) do
        local id = npc.id
        if id then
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
                    LivingSurvivorData.syncToSave(s)
                    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(id)
                    end
                end
            end
        end
    end
end

    if not LivingWorldNPC._installedFriendlyFire and Events then
        LivingWorldNPC._installedFriendlyFire = true
        if Events.OnHitZombie and type(Events.OnHitZombie.Add) == "function" then
            Events.OnHitZombie.Add(function(zombie, character)
                if LivingWorldNPC.isLivingSurvivorShell(zombie) then
                    LivingWorldNPC.handlePlayerHitNpc(zombie, character)
                    LivingWorldNPC.applyImmortalShield(zombie, true)
                end
            end)
        end
        if Events.OnWeaponHitCharacter and type(Events.OnWeaponHitCharacter.Add) == "function" then
            Events.OnWeaponHitCharacter.Add(function(wielder, target)
                if LivingWorldNPC.isLivingSurvivorShell(target) then
                    LivingWorldNPC.handlePlayerHitNpc(target, wielder)
                    LivingWorldNPC.applyImmortalShield(target, true)
                end
            end)
        end
    end

    if not LivingWorldNPC._installedCalmUpdate and Events and Events.OnPlayerUpdate and type(Events.OnPlayerUpdate.Add) == "function" then
        LivingWorldNPC._installedCalmUpdate = true
        Events.OnPlayerUpdate.Add(LivingWorldNPC.onPlayerUpdateCalmNearSurvivors)
    end
end

-- =========================================================================
-- APARENCIA HUMANA LIMPA & POSTURA HUMANA (ALifeHuman)
-- =========================================================================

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

function LivingWorldNPC.applyCharacterAppearance(shell, survivorId)
    if not shell or shell:isDead() then return false end
    local npc = LivingRoster.getNpcById(survivorId)
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local isFem = (npc and npc.isFemale == true) or (s and s.isFemale == true) or false
    local displayName = (npc and npc.fullname) or (s and s.fullname) or "Sobrevivente"

    local hash = 0
    local idStr = tostring(survivorId or displayName)
    for i = 1, string.len(idStr) do
        hash = (hash * 31 + string.byte(idStr, i)) % 997
    end

    local skinIdx = (hash % 3) + 1
    local skinTex = (isFem and "FemaleBody0" or "MaleBody0") .. tostring(skinIdx)
    local femHairs = { "Long", "Bob", "Ponytail", "Demi" }
    local maleHairs = { "Short", "OverEye", "Fabian", "CrewCut" }
    local hairList = isFem and femHairs or maleHairs
    local hairModel = hairList[(hash % #hairList) + 1]
    local hairColors = {
        { 0.14, 0.10, 0.07 },
        { 0.28, 0.18, 0.11 },
        { 0.45, 0.32, 0.18 },
        { 0.09, 0.09, 0.11 }
    }
    local hairCol = hairColors[(hash % #hairColors) + 1]
    local shirtTints = {
        { 0.28, 0.42, 0.56 },
        { 0.30, 0.44, 0.32 },
        { 0.52, 0.28, 0.26 },
        { 0.42, 0.38, 0.52 }
    }
    local shirtTint = shirtTints[((hash + 1) % #shirtTints) + 1]

    local outfit = {
        { items = { "Base.Shirt_Denim", "Base.Tshirt_DefaultTEXTURE_TINT" }, tint = shirtTint },
        { items = { "Base.Trousers_Denim" }, tint = { 0.20, 0.26, 0.36 } },
        { items = { "Base.Shoes_BlackBoots", "Base.Shoes_TrainerTINT" }, tint = { 0.16, 0.16, 0.18 } },
        { items = { "Base.Bag_Schoolbag", "Base.Bag_SurvivorBag" }, tint = { 0.28, 0.28, 0.30 } }
    }

    pcall(function()
        if type(shell.setFemaleEtc) == "function" then
            shell:setFemaleEtc(isFem)
        elseif type(shell.setFemale) == "function" then
            shell:setFemale(isFem)
        end
        if type(shell.SetName) == "function" then shell:SetName(displayName) end
        if type(shell.setZombieRotStage) == "function" then shell:setZombieRotStage(0) end
        if type(shell.setDressInRandomOutfit) == "function" then shell:setDressInRandomOutfit(false) end
        if type(shell.setPersistentOutfitID) == "function" then shell:setPersistentOutfitID(0, true) end
        if type(shell.setSkeleton) == "function" then shell:setSkeleton(false) end

        local visual = (type(shell.getHumanVisual) == "function" and shell:getHumanVisual())
            or (type(shell.getVisual) == "function" and shell:getVisual())
        if visual then
            if type(visual.clear) == "function" then visual:clear() end
            if type(visual.setZombieRotStage) == "function" then visual:setZombieRotStage(0) end
            if type(visual.setSkinTextureIndex) == "function" then visual:setSkinTextureIndex(skinIdx) end
            if type(visual.setSkinTextureName) == "function" then visual:setSkinTextureName(skinTex) end
            if type(visual.removeBlood) == "function" then visual:removeBlood() end
            if type(visual.removeDirt) == "function" then visual:removeDirt() end
            if type(visual.setHairModel) == "function" then visual:setHairModel(hairModel) end
            if type(visual.setBeardModel) == "function" then visual:setBeardModel("") end
            if ImmutableColor then
                local col = ImmutableColor.new(hairCol[1], hairCol[2], hairCol[3], 1)
                if type(visual.setHairColor) == "function" then visual:setHairColor(col) end
                if type(visual.setNaturalHairColor) == "function" then visual:setNaturalHairColor(col) end
            end
        end

        local itemVisuals = type(shell.getItemVisuals) == "function" and shell:getItemVisuals() or nil
        local wornItems = type(shell.getWornItems) == "function" and shell:getWornItems() or nil
        if itemVisuals and type(itemVisuals.clear) == "function" then itemVisuals:clear() end
        if type(shell.clearWornItems) == "function" then
            pcall(shell.clearWornItems, shell)
        elseif wornItems and type(wornItems.clear) == "function" then
            pcall(wornItems.clear, wornItems)
        end

        if type(instanceItem) == "function" then
            for _, slot in ipairs(outfit) do
                for _, itemType in ipairs(slot.items) do
                    local okIt, it = pcall(instanceItem, itemType)
                    if okIt and it and type(it.getVisual) == "function" then
                        local iv = it:getVisual()
                        if iv then
                            if type(iv.setInventoryItem) == "function" then iv:setInventoryItem(it) end
                            if type(iv.removeBlood) == "function" then iv:removeBlood() end
                            if type(iv.removeDirt) == "function" then iv:removeDirt() end
                            if slot.tint and ImmutableColor and type(ImmutableColor.new) == "function" then
                                local tCol = ImmutableColor.new(slot.tint[1], slot.tint[2], slot.tint[3], 1)
                                if type(iv.setTint) == "function" then pcall(iv.setTint, iv, tCol) end
                            end
                            if itemVisuals and type(itemVisuals.add) == "function" then itemVisuals:add(iv) end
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

        if type(shell.onWornItemsChanged) == "function" then pcall(shell.onWornItemsChanged, shell) end
        if type(shell.resetModelNextFrame) == "function" then shell:resetModelNextFrame() end
    end)

    LivingWorldNPC.applyImmortalShield(shell, true)
    return true
end

function LivingWorldNPC.isTraversingFenceOrWindow(shell)
    if not shell or shell:isDead() then return false end
    local climbing = false
    pcall(function()
        if type(shell.getActionStateName) == "function" then
            local stName = string.lower(tostring(shell:getActionStateName() or ""))
            if string.find(stName, "climbfence", 1, true) or string.find(stName, "climbwindow", 1, true) then
                climbing = true
                return
            end
        end
        if type(shell.getCurrentState) == "function" then
            local curSt = shell:getCurrentState()
            if (ClimbOverFenceState ~= nil and curSt == ClimbOverFenceState.instance())
                or (ClimbThroughWindowState ~= nil and curSt == ClimbThroughWindowState.instance()) then
                climbing = true
            end
        end
    end)
    return climbing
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
        end
    end)
    return onStairs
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
        local dirs = math.abs(dx) > math.abs(dy)
            and (dx >= 0 and { IsoDirections.E, IsoDirections.N, IsoDirections.S } or { IsoDirections.W, IsoDirections.N, IsoDirections.S })
            or (dy >= 0 and { IsoDirections.S, IsoDirections.E, IsoDirections.W } or { IsoDirections.N, IsoDirections.E, IsoDirections.W })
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

function LivingWorldNPC.maintainHumanPosture(shell, isMoving, isRunning)
    if not shell or shell:isDead() then return end
    pcall(function()
        local md = type(shell.getModData) == "function" and shell:getModData() or nil
        if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
            safeCall(shell, "setRunning", false)
            safeCall(shell, "setSprinting", false)
            safeSetVar(shell, "ClimbFenceOutcome", "success")
            safeSetVar(shell, "ClimbWindowOutcome", "success")
            safeSetVar(shell, "ClimbFenceFlopped", false)
            safeSetVar(shell, "ClimbWindowFlopped", false)
            safeSetVar(shell, "ALifeActor", true)
            return
        end

        local pace = isRunning and "run" or "walk"
        local sneaking = (md and md.isCrouching == true) or false
        safeSetVar(shell, "ALifeSneak", sneaking)
        safeSetVar(shell, "bSneaking", sneaking)
        safeCall(shell, "setSneaking", sneaking)

        safeSetVar(shell, "ALifeActor", true)
        safeSetVar(shell, "ALifePace", pace)
        safeSetVar(shell, "ALifeWalkSpeed", "1.04")
        safeSetVar(shell, "ALifeRunSpeed", "1.02")
        safeSetVar(shell, "ALifeSprintSpeed", "1.02")
        safeSetVar(shell, "bPathfind", isMoving == true)
        safeSetVar(shell, "bMoving", isMoving == true)
        safeSetVar(shell, "BumpDone", true)
        safeSetVar(shell, "BumpAnimFinished", true)
        safeSetVar(shell, "BumpFall", false)
        safeSetVar(shell, "bCrawler", false)
        safeSetVar(shell, "bCrawling", false)
        safeSetVar(shell, "bOnFloor", false)
        safeSetVar(shell, "Attack", false)
        safeSetVar(shell, "AttackStarted", false)

        if ProjectALife and ProjectALife.AIFence then
            ProjectALife.AIFence.owned[shell] = true
            ProjectALife.AIFence.fenced[shell] = true
            ProjectALife.AIFence.rejected[shell] = nil
        end

        local desc = type(shell.getDescriptor) == "function" and shell:getDescriptor() or nil
        if desc and type(desc.setVoicePrefix) == "function" then
            desc:setVoicePrefix("ALifeSilentBank")
        end
        local emitter = type(shell.getEmitter) == "function" and shell:getEmitter() or nil
        if emitter and type(emitter.stopSoundByName) == "function" then
            emitter:stopSoundByName("ZombieVoice")
            emitter:stopSoundByName("ZombieSurprisedPlayer")
        end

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
        safeCall(shell, "setTarget", nil)
        safeCall(shell, "clearAggroList")
        safeCall(shell, "setCanShout", false)
        safeCall(shell, "setSilent", true)
        safeCall(shell, "setNoGroan", true)

        if type(md) == "table" then
            local checkCount = tonumber(md.appearanceCheckCount) or 0
            local needRedress = (checkCount < 4)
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
            if needRedress and md.livingSurvivorId then
                md.appearanceCheckCount = checkCount + 1
                LivingWorldNPC.applyCharacterAppearance(shell, md.livingSurvivorId)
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
                end
            end
        end
    end)
end

-- =========================================================================
-- MOVIMENTACAO (SEGUIR / PARAR)
-- =========================================================================

function LivingWorldNPC.issueMove(shell, targetX, targetY, targetZ, isRunning)
    if not shell or shell:isDead() then return false end
    if type(shell.getPathFindBehavior2) ~= "function" then return false end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then return true end

    local behavior = shell:getPathFindBehavior2()
    if not behavior then return false end

    local md = type(shell.getModData) == "function" and shell:getModData() or nil
    local floorZ = math.floor((tonumber(targetZ) or 0) + 0.5)
    local targetShift = 999
    if md and md.lastTargetX and md.lastTargetY and md.lastTargetZ == floorZ then
        targetShift = math.sqrt((targetX - md.lastTargetX)^2 + (targetY - md.lastTargetY)^2)
    end

    local ok = pcall(function()
        local curState = type(shell.getCurrentState) == "function" and shell:getCurrentState() or nil
        local inPathState = (PathFindState ~= nil and curState == PathFindState.instance())
            or (WalkTowardState ~= nil and curState == WalkTowardState.instance())

        if targetShift > 2.5 or not inPathState then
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
        LivingWorldNPC.maintainHumanPosture(shell, true, isRunning == true)

        if type(shell.setRunning) == "function" then
            shell:setRunning(isRunning == true)
        end
        if PathFindState ~= nil and not inPathState then
            shell:changeState(PathFindState.instance())
        end
    end)

    if ok and md then md.isMoving = true end
    return ok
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
        if ZombieIdleState ~= nil then
            safeCall(shell, "changeState", ZombieIdleState.instance())
        end
    end)
    return ok
end

function LivingWorldNPC.stepFollowTowardPlayer(shell, p, followDist, isRunning, offsetIdx)
    if not shell or shell:isDead() or not p then return end
    if LivingWorldNPC.isTraversingFenceOrWindow(shell) then
        LivingWorldNPC.maintainHumanPosture(shell, true, false)
        return
    end

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    local cX, cY, cZ = shell:getX(), shell:getY(), shell:getZ()
    local dx = pX - cX
    local dy = pY - cY
    local dist = math.sqrt(dx * dx + dy * dy)
    local dZ = math.abs((pZ or 0) - (cZ or 0))
    local md = type(shell.getModData) == "function" and shell:getModData() or nil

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

            md.stuckTicks = (moved < 0.025) and ((md.stuckTicks or 0) + 1) or 0
            -- Evita teleportar o NPC prematuramente em escadas (so destrava se realmente travar por muito tempo
            -- fora da escada e em um quadrado com chao solido para nao cair pelo vao).
            if (not onStairs) and dZ >= 0.8 and (md.stuckTicks or 0) >= 80 then
                local nearSq = LivingWorldNPC.findStandableNearCharacter(p, offsetIdx or 1)
                local hasSolidFloor = false
                if nearSq then
                    pcall(function()
                        hasSolidFloor = (type(nearSq.isSolidFloor) == "function" and nearSq:isSolidFloor())
                            or (type(nearSq.TreatAsSolidFloor) == "function" and nearSq:TreatAsSolidFloor())
                    end)
                end
                if nearSq and hasSolidFloor then
                    LivingWorldNPC.moveCharacterInstant(shell, nearSq:getX() + 0.5, nearSq:getY() + 0.5, nearSq:getZ())
                end
                md.stuckTicks = 0
            end
        end
    else
        LivingWorldNPC.stopMove(shell)
        if md then md.stuckTicks = 0 end
        if type(shell.faceThisObject) == "function" then pcall(shell.faceThisObject, shell, p) end
    end
end

function LivingWorldNPC.setFollowOrder(survivorId, shouldFollow)
    if not survivorId then return false end
    local normalized = shouldFollow and "Seguindo" or "Aguardando"
    local s = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if s then
        s.order = normalized
        LivingSurvivorData.syncToSave(s)
    end

    local char = LivingWorldNPC.findExistingCompanion(survivorId)
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if char and not char:isDead() then
        local md = type(char.getModData) == "function" and char:getModData() or nil
        if normalized == "Seguindo" then
            if md then
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
            if p then
                if type(char.faceThisObject) == "function" then pcall(char.faceThisObject, char, p) end
                LivingWorldNPC.issueMove(char, p:getX(), p:getY(), p:getZ(), false)
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Seguindo voce.")
        else
            LivingWorldNPC.stopMove(char)
            if md then
                md.anchorX = char:getX()
                md.anchorY = char:getY()
                md.anchorZ = char:getZ()
            end
            LivingWorldNPC.sayNpcOverhead(survivorId, "Esperando aqui.")
        end
    end
    return true
end

-- =========================================================================
-- SPAWN AO LADO DO JOGADOR & RESTAURACAO DO SAVE
-- =========================================================================

function LivingWorldNPC.instantiateNpcAtSquare(survivorId, spawnSquare, faceTarget, anchorInPlace)
    if not spawnSquare or not survivorId then return nil, "Parametros invalidos" end
    if type(createZombie) ~= "function" then return nil, "createZombie indisponivel" end

    local existing = LivingWorldNPC.findExistingCompanion(survivorId)
    if existing and not existing:isDead() then
        return existing
    end

    local sData = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local displayName = (sData and sData.fullname) or "Sobrevivente"
    local roleName = (sData and sData.profession) or "Sobrevivente"

    local sX = spawnSquare:getX() + 0.5
    local sY = spawnSquare:getY() + 0.5
    local sZ = spawnSquare:getZ()

    local direction = IsoDirections and IsoDirections.S or nil
    local npc = createZombie(sX, sY, sZ, nil, 0, direction)
    if not npc then return nil, "Falha em createZombie" end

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

    LivingWorldNPC.installProtectionHooks()
    if ProjectALife and ProjectALife.AIFence and type(ProjectALife.AIFence.track) == "function" then
        pcall(ProjectALife.AIFence.track, npc)
    end

    LivingWorldNPC.applyCharacterAppearance(npc, survivorId)
    LivingWorldNPC.maintainHumanPosture(npc, false, false)

    pcall(function()
        if faceTarget and type(npc.faceThisObject) == "function" then
            npc:faceThisObject(faceTarget)
        end
    end)

    LivingWorldNPC.companions[survivorId] = npc
    if sData then
        sData.worldPos = { x = sX, y = sY, z = math.floor((sZ or 0) + 0.5), active = true }
        LivingSurvivorData.syncToSave(sData)
    end

    print("[LivingWorldNPC] [+] " .. tostring(displayName) .. " spawnado em X=" .. tostring(sX) .. ", Y=" .. tostring(sY) .. ", Z=" .. tostring(sZ))
    return npc
end

function LivingWorldNPC.spawnNpcBesidePlayer(player, survivorId)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return nil, "Jogador nao encontrado" end
    if not survivorId or tostring(survivorId) == "" then return nil, "ID do NPC invalido" end

    local sq = LivingWorldNPC.findStandableNearCharacter(p, 1)
        or (type(p.getSquare) == "function" and p:getSquare())
    if not sq then return nil, "Nenhum quadrado livre ao lado do jogador" end

    local tx = sq:getX() + 0.5
    local ty = sq:getY() + 0.5
    local tz = sq:getZ()

    local sData = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local anchorInPlace = not (sData and sData.order == "Seguindo")

    local existing = LivingWorldNPC.findExistingCompanion(survivorId)
    if existing and not existing:isDead() then
        LivingWorldNPC.stopMove(existing)
        LivingWorldNPC.moveCharacterInstant(existing, tx, ty, tz)
        local md = type(existing.getModData) == "function" and existing:getModData() or nil
        if md then
            if anchorInPlace then
                md.anchorX = tx
                md.anchorY = ty
                md.anchorZ = tz
            else
                md.anchorX = nil
                md.anchorY = nil
                md.anchorZ = nil
            end
        end
        if type(existing.faceThisObject) == "function" then
            pcall(existing.faceThisObject, existing, p)
        end
        if sData then
            sData.worldPos = { x = tx, y = ty, z = math.floor((tz or 0) + 0.5), active = true }
            LivingSurvivorData.syncToSave(sData)
        end
        LivingWorldNPC.applyImmortalShield(existing, true)
        return existing, "moved"
    end

    local spawned, err = LivingWorldNPC.instantiateNpcAtSquare(survivorId, sq, p, anchorInPlace)
    if not spawned then
        return nil, err or "Falha ao instanciar NPC"
    end
    LivingWorldNPC.applyImmortalShield(spawned, true)
    LivingWorldNPC.restoreNpcInventory(spawned, survivorId)
    return spawned, "spawned"
end

local function purgeDeserializedZombieCloneNear(x, y, z, radiusTiles)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return end
    local zList = cell:getZombieList()
    if not zList or type(zList.size) ~= "function" then return end

    local rSq = (radiusTiles or 3.0) * (radiusTiles or 3.0)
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
                end
            end
        end
    end
end

function LivingWorldNPC.restoreSpawnedNpcsAfterLoad(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or p:isDead() then return end
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getGridSquare) ~= "function" then return end

    local root = LivingSurvivorData.getSaveRoot()
    for idx, npc in ipairs(LivingRoster.getNpcs(false)) do
        local saved = root.npcs[npc.id]
        local pos = saved and saved.worldPos or nil
        if type(pos) == "table" and pos.active == true and not LivingWorldNPC.findExistingCompanion(npc.id) then
            local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            local isFollowing = (s and s.order == "Seguindo")
            local cx = tonumber(pos.x)
            local cy = tonumber(pos.y)
            local cz = math.floor(tonumber(pos.z) or 0)
            local cSq = nil

            if cx and cy then
                local d = math.sqrt((p:getX() - cx)^2 + (p:getY() - cy)^2)
                if d <= 75.0 then
                    cSq = cell:getGridSquare(math.floor(cx), math.floor(cy), cz)
                    if not cSq or not LivingWorldNPC.isStandableSquare(cSq) then
                        cSq = LivingWorldNPC.findSafeSquareNear(cx, cy, cz)
                    end
                end
            end

            if not cSq and isFollowing then
                cSq = LivingWorldNPC.findStandableNearCharacter(p, idx)
                if cSq then
                    cx = cSq:getX() + 0.5
                    cy = cSq:getY() + 0.5
                    cz = cSq:getZ()
                end
            end

            if cSq then
                if cx and cy then purgeDeserializedZombieCloneNear(cx, cy, cz, 2.5) end
                LivingWorldNPC.instantiateNpcAtSquare(npc.id, cSq, p, not isFollowing)
            end
        end
    end
end

-- =========================================================================
-- LOCALIZACAO DO NPC MAIS PROXIMO (PARA MICROFONE) & FALA OVERHEAD
-- =========================================================================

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
                    distance = d,
                    x = prefChar:getX(),
                    y = prefChar:getY(),
                    z = prefChar:getZ(),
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
                    best = {
                        id = npc.id,
                        fullname = npc.fullname,
                        distance = d,
                        x = ch:getX(),
                        y = ch:getY(),
                        z = ch:getZ(),
                        char = ch
                    }
                end
            end
        end
    end
    return best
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
    if string.len(clean) > 120 then
        clean = string.sub(clean, 1, 117) .. "..."
    end

    pcall(function()
        if type(char.Say) == "function" then
            char:Say(clean)
        end
    end)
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

function LivingWorldNPC.onTick()
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if not p or p:isDead() then return end

    LivingWorldNPC.tickCounter = LivingWorldNPC.tickCounter + 1
    if LivingWorldNPC.tickCounter < LivingWorldNPC.followCheckInterval then
        return
    end
    LivingWorldNPC.tickCounter = 0

    LivingWorldNPC.restoreSpawnedNpcsAfterLoad(p)

    LivingWorldNPC._rosterPollCounter = (LivingWorldNPC._rosterPollCounter or 0) + 1
    if LivingWorldNPC._rosterPollCounter >= 20 then
        LivingWorldNPC._rosterPollCounter = 0
        LivingWorldNPC.syncRosterStatusesLive()
    end

    local pX, pY, pZ = p:getX(), p:getY(), p:getZ()
    for idx, npc in ipairs(LivingRoster.getNpcs(false)) do
        local char = LivingWorldNPC.findExistingCompanion(npc.id)
        if char and not char:isDead() then
            local s = LivingSurvivorData.getOrCreateSurvivor(npc.id)
            local order = (s and s.order) or "Aguardando"
            local cX, cY, cZ = char:getX(), char:getY(), char:getZ()
            local dist = math.sqrt((pX - cX)^2 + (pY - cY)^2)
            local dZ = math.abs((pZ or 0) - (cZ or 0))
            local followDist = 2.2 + ((idx - 1) * 0.4)
            local md = type(char.getModData) == "function" and char:getModData() or nil
            local st = LivingWorldNPC.getAiState(npc.id)
            local immortal = LivingWorldNPC.isNpcImmortal(npc.id)

            if immortal then
                LivingWorldNPC.attractNearbyZombiesToNpc(char, 18.0)
            end
            LivingWorldNPC.updateZombieTargetSwitching(char, p, npc.id)

            local hasLos = LivingWorldNPC.hasLineOfSight(p, char)
            -- Subindo/descendo escadas: se o NPC esta seguindo e o jogador esta no andar adjacente e proximo,
            -- nao trata diferenca de andar como "perdeu visao" para nao abandonar a escada e sair vagando.
            local nearOnStairs = (order == "Seguindo" and dZ >= 0.7 and dZ <= 1.5 and dist <= 20.0)
            if hasLos or nearOnStairs then
                st.lastSeenPlayerX = pX
                st.lastSeenPlayerY = pY
                st.lastSeenPlayerZ = pZ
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
            end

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

            -- Se um zumbi alcancar o NPC (<= 1.35m), aplica ataque/ferimento e rola infeccao Knox (se canBeInfected = true)
            if threat.nearestDist <= 1.35 and (st.attackCooldown or 0) <= 0 then
                st.attackCooldown = 40 -- ~2s (onTick roda a cada 3 ticks)
                LivingWorldNPC.simulateZombieAttackOnNpc(char, npc.id)
            end

            -- Progressao suave da infeccao Knox (se infectado)
            local healthRec = ensureHealthRecord(s)
            if healthRec and healthRec.knoxInfected and healthRec.infectionProgress < 100 then
                st.infectionTick = (st.infectionTick or 0) + 1
                if st.infectionTick >= 200 then -- ~10s reais para demo/visibilidade
                    st.infectionTick = 0
                    healthRec.infectionProgress = math.min(100, healthRec.infectionProgress + 2)
                    if not immortal then
                        healthRec.hp = math.max(0, healthRec.hp - 2)
                    end
                    LivingSurvivorData.syncToSave(s)
                    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
                        LivingNpcDetailsUI.refreshIfOpen(npc.id)
                    end
                end
            end

            -- Histerese: inicia fuga ao entrar no raio seguro; so para quando sair de raioSeguro + 3m
            local shouldFlee = threat.threatened or (st.mode == "fleeing" and not threat.shouldStopFlee)

            local trustScore = (s and tonumber(s.trustScore)) or 0.5
            local forceHostile = LivingWorldNPC.isNpcForceHostile(npc.id)
            local isHostileToPlayer = forceHostile or (trustScore < 0.20) -- Switch Agressivo ou AGRESSIVO (nivel 4/20) ou pior

            if isHostileToPlayer then
                st.mode = "hostile"
                st.fleeTargetX = nil
                st.fleeTargetY = nil
                st.fleeTargetZ = nil
                LivingWorldNPC.stepHostileAttackOnPlayer(char, p, npc.id, trustScore, st)
                if md then md.isCrouching = false end
                isRunningNow = true
            elseif shouldFlee then
                st.mode = "fleeing"
                local distToFleeTarget = (st.fleeTargetX and st.fleeTargetY)
                    and math.sqrt((st.fleeTargetX - cX)^2 + (st.fleeTargetY - cY)^2)
                    or 0
                local stuck = updateStuckProgress(st, cX, cY)
                local needNewFleeTarget = (not st.fleeTargetX)
                    or (distToFleeTarget <= 2.5)
                    or (stuck >= 6)
                    or ((st.fleeRepathCooldown or 0) <= 0 and threat.nearestDist < math.max(3.5, threat.safeRadius * 0.45))

                if needNewFleeTarget then
                    local dx, dy = threat.repulseX, threat.repulseY
                    if math.abs(dx) < 0.01 and math.abs(dy) < 0.01 then
                        local ang = (ZombRand and (ZombRand(360) * math.pi / 180.0)) or (math.random() * math.pi * 2)
                        dx, dy = math.cos(ang), math.sin(ang)
                    end
                    -- Se travou em parede/obstaculo, desvia o angulo em ~55 graus para contornar
                    if stuck >= 6 then
                        local turn = (ZombRand and ZombRand(2) == 0) and 0.96 or -0.96
                        local cs, sn = math.cos(turn), math.sin(turn)
                        dx, dy = dx * cs - dy * sn, dx * sn + dy * cs
                        st.stuckTicks = 0
                    end
                    local stride = math.max(threat.safeRadius + 6.0, 14.0)
                    st.fleeTargetX = cX + dx * stride
                    st.fleeTargetY = cY + dy * stride
                    st.fleeTargetZ = cZ
                    st.fleeRepathCooldown = 14
                end

                -- Regra: perseguido por 1 ou 2 zumbis -> anda; 3 ou mais -> corre
                isRunningNow = (threat.chaserCount or 0) >= 3
                LivingWorldNPC.tryOpenDoorAhead(char, st.fleeTargetX, st.fleeTargetY)
                LivingWorldNPC.issueMove(char, st.fleeTargetX, st.fleeTargetY, st.fleeTargetZ or cZ, isRunningNow)
                if md then md.isCrouching = false end
            elseif not hasLos and not nearOnStairs and st.lastSeenPlayerX and st.lastSeenPlayerY then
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
                if order == "Seguindo" then
                    if md then
                        md.isCrouching = (type(p.isSneaking) == "function" and p:isSneaking() == true)
                    end
                    isRunningNow = p:isRunning() or p:isSprinting() or dist > 6.0
                    LivingWorldNPC.stepFollowTowardPlayer(char, p, followDist, isRunningNow, idx)
                else
                    LivingWorldNPC.stopMove(char)
                    if md then
                        md.isCrouching = false
                        if md.anchorX and md.anchorY then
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

            local isMovingNow = (md and md.isMoving == true) or st.mode == "hostile" or st.mode == "fleeing" or st.mode == "returning" or st.mode == "wandering" or (order == "Seguindo" and dist > followDist)
            local runNow = (st.mode == "hostile")
                or ((st.mode == "fleeing") and isRunningNow)
                or (isMovingNow and st.mode == "normal" and (isRunningNow or dist > 6.0 or p:isRunning() or p:isSprinting()))
            LivingWorldNPC.maintainHumanPosture(char, isMovingNow, runNow)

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
                        lostOriginZ = st.lostOriginZ
                    }
                end
                local inv = type(ch.getInventory) == "function" and ch:getInventory() or nil
                if inv then
                    s.inventoryItems = serializeContainerItems(inv, 0)
                end
                LivingSurvivorData.syncToSave(s)
            end
        end
    end
end

function LivingWorldNPC.resetSessionState()
    LivingWorldNPC.companions = {}
    LivingWorldNPC.aiState = {}
    LivingWorldNPC._zombieSwitchCooldowns = {}
    LivingWorldNPC._zombieCustomTarget = {}
    LivingWorldNPC.tickCounter = 0
end

-- Hook no painel nativo de Loot (ISInventoryPage) para expor o NPC proximo
-- como qualquer container/caixa do jogo (sem aba de inventario separada).
function LivingWorldNPC.installLootContainerHook()
    if LivingWorldNPC._installedLootHook then return end
    if type(ISInventoryPage) ~= "table" or type(ISInventoryPage.refreshBackpacks) ~= "function" then
        return
    end
    LivingWorldNPC._installedLootHook = true
    local origRefresh = ISInventoryPage.refreshBackpacks
    ISInventoryPage.refreshBackpacks = function(self, ...)
        origRefresh(self, ...)
        if self.onCharacter then return end
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(self.player or 0))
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
                    if (dx * dx + dy * dy) <= (2.8 * 2.8) then
                        pcall(function()
                            local inv = type(ch.getInventory) == "function" and ch:getInventory() or nil
                            if inv then
                                local capInfo = LivingWorldNPC.calculateNpcMaxCarry(ch, npc.id)
                                if type(inv.setCapacity) == "function" then
                                    inv:setCapacity(capInfo.maxCarry)
                                end
                                local label = tostring(npc.fullname or "NPC")
                                if type(self.addContainerButton) == "function" then
                                    self:addContainerButton(inv, nil, label, label)
                                end
                            end
                        end)
                    end
                end
            end
        end
    end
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
