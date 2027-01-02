--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/client/LivingNpcDetailsUI.lua
    Descricao: Janela "Inspecionar NPC" no estilo Character Info do PZ:
      - Informacoes: relacionamento, variaveis configuraveis, raios e acoes exclusivas;
      - Habilidades: categorias estilo PZ com barra de 10 blocos dourados (Forca=5, Aptidao Fisica=5, demais=0);
      - Saude: barra vertical de vida, estado geral, partes feridas, Curar Tudo e Causar Ferimento.
      - Protecao: defesa contra mordidas e arranhoes por parte do corpo.
    Nota: o inventario do NPC e acessado por proximidade no painel nativo de Loot do PZ.
--]]

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTickBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISToolTip"
require "ISUI/ISPanelJoypad"
require "LivingKeybinds"
require "LivingRoster"
require "LivingRelationshipEnums"
require "LivingSurvivorData"
require "LivingWorldNPC"
require "LivingNpcMapPrint"
require "LivingNpcSettings"

local C_a_acute = string.char(225)
local C_a_tilde = string.char(227)
local C_a_circ  = string.char(226)
local C_c_cedil = string.char(231)
local C_e_acute = string.char(233)
local C_e_circ  = string.char(234)
local C_i_acute = string.char(237)
local C_o_acute = string.char(243)
local C_o_tilde = string.char(245)

local TEXT_NO_NPC_RELATIONSHIPS = "Ainda n" .. C_a_tilde .. "o h" .. C_a_acute .. " conversas registradas com outros NPCs."
local LABEL_NPC_RELATIONSHIP_TRUST = "Confian" .. C_c_cedil .. "a"
local TEXT_NPC_RELATIONSHIPS_BRIDGE_SUFFIX = " rela" .. C_c_cedil .. C_a_tilde .. "o(" .. C_o_tilde .. "es) no bridge"

LivingNpcDetailsUI = LivingNpcDetailsUI or {}
LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
LivingNpcDetailsUI.window = nil

local SKILL_GROUPS = {
    { header = "Agricultura", skills = { "Abate", "Agricultura", "Cuidados com Animais" } },
    { header = "Combate - Armas de Fogo", skills = { "Pontaria", "Recarga" } },
    { header = "Combate - Corpo a Corpo", skills = { "Contundentes Curtos", "Contundentes Longos", "Lancas", "Laminas Curtas", "Laminas Longas", "Machados", "Manutencao" } },
    { header = "Fabricacao", skills = { "Alvenaria", "Carpintaria", "Ceramica", "Costura", "Culinaria", "Eletrica", "Entalhamento", "Ferraria", "Lascamento", "Mecanica", "Soldagem", "Vidraria" } },
    { header = "Fisica", skills = { "Agilidade", "Aptidao Fisica", "Corrida", "Discricao", "Forca", "Furtividade" } },
    { header = "Sobrevivencia", skills = { "Armadilhas", "Coleta", "Pesca", "Primeiros Socorros", "Rastreamento" } }
}

local function trimTextToWidth(text, font, maxW)
    local s = tostring(text or "")
    local tm = getTextManager and getTextManager() or nil
    if not tm or type(tm.MeasureStringX) ~= "function" or not maxW or maxW <= 20 then
        return s
    end
    if tm:MeasureStringX(font or UIFont.Small, s) <= maxW then
        return s
    end
    while string.len(s) > 4 and tm:MeasureStringX(font or UIFont.Small, s .. "...") > maxW do
        s = string.sub(s, 1, string.len(s) - 1)
    end
    return s .. "..."
end

local MapCanvasPanel = ISPanel:derive("LivingNpcMapCanvas")

local TelemetryTextPanel = ISPanel:derive("LivingNpcTelemetryTextPanel")

function TelemetryTextPanel:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.text = "Clique em 'Gerar Telemetria' para coletar o estado atual do mundo."
    o.lines = { o.text }
    o.scrollOffset = 0
    o.backgroundColor = { r = 0.025, g = 0.035, b = 0.05, a = 0.98 }
    o.borderColor = { r = 0.30, g = 0.36, b = 0.44, a = 0.90 }
    return o
end

function TelemetryTextPanel:setText(text)
    self.text = tostring(text or "")
    self.lines = {}
    for line in (self.text .. "\n"):gmatch("(.-)\n") do
        table.insert(self.lines, line)
    end
    self.scrollOffset = 0
end

function TelemetryTextPanel:getDisplayLines()
    local output = {}
    local tm = getTextManager and getTextManager() or nil
    local maxWidth = math.max(40, self.width - 16)
    for _, sourceLine in ipairs(self.lines or {}) do
        local current = ""
        for word in tostring(sourceLine):gmatch("%S+") do
            local candidate = current == "" and word or (current .. " " .. word)
            if current ~= "" and tm and tm.MeasureStringX and tm:MeasureStringX(UIFont.Small, candidate) > maxWidth then
                table.insert(output, current)
                current = word
            else
                current = candidate
            end
        end
        table.insert(output, current)
    end
    return output
end

function TelemetryTextPanel:onMouseWheel(del)
    local tm = getTextManager and getTextManager() or nil
    local lineHeight = (tm and tm.getFontHeight and tm:getFontHeight(UIFont.Small) or 16) + 3
    local visibleLines = math.max(1, math.floor((self.height - 12) / lineHeight))
    local maxOffset = math.max(0, #self:getDisplayLines() - visibleLines)
    self.scrollOffset = math.max(0, math.min(maxOffset, self.scrollOffset + (tonumber(del) or 0) * 3))
    return true
end

function TelemetryTextPanel:render()
    ISPanel.render(self)
    self:setStencilRect(0, 0, self.width, self.height)
    local tm = getTextManager and getTextManager() or nil
    local lines = self:getDisplayLines()
    local lineHeight = (tm and tm.getFontHeight and tm:getFontHeight(UIFont.Small) or 16) + 3
    local visibleLines = math.max(1, math.floor((self.height - 12) / lineHeight))
    local startAt = math.max(1, math.floor(self.scrollOffset or 0) + 1)
    local endAt = math.min(#lines, startAt + visibleLines - 1)
    for index = startAt, endAt do
        self:drawText(lines[index], 8, 6 + (index - startAt) * lineHeight, 0.82, 0.88, 0.94, 1.0, UIFont.Small)
    end
    self:clearStencilRect()
    self:drawRectBorder(0, 0, self.width, self.height, 0.85, 0.30, 0.36, 0.44)
end

function MapCanvasPanel:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.scene = nil
    o.mapMode = "combined"
    o.panX = 0
    o.panY = 0
    o.dragging = false
    o.dragLastX = 0
    o.dragLastY = 0
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.98 }
    o.borderColor = { r = 0.38, g = 0.44, b = 0.54, a = 0.80 }
    return o
end

function MapCanvasPanel:getDisplaySide()
    if not self.scene then
        return math.min(self.width or 460, self.height or 460)
    end
    local resPx = self.scene.resPx or self.width or 1024
    if self.zoomFactor and self.zoomFactor > 0 then
        return math.max(128, math.floor(resPx * self.zoomFactor + 0.5))
    end
    return math.max(128, math.min(self.width or resPx, self.height or resPx))
end

function MapCanvasPanel:clampPan()
    if not self.scene then
        self.panX, self.panY = 0, 0
        return
    end
    local viewSide = self:getDisplaySide()
    local maxPanX = math.max(0, viewSide - self.width)
    local maxPanY = math.max(0, viewSide - self.height)
    self.panX = math.max(0, math.min(maxPanX, self.panX or 0))
    self.panY = math.max(0, math.min(maxPanY, self.panY or 0))
end

function MapCanvasPanel:onMouseWheel(del)
    if not self.scene then return true end
    local resPx = self.scene.resPx or 1024
    local fitSide = math.max(128, math.min(self.width or resPx, self.height or resPx))
    local fitScale = fitSide / math.max(1, resPx)
    local curScale = (self.zoomFactor and self.zoomFactor > 0) and self.zoomFactor or fitScale
    local step = (del < 0) and 1.18 or (1.0 / 1.18)
    local nextScale = math.max(math.min(0.45, fitScale), math.min(2.5, curScale * step))
    if math.abs(nextScale - fitScale) < 0.04 and del > 0 then
        self.zoomFactor = nil
        self.panX, self.panY = 0, 0
    else
        self.zoomFactor = nextScale
        self:clampPan()
    end
    return true
end

function MapCanvasPanel:resetPan()
    if not self.scene then
        self.panX, self.panY = 0, 0
        return
    end
    local resPx = self.scene.resPx or self.width
    self.panX = math.max(0, math.floor((resPx - self.width) * 0.5))
    self.panY = math.max(0, math.floor((resPx - self.height) * 0.5))
    self:clampPan()
end

function MapCanvasPanel:onMouseDown(x, y)
    self.dragging = true
    self.dragLastX = x
    self.dragLastY = y
    return true
end

function MapCanvasPanel:onMouseMove(dx, dy)
    if not self.dragging or not self.scene then return end
    local resPx = self.scene.resPx or self.width
    if resPx <= self.width and resPx <= self.height then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    self.panX = (self.panX or 0) - (mx - (self.dragLastX or mx))
    self.panY = (self.panY or 0) - (my - (self.dragLastY or my))
    self.dragLastX = mx
    self.dragLastY = my
    self:clampPan()
end

function MapCanvasPanel:onMouseUp(x, y)
    self.dragging = false
    return true
end

function MapCanvasPanel:onMouseUpOutside(x, y)
    self.dragging = false
end

function MapCanvasPanel:render()
    ISPanel.render(self)
    self:setStencilRect(0, 0, self.width, self.height)
    if self.scene and LivingNpcMapPrint and type(LivingNpcMapPrint.renderSceneInPanel) == "function" then
        self:clampPan()
        local viewSide = self:getDisplaySide()
        local ox = (viewSide <= self.width) and math.floor((self.width - viewSide) * 0.5) or (-self.panX)
        local oy = (viewSide <= self.height) and math.floor((self.height - viewSide) * 0.5) or (-self.panY)
        LivingNpcMapPrint.renderSceneInPanel(self, self.scene, ox, oy, self.mapMode, viewSide)
    else
        self:drawTextCentre("Sem print capturada. Clique em 'Tirar Print' acima.", math.floor(self.width / 2), math.floor(self.height / 2) - 8, 0.72, 0.78, 0.86, 0.95, UIFont.Small)
    end
    self:clearStencilRect()
    self:drawRectBorder(0, 0, self.width, self.height, 0.75, 0.38, 0.44, 0.54)
end

local DetailsWindow = ISCollapsableWindow:derive("LivingNpcDetailsWindow")

local ACTION_RADIO_ITEMS = {
    { id = "none", label = "Nada (ficar parado)", tooltip = "Remove a ordem manual. O NPC volta ao comportamento padr" .. C_a_tilde .. "o do sistema e ainda pode reagir a amea" .. C_c_cedil .. "as." },
    { id = "hostile_player", label = "Agressivo (atacar player ativamente)", tooltip = "Torna o NPC hostil ao jogador. Ele pode persegui-lo e tentar atac" .. C_a_acute .. "-lo." },
    { id = "aggressive_zombies", label = "Agressivo (atacar zumbis ativamente)", tooltip = "O NPC procura e ataca zumbis quando o combate est" .. C_a_acute .. " permitido. Requer 'Permitir combate com zumbis' ativado e medo de zumbis desativado." },
    { id = "rest", label = "Descansar", tooltip = "Interrompe outras ordens e mant" .. C_e_acute .. "m o NPC descansando. Um zumbi pr" .. C_o_acute .. "ximo pode interromper o descanso." },
    { id = "follow", label = "Seguir player [" .. LivingKeybinds.getKeyLabel("follow") .. "]", tooltip = "O NPC segue o jogador. O atalho " .. LivingKeybinds.getKeyLabel("follow") .. " alterna a ordem de seguir." },
    { id = "follow_fear", label = "Seguir player, com medo de zumbis", tooltip = "O NPC segue o jogador, mas tenta fugir quando zumbis representam perigo. A fuga pode interromper outras tarefas." },
    { id = "smoke", label = "Fumar", tooltip = "O NPC inicia a anima" .. C_c_cedil .. C_a_tilde .. "o de fumar enquanto permanece parado. Combate ou perigo pr" .. C_o_acute .. "ximo pode interromper a a" .. C_c_cedil .. C_a_tilde .. "o." },
    { id = "read_book", label = "Ler livro", tooltip = "O NPC inicia a anima" .. C_c_cedil .. C_a_tilde .. "o de leitura enquanto permanece parado. Combate ou perigo pr" .. C_o_acute .. "ximo pode interromper a a" .. C_c_cedil .. C_a_tilde .. "o." },
    { id = "fishing", label = "Pescar", isActivity = true, tooltip = "Procura um local com " .. C_a_acute .. "gua e tenta pescar com uma vara." },
    { id = "exercise", label = "Exercitar", isActivity = true, tooltip = "Executa o exerc" .. C_i_acute .. "cio marcado nas op" .. C_c_cedil .. C_o_tilde .. "es abaixo." },
    { id = "dance", label = "Dan" .. C_c_cedil .. "ar", isActivity = true, tooltip = "Executa a dan" .. C_c_cedil .. "a escolhida nas op" .. C_c_cedil .. C_o_tilde .. "es abaixo." },
    { id = "wash_sink", label = "Lavar-se na pia", isActivity = true, tooltip = "Procura uma pia dentro do raio e tenta lavar o rosto nela." },
    { id = "scavenge", label = "Coletar recursos", isActivity = true, tooltip = "Procura recursos na regi" .. C_a_tilde .. "o. O campo Foco escolhe a categoria que o NPC tenta encontrar." },
    { id = "chop_tree", label = "Cortar arvore", isActivity = true, tooltip = "Procura uma " .. C_a_acute .. "rvore e tenta cort" .. C_a_acute .. "-la com um machado." },
    { id = "watch_tv", label = "Assistir TV", isActivity = true, tooltip = "Procura uma TV e um assento pr" .. C_o_acute .. "ximos para se sentar e assistir." },
    { id = "cook", label = "Cozinhar", isActivity = true, tooltip = "Procura uma superf" .. C_i_acute .. "cie de preparo e tenta cozinhar nela." },
    { id = "self_treat", label = "Tratar ferimentos", isActivity = true, tooltip = "Tenta tratar os ferimentos do pr" .. C_o_acute .. "prio NPC usando materiais dispon" .. C_i_acute .. "veis por perto." },
    { id = "treat_player", label = "Tratar ferimentos (player)", isActivity = true, tooltip = "Procura o jogador ferido dentro do raio e tenta tratar seus ferimentos." },
    { id = "toilet", label = "Usar banheiro", isActivity = true, tooltip = "Procura um vaso sanit" .. C_a_acute .. "rio utiliz" .. C_a_acute .. "vel e tenta se sentar." },
    { id = "loot_house", label = "Lotear casa", isActivity = true, tooltip = "Procura itens dispon" .. C_i_acute .. "veis na casa atual ou na regi" .. C_a_tilde .. "o configurada." },
    { id = "eat", label = "Comer", isActivity = true, tooltip = "Usa um alimento seguro que esteja no invent" .. C_a_acute .. "rio do NPC." },
    { id = "drink", label = "Beber de lata/garrafa", isActivity = true, tooltip = "Usa uma bebida segura em lata ou garrafa que esteja no invent" .. C_a_acute .. "rio do NPC." }
}

local ACTION_PARAM_TOOLTIPS = {
    durationSec = "Tempo, em segundos, que a atividade executa depois de come" .. C_c_cedil .. "ar. O deslocamento at" .. C_e_acute .. " o local n" .. C_a_tilde .. "o conta. Ao terminar, ela pode ser tentada novamente ap" .. C_o_acute .. "s um breve intervalo se continuar selecionada e as condi" .. C_c_cedil .. C_o_tilde .. "es forem atendidas.",
    searchRadius = "Dist" .. C_a_circ .. "ncia de busca em quadrados do mapa ao redor do NPC para encontrar o alvo ou objeto necess" .. C_a_acute .. "rio. Um valor maior permite procurar mais longe. O limite varia conforme a atividade.",
    exerciseType = "Escolhe qual movimento de exerc" .. C_i_acute .. "cio o NPC executa.",
    danceType = "Escolhe o estilo de dan" .. C_c_cedil .. "a que o NPC executa.",
    focusCategory = "Escolhe a categoria de recursos que o NPC tenta encontrar. 'Sem foco (Geral)' permite uma busca geral. Algumas categorias exigem n" .. C_i_acute .. "vel de Coleta."
}

local function setUiTooltip(control, text)
    if not control or type(text) ~= "string" then return end
    if type(control.setTooltip) == "function" then
        pcall(function() control:setTooltip(text) end)
    end
    control.tooltip = text
end

local INFO_VARIABLE_TOOLTIPS = {
    ["eatToCure (250 kcal = 10% vida)"] = "Quando ativo, o NPC consome calorias para recuperar vida. A cada 250 kcal, recupera 10% da vida.",
    ["enableHungry (fome real global)"] = "Ativa ou desativa a fome real para todos os NPCs. O estado e compartilhado pelo save.",
    ["enableThirst (sede real global)"] = "Ativa ou desativa a sede real para todos os NPCs. O estado e compartilhado pelo save.",
    ["Permitir comer quando solicitado"] = "Permite que o NPC coma quando receber uma solicitacao valida do jogador ou da IA.",
    ["Permitir beber de lata/garrafa quando solicitado"] = "Permite que o NPC beba de latas e garrafas quando receber uma solicitacao valida.",
    ["Imortalidade"] = "Impede que este NPC morra. Nao recupera vida que ja foi perdida.",
    ["Imunidade (nao recebe nenhum dano)"] = "Impede que este NPC receba dano de qualquer fonte.",
    ["Permitir combate com zumbis"] = "Permite que este NPC ataque zumbis quando as regras de combate e confianca permitirem.",
    ["enableBreakEquipment (desgastar equipamentos)"] = "Permite que armas e equipamentos percam condicao durante o uso.",
    ["Permitir conversas automaticas entre NPCs proximos"] = "Ativa tentativas espontaneas de conversa entre NPCs proximos. Usa os intervalos, chance e limite de trocas abaixo.",
    ["Restringir ao horario do jogo"] = "Quando ativo, conversas espontaneas so comecam dentro do intervalo de horario configurado abaixo.",
    ["engageZombiesRadiusWhenOutnumbered (m)"] = "Distancia em metros usada para procurar zumbis quando o NPC esta em desvantagem numerica.",
    ["Distancia fuga perseguida (m)"] = "Distancia de seguranca usada pelo NPC para encerrar uma fuga enquanto estiver sendo perseguido.",
    ["Distancia segura sem perseg. (m)"] = "Distancia minima de seguranca que o NPC tenta manter de uma ameaca quando nao esta sendo perseguido.",
    ["Alcance do descanso (m)"] = "Raio em metros para procurar um local de descanso valido.",
    ["Raio de vagar perdido (m)"] = "Raio em metros que limita a busca por um destino quando o NPC esta vagando sem objetivo.",
    ["zombieChangeTargetChanceWhenProvocated:"] = "Chance entre 0 e 1 de um zumbi provocado trocar seu alvo para este NPC.",
    minIntervalMinutes = "Tempo real minimo, em minutos, entre tentativas automaticas de conversa.",
    maxIntervalMinutes = "Tempo real maximo, em minutos, entre tentativas automaticas de conversa.",
    chancePerAttempt = "Probabilidade percentual de iniciar uma conversa em cada tentativa.",
    startHour = "Primeira hora do dia do jogo em que conversas espontaneas podem comecar.",
    endHour = "Ultima hora do dia do jogo em que conversas espontaneas podem comecar. Inicio igual ao fim permite o dia inteiro.",
    maxRounds = "Numero maximo de falas trocadas em uma conversa automatica.",
    pauseBetweenTurnsSeconds = "Pausa em segundos entre as falas dos NPCs durante uma conversa automatica."
}

local LLM_ACTION_TOOLTIPS = {
    CUT_TREES = "Permite que a LLM escolha cortar arvores como atividade do NPC.",
    GATHER = "Permite que a LLM escolha coletar recursos como atividade do NPC.",
    LOOT_HOUSE = "Permite que a LLM escolha vasculhar residencias e procurar itens.",
    FISH = "Permite que a LLM escolha pescar como atividade do NPC.",
    EAT = "Permite que a LLM escolha comer quando a atividade estiver disponivel.",
    DRINK = "Permite que a LLM escolha beber de lata ou garrafa.",
    IDLE = "Permite que a LLM escolha ficar sem fazer nada.",
    TREAT_INJURIES = "Permite que a LLM escolha tratar ferimentos."
}

local FALLBACK_ACTIVITY_PARAMS = {
    fishing = { durationSec = 20, searchRadius = 8 },
    exercise = { durationSec = 20, exerciseType = "squats" },
    dance = { durationSec = 30, danceType = "hiphop" },
    wash_sink = { durationSec = 12, searchRadius = 4 },
    scavenge = { durationSec = 18, searchRadius = 50, focusCategory = "None" },
    chop_tree = { durationSec = 20, searchRadius = 10 },
    watch_tv = { durationSec = 30, searchRadius = 8 },
    cook = { durationSec = 18, searchRadius = 15 },
    self_treat = { durationSec = 6, searchRadius = 15 },
    treat_player = { durationSec = 5, searchRadius = 20 },
    toilet = { durationSec = 15, searchRadius = 12 },
    loot_house = { durationSec = 120, searchRadius = 15 },
    eat = { durationSec = 2.2 },
    drink = { durationSec = 2.2 }
}

local ActionRadioBox = ISTickBox:derive("LivingNpcActionRadio")

function ActionRadioBox:new(x, y, width, height, target, method, arg1)
    local o = ISTickBox.new(self, x, y, width, height, "", target, method, arg1)
    o.keepOnScreen = false
    o.boxSize = 16
    o.textGap = 8
    o.itemHgt = math.max(18, (tonumber(o.fontHgt) or 15) + 4)
    o.circleTexture = (type(getTexture) == "function") and getTexture("media/ui/RadioButtonCircle.png") or nil
    o.indicatorTexture = (type(getTexture) == "function") and getTexture("media/ui/RadioButtonIndicator.png") or nil
    return o
end

function ActionRadioBox:render()
    local y = 0
    local totalHgt = #self.options * (self.itemHgt + 10) - 10
    y = y + (self.height - totalHgt) / 2
    local fontHgt = tonumber(self.fontHgt) or 15
    local textDY = (self.itemHgt - fontHgt) / 2
    local boxDY = (self.itemHgt - self.boxSize) / 2

    for i, v in ipairs(self.options) do
        local isSel = (self.selected[i] == true)
        local disabled = (not self.enable) or (self.disabledOptions[v] == true)
        local isHover = (not disabled) and self:isMouseOver() and (self.mouseOverOption == i)

        if self.circleTexture and self.indicatorTexture then
            local cr, cg, cb, ca = 0.44, 0.48, 0.56, 0.95
            if isHover then
                cr, cg, cb, ca = 0.78, 0.86, 0.96, 1.0
            elseif isSel then
                cr, cg, cb, ca = 0.44, 0.84, 0.98, 1.0
            end
            self:drawTextureScaled(self.circleTexture, self.leftMargin, y + boxDY, self.boxSize, self.boxSize, ca, cr, cg, cb)
            if isSel then
                self:drawTextureScaled(self.indicatorTexture, self.leftMargin, y + boxDY, self.boxSize, self.boxSize, 1.0, 0.36, 0.86, 1.0)
            end
        else
            local bx = self.leftMargin + 1
            local by = y + boxDY + 1
            local sz = math.max(10, self.boxSize - 2)
            if isHover then
                self:drawRect(bx, by, sz, sz, 0.95, 0.24, 0.28, 0.34)
            else
                self:drawRect(bx, by, sz, sz, 0.85, 0.08, 0.09, 0.12)
            end
            self:drawRectBorder(bx, by, sz, sz, 0.95, isSel and 0.44 or 0.48, isSel and 0.84 or 0.52, isSel and 0.98 or 0.60)
            if isSel then
                local inner = math.max(4, sz - 6)
                self:drawRect(bx + 3, by + 3, inner, inner, 1.0, 0.36, 0.86, 1.0)
            end
        end

        local tr, tg, tb, ta = 0.80, 0.84, 0.90, 1.0
        if disabled then
            tr, tg, tb, ta = 0.48, 0.50, 0.54, 1.0
        elseif isSel then
            tr, tg, tb, ta = 0.58, 0.92, 1.0, 1.0
        elseif isHover then
            tr, tg, tb, ta = 0.98, 0.98, 1.0, 1.0
        end
        self:drawText(v, self.leftMargin + self.boxSize + self.textGap, y + textDY, tr, tg, tb, ta, self.font)
        y = y + self.itemHgt + 10
    end

    if self:isMouseOver() and self.mouseOverOption and self.mouseOverOption ~= 0 and self.tooltip then
        local text = self.tooltip
        if not self.tooltipUI then
            self.tooltipUI = ISToolTip:new()
            self.tooltipUI:setOwner(self)
            self.tooltipUI:setVisible(false)
            self.tooltipUI:setAlwaysOnTop(true)
        end
        if not self.tooltipUI:getIsVisible() then
            if string.find(tostring(self.tooltip), "\n", 1, true) then
                self.tooltipUI.maxLineWidth = 1000
            else
                self.tooltipUI.maxLineWidth = 300
            end
            self.tooltipUI:addToUIManager()
            self.tooltipUI:setVisible(true)
        end
        self.tooltipUI.description = text
        self.tooltipUI:setX(self:getMouseX() + 23)
        self.tooltipUI:setY(self:getMouseY() + 23)
    else
        if self.tooltipUI and self.tooltipUI:getIsVisible() then
            self.tooltipUI:setVisible(false)
            self.tooltipUI:removeFromUIManager()
        end
    end
end

function ActionRadioBox:setVisible(vis)
    if not vis and self.tooltipUI and self.tooltipUI:getIsVisible() then
        self.tooltipUI:setVisible(false)
        self.tooltipUI:removeFromUIManager()
    end
    ISTickBox.setVisible(self, vis)
end

local function isEntryFocusedSafe(entry)
    if not entry then return false end
    local focused = false
    pcall(function()
        if entry.isFocused then focused = entry:isFocused() == true end
        if not focused and entry.getIsFocused then focused = entry:getIsFocused() == true end
    end)
    return focused
end

local function setEntryTextSafe(entry, text, force)
    if not entry then return end
    if force or not isEntryFocusedSafe(entry) then
        entry:setText(tostring(text or ""))
    end
end

local function notifyActionBlocked(npcId, msg)
    local text = tostring(msg or "Acao bloqueada para este NPC.")
    if npcId and type(LivingWorldNPC.sayNpcOverhead) == "function" then
        pcall(LivingWorldNPC.sayNpcOverhead, npcId, text)
    end
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if player and type(player.Say) == "function" then
        pcall(player.Say, player, text)
    end
end

local function applyNpcActionFallback(npcId, actionId, combatOn)
    local s = npcId and LivingSurvivorData.getOrCreateSurvivor(npcId) or nil
    if not s then return false end

    local preserveCombat = (combatOn == true)
    if actionId ~= "hostile_player" then
        if s.forceHostile == true and type(LivingWorldNPC.setNpcForceHostile) == "function" then
            LivingWorldNPC.setNpcForceHostile(npcId, false)
        else
            s.forceHostile = false
        end
    end

    if actionId ~= "follow" and actionId ~= "follow_fear" and s.order == "Seguindo" then
        if type(LivingWorldNPC.setFollowOrder) == "function" then
            LivingWorldNPC.setFollowOrder(npcId, false)
        else
            s.order = "Aguardando"
        end
    end

    if actionId ~= "follow_fear" then
        s.fearZombies = false
        if LivingWorldNPC.aiState and LivingWorldNPC.aiState[npcId] then
            local st = LivingWorldNPC.aiState[npcId]
            if st.mode == "fleeing" then st.mode = "normal" end
            st.fleeTargetX, st.fleeTargetY, st.fleeTargetZ, st.fleeRepathCooldown = nil, nil, nil, 0
        end
    end

    if type(LivingWorldNPC.clearOtherNpcActions) == "function" then
        local keepKind = "none"
        local keepAct = nil
        if actionId == "aggressive_zombies" then
            keepKind = "combat"
        elseif actionId == "rest" then
            keepKind = "rest"
        elseif actionId == "smoke" or actionId == "read_book" then
            keepKind = actionId
        elseif actionId ~= "none" and actionId ~= "hostile_player" and actionId ~= "follow" and actionId ~= "follow_fear" then
            keepKind = "activity"
            keepAct = actionId
        end
        LivingWorldNPC.clearOtherNpcActions(npcId, keepKind, keepAct)
    end

    s.combatEnabled = preserveCombat
    if actionId ~= "aggressive_zombies" then
        s.aggressiveZombies = false
    end

    if actionId == "none" then
        s.activeAction = "none"
    elseif actionId == "hostile_player" then
        s.activeAction = "hostile_player"
        if type(LivingWorldNPC.setNpcForceHostile) == "function" then
            LivingWorldNPC.setNpcForceHostile(npcId, true)
        else
            s.forceHostile = true
        end
    elseif actionId == "aggressive_zombies" then
        s.activeAction = "aggressive_zombies"
        if type(LivingWorldNPC.setNpcAggressiveToZombies) == "function" then
            LivingWorldNPC.setNpcAggressiveToZombies(npcId, true)
        else
            s.aggressiveZombies = true
        end
        s.combatEnabled = true
        preserveCombat = true
    elseif actionId == "rest" then
        s.activeAction = "rest"
        if type(LivingWorldNPC.setNpcResting) == "function" then
            LivingWorldNPC.setNpcResting(npcId, true)
        else
            s.resting = true
        end
    elseif actionId == "follow" then
        s.activeAction = "follow"
        s.fearZombies = false
        if type(LivingWorldNPC.setFollowOrder) == "function" then
            LivingWorldNPC.setFollowOrder(npcId, true)
        else
            s.order = "Seguindo"
        end
    elseif actionId == "follow_fear" then
        s.activeAction = "follow_fear"
        if type(LivingWorldNPC.setNpcFearZombies) == "function" then
            LivingWorldNPC.setNpcFearZombies(npcId, true)
        else
            s.fearZombies = true
        end
        if type(LivingWorldNPC.setFollowOrder) == "function" then
            LivingWorldNPC.setFollowOrder(npcId, true)
        else
            s.order = "Seguindo"
        end
    elseif actionId == "smoke" or actionId == "read_book" then
        s.activeAction = actionId
        if type(LivingWorldNPC.setNpcRestActivity) == "function" then
            LivingWorldNPC.setNpcRestActivity(npcId, actionId, true)
        elseif actionId == "smoke" then
            s.smokingActive = true
        else
            s.readingActive = true
        end
    else
        s.activeAction = actionId
        if type(LivingWorldNPC.setNpcActivityEnabled) == "function" then
            LivingWorldNPC.setNpcActivityEnabled(npcId, actionId, true)
        end
    end

    s.combatEnabled = preserveCombat
    LivingSurvivorData.syncToSave(s)
    return true
end

-- Slider horizontal simples (0.00 .. 1.00) compativel com qualquer versao do PZ B42
local StatusSlider = ISPanel:derive("LivingNpcStatusSlider")

function StatusSlider:new(x, y, width, height, value, barColor, onCommit, onChange)
    local o = ISPanel.new(self, x, y, width, height)
    o.value = math.max(0.0, math.min(1.0, tonumber(value) or 0.0))
    o.dragging = false
    o.barColor = barColor or { r = 0.32, g = 0.78, b = 0.96 }
    o.onCommit = onCommit
    o.onChange = onChange
    o.background = false
    return o
end

function StatusSlider:setValue(v)
    self.value = math.max(0.0, math.min(1.0, tonumber(v) or 0.0))
end

function StatusSlider:updateFromMouse(x)
    local frac = math.max(0.0, math.min(1.0, (tonumber(x) or 0) / math.max(1, self.width)))
    local nextVal = math.floor(frac * 100 + 0.5) / 100
    local changed = math.abs((self.value or 0) - nextVal) >= 0.005
    self.value = nextVal
    return changed
end

function StatusSlider:onMouseDown(x, y)
    self.dragging = true
    self:updateFromMouse(x)
    if type(self.onChange) == "function" then
        self.onChange(self.value)
    end
    return true
end

function StatusSlider:onMouseMove(dx, dy)
    if self.dragging then
        local mx = self:getMouseX()
        if self:updateFromMouse(mx) and type(self.onChange) == "function" then
            self.onChange(self.value)
        end
    end
end

function StatusSlider:onMouseMoveOutside(dx, dy)
    if self.dragging then
        local mx = self:getMouseX()
        if self:updateFromMouse(mx) and type(self.onChange) == "function" then
            self.onChange(self.value)
        end
    end
end

function StatusSlider:onMouseUp(x, y)
    if self.dragging then
        self.dragging = false
        self:updateFromMouse(x)
        if type(self.onCommit) == "function" then
            self.onCommit(self.value)
        end
    end
    return true
end

function StatusSlider:onMouseUpOutside(x, y)
    if self.dragging then
        self.dragging = false
        if type(self.onCommit) == "function" then
            self.onCommit(self.value)
        end
    end
end

function StatusSlider:prerender()
    local trackY = math.floor(self.height / 2) - 2
    self:drawRect(0, trackY, self.width, 4, 0.90, 0.16, 0.16, 0.20)
    local fillW = math.floor(self.width * self.value)
    if fillW > 0 then
        self:drawRect(0, trackY, fillW, 4, 0.95, self.barColor.r, self.barColor.g, self.barColor.b)
    end
    local knobX = math.max(0, math.min(self.width - 8, fillW - 4))
    self:drawRect(knobX, math.floor(self.height / 2) - 6, 8, 12, 0.98, 0.92, 0.94, 0.98)
end

local function getPanicTierColor(panicVal)
    local p = tonumber(panicVal) or 0
    if p >= 80.0 then return 0.96, 0.24, 0.24 end
    if p >= 65.0 then return 0.98, 0.44, 0.22 end
    if p >= 30.0 then return 0.98, 0.68, 0.25 end
    if p >= 6.0 then return 0.94, 0.88, 0.40 end
    return 0.56, 0.78, 0.90
end

local PanicBar = ISUIElement:derive("LivingPanicBar")

function PanicBar:new(x, y, w, h)
    local o = ISUIElement.new(self, x, y, w, h)
    o.value = 0.0
    o.panicPct = 0
    return o
end

function PanicBar:setPanic(pct)
    local clamped = math.max(0, math.min(100, tonumber(pct) or 0))
    self.panicPct = clamped
    self.value = clamped / 100.0
end

function PanicBar:prerender()
    self:drawRect(0, 0, self.width, self.height, 0.92, 0.10, 0.11, 0.14)
    local fillW = math.floor((self.width - 2) * (self.value or 0))
    if fillW > 0 then
        local r, g, b = getPanicTierColor(self.panicPct or 0)
        self:drawRect(1, 1, fillW, math.max(1, self.height - 2), 0.95, r, g, b)
    end
    self:drawRectBorder(0, 0, self.width, self.height, 0.85, 0.36, 0.40, 0.48)
end

local NeedBar = ISUIElement:derive("LivingNpcNeedBar")

function NeedBar:new(x, y, w, h)
    local o = ISUIElement.new(self, x, y, w, h)
    o.value = 0
    return o
end

function NeedBar:setValue(value)
    self.value = math.max(0, math.min(1, tonumber(value) or 0))
end

function NeedBar:prerender()
    local value = self.value or 0
    local r, g, b = 0.26, 0.76, 0.94
    if value >= 0.75 then
        r, g, b = 0.94, 0.28, 0.24
    elseif value >= 0.45 then
        r, g, b = 0.96, 0.69, 0.22
    end
    self:drawRect(0, 0, self.width, self.height, 0.92, 0.10, 0.11, 0.14)
    local fillW = math.floor((self.width - 2) * value)
    if fillW > 0 then self:drawRect(1, 1, fillW, math.max(1, self.height - 2), 0.95, r, g, b) end
    self:drawRectBorder(0, 0, self.width, self.height, 0.85, 0.36, 0.40, 0.48)
end

local NpcRelationshipBars = ISPanel:derive("LivingNpcRelationshipBars")

function NpcRelationshipBars:new(x, y, width, height, npcId)
    local o = ISPanel.new(self, x, y, width, height)
    o.npcId = npcId
    o.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.45 }
    o.borderColor = { r = 0.30, g = 0.38, b = 0.48, a = 0.70 }
    return o
end

function NpcRelationshipBars:prerender()
    self:drawRect(0, 0, self.width, self.height, 0.72, 0.04, 0.05, 0.07)
    self:drawRectBorder(0, 0, self.width, self.height, 0.72, 0.30, 0.38, 0.48)
    local survivor = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    local relationships = survivor and type(survivor.npcRelationships) == "table" and survivor.npcRelationships or {}
    if #relationships == 0 then
        self:drawText(TEXT_NO_NPC_RELATIONSHIPS, 8, 10, 0.67, 0.73, 0.82, 1.0, UIFont.Small)
        return
    end

    local labelWidth = 64
    local valueWidth = 35
    local barX = labelWidth + 8
    local barWidth = math.max(24, self.width - barX - valueWidth - 12)
    local displayed = math.min(4, #relationships)
    for index = 1, displayed do
        local rel = relationships[index]
        if type(rel) == "table" then
            local baseY = 6 + (index - 1) * 60
            local name = tostring(rel.fullname or rel.name or "Sobrevivente")
            self:drawText(trimTextToWidth(name, UIFont.Small, self.width - 14), 8, baseY, 0.90, 0.94, 0.99, 1.0, UIFont.Small)
            local statusRows = {
                { label = LABEL_NPC_RELATIONSHIP_TRUST, value = tonumber(rel.trust) or 0, color = { 0.25, 0.66, 0.95 } },
                { label = "Amizade", value = tonumber(rel.friendship) or 0, color = { 0.25, 0.78, 0.45 } },
                { label = "Romance", value = tonumber(rel.romance) or 0, color = { 0.94, 0.36, 0.62 } }
            }
            local minor = (tonumber(survivor.age) or 30) < 18 or (tonumber(rel.age) or 30) < 18
            for rowIndex, row in ipairs(statusRows) do
                local y = baseY + 16 + (rowIndex - 1) * 13
                local value = math.max(0, math.min(1, row.value))
                self:drawText(row.label, 8, y - 2, 0.72, 0.77, 0.84, 1.0, UIFont.Small)
                self:drawRect(barX, y + 3, barWidth, 5, 0.90, 0.12, 0.14, 0.18)
                if not (rowIndex == 3 and minor) then
                    self:drawRect(barX, y + 3, math.floor(barWidth * value), 5, 0.96, row.color[1], row.color[2], row.color[3])
                end
                local valueText = (rowIndex == 3 and minor) and "bloq." or (tostring(math.floor(value * 100 + 0.5)) .. "%")
                self:drawText(valueText, barX + barWidth + 5, y - 2, 0.76, 0.82, 0.90, 1.0, UIFont.Small)
            end
        end
    end
    if #relationships > displayed then
        self:drawText("+ " .. tostring(#relationships - displayed) .. TEXT_NPC_RELATIONSHIPS_BRIDGE_SUFFIX, 8, self.height - 16, 0.65, 0.72, 0.82, 1.0, UIFont.Small)
    end
end

local function formatScoreWithLabel(score, label)
    local sTxt = string.format("%.2f", tonumber(score) or 0)
    if label and label ~= "" then
        return sTxt .. "  (" .. tostring(label) .. ")"
    end
    return sTxt
end

function DetailsWindow:refreshFocusLabel()
    if not self.focusLbl then return end
    local info = (type(LivingWorldNPC.getNpcCurrentFocusInfo) == "function")
        and LivingWorldNPC.getNpcCurrentFocusInfo(self.npcId)
        or { kind = "none", fullText = "Nenhuma", active = false }
    self.focusLbl:setName("Foco/Acao atual: " .. tostring((info and info.fullText) or "Nenhuma"))
    if info and (info.kind == "fleeing" or info.kind == "hostile") then
        self.focusLbl:setColor(0.98, 0.46, 0.42, 1.0)
    elseif info and info.active then
        self.focusLbl:setColor(0.54, 0.88, 0.98, 1.0)
    else
        self.focusLbl:setColor(0.68, 0.74, 0.82, 1.0)
    end
end

function DetailsWindow:refreshPanicWidgets()
    local panicVal = (type(LivingWorldNPC.getNpcPanic) == "function")
        and LivingWorldNPC.getNpcPanic(self.npcId)
        or 0.0
    local pct = math.floor((tonumber(panicVal) or 0) + 0.5)
    local label = (type(LivingWorldNPC.getNpcPanicLabel) == "function")
        and LivingWorldNPC.getNpcPanicLabel(panicVal)
        or "Calmo"
    local r, g, b = getPanicTierColor(panicVal)
    if self.panicLbl then
        self.panicLbl:setName(string.format("Panico:     %d%%  (%s)", pct, tostring(label)))
        self.panicLbl:setColor(r, g, b, 1.0)
    end
    if self.panicBar then
        self.panicBar:setPanic(panicVal)
    end
end

local function formatSkillXpValue(val)
    local rounded = math.floor((tonumber(val) or 0) * 10 + 0.5) / 10
    if math.abs(rounded - math.floor(rounded)) < 0.01 then
        return tostring(math.floor(rounded))
    end
    return string.format("%.1f", rounded)
end

local function formatRadiusNumber(val)
    local num = tonumber(val) or 0
    local rounded = math.floor(num * 10 + 0.5) / 10
    if rounded == math.floor(rounded) then
        return tostring(math.floor(rounded))
    end
    return string.format("%.1f", rounded)
end

local function buildNpcInfoHeaderText(s, maxW)
    if not s then return "Sobrevivente" end
    local age = tonumber(s.age) or 30
    local nick = (type(s.nickname) == "string" and s.nickname ~= "") and (' "' .. s.nickname .. '"') or ""
    local rawTitle = tostring(s.fullname or "Sobrevivente") .. nick .. "  (" .. tostring(age) .. " anos - " .. tostring(s.profession or "Sobrevivente") .. ")"
    local tm = getTextManager and getTextManager() or nil
    if maxW and tm and type(tm.MeasureStringX) == "function" then
        local font = UIFont.Small
        while string.len(rawTitle) > 12 and tm:MeasureStringX(font, rawTitle) > maxW do
            rawTitle = string.sub(rawTitle, 1, string.len(rawTitle) - 4) .. "..."
        end
    end
    return rawTitle
end

function DetailsWindow:getActiveActionId()
    if type(LivingWorldNPC.getNpcAction) == "function" then
        local act = LivingWorldNPC.getNpcAction(self.npcId)
        if type(act) == "string" and act ~= "" then
            if not self.actionBoxes or self.actionBoxes[act] then
                return act
            end
            return "none"
        end
    end
    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if not s then return "none" end
    if s.forceHostile == true then return "hostile_player" end
    if s.smokingActive == true then return "smoke" end
    if s.readingActive == true then return "read_book" end
    for activityId in pairs(self.activityControls or {}) do
        local cfg = (type(LivingWorldNPC.getNpcActivityConfig) == "function")
            and LivingWorldNPC.getNpcActivityConfig(self.npcId, activityId)
            or nil
        if cfg and cfg.enabled == true then
            return activityId
        end
    end
    if s.resting == true then return "rest" end
    if s.aggressiveZombies == true then return "aggressive_zombies" end
    if s.order == "Seguindo" then
        if s.fearZombies == true and s.activeAction ~= "follow" then
            return "follow_fear"
        end
        return "follow"
    end
    if type(s.activeAction) == "string" and self.actionBoxes and self.actionBoxes[s.activeAction] then
        return s.activeAction
    end
    return "none"
end

function DetailsWindow:collectActivityParams(activityId)
    local controls = self.activityControls and self.activityControls[activityId] or nil
    if not controls then return nil end
    local params = {}
    for key, entry in pairs(controls.params or {}) do
        params[key] = entry and entry:getText() or nil
    end
    if controls.focusCombo and controls.focusCombo.options then
        local sel = controls.focusCombo.options[controls.focusCombo.selected]
        if sel and sel.data ~= nil then
            params.focusCategory = sel.data
        end
    end
    if controls.exerciseOptions then
        for _, option in ipairs(controls.exerciseOptions) do
            if option.box and option.box:isSelected(1) == true then
                params.exerciseType = option.type
                break
            end
        end
    end
    return params
end

function DetailsWindow:syncActivityParams(activityId)
    if type(LivingWorldNPC.setNpcActivityParams) ~= "function" then return end
    local params = self:collectActivityParams(activityId)
    if params then
        LivingWorldNPC.setNpcActivityParams(self.npcId, activityId, params)
    end
end

function DetailsWindow:isCombatToggleEnabled()
    if self.combatBox then
        return self.combatBox:isSelected(1) == true
    end
    if type(LivingWorldNPC.isNpcCombatEnabled) == "function" then
        return LivingWorldNPC.isNpcCombatEnabled(self.npcId) == true
    end
    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    return (s ~= nil and s.combatEnabled ~= false)
end

function DetailsWindow:canActivateAggressiveZombies()
    local combatOn = self:isCombatToggleEnabled()
    if combatOn and type(LivingWorldNPC.isNpcCombatEnabled) == "function" then
        combatOn = (LivingWorldNPC.isNpcCombatEnabled(self.npcId) == true)
    end
    if not combatOn then
        return false, "Ative 'Permitir combate com zumbis' antes de usar 'Agressivo (atacar zumbis ativamente)'."
    end

    local curAction = self:getActiveActionId()
    local hasFear = (curAction == "follow_fear")
    if not hasFear and type(LivingWorldNPC.isNpcFearZombies) == "function" then
        if type(LivingWorldNPC.getNpcAction) == "function" then
            hasFear = (LivingWorldNPC.isNpcFearZombies(self.npcId) == true)
        end
    end
    if hasFear then
        return false, "Desative 'Seguir player, com medo de zumbis' antes de usar 'Agressivo (atacar zumbis ativamente)'."
    end
    return true, nil
end

function DetailsWindow:applyNpcAction(actionId)
    if type(actionId) ~= "string" then return false end
    local survivor = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if (actionId == "eat" and survivor and survivor.allowNpcEating == false)
        or (actionId == "drink" and survivor and survivor.allowNpcDrinking == false) then
        notifyActionBlocked(self.npcId, "Esta a" .. C_c_cedil .. C_a_tilde .. "o de consumo est" .. C_a_acute .. " desativada para o NPC.")
        self:refreshStatusLabels()
        return false
    end
    if actionId == "aggressive_zombies" then
        local canRun, blockReason = self:canActivateAggressiveZombies()
        if not canRun then
            notifyActionBlocked(self.npcId, blockReason)
            self:refreshStatusLabels()
            return false
        end
    end

    if self.activityControls and self.activityControls[actionId] then
        self:syncActivityParams(actionId)
    end

    if type(LivingWorldNPC.setNpcAction) == "function" then
        local ok, err = LivingWorldNPC.setNpcAction(self.npcId, actionId)
        if ok == false then
            notifyActionBlocked(self.npcId, err or "Nao foi possivel ativar esta acao.")
            self:refreshStatusLabels()
            return false
        end
        self:refreshStatusLabels()
        return true
    end

    local combatOn = self:isCombatToggleEnabled()
    applyNpcActionFallback(self.npcId, actionId, combatOn)
    self:refreshStatusLabels()
    return true
end

function DetailsWindow:refreshStatusLabels(skipExtraPanels, forceEntries)
    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if not s then return end
    if type(LivingSurvivorData.refreshEnumLabels) == "function" then
        LivingSurvivorData.refreshEnumLabels(s, false)
    end

    if self.nameLbl then
        self.nameLbl:setName(buildNpcInfoHeaderText(s, self.width - 28))
    end
    local winNick = (type(s.nickname) == "string" and s.nickname ~= "") and (" [" .. s.nickname .. "]") or ""
    self.title = "Inspecionar NPC - " .. tostring(s.fullname or "Sobrevivente") .. winNick

    if self.trustLbl then
        self.trustLbl:setName("Confianca:  " .. formatScoreWithLabel(s.trustScore, s.trustLabel))
    end
    if self.friendLbl then
        self.friendLbl:setName("Amizade:    " .. formatScoreWithLabel(s.friendshipScore, s.friendshipLabel))
    end
    if self.romanceLbl then
        self.romanceLbl:setName("Romance:    " .. formatScoreWithLabel(s.romanceScore, s.romanceLabel))
    end
    self:refreshFocusLabel()
    self:refreshPanicWidgets()
    self:refreshNutritionWidgets()
    if skipExtraPanels then
        return
    end
    if self.trustSlider and not self.trustSlider.dragging then
        self.trustSlider:setValue(s.trustScore)
    end
    if self.friendSlider and not self.friendSlider.dragging then
        self.friendSlider:setValue(s.friendshipScore)
    end
    if self.romanceSlider and not self.romanceSlider.dragging then
        self.romanceSlider:setValue(s.romanceScore)
    end

    local combatEnabled = LivingWorldNPC.isNpcCombatEnabled(self.npcId) == true
    if self.realHungryBox then
        self.realHungryBox:setSelected(1, LivingWorldNPC.activateRealHungry == true)
    end
    if self.realThirstBox then
        self.realThirstBox:setSelected(1, LivingWorldNPC.activateRealThirst == true)
    end
    if self.eatToCureBox then
        self.eatToCureBox:setSelected(1, LivingWorldNPC.isNpcEatToCureEnabled(self.npcId))
    end
    if self.allowNpcEatingBox then
        self.allowNpcEatingBox:setSelected(1, s.allowNpcEating ~= false)
    end
    if self.allowNpcDrinkingBox then
        self.allowNpcDrinkingBox:setSelected(1, s.allowNpcDrinking ~= false)
    end
    if self.immortalBox then
        self.immortalBox:setSelected(1, LivingWorldNPC.isNpcImmortal(self.npcId))
    end
    if self.immuneBox and type(LivingWorldNPC.isNpcImmune) == "function" then
        self.immuneBox:setSelected(1, LivingWorldNPC.isNpcImmune(self.npcId))
    end
    if self.combatBox then
        self.combatBox:setSelected(1, combatEnabled)
    end
    if self.breakEquipmentBox and type(LivingWorldNPC.isNpcBreakEquipmentEnabled) == "function" then
        self.breakEquipmentBox:setSelected(1, LivingWorldNPC.isNpcBreakEquipmentEnabled(self.npcId))
    end

    local activeAction = self:getActiveActionId()
    if activeAction == "aggressive_zombies" and not combatEnabled then
        if type(LivingWorldNPC.setNpcAction) == "function" then
            LivingWorldNPC.setNpcAction(self.npcId, "none")
        else
            s.aggressiveZombies = false
            s.activeAction = "none"
            LivingSurvivorData.syncToSave(s)
        end
        activeAction = "none"
    end
    if not self.actionBoxes or not self.actionBoxes[activeAction] then
        activeAction = "none"
    end
    for actionId, box in pairs(self.actionBoxes or {}) do
        if box then
            box:setSelected(1, actionId == activeAction)
        end
    end

    for activityId, controls in pairs(self.activityControls or {}) do
        local config = LivingWorldNPC.getNpcActivityConfig(self.npcId, activityId)
        if config then
            if controls.exerciseOptions then
                local exerciseType = tostring(config.params and config.params.exerciseType or "squats")
                for _, option in ipairs(controls.exerciseOptions) do
                    if option.box then option.box:setSelected(1, exerciseType == option.type) end
                end
            end
            if controls.danceOptions then
                local danceType = tostring(config.params and config.params.danceType or "hiphop")
                for _, option in ipairs(controls.danceOptions) do
                    if option.box then option.box:setSelected(1, danceType == option.type) end
                end
            end
            if controls.focusCombo and controls.focusCombo.options then
                local focusCat = tostring(config.params and config.params.focusCategory or "None")
                for idxOpt, opt in ipairs(controls.focusCombo.options) do
                    if opt and opt.data == focusCat then
                        controls.focusCombo.selected = idxOpt
                        break
                    end
                end
            end
            for key, entry in pairs(controls.params or {}) do
                setEntryTextSafe(entry, config.params[key] or "", forceEntries)
            end
        end
    end
    setEntryTextSafe(self.chaseRadiusEntry, LivingWorldNPC.getNpcChaseSafeRadius(self.npcId), forceEntries)
    setEntryTextSafe(self.idleRadiusEntry, LivingWorldNPC.getNpcIdleSafeRadius(self.npcId), forceEntries)
    setEntryTextSafe(self.wanderRadiusEntry, LivingWorldNPC.getNpcWanderRadius(self.npcId), forceEntries)
    setEntryTextSafe(self.restRadiusEntry, LivingWorldNPC.getNpcRestRadius(self.npcId), forceEntries)
    setEntryTextSafe(self.zombieSwitchEntry, string.format("%.2f", LivingWorldNPC.getZombieChangeTargetChance(self.npcId)), forceEntries)
    setEntryTextSafe(self.engageRadiusEntry, formatRadiusNumber(LivingWorldNPC.getEngageZombiesRadiusWhenOutnumbered(self.npcId)), forceEntries)
    if self.mapResEntry and type(LivingWorldNPC.getNpcMapResolution) == "function" then
        setEntryTextSafe(self.mapResEntry, LivingWorldNPC.getNpcMapResolution(self.npcId), forceEntries)
    end
    if self.mapRadiusEntry and type(LivingWorldNPC.getNpcMapRadius) == "function" then
        setEntryTextSafe(self.mapRadiusEntry, LivingWorldNPC.getNpcMapRadius(self.npcId), forceEntries)
    end

    self:refreshHealthTab()
end

function DetailsWindow:refreshNutritionWidgets()
    local nutrition = type(LivingWorldNPC.getNpcNutrition) == "function"
        and LivingWorldNPC.getNpcNutrition(self.npcId) or nil
    if not nutrition then return end

    local thirst = 0
    local char = type(LivingWorldNPC.findExistingCompanion) == "function"
        and LivingWorldNPC.findExistingCompanion(self.npcId) or nil
    pcall(function()
        local stats = char and type(char.getStats) == "function" and char:getStats() or nil
        if stats and CharacterStat and CharacterStat.THIRST ~= nil and type(stats.get) == "function" then
            thirst = math.max(0, math.min(1, tonumber(stats:get(CharacterStat.THIRST)) or 0))
        end
    end)
    if self.thirstValueLbl then
        local realSuffix = LivingWorldNPC.activateRealThirst == true and "" or " (visual)"
        self.thirstValueLbl:setName(string.format("Sede%s: %d%%", realSuffix, math.floor(thirst * 100 + 0.5)))
    end
    if self.thirstBar then self.thirstBar:setValue(thirst) end

    local weight = tonumber(nutrition.weight) or 80
    local band = "saudavel"
    if weight >= 100 then
        band = "obeso"
    elseif weight > 85 then
        band = "acima do peso"
    elseif weight < 65 then
        band = "muito abaixo do peso"
    elseif weight < 75 then
        band = "abaixo do peso"
    end
    if self.weightValueLbl then
        self.weightValueLbl:setName(string.format("Peso: %.1f kg (%s)", weight, band))
    end

    if self.calorieValueLbl then
        local mode = LivingWorldNPC.activateRealHungry == true and "" or " (real desligado)"
        self.calorieValueLbl:setName(string.format("Saldo calorico: %.0f kcal%s", tonumber(nutrition.calories) or 0, mode))
    end
    if self.macroValueLbl then
        self.macroValueLbl:setName(string.format(
            "Carboidratos %.0f g | Proteinas %.0f g | Lipidios %.0f g",
            tonumber(nutrition.carbohydrates) or 0,
            tonumber(nutrition.proteins) or 0,
            tonumber(nutrition.lipids) or 0
        ))
    end
    if self.weightTrendLbl then
        self.weightTrendLbl:setName("Tendencia de peso: " .. tostring(nutrition.trend or "Estavel"))
    end
end

function DetailsWindow:refreshHealthTab()
    local h = LivingWorldNPC.getNpcHealth(self.npcId)
    if not h then return end

    if self.healthSummaryLbl then
        local statusTxt = "OK"
        if h.knoxInfected then
            statusTxt = "INFECTADO (Knox " .. tostring(math.floor(h.infectionProgress)) .. "%)"
        elseif h.hp <= 30 then
            statusTxt = "Dano grave"
        elseif h.hp <= 60 then
            statusTxt = "Dano moderado"
        elseif h.hp < 100 then
            statusTxt = "Dano minimo"
        end
        self.healthSummaryLbl:setName(statusTxt)
        if h.knoxInfected then
            self.healthSummaryLbl:setColor(0.95, 0.35, 0.95, 1.0)
        elseif h.hp <= 30 then
            self.healthSummaryLbl:setColor(1.0, 0.32, 0.32, 1.0)
        elseif h.hp <= 60 then
            self.healthSummaryLbl:setColor(1.0, 0.78, 0.30, 1.0)
        elseif h.hp < 100 then
            self.healthSummaryLbl:setColor(0.98, 0.76, 0.76, 1.0)
        else
            self.healthSummaryLbl:setColor(0.95, 0.62, 0.68, 1.0)
        end
    end

    if self.woundListBox then
        self.woundListBox:clear()
        local byPart = {}
        local order = {}
        for _, w in ipairs(h.wounds or {}) do
            if type(w) == "table" and w.part then
                if not byPart[w.part] then
                    byPart[w.part] = {}
                    table.insert(order, w.part)
                end
                table.insert(byPart[w.part], w)
            end
        end
        for _, partName in ipairs(order) do
            self.woundListBox:addItem(partName, { part = partName, wounds = byPart[partName] })
        end
    end
end

function DetailsWindow:layoutBottomButtons(targetW, targetH)
    local pad = 16
    local w = tonumber(targetW) or self:getWidth() or 580
    local h = tonumber(targetH) or self:getHeight() or 612
    local btnY = h - 36
    local btnH = 24
    local gap = 12
    local btnW = math.floor((w - pad * 2 - gap * 3) / 4)

    local infoButtons = {
        self.resetBtn,
        self.killBtn,
        self.zombifyBtn,
        self.dialogueBtn,
    }
    for idx, btn in ipairs(infoButtons) do
        if btn then
            btn:setX(pad + (idx - 1) * (btnW + gap))
            btn:setY(btnY)
            btn:setWidth(btnW)
            btn:setHeight(btnH)
        end
    end

    if self.skillEditorBtn then
        self.skillEditorBtn:setX(w - pad - 160)
        self.skillEditorBtn:setY(btnY)
        self.skillEditorBtn:setWidth(160)
        self.skillEditorBtn:setHeight(btnH)
    end
    if self.healBtn then
        self.healBtn:setX(pad)
        self.healBtn:setY(btnY)
        self.healBtn:setWidth(120)
        self.healBtn:setHeight(btnH)
    end
    if self.inflictWoundBtn then
        self.inflictWoundBtn:setX(pad + 120 + gap)
        self.inflictWoundBtn:setY(btnY)
        self.inflictWoundBtn:setWidth(140)
        self.inflictWoundBtn:setHeight(btnH)
    end
end

function DetailsWindow:getConfiguredMapOptions()
    local defRes = (self.npcId and type(LivingWorldNPC.getNpcMapResolution) == "function")
        and LivingWorldNPC.getNpcMapResolution(self.npcId)
        or ((LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RESOLUTION) or 1024)
    local minRes = (LivingNpcMapPrint and LivingNpcMapPrint.MIN_RESOLUTION) or 256
    local maxRes = (LivingNpcMapPrint and LivingNpcMapPrint.MAX_RESOLUTION) or 1920
    local defRad = (self.npcId and type(LivingWorldNPC.getNpcMapRadius) == "function")
        and LivingWorldNPC.getNpcMapRadius(self.npcId)
        or ((LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RADIUS) or 14)
    local minRad = (LivingNpcMapPrint and LivingNpcMapPrint.MIN_RADIUS) or 4
    local maxRad = (LivingNpcMapPrint and LivingNpcMapPrint.MAX_RADIUS) or 40

    local resVal = self.mapResEntry and tonumber(self.mapResEntry:getText()) or defRes
    if not resVal then resVal = defRes end
    resVal = math.max(minRes, math.min(maxRes, math.floor(resVal + 0.5)))

    local radVal = self.mapRadiusEntry and tonumber(self.mapRadiusEntry:getText()) or defRad
    if not radVal then radVal = defRad end
    radVal = math.max(minRad, math.min(maxRad, math.floor(radVal + 0.5)))

    return resVal, radVal
end

function DetailsWindow:layoutMapControls(targetW, targetH, viewSide)
    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local contentTop = tbh + 2 + 24 + 8
    local innerW = targetW - pad * 2

    local modes = (LivingNpcMapPrint and LivingNpcMapPrint.MAP_MODES) or {}
    if self.mapModeButtons and #modes > 0 then
        local mGap = 6
        local mBtnW = math.floor((innerW - mGap * (#modes - 1)) / #modes)
        for idx, m in ipairs(modes) do
            local btn = self.mapModeButtons[m.id]
            if btn then
                btn:setX(pad + (idx - 1) * (mBtnW + mGap))
                btn:setY(contentTop)
                btn:setWidth((idx == #modes) and (innerW - (mBtnW + mGap) * (#modes - 1)) or mBtnW)
                btn:setHeight(22)
                if self.mapMode == m.id then
                    btn.backgroundColor = { r = 0.14, g = 0.38, b = 0.62, a = 0.98 }
                    btn.borderColor = { r = 0.48, g = 0.82, b = 1.0, a = 1.0 }
                else
                    btn.backgroundColor = { r = 0.08, g = 0.09, b = 0.12, a = 0.96 }
                    btn.borderColor = { r = 0.30, g = 0.34, b = 0.42, a = 0.95 }
                end
            end
        end
    end

    local cfgY = contentTop + 28
    local tm = getTextManager and getTextManager() or nil
    local function measLabelW(text)
        if tm and type(tm.MeasureStringX) == "function" then
            return tm:MeasureStringX(UIFont.Small, tostring(text or ""))
        end
        return string.len(tostring(text or "")) * 7
    end
    local curX = pad
    if self.mapResLbl then
        self.mapResLbl:setX(curX)
        self.mapResLbl:setY(cfgY + 3)
        curX = curX + measLabelW("Resolucao:") + 6
    end
    if self.mapResEntry then
        self.mapResEntry:setX(curX)
        self.mapResEntry:setY(cfgY)
        curX = curX + (self.mapResEntry:getWidth() or 54) + 14
    end
    if self.mapRadiusLbl then
        self.mapRadiusLbl:setX(curX)
        self.mapRadiusLbl:setY(cfgY + 3)
        curX = curX + measLabelW("Raio (blocos):") + 6
    end
    if self.mapRadiusEntry then
        self.mapRadiusEntry:setX(curX)
        self.mapRadiusEntry:setY(cfgY)
    end
    if self.mapCaptureBtn then
        self.mapCaptureBtn:setX(targetW - pad - 128 - 6 - 104)
        self.mapCaptureBtn:setY(cfgY)
        self.mapCaptureBtn:setWidth(104)
        self.mapCaptureBtn:setHeight(22)
    end
    if self.mapCopyBtn then
        self.mapCopyBtn:setX(targetW - pad - 128)
        self.mapCopyBtn:setY(cfgY)
        self.mapCopyBtn:setWidth(128)
        self.mapCopyBtn:setHeight(22)
    end
    local canvasY = cfgY + 28
    local columnGap = 12
    local side = math.min(360, math.floor((innerW - columnGap) * 0.48), tonumber(viewSide) or 460)
    local telemetryX = pad + side + columnGap
    local telemetryWidth = math.max(120, innerW - side - columnGap)
    local telemetryButtonY = canvasY
    if self.mapCopyStatus then
        self.mapCopyStatus:setX(telemetryX)
        self.mapCopyStatus:setY(telemetryButtonY + 28)
    end
    local telemetryPanelY = telemetryButtonY + 50
    local tmForTelemetry = getTextManager and getTextManager() or nil
    local telemetryLineHeight = (tmForTelemetry and tmForTelemetry.getFontHeight
        and tmForTelemetry:getFontHeight(UIFont.Small) or 16) + 3
    local availableTelemetryHeight = math.max(64, targetH - telemetryPanelY - 48)
    local telemetryPanelH = math.min(availableTelemetryHeight, telemetryLineHeight * 20 + 12)
    if self.mapCanvas then
        self.mapCanvas:setX(pad)
        self.mapCanvas:setY(canvasY)
        self.mapCanvas:setWidth(side)
        self.mapCanvas:setHeight(side)
        self.mapCanvas:clampPan()
    end
    if self.mapTelemetryBtn then
        self.mapTelemetryBtn:setX(telemetryX)
        self.mapTelemetryBtn:setY(telemetryButtonY)
        self.mapTelemetryBtn:setWidth(164)
        self.mapTelemetryBtn:setHeight(22)
    end
    if self.mapTelemetryPanel then
        self.mapTelemetryPanel:setX(telemetryX)
        self.mapTelemetryPanel:setY(telemetryPanelY)
        self.mapTelemetryPanel:setWidth(telemetryWidth)
        self.mapTelemetryPanel:setHeight(telemetryPanelH)
    end
end

function DetailsWindow:getInfoContentBottom()
    local bottom = tonumber(self.infoContentBottom) or 0
    for _, widget in ipairs(self.infoScrollControls or {}) do
        local baseY = tonumber(widget._livingInfoBaseY) or widget:getY()
        bottom = math.max(bottom, baseY + (widget:getHeight() or 0))
    end
    return bottom
end

function DetailsWindow:getInfoScrollGeometry()
    local list = self.infoScrollList
    if not list then return nil end

    local topY = tonumber(list:getY()) or 0
    local viewH = math.max(1, tonumber(list:getHeight()) or 0)
    local contentH = math.max(viewH, self:getInfoContentBottom() - topY)
    if contentH <= viewH then return nil end

    local trackW = 6
    local thumbH = math.min(viewH, math.max(34, math.floor(viewH * viewH / contentH)))
    local maxThumbY = math.max(0, viewH - thumbH)
    local maxScroll = math.max(1, contentH - viewH)
    local scrollOffset = math.max(0, math.min(maxScroll, -(tonumber(list:getYScroll()) or 0)))

    return {
        trackX = self:getWidth() - trackW - 4,
        topY = topY,
        trackW = trackW,
        viewH = viewH,
        thumbY = topY + math.floor(maxThumbY * scrollOffset / maxScroll),
        thumbH = thumbH,
    }
end

function DetailsWindow:layoutInfoControls()
    if not self.infoScrollControls or not self.infoScrollList then return end
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local contentTop = tbh + 2 + 24 + 10
    local scrollY = tonumber(self.infoScrollList:getYScroll()) or 0
    for _, widget in ipairs(self.infoScrollControls) do
        local baseY = tonumber(widget._livingInfoBaseY) or widget:getY()
        local y = baseY - contentTop + scrollY
        widget:setY(y)
        widget:setVisible(self.activeTab == "info")
    end
end

function DetailsWindow:applyWindowSizeForTab(tabName)
    local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
    local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
    local targetW, targetH, viewSide = math.min(820, math.max(580, sw - 20)), math.min(636, math.max(460, sh - 20)), 460

    self:setWidth(targetW)
    self:setHeight(targetH)
    if self:getX() + targetW > sw then
        self:setX(math.max(10, sw - targetW - 10))
    end
    if self:getY() + targetH > sh then
        self:setY(math.max(10, sh - targetH - 10))
    end

    local tabW = math.floor((targetW - 4) / 6)
    if self.tabInfoBtn then
        self.tabInfoBtn:setX(2)
        self.tabInfoBtn:setWidth(tabW)
    end
    if self.tabSkillsBtn then
        self.tabSkillsBtn:setX(2 + tabW)
        self.tabSkillsBtn:setWidth(tabW)
    end
    if self.tabHealthBtn then
        self.tabHealthBtn:setX(2 + tabW * 2)
        self.tabHealthBtn:setWidth(tabW)
    end
    if self.tabProtectionBtn then
        self.tabProtectionBtn:setX(2 + tabW * 3)
        self.tabProtectionBtn:setWidth(tabW)
    end
    if self.tabTempBtn then
        self.tabTempBtn:setX(2 + tabW * 4)
        self.tabTempBtn:setWidth(tabW)
    end
    if self.tabMapBtn then
        self.tabMapBtn:setX(2 + tabW * 5)
        self.tabMapBtn:setWidth(targetW - 4 - tabW * 5)
    end

    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local contentTop = tbh + 2 + 24 + 10
    if self.skList then
        self.skList:setY(contentTop)
        self.skList:setWidth(targetW - pad * 2)
        self.skList:setHeight(targetH - contentTop - 44)
        -- ISScrollBar caches its Lua-side geometry when instantiated. Keep it in sync
        -- after the skill list is resized or its stencil clips the rows at the old edge.
        local vscroll = self.skList.vscroll
        if vscroll then
            vscroll:setX(self.skList:getWidth() - vscroll:getWidth())
            vscroll:setY(0)
            vscroll:setHeight(self.skList:getHeight())
        end
    end
    if self.infoScrollList then
        self.infoScrollList:setY(contentTop)
        self.infoScrollList:setWidth(targetW)
        self.infoScrollList:setHeight(targetH - contentTop - 44)
        local vscroll = self.infoScrollList.vscroll
        if vscroll then
            vscroll:setX(self.infoScrollList:getWidth() - vscroll:getWidth())
            vscroll:setY(0)
            vscroll:setHeight(self.infoScrollList:getHeight())
        end
        self:layoutInfoControls()
    end
    if tabName == "map" then
        self:layoutMapControls(targetW, targetH, viewSide)
    end
    self:layoutBottomButtons(targetW, targetH)
    if tabName == "info" then self:layoutInfoControls() end
end

function DetailsWindow:rebuildSkillList()
    if not self.skList then return end
    self.skList:clear()
    self.collapsedGroups = self.collapsedGroups or {}
    for _, grp in ipairs(SKILL_GROUPS) do
        local isCollapsed = (self.collapsedGroups[grp.header] == true)
        self.skList:addItem(grp.header, { isHeader = true, label = grp.header, collapsed = isCollapsed })
        if not isCollapsed then
            for _, skName in ipairs(grp.skills) do
                self.skList:addItem(skName, { isHeader = false, skill = skName })
            end
        end
    end
end

function DetailsWindow:hideSkillTooltip()
    if self.skillTooltip then
        pcall(function()
            self.skillTooltip:setVisible(false)
            self.skillTooltip:removeFromUIManager()
        end)
        self.skillTooltip = nil
    end
    self._hoverSkillName = nil
end

function DetailsWindow:updateSkillTooltipAtMouse()
    local skList = self.skList
    if self.activeTab ~= "skills" or not skList or not skList:isReallyVisible() or not skList:isMouseOver() then
        self:hideSkillTooltip()
        return
    end
    if type(skList.isMouseOverScrollBar) == "function" and skList:isMouseOverScrollBar() then
        self:hideSkillTooltip()
        return
    end
    local mx = skList:getMouseX()
    local my = skList:getMouseY()
    local rowIdx = skList:rowAt(mx, my)
    local item = (rowIdx and rowIdx >= 1 and skList.items) and skList.items[rowIdx] or nil
    if not item or not item.item or item.item.isHeader or not item.item.skill then
        self:hideSkillTooltip()
        return
    end

    local skillName = item.item.skill
    local tipData = (type(LivingWorldNPC.getNpcSkillTooltip) == "function")
        and LivingWorldNPC.getNpcSkillTooltip(self.npcId, skillName)
        or nil
    if not tipData then
        self:hideSkillTooltip()
        return
    end

    if not self.skillTooltip then
        local tt = ISToolTip:new()
        tt:initialise()
        tt:addToUIManager()
        tt:setOwner(skList)
        tt.followMouse = true
        tt.maxLineWidth = 340
        tt.backgroundColor = { r = 0.05, g = 0.06, b = 0.08, a = 0.94 }
        tt.borderColor = { r = 0.45, g = 0.52, b = 0.65, a = 0.95 }
        self.skillTooltip = tt
    end

    local tt = self.skillTooltip
    if self._hoverSkillName ~= skillName or tt.description ~= tipData.description then
        self._hoverSkillName = skillName
        tt:setName(tipData.title)
        tt:setDescription(tipData.description)
        tt:doLayout()
    end

    local core = type(getCore) == "function" and getCore() or nil
    local sw = (core and core:getScreenWidth()) or 1280
    local sh = (core and core:getScreenHeight()) or 720
    local rawX = (type(getMouseX) == "function" and getMouseX() or 0) + 18
    local rawY = (type(getMouseY) == "function" and getMouseY() or 0) + 14
    local tw = tonumber(tt:getWidth()) or 260
    local th = tonumber(tt:getHeight()) or 120
    tt:setDesiredPosition(
        math.max(8, math.min(sw - tw - 8, rawX)),
        math.max(8, math.min(sh - th - 8, rawY))
    )
    tt:setVisible(true)
    tt:bringToTop()
end

function DetailsWindow:switchTab(tabName)
    self.activeTab = tabName
    if self.infoScrollList then self.infoScrollList:setVisible(tabName == "info") end
    if tabName ~= "skills" then
        self:hideSkillTooltip()
    end
    self:applyWindowSizeForTab(tabName)

    local map = {
        info = self.infoControls,
        skills = self.skillControls,
        health = self.healthControls,
        protection = self.protectionControls,
        temp = self.tempControls,
        map = self.mapControls
    }
    for name, list in pairs(map) do
        local vis = (name == tabName)
        for _, child in ipairs(list or {}) do
            child:setVisible(vis)
        end
    end

    local tabBtns = {
        info = self.tabInfoBtn,
        skills = self.tabSkillsBtn,
        health = self.tabHealthBtn,
        protection = self.tabProtectionBtn,
        temp = self.tabTempBtn,
        map = self.tabMapBtn
    }
    for name, btn in pairs(tabBtns) do
        if btn then
            if name == tabName then
                btn.backgroundColor = { r = 0.24, g = 0.24, b = 0.26, a = 1 }
                btn.borderColor = { r = 0.72, g = 0.72, b = 0.76, a = 1 }
            else
                btn.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.96 }
                btn.borderColor = { r = 0.26, g = 0.26, b = 0.30, a = 0.9 }
            end
        end
    end

    if tabName == "info" then self:layoutInfoControls() end

    if tabName == "health" then
        self:refreshHealthTab()
    elseif tabName == "skills" then
        self:rebuildSkillList()
    elseif tabName == "protection" then
        self:refreshProtectionTab()
    elseif tabName == "temp" then
        self:refreshTempTab()
    elseif tabName == "map" then
        self:refreshMapTab(false)
    end
end

function DetailsWindow:copyMapTexture()
    local message = "Textura indisponivel. Tire um novo print."
    local scene = self.mapCapture and self.mapCapture.scene
    if scene and scene.viewpointPending then
        message = "Aguarde a textura ficar pronta."
    elseif scene and scene.viewpointTex then
        local vp = _G and _G["LivingViewpointTopDown"] or nil
        if vp and type(vp.copyMapTextureToClipboard) == "function" then
            local ok, err = pcall(vp.copyMapTextureToClipboard, scene.viewpointTex)
            if ok and (err == nil or tostring(err) == "") then
                message = "Textura copiada."
            else
                message = "Falha ao copiar."
                print("[LivingSurvivorsAI] Falha ao copiar textura: " .. tostring(err))
            end
        else
            message = "Reinicie o jogo."
        end
    end
    if self.mapCopyStatus then self.mapCopyStatus:setNameWithoutMoving(message) end
end

function DetailsWindow:setMapMode(modeId)
    self.mapMode = modeId or "combined"
    if self.mapCanvas then
        self.mapCanvas.mapMode = self.mapMode
    end
    if self.activeTab == "map" then
        self:applyWindowSizeForTab("map")
    end
    self:refreshMapTab(false)
end

function DetailsWindow:refreshMapTab(captureNew)
    local resPx, radius = self:getConfiguredMapOptions()
    if self.npcId then
        if type(LivingWorldNPC.setNpcMapResolution) == "function" then
            resPx = LivingWorldNPC.setNpcMapResolution(self.npcId, resPx)
        end
        if type(LivingWorldNPC.setNpcMapRadius) == "function" then
            radius = LivingWorldNPC.setNpcMapRadius(self.npcId, radius)
        end
    end
    if self.mapResEntry then self.mapResEntry:setText(tostring(resPx)) end
    if self.mapRadiusEntry then self.mapRadiusEntry:setText(tostring(radius)) end

    if self.activeTab == "map" then
        self:applyWindowSizeForTab("map")
    end

    local cap = self.mapCapture
    if captureNew then
        if self.mapCopyStatus then self.mapCopyStatus:setNameWithoutMoving("") end
        cap = LivingWorldNPC.printNpcTopDownMap(self.npcId, {
            showPreview = false,
            resolution = resPx,
            radius = radius,
        })
        self.mapCapture = cap
        if self.mapCanvas then
            self.mapCanvas.scene = cap and cap.scene or nil
            self.mapCanvas.mapMode = self.mapMode or "combined"
            self.mapCanvas.zoomFactor = nil
            self.mapCanvas:resetPan()
        end
    elseif not cap and LivingNpcMapPrint and type(LivingNpcMapPrint.getLastCapture) == "function" then
        cap = LivingNpcMapPrint.getLastCapture(self.npcId)
        self.mapCapture = cap
        if self.mapCanvas then
            self.mapCanvas.scene = cap and cap.scene or nil
            self.mapCanvas.mapMode = self.mapMode or "combined"
            self.mapCanvas.zoomFactor = nil
            self.mapCanvas:resetPan()
        end
    elseif self.mapCanvas then
        self.mapCanvas.scene = cap and cap.scene or nil
        self.mapCanvas.mapMode = self.mapMode or "combined"
    end

end

local function formatTelemetryValue(value, fallback)
    if value == nil or value == "" then return fallback or "-" end
    return tostring(value)
end

function DetailsWindow:formatWorldTelemetry(telemetry)
    local lines = {}
    local location = type(telemetry.location) == "table" and telemetry.location or {}
    local center = type(telemetry.center) == "table" and telemetry.center or {}
    local zombies = type(telemetry.zombies) == "table" and telemetry.zombies or {}
    local function add(label, value)
        table.insert(lines, tostring(label) .. " " .. tostring(value or "-"))
    end

    table.insert(lines, "TELEMETRIA DO MUNDO")
    add("NPC:", (LivingSurvivorData.getOrCreateSurvivor(self.npcId) or {}).fullname or self.npcId)
    add("Local:", formatTelemetryValue(location.name or location.areaName or location.areaId, "Desconhecido"))
    add("Coordenadas:", string.format("%s, %s, %s", formatTelemetryValue(center.x), formatTelemetryValue(center.y), formatTelemetryValue(center.z)))
    add("Zumbis:", zombies.summary or tostring(tonumber(zombies.nearby) or 0) .. " nas proximidades")

    local npcs = type(telemetry.nearbyNpcs) == "table" and telemetry.nearbyNpcs or {}
    add("NPCs proximos:", #npcs)
    for i = 1, math.min(#npcs, 5) do
        local npc = npcs[i]
        if type(npc) == "table" then
            table.insert(lines, "  - " .. tostring(npc.fullname or npc.id or "Sobrevivente") .. (npc.distance and (" (" .. tostring(npc.distance) .. " m)") or ""))
        end
    end

    local objects = type(telemetry.objects) == "table" and telemetry.objects or {}
    add("Objetos proximos:", #objects)
    for i = 1, math.min(#objects, 6) do
        local object = objects[i]
        if type(object) == "string" then
            table.insert(lines, "  - " .. object)
        elseif type(object) == "table" then
            table.insert(lines, "  - " .. tostring(object.name or object.type or object.category or "Objeto"))
        end
    end

    local vehicles = type(telemetry.vehicles) == "table" and telemetry.vehicles or {}
    add("Veiculos proximos:", #vehicles)
    for i = 1, math.min(#vehicles, 4) do
        local vehicle = vehicles[i]
        if type(vehicle) == "table" then
            table.insert(lines, "  - " .. tostring(vehicle.name or vehicle.scriptName or "Veiculo") .. (vehicle.distance and (" (" .. tostring(vehicle.distance) .. " m)") or ""))
        end
    end

    local familiarity = type(telemetry.familiarity) == "table" and telemetry.familiarity or {}
    add("Areas conhecidas:", #familiarity)
    for i = 1, math.min(#familiarity, 5) do
        local area = familiarity[i]
        if type(area) == "table" then
            table.insert(lines, "  - " .. tostring(area.name or area.areaId or "Area"))
        end
    end
    return table.concat(lines, "\n")
end

function DetailsWindow:onGenerateWorldTelemetry()
    if not self.mapTelemetryPanel then return end
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if not LivingWorldTelemetry or type(LivingWorldTelemetry.collect) ~= "function" then
        self.mapTelemetryPanel:setText("Modulo de telemetria indisponivel.")
        return
    end
    local survivor = LivingSurvivorData.getOrCreateSurvivor(self.npcId) or {}
    local preferredNpc = {
        id = tostring(self.npcId),
        fullname = tostring(survivor.fullname or "Sobrevivente"),
        char = type(LivingWorldNPC.findExistingCompanion) == "function"
            and LivingWorldNPC.findExistingCompanion(self.npcId) or nil
    }
    local ok, telemetry = pcall(LivingWorldTelemetry.collect, player, preferredNpc)
    if not ok or type(telemetry) ~= "table" then
        self.mapTelemetryPanel:setText("Nao foi possivel gerar a telemetria neste momento.")
        return
    end
    self.mapTelemetryPanel:setText(self:formatWorldTelemetry(telemetry))
end

function DetailsWindow:refreshTempTab()
    local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
    local info = LivingWorldNPC.getNpcTemperatureInfo(self.npcId, ch)
    if self.tempBodyLbl then
        self.tempBodyLbl:setName(string.format("Temp. Corporal: %.1f C", info.bodyTemp))
        self.tempBodyLbl:setColor(info.tint[1], info.tint[2], info.tint[3], 1.0)
    end
    if self.tempAmbLbl then
        self.tempAmbLbl:setName(string.format("Temp. Ambiente: %.1f C", info.ambient))
    end
    if self.tempInsLbl then
        self.tempInsLbl:setName(string.format("Isolamento (roupas): +%.1f C", info.insulation))
    end
    if self.tempStatusLbl then
        self.tempStatusLbl:setName("Estado: " .. tostring(info.status))
        self.tempStatusLbl:setColor(info.tint[1], info.tint[2], info.tint[3], 1.0)
    end
    if self.tempPenaltyLbl then
        self.tempPenaltyLbl:setName("Penalidade: " .. tostring(info.penalty))
    end
end

local PART_TO_TEXTURE = {
    ["Cabeca"] = "head",
    ["Pescoco"] = "neck",
    ["Torso"] = "upper_body",
    ["Braco Esq."] = "upper_arms_left",
    ["Antebraco Esq."] = "lower_arms_left",
    ["Mao Esq."] = "hand_left",
    ["Braco Dir."] = "upper_arms_right",
    ["Antebraco Dir."] = "lower_arms_right",
    ["Mao Dir."] = "hand_right",
    ["Virilha"] = "groin",
    ["Coxa Esq."] = "upper_legs_left",
    ["Canela Esq."] = "lower_legs_left",
    ["Pe Esq."] = "feet_left",
    ["Coxa Dir."] = "upper_legs_right",
    ["Canela Dir."] = "lower_legs_right",
    ["Pe Dir."] = "feet_right"
}

local BODY_SILHOUETTE_X = 8
local BODY_SILHOUETTE_Y_OFFSET = 30
local BODY_SILHOUETTE_WIDTH = 128
local BODY_SILHOUETTE_HEIGHT = 286

local PROTECTION_PARTS = {
    "Mao Esquerda",
    "Mao Direita",
    "Antebraco Esquerdo",
    "Antebraco Direito",
    "Braco Esquerdo",
    "Braco Direito",
    "Torax",
    "Abdomen",
    "Cabe" .. C_c_cedil .. "a",
    "Pesco" .. C_c_cedil .. "o",
    "Virilha",
    "Coxa Esquerda",
    "Coxa Direita",
    "Canela Esquerda",
    "Canela Direita",
    "Pe Esquerdo",
    "Pe Direito"
}

-- Mantem a mesma ordem de BodyPartType usada pelo ISBodyPartPanel do jogo.
local PROTECTION_BODY_TEXTURES = {
    "left-hand",
    "right-hand",
    "lower-left-arm",
    "lower-right-arm",
    "upper-left-arm",
    "upper-right-arm",
    "chest",
    "abdomen",
    "head",
    "neck",
    "groin",
    "left-thigh",
    "right-thigh",
    "left-calf",
    "right-calf",
    "left-foot",
    "right-foot"
}

local function getProtectionBodyTint(value)
    local ratio = math.max(0, math.min(100, tonumber(value) or 0)) / 100
    local badR, badG, badB = 0.95, 0.18, 0.18
    local goodR, goodG, goodB = 0.25, 0.90, 0.25

    if type(getCore) == "function" then
        pcall(function()
            local core = getCore()
            local bad = core and core:getBadHighlitedColor() or nil
            local good = core and core:getGoodHighlitedColor() or nil
            if bad then
                badR, badG, badB = bad:getR(), bad:getG(), bad:getB()
            end
            if good then
                goodR, goodG, goodB = good:getR(), good:getG(), good:getB()
            end
        end)
    end

    return badR + (goodR - badR) * ratio,
        badG + (goodG - badG) * ratio,
        badB + (goodB - badB) * ratio
end

local function getWoundTint(w)
    if w and w.causedInfection then
        return 1.0, 0.22, 0.22
    elseif w and (w.kind == "Mordida" or w.kind == "Ferimento de bala") then
        return 0.98, 0.26, 0.24
    elseif w and (w.kind == "Fratura" or w.kind == "Corte profundo" or w.kind == "Laceracao" or w.kind == "Perfuracao") then
        return 1.0, 0.56, 0.20
    elseif w and w.kind == "Hematoma" then
        return 0.72, 0.45, 0.95
    end
    return 0.98, 0.80, 0.28
end

function DetailsWindow:refreshProtectionTab()
    if not self.protectionRows then return end
    local char = LivingWorldNPC.findExistingCompanion(self.npcId)

    for _, row in ipairs(self.protectionRows) do
        local bite, scratch = 0, 0
        if char and type(char.getBodyPartClothingDefense) == "function" then
            pcall(function()
                bite = tonumber(char:getBodyPartClothingDefense(row.index, true, false)) or 0
                scratch = tonumber(char:getBodyPartClothingDefense(row.index, false, false)) or 0
            end)
        end
        bite = math.max(0, math.min(100, math.floor(bite + 0.5)))
        scratch = math.max(0, math.min(100, math.floor(scratch + 0.5)))
        row.biteValue = bite
        row.scratchValue = scratch
        row.bite:setName(tostring(bite) .. "%")
        row.scratch:setName(tostring(scratch) .. "%")

        local biteRatio = bite / 100
        local scratchRatio = scratch / 100
        row.bite:setColor(1.0 - biteRatio, biteRatio, 0.0, 1.0)
        row.scratch:setColor(1.0 - scratchRatio, scratchRatio, 0.0, 1.0)
    end
end

function DetailsWindow:prerender()
    ISCollapsableWindow.prerender(self)

    -- Silhueta do corpo do PZ com partes machucadas coloridas + barra de vida vertical APENAS na aba Saude
    if self.activeTab == "health" then
        local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        local sex = (s and s.isFemale) and "female" or "male"
        local bodyY = self:titleBarHeight() + BODY_SILHOUETTE_Y_OFFSET
        local h = LivingWorldNPC.getNpcHealth(self.npcId) or { hp = 100, knoxInfected = false, wounds = {} }

        if type(getTexture) == "function" then
            local bodyTex = getTexture("media/ui/defense/" .. sex .. "_base.png")
            if bodyTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(
                    bodyTex,
                    BODY_SILHOUETTE_X,
                    bodyY,
                    BODY_SILHOUETTE_WIDTH,
                    BODY_SILHOUETTE_HEIGHT,
                    0.95,
                    1.0,
                    1.0,
                    1.0
                )
            end
            -- Sobrepoe as texturas das partes do corpo feridas com cor conforme gravidade
            local drawnPart = {}
            for _, w in ipairs(h.wounds or {}) do
                if type(w) == "table" and w.part and not drawnPart[w.part] then
                    drawnPart[w.part] = true
                    local suffix = PART_TO_TEXTURE[w.part]
                    if suffix then
                        local partTex = getTexture("media/ui/defense/" .. sex .. "_" .. suffix .. ".png")
                        if partTex and type(self.drawTextureScaledAspect) == "function" then
                            local tr, tg, tb = getWoundTint(w)
                            self:drawTextureScaledAspect(
                                partTex,
                                BODY_SILHOUETTE_X,
                                bodyY,
                                BODY_SILHOUETTE_WIDTH,
                                BODY_SILHOUETTE_HEIGHT,
                                0.88,
                                tr,
                                tg,
                                tb
                            )
                        end
                    end
                end
            end
            local outlineTex = getTexture("media/ui/BodyParts/bps_" .. sex .. "_outlines")
            if outlineTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(
                    outlineTex,
                    BODY_SILHOUETTE_X,
                    bodyY,
                    BODY_SILHOUETTE_WIDTH,
                    BODY_SILHOUETTE_HEIGHT,
                    1.0,
                    1.0,
                    1.0,
                    1.0
                )
            end
        end

        local hp = math.max(0, math.min(100, tonumber(h.hp) or 100))
        local vx, vy, vw, vh = BODY_SILHOUETTE_X + BODY_SILHOUETTE_WIDTH + 12, bodyY + 6, 18, 250
        self:drawRect(vx, vy, vw, vh, 0.95, 0.08, 0.08, 0.10)
        local fillH = math.floor((vh - 2) * (hp / 100.0))
        local r, g, b = 0.92, 0.92, 0.92
        if h.knoxInfected then
            r, g, b = 0.78, 0.28, 0.85
        elseif hp <= 30 then
            r, g, b = 0.92, 0.25, 0.25
        elseif hp <= 60 then
            r, g, b = 0.95, 0.74, 0.24
        end
        if fillH > 0 then
            self:drawRect(vx + 1, vy + vh - 1 - fillH, vw - 2, fillH, 0.95, r, g, b)
        end
        self:drawRectBorder(vx, vy, vw, vh, 0.90, 0.55, 0.55, 0.58)
        local hpTxt = tostring(math.floor(hp + 0.5)) .. "%"
        self:drawTextCentre(hpTxt, vx + math.floor(vw / 2), vy + vh + 6, 0.94, 0.94, 0.96, 1.0, UIFont.Small)
    end

    -- Silhueta termica usa as mesmas dimensoes e coordenadas da aba Saude
    if self.activeTab == "temp" then
        local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        local sex = (s and s.isFemale) and "female" or "male"
        local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
        local info = LivingWorldNPC.getNpcTemperatureInfo(self.npcId, ch)
        local bodyY = self:titleBarHeight() + BODY_SILHOUETTE_Y_OFFSET
        if type(getTexture) == "function" then
            local bodyTex = getTexture("media/ui/defense/" .. sex .. "_base.png")
            if bodyTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(
                    bodyTex,
                    BODY_SILHOUETTE_X,
                    bodyY,
                    BODY_SILHOUETTE_WIDTH,
                    BODY_SILHOUETTE_HEIGHT,
                    0.92,
                    info.tint[1],
                    info.tint[2],
                    info.tint[3]
                )
            end
            local outlineTex = getTexture("media/ui/BodyParts/bps_" .. sex .. "_outlines")
            if outlineTex and type(self.drawTextureScaledAspect) == "function" then
                self:drawTextureScaledAspect(
                    outlineTex,
                    BODY_SILHOUETTE_X,
                    bodyY,
                    BODY_SILHOUETTE_WIDTH,
                    BODY_SILHOUETTE_HEIGHT,
                    1.0,
                    1.0,
                    1.0,
                    1.0
                )
            end
        end
    end

    if self.activeTab == "protection" then
        local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        local sex = (s and s.isFemale) and "female" or "male"
        local bodyY = self:titleBarHeight() + BODY_SILHOUETTE_Y_OFFSET
        if type(getTexture) == "function" then
            local bodyTex = getTexture("media/ui/BodyParts/" .. sex .. "_base_white")
            local outlineTex = getTexture("media/ui/BodyParts/bps_" .. sex .. "_outlines")
            if bodyTex and type(self.drawTexture) == "function" then
                -- A janela nativa usa uma base clara e pinta cada parte pelo
                -- valor combinado de mordida + arranhao, na escala 0-100.
                self:drawTexture(bodyTex, BODY_SILHOUETTE_X, bodyY, 0.25, 1.0, 1.0, 1.0)
                for _, row in ipairs(self.protectionRows or {}) do
                    local partTextureName = PROTECTION_BODY_TEXTURES[(tonumber(row.index) or -1) + 1]
                    if partTextureName then
                        local partTex = getTexture("media/ui/BodyParts/bps_" .. sex .. "_" .. partTextureName)
                        if partTex then
                            local protection = (tonumber(row.biteValue) or 0)
                                + (tonumber(row.scratchValue) or 0)
                            local r, g, b = getProtectionBodyTint(protection)
                            self:drawTexture(partTex, BODY_SILHOUETTE_X, bodyY, 0.80, r, g, b)
                        end
                    end
                end
            elseif type(self.drawTextureScaledAspect) == "function" then
                -- Compatibilidade visual caso uma versao do jogo nao exponha
                -- a textura base do ISBodyPartPanel.
                local fallbackBodyTex = getTexture("media/ui/defense/" .. sex .. "_base.png")
                if fallbackBodyTex then
                    self:drawTextureScaledAspect(
                        fallbackBodyTex,
                        BODY_SILHOUETTE_X,
                        bodyY,
                        BODY_SILHOUETTE_WIDTH,
                        BODY_SILHOUETTE_HEIGHT,
                        1.0,
                        1.0,
                        1.0,
                        1.0
                    )
                end
            end
            if outlineTex and type(self.drawTexture) == "function" then
                self:drawTexture(outlineTex, BODY_SILHOUETTE_X, bodyY, 1.0, 1.0, 1.0, 1.0)
            end
        end
    end

    if self.activeTab == "protection" then
        local now = nil
        if type(getTimestampMs) == "function" then
            local ok, value = pcall(getTimestampMs)
            if ok then now = tonumber(value) end
        end
        now = now or ((os.time and os.time() or 0) * 1000)
        if now - (tonumber(self.protectionRefreshAtMs) or 0) >= 1000 then
            self.protectionRefreshAtMs = now
            self:refreshProtectionTab()
        end
    end

    if self.activeTab == "info" then
        self:layoutInfoControls()
        local now = nil
        if type(getTimestampMs) == "function" then
            local ok, value = pcall(getTimestampMs)
            if ok then now = tonumber(value) end
        end
        now = now or ((os.time and os.time() or 0) * 1000)
        if now - (tonumber(self.focusRefreshAtMs) or 0) >= 350 then
            self.focusRefreshAtMs = now
            self:refreshFocusLabel()
        end
    end

    if self.activeTab == "info" and self.infoScrollControls then
        local scroll = self:getInfoScrollGeometry()
        if scroll then
            self:drawRect(scroll.trackX, scroll.topY, scroll.trackW, scroll.viewH, 0.58, 0.14, 0.16, 0.20)
            self:drawRect(scroll.trackX, scroll.thumbY, scroll.trackW, scroll.thumbH, 0.92, 0.62, 0.69, 0.78)
        end
    end
end

function DetailsWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.pin = true
    if self.pinButton then self.pinButton:setVisible(false) end
    if self.collapseButton then self.collapseButton:setVisible(false) end

    local pad = 16
    local tbh = (type(self.titleBarHeight) == "function" and self:titleBarHeight()) or 24
    local tabY = tbh + 2
    local tabH = 24
    local contentTop = tabY + tabH + 10

    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId) or {
        fullname = "Sobrevivente",
        age = 30,
        profession = "Sobrevivente",
        trustScore = 0.5,
        friendshipScore = 0.5,
        romanceScore = 0.0
    }
    local age = tonumber(s.age) or 30
    self.infoControls = {}
    self.skillControls = {}
    self.skillEditor = false
    self.healthControls = {}
    self.protectionControls = {}
    self.tempControls = {}
    self.mapControls = {}
    self.bodyPartLabels = {}

    -- Barra de abas posicionada abaixo da barra de titulo (sem invadir o titulo)
    local tabW = math.floor((self.width - 4) / 6)
    local function makeTab(idx, label, tabKey)
        local btn = ISButton:new(2 + (idx - 1) * tabW, tabY, tabW, tabH, label, self, function()
            self:switchTab(tabKey)
        end)
        btn:initialise()
        btn:instantiate()
        self:addChild(btn)
        return btn
    end

    self.tabInfoBtn = makeTab(1, "Informacoes", "info")
    self.tabSkillsBtn = makeTab(2, "Habilidades", "skills")
    self.tabHealthBtn = makeTab(3, "Saude", "health")
    self.tabProtectionBtn = makeTab(4, "Protecao", "protection")
    self.tabTempBtn = makeTab(5, "Temperatura", "temp")
    self.tabMapBtn = makeTab(6, "Mapa", "map")

    -- ===== ABA INFORMACOES =====
    local iy = contentTop
    self.infoScrollList = ISScrollingListBox:new(0, contentTop, self.width, self.height - contentTop - 44)
    self.infoScrollList:initialise()
    self.infoScrollList:instantiate()
    self.infoScrollList.itemheight = 32
    self.infoScrollList.drawBorder = false
    self.infoScrollList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self.infoScrollList.useStencilForChildren = true
    self.infoScrollList.doDrawItem = function(listSelf, y, item)
        return y + (tonumber(item.height) or listSelf.itemheight)
    end
    self.infoScrollList.onScrolled = function()
        self:layoutInfoControls()
    end
    self:addChild(self.infoScrollList)
    local function addInfo(widget)
        -- Scrollable children start beyond screen height; keepOnScreen must be false
        -- and addChild must run before ISTickBox:addOption() so setHeight() never clamps y.
        widget.keepOnScreen = false
        widget:setY(widget:getY() - contentTop)
        self.infoScrollList:addChild(widget)
        table.insert(self.infoControls, widget)
        widget._livingInfoBaseY = widget:getY() + contentTop
        table.insert(self.infoScrollControls, widget)
        local previousWheelHandler = widget.onMouseWheel
        widget.onMouseWheel = function(widgetSelf, del)
            if type(previousWheelHandler) == "function" then
                local ok, handled = pcall(previousWheelHandler, widgetSelf, del)
                if ok and handled then return true end
            end
            if self.infoScrollList then
                return self.infoScrollList:onMouseWheel(del)
            end
            return false
        end
    end
    local function addFixedInfo(widget)
        self:addChild(widget)
        table.insert(self.infoControls, widget)
    end
    self.infoScrollControls = {}

    local maxHeaderW = self.width - pad * 2
    local rawTitle = buildNpcInfoHeaderText(s, maxHeaderW)
    local tm = getTextManager and getTextManager() or nil
    local headerFont = UIFont.Medium
    if tm and type(tm.MeasureStringX) == "function" and tm:MeasureStringX(UIFont.Medium, rawTitle) > maxHeaderW then
        headerFont = UIFont.Small
        while string.len(rawTitle) > 12 and tm:MeasureStringX(headerFont, rawTitle) > maxHeaderW do
            rawTitle = string.sub(rawTitle, 1, string.len(rawTitle) - 4) .. "..."
        end
    end
    local nameLbl = ISLabel:new(pad, iy, 18, rawTitle, 0.96, 0.96, 0.98, 1.0, headerFont, true)
    nameLbl:initialise()
    addInfo(nameLbl)
    self.nameLbl = nameLbl
    iy = iy + 26

    local function applyStatus(field, val, commitToBridge)
        local st = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
        if not st then return end
        local clamped = math.floor(math.max(0.0, math.min(1.0, tonumber(val) or 0.0)) * 100 + 0.5) / 100
        if field == "trust" then
            st.trustScore = clamped
            -- Ao subir confianca >= 0.20, limpa cooldown de ataque automaticamente
            if clamped >= 0.20 and LivingWorldNPC.aiState[self.npcId] then
                LivingWorldNPC.aiState[self.npcId].hostileAttackCooldown = 0
            end
        elseif field == "friendship" then
            st.friendshipScore = clamped
        elseif field == "romance" then
            st.romanceScore = ((tonumber(st.age) or 30) < 18) and 0.0 or clamped
        end
        LivingSurvivorData.markLocalStatusEdit(self.npcId)
        if type(LivingSurvivorData.refreshEnumLabels) == "function" then
            LivingSurvivorData.refreshEnumLabels(st, true)
        end
        if commitToBridge then
            LivingSurvivorData.syncToSave(st)
            LivingBridgeClient.sendStatusUpdate(self.npcId, st.trustScore, st.friendshipScore, st.romanceScore)
            self:refreshStatusLabels(false)
        else
            self:refreshStatusLabels(true)
        end
    end

    local sliderW = self.width - pad * 2
    self.trustLbl = ISLabel:new(pad, iy, 16, "", 0.42, 0.86, 0.98, 1.0, UIFont.Small, true)
    self.trustLbl:initialise()
    addInfo(self.trustLbl)
    setUiTooltip(self.trustLbl, "Confianca atual entre 0 e 100%. Valores mais altos aumentam cooperacao e obediencia.")
    iy = iy + 16
    self.trustSlider = StatusSlider:new(pad, iy, sliderW, 14, s.trustScore, { r = 0.35, g = 0.78, b = 0.98 }, function(v)
        applyStatus("trust", v, true)
    end, function(v)
        applyStatus("trust", v, false)
    end)
    self.trustSlider:initialise()
    addInfo(self.trustSlider)
    setUiTooltip(self.trustSlider, "Ajusta a confianca do NPC. Ordens e chamados exigem confianca minima de 55%.")
    iy = iy + 18

    self.friendLbl = ISLabel:new(pad, iy, 16, "", 0.48, 0.92, 0.68, 1.0, UIFont.Small, true)
    self.friendLbl:initialise()
    addInfo(self.friendLbl)
    setUiTooltip(self.friendLbl, "Amizade atual entre 0 e 100%. Afeta o tom emocional e a paciencia do NPC.")
    iy = iy + 16
    self.friendSlider = StatusSlider:new(pad, iy, sliderW, 14, s.friendshipScore, { r = 0.42, g = 0.88, b = 0.62 }, function(v)
        applyStatus("friendship", v, true)
    end, function(v)
        applyStatus("friendship", v, false)
    end)
    self.friendSlider:initialise()
    addInfo(self.friendSlider)
    setUiTooltip(self.friendSlider, "Ajusta a amizade do NPC, que e independente da confianca.")
    iy = iy + 18

    if age >= 18 then
        self.romanceLbl = ISLabel:new(pad, iy, 16, "", 0.98, 0.62, 0.78, 1.0, UIFont.Small, true)
        self.romanceLbl:initialise()
        addInfo(self.romanceLbl)
        setUiTooltip(self.romanceLbl, "Romance atual entre 0 e 100%. Fica bloqueado se o NPC ou a outra pessoa for menor de idade.")
        iy = iy + 16
        self.romanceSlider = StatusSlider:new(pad, iy, sliderW, 14, s.romanceScore, { r = 0.96, g = 0.52, b = 0.74 }, function(v)
            applyStatus("romance", v, true)
        end, function(v)
            applyStatus("romance", v, false)
        end)
        self.romanceSlider:initialise()
        addInfo(self.romanceSlider)
        setUiTooltip(self.romanceSlider, "Ajusta o romance do NPC. O sistema bloqueia romance envolvendo menores de idade.")
        iy = iy + 18
    end

    self.panicLbl = ISLabel:new(pad, iy, 16, "", 0.56, 0.78, 0.90, 1.0, UIFont.Small, true)
    self.panicLbl:initialise()
    addInfo(self.panicLbl)
    setUiTooltip(self.panicLbl, "Nivel atual de panico do NPC.")
    iy = iy + 16
    self.panicBar = PanicBar:new(pad, iy, sliderW, 10)
    self.panicBar:initialise()
    addInfo(self.panicBar)
    setUiTooltip(self.panicBar, "Indicador visual do panico atual do NPC.")
    iy = iy + 16

    self.thirstValueLbl = ISLabel:new(pad, iy, 16, "Sede: 0%", 0.36, 0.76, 0.95, 1.0, UIFont.Small, true)
    self.thirstValueLbl:initialise()
    addInfo(self.thirstValueLbl)
    setUiTooltip(self.thirstValueLbl, "Nivel atual de sede do NPC.")
    iy = iy + 16
    self.thirstBar = NeedBar:new(pad, iy, sliderW, 10)
    self.thirstBar:initialise()
    addInfo(self.thirstBar)
    setUiTooltip(self.thirstBar, "Indicador visual da sede atual do NPC.")
    iy = iy + 16

    self.weightValueLbl = ISLabel:new(pad, iy, 16, "Peso: 80.0 kg", 0.82, 0.86, 0.94, 1.0, UIFont.Small, true)
    self.weightValueLbl:initialise()
    addInfo(self.weightValueLbl)
    setUiTooltip(self.weightValueLbl, "Peso atual do NPC e faixa de referencia calculada para ele.")
    iy = iy + 16
    self.calorieValueLbl = ISLabel:new(pad, iy, 16, "Saldo calorico: 0 kcal", 0.96, 0.78, 0.34, 1.0, UIFont.Small, true)
    self.calorieValueLbl:initialise()
    addInfo(self.calorieValueLbl)
    setUiTooltip(self.calorieValueLbl, "Saldo de calorias consumidas e gastas no dia, comparado a meta diaria.")
    iy = iy + 16
    self.macroValueLbl = ISLabel:new(pad, iy, 16, "Carboidratos 0 g | Proteinas 0 g | Lipidios 0 g", 0.70, 0.84, 0.93, 1.0, UIFont.Small, true)
    self.macroValueLbl:initialise()
    addInfo(self.macroValueLbl)
    setUiTooltip(self.macroValueLbl, "Quantidade diaria de carboidratos, proteinas e lipidios consumida pelo NPC.")
    iy = iy + 16
    self.weightTrendLbl = ISLabel:new(pad, iy, 16, "Tendencia de peso: Estavel", 0.68, 0.90, 0.70, 1.0, UIFont.Small, true)
    self.weightTrendLbl:initialise()
    addInfo(self.weightTrendLbl)
    setUiTooltip(self.weightTrendLbl, "Tendencia estimada do peso com base no saldo calorico recente.")
    iy = iy + 20

    iy = iy + 6

    self.focusLbl = ISLabel:new(pad, iy, 18, "Foco/Acao atual: Nenhuma", 0.54, 0.88, 0.98, 1.0, UIFont.Small, true)
    self.focusLbl:initialise()
    addInfo(self.focusLbl)
    setUiTooltip(self.focusLbl, "Atividade ou acao que o NPC esta executando neste momento.")
    iy = iy + 24

    local function addSectionHeader(titleText, r, g, b, ruleR, ruleG, ruleB)
        local hdr = ISLabel:new(pad, iy, 20, titleText, r, g, b, 1.0, UIFont.Medium, true)
        hdr:initialise()
        addInfo(hdr)
        iy = iy + 20

        local rule = ISPanel:new(pad, iy, self.width - pad * 2 - 10, 1)
        rule:initialise()
        rule:instantiate()
        rule.backgroundColor = { r = ruleR, g = ruleG, b = ruleB, a = 0.90 }
        rule.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        addInfo(rule)
        iy = iy + 8
    end

    addSectionHeader("Rela" .. C_c_cedil .. C_o_tilde .. "es com outros NPCs", 0.75, 0.84, 0.98, 0.30, 0.38, 0.48)
    self.npcRelationshipPanel = NpcRelationshipBars:new(pad, iy, sliderW, 260, self.npcId)
    self.npcRelationshipPanel:initialise()
    addInfo(self.npcRelationshipPanel)
    iy = iy + 268

    -- Secao 1: Variaveis independentes e parametros numericos
    addSectionHeader("Variaveis", 0.60, 0.88, 1.0, 0.34, 0.52, 0.70)

    local mainInputW = 72
    local mainInputX = self.width - pad - mainInputW

    local function addInfoTickBox(label, method, arg1)
        local box = ISTickBox:new(pad, iy, self.width - pad * 2 - 12, 22, "", self, method, arg1)
        box.keepOnScreen = false
        box:initialise()
        box:instantiate()
        addInfo(box)
        box:addOption(label)
        setUiTooltip(box, INFO_VARIABLE_TOOLTIPS[label]
            or "Ativa ou desativa esta opcao para os NPCs conforme o escopo indicado no rotulo.")
        return box
    end

    self.eatToCureBox = addInfoTickBox("eatToCure (250 kcal = 10% vida)", self.onEatToCureToggle)
    iy = iy + 22

    self.realHungryBox = addInfoTickBox("enableHungry (fome real global)", self.onRealHungryToggle)
    setUiTooltip(self.realHungryBox, "Ativa ou desativa a fome real para todos os NPCs.")
    iy = iy + 22

    self.realThirstBox = addInfoTickBox("enableThirst (sede real global)", self.onRealThirstToggle)
    setUiTooltip(self.realThirstBox, "Ativa ou desativa a sede real para todos os NPCs.")
    iy = iy + 22

    self.allowNpcEatingBox = addInfoTickBox("Permitir comer quando solicitado", self.onNpcConsumptionToggle, "eat")
    iy = iy + 22

    self.allowNpcDrinkingBox = addInfoTickBox("Permitir beber de lata/garrafa quando solicitado", self.onNpcConsumptionToggle, "drink")
    iy = iy + 22

    self.immortalBox = addInfoTickBox("Imortalidade", self.onImmortalToggle)
    iy = iy + 22

    self.immuneBox = addInfoTickBox("Imunidade (nao recebe nenhum dano)", self.onImmuneToggle)
    iy = iy + 22

    self.combatBox = addInfoTickBox("Permitir combate com zumbis", self.onCombatToggle)
    iy = iy + 22

    local engageRadLbl = ISLabel:new(pad + 16, iy + 3, 18, "engageZombiesRadiusWhenOutnumbered (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    engageRadLbl:initialise()
    addInfo(engageRadLbl)
    setUiTooltip(engageRadLbl, INFO_VARIABLE_TOOLTIPS["engageZombiesRadiusWhenOutnumbered (m)"])
    self.engageRadiusEntry = ISTextEntryBox:new(formatRadiusNumber(LivingWorldNPC.getEngageZombiesRadiusWhenOutnumbered(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.engageRadiusEntry:initialise()
    self.engageRadiusEntry:instantiate()
    addInfo(self.engageRadiusEntry)
    setUiTooltip(self.engageRadiusEntry, INFO_VARIABLE_TOOLTIPS["engageZombiesRadiusWhenOutnumbered (m)"])
    iy = iy + 25

    self.breakEquipmentBox = addInfoTickBox("enableBreakEquipment (desgastar equipamentos)", self.onBreakEquipmentToggle)
    iy = iy + 26

    local chaseLbl = ISLabel:new(pad, iy + 3, 18, "Distancia fuga perseguida (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    chaseLbl:initialise()
    addInfo(chaseLbl)
    setUiTooltip(chaseLbl, "Distancia em metros de seguranca durante uma fuga enquanto o NPC esta sendo perseguido.")
    self.chaseRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcChaseSafeRadius(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.chaseRadiusEntry:initialise()
    self.chaseRadiusEntry:instantiate()
    self.chaseRadiusEntry:setOnlyNumbers(true)
    addInfo(self.chaseRadiusEntry)
    setUiTooltip(self.chaseRadiusEntry, "Distancia em metros de seguranca durante uma fuga enquanto o NPC esta sendo perseguido.")
    iy = iy + 25

    local idleLbl = ISLabel:new(pad, iy + 3, 18, "Distancia segura sem perseg. (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    idleLbl:initialise()
    addInfo(idleLbl)
    setUiTooltip(idleLbl, "Distancia minima em metros que o NPC tenta manter de uma ameaca quando nao esta sendo perseguido.")
    self.idleRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcIdleSafeRadius(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.idleRadiusEntry:initialise()
    self.idleRadiusEntry:instantiate()
    self.idleRadiusEntry:setOnlyNumbers(true)
    addInfo(self.idleRadiusEntry)
    setUiTooltip(self.idleRadiusEntry, "Distancia minima em metros que o NPC tenta manter de uma ameaca quando nao esta sendo perseguido.")
    iy = iy + 25

    local restRadLbl = ISLabel:new(pad, iy + 3, 18, "Alcance do descanso (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    restRadLbl:initialise()
    addInfo(restRadLbl)
    setUiTooltip(restRadLbl, INFO_VARIABLE_TOOLTIPS["Alcance do descanso (m)"])
    self.restRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcRestRadius(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.restRadiusEntry:initialise()
    self.restRadiusEntry:instantiate()
    self.restRadiusEntry:setOnlyNumbers(true)
    addInfo(self.restRadiusEntry)
    setUiTooltip(self.restRadiusEntry, INFO_VARIABLE_TOOLTIPS["Alcance do descanso (m)"])
    iy = iy + 25

    local radiusLbl = ISLabel:new(pad, iy + 3, 18, "Raio de vagar perdido (m):", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    radiusLbl:initialise()
    addInfo(radiusLbl)
    setUiTooltip(radiusLbl, INFO_VARIABLE_TOOLTIPS["Raio de vagar perdido (m)"])
    self.wanderRadiusEntry = ISTextEntryBox:new(tostring(LivingWorldNPC.getNpcWanderRadius(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.wanderRadiusEntry:initialise()
    self.wanderRadiusEntry:instantiate()
    self.wanderRadiusEntry:setOnlyNumbers(true)
    addInfo(self.wanderRadiusEntry)
    setUiTooltip(self.wanderRadiusEntry, INFO_VARIABLE_TOOLTIPS["Raio de vagar perdido (m)"])
    iy = iy + 25

    local zSwitchLbl = ISLabel:new(pad, iy + 3, 18, "zombieChangeTargetChanceWhenProvocated:", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    zSwitchLbl:initialise()
    addInfo(zSwitchLbl)
    setUiTooltip(zSwitchLbl, INFO_VARIABLE_TOOLTIPS["zombieChangeTargetChanceWhenProvocated:"])
    self.zombieSwitchEntry = ISTextEntryBox:new(string.format("%.2f", LivingWorldNPC.getZombieChangeTargetChance(self.npcId)), mainInputX, iy, mainInputW, 22)
    self.zombieSwitchEntry:initialise()
    self.zombieSwitchEntry:instantiate()
    addInfo(self.zombieSwitchEntry)
    setUiTooltip(self.zombieSwitchEntry, INFO_VARIABLE_TOOLTIPS["zombieChangeTargetChanceWhenProvocated:"])
    iy = iy + 32

    local npcSettings = LivingNpcSettings.get()
    local social = npcSettings.npcSocial
    addSectionHeader("Conversas espontaneas (global no save)", 0.60, 0.88, 1.0, 0.34, 0.52, 0.70)
    local socialEnabled = addInfoTickBox("Permitir conversas automaticas entre NPCs proximos")
    socialEnabled:setSelected(1, social.enabled)
    iy = iy + 22
    local socialTimeWindow = addInfoTickBox("Restringir ao horario do jogo")
    socialTimeWindow:setSelected(1, social.timeWindowEnabled)
    iy = iy + 24

    local socialEntries = {}
    local function addSocialEntry(key, label, value)
        local caption = ISLabel:new(pad, iy + 3, 18, label, 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
        caption:initialise()
        addInfo(caption)
        setUiTooltip(caption, INFO_VARIABLE_TOOLTIPS[key])
        local entry = ISTextEntryBox:new(tostring(value), mainInputX, iy, mainInputW, 22)
        entry:initialise()
        entry:instantiate()
        addInfo(entry)
        setUiTooltip(entry, INFO_VARIABLE_TOOLTIPS[key])
        socialEntries[key] = entry
        iy = iy + 25
    end
    addSocialEntry("minIntervalMinutes", "Intervalo minimo entre tentativas (min reais)", social.minIntervalMinutes)
    addSocialEntry("maxIntervalMinutes", "Intervalo maximo entre tentativas (min reais)", social.maxIntervalMinutes)
    addSocialEntry("chancePerAttempt", "Chance por tentativa (%)", social.chancePerAttempt * 100)
    addSocialEntry("startHour", "Inicio da janela (0-23 h)", social.startHour)
    addSocialEntry("endHour", "Fim da janela (0-23 h)", social.endHour)
    addSocialEntry("maxRounds", "Maximo de intercambios", social.maxRounds)
    addSocialEntry("pauseBetweenTurnsSeconds", "Pausa entre falas (s)", social.pauseBetweenTurnsSeconds)

    addSectionHeader("Acoes que a LLM pode controlar (global no save)", 0.60, 0.88, 1.0, 0.34, 0.52, 0.70)
    local actionBoxes = {}
    for _, action in ipairs(LivingNpcSettings.actions) do
        local box = addInfoTickBox(action.label)
        setUiTooltip(box, LLM_ACTION_TOOLTIPS[action.id]
            or "Permite ou bloqueia que a LLM escolha esta atividade para os NPCs.")
        box:setSelected(1, npcSettings.llmActionSwitches[action.id])
        actionBoxes[action.id] = box
        iy = iy + 22
    end

    local saveNpcSettings = ISButton:new(pad, iy, 210, 24, "Salvar para todos os NPCs", self, function()
        local current = LivingNpcSettings.get()
        local update = {
            npcSocial = { enabled = socialEnabled:isSelected(1), timeWindowEnabled = socialTimeWindow:isSelected(1) },
            llmActionSwitches = {},
        }
        for key, entry in pairs(socialEntries) do
            local value = tonumber((entry:getText():gsub(",", ".")))
            if key == "chancePerAttempt" and value then value = value / 100 end
            update.npcSocial[key] = value or current.npcSocial[key]
        end
        for id, box in pairs(actionBoxes) do
            update.llmActionSwitches[id] = box:isSelected(1)
        end
        local saved = LivingNpcSettings.save(update)
        for key, entry in pairs(socialEntries) do
            local value = saved.npcSocial[key]
            entry:setText(tostring(key == "chancePerAttempt" and value * 100 or value))
        end
    end)
    saveNpcSettings:initialise()
    addInfo(saveNpcSettings)
    setUiTooltip(saveNpcSettings, "Salva as opcoes de conversas automaticas e controles da LLM para todos os NPCs neste save.")
    iy = iy + 34

    -- Secao 2: Acoes mutuamente exclusivas (radio buttons)
    addSectionHeader("Acoes (apenas uma ativa)", 0.98, 0.82, 0.44, 0.66, 0.54, 0.28)

    local definitionsById = {}
    if type(LivingWorldNPC.getNpcActivityDefinitions) == "function" then
        for _, definition in ipairs(LivingWorldNPC.getNpcActivityDefinitions()) do
            if definition and definition.id
                and definition.id ~= "mechanics"
                and definition.id ~= "transfer_items"
                and definition.hideInDetailsUI ~= true then
                definitionsById[definition.id] = definition
            end
        end
    end

    self.actionBoxes = {}
    self.activityControls = {}
    for _, item in ipairs(ACTION_RADIO_ITEMS) do
        local actionId = item.id
        local actionTop = iy
        local box = ActionRadioBox:new(
            pad,
            actionTop,
            self.width - pad * 2 - 12,
            22,
            self,
            self.onActionRadioToggle,
            actionId
        )
        box:initialise()
        box:instantiate()
        addInfo(box)
        box:addOption(item.label)
        self.actionBoxes[actionId] = box

        local actionTooltip = item.tooltip or "Seleciona esta ordem para o NPC."
        if item.isActivity then
            local tooltipDefinition = definitionsById[actionId]
            if tooltipDefinition and tooltipDefinition.conditionText then
                actionTooltip = actionTooltip .. " Condi" .. C_c_cedil .. C_o_tilde .. "es para iniciar: " .. tooltipDefinition.conditionText
            end
        end
        setUiTooltip(box, actionTooltip)

        local boxBottom = actionTop + math.max(22, tonumber(box:getHeight()) or 22)
        if item.isActivity then
            local definition = definitionsById[actionId]
            local defaultParams = (definition and definition.defaultParams) or FALLBACK_ACTIVITY_PARAMS[actionId] or {}
            local config = (type(LivingWorldNPC.getNpcActivityConfig) == "function")
                and LivingWorldNPC.getNpcActivityConfig(self.npcId, actionId)
                or nil

            local params = {}
            local exerciseOptionControls = nil
            local danceOptionControls = nil
            local focusComboControl = nil
            local rowBottom = boxBottom
            local isExercise = (actionId == "exercise")
            local isScavenge = (actionId == "scavenge")
            local paramStartY = boxBottom + 4

            if isExercise then
                local exerciseOptions = {
                    { type = "squats", label = "Agachamentos" },
                    { type = "pushups", label = "Flex" .. C_o_tilde .. "es" },
                    { type = "situp", label = "Abdominais" },
                    { type = "burpees", label = "Burpees" }
                }
                exerciseOptionControls = {}
                for optionIndex, option in ipairs(exerciseOptions) do
                    local optionY = paramStartY + ((optionIndex - 1) * 23)
                    local optionBox = ISTickBox:new(
                        pad + 20,
                        optionY,
                        self.width - pad * 2 - 34,
                        20,
                        "",
                        self,
                        self.onExerciseOptionToggle,
                        option.type
                    )
                    optionBox.keepOnScreen = false
                    optionBox:initialise()
                    optionBox:instantiate()
                    addInfo(optionBox)
                    optionBox:addOption(option.label)
                    setUiTooltip(optionBox, "Marca este tipo de exerc" .. C_i_acute .. "cio. A a" .. C_c_cedil .. C_a_tilde .. "o executa a op" .. C_c_cedil .. C_a_tilde .. "o marcada.")
                    rowBottom = math.max(rowBottom, optionY + math.max(20, tonumber(optionBox:getHeight()) or 20))
                    exerciseOptionControls[#exerciseOptionControls + 1] = {
                        type = option.type,
                        box = optionBox
                    }
                end
                paramStartY = rowBottom + 4
            elseif actionId == "dance" then
                local danceOptions = {
                    { type = "hiphop", label = "Hip Hop" },
                    { type = "gangnam", label = "Gangnam Style" },
                    { type = "thriller", label = "Thriller" },
                    { type = "snake", label = "Snake Hip Hop" },
                    { type = "headspin", label = "Headspin" },
                    { type = "breakdance_freeze", label = "Breakdance Freeze" },
                    { type = "twerk", label = "Twerk" },
                    { type = "breakdance_1990", label = "Breakdance 1990" },
                    { type = "flair", label = "Flair" },
                    { type = "flying_kick", label = "Flying Kick" },
                    { type = "hurricane_kick", label = "Hurricane Kick" }
                }
                danceOptionControls = {}
                local danceType = tostring(config and config.params and config.params.danceType or "hiphop")
                for optionIndex, option in ipairs(danceOptions) do
                    local optionY = paramStartY + ((optionIndex - 1) * 23)
                    local optionBox = ActionRadioBox:new(
                        pad + 20, optionY, self.width - pad * 2 - 34, 20,
                        self, self.onDanceOptionToggle, option.type
                    )
                    optionBox:initialise()
                    optionBox:instantiate()
                    addInfo(optionBox)
                    optionBox:addOption(option.label)
                    optionBox:setSelected(1, danceType == option.type)
                    setUiTooltip(optionBox, "Seleciona este estilo de dan" .. C_c_cedil .. "a para a atividade.")
                    rowBottom = math.max(rowBottom, optionY + math.max(20, tonumber(optionBox:getHeight()) or 20))
                    danceOptionControls[#danceOptionControls + 1] = { type = option.type, box = optionBox }
                end
                paramStartY = rowBottom + 4
            elseif isScavenge and type(LivingWorldNPC.getForagingFocusCategories) == "function" then
                local focusRowY = paramStartY
                local focusLbl = ISLabel:new(pad + 20, focusRowY + 3, 18, "Foco:", 0.70, 0.74, 0.80, 1.0, UIFont.Small, true)
                focusLbl:initialise()
                addInfo(focusLbl)
                setUiTooltip(focusLbl, ACTION_PARAM_TOOLTIPS.focusCategory)
                local comboW = math.max(150, self.width - pad * 2 - 80)
                local combo = ISComboBox:new(pad + 64, focusRowY, comboW, 21, self, self.onScavengeFocusChange)
                combo:initialise()
                combo:instantiate()
                local focusOpts = LivingWorldNPC.getForagingFocusCategories(self.npcId)
                local curFocus = tostring(config and config.params and config.params.focusCategory or "None")
                for idxOpt, opt in ipairs(focusOpts) do
                    combo:addOptionWithData(opt.label, opt.id)
                    if opt.id == curFocus then
                        combo.selected = idxOpt
                    end
                end
                addInfo(combo)
                setUiTooltip(combo, ACTION_PARAM_TOOLTIPS.focusCategory)
                rowBottom = math.max(rowBottom, focusRowY + 21)
                focusComboControl = combo
                paramStartY = paramStartY + 27
            end

            local paramLabels = { durationSec = "Dur. (s)", searchRadius = "Raio", exerciseType = "Exerc" .. C_i_acute .. "cio", focusCategory = "Foco" }
            local paramLabelWidths = { durationSec = 58, searchRadius = 40, exerciseType = 62, focusCategory = 44 }
            local paramKeys = {}
            for key in pairs(defaultParams) do
                if not (isExercise and key == "exerciseType")
                    and not (actionId == "dance" and key == "danceType")
                    and not (isScavenge and key == "focusCategory") then
                    table.insert(paramKeys, key)
                end
            end
            table.sort(paramKeys, function(a, b)
                if a == "durationSec" then return b ~= "durationSec" end
                if b == "durationSec" then return false end
                if a == "searchRadius" then return b ~= "searchRadius" end
                if b == "searchRadius" then return false end
                return a < b
            end)

            local paramX, paramY = pad + 20, paramStartY
            local paramRight = self.width - pad - 12
            for _, key in ipairs(paramKeys) do
                local defaultValue = defaultParams[key]
                local label = paramLabels[key] or string.gsub(key, "([a-z])([A-Z])", "%1 %2")
                local labelWidth = paramLabelWidths[key] or 72
                local textManager = type(getTextManager) == "function" and getTextManager() or nil
                if textManager and type(textManager.MeasureStringX) == "function" then
                    labelWidth = math.max(labelWidth, textManager:MeasureStringX(UIFont.Small, label) + 8)
                end
                local entryWidth = type(defaultValue) == "string" and 82 or 52
                local groupWidth = labelWidth + entryWidth + 10
                if paramX + groupWidth > paramRight and paramX > pad + 20 then
                    paramX = pad + 20
                    paramY = paramY + 27
                end

                local labelControl = ISLabel:new(paramX, paramY + 3, 18, label, 0.70, 0.74, 0.80, 1.0, UIFont.Small, true)
                labelControl:initialise()
                addInfo(labelControl)
                local paramTooltip = ACTION_PARAM_TOOLTIPS[key] or "Ajusta este par" .. C_a_circ .. "metro da atividade selecionada."
                setUiTooltip(labelControl, paramTooltip)
                rowBottom = math.max(rowBottom, paramY + 21)
                local configuredValue = config and config.params and config.params[key]
                local entry = ISTextEntryBox:new(
                    tostring(configuredValue ~= nil and configuredValue or defaultValue),
                    paramX + labelWidth,
                    paramY,
                    entryWidth,
                    21
                )
                entry:initialise()
                entry:instantiate()
                if type(defaultValue) == "number" then entry:setOnlyNumbers(true) end
                addInfo(entry)
                setUiTooltip(entry, paramTooltip)
                params[key] = entry
                paramX = paramX + groupWidth
            end

            self.activityControls[actionId] = {
                box = box,
                params = params,
                exerciseOptions = exerciseOptionControls,
                danceOptions = danceOptionControls,
                focusCombo = focusComboControl
            }
            local paramsBottomY = (#paramKeys > 0) and (paramY + 21) or paramStartY
            iy = math.max(rowBottom, paramsBottomY) + 10
        else
            iy = boxBottom + 6
        end
    end

    self.infoContentBottom = iy + 16
    self.infoScrollList:clear()
    local infoContentHeight = math.max(self.infoScrollList:getHeight(), self.infoContentBottom - contentTop)
    local infoScrollRows = math.max(1, math.ceil(infoContentHeight / self.infoScrollList.itemheight))
    for row = 1, infoScrollRows do
        local item = self.infoScrollList:addItem("", {})
        item.height = math.min(self.infoScrollList.itemheight,
            math.max(1, infoContentHeight - (row - 1) * self.infoScrollList.itemheight))
    end
    self:layoutInfoControls()

    local function bindAutoSave(entry)
        if not entry then return end
        entry.onCommandEntered = function()
            self:onSaveAll(true)
        end
        entry.onLostFocus = function()
            self:onSaveAll(true)
        end
    end
    bindAutoSave(self.engageRadiusEntry)
    bindAutoSave(self.chaseRadiusEntry)
    bindAutoSave(self.idleRadiusEntry)
    bindAutoSave(self.restRadiusEntry)
    bindAutoSave(self.wanderRadiusEntry)
    bindAutoSave(self.zombieSwitchEntry)
    for _, controls in pairs(self.activityControls or {}) do
        for _, entry in pairs(controls.params or {}) do
            bindAutoSave(entry)
        end
    end

    self.resetBtn = ISButton:new(pad + 108, self.height - 36, 96, 24, "Resetar", self, function()
        local ok, err = LivingWorldNPC.replaceNpcAtCurrentLocation(self.npcId)
        if not ok then
            local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                or (type(getPlayer) == "function" and getPlayer() or nil)
            if player and type(player.Say) == "function" then
                pcall(player.Say, player, "Falha ao resetar NPC: " .. tostring(err or "erro desconhecido"))
            end
        end
        if type(self.refreshHealthTab) == "function" then self:refreshHealthTab() end
        if type(self.refreshTempTab) == "function" then self:refreshTempTab() end
        self:refreshStatusLabels()
    end)
    self.resetBtn:initialise()
    self.resetBtn:instantiate()
    self.resetBtn.backgroundColor = { r = 0.52, g = 0.34, b = 0.10, a = 0.96 }
    self.resetBtn.borderColor = { r = 0.94, g = 0.70, b = 0.28, a = 1.0 }
    addFixedInfo(self.resetBtn)

    self.killBtn = ISButton:new(pad + 216, self.height - 36, 96, 24, "Matar NPC", self, function()
        LivingWorldNPC.killNpc(self.npcId)
    end)
    self.killBtn:initialise()
    self.killBtn:instantiate()
    self.killBtn.backgroundColor = { r = 0.48, g = 0.12, b = 0.12, a = 0.96 }
    self.killBtn.borderColor = { r = 0.85, g = 0.30, b = 0.30, a = 1.0 }
    addFixedInfo(self.killBtn)

    self.zombifyBtn = ISButton:new(pad + 324, self.height - 36, 96, 24, "Zumbificar", self, function()
        LivingWorldNPC.zombifyNpc(self.npcId)
    end)
    self.zombifyBtn:initialise()
    self.zombifyBtn:instantiate()
    self.zombifyBtn.backgroundColor = { r = 0.24, g = 0.42, b = 0.16, a = 0.96 }
    self.zombifyBtn.borderColor = { r = 0.56, g = 0.88, b = 0.36, a = 1.0 }
    addFixedInfo(self.zombifyBtn)

    self.dialogueBtn = ISButton:new(pad + 432, self.height - 36, 96, 24, "Iniciar di" .. C_a_acute .. "logo", self, function()
        self:onForceDialogue()
    end)
    self.dialogueBtn:initialise()
    self.dialogueBtn:instantiate()
    self.dialogueBtn.backgroundColor = { r = 0.12, g = 0.34, b = 0.56, a = 0.96 }
    self.dialogueBtn.borderColor = { r = 0.38, g = 0.74, b = 0.98, a = 1.0 }
    if type(self.dialogueBtn.setTooltip) == "function" then
        self.dialogueBtn:setTooltip("O NPC inicia uma conversa com voc" .. C_e_circ .. " ou com um NPC pr" .. C_o_acute .. "ximo, escolhido aleatoriamente.")
    end
    addFixedInfo(self.dialogueBtn)

    -- ===== ABA HABILIDADES (fundo preto, colapsavel, quadrados alinhados a direita, estilo PZ) =====
    self.collapsedGroups = self.collapsedGroups or {}
    local skList = ISScrollingListBox:new(pad, contentTop, self.width - pad * 2, self.height - contentTop - 44)
    skList:initialise()
    skList:instantiate()
    skList.itemheight = 28
    skList.font = UIFont.Small
    skList.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.98 }
    skList.borderColor = { r = 0.22, g = 0.22, b = 0.25, a = 0.9 }
    local winRef = self
    skList.doDrawItem = function(listSelf, y, item)
        local row = item.item
        local rowH = listSelf.itemheight
        listSelf:drawRect(0, y, listSelf:getWidth(), rowH, 1.0, 0.0, 0.0, 0.0)
        if row.isHeader then
            -- Icone de colapso 20x20 com seta triangular centralizada pixel a pixel
            local boxSz = 20
            local iconX = 8
            local iconY = y + math.floor((rowH - boxSz) / 2)
            listSelf:drawRect(iconX, iconY, boxSz, boxSz, 0.95, 0.05, 0.05, 0.06)
            listSelf:drawRectBorder(iconX, iconY, boxSz, boxSz, 0.95, 0.72, 0.72, 0.76)
            local cx = iconX + math.floor(boxSz / 2)
            local cy = iconY + math.floor(boxSz / 2)
            if row.collapsed then
                -- Triangulo apontando para a direita (>)
                for step = 0, 4 do
                    local h = 9 - step * 2
                    listSelf:drawRect(cx - 2 + step, cy - math.floor(h / 2), 1, h, 0.98, 0.94, 0.94, 0.96)
                end
            else
                -- Triangulo apontando para baixo (v)
                for step = 0, 4 do
                    local w = 9 - step * 2
                    listSelf:drawRect(cx - math.floor(w / 2), cy - 2 + step, w, 1, 0.98, 0.94, 0.94, 0.96)
                end
            end
            listSelf:drawText(row.label, iconX + boxSz + 10, y + math.floor((rowH - 14) / 2), 0.96, 0.96, 0.98, 1.0, UIFont.Small)
            -- Linha fina sutil abaixo do cabecalho
            listSelf:drawRect(6, y + rowH - 1, listSelf:getWidth() - 18, 1, 0.55, 0.35, 0.35, 0.38)
        else
            local skills = LivingWorldNPC.getNpcSkills(winRef.npcId) or {}
            local lvl = math.max(0, math.min(10, tonumber(skills[row.skill]) or 0))
            local prog = (type(LivingWorldNPC.getNpcSkillProgress) == "function")
                and LivingWorldNPC.getNpcSkillProgress(winRef.npcId, row.skill)
                or nil
            local txtColor = (lvl > 0) and 0.95 or 0.55
            listSelf:drawText(row.skill, 36, y + math.floor((rowH - 14) / 2), txtColor, txtColor, txtColor, 1.0, UIFont.Small)

            -- 10 quadrados perfeitos (altura do texto) alinhados na direita da janela
            local boxSize = 14
            local gap = 3
            local totalW = 10 * boxSize + 9 * gap
            local rightMargin = 20
            local barX = listSelf:getWidth() - rightMargin - totalW
            if prog then
                local xpTxt = prog.isMax and "MAX" or (formatSkillXpValue(prog.xp) .. "/" .. tostring(prog.nextLevelXp) .. " XP")
                local xr = prog.isMax and 0.45 or 0.68
                local xg = prog.isMax and 0.92 or 0.74
                local xb = prog.isMax and 0.60 or 0.82
                local tm = getTextManager and getTextManager() or nil
                local xpW = (tm and type(tm.MeasureStringX) == "function") and tm:MeasureStringX(UIFont.Small, xpTxt) or (#xpTxt * 7)
                listSelf:drawText(xpTxt, barX - xpW - 10, y + math.floor((rowH - 14) / 2), xr, xg, xb, 0.95, UIFont.Small)
            end
            local boxY = y + math.floor((rowH - boxSize) / 2)
            for bIdx = 1, 10 do
                local bx = barX + (bIdx - 1) * (boxSize + gap)
                if bIdx <= lvl then
                    listSelf:drawRect(bx, boxY, boxSize, boxSize, 0.98, 0.90, 0.72, 0.25)
                else
                    listSelf:drawRect(bx, boxY, boxSize, boxSize, 0.90, 0.04, 0.04, 0.05)
                end
                listSelf:drawRectBorder(bx, boxY, boxSize, boxSize, 0.85, 0.42, 0.42, 0.46)
            end
        end
        return y + rowH
    end
    skList.prerender = function(listSelf)
        ISScrollingListBox.prerender(listSelf)
        if not listSelf:isMouseOver() then
            winRef:hideSkillTooltip()
        else
            winRef:updateSkillTooltipAtMouse()
        end
    end
    skList.onMouseMove = function(listSelf, dx, dy)
        ISScrollingListBox.onMouseMove(listSelf, dx, dy)
        winRef:updateSkillTooltipAtMouse()
    end
    skList.onMouseMoveOutside = function(listSelf, dx, dy)
        ISScrollingListBox.onMouseMoveOutside(listSelf, dx, dy)
        winRef:hideSkillTooltip()
    end
    skList.onMouseWheel = function(listSelf, del)
        local r = ISScrollingListBox.onMouseWheel(listSelf, del)
        winRef:updateSkillTooltipAtMouse()
        return r
    end
    skList.onMouseUp = function(listSelf, x, y)
        ISScrollingListBox.onMouseUp(listSelf, x, y)
        local rowIdx = listSelf:rowAt(x, y)
        local item = rowIdx and listSelf.items and listSelf.items[rowIdx] or nil
        if item and item.item and item.item.isHeader then
            local hdr = item.item.label
            winRef.collapsedGroups[hdr] = not (winRef.collapsedGroups[hdr] == true)
            winRef:rebuildSkillList()
        elseif winRef.skillEditor and item and item.item and item.item.skill then
            local boxSize = 14
            local gap = 3
            local totalW = 10 * boxSize + 9 * gap
            local barX = listSelf:getWidth() - 20 - totalW
            local barEnd = barX + totalW
            if x >= barX and x < barEnd then
                local boxIndex = math.floor((x - barX) / (boxSize + gap)) + 1
                boxIndex = math.max(1, math.min(10, boxIndex))
                local current = tonumber((LivingWorldNPC.getNpcSkills(winRef.npcId) or {})[item.item.skill]) or 0
                local targetLevel = boxIndex
                if boxIndex == 1 and current == 1 then
                    targetLevel = 0
                end
                if type(LivingWorldNPC.setNpcSkillLevel) == "function" then
                    LivingWorldNPC.setNpcSkillLevel(winRef.npcId, item.item.skill, targetLevel)
                    winRef:hideSkillTooltip()
                end
            end
        end
        winRef:updateSkillTooltipAtMouse()
    end
    self.skList = skList
    self:rebuildSkillList()
    self:addChild(skList)
    table.insert(self.skillControls, skList)

    local skillEditorButtonWidth = 220
    self.skillEditorBtn = ISButton:new(self.width - pad - skillEditorButtonWidth, self.height - 36, skillEditorButtonWidth, 24, "Modo editor: desligado", self, function(btn)
        winRef.skillEditor = not winRef.skillEditor
        if winRef.skillEditor then
            btn:setTitle("Modo editor: ligado")
            btn.backgroundColor = { r = 0.38, g = 0.27, b = 0.08, a = 0.98 }
            btn.borderColor = { r = 0.96, g = 0.76, b = 0.28, a = 1.0 }
        else
            btn:setTitle("Modo editor: desligado")
            btn.backgroundColor = { r = 0.16, g = 0.18, b = 0.22, a = 0.96 }
            btn.borderColor = { r = 0.48, g = 0.52, b = 0.60, a = 1.0 }
        end
        winRef:hideSkillTooltip()
    end)
    self.skillEditorBtn:initialise()
    self.skillEditorBtn:instantiate()
    self.skillEditorBtn.backgroundColor = { r = 0.16, g = 0.18, b = 0.22, a = 0.96 }
    self.skillEditorBtn.borderColor = { r = 0.48, g = 0.52, b = 0.60, a = 1.0 }
    self:addChild(self.skillEditorBtn)
    table.insert(self.skillControls, self.skillEditorBtn)

    -- ===== ABA SAUDE (silhueta PZ + barra vertical + apenas partes feridas empilhadas) =====
    local function addHealth(widget)
        self:addChild(widget)
        table.insert(self.healthControls, widget)
    end

    local hx = 184
    local hy = contentTop + 4
    local stateTitle = ISLabel:new(hx, hy, 18, "Estado Geral do Corpo", 0.94, 0.94, 0.96, 1.0, UIFont.Small, true)
    stateTitle:initialise()
    addHealth(stateTitle)
    hy = hy + 20

    self.healthSummaryLbl = ISLabel:new(hx, hy, 18, "OK", 0.95, 0.62, 0.68, 1.0, UIFont.Small, true)
    self.healthSummaryLbl:initialise()
    addHealth(self.healthSummaryLbl)
    hy = hy + 26

    local woundBox = ISScrollingListBox:new(hx, hy, self.width - hx - pad, self.height - hy - 44)
    woundBox:initialise()
    woundBox:instantiate()
    woundBox.itemheight = 58
    woundBox.font = UIFont.Small
    woundBox.drawBorder = false
    woundBox.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.0 }
    woundBox.doDrawItem = function(listSelf, y, item)
        local entry = item.item
        local wList = entry.wounds or {}
        local boxH = 26 + (#wList * 20) + 8
        local stepH = boxH + 6
        listSelf:drawRect(0, y, listSelf:getWidth() - 10, boxH, 0.92, 0.14, 0.14, 0.16)
        listSelf:drawRectBorder(0, y, listSelf:getWidth() - 10, boxH, 0.45, 0.35, 0.35, 0.40)
        listSelf:drawText(entry.part, 10, y + 6, 0.96, 0.96, 0.98, 1.0, UIFont.Small)
        for i, w in ipairs(wList) do
            local r, g, b = getWoundTint(w)
            local line = "- " .. tostring(w.kind or "Ferimento")
            if w.causedInfection then
                line = line .. " [INFECTADO]"
            end
            listSelf:drawText(line, 16, y + 27 + (i - 1) * 20, r, g, b, 1.0, UIFont.Small)
        end
        return y + stepH
    end
    self.woundListBox = woundBox
    addHealth(woundBox)

    self.healBtn = ISButton:new(pad, self.height - 36, 120, 24, "Curar Tudo", self, function()
        LivingWorldNPC.healNpc(self.npcId)
        self:refreshStatusLabels()
    end)
    self.healBtn:initialise()
    self.healBtn:instantiate()
    self.healBtn.backgroundColor = { r = 0.14, g = 0.44, b = 0.24, a = 0.96 }
    self.healBtn.borderColor = { r = 0.42, g = 0.88, b = 0.54, a = 1.0 }
    addHealth(self.healBtn)

    self.inflictWoundBtn = ISButton:new(pad + 132, self.height - 36, 140, 24, "Causar Ferimento", self, function()
        if type(LivingWorldNPC.inflictRandomWoundOnNpc) == "function" then
            LivingWorldNPC.inflictRandomWoundOnNpc(self.npcId)
        end
        if self:isVisible() then
            self:refreshStatusLabels()
        end
    end)
    self.inflictWoundBtn:initialise()
    self.inflictWoundBtn:instantiate()
    self.inflictWoundBtn.backgroundColor = { r = 0.52, g = 0.16, b = 0.16, a = 0.96 }
    self.inflictWoundBtn.borderColor = { r = 0.90, g = 0.38, b = 0.34, a = 1.0 }
    addHealth(self.inflictWoundBtn)

    -- ===== ABA PROTECAO =====
    local function addProtection(widget)
        self:addChild(widget)
        table.insert(self.protectionControls, widget)
    end
    self.protectionRows = {}
    local protectionPartX = 150
    local protectionBiteX = 510
    local protectionScratchX = 650
    local protectionHeaderY = contentTop + 8

    local protectionPartHeader = ISLabel:new(protectionPartX, protectionHeaderY, 18, "Parte", 1.0, 1.0, 1.0, 1.0, UIFont.Small, true)
    protectionPartHeader:initialise()
    addProtection(protectionPartHeader)
    local protectionBiteHeader = ISLabel:new(protectionBiteX, protectionHeaderY, 18, "Mordida", 1.0, 1.0, 1.0, 1.0, UIFont.Small, true)
    protectionBiteHeader:initialise()
    addProtection(protectionBiteHeader)
    local protectionScratchHeader = ISLabel:new(protectionScratchX, protectionHeaderY, 18, "Arranhao", 1.0, 1.0, 1.0, 1.0, UIFont.Small, true)
    protectionScratchHeader:initialise()
    addProtection(protectionScratchHeader)

    for index, partName in ipairs(PROTECTION_PARTS) do
        local rowY = protectionHeaderY + 26 + ((index - 1) * 21)
        local partLabel = ISLabel:new(protectionPartX, rowY, 18, partName, 1.0, 1.0, 1.0, 1.0, UIFont.Small, true)
        partLabel:initialise()
        addProtection(partLabel)

        local biteLabel = ISLabel:new(protectionBiteX, rowY, 18, "0%", 1.0, 0.12, 0.12, 1.0, UIFont.Small, true)
        biteLabel:initialise()
        addProtection(biteLabel)

        local scratchLabel = ISLabel:new(protectionScratchX, rowY, 18, "0%", 1.0, 0.12, 0.12, 1.0, UIFont.Small, true)
        scratchLabel:initialise()
        addProtection(scratchLabel)

        self.protectionRows[#self.protectionRows + 1] = {
            index = index - 1,
            bite = biteLabel,
            scratch = scratchLabel
        }
    end

    -- ===== ABA TEMPERATURA =====
    local function addTemp(widget)
        self:addChild(widget)
        table.insert(self.tempControls, widget)
    end
    local tx = 166
    local ty = contentTop + 12
    local tTitle = ISLabel:new(tx, ty, 18, "Temperatura do NPC", 0.96, 0.96, 0.98, 1.0, UIFont.Medium, true)
    tTitle:initialise()
    addTemp(tTitle)
    ty = ty + 30

    self.tempBodyLbl = ISLabel:new(tx, ty, 18, "", 0.35, 0.90, 0.45, 1.0, UIFont.Small, true)
    self.tempBodyLbl:initialise()
    addTemp(self.tempBodyLbl)
    ty = ty + 24

    self.tempAmbLbl = ISLabel:new(tx, ty, 18, "", 0.86, 0.88, 0.92, 1.0, UIFont.Small, true)
    self.tempAmbLbl:initialise()
    addTemp(self.tempAmbLbl)
    ty = ty + 24

    self.tempInsLbl = ISLabel:new(tx, ty, 18, "", 0.78, 0.84, 0.92, 1.0, UIFont.Small, true)
    self.tempInsLbl:initialise()
    addTemp(self.tempInsLbl)
    ty = ty + 28

    self.tempStatusLbl = ISLabel:new(tx, ty, 18, "", 0.35, 0.90, 0.45, 1.0, UIFont.Small, true)
    self.tempStatusLbl:initialise()
    addTemp(self.tempStatusLbl)
    ty = ty + 24

    self.tempPenaltyLbl = ISLabel:new(tx, ty, 18, "", 0.90, 0.80, 0.56, 1.0, UIFont.Small, true)
    self.tempPenaltyLbl:initialise()
    addTemp(self.tempPenaltyLbl)
    ty = ty + 36

    local tNote = ISLabel:new(tx, ty, 16, "Sem roupas = sem isolamento termico.", 0.65, 0.70, 0.78, 1.0, UIFont.Small, true)
    tNote:initialise()
    addTemp(tNote)

    -- ===== ABA MAPA (multiplos mapas estilizados em memoria com graficos do jogo) =====
    local function addMapCtrl(widget)
        self:addChild(widget)
        table.insert(self.mapControls, widget)
    end
    self.mapMode = self.mapMode or "combined"
    self.mapModeButtons = {}
    local modes = (LivingNpcMapPrint and LivingNpcMapPrint.MAP_MODES) or {
        { id = "combined", label = "Combinado" },
        { id = "render",   label = "Renderizacao" },
        { id = "zombies",  label = "Zumbis" },
        { id = "items",    label = "Itens" },
    }
    for _, m in ipairs(modes) do
        local mId = m.id
        local mBtn = ISButton:new(pad, contentTop, 100, 22, m.label, self, function()
            self:setMapMode(mId)
        end)
        mBtn:initialise()
        mBtn:instantiate()
        addMapCtrl(mBtn)
        self.mapModeButtons[mId] = mBtn
    end

    local defRes = (self.npcId and type(LivingWorldNPC.getNpcMapResolution) == "function")
        and LivingWorldNPC.getNpcMapResolution(self.npcId)
        or ((LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RESOLUTION) or 1024)
    local defRad = (self.npcId and type(LivingWorldNPC.getNpcMapRadius) == "function")
        and LivingWorldNPC.getNpcMapRadius(self.npcId)
        or ((LivingNpcMapPrint and LivingNpcMapPrint.DEFAULT_RADIUS) or 14)

    self.mapResLbl = ISLabel:new(pad, contentTop + 31, 18, "Resolucao:", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.mapResLbl:initialise()
    addMapCtrl(self.mapResLbl)

    self.mapResEntry = ISTextEntryBox:new(tostring(defRes), pad + 78, contentTop + 28, 54, 22)
    self.mapResEntry:initialise()
    self.mapResEntry:instantiate()
    self.mapResEntry:setOnlyNumbers(true)
    self.mapResEntry.onCommandEntered = function()
        self:refreshMapTab(true)
    end
    addMapCtrl(self.mapResEntry)

    self.mapRadiusLbl = ISLabel:new(pad + 146, contentTop + 31, 18, "Raio (blocos):", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.mapRadiusLbl:initialise()
    addMapCtrl(self.mapRadiusLbl)

    self.mapRadiusEntry = ISTextEntryBox:new(tostring(defRad), pad + 244, contentTop + 28, 46, 22)
    self.mapRadiusEntry:initialise()
    self.mapRadiusEntry:instantiate()
    self.mapRadiusEntry:setOnlyNumbers(true)
    self.mapRadiusEntry.onCommandEntered = function()
        self:refreshMapTab(true)
    end
    addMapCtrl(self.mapRadiusEntry)

    self.mapCanvas = MapCanvasPanel:new(pad, contentTop + 56, 460, 460)
    self.mapCanvas:initialise()
    self.mapCanvas:instantiate()
    addMapCtrl(self.mapCanvas)

    self.mapCaptureBtn = ISButton:new(self.width - pad - 120, contentTop + 28, 120, 22, "Tirar Print", self, function()
        self:refreshMapTab(true)
    end)
    self.mapCaptureBtn:initialise()
    self.mapCaptureBtn:instantiate()
    self.mapCaptureBtn.backgroundColor = { r = 0.12, g = 0.36, b = 0.58, a = 0.96 }
    self.mapCaptureBtn.borderColor = { r = 0.42, g = 0.78, b = 0.98, a = 1.0 }
    addMapCtrl(self.mapCaptureBtn)

    self.mapCopyBtn = ISButton:new(pad, contentTop + 28, 128, 22, "Copiar textura", self, function()
        self:copyMapTexture()
    end)
    self.mapCopyBtn:initialise()
    self.mapCopyBtn:instantiate()
    addMapCtrl(self.mapCopyBtn)

    self.mapCopyStatus = ISLabel:new(pad, contentTop + 84, 18, "", 0.86, 0.90, 0.96, 1.0, UIFont.Small, true)
    self.mapCopyStatus:initialise()
    addMapCtrl(self.mapCopyStatus)

    self.mapTelemetryBtn = ISButton:new(pad, contentTop + 500, 164, 22, "Gerar Telemetria", self, function()
        self:onGenerateWorldTelemetry()
    end)
    self.mapTelemetryBtn:initialise()
    self.mapTelemetryBtn:instantiate()
    self.mapTelemetryBtn.backgroundColor = { r = 0.12, g = 0.36, b = 0.58, a = 0.96 }
    self.mapTelemetryBtn.borderColor = { r = 0.42, g = 0.78, b = 0.98, a = 1.0 }
    addMapCtrl(self.mapTelemetryBtn)

    self.mapTelemetryPanel = TelemetryTextPanel:new(pad, contentTop + 528, self.width - pad * 2, 82)
    self.mapTelemetryPanel:initialise()
    self.mapTelemetryPanel:instantiate()
    addMapCtrl(self.mapTelemetryPanel)

    self:layoutBottomButtons(self.width, self.height)
    self:refreshStatusLabels()
    self:switchTab("info")
end

function DetailsWindow:onImmortalToggle(index, selected)
    LivingWorldNPC.setNpcImmortal(self.npcId, selected == true)
end

function DetailsWindow:onImmuneToggle(index, selected)
    if type(LivingWorldNPC.setNpcImmune) == "function" then
        LivingWorldNPC.setNpcImmune(self.npcId, selected == true)
    end
end

function DetailsWindow:onCombatToggle(index, selected)
    local enabled = (selected == true)
    LivingWorldNPC.setNpcCombatEnabled(self.npcId, enabled)
    if (not enabled) and self:getActiveActionId() == "aggressive_zombies" then
        if type(LivingWorldNPC.setNpcAction) == "function" then
            LivingWorldNPC.setNpcAction(self.npcId, "none")
        else
            local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
            if s then
                s.aggressiveZombies = false
                s.activeAction = "none"
                LivingSurvivorData.syncToSave(s)
            end
        end
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onEatToCureToggle(index, selected)
    LivingWorldNPC.setNpcEatToCureEnabled(self.npcId, selected == true)
end

function DetailsWindow:onRealHungryToggle(index, selected)
    if type(LivingWorldNPC.setRealHungryEnabled) == "function" then
        LivingWorldNPC.setRealHungryEnabled(selected == true)
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onRealThirstToggle(index, selected)
    if type(LivingWorldNPC.setRealThirstEnabled) == "function" then
        LivingWorldNPC.setRealThirstEnabled(selected == true)
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onNpcConsumptionToggle(index, selected, actionId)
    local survivor = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if not survivor then return end
    local enabled = selected == true
    local field = actionId == "drink" and "allowNpcDrinking" or "allowNpcEating"
    local activityId = actionId == "drink" and "drink" or "eat"
    survivor[field] = enabled
    LivingSurvivorData.syncToSave(survivor)
    if not enabled and self:getActiveActionId() == activityId and type(LivingWorldNPC.setNpcAction) == "function" then
        LivingWorldNPC.setNpcAction(self.npcId, "none", { silent = true })
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onForceDialogue()
    if not LivingNpcSocial or type(LivingNpcSocial.startRandomConversation) ~= "function" then
        notifyActionBlocked(self.npcId, "O sistema de conversas NPC est" .. C_a_acute .. " indispon" .. C_i_acute .. "vel.")
        return false
    end
    local callOk, ok, result = pcall(LivingNpcSocial.startRandomConversation, self.npcId)
    if not callOk then
        notifyActionBlocked(self.npcId, "Falha ao iniciar a conversa: " .. tostring(ok))
        return false
    end
    if not ok then
        notifyActionBlocked(self.npcId, tostring(result or ("N" .. C_a_tilde .. "o foi poss" .. C_i_acute .. "vel iniciar a conversa.")))
        return false
    end
    local defaultTarget = "alvo aleat" .. C_o_acute .. "rio"
    local targetName = type(result) == "table" and tostring(result.targetName or defaultTarget) or defaultTarget
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if player and type(player.Say) == "function" then
        pcall(player.Say, player, "Solicitei ao NPC uma conversa com " .. targetName .. ".")
    end
    return true
end

function DetailsWindow:onBreakEquipmentToggle(index, selected)
    if type(LivingWorldNPC.setNpcBreakEquipmentEnabled) == "function" then
        LivingWorldNPC.setNpcBreakEquipmentEnabled(self.npcId, selected == true)
    end
end

function DetailsWindow:onActionRadioToggle(index, selected, actionId)
    if type(actionId) ~= "string" then return end
    if selected ~= true then
        if self.actionBoxes and self.actionBoxes[actionId] then
            self.actionBoxes[actionId]:setSelected(1, true)
        end
        self:refreshStatusLabels()
        return
    end
    self:applyNpcAction(actionId)
end

function DetailsWindow:onScavengeFocusChange(combo)
    local targetCombo = combo
    if not targetCombo and self.activityControls and self.activityControls.scavenge then
        targetCombo = self.activityControls.scavenge.focusCombo
    end
    if not targetCombo or not targetCombo.options then return end
    local opt = targetCombo.options[targetCombo.selected]
    if opt and opt.data ~= nil and type(LivingWorldNPC.setNpcActivityParams) == "function" then
        LivingWorldNPC.setNpcActivityParams(self.npcId, "scavenge", { focusCategory = tostring(opt.data) })
    end
end

function DetailsWindow:onExerciseOptionToggle(index, selected, exerciseType)
    if type(exerciseType) ~= "string" then return end
    if type(LivingWorldNPC.setNpcActivityParams) ~= "function" then return end
    if selected ~= true then
        self:refreshStatusLabels()
        return
    end

    local controls = self.activityControls and self.activityControls.exercise or nil
    local params = { exerciseType = exerciseType }
    if controls and controls.params and controls.params.durationSec then
        params.durationSec = controls.params.durationSec:getText()
    end

    local config = (type(LivingWorldNPC.getNpcActivityConfig) == "function")
        and LivingWorldNPC.getNpcActivityConfig(self.npcId, "exercise")
        or nil
    local currentExerciseType = tostring(config and config.params and config.params.exerciseType or "squats")
    local wasActive = (self:getActiveActionId() == "exercise")
    if wasActive and currentExerciseType ~= exerciseType and type(LivingWorldNPC.setNpcActivityEnabled) == "function" then
        LivingWorldNPC.setNpcActivityEnabled(self.npcId, "exercise", false)
    end
    LivingWorldNPC.setNpcActivityParams(self.npcId, "exercise", params)
    if type(LivingWorldNPC.setNpcAction) == "function" then
        LivingWorldNPC.setNpcAction(self.npcId, "exercise")
    elseif type(LivingWorldNPC.setNpcActivityEnabled) == "function" then
        LivingWorldNPC.setNpcActivityEnabled(self.npcId, "exercise", true)
    else
        self:applyNpcAction("exercise")
        return
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onDanceOptionToggle(index, selected, danceType)
    if type(danceType) ~= "string" or selected ~= true then return end
    local validDanceTypes = {
        hiphop = true, gangnam = true, thriller = true, snake = true,
        headspin = true, breakdance_freeze = true, twerk = true,
        breakdance_1990 = true, flair = true, flying_kick = true, hurricane_kick = true
    }
    if not validDanceTypes[danceType] then return end
    local controls = self.activityControls and self.activityControls.dance or nil
    local params = { danceType = danceType }
    if controls and controls.params and controls.params.durationSec then
        params.durationSec = controls.params.durationSec:getText()
    end
    if type(LivingWorldNPC.setNpcActivityParams) == "function" then
        LivingWorldNPC.setNpcActivityParams(self.npcId, "dance", params)
    end
    local activityState = LivingWorldNPC.aiState and LivingWorldNPC.aiState[self.npcId] or nil
    if activityState and activityState.npcActivityId == "dance"
        and type(LivingWorldNPC.stopNpcActivity) == "function" then
        -- The activity runner resolves its bump animation only when dance starts.
        -- Restart it so the newly selected style takes effect immediately.
        LivingWorldNPC.stopNpcActivity(self.npcId, activityState)
    end
    if type(LivingWorldNPC.setNpcAction) == "function" then
        LivingWorldNPC.setNpcAction(self.npcId, "dance")
    else
        self:applyNpcAction("dance")
    end
    self:refreshStatusLabels()
end

function DetailsWindow:onSaveAll(silent)
    local chase = self.chaseRadiusEntry and LivingWorldNPC.setNpcChaseSafeRadius(self.npcId, self.chaseRadiusEntry:getText()) or LivingWorldNPC.getNpcChaseSafeRadius(self.npcId)
    local idle = self.idleRadiusEntry and LivingWorldNPC.setNpcIdleSafeRadius(self.npcId, self.idleRadiusEntry:getText()) or LivingWorldNPC.getNpcIdleSafeRadius(self.npcId)
    local wander = self.wanderRadiusEntry and LivingWorldNPC.setNpcWanderRadius(self.npcId, self.wanderRadiusEntry:getText()) or LivingWorldNPC.getNpcWanderRadius(self.npcId)
    local restR = self.restRadiusEntry and LivingWorldNPC.setNpcRestRadius(self.npcId, self.restRadiusEntry:getText()) or LivingWorldNPC.getNpcRestRadius(self.npcId)
    local zChance = self.zombieSwitchEntry and LivingWorldNPC.setZombieChangeTargetChance(self.npcId, self.zombieSwitchEntry:getText()) or LivingWorldNPC.getZombieChangeTargetChance(self.npcId)
    local engageR = self.engageRadiusEntry and LivingWorldNPC.setEngageZombiesRadiusWhenOutnumbered(self.npcId, self.engageRadiusEntry:getText()) or LivingWorldNPC.getEngageZombiesRadiusWhenOutnumbered(self.npcId)
    if self.mapResEntry and type(LivingWorldNPC.setNpcMapResolution) == "function" then
        LivingWorldNPC.setNpcMapResolution(self.npcId, self.mapResEntry:getText())
    end
    if self.mapRadiusEntry and type(LivingWorldNPC.setNpcMapRadius) == "function" then
        LivingWorldNPC.setNpcMapRadius(self.npcId, self.mapRadiusEntry:getText())
    end

    local s = LivingSurvivorData.getOrCreateSurvivor(self.npcId)
    if s then
        if self.trustSlider then
            s.trustScore = math.max(0.0, math.min(1.0, tonumber(self.trustSlider.value) or s.trustScore or 0.5))
        end
        if self.friendSlider then
            s.friendshipScore = math.max(0.0, math.min(1.0, tonumber(self.friendSlider.value) or s.friendshipScore or 0.5))
        end
        if self.romanceSlider then
            s.romanceScore = ((tonumber(s.age) or 30) < 18) and 0.0
                or math.max(0.0, math.min(1.0, tonumber(self.romanceSlider.value) or s.romanceScore or 0.0))
        end

        if self.eatToCureBox then s.eatToCure = (self.eatToCureBox:isSelected(1) == true) end
        if self.allowNpcEatingBox then s.allowNpcEating = (self.allowNpcEatingBox:isSelected(1) == true) end
        if self.allowNpcDrinkingBox then s.allowNpcDrinking = (self.allowNpcDrinkingBox:isSelected(1) == true) end
        if self.immortalBox then
            s.immortal = (self.immortalBox:isSelected(1) == true)
            if LivingWorldNPC.immortalState then
                LivingWorldNPC.immortalState[self.npcId] = s.immortal
            end
        end
        if self.immuneBox then
            s.immune = (self.immuneBox:isSelected(1) == true)
            if LivingWorldNPC.immuneState then
                LivingWorldNPC.immuneState[self.npcId] = s.immune
            end
        end
        if self.breakEquipmentBox then s.enableBreakEquipment = (self.breakEquipmentBox:isSelected(1) == true) end

        local wantCombat = self:isCombatToggleEnabled()
        if type(LivingWorldNPC.setNpcCombatEnabled) == "function" then
            if (s.combatEnabled ~= false) ~= wantCombat then
                LivingWorldNPC.setNpcCombatEnabled(self.npcId, wantCombat)
            end
        else
            s.combatEnabled = wantCombat
        end

        if type(LivingWorldNPC.setNpcActivityParams) == "function" then
            for activityId in pairs(self.activityControls or {}) do
                self:syncActivityParams(activityId)
            end
        end

        local selectedAction = "none"
        for _, item in ipairs(ACTION_RADIO_ITEMS) do
            local box = self.actionBoxes and self.actionBoxes[item.id] or nil
            if box and box:isSelected(1) == true then
                selectedAction = item.id
                break
            end
        end
        if selectedAction == "aggressive_zombies" and not wantCombat then
            selectedAction = "none"
        end
        local currentAction = self:getActiveActionId()
        if selectedAction ~= currentAction then
            self:applyNpcAction(selectedAction)
        elseif selectedAction == "aggressive_zombies" then
            local canRun, blockReason = self:canActivateAggressiveZombies()
            if not canRun then
                notifyActionBlocked(self.npcId, blockReason)
                self:applyNpcAction("none")
            end
        end

        local ch = LivingWorldNPC.findExistingCompanion(self.npcId)
        if ch and not ch:isDead() then
            s.worldPos = {
                x = tonumber(ch:getX()) or 0,
                y = tonumber(ch:getY()) or 0,
                z = math.floor((tonumber(ch:getZ()) or 0) + 0.5),
                active = true
            }
            if type(LivingWorldNPC.saveNpcInventory) == "function" then
                LivingWorldNPC.saveNpcInventory(ch, self.npcId)
            end
        end
        LivingSurvivorData.markLocalStatusEdit(self.npcId)
        if type(LivingSurvivorData.refreshEnumLabels) == "function" then
            LivingSurvivorData.refreshEnumLabels(s, true)
        end
        LivingSurvivorData.syncToSave(s)
        LivingBridgeClient.sendStatusUpdate(self.npcId, s.trustScore, s.friendshipScore, s.romanceScore)
    end

    self:refreshStatusLabels(false, true)
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if not silent and player and type(player.Say) == "function" then
        pcall(player.Say, player, string.format("NPC salvo (fuga=%dm | calma=%dm | vagar=%dm | descanso=%dm | troca=%d%% | engaj=%sm).", chase, idle, wander, restR, math.floor(zChance * 100 + 0.5), formatRadiusNumber(engageR)))
    end
end

function DetailsWindow:onSaveWanderRadius()
    return self:onSaveAll()
end

function DetailsWindow:close()
    self:hideSkillTooltip()
    for _, box in pairs(self.actionBoxes or {}) do
        if box and box.tooltipUI and box.tooltipUI:getIsVisible() then
            pcall(function()
                box.tooltipUI:setVisible(false)
                box.tooltipUI:removeFromUIManager()
            end)
        end
    end
    self:setVisible(false)
    self:removeFromUIManager()
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if self.npcId and LivingNpcDetailsUI.windows[self.npcId] == self then
        LivingNpcDetailsUI.windows[self.npcId] = nil
    end
    local nextWin = nil
    for _, w in pairs(LivingNpcDetailsUI.windows) do
        nextWin = w
        break
    end
    if LivingNpcDetailsUI.window == self then
        LivingNpcDetailsUI.window = nextWin
    end
    if not nextWin then
        LivingNpcDetailsUI.releaseCursorGuard()
        if LivingNpcDetailsUI._relockViewpointOnClose then
            LivingNpcDetailsUI._relockViewpointOnClose = nil
            local qol = rawget(_G, "ViewpointQOL")
            if type(qol) == "table" and type(qol.lockMouse) == "function" then
                pcall(qol.lockMouse)
            end
        end
    end
end

function DetailsWindow:new(x, y, width, height, npcId)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.npcId = npcId
    local s = LivingSurvivorData.getOrCreateSurvivor(npcId)
    local winNick = (s and type(s.nickname) == "string" and s.nickname ~= "") and (" [" .. s.nickname .. "]") or ""
    o.title = "Inspecionar NPC - " .. tostring((s and s.fullname) or "Sobrevivente") .. winNick
    o.resizable = false
    o.pin = true
    o.backgroundColor = { r = 0.0, g = 0.0, b = 0.0, a = 0.96 }
    return o
end

function DetailsWindow:isDraggingStatusSlider()
    return (self.trustSlider and self.trustSlider.dragging == true)
        or (self.friendSlider and self.friendSlider.dragging == true)
        or (self.romanceSlider and self.romanceSlider.dragging == true)
end

function LivingNpcDetailsUI.isDraggingNpc(npcId)
    if not npcId or not LivingNpcDetailsUI.windows then return false end
    local win = LivingNpcDetailsUI.windows[npcId]
    return win and win:isVisible() and win:isDraggingStatusSlider()
end

function LivingNpcDetailsUI.refreshPanicIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win and win:isVisible() and type(win.refreshPanicWidgets) == "function" then
            win:refreshPanicWidgets()
        end
        return
    end
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() and type(win.refreshPanicWidgets) == "function" then
            win:refreshPanicWidgets()
        end
    end
end

function LivingNpcDetailsUI.refreshIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win and win:isVisible() then
            win:refreshStatusLabels()
        end
        return
    end
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() then
            win:refreshStatusLabels()
        end
    end
end

function LivingNpcDetailsUI.closeIfOpen(npcId)
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}
    if npcId then
        local win = LivingNpcDetailsUI.windows[npcId]
        if win then
            pcall(function() win:close() end)
        end
        return
    end
    local snapshot = {}
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        table.insert(snapshot, win)
    end
    for _, win in ipairs(snapshot) do
        pcall(function() win:close() end)
    end
end

-- Marcador invisivel registrado no UIManager enquanto a janela do NPC esta aberta.
-- Mods de camera em 1a/3a pessoa (ex.: Viewpoint) verificam UIElement.Type em GamePopups
-- para liberar o cursor do mouse e pausar o giro da camera sem alterar o Type real da janela.
function LivingNpcDetailsUI.acquireCursorGuard()
    if LivingNpcDetailsUI._cursorGuard then
        pcall(function() LivingNpcDetailsUI._cursorGuard:setVisible(true) end)
        return
    end
    local guard = ISPanel:new(0, 0, 0, 0)
    guard.Type = "ISCharacterInfoWindow"
    guard.background = false
    guard.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    guard.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    guard:initialise()
    guard:instantiate()
    guard:setVisible(true)
    guard:addToUIManager()
    LivingNpcDetailsUI._cursorGuard = guard
    local qol = rawget(_G, "ViewpointQOL")
    if type(qol) == "table" and type(qol.isViewpointActive) == "function" then
        local okAct, act = pcall(qol.isViewpointActive)
        if okAct and act == true then
            local wasCaptured = true
            if type(qol.isLookCaptured) == "function" then
                local okCap, cap = pcall(qol.isLookCaptured)
                if okCap then wasCaptured = (cap == true) end
            end
            if wasCaptured then
                LivingNpcDetailsUI._relockViewpointOnClose = true
            end
            if type(qol.unlockMouse) == "function" then
                pcall(qol.unlockMouse)
            end
        end
    end
end

function LivingNpcDetailsUI.releaseCursorGuard()
    local guard = LivingNpcDetailsUI._cursorGuard
    LivingNpcDetailsUI._cursorGuard = nil
    if guard then
        pcall(function()
            guard:setVisible(false)
            guard:removeFromUIManager()
        end)
    end
end

function LivingNpcDetailsUI.open(npcId)
    if not npcId then return end
    LivingNpcDetailsUI.windows = LivingNpcDetailsUI.windows or {}

    local existing = LivingNpcDetailsUI.windows[npcId]
    if existing and existing:isVisible() then
        existing:refreshStatusLabels()
        LivingNpcDetailsUI.acquireCursorGuard()
        existing:bringToTop()
        LivingNpcDetailsUI.window = existing
        return existing
    end

    local openCount = 0
    for _, win in pairs(LivingNpcDetailsUI.windows) do
        if win and win:isVisible() then
            openCount = openCount + 1
        end
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local w = math.min(820, math.max(580, sw - 20))
    local h = math.min(636, math.max(460, sh - 20))
    local offset = (openCount % 6) * 28
    local x = math.max(10, math.min(sw - w - 10, math.floor((sw - w) / 2) + offset))
    local y = math.max(10, math.min(sh - h - 10, math.floor((sh - h) / 2) + offset))

    local win = DetailsWindow:new(x, y, w, h, npcId)
    win:initialise()
    win:addToUIManager()
    win:setVisible(true)
    LivingNpcDetailsUI.windows[npcId] = win
    LivingNpcDetailsUI.window = win
    LivingNpcDetailsUI.acquireCursorGuard()
    win:bringToTop()
    return win
end

return LivingNpcDetailsUI
