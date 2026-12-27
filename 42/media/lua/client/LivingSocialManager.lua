--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingSocialManager.lua
    Descricao: Etapa 2 - SocialManager e SocialEvents.
               Coordena oportunidades de conversas espontaneas entre NPCs aliados,
               respeitando distancia, disponibilidade, perigo imediato, cooldowns
               e prioridade absoluta para o jogador.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "LivingJSON"
require "LivingQuestState"
require "LivingSurvivorData"
require "LivingSocialSystem"

LivingSocialManager = LivingSocialManager or {}

LivingSocialManager.CONFIG = {
    ENABLED = true,
    SCAN_INTERVAL_MS = 5000,
    ACTIVE_TICK_MS = 450,
    MAX_PAIR_DIST = 8.5,
    MAX_PLAYER_DIST = 16.0,
    DANGER_ZOMBIE_RADIUS = 10.5,
    GLOBAL_COOLDOWN_MS = 240000,       -- 4 minutos reais entre conversas espontaneas
    GLOBAL_COOLDOWN_GAME_HOURS = 3.0,  -- 3 horas in-game entre conversas espontaneas
    PAIR_COOLDOWN_GAME_HOURS = 12.0    -- 12 horas in-game antes da mesma dupla puxar assunto novamente
}

LivingSocialManager.state = {
    lastScanMs = 0,
    lastActiveTickMs = 0,
    lastGlobalTalkMs = 0,
    lastCombatDetectedMs = 0,
    activeConversation = nil,
    lastPairKey = nil
}

local SOCIAL_ROSTER = {
    { id = "survivor_clementine_01", name = "Clarice" },
    { id = "survivor_kenny_01",      name = "Frank" },
    { id = "survivor_glenn_01",      name = "Daniel" },
    { id = "survivor_maggie_01",     name = "Hannah" },
    { id = "survivor_rick_01",       name = "Marcus Vance" }
}

local BUSY_ORDERS = {
    Combate = true,
    Silencio = true,
    Escondida = true,
    NoCarro = true
}

local function getNowMs()
    if type(getTimestampMs) == "function" then
        return getTimestampMs()
    end
    return os.time() * 1000
end

local function getWorldHours()
    if LivingQuestState and type(LivingQuestState.getWorldHours) == "function" then
        return LivingQuestState.getWorldHours()
    end
    if type(getGameTime) == "function" and getGameTime() and type(getGameTime().getWorldAgeHours) == "function" then
        return tonumber(getGameTime():getWorldAgeHours()) or 0
    end
    return 0
end

function LivingSocialManager.makePairKey(idA, idB)
    local a = tostring(idA or "")
    local b = tostring(idB or "")
    if a == "survivor_elena_01" then a = "survivor_clementine_01" end
    if b == "survivor_elena_01" then b = "survivor_clementine_01" end
    if a < b then
        return a .. "|" .. b
    end
    return b .. "|" .. a
end

function LivingSocialManager.getPersistentSocialMeta()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if not qData then return nil end
    if type(qData.socialData) ~= "table" then
        qData.socialData = {}
    end
    local sd = qData.socialData
    if type(sd.lastGlobalTalkHour) ~= "number" then sd.lastGlobalTalkHour = -999 end
    if type(sd.pairLastTalkHour) ~= "table" then sd.pairLastTalkHour = {} end
    if type(sd.relationships) ~= "table" then sd.relationships = {} end
    if type(sd.memories) ~= "table" then sd.memories = {} end
    if type(sd.lastTopics) ~= "table" then sd.lastTopics = {} end
    return sd
end

-- Verifica se ha zumbis hostis perto do ponto da conversa (usa apenas API comprovada da Build 42)
function LivingSocialManager.countDangerZombiesNear(x, y, z, radius)
    local cell = type(getCell) == "function" and getCell() or nil
    if not cell or type(cell.getZombieList) ~= "function" then return 0 end
    local zList = cell:getZombieList()
    if not zList or type(zList.size) ~= "function" or type(zList.get) ~= "function" then return 0 end

    local r = tonumber(radius) or LivingSocialManager.CONFIG.DANGER_ZOMBIE_RADIUS
    local count = 0
    for i = 0, zList:size() - 1 do
        local zb = zList:get(i)
        if zb and type(zb.isDead) == "function" and not zb:isDead() then
            local isAlly = (LivingWorldNPC and type(LivingWorldNPC.isLivingSurvivorShell) == "function" and LivingWorldNPC.isLivingSurvivorShell(zb))
            if not isAlly then
                local dz = math.abs((tonumber(zb:getZ()) or 0) - (tonumber(z) or 0))
                if dz <= 1.2 then
                    local dx = (tonumber(zb:getX()) or x) - x
                    local dy = (tonumber(zb:getY()) or y) - y
                    if (dx * dx + dy * dy) <= (r * r) then
                        count = count + 1
                    end
                end
            end
        end
    end
    return count
end

-- Garante prioridade absoluta para o jogador (microfone, dialogo ativo, modo silencio ou canal IPC ocupado)
function LivingSocialManager.isSystemBusyForSocial(player, allowOwnSocialVoice)
    if not player or player:isDead() then return true end
    if LivingWorldNPC and LivingWorldNPC.quietMode then return true end
    if type(player.getVehicle) == "function" and player:getVehicle() ~= nil then return true end
    if LivingBridgeClient then
        if LivingBridgeClient.isRecordingVoice == true then return true end
        if LivingBridgeClient.pendingRequest ~= nil then
            if not (allowOwnSocialVoice and LivingBridgeClient.pendingRequest.isSocialVoice == true) then
                return true
            end
        end
    end
    if LivingDialogueUI and LivingDialogueUI.instance then
        local ui = LivingDialogueUI.instance
        if ui.isRecordingMic or ui.isAwaitingResponse then return true end
    end
    return false
end

-- =========================================================================
-- SOCIAL EVENTS: Detecta o gatilho contextual da conversa no mundo 3D
-- =========================================================================

LivingSocialManager.SocialEvents = {}

function LivingSocialManager.SocialEvents.detectEvent(pairInfo, player)
    local nowMs = getNowMs()
    local a = pairInfo.a
    local b = pairInfo.b

    -- 1. Preocupacao com ferimento de um dos participantes ou do jogador
    local hpA = (a.survivor and a.survivor.needs and tonumber(a.survivor.needs.health)) or 100
    local hpB = (b.survivor and b.survivor.needs and tonumber(b.survivor.needs.health)) or 100
    if hpA < 75 or hpB < 75 then
        local injuredName = (hpA < hpB) and a.name or b.name
        return {
            type = "INJURED_CONCERN",
            summary = injuredName .. " esta ferido(a) e precisa de cuidados"
        }
    end

    -- 2. Alivio pos-combate (havia perigo nos ultimos 90 segundos e agora a area limpou)
    if LivingSocialManager.state.lastCombatDetectedMs > 0
        and (nowMs - LivingSocialManager.state.lastCombatDetectedMs) <= 90000 then
        return {
            type = "POST_COMBAT_RELIEF",
            summary = "Acabaram de sobreviver a um confronto com infectados e a area acalmou"
        }
    end

    -- 3. Ambiente interno (descanso / busca dentro de uma casa ou predio)
    local sq = (a.char and type(a.char.getCurrentSquare) == "function" and a.char:getCurrentSquare()) or nil
    local room = (sq and type(sq.getRoom) == "function" and sq:getRoom()) or nil
    local roomName = (room and type(room.getName) == "function" and tostring(room:getName() or "")) or ""
    if roomName ~= "" then
        return {
            type = "INDOOR_SHELTER",
            summary = "Estao abrigados dentro de um comodo (" .. roomName .. ")"
        }
    end

    -- 4. Clima de chuva ao ar livre
    local isRaining = (type(RainManager) == "table" and type(RainManager.isRaining) == "function" and RainManager.isRaining() == true)
    if isRaining then
        return {
            type = "RAIN_WEATHER",
            summary = "Estao caminhando sob chuva forte em Knox County"
        }
    end

    -- 5. Vigilia noturna
    if type(getGameTime) == "function" and getGameTime() and type(getGameTime().getHour) == "function" then
        local hr = math.floor(tonumber(getGameTime():getHour()) or 12)
        if hr >= 20 or hr < 5 then
            return {
                type = "NIGHT_WATCH",
                summary = "Esta de noite escura e o grupo precisa manter a guarda"
            }
        end
    end

    -- 6. Caminhada / patrulha calma juntos
    return {
        type = "CALM_TRAVEL",
        summary = "Momento de calmaria caminhando ou descansando juntos com o lider"
    }
end

-- =========================================================================
-- SOCIAL MANAGER: Selecao de pares elegiveis, cooldowns e interrupcao segura
-- =========================================================================

function LivingSocialManager.findEligiblePairs(player)
    if not player or not LivingWorldNPC or type(LivingWorldNPC.findSurvivorChar) ~= "function" then
        return {}
    end

    local pX, pY, pZ = player:getX(), player:getY(), tonumber(player:getZ()) or 0
    local cfg = LivingSocialManager.CONFIG
    local sd = LivingSocialManager.getPersistentSocialMeta()
    local curH = getWorldHours()

    local available = {}
    for _, entry in ipairs(SOCIAL_ROSTER) do
        local ch = LivingWorldNPC.findSurvivorChar(entry.id)
        if ch and type(ch.isDead) == "function" and not ch:isDead() then
            local sObj = (entry.id == "survivor_clementine_01")
                and LivingSurvivorData.getOrCreateMock()
                or LivingSurvivorData.getOrCreateSurvivor(entry.id)
            local trust = (sObj and sObj.trust and tonumber(sObj.trust.playerLevel)) or 0
            local order = (sObj and sObj.state and sObj.state.currentOrder) or "Aguardando"
            local isAllied = (entry.id == "survivor_clementine_01") or (trust >= 60)

            if isAllied and not BUSY_ORDERS[order] then
                local cX, cY, cZ = ch:getX(), ch:getY(), tonumber(ch:getZ()) or 0
                local dP = math.sqrt((pX - cX)^2 + (pY - cY)^2)
                if math.abs(pZ - cZ) <= 1.0 and dP <= cfg.MAX_PLAYER_DIST then
                    table.insert(available, {
                        id = entry.id,
                        name = (sObj and sObj.fullname) or entry.name,
                        char = ch,
                        survivor = sObj,
                        x = cX,
                        y = cY,
                        z = cZ,
                        order = order
                    })
                end
            end
        end
    end

    if #available < 2 then return {} end

    local pairsOut = {}
    for i = 1, #available - 1 do
        for j = i + 1, #available do
            local a = available[i]
            local b = available[j]
            local dz = math.abs(a.z - b.z)
            local dist = math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2)
            if dz <= 0.8 and dist <= cfg.MAX_PAIR_DIST then
                local pairKey = LivingSocialManager.makePairKey(a.id, b.id)
                local lastPairH = (sd and sd.pairLastTalkHour and tonumber(sd.pairLastTalkHour[pairKey])) or -999
                if (curH - lastPairH) >= cfg.PAIR_COOLDOWN_GAME_HOURS then
                    table.insert(pairsOut, {
                        pairKey = pairKey,
                        a = a,
                        b = b,
                        dist = dist,
                        midX = (a.x + b.x) * 0.5,
                        midY = (a.y + b.y) * 0.5,
                        midZ = a.z
                    })
                end
            end
        end
    end

    return pairsOut
end

function LivingSocialManager.interruptActiveConversation(reason, announceDanger)
    local active = LivingSocialManager.state.activeConversation
    if not active then return end
    LivingSocialManager.state.activeConversation = nil

    if announceDanger and active.a and active.a.char and not active.a.char:isDead() then
        local warnLine = ("Espera! Infectados chegando, conversamos depois!")
        if active.a.id == "survivor_clementine_01" then
            LivingWorldNPC.sayOverhead("Clarice: " .. warnLine)
        else
            LivingWorldNPC.sayCompanionOverhead(active.a.id, active.a.name .. ": " .. warnLine)
        end
    end

    print("[LivingSocialManager] Conversa interrompida (" .. tostring(reason or "desconhecido") .. ").")
end

-- =========================================================================
-- ETAPA 3: CONVERSATION ENGINE (DIALOGOS ESPONTANEOS DE 2 A 4 TURNOS)
-- =========================================================================

LivingSocialManager.ConversationEngine = {}

local function buildCompactWorldSummary(player, eventInfo)
    local parts = {}
    if LivingQuestState and type(LivingQuestState.getTownAt) == "function" and player then
        table.insert(parts, "Regiao: " .. tostring(LivingQuestState.getTownAt(player:getX(), player:getY())))
    end
    if type(getGameTime) == "function" and getGameTime() and type(getGameTime().getHour) == "function" then
        local hr = math.floor(tonumber(getGameTime():getHour()) or 12)
        table.insert(parts, "Hora: " .. tostring(hr) .. "h")
    end
    local isRain = (type(RainManager) == "table" and type(RainManager.isRaining) == "function" and RainManager.isRaining() == true)
    table.insert(parts, isRain and "Clima: chovendo" or "Clima: seco")
    if eventInfo and eventInfo.summary then
        table.insert(parts, eventInfo.summary)
    end
    return table.concat(parts, " | ")
end

-- Etapa 5: Voz exclusiva sob demanda (somente no momento do turno) + fila FIFO do voice-engine.js
function LivingSocialManager.onTurnSpoken(speakerEntry, text, mood)
    if not speakerEntry or not speakerEntry.survivor or not text or text == "" then return end
    if not LivingBridgeClient or type(LivingBridgeClient.sendProactiveVoice) ~= "function" then return end
    if not LivingBridgeClient.voiceEnabled then return end
    if LivingBridgeClient.isRecordingVoice then return end
    if LivingDialogueUI and LivingDialogueUI.instance and (LivingDialogueUI.instance.isAwaitingResponse or LivingDialogueUI.instance.isRecordingMic) then
        return
    end
    -- Envia para a fila FIFO do voice-engine.js em modo presencial (FACE_TO_FACE) usando o perfil vocal exclusivo do personagem!
    LivingBridgeClient.sendProactiveVoice(text, mood or "HOPEFUL", "FACE_TO_FACE", speakerEntry.survivor, true)
end

-- Etapa 4: Atualiza relacionamentos e salva memoria social resumida no ModData
function LivingSocialManager.onConversationFinished(conv)
    if not conv then return end
    local sd = LivingSocialManager.getPersistentSocialMeta()
    if sd and conv.topic and conv.topic ~= "" then
        sd.lastTopics[conv.pairKey] = sd.lastTopics[conv.pairKey] or {}
        table.insert(sd.lastTopics[conv.pairKey], conv.topic)
        while #sd.lastTopics[conv.pairKey] > 5 do
            table.remove(sd.lastTopics[conv.pairKey], 1)
        end
    end

    if LivingSocialSystem and LivingSocialSystem.RelationshipSystem and conv.a and conv.b then
        local updatedRel = LivingSocialSystem.RelationshipSystem.applyDelta(
            conv.a.id,
            conv.b.id,
            conv.affinityDelta or 0,
            conv.tensionDelta or 0
        )
        if conv.memorySummary and conv.memorySummary ~= "" and LivingSocialSystem.SocialMemory then
            LivingSocialSystem.SocialMemory.addMemory(conv.a.id, conv.b.id, conv.memorySummary, conv.event and conv.event.type or "CALM")
        end
        print("[LivingSocialManager] Relacionamento atualizado (" .. tostring(conv.a.name) .. " <-> " .. tostring(conv.b.name)
            .. "): afinidade=" .. tostring(updatedRel.affinity)
            .. ", tensao=" .. tostring(updatedRel.tension)
            .. ", tom=" .. tostring(updatedRel.tone))
    else
        print("[LivingSocialManager] Conversa concluida: " .. tostring(conv.a.name) .. " <-> " .. tostring(conv.b.name) .. " (tema: " .. tostring(conv.topic or "") .. ")")
    end
end

function LivingSocialManager.tickActiveConversation(conv, player, nowMs)
    if not conv or not conv.turns or #conv.turns == 0 then
        LivingSocialManager.state.activeConversation = nil
        return
    end
    if nowMs < (conv.nextTurnAtMs or 0) then
        return
    end

    local idx = tonumber(conv.nextTurnIdx) or 1
    if idx > #conv.turns then
        LivingSocialManager.state.activeConversation = nil
        LivingSocialManager.onConversationFinished(conv)
        return
    end

    local turn = conv.turns[idx]
    conv.nextTurnIdx = idx + 1

    if type(turn) ~= "table" or not turn.text or turn.text == "" then
        conv.nextTurnAtMs = nowMs + 400
        return
    end

    local speaker = (turn.speakerId == conv.b.id) and conv.b or conv.a
    local listener = (speaker.id == conv.a.id) and conv.b or conv.a
    local cleanTxt = LivingFixText(tostring(turn.text))
    local mood = tostring(turn.mood or "HOPEFUL")

    -- Faz o falante olhar para o ouvinte e fazer gesto natural
    if speaker.char and listener.char and type(speaker.char.faceThisObject) == "function" then
        pcall(speaker.char.faceThisObject, speaker.char, listener.char)
    end
    if listener.char and speaker.char and type(listener.char.faceThisObject) == "function" then
        pcall(listener.char.faceThisObject, listener.char, speaker.char)
    end
    if speaker.char and LivingWorldNPC and type(LivingWorldNPC.playVisualAnimation) == "function" then
        local animBump = (idx == 1) and "ALifeWaveGreet" or "ALifeAgreeNod"
        local animPreset = (idx == 1) and "wave" or "yes"
        LivingWorldNPC.playVisualAnimation(speaker.char, animBump, animPreset, 850)
    end

    -- Exibe a fala overhead no mundo 3D
    if speaker.id == "survivor_clementine_01" then
        LivingWorldNPC.sayOverhead("Clarice: " .. cleanTxt)
    else
        LivingWorldNPC.sayCompanionOverhead(speaker.id, speaker.name .. ": " .. cleanTxt)
    end

    -- Registra no historico de ambos os personagens para manter coerencia com a IA
    if LivingSurvivorData and type(LivingSurvivorData.addMessage) == "function" then
        local tag = speaker.name .. " (Conversando com " .. listener.name .. ")"
        if speaker.survivor then
            LivingSurvivorData.addMessage(speaker.survivor, tag, false, cleanTxt)
        end
        if listener.survivor then
            LivingSurvivorData.addMessage(listener.survivor, tag, false, cleanTxt)
        end
        if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
            LivingDialogueUI.instance:refreshDialogueDisplay()
        end
    end

    -- Hook para Etapa 5 (voz exclusiva sob demanda no momento exato do turno)
    LivingSocialManager.onTurnSpoken(speaker, cleanTxt, mood)

    -- Calcula tempo natural de fala em voz alta antes do proximo turno (4.8s a 8.5s; fila FIFO garante zero corte!)
    local turnDurationMs = math.max(4800, math.min(8500, 2200 + (string.len(cleanTxt) * 58)))
    conv.nextTurnAtMs = nowMs + turnDurationMs
end

function LivingSocialManager.onOpportunityDetected(pairInfo, eventInfo, player)
    if not LivingBridgeClient or type(LivingBridgeClient.sendSocialDialogueRequest) ~= "function" then
        return
    end

    -- Marca cooldown imediatamente para impedir chamadas repetidas mesmo se a API falhar
    LivingSocialManager.markConversationTriggered(pairInfo.pairKey)

    local sd = LivingSocialManager.getPersistentSocialMeta()
    local rel = (LivingSocialSystem and LivingSocialSystem.RelationshipSystem and LivingSocialSystem.RelationshipSystem.getRelationship(pairInfo.a.id, pairInfo.b.id))
        or (sd and sd.relationships and sd.relationships[pairInfo.pairKey])
        or { affinity = 40, trust = 55, tension = 10, tone = "amizade" }
    local mems = (LivingSocialSystem and LivingSocialSystem.SocialMemory and LivingSocialSystem.SocialMemory.getRecentMemories(pairInfo.a.id, pairInfo.b.id, 3))
        or (sd and sd.memories and sd.memories[pairInfo.pairKey])
        or {}
    local topics = (sd and sd.lastTopics and sd.lastTopics[pairInfo.pairKey]) or {}

    local payload = {
        participantA = {
            id = pairInfo.a.id,
            name = pairInfo.a.name,
            health = (pairInfo.a.survivor and pairInfo.a.survivor.needs and tonumber(pairInfo.a.survivor.needs.health)) or 95,
            order = pairInfo.a.order or "Seguindo"
        },
        participantB = {
            id = pairInfo.b.id,
            name = pairInfo.b.name,
            health = (pairInfo.b.survivor and pairInfo.b.survivor.needs and tonumber(pairInfo.b.survivor.needs.health)) or 95,
            order = pairInfo.b.order or "Seguindo"
        },
        event = eventInfo,
        relationship = rel,
        memories = mems,
        lastTopics = topics,
        selectedLanguage = (LivingI18n and type(LivingI18n.getLang) == "function") and LivingI18n.getLang() or "PT",
        worldSummary = buildCompactWorldSummary(player, eventInfo)
    }

    local sent = LivingBridgeClient.sendSocialDialogueRequest(
        payload,
        function(resp)
            if not resp or resp.ok ~= true or type(resp.turns) ~= "table" or #resp.turns < 2 then
                return
            end
            local curPlayer = type(getPlayer) == "function" and getPlayer() or player
            if LivingSocialManager.isSystemBusyForSocial(curPlayer) then
                return
            end
            if not pairInfo.a.char or pairInfo.a.char:isDead() or not pairInfo.b.char or pairInfo.b.char:isDead() then
                return
            end
            if LivingSocialManager.countDangerZombiesNear(pairInfo.a.char:getX(), pairInfo.a.char:getY(), pairInfo.a.char:getZ(), LivingSocialManager.CONFIG.DANGER_ZOMBIE_RADIUS) > 0 then
                return
            end

            LivingSocialManager.state.activeConversation = {
                pairKey = pairInfo.pairKey,
                a = pairInfo.a,
                b = pairInfo.b,
                event = eventInfo,
                topic = tostring(resp.topic or eventInfo.type or "conversa"),
                turns = resp.turns,
                nextTurnIdx = 1,
                nextTurnAtMs = getNowMs(),
                affinityDelta = tonumber(resp.affinityDelta) or 0,
                tensionDelta = tonumber(resp.tensionDelta) or 0,
                memorySummary = tostring(resp.memorySummary or "")
            }
            print("[LivingSocialManager] Iniciando dialogo espontaneo (" .. tostring(pairInfo.a.name) .. " <-> " .. tostring(pairInfo.b.name) .. " | " .. tostring(#resp.turns) .. " turnos).")
        end,
        function(errReason)
            print("[LivingSocialManager] Fallback silencioso (API indisponivel): " .. tostring(errReason or ""))
        end
    )

    if sent then
        print("[LivingSocialManager] Solicitacao social enviada para Gemini: " .. tostring(pairInfo.a.name) .. " <-> " .. tostring(pairInfo.b.name) .. " (" .. tostring(eventInfo.type) .. ")")
    end
end

function LivingSocialManager.markConversationTriggered(pairKey)
    local nowMs = getNowMs()
    local curH = getWorldHours()
    LivingSocialManager.state.lastGlobalTalkMs = nowMs
    LivingSocialManager.state.lastPairKey = pairKey
    local sd = LivingSocialManager.getPersistentSocialMeta()
    if sd then
        sd.lastGlobalTalkHour = curH
        sd.pairLastTalkHour[pairKey] = curH
    end
end

function LivingSocialManager.tick(player)
    if not LivingSocialManager.CONFIG.ENABLED then return end
    if not player or player:isDead() then return end

    local nowMs = getNowMs()
    local st = LivingSocialManager.state
    local cfg = LivingSocialManager.CONFIG

    -- Se houver uma conversa ativa, monitora perigo e prioridade do jogador a cada 450ms
    if st.activeConversation then
        if (nowMs - (st.lastActiveTickMs or 0)) < cfg.ACTIVE_TICK_MS then
            return
        end
        st.lastActiveTickMs = nowMs

        local conv = st.activeConversation
        if LivingSocialManager.isSystemBusyForSocial(player, true) then
            LivingSocialManager.interruptActiveConversation("player_or_system_busy", false)
            return
        end
        if not conv.a.char or conv.a.char:isDead() or not conv.b.char or conv.b.char:isDead() then
            LivingSocialManager.interruptActiveConversation("participant_unavailable", false)
            return
        end
        local dangerCount = LivingSocialManager.countDangerZombiesNear(conv.a.char:getX(), conv.a.char:getY(), conv.a.char:getZ(), cfg.DANGER_ZOMBIE_RADIUS)
        if dangerCount > 0 then
            st.lastCombatDetectedMs = nowMs
            LivingSocialManager.interruptActiveConversation("danger_nearby", true)
            return
        end
        if type(LivingSocialManager.tickActiveConversation) == "function" then
            LivingSocialManager.tickActiveConversation(conv, player, nowMs)
        end
        return
    end

    -- Escaneamento leve a cada 5 segundos quando ocioso
    if (nowMs - (st.lastScanMs or 0)) < cfg.SCAN_INTERVAL_MS then
        return
    end
    st.lastScanMs = nowMs

    -- Registra presenca recente de perigo perto do jogador para detectar evento POST_COMBAT_RELIEF depois
    local pDanger = LivingSocialManager.countDangerZombiesNear(player:getX(), player:getY(), player:getZ(), cfg.DANGER_ZOMBIE_RADIUS)
    if pDanger > 0 then
        st.lastCombatDetectedMs = nowMs
        return
    end

    if LivingSocialManager.isSystemBusyForSocial(player) then
        return
    end

    -- Cooldown global (tempo real + horas in-game)
    if st.lastGlobalTalkMs > 0 and (nowMs - st.lastGlobalTalkMs) < cfg.GLOBAL_COOLDOWN_MS then
        return
    end
    local sd = LivingSocialManager.getPersistentSocialMeta()
    local curH = getWorldHours()
    if sd and (curH - (tonumber(sd.lastGlobalTalkHour) or -999)) < cfg.GLOBAL_COOLDOWN_GAME_HOURS then
        return
    end

    local eligible = LivingSocialManager.findEligiblePairs(player)
    if #eligible == 0 then return end

    -- Prefere uma dupla diferente da ultima que conversou
    local chosen = eligible[1]
    if #eligible > 1 then
        local filtered = {}
        for _, pair in ipairs(eligible) do
            if pair.pairKey ~= st.lastPairKey then
                table.insert(filtered, pair)
            end
        end
        local pool = (#filtered > 0) and filtered or eligible
        local idx = (type(ZombRand) == "function") and (ZombRand(#pool) + 1) or math.random(1, #pool)
        chosen = pool[idx] or pool[1]
    end

    if LivingSocialManager.countDangerZombiesNear(chosen.midX, chosen.midY, chosen.midZ, cfg.DANGER_ZOMBIE_RADIUS) > 0 then
        st.lastCombatDetectedMs = nowMs
        return
    end

    local eventInfo = LivingSocialManager.SocialEvents.detectEvent(chosen, player)
    LivingSocialManager.onOpportunityDetected(chosen, eventInfo, player)
end
