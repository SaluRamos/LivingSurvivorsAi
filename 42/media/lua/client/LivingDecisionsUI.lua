--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/client/LivingDecisionsUI.lua
    Descricao: Interface Cinematografica de Dilemas Decisivos (4 escolhas + barra de 15s)
               + Notificacao estilo Telltale ("Fulano vai lembrar disso.") no topo esquerdo
               + Reacao imediata em 3D e voz exclusiva na fila FIFO.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "LivingJSON"
require "LivingDecisions"

-- =========================================================================
-- 1. NOTIFICACAO ESTILO TELLTALE ("Fulano vai lembrar disso.")
-- =========================================================================

LivingDecisionToast = ISPanel:derive("LivingDecisionToast")
LivingDecisionToast.instance = nil

function LivingDecisionToast:new(text, durationMs)
    local x = 24
    local y = 78
    local w = 440
    local h = 54
    local o = ISPanel.new(self, x, y, w, h)
    o.messageText = LivingFixText(tostring(text or ""))
    o.startMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    o.durationMs = tonumber(durationMs) or 6500
    o.background = false
    o.moveWithMouse = false
    return o
end

function LivingDecisionToast:prerender()
    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local elapsed = nowMs - (self.startMs or nowMs)
    if elapsed >= self.durationMs then
        self:close()
        return
    end

    local alpha = 0.94
    if elapsed < 350 then
        alpha = 0.94 * (elapsed / 350)
    elseif elapsed > (self.durationMs - 700) then
        alpha = 0.94 * ((self.durationMs - elapsed) / 700)
    end
    alpha = math.max(0.05, math.min(0.95, alpha))

    self:drawRect(0, 0, self.width, self.height, alpha, 0.05, 0.06, 0.09)
    self:drawRect(0, 0, 5, self.height, alpha, 0.96, 0.72, 0.22)
    self:drawRectBorder(0, 0, self.width, self.height, alpha, 0.88, 0.64, 0.20)

    local header = (LivingI18n and LivingI18n.t) and LivingI18n.t("dec_recorded") or LivingFixText(("DECIS" .. string.char(195) .. "O REGISTRADA"))
    self:drawText(header, 14, 7, 0.98, 0.78, 0.28, alpha, UIFont.Small)

    local line = self.messageText
    if string.len(line) > 64 then
        line = string.sub(line, 1, 61) .. "..."
    end
    self:drawText(line, 14, 27, 0.96, 0.96, 0.98, alpha, UIFont.Small)
end

function LivingDecisionToast:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingDecisionToast.instance == self then
        LivingDecisionToast.instance = nil
    end
end

function LivingDecisionToast.show(text)
    if LivingDecisionToast.instance then
        LivingDecisionToast.instance:close()
    end
    local toast = LivingDecisionToast:new(text, 6500)
    toast:initialise()
    toast:addToUIManager()
    LivingDecisionToast.instance = toast
    return toast
end

-- =========================================================================
-- 2. JANELA CINEMATOGRAFICA DE DILEMA (4 ESCOLHAS + BARRA DE 15 SEGUNDOS)
-- =========================================================================

LivingDecisionsUI = ISCollapsableWindow:derive("LivingDecisionsUI")
LivingDecisionsUI.instance = nil
LivingDecisionsUI.lastAutoScanMs = 0

function LivingDecisionsUI:new(dilemma)
    local sw = getCore() and getCore():getScreenWidth() or 1280
    local sh = getCore() and getCore():getScreenHeight() or 720
    local winW = 620
    local winH = 310
    local winX = math.max(20, math.floor((sw - winW) / 2))
    local winY = math.max(40, sh - winH - 72)

    local o = ISCollapsableWindow.new(self, winX, winY, winW, winH)
    o.dilemma = dilemma
    o.title = LivingFixText(dilemma.title or "DECISAO DO LIDER")
    o.resizable = false
    o.moveWithMouse = true
    o.backgroundColor = {r=0.06, g=0.07, b=0.10, a=0.96}
    o.borderColor = {r=0.95, g=0.68, b=0.22, a=1.0}
    o.startMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    o.timerTotalMs = (LivingDecisions.DECISION_TIMER_SECONDS or 15.0) * 1000
    o.resolved = false
    return o
end

local function wrapLines(text, maxChars)
    local out = {}
    local words = {}
    for w in string.gmatch(tostring(text or ""), "%S+") do
        table.insert(words, w)
    end
    local cur = ""
    for _, w in ipairs(words) do
        if cur == "" then
            cur = w
        elseif string.len(cur) + 1 + string.len(w) <= maxChars then
            cur = cur .. " " .. w
        else
            table.insert(out, cur)
            cur = w
        end
    end
    if cur ~= "" then table.insert(out, cur) end
    return out
end

function LivingDecisionsUI:createChildren()
    ISCollapsableWindow.createChildren(self)

    local titleH = self:titleBarHeight()
    local pad = 14
    local innerW = self.width - (pad * 2)
    local btnStartY = titleH + 106
    local btnH = 38
    local gapY = 8

    local palette = {
        { bg = {0.13, 0.34, 0.22}, bd = {0.38, 0.88, 0.54} },
        { bg = {0.14, 0.24, 0.38}, bd = {0.42, 0.72, 0.96} },
        { bg = {0.42, 0.24, 0.10}, bd = {0.96, 0.64, 0.24} },
        { bg = {0.26, 0.18, 0.28}, bd = {0.72, 0.52, 0.84} }
    }

    self.choiceButtons = {}
    for i = 1, 4 do
        local ch = self.dilemma.choices[i]
        if ch then
            local by = btnStartY + ((i - 1) * (btnH + gapY))
            local labelStr = LivingFixText(tostring(ch.label or ("Opcao " .. tostring(i))))
            local btn = ISButton:new(pad, by, innerW, btnH, labelStr, self, function(ui)
                ui:chooseOption(i, false)
            end)
            btn:initialise()
            btn:instantiate()
            btn.font = UIFont.Small
            local pal = palette[i] or palette[1]
            btn.backgroundColor = {r=pal.bg[1], g=pal.bg[2], b=pal.bg[3], a=0.95}
            btn.backgroundColorMouseOver = {
                r=math.min(1.0, pal.bg[1] + 0.14),
                g=math.min(1.0, pal.bg[2] + 0.14),
                b=math.min(1.0, pal.bg[3] + 0.14),
                a=1.0
            }
            btn.borderColor = {r=pal.bd[1], g=pal.bd[2], b=pal.bd[3], a=1.0}
            self:addChild(btn)
            self.choiceButtons[i] = btn
        end
    end
end

function LivingDecisionsUI:chooseOption(choiceIndex, isTimeout)
    if self.resolved then return end
    self.resolved = true

    local picked = LivingDecisions.resolveChoice(self.dilemma.id, choiceIndex, isTimeout)
    self:close()

    if not picked then return end

    -- 1. Notificacao estilo Telltale no canto superior esquerdo
    if picked.toast and picked.toast ~= "" then
        LivingDecisionToast.show(picked.toast)
    end

    -- 2. Reacao imediata em 3D + fala overhead + voz exclusiva na fila FIFO!
    local p = type(getPlayer) == "function" and getPlayer() or nil
    local rId = picked.replySurvivorId
    local rText = LivingFixText(tostring(picked.replyText or ""))

    if rId and rText ~= "" then
        local rChar = LivingWorldNPC and type(LivingWorldNPC.findSurvivorChar) == "function" and LivingWorldNPC.findSurvivorChar(rId) or nil
        if rChar and type(rChar.isDead) == "function" and not rChar:isDead() then
            if p and type(rChar.faceThisObject) == "function" then
                pcall(rChar.faceThisObject, rChar, p)
            end
            if picked.replyAnim and LivingWorldNPC.playVisualAnimation then
                local preset = (picked.replyAnim == "ALifeNoThanks") and "no_thanks" or "yes"
                LivingWorldNPC.playVisualAnimation(rChar, picked.replyAnim, preset, 1100)
            end
        end

        local rSv = (rId == "survivor_clementine_01")
            and LivingSurvivorData.getOrCreateMock()
            or LivingSurvivorData.getOrCreateSurvivor(rId)
        local rName = (rSv and rSv.fullname) or "Sobrevivente"

        if rId == "survivor_clementine_01" then
            LivingWorldNPC.sayOverhead("Clarice: " .. rText)
        else
            LivingWorldNPC.sayCompanionOverhead(rId, rName .. ": " .. rText)
        end

        if LivingBridgeClient and type(LivingBridgeClient.sendProactiveVoice) == "function" and rSv then
            local mode = (self.dilemma.id == "COMMANDER_ULTIMATUM") and "RADIO" or "FACE_TO_FACE"
            LivingBridgeClient.sendProactiveVoice(rText, picked.replyMood or "TENSE", mode, rSv, true)
        end
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end
end

function LivingDecisionsUI:prerender()
    ISCollapsableWindow.prerender(self)
    if self.resolved then return end

    local titleH = self:titleBarHeight()
    local pad = 14
    local innerW = self.width - (pad * 2)

    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    local elapsed = nowMs - (self.startMs or nowMs)
    local remainingMs = math.max(0, self.timerTotalMs - elapsed)
    local ratio = math.max(0.0, math.min(1.0, remainingMs / self.timerTotalMs))

    -- Caixa de contexto do dilema
    local boxY = titleH + 8
    local boxH = 66
    self:drawRect(pad, boxY, innerW, boxH, 0.90, 0.10, 0.11, 0.15)
    self:drawRectBorder(pad, boxY, innerW, boxH, 0.95, 0.92, 0.65, 0.22)

    local lines = wrapLines(LivingFixText(self.dilemma.prompt or ""), 78)
    for idx = 1, math.min(3, #lines) do
        self:drawText(lines[idx], pad + 10, boxY + 6 + ((idx - 1) * 18), 0.96, 0.94, 0.90, 1.0, UIFont.Small)
    end

    -- Barra de tempo regressiva de 15 segundos (Verde -> Ambar -> Vermelho urgente!)
    local barY = boxY + boxH + 10
    local barH = 12
    local barR, barG, barB = 0.28, 0.88, 0.48
    if ratio <= 0.33 then
        barR, barG, barB = 0.96, 0.24, 0.24
    elseif ratio <= 0.60 then
        barR, barG, barB = 0.96, 0.72, 0.20
    end
    self:drawRect(pad, barY, innerW, barH, 0.88, 0.04, 0.05, 0.07)
    self:drawRect(pad, barY, math.floor(innerW * ratio), barH, 0.98, barR, barG, barB)
    self:drawRectBorder(pad, barY, innerW, barH, 0.90, 0.45, 0.48, 0.55)

    local secLeft = math.ceil(remainingMs / 1000)
    local timerLabel = (LivingI18n and LivingI18n.t) and LivingI18n.t("dec_timer", secLeft) or LivingFixText(("Tempo para decidir: " .. tostring(secLeft) .. "s"))
    self:drawTextCentre(timerLabel, self.width / 2, self.height - 20, 0.82, 0.84, 0.88, 0.95, UIFont.Small)

    if remainingMs <= 0 then
        self:chooseOption(nil, true)
    end
end

function LivingDecisionsUI:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if LivingDecisionsUI.instance == self then
        LivingDecisionsUI.instance = nil
    end
end

function LivingDecisionsUI.openDilemma(dilemmaId, forceOpen)
    local dilemma = LivingDecisions.CATALOG[dilemmaId]
    if not dilemma then return nil end
    if not forceOpen and LivingDecisions.hasCompleted(dilemmaId) then return nil end
    if LivingDecisionsUI.instance and LivingDecisionsUI.instance:getIsVisible() then
        return LivingDecisionsUI.instance
    end
    local ui = LivingDecisionsUI:new(dilemma)
    ui:initialise()
    ui:addToUIManager()
    LivingDecisionsUI.instance = ui
    return ui
end

-- Atalhos de teclado [1]-[4] enquanto o painel de decisao estiver aberto
function LivingDecisionsUI.onKeyPressed(key)
    local ui = LivingDecisionsUI.instance
    if not ui or not ui:getIsVisible() or ui.resolved then return end
    if Keyboard then
        if key == Keyboard.KEY_1 then ui:chooseOption(1, false)
        elseif key == Keyboard.KEY_2 then ui:chooseOption(2, false)
        elseif key == Keyboard.KEY_3 then ui:chooseOption(3, false)
        elseif key == Keyboard.KEY_4 then ui:chooseOption(4, false)
        end
    end
end

-- =========================================================================
-- 3. GATILHOS AUTOMATICOS SEGUROS NO MUNDO (NUNCA EM COMBATE!)
-- =========================================================================

local function isNpcAliveAndNear(survivorId, p, maxDist, requireRecruited)
    if not p or not LivingWorldNPC or type(LivingWorldNPC.findSurvivorChar) ~= "function" then return false end
    local ch = LivingWorldNPC.findSurvivorChar(survivorId)
    if not ch or type(ch.isDead) ~= "function" or ch:isDead() then return false end
    local dz = math.abs((tonumber(p:getZ()) or 0) - (tonumber(ch:getZ()) or 0))
    local d = math.sqrt((p:getX() - ch:getX())^2 + (p:getY() - ch:getY())^2)
    if dz > 1.0 or d > (maxDist or 12.0) then return false end
    if requireRecruited and survivorId ~= "survivor_clementine_01" then
        local sv = LivingSurvivorData.getOrCreateSurvivor(survivorId)
        if not sv or not sv.trust or (tonumber(sv.trust.playerLevel) or 0) < 60 then
            return false
        end
    end
    return true
end

function LivingDecisionsUI.tickAutoTriggers(player)
    if not player or player:isDead() then return end
    if LivingDecisionsUI.instance and LivingDecisionsUI.instance:getIsVisible() then return end

    local nowMs = (type(getTimestampMs) == "function" and getTimestampMs()) or (os.time() * 1000)
    if (nowMs - (LivingDecisionsUI.lastAutoScanMs or 0)) < 8000 then return end
    LivingDecisionsUI.lastAutoScanMs = nowMs

    -- Nunca interrompe combate, direcao de veiculo, microfone ou janela de radio aberta!
    if type(player.getVehicle) == "function" and player:getVehicle() ~= nil then return end
    if LivingBridgeClient and (LivingBridgeClient.isRecordingVoice or LivingBridgeClient.pendingRequest) then return end
    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then return end
    if LivingSocialManager and LivingSocialManager.state and LivingSocialManager.state.activeConversation then return end
    if LivingSocialManager and LivingSocialManager.countDangerZombiesNear then
        if LivingSocialManager.countDangerZombiesNear(player:getX(), player:getY(), player:getZ(), 12.0) > 0 then
            return
        end
    end

    if not LivingDecisions.canTriggerNewDilemma() then return end

    local qData = LivingQuestState.getData()
    local curH = LivingQuestState.getWorldHours()

    -- Dilema 1: A Verdade sobre Gui e Cris (logo apos descobrir o destino dos pais, perto da Clarice)
    if not LivingDecisions.hasCompleted("CLARICE_TRUTH")
        and (qData.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD or qData.stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO or qData.toldClemParentsDead == true)
        and isNpcAliveAndNear("survivor_clementine_01", player, 10.0, false) then
        LivingDecisionsUI.openDilemma("CLARICE_TRUTH", false)
        return
    end

    -- Dilema 2: Conflito Frank vs Xerife Marcus (quando ambos estao recrutados e perto do lider)
    if not LivingDecisions.hasCompleted("FRANK_VS_MARCUS")
        and isNpcAliveAndNear("survivor_kenny_01", player, 12.0, true)
        and isNpcAliveAndNear("survivor_rick_01", player, 12.0, true) then
        LivingDecisionsUI.openDilemma("FRANK_VS_MARCUS", false)
        return
    end

    -- Dilema 3: Ultimato do Comandante na 88.4 MHz (apos a 2a chamada dele)
    local gs = LivingQuestState.getGovernorState and LivingQuestState.getGovernorState() or nil
    if not LivingDecisions.hasCompleted("COMMANDER_ULTIMATUM")
        and gs and (tonumber(gs.callIndex) or 0) >= 2
        and isNpcAliveAndNear("survivor_clementine_01", player, 12.0, false) then
        LivingDecisionsUI.openDilemma("COMMANDER_ULTIMATUM", false)
        return
    end

    -- Dilema 4: Clarice deve aprender a lutar? (Clarice + Frank ou Hannah perto apos 36h)
    if not LivingDecisions.hasCompleted("CLARICE_WEAPON")
        and curH >= 36.0
        and isNpcAliveAndNear("survivor_clementine_01", player, 12.0, false)
        and (isNpcAliveAndNear("survivor_kenny_01", player, 12.0, true) or isNpcAliveAndNear("survivor_maggie_01", player, 12.0, true)) then
        LivingDecisionsUI.openDilemma("CLARICE_WEAPON", false)
        return
    end

    -- Dilema 5: Pressao medica da Hannah (quando alguem do grupo ou o lider esta ferido < 72%)
    if not LivingDecisions.hasCompleted("HANNAH_WOUNDED_STOP")
        and isNpcAliveAndNear("survivor_maggie_01", player, 12.0, true) then
        local someoneHurt = false
        local bd = type(player.getBodyDamage) == "function" and player:getBodyDamage() or nil
        if bd and type(bd.getOverallBodyHealth) == "function" and (tonumber(bd:getOverallBodyHealth()) or 100) < 72 then
            someoneHurt = true
        end
        if not someoneHurt then
            for _, cid in ipairs({ "survivor_clementine_01", "survivor_kenny_01", "survivor_glenn_01", "survivor_maggie_01", "survivor_rick_01" }) do
                local sv = (cid == "survivor_clementine_01") and LivingSurvivorData.getOrCreateMock() or LivingSurvivorData.getOrCreateSurvivor(cid)
                if sv and sv.needs and (tonumber(sv.needs.health) or 100) < 72 then
                    someoneHurt = true
                    break
                end
            end
        end
        if someoneHurt then
            LivingDecisionsUI.openDilemma("HANNAH_WOUNDED_STOP", false)
            return
        end
    end
end

if Events and Events.OnKeyPressed and type(Events.OnKeyPressed.Add) == "function" then
    Events.OnKeyPressed.Add(LivingDecisionsUI.onKeyPressed)
end
