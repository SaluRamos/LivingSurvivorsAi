--[[
    Living Survivors AI (Fork - Core Minimalista) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcDetailsUI.lua
    Descricao: Janela "Ver detalhes do NPC" com switches de:
      - Seguir jogador (ON = Seguindo | OFF = Aguardando)
      - Invencibilidade (ON = imortal, nao agra e nao e perseguido por zumbis)
      - Botao rapido para conversar (ou segurar tecla V para Push-to-Talk)
--]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISTickBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "LivingRoster"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingDialogueUI"

LivingNpcDetailsUI = LivingNpcDetailsUI or {}
LivingNpcDetailsUI.window = nil

local DetailsWindow = ISCollapsableWindow:derive("LivingNpcDetailsWindow")

function DetailsWindow:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad = 14
    local y = 32
    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    local npcMeta = LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(self.npcId) or nil
    local locText = "Knox Country"
    if npcMeta then
        locText = tostring(npcMeta.town or "Knox Country") .. " (" .. tostring(npcMeta.x) .. ", " .. tostring(npcMeta.y) .. ", Z=" .. tostring(npcMeta.z or 0) .. ")"
    elseif s.spawnLocation then
        locText = tostring(s.spawnLocation.town or "Knox Country") .. " (" .. tostring(s.spawnLocation.x or 0) .. ", " .. tostring(s.spawnLocation.y or 0) .. ", Z=" .. tostring(s.spawnLocation.z or 0) .. ")"
    end

    local tScore = LivingRoster.getTrustScore(s)
    local fScore = LivingRoster.getFriendshipScore(s)
    local rScore = LivingRoster.getRomanceScore(s)
    local age = tonumber(s.age) or 30

    local infoLines = {
        { text = "Nome: " .. tostring(s.fullname or "Sobrevivente") .. "  (" .. tostring(age) .. " anos)", r = 0.96, g = 0.98, b = 1.0 },
        { text = "Profissao: " .. tostring(s.profession or "Sobrevivente"), r = 0.80, g = 0.88, b = 0.96 },
        { text = "Local: " .. locText, r = 0.96, g = 0.80, b = 0.35 },
        { text = (age < 18)
            and string.format("Confianca: %.2f  |  Amizade: %.2f", tScore, fScore)
            or string.format("Confianca: %.2f  |  Amizade: %.2f  |  Romance: %.2f", tScore, fScore, rScore),
          r = 0.45, g = 0.90, b = 0.72 }
    }

    for _, line in ipairs(infoLines) do
        local lbl = ISLabel:new(pad, y, 18, line.text, line.r, line.g, line.b, 1.0, UIFont.Small, true)
        lbl:initialise()
        self:addChild(lbl)
        y = y + 20
    end

    y = y + 10

    -- Switch 1: Seguir jogador
    self.followBox = ISTickBox:new(pad, y, self.width - pad * 2, 24, "", self, self.onFollowToggle)
    self.followBox:initialise()
    self.followBox:instantiate()
    self.followBox:addOption("Seguir jogador")
    local isFollowing = (s.state and s.state.currentOrder == "Seguindo")
    self.followBox:setSelected(1, isFollowing == true)
    self:addChild(self.followBox)
    y = y + 30

    -- Switch 2: Invencibilidade (nao agra / nao e perseguido por zumbis)
    self.invBox = ISTickBox:new(pad, y, self.width - pad * 2, 24, "", self, self.onInvincibleToggle)
    self.invBox:initialise()
    self.invBox:instantiate()
    self.invBox:addOption("Invencibilidade (nao agra nem e perseguido por zumbis)")
    local isInv = LivingWorldNPC.isNpcInvincible and LivingWorldNPC.isNpcInvincible(self.npcId) or true
    self.invBox:setSelected(1, isInv == true)
    self:addChild(self.invBox)
    y = y + 36

    local hint = ISLabel:new(pad, y, 18, "Dica: segure [V] para gravar e solte para enviar a fala para a LLM.", 0.65, 0.76, 0.88, 1.0, UIFont.Small, true)
    hint:initialise()
    self:addChild(hint)

    local btnY = self.height - 40
    self.talkBtn = ISButton:new(pad, btnY, 170, 26, "Conversar (Chat / K)", self, function()
        local curS = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        LivingDialogueUI.openDialogue(curS, "FACE_TO_FACE")
    end)
    self.talkBtn:initialise()
    self.talkBtn:instantiate()
    self.talkBtn.backgroundColor = { r = 0.08, g = 0.45, b = 0.68, a = 1 }
    self.talkBtn.borderColor = { r = 0.35, g = 0.78, b = 0.98, a = 1 }
    self:addChild(self.talkBtn)

    self.closeBtn = ISButton:new(self.width - pad - 100, btnY, 100, 26, "Fechar", self, function()
        self:close()
    end)
    self.closeBtn:initialise()
    self.closeBtn:instantiate()
    self:addChild(self.closeBtn)
end

function DetailsWindow:onFollowToggle(index, selected)
    local order = selected and "Seguindo" or "Aguardando"
    if LivingWorldNPC and LivingWorldNPC.setSimpleOrder then
        LivingWorldNPC.setSimpleOrder(self.npcId, order)
    end
end

function DetailsWindow:onInvincibleToggle(index, selected)
    if LivingWorldNPC and LivingWorldNPC.setNpcInvincible then
        LivingWorldNPC.setNpcInvincible(self.npcId, selected == true)
    end
end

function DetailsWindow:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingNpcDetailsUI.window == self then
        LivingNpcDetailsUI.window = nil
    end
end

function DetailsWindow:new(x, y, width, height, npcId)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.npcId = npcId
    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    o.title = "Detalhes do NPC - " .. tostring(s.fullname or "Sobrevivente")
    o.resizable = false
    o.pin = true
    o.backgroundColor = { r = 0.04, g = 0.06, b = 0.10, a = 0.95 }
    return o
end

function LivingNpcDetailsUI.open(npcId)
    if not npcId then return end
    if LivingNpcDetailsUI.window then
        pcall(function()
            LivingNpcDetailsUI.window:setVisible(false)
            LivingNpcDetailsUI.window:removeFromUIManager()
        end)
        LivingNpcDetailsUI.window = nil
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w, h = 440, 250
    local win = DetailsWindow:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h, npcId)
    win:initialise()
    win:addToUIManager()
    LivingNpcDetailsUI.window = win
end

return LivingNpcDetailsUI
