--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingVoicePTT.lua
    Descricao: Push-to-Talk (PTT) na tecla V:
      - So captura o microfone enquanto a tecla V estiver pressionada;
      - Exibe indicador visual de gravacao no canto inferior esquerdo da tela;
      - Ao soltar a tecla V, encerra a gravacao e envia o prompt ao Bridge/NPC.
--]]

require "ISUI/ISPanel"
require "LivingBridgeClient"
require "LivingWorldNPC"
require "LivingNpcDetailsUI"

LivingVoicePTT = LivingVoicePTT or {}
LivingVoicePTT.KEY = (Keyboard and Keyboard.KEY_V) or 47
LivingVoicePTT.isRecording = false
LivingVoicePTT.wasKeyDown = false
LivingVoicePTT.activeNpcPayload = nil
LivingVoicePTT.pulseTimer = 0
LivingVoicePTT.indicator = nil

local RecIndicator = ISPanel:derive("LivingVoiceRecIndicator")

function RecIndicator:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.backgroundColor = { r = 0.08, g = 0.03, b = 0.03, a = 0.88 }
    o.borderColor = { r = 0.92, g = 0.22, b = 0.22, a = 0.95 }
    o.moveWithMouse = false
    o.keepOnScreen = true
    o.labelText = "REC  Gravando mic... (solte V)"
    return o
end

function RecIndicator:prerender()
    ISPanel.prerender(self)
    local pulse = (math.sin((LivingVoicePTT.pulseTimer or 0) * 8) + 1) * 0.5
    local dotAlpha = 0.45 + 0.55 * pulse
    self:drawRect(12, math.floor((self.height - 12) / 2), 12, 12, dotAlpha, 0.95, 0.16, 0.16)
    self:drawText(self.labelText, 32, 9, 1.0, 0.92, 0.92, 1.0, UIFont.Small)
end

local function ensureIndicator()
    local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
    local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
    local w, h = 250, 32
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

local function getNearestNpcPayload(player)
    if not player or not LivingWorldNPC or type(LivingWorldNPC.getNearestSpawnedNpc) ~= "function" then
        return nil
    end
    local preferredId = (LivingNpcDetailsUI and LivingNpcDetailsUI.window and LivingNpcDetailsUI.window:isVisible())
        and LivingNpcDetailsUI.window.npcId or nil
    local near = LivingWorldNPC.getNearestSpawnedNpc(player, 20.0, preferredId)
    if not near then return nil end
    return {
        id = near.id,
        fullname = near.fullname,
        distance = math.floor(near.distance * 10 + 0.5) / 10,
        x = math.floor(near.x),
        y = math.floor(near.y),
        z = math.floor(near.z)
    }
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
    local npcPayload = getNearestNpcPayload(player)
    LivingVoicePTT.activeNpcPayload = npcPayload

    local ind = ensureIndicator()
    if npcPayload and npcPayload.fullname then
        ind.labelText = "REC  " .. tostring(npcPayload.fullname) .. " (solte V)"
    else
        ind.labelText = "REC  Gravando mic... (solte V)"
    end

    LivingBridgeClient.sendVoiceControl("START_RECORD", { npc = npcPayload })
end

function LivingVoicePTT.stopAndSend(player)
    if not LivingVoicePTT.isRecording then return end
    LivingVoicePTT.isRecording = false
    hideIndicator()
    local npcPayload = LivingVoicePTT.activeNpcPayload or getNearestNpcPayload(player)
    LivingVoicePTT.activeNpcPayload = nil
    LivingBridgeClient.sendVoiceControl("STOP_RECORD", { npc = npcPayload })
end

function LivingVoicePTT.cancelRecording()
    if not LivingVoicePTT.isRecording then return end
    LivingVoicePTT.isRecording = false
    LivingVoicePTT.activeNpcPayload = nil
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
