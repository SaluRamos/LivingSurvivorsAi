--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingVoicePTT.lua
    Descricao: Push-to-Talk (PTT) no atalho configurado em LivingKeybinds.lua:
      - So captura o microfone enquanto o atalho de fala estiver pressionado;
      - Exibe indicador visual de gravacao no canto inferior esquerdo da tela;
      - Ao soltar o atalho de fala, encerra a gravacao e envia o prompt ao Bridge/NPC.
--]]

require "ISUI/ISPanel"
require "LivingKeybinds"
require "LivingBridgeClient"
require "LivingWorldNPC"
require "LivingNpcDetailsUI"

LivingVoicePTT = LivingVoicePTT or {}
LivingVoicePTT.KEY = LivingKeybinds.getKeyCode("talk")
LivingVoicePTT.isRecording = false
LivingVoicePTT.wasKeyDown = false
LivingVoicePTT.activeNpcPayload = nil
LivingVoicePTT.activeVoiceContext = nil
LivingVoicePTT.pulseTimer = 0
LivingVoicePTT.indicator = nil

local RecIndicator = ISPanel:derive("LivingVoiceRecIndicator")

function RecIndicator:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.backgroundColor = { r = 0.08, g = 0.03, b = 0.03, a = 0.88 }
    o.borderColor = { r = 0.92, g = 0.22, b = 0.22, a = 0.95 }
    o.moveWithMouse = false
    o.keepOnScreen = true
    return o
end

function RecIndicator:prerender()
    local pulse = (math.sin((LivingVoicePTT.pulseTimer or 0) * 8) + 1) * 0.5
    local dotAlpha = 0.35 + 0.65 * pulse
    self.borderColor.a = 0.65 + 0.30 * pulse
    ISPanel.prerender(self)

    -- Icone de microfone centralizado (sem texto)
    local cx = math.floor(self.width / 2)
    local mr, mg, mb, ma = 1.0, 0.93, 0.93, 0.96

    -- Capsula do microfone
    self:drawRect(cx - 3, 8, 6, 2, ma, mr, mg, mb)
    self:drawRect(cx - 4, 10, 8, 10, ma, mr, mg, mb)
    self:drawRect(cx - 3, 20, 6, 2, ma, mr, mg, mb)

    -- Suporte em U
    self:drawRect(cx - 7, 16, 2, 7, ma, mr, mg, mb)
    self:drawRect(cx + 5, 16, 2, 7, ma, mr, mg, mb)
    self:drawRect(cx - 6, 23, 12, 2, ma, mr, mg, mb)

    -- Haste e base
    self:drawRect(cx - 1, 25, 2, 5, ma, mr, mg, mb)
    self:drawRect(cx - 5, 30, 10, 2, ma, mr, mg, mb)

    -- Ponto vermelho pulsante de gravacao no canto superior direito
    self:drawRect(self.width - 10, 5, 5, 5, dotAlpha, 0.96, 0.16, 0.16)
end

local function ensureIndicator()
    local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
    local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
    local w, h = 42, 42
    local x = 18
    local y = math.max(18, sh - h - 22)

    if not LivingVoicePTT.indicator then
        local panel = RecIndicator:new(x, y, w, h)
        panel:initialise()
        panel:addToUIManager()
        LivingVoicePTT.indicator = panel
    else
        LivingVoicePTT.indicator:setX(x)
        LivingVoicePTT.indicator:setY(y)
        LivingVoicePTT.indicator:setWidth(w)
        LivingVoicePTT.indicator:setHeight(h)
        LivingVoicePTT.indicator:setVisible(true)
    end
    return LivingVoicePTT.indicator
end

local function hideIndicator()
    if LivingVoicePTT.indicator then
        LivingVoicePTT.indicator:setVisible(false)
    end
end

local function buildNpcPayloadFromRef(near, visualTargeted)
    if not near then return nil end
    return {
        id = near.id,
        fullname = near.fullname,
        nickname = near.nickname or "",
        visualTargeted = visualTargeted == true,
        distance = math.floor((tonumber(near.distance) or 0) * 10 + 0.5) / 10,
        x = math.floor(tonumber(near.x) or 0),
        y = math.floor(tonumber(near.y) or 0),
        z = math.floor(tonumber(near.z) or 0),
        hasWristWatch = (near.hasWristWatch == true),
        inventory = near.inventory
    }
end

local function buildVoiceTargetContext(player)
    local vh = rawget(_G, "LivingViewpointHUD")
    local visualId = (type(vh) == "table" and type(vh.getTargetedNpcId) == "function")
        and vh.getTargetedNpcId() or nil

    if visualId and player and LivingWorldNPC and type(LivingWorldNPC.getNearestSpawnedNpc) == "function" then
        local visualNear = LivingWorldNPC.getNearestSpawnedNpc(player, 20.0, visualId)
        if visualNear and visualNear.id == visualId then
            local payload = buildNpcPayloadFromRef(visualNear, true)
            return payload, true, { visualId }
        end
    end

    local nearbyIds = {}
    if LivingWorldNPC and type(LivingWorldNPC.getNearbyNpcIds) == "function" then
        nearbyIds = LivingWorldNPC.getNearbyNpcIds(player, 25.0)
    end

    local preferredId = (LivingNpcDetailsUI and LivingNpcDetailsUI.window and LivingNpcDetailsUI.window:isVisible())
        and LivingNpcDetailsUI.window.npcId or nil
    local near = (player and LivingWorldNPC and type(LivingWorldNPC.getNearestSpawnedNpc) == "function")
        and LivingWorldNPC.getNearestSpawnedNpc(player, 20.0, preferredId) or nil
    return buildNpcPayloadFromRef(near, false), false, nearbyIds
end

local function isTypingInUi()
    if type(MainScreen) == "table" and MainScreen.instance and MainScreen.instance:isVisible() then
        return true
    end
    if type(getCore) == "function" then
        local core = getCore()
        if core and type(core.isChatActive) == "function" then
            local ok, active = pcall(core.isChatActive, core)
            if ok and active then return true end
        end
    end
    return false
end

function LivingVoicePTT.startRecording(player)
    if LivingVoicePTT.isRecording then return end
    LivingVoicePTT.isRecording = true
    LivingVoicePTT.pulseTimer = 0
    local npcPayload, visualTargeted, nearbyIds = buildVoiceTargetContext(player)
    local gameTimeStr = (LivingWorldNPC and type(LivingWorldNPC.getFormattedGameTime) == "function")
        and LivingWorldNPC.getFormattedGameTime() or nil
    local npcWatches = (LivingWorldNPC and type(LivingWorldNPC.getNpcWatchStates) == "function")
        and LivingWorldNPC.getNpcWatchStates() or nil
    local npcInventories = (LivingWorldNPC and type(LivingWorldNPC.getNpcInventoryMapForPrompt) == "function")
        and LivingWorldNPC.getNpcInventoryMapForPrompt() or nil
    local ctx = {
        npc = npcPayload,
        visualTargeted = visualTargeted == true,
        nearbyNpcIds = nearbyIds,
        gameTime = gameTimeStr,
        npcWatches = npcWatches,
        npcInventories = npcInventories
    }
    LivingVoicePTT.activeNpcPayload = npcPayload
    LivingVoicePTT.activeVoiceContext = ctx

    ensureIndicator()

    LivingBridgeClient.sendVoiceControl("START_RECORD", ctx)
end

function LivingVoicePTT.stopAndSend(player)
    if not LivingVoicePTT.isRecording then return end
    LivingVoicePTT.isRecording = false
    hideIndicator()
    local ctx = LivingVoicePTT.activeVoiceContext
    LivingVoicePTT.activeNpcPayload = nil
    LivingVoicePTT.activeVoiceContext = nil
    if not ctx then
        local npcPayload, visualTargeted, nearbyIds = buildVoiceTargetContext(player)
        local gameTimeStr = (LivingWorldNPC and type(LivingWorldNPC.getFormattedGameTime) == "function")
            and LivingWorldNPC.getFormattedGameTime() or nil
        local npcWatches = (LivingWorldNPC and type(LivingWorldNPC.getNpcWatchStates) == "function")
            and LivingWorldNPC.getNpcWatchStates() or nil
        local npcInventories = (LivingWorldNPC and type(LivingWorldNPC.getNpcInventoryMapForPrompt) == "function")
            and LivingWorldNPC.getNpcInventoryMapForPrompt() or nil
        ctx = {
            npc = npcPayload,
            visualTargeted = visualTargeted == true,
            nearbyNpcIds = nearbyIds,
            gameTime = gameTimeStr,
            npcWatches = npcWatches,
            npcInventories = npcInventories
        }
    end
    LivingBridgeClient.sendVoiceControl("STOP_RECORD", ctx)
end

function LivingVoicePTT.cancelRecording()
    if not LivingVoicePTT.isRecording then return end
    LivingVoicePTT.isRecording = false
    LivingVoicePTT.activeNpcPayload = nil
    LivingVoicePTT.activeVoiceContext = nil
    hideIndicator()
    LivingBridgeClient.sendVoiceControl("CANCEL_RECORD")
end

local function onTick()
    if LivingVoicePTT.isRecording then
        LivingVoicePTT.pulseTimer = (LivingVoicePTT.pulseTimer or 0) + 0.03
    end

    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)

    if not player or (type(player.isDead) == "function" and player:isDead()) then
        if LivingVoicePTT.isRecording then
            LivingVoicePTT.cancelRecording()
        end
        LivingVoicePTT.wasKeyDown = false
        return
    end

    if isTypingInUi() then
        if LivingVoicePTT.isRecording then
            LivingVoicePTT.cancelRecording()
        end
        LivingVoicePTT.wasKeyDown = false
        return
    end

    local keyDown = false
    if type(isKeyDown) == "function" then
        LivingVoicePTT.KEY = LivingKeybinds.getKeyCode("talk") or LivingVoicePTT.KEY
        local ok, down = pcall(isKeyDown, LivingVoicePTT.KEY)
        keyDown = ok and (down == true)
    end

    if keyDown and not LivingVoicePTT.wasKeyDown then
        LivingVoicePTT.startRecording(player)
    elseif not keyDown and LivingVoicePTT.wasKeyDown then
        LivingVoicePTT.stopAndSend(player)
    end
    LivingVoicePTT.wasKeyDown = keyDown
end

function LivingVoicePTT.onMainMenuEnter()
    LivingVoicePTT.cancelRecording()
    LivingVoicePTT.wasKeyDown = false
end

function LivingVoicePTT.onPlayerDeath()
    LivingVoicePTT.cancelRecording()
    LivingVoicePTT.wasKeyDown = false
end

Events.OnTick.Add(onTick)
Events.OnMainMenuEnter.Add(LivingVoicePTT.onMainMenuEnter)
Events.OnPlayerDeath.Add(LivingVoicePTT.onPlayerDeath)

return LivingVoicePTT
