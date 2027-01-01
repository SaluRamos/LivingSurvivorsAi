--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Modulo: 42/media/lua/client/npc/LivingNpcSpawn.lua
    Descricao: Instanciacao 3D, spawn ao lado do jogador, limpeza de clones e restauracao pos-load.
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
    md.livingSurvivorHostile = false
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
    local wasDead = false
    if sData then
        local curHp = (sData.health and tonumber(sData.health.hp)) or 100
        if sData.isDead == true or curHp <= 0 then
            wasDead = true
            sData.isDead = false
            sData.resting = false
            sData.health = {
                hp = 100,
                knoxInfected = false,
                infectionProgress = 0,
                lastAttackKind = "",
                wounds = {}
            }
            LivingSurvivorData.syncToSave(sData)
        end
    end
    local anchorInPlace = not (sData and sData.order == "Seguindo")

    local existing = LivingWorldNPC.findExistingCompanion(survivorId)
    if existing and not existing:isDead() then
        LivingWorldNPC.stopMove(existing)
        LivingWorldNPC.moveCharacterInstant(existing, tx, ty, tz)
        local md = type(existing.getModData) == "function" and existing:getModData() or nil
        if md then
            md.livingAllowDeath = false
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
        if wasDead and type(LivingWorldNPC.healNpc) == "function" then
            LivingWorldNPC.healNpc(survivorId)
        end
        LivingWorldNPC.applyImmortalShield(existing, true)
        return existing, wasDead and "revived" or "moved"
    end

    local spawned, err = LivingWorldNPC.instantiateNpcAtSquare(survivorId, sq, p, anchorInPlace)
    if not spawned then
        return nil, err or "Falha ao instanciar NPC"
    end
    if wasDead and type(LivingWorldNPC.healNpc) == "function" then
        LivingWorldNPC.healNpc(survivorId)
    end
    LivingWorldNPC.applyImmortalShield(spawned, true)
    LivingWorldNPC.restoreNpcInventory(spawned, survivorId)
    return spawned, wasDead and "revived" or "spawned"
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
        local zbMd = zb and type(zb.getModData) == "function" and zb:getModData() or nil
        if zb and not LivingWorldNPC.isLivingSurvivorShell(zb) and not (zbMd and zbMd.livingZombifiedCorpse == true) then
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
            local hpVal = (s and s.health and tonumber(s.health.hp)) or 100
            if (s and s.isDead == true) or hpVal <= 0 then
                pos.active = false
            else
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
                local spawned = LivingWorldNPC.instantiateNpcAtSquare(npc.id, cSq, p, not isFollowing)
                if spawned then
                    if type(LivingWorldNPC.restoreNpcInventory) == "function" then
                        LivingWorldNPC.restoreNpcInventory(spawned, npc.id)
                    end
                    if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                        LivingWorldNPC.syncWornClothesFromInventory(spawned, false)
                    end
                end
            end
            end
        end
    end
end


return LivingWorldNPC
