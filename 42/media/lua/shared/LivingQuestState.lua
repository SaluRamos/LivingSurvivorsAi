--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingQuestState.lua
    Descricao: Gerenciador da campanha narrativa de 2 Atos da Clementine (12 anos):
               - Ato I (Sem Spoilers): Interceptacao no Walkie-Talkie (102.2 MHz) e viagem ate
                        a casa distante da Clementine em Irvington (Sudoeste, ~20 km de Louisville).
               - Ato II (Na Casa -> Louisville): Clementine avisa que o pai ex-soldado do Exercito
                         deixou livros e fitas VHS no armario p/ treinar habilidades, revela que os
                         pais (Ed e Diana) estao presos no 27o andar do Edificio Bateman em Louisville,
                         e pede p/ deixa-la em seguranca (barricando portas/janelas e deixando os
                         armarios cheios de alimento e agua) antes da viagem ate Louisville!
--]]

require "LivingJSON"
require "LivingRoster"

LivingQuestState = LivingQuestState or {}
LivingQuestState.DEV_MODE = false
LivingQuestState.CUSTOM_ROSTER_MODE = true

function LivingPlayerSay(player, text)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or not text then return end
    local msg = LivingFixText(tostring(text))
    pcall(function()
        if type(p.Say) == "function" then
            p:Say(msg)
        end
    end)
end

-- Frequencia do par de Walkie-Talkies da Clementine: 102.2 MHz
LivingQuestState.CLEM_FREQUENCY = 102200
LivingQuestState.CLEM_FREQUENCY_TEXT = "102.2 MHz"
LivingQuestState.CLEM_PRESET_NAME = "Walkie-Talkie Clarice (102.2)"

-- Aliases de compatibilidade para modulos existentes
LivingQuestState.ELENA_FREQUENCY = LivingQuestState.CLEM_FREQUENCY
LivingQuestState.ELENA_FREQUENCY_TEXT = LivingQuestState.CLEM_FREQUENCY_TEXT
LivingQuestState.ELENA_PRESET_NAME = LivingQuestState.CLEM_PRESET_NAME

-- Chave limpa v2 (garante historico sem caracteres '?' antigos e sem spoilers na Etapa 1)
LivingQuestState.MODDATA_KEY = "LivingSurvivorsAI_Clem_v2"

-- ATO I: Casa distante onde a Clementine (12 anos) ficou sozinha no inicio do surto
-- Suburbio residencial arborizado de Irvington, extremo Sudoeste da Build 42 (~20 km de Louisville!)
LivingQuestState.CLEM_HOUSE = {
    name = "Casa da Clarice",
    fullName = ("Casa com Quintal Arborizado (Sub" .. string.char(250) .. "rbio de Irvington)"),
    city = "Irvington",
    x = 1978,
    y = 14382,
    z = 0,
    approachRadius = 95,
    rescueRadius = 8.5
}

-- ATO II: Saguao do Aeroporto de Louisville (Louisville International Airport Terminal Lobby)
-- Revelado APENAS na Etapa 2 quando o jogador chega na casa da Clementine!
LivingQuestState.SKYSCRAPER = {
    name = "Aeroporto de Louisville",
    fullName = ("Sagu" .. string.char(227) .. "o do Aeroporto Internacional de Louisville"),
    city = "Louisville",
    x = 15510,
    y = 2935,
    z = 0,
    displayFloor = 1,
    siegeRadius = 115,
    inspectRadius = 10.0
}
LivingQuestState.AIRPORT = LivingQuestState.SKYSCRAPER

-- Estagios da Campanha da Clementine + Ato III (Novos Sobreviventes graduais apos o resgate final)
LivingQuestState.STAGES = {
    STAGE_0_BROADCAST          = "STAGE_0_BROADCAST",          -- Aguardando interceptar SOS da Clem ou sintonizar 102.2 MHz
    STAGE_1_HOUSE_JOURNEY      = "STAGE_1_HOUSE_JOURNEY",      -- Contato na 102.2! Viagem ate Irvington (SEM saber de Louisville ainda!)
    STAGE_2_CLEM_RESCUED       = "STAGE_2_CLEM_RESCUED",       -- Chegou na casa! Livros/VHS do pai ex-soldado + Barricar/Abastecer + Revelacao dos pais em Louisville!
    STAGE_3_LOUISVILLE_SIEGE   = "STAGE_3_LOUISVILLE_SIEGE",   -- Jogador entrou no Edificio Bateman subindo os 27 andares (Clem segura no radio)
    STAGE_4_PARENTS_FOUND_DEAD = "STAGE_4_PARENTS_FOUND_DEAD", -- Jogador achou Ed e Diana MORTOS no 27o andar! Precisa avisar Clem pelo radio!
    STAGE_5_TOLD_CLEM_BY_RADIO = "STAGE_5_TOLD_CLEM_BY_RADIO", -- Jogador contou a verdade pelo radio 102.2 MHz! Precisa voltar vivo ate ela
    STAGE_6_GUARDIAN_BOND      = "STAGE_6_GUARDIAN_BOND"       -- Reencontro na casa da Clem apos achar os pais mortos -> Desbloqueia Ato III gradualmente!
}

LivingQuestState.GOVERNOR_FREQUENCY = 88400
LivingQuestState.GOVERNOR_FREQUENCY_TEXT = "88.4 MHz"
LivingQuestState.GOVERNOR_PRESET_NAME = "Canal 88.4 - O Comandante (HOSTIL)"

-- ATO III: Novos Sobreviventes de The Walking Dead (Aparecem AOS POUCOS somente apos STAGE_6_GUARDIAN_BOND!)
LivingQuestState.COMPANION_ORDER = {
    "survivor_kenny_01",
    "survivor_glenn_01",
    "survivor_maggie_01",
    "survivor_rick_01"
}

LivingQuestState.COMPANION_LOCATIONS = {
    survivor_kenny_01 = {
        id = "survivor_kenny_01",
        name = "Frank",
        role = "Veterano Militar / Armeiro",
        placeName = ("Delegacia de Pol" .. string.char(237) .. "cia de Rosewood"),
        city = "Rosewood",
        x = 8066,
        y = 11735,
        z = 0,
        approachRadius = 90,
        freq = 94800,
        freqText = "94.8 MHz",
        presetName = "Canal Frank (94.8)",
        unlockStep = 1
    },
    survivor_glenn_01 = {
        id = "survivor_glenn_01",
        name = "Daniel",
        role = ("Mec" .. string.char(226) .. "nico & Batedor"),
        placeName = ("Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside"),
        city = "Riverside",
        x = 6438,
        y = 5268,
        z = 0,
        approachRadius = 90,
        freq = 98600,
        freqText = "98.6 MHz",
        presetName = "Canal Daniel & Hannah (98.6)",
        unlockStep = 2,
        partnerId = "survivor_maggie_01"
    },
    survivor_maggie_01 = {
        id = "survivor_maggie_01",
        name = "Hannah",
        role = ("M" .. string.char(233) .. "dica de Campo"),
        placeName = ("Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside"),
        city = "Riverside",
        x = 6440,
        y = 5268,
        z = 0,
        approachRadius = 90,
        freq = 98600,
        freqText = "98.6 MHz",
        presetName = "Canal Daniel & Hannah (98.6)",
        unlockStep = 2,
        partnerId = "survivor_glenn_01"
    },
    survivor_rick_01 = {
        id = "survivor_rick_01",
        name = "Marcus Vance",
        role = "Mentor & Protetor (Ex-Xerife)",
        placeName = ("Delegacia de Pol" .. string.char(237) .. "cia de West Point"),
        city = "West Point",
        x = 11907,
        y = 6946,
        z = 0,
        approachRadius = 90,
        freq = 107400,
        freqText = "107.4 MHz",
        presetName = "Canal Marcus Vance (107.4)",
        unlockStep = 3
    }
}

-- Regioes das cidades da Build 42 para localizar o jogador em tempo real
LivingQuestState.TOWNS = {
    { id = "louisville",     label = "Louisville",     minX = 11700, maxX = 14699, minY = 900,   maxY = 3899 },
    { id = "valley_station", label = "Valley Station", minX = 11656, maxX = 14456, minY = 4631,  maxY = 7431 },
    { id = "west_point",     label = "West Point",     minX = 10181, maxX = 12981, minY = 5516,  maxY = 8316 },
    { id = "muldraugh",      label = "Muldraugh",      minX = 9631,  maxX = 12731, minY = 8175,  maxY = 11275 },
    { id = "rosewood",       label = "Rosewood",       minX = 7246,  maxX = 9646,  minY = 10356, maxY = 12756 },
    { id = "march_ridge",    label = "March Ridge",    minX = 8721,  maxX = 11121, minY = 11403, maxY = 13803 },
    { id = "riverside",      label = "Riverside",      minX = 4950,  maxX = 7650,  minY = 4318,  maxY = 7018 },
    { id = "fallas_lake",    label = "Fallas Lake",    minX = 6298,  maxX = 8398,  minY = 7321,  maxY = 9421 },
    { id = "brandenburg",    label = "Brandenburg",    minX = 1064,  maxX = 3564,  minY = 5003,  maxY = 7503 },
    { id = "echo_creek",     label = "Echo Creek",     minX = 3185,  maxX = 5285,  minY = 10019, maxY = 12119 },
    { id = "ekron",          label = "Ekron",          minX = -30,   maxX = 2070,  minY = 8788,  maxY = 10888 },
    { id = "irvington",      label = "Irvington",      minX = 1479,  maxX = 3979,  minY = 12547, maxY = 15047 }
}

LivingQuestState._fallbackData = nil

function LivingQuestState.getWorldHours()
    local hours = 0
    if type(getGameTime) == "function" then
        pcall(function()
            local gt = getGameTime()
            if gt and type(gt.getWorldAgeHours) == "function" then
                hours = tonumber(gt:getWorldAgeHours()) or 0
            end
        end)
    end
    return hours
end

local function createDefaultSafeHouseStatus()
    return {
        barricadedCount = 0,
        totalPlanks = 0,
        cabinetFood = 0,
        cabinetWater = 0,
        clemSafeIndoors = true,
        readyBarricades = false,
        readyCabinetSupplies = false,
        readySafeHouse = false
    }
end

local function createDefaultQuestData()
    return {
        version = 4,
        stage = LivingQuestState.STAGES.STAGE_0_BROADCAST,
        act3Step = 0,
        heardAutoAlert = false,
        lastAutoAlertHour = -999,
        lastProactiveCallHour = -999,
        dialogueCount = 0,
        preferredLanguage = "PT",
        playerName = "",
        playerNameKnown = false,
        proactiveCallIndex = 0,
        firstAlertHour = nil,
        firstContactHour = nil,
        extraSimulatedHours = 0,
        clemSpawnedInHouse = false,
        clemWasActiveInWorld = false,
        fatherCabinetStocked = false,
        announcedHouseArrival = false,
        clemHouseX = LivingQuestState.CLEM_HOUSE.x,
        clemHouseY = LivingQuestState.CLEM_HOUSE.y,
        clemHouseZ = LivingQuestState.CLEM_HOUSE.z,
        companionWorldPositions = {},
        parentsSceneSpawned = false,
        parentsBodyX = LivingQuestState.SKYSCRAPER.x,
        parentsBodyY = LivingQuestState.SKYSCRAPER.y,
        parentsBodyZ = LivingQuestState.SKYSCRAPER.z,
        parentsFoundDead = false,
        toldClemParentsDead = false,
        hasParentsLetter = false,
        letterDeliveredToClem = false,
        suppliesDelivered = {
            waterFood = false,
            medical = false
        },
        safeHouseStatus = createDefaultSafeHouseStatus(),
        savedTrust = 55,
        savedOrder = "Aguardando",
        savedHistory = nil,
        companionsData = {}
    }
end

function LivingQuestState.setPlayerName(name)
    if not name or type(name) ~= "string" then return end
    local clean = string.gsub(name, "[%c%z]", "")
    clean = string.match(clean, "^%s*(.-)%s*$") or ""
    if string.len(clean) > 0 then
        local data = LivingQuestState.getData()
        data.playerName = clean
        data.playerNameKnown = true
    end
end

function LivingQuestState.getData()
    local data = nil
    if type(ModData) == "table" and type(ModData.getOrCreate) == "function" then
        local ok, res = pcall(ModData.getOrCreate, LivingQuestState.MODDATA_KEY)
        if ok and type(res) == "table" then
            data = res
        end
    end

    if not data then
        if not LivingQuestState._fallbackData then
            LivingQuestState._fallbackData = createDefaultQuestData()
        end
        data = LivingQuestState._fallbackData
    end

    local def = createDefaultQuestData()
    for k, v in pairs(def) do
        if data[k] == nil then
            data[k] = v
        end
    end
    if type(data.suppliesDelivered) ~= "table" then
        data.suppliesDelivered = { waterFood = false, medical = false }
    end
    if type(data.companionWorldPositions) ~= "table" then
        data.companionWorldPositions = {}
    end
    if type(data.safeHouseStatus) ~= "table" then
        data.safeHouseStatus = createDefaultSafeHouseStatus()
    end
    if type(data.companionsData) ~= "table" then
        data.companionsData = {}
    end

    if data.stage == LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND and (tonumber(data.act3Step) or 0) < 1 then
        data.act3Step = 1
    end

    -- Migra coordenadas antigas do Edificio Bateman para o Saguao do Aeroporto de Louisville (Z=0)
    if tonumber(data.parentsBodyX) == 12786 or tonumber(data.parentsBodyZ) == 26 then
        data.parentsBodyX = LivingQuestState.SKYSCRAPER.x
        data.parentsBodyY = LivingQuestState.SKYSCRAPER.y
        data.parentsBodyZ = LivingQuestState.SKYSCRAPER.z
        if not data.parentsFoundDead then
            data.parentsSceneSpawned = false
        end
    end

    return data
end

function LivingQuestState.isMainCampaignSurvivor(survivor)
    if LivingQuestState.CUSTOM_ROSTER_MODE then return false end
    if not survivor or not survivor.id then return true end
    return survivor.id == "survivor_clementine_01" or survivor.id == "survivor_elena_01"
end

LivingQuestState.MIN_EXCHANGES_BEFORE_GOVERNOR = 4

function LivingQuestState.getClariceConversationExchanges()
    local data = LivingQuestState.getData()
    local savedCount = tonumber(data.claricePlayerExchanges) or 0
    local histCount = 0
    if LivingSurvivorData and LivingSurvivorData.Survivors then
        local clemS = LivingSurvivorData.Survivors["survivor_clementine_01"]
        if clemS and type(clemS.dialogueHistory) == "table" then
            for _, m in ipairs(clemS.dialogueHistory) do
                if m and m.isPlayer == true and not m.isSystemAlert then
                    histCount = histCount + 1
                end
            end
        end
    end
    return math.max(savedCount, histCount)
end

function LivingQuestState.recordClariceConversationExchange()
    local data = LivingQuestState.getData()
    data.claricePlayerExchanges = LivingQuestState.getClariceConversationExchanges() + 1
    return data.claricePlayerExchanges
end

function LivingQuestState.isGovernorUnlocked()
    local data = LivingQuestState.getData()
    if data.governorState and data.governorState.unlocked == true then
        return true
    end
    if LivingQuestState.isClemAloneInHouse(data.stage) then
        return false
    end
    return LivingQuestState.getClariceConversationExchanges() >= LivingQuestState.MIN_EXCHANGES_BEFORE_GOVERNOR
end

function LivingQuestState.getGovernorState()
    local data = LivingQuestState.getData()
    if type(data.governorState) ~= "table" then
        data.governorState = {
            unlocked = false,
            callIndex = 0,
            brushOffIndex = 0,
            lastContactHour = -999,
            radioCutUntilHour = -999
        }
    end
    return data.governorState
end

function LivingQuestState.canGovernorContactToday()
    local gs = LivingQuestState.getGovernorState()
    local curH = LivingQuestState.getWorldHours()
    local lastH = tonumber(gs.lastContactHour) or -999
    local cutUntil = tonumber(gs.radioCutUntilHour) or -999
    return (curH - lastH) >= 24.0 and curH >= cutUntil
end

function LivingQuestState.markGovernorContactAndCutRadio()
    local gs = LivingQuestState.getGovernorState()
    local curH = LivingQuestState.getWorldHours()
    gs.unlocked = true
    gs.lastContactHour = curH
    gs.radioCutUntilHour = curH + 24.0
    return gs
end

function LivingQuestState.getNextGovernorDailyThreat()
    local gs = LivingQuestState.getGovernorState()
    local threats = {
        ("Al" .. string.char(244) .. ", her" .. string.char(243) .. "i de Irvington... Achou mesmo que suas conversinhas na 102.2 MHz passavam despercebidas? Eu sou o Comandante. Essas terras t" .. string.char(234) .. "m dono, e voc" .. string.char(234) .. " e essa garota est" .. string.char(227) .. "o andando no meu territ" .. string.char(243) .. "rio."),
        ("Meus batedores viram o seu rastro na estrada hoje. Voc" .. string.char(234) .. "s n" .. string.char(227) .. "o passam de ratos correndo pelo meu quintal. Aproveite bem os suprimentos que voc" .. string.char(234) .. " est" .. string.char(225) .. " juntando... logo tudo isso vai ser meu."),
        ("A garotinha ainda est" .. string.char(225) .. " viva a" .. string.char(237) .. " com voc" .. string.char(234) .. "? Crian" .. string.char(231) .. "as n" .. string.char(227) .. "o duram muito nesse mundo... a menos que voc" .. string.char(234) .. " aprenda a se ajoelhar para o Comandante antes que eu v" .. string.char(225) .. " te buscar."),
        ("N" .. string.char(227) .. "o importa quantas janelas voc" .. string.char(234) .. " barricade ou quantas armas esconda na mochila. Quando meus homens aparecerem na sua porta, n" .. string.char(227) .. "o vai haver negocia" .. string.char(231, 227) .. "o."),
        ("S" .. string.char(243) .. " liguei o r" .. string.char(225) .. "dio pra lembrar que eu ainda estou te vigiando, idiota. Cada passo que voc" .. string.char(234) .. " d" .. string.char(225) .. " em Knox County te aproxima de mim. C" .. string.char(226) .. "mbio e desligo.")
    }
    gs.callIndex = (tonumber(gs.callIndex) or 0) + 1
    local idx = ((gs.callIndex - 1) % #threats) + 1
    return threats[idx], gs.callIndex
end

function LivingQuestState.getRandomGovernorBrushOff()
    local gs = LivingQuestState.getGovernorState()
    local lines = {
        ("N" .. string.char(227) .. "o quero falar agora."),
        ("Cale a boca, idiota."),
        ("Voc" .. string.char(234) .. " fala demais pra quem tem os dias contados. Desligando."),
        ("N" .. string.char(227) .. "o me interrompa. Quando eu quiser ouvir sua voz, vou estar apontando um rifle pra sua cara."),
        ("Cala essa boca e guarda seu f" .. string.char(244) .. "lego. Voc" .. string.char(234) .. " vai precisar dele."),
        ("Acha mesmo que eu perco meu tempo conversando com lixo no r" .. string.char(225) .. "dio? Some da minha frequ" .. string.char(234) .. "ncia.")
    }
    gs.brushOffIndex = (tonumber(gs.brushOffIndex) or 0) + 1
    local pick = (type(ZombRand) == "function" and (ZombRand(#lines) + 1)) or (((gs.brushOffIndex - 1) % #lines) + 1)
    return lines[pick]
end

function LivingQuestState.isCompanionUnlocked(survivorId)
    if not survivorId then return false end
    if LivingQuestState.CUSTOM_ROSTER_MODE then
        return LivingRoster and LivingRoster.getNpcById and LivingRoster.getNpcById(survivorId) ~= nil
    end
    if survivorId == "survivor_clementine_01" or survivorId == "survivor_elena_01" then
        return true
    end
    if survivorId == "survivor_governor_01" then
        return LivingQuestState.isGovernorUnlocked()
    end
    local data = LivingQuestState.getData()
    if data.stage ~= LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND then
        return false
    end
    local step = LivingQuestState.checkAct3Progression()
    local loc = LivingQuestState.COMPANION_LOCATIONS[survivorId]
    if not loc then return false end
    return step >= (loc.unlockStep or 1)
end

function LivingQuestState.getSurvivorRadioMeta(survivorId)
    if LivingQuestState.CUSTOM_ROSTER_MODE and LivingRoster then
        local npc = (survivorId and LivingRoster.getNpcById(survivorId)) or LivingRoster.getFirstNpc()
        if npc then
            return LivingRoster.getRadioMetaForNpc(npc)
        end
        return {
            id = survivorId or "custom_empty_01",
            name = "Sem NPC",
            shortBtnLabel = "100.1 --",
            freq = 100100,
            freqNumber = "100.1",
            freqText = "100.1 MHz",
            presetName = "Living Survivors"
        }
    end
    local sId = survivorId or "survivor_clementine_01"
    if sId == "survivor_elena_01" then sId = "survivor_clementine_01" end
    if sId == "survivor_clementine_01" then
        return {
            id = "survivor_clementine_01",
            name = "Clarice",
            shortBtnLabel = "102.2 Clarice",
            freq = LivingQuestState.CLEM_FREQUENCY,
            freqNumber = "102.2",
            freqText = LivingQuestState.CLEM_FREQUENCY_TEXT,
            presetName = LivingQuestState.CLEM_PRESET_NAME
        }
    end
    if sId == "survivor_governor_01" then
        return {
            id = "survivor_governor_01",
            name = "O Comandante",
            shortBtnLabel = "88.4 Cmdt.",
            freq = LivingQuestState.GOVERNOR_FREQUENCY,
            freqNumber = "88.4",
            freqText = LivingQuestState.GOVERNOR_FREQUENCY_TEXT,
            presetName = LivingQuestState.GOVERNOR_PRESET_NAME,
            isVillain = true
        }
    end
    local loc = LivingQuestState.COMPANION_LOCATIONS[sId]
    if loc then
        local fNum = string.gsub(loc.freqText or "102.2 MHz", "%s*MHz", "")
        local shortName = loc.name
        if sId == "survivor_glenn_01" then shortName = "Daniel"
        elseif sId == "survivor_maggie_01" then shortName = "Hannah"
        elseif sId == "survivor_rick_01" then shortName = "Marcus"
        elseif sId == "survivor_kenny_01" then shortName = "Frank" end
        return {
            id = sId,
            name = loc.name,
            shortBtnLabel = fNum .. " " .. shortName,
            freq = loc.freq,
            freqNumber = fNum,
            freqText = loc.freqText,
            presetName = loc.presetName
        }
    end
    return {
        id = sId,
        name = "Clarice",
        shortBtnLabel = "102.2 Clarice",
        freq = LivingQuestState.CLEM_FREQUENCY,
        freqNumber = "102.2",
        freqText = LivingQuestState.CLEM_FREQUENCY_TEXT,
        presetName = LivingQuestState.CLEM_PRESET_NAME
    }
end

-- Retorna as frequencias/personagens de radio dinamicamente do roster (no fork) ou da campanha
function LivingQuestState.getUnlockedRadioChannels()
    if LivingQuestState.CUSTOM_ROSTER_MODE and LivingRoster then
        local list = {}
        for _, npc in ipairs(LivingRoster.getNpcs(false)) do
            table.insert(list, LivingRoster.getRadioMetaForNpc(npc))
        end
        return list
    end
    local list = {
        LivingQuestState.getSurvivorRadioMeta("survivor_clementine_01")
    }
    if LivingQuestState.isGovernorUnlocked() then
        table.insert(list, LivingQuestState.getSurvivorRadioMeta("survivor_governor_01"))
    end
    for _, sId in ipairs(LivingQuestState.COMPANION_ORDER or {}) do
        if LivingQuestState.isCompanionUnlocked(sId) then
            table.insert(list, LivingQuestState.getSurvivorRadioMeta(sId))
        end
    end
    return list
end

function LivingQuestState.checkAct3Progression()
    local data = LivingQuestState.getData()
    if data.stage ~= LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND then
        return data.act3Step or 0
    end
    if (tonumber(data.act3Step) or 0) < 1 then
        data.act3Step = 1
    end
    local cd = data.companionsData or {}
    local kennyTrust = (cd["survivor_kenny_01"] and tonumber(cd["survivor_kenny_01"].savedTrust)) or 22
    local glennTrust = (cd["survivor_glenn_01"] and tonumber(cd["survivor_glenn_01"].savedTrust)) or 28
    local maggieTrust = (cd["survivor_maggie_01"] and tonumber(cd["survivor_maggie_01"].savedTrust)) or 28
    local rickTrust = (cd["survivor_rick_01"] and tonumber(cd["survivor_rick_01"].savedTrust)) or 25

    if data.act3Step == 1 and kennyTrust >= 60 then
        data.act3Step = 2
    end
    if data.act3Step == 2 and (glennTrust >= 60 or maggieTrust >= 60) then
        data.act3Step = 3
    end
    if data.act3Step == 3 and rickTrust >= 60 then
        data.act3Step = 4
    end
    return data.act3Step
end

function LivingQuestState.syncSurvivorToSave(survivor)
    if not survivor then return end
    local data = LivingQuestState.getData()
    local copy = {}
    if type(survivor.dialogueHistory) == "table" then
        local startIdx = math.max(1, #survivor.dialogueHistory - 26)
        for i = startIdx, #survivor.dialogueHistory do
            local m = survivor.dialogueHistory[i]
            if m then
                table.insert(copy, {
                    sender = m.sender,
                    isPlayer = m.isPlayer,
                    isSystemAlert = m.isSystemAlert == true,
                    text = m.text,
                    timestamp = m.timestamp or 0
                })
            end
        end
    end

    if LivingQuestState.isMainCampaignSurvivor(survivor) then
        if survivor.trust and type(survivor.trust.playerLevel) == "number" then
            data.savedTrust = survivor.trust.playerLevel
        end
        if survivor.state and type(survivor.state.currentOrder) == "string" then
            data.savedOrder = survivor.state.currentOrder
        end
        if type(survivor.needs) == "table" then
            data.savedNeeds = {
                hunger = tonumber(survivor.needs.hunger) or 45,
                thirst = tonumber(survivor.needs.thirst) or 40,
                fatigue = tonumber(survivor.needs.fatigue) or 35,
                health = tonumber(survivor.needs.health) or 92
            }
            data.needsInitialized = true
        end
        if type(survivor.savedInventory) == "table" then
            data.savedInventory = survivor.savedInventory
        end
        data.savedHistory = copy
    else
        local sId = survivor.id
        data.companionsData[sId] = data.companionsData[sId] or {}
        local rec = data.companionsData[sId]
        if survivor.trust and type(survivor.trust.playerLevel) == "number" then
            rec.savedTrust = survivor.trust.playerLevel
        end
        if type(survivor.trustScore) == "number" then
            rec.savedTrustScore = LivingRoster.normalizeScore(survivor.trustScore, 0.5)
        end
        if type(survivor.friendshipScore) == "number" then
            rec.savedFriendshipScore = LivingRoster.normalizeScore(survivor.friendshipScore, 0.5)
        end
        if type(survivor.romanceScore) == "number" then
            local age = tonumber(survivor.age) or 30
            rec.savedRomanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(survivor.romanceScore, 0.0)
        end
        if survivor.state and type(survivor.state.currentOrder) == "string" then
            rec.savedOrder = survivor.state.currentOrder
        end
        if type(survivor.needs) == "table" then
            rec.savedNeeds = {
                hunger = tonumber(survivor.needs.hunger) or 30,
                thirst = tonumber(survivor.needs.thirst) or 28,
                fatigue = tonumber(survivor.needs.fatigue) or 30,
                health = tonumber(survivor.needs.health) or 96
            }
        end
        if type(survivor.savedInventory) == "table" then
            rec.savedInventory = survivor.savedInventory
        end
        rec.savedHistory = copy

        -- Casal Glenn e Maggie compartilham confianca e ordem quando recrutados juntos!
        local loc = LivingQuestState.COMPANION_LOCATIONS[sId]
        if loc and loc.partnerId then
            local pId = loc.partnerId
            data.companionsData[pId] = data.companionsData[pId] or {}
            if rec.savedTrust then
                data.companionsData[pId].savedTrust = math.max(tonumber(data.companionsData[pId].savedTrust) or 28, rec.savedTrust)
            end
            if rec.savedTrust and rec.savedTrust >= 60 and rec.savedOrder then
                data.companionsData[pId].savedOrder = rec.savedOrder
            end
            if LivingSurvivorData and LivingSurvivorData.Survivors and LivingSurvivorData.Survivors[pId] then
                local partner = LivingSurvivorData.Survivors[pId]
                if partner.trust and rec.savedTrust then
                    partner.trust.playerLevel = math.max(partner.trust.playerLevel or 28, rec.savedTrust)
                end
                if partner.state and rec.savedTrust and rec.savedTrust >= 60 and rec.savedOrder then
                    partner.state.currentOrder = rec.savedOrder
                end
            end
        end

        LivingQuestState.checkAct3Progression()
    end
end

function LivingQuestState.restoreSurvivorFromSave(survivor)
    if not survivor then return end
    local data = LivingQuestState.getData()
    if LivingQuestState.isMainCampaignSurvivor(survivor) then
        if type(data.savedTrust) == "number" and survivor.trust then
            survivor.trust.playerLevel = data.savedTrust
        end
        if type(data.savedOrder) == "string" and survivor.state then
            survivor.state.currentOrder = data.savedOrder
        end
        if type(data.savedNeeds) == "table" then
            survivor.needs = survivor.needs or {}
            survivor.needs.hunger = tonumber(data.savedNeeds.hunger) or 45
            survivor.needs.thirst = tonumber(data.savedNeeds.thirst) or 40
            survivor.needs.fatigue = tonumber(data.savedNeeds.fatigue) or 35
            survivor.needs.health = tonumber(data.savedNeeds.health) or 92
        end
        if type(data.savedInventory) == "table" then
            survivor.savedInventory = data.savedInventory
        end
        if type(data.savedHistory) == "table" and #data.savedHistory > 0 then
            survivor.dialogueHistory = {}
            for _, m in ipairs(data.savedHistory) do
                table.insert(survivor.dialogueHistory, {
                    sender = LivingFixText(m.sender),
                    isPlayer = m.isPlayer,
                    isSystemAlert = m.isSystemAlert == true,
                    text = LivingFixText(m.text),
                    timestamp = m.timestamp or 0
                })
            end
        end
    else
        local sId = survivor.id
        local rec = data.companionsData and data.companionsData[sId] or nil
        if rec then
            if type(rec.savedTrust) == "number" and survivor.trust then
                survivor.trust.playerLevel = rec.savedTrust
            end
            if type(rec.savedTrustScore) == "number" then
                survivor.trustScore = LivingRoster.normalizeScore(rec.savedTrustScore, 0.5)
                if survivor.trust then
                    survivor.trust.playerLevel = math.floor(survivor.trustScore * 100 + 0.5)
                end
            end
            if type(rec.savedFriendshipScore) == "number" then
                survivor.friendshipScore = LivingRoster.normalizeScore(rec.savedFriendshipScore, 0.5)
            end
            if type(rec.savedRomanceScore) == "number" then
                local age = tonumber(survivor.age) or 30
                survivor.romanceScore = (age < 18) and 0.0 or LivingRoster.normalizeScore(rec.savedRomanceScore, 0.0)
            end
            if type(rec.savedOrder) == "string" and survivor.state then
                survivor.state.currentOrder = rec.savedOrder
            end
            if type(rec.savedNeeds) == "table" then
                survivor.needs = survivor.needs or {}
                survivor.needs.hunger = tonumber(rec.savedNeeds.hunger) or 30
                survivor.needs.thirst = tonumber(rec.savedNeeds.thirst) or 28
                survivor.needs.fatigue = tonumber(rec.savedNeeds.fatigue) or 30
                survivor.needs.health = tonumber(rec.savedNeeds.health) or 96
            end
            if type(rec.savedInventory) == "table" then
                survivor.savedInventory = rec.savedInventory
            end
            if type(rec.savedHistory) == "table" and #rec.savedHistory > 0 then
                survivor.dialogueHistory = {}
                for _, m in ipairs(rec.savedHistory) do
                    table.insert(survivor.dialogueHistory, {
                        sender = LivingFixText(m.sender),
                        isPlayer = m.isPlayer,
                        isSystemAlert = m.isSystemAlert == true,
                        text = LivingFixText(m.text),
                        timestamp = m.timestamp or 0
                    })
                end
            end
        end
    end
end

-- Retorna true enquanto a Clementine ainda nao foi encontrada presencialmente na casa em Irvington
function LivingQuestState.isClemAloneInHouse(stage)
    local st = stage or LivingQuestState.getData().stage
    return st == LivingQuestState.STAGES.STAGE_0_BROADCAST
        or st == LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY
end

function LivingQuestState.isRadioCampaignActive(stage)
    local st = stage or LivingQuestState.getData().stage
    return st ~= nil
end

function LivingQuestState.isTrappedStage(stage)
    local st = stage or LivingQuestState.getData().stage
    return st ~= LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND
end

function LivingQuestState.getTownAt(x, y)
    if not x or not y then return "Zona Rural de Knox" end
    for _, t in ipairs(LivingQuestState.TOWNS) do
        if x >= t.minX and x <= t.maxX and y >= t.minY and y <= t.maxY then
            return t.label
        end
    end
    return "Estradas de Knox County"
end

function LivingQuestState.getDistanceToClemHouse(player)
    if not player then return 99999, 99.9 end
    local data = LivingQuestState.getData()
    local hx = tonumber(data.clemHouseX) or LivingQuestState.CLEM_HOUSE.x
    local hy = tonumber(data.clemHouseY) or LivingQuestState.CLEM_HOUSE.y
    local dx = player:getX() - hx
    local dy = player:getY() - hy
    local distTiles = math.sqrt(dx * dx + dy * dy)
    local distKm = math.floor((distTiles / 1000) * 10 + 0.5) / 10
    return math.floor(distTiles), distKm
end

function LivingQuestState.getDistanceToSkyscraper(player)
    if not player then return 99999, 99.9 end
    local dx = player:getX() - LivingQuestState.SKYSCRAPER.x
    local dy = player:getY() - LivingQuestState.SKYSCRAPER.y
    local distTiles = math.sqrt(dx * dx + dy * dy)
    local distKm = math.floor((distTiles / 1000) * 10 + 0.5) / 10
    return math.floor(distTiles), distKm
end

-- Calcula estado de urgencia e bateria do walkie-talkie da Clementine (SEM spoilers de Louisville na Etapa 1!)
function LivingQuestState.getUrgencyInfo()
    local data = LivingQuestState.getData()
    local nowHours = LivingQuestState.getWorldHours() + (tonumber(data.extraSimulatedHours) or 0)
    local refHour = tonumber(data.firstContactHour) or tonumber(data.firstAlertHour) or nowHours
    local elapsedHours = math.max(0, nowHours - refHour)
    local elapsedDays = math.floor((elapsedHours / 24) * 10 + 0.5) / 10

    if not LivingQuestState.isClemAloneInHouse(data.stage) then
        local bat = (data.stage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE or data.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD) and 78 or 92
        local summary = ("Clarice est" .. string.char(225) .. " na casa em Irvington esperando voc" .. string.char(234) .. " deix" .. string.char(225) .. "-la segura (portas/janelas barricadas e arm" .. string.char(225) .. "rios cheios de alimento e " .. string.char(225) .. "gua), treinar com os livros/VHS do arm" .. string.char(225) .. "rio do pai ex-combatente e buscar seus pais (Guilherme (Gui) e Cristiane (Cris)) no 27" .. string.char(186) .. " andar do Edif" .. string.char(237) .. "cio Bateman em Louisville.")
        if data.toldClemParentsDead then
            summary = ("Clarice est" .. string.char(225) .. " de luto na casa segura ap" .. string.char(243) .. "s descobrir pelo r" .. string.char(225) .. "dio que seus pais (Guilherme (Gui) e Cristiane (Cris)) morreram no Edif" .. string.char(237) .. "cio Bateman, mas confia em voc" .. string.char(234) .. " para sobreviver.")
        elseif data.parentsFoundDead then
            summary = ("Clarice est" .. string.char(225) .. " aguardando ansiosa na frequ" .. string.char(234) .. "ncia 102.2 MHz sem saber que voc" .. string.char(234) .. " acabou de encontrar os pais dela mortos no 27" .. string.char(186) .. " andar!")
        end
        return {
            level = (data.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD) and "ALTA" or "ESTAVEL",
            days = elapsedDays,
            batteryPercent = bat,
            hunger = (data.suppliesDelivered.waterFood or (data.safeHouseStatus and data.safeHouseStatus.readyCabinetSupplies)) and 15 or 35,
            thirst = (data.suppliesDelivered.waterFood or (data.safeHouseStatus and data.safeHouseStatus.readyCabinetSupplies)) and 12 or 32,
            fatigue = 32,
            health = 96,
            summary = summary
        }
    end

    if elapsedDays < 7.0 then
        local bat = math.max(58, math.floor(88 - (elapsedDays * 4)))
        return {
            level = "MODERADA",
            days = elapsedDays,
            batteryPercent = bat,
            hunger = math.min(62, math.floor(38 + elapsedDays * 3)),
            thirst = math.min(58, math.floor(32 + elapsedDays * 3)),
            fatigue = 48,
            health = 92,
            summary = ("Escondida sozinha dentro de sua casa distante em Irvington (perto da casa na " .. string.char(225) .. "rvore no quintal), com pouca comida e segurando o walkie-talkie na 102.2 MHz esperando algu" .. string.char(233) .. "m vir salv" .. string.char(225) .. "-la.")
        }
    elseif elapsedDays < 16.0 then
        local bat = math.max(25, math.floor(58 - ((elapsedDays - 7) * 3.5)))
        return {
            level = "ALTA",
            days = elapsedDays,
            batteryPercent = bat,
            hunger = math.min(84, math.floor(62 + (elapsedDays - 7) * 2.2)),
            thirst = math.min(80, math.floor(58 + (elapsedDays - 7) * 2.2)),
            fatigue = 68,
            health = 78,
            summary = ("A comida da casa em Irvington acabou, a " .. string.char(225) .. "gua cortou e h" .. string.char(225) .. " monstros rondando o quintal perto da casa na " .. string.char(225) .. "rvore! Pilhas do walkie-talkie enfraquecendo.")
        }
    else
        local bat = math.max(10, math.floor(25 - ((elapsedDays - 16) * 1.5)))
        return {
            level = "CRITICA",
            days = elapsedDays,
            batteryPercent = bat,
            hunger = 90,
            thirst = 88,
            fatigue = 85,
            health = 58,
            summary = ("SITUA" .. string.char(199, 195) .. "O CR" .. string.char(205) .. "TICA EM IRVINGTON: Clarice est" .. string.char(225) .. " faminta, com sede, trancada no quarto da casa com monstros batendo na porta e as pilhas do walkie-talkie quase no fim!")
        }
    end
end

function LivingQuestState.applyUrgencyToSurvivor(survivor)
    if not survivor or not survivor.needs then return end
    local data = LivingQuestState.getData()
    -- Se as necessidades ja foram inicializadas ou salvas (vida, fome e sede reais dinamicas!), nao sobrescreve!
    if data.needsInitialized or type(data.savedNeeds) == "table" then
        return
    end
    local urg = LivingQuestState.getUrgencyInfo()
    local hasFood = (data.suppliesDelivered and data.suppliesDelivered.waterFood)
        or (data.safeHouseStatus and data.safeHouseStatus.readyCabinetSupplies)
    if hasFood then
        survivor.needs.hunger = 14
        survivor.needs.thirst = 12
        survivor.needs.health = 96
        survivor.needs.fatigue = 26
    else
        survivor.needs.hunger = urg.hunger or 45
        survivor.needs.thirst = urg.thirst or 40
        survivor.needs.health = urg.health or 90
        survivor.needs.fatigue = urg.fatigue or 45
    end
    data.needsInitialized = true
end

-- Auxiliar: verifica se um item conta como alimento ou agua valida (compativel com Build 42 FluidContainer!)
local function classifyFoodOrWaterItem(item)
    if not item then return false, false end
    local fullType = ""
    local cat = ""
    pcall(function()
        if type(item.getFullType) == "function" then fullType = tostring(item:getFullType() or "") end
        if type(item.getCategory) == "function" then cat = tostring(item:getCategory() or "") end
    end)
    local lowerType = string.lower(fullType)

    local hasWaterFluid = false
    local hasAnyFluid = false
    if type(item.getFluidContainer) == "function" then
        pcall(function()
            local fc = item:getFluidContainer()
            if fc and type(fc.isEmpty) == "function" and not fc:isEmpty() then
                hasAnyFluid = true
                if type(Fluid) == "table" and type(fc.isPureFluid) == "function" then
                    if Fluid.Water and fc:isPureFluid(Fluid.Water) then hasWaterFluid = true end
                    if Fluid.CarbonatedWater and fc:isPureFluid(Fluid.CarbonatedWater) then hasWaterFluid = true end
                end
            end
        end)
    end

    local isWater = hasWaterFluid
    if not isWater and type(item.isWaterSource) == "function" then
        pcall(function()
            if item:isWaterSource() then isWater = true end
        end)
    end
    if not isWater and hasAnyFluid and (string.find(lowerType, "water") or string.find(lowerType, "canteen") or string.find(lowerType, "bottle")) then
        isWater = true
    end
    if isWater then
        return false, true
    end

    if cat == "Food" then
        local rotten = false
        if type(item.isRotten) == "function" then
            pcall(function() if item:isRotten() then rotten = true end end)
        end
        if not rotten then
            return true, false
        end
    end

    return false, false
end

-- Auxiliar: inspeciona um item do inventario/carro do jogador e acumula contadores de preparacao
local function inspectPrepItem(item, counts)
    if not item then return end
    local fullType = ""
    local cat = ""
    local dispCat = ""

    pcall(function()
        if type(item.getFullType) == "function" then fullType = tostring(item:getFullType() or "") end
        if type(item.getCategory) == "function" then cat = tostring(item:getCategory() or "") end
        if type(item.getDisplayCategory) == "function" then dispCat = tostring(item:getDisplayCategory() or "") end
    end)

    local lowerType = string.lower(fullType)
    local lowerDisp = string.lower(dispCat)

    local isRanged = false
    if type(item.isRanged) == "function" then
        pcall(function() if item:isRanged() then isRanged = true end end)
    end
    if isRanged then
        counts.firearms = counts.firearms + 1
    elseif cat == "Weapon" and not string.find(lowerType, "pen") and not string.find(lowerType, "pencil") and not string.find(lowerType, "spoon") and not string.find(lowerType, "fork") then
        local maxDmg = 0
        if type(item.getMaxDamage) == "function" then
            pcall(function() maxDmg = tonumber(item:getMaxDamage()) or 0 end)
        end
        if maxDmg >= 0.45 then
            counts.meleeWeapons = counts.meleeWeapons + 1
        end
    end

    if string.find(lowerDisp, "ammo") or string.find(lowerType, "bullets") or string.find(lowerType, "shotgunshells") or string.find(lowerType, "ammo") or string.find(lowerType, "clip") then
        counts.ammoItems = counts.ammoItems + 1
    end

    local hasFluid = false
    local fluidIsPetrol = false
    local fluidIsAlcohol = false
    if type(item.getFluidContainer) == "function" then
        pcall(function()
            local fc = item:getFluidContainer()
            if fc and type(fc.isEmpty) == "function" and not fc:isEmpty() then
                hasFluid = true
                if type(Fluid) == "table" and type(fc.isPureFluid) == "function" then
                    if Fluid.Petrol and fc:isPureFluid(Fluid.Petrol) then fluidIsPetrol = true end
                    if Fluid.Alcohol and fc:isPureFluid(Fluid.Alcohol) then fluidIsAlcohol = true end
                end
            end
        end)
    end

    if fluidIsAlcohol or string.find(lowerType, "antibiotics") or string.find(lowerType, "disinfectant") or string.find(lowerType, "alcoholwipes") or string.find(lowerType, "alcoholdrink") then
        counts.antibioticsOrDisinfectant = counts.antibioticsOrDisinfectant + 1
        counts.medicalItems = counts.medicalItems + 1
    elseif string.find(lowerDisp, "firstaid") or string.find(lowerType, "bandage") or string.find(lowerType, "rippedsheets") or string.find(lowerType, "pills") or string.find(lowerType, "suture") then
        counts.medicalItems = counts.medicalItems + 1
    end

    local isFood, isWater = classifyFoodOrWaterItem(item)
    if isWater then
        counts.waterSources = counts.waterSources + 1
    elseif isFood then
        counts.foodItems = counts.foodItems + 1
    end

    if fluidIsPetrol or string.find(lowerType, "petrolcan") or string.find(lowerType, "jerrycan") or string.find(lowerType, "gascan") then
        local empty = string.find(lowerType, "empty") ~= nil
        if type(item.getFluidContainer) == "function" and not hasFluid and not fluidIsPetrol then
            empty = true
        end
        if not empty then
            counts.fuelCans = counts.fuelCans + 1
        else
            counts.emptyFuelCans = counts.emptyFuelCans + 1
        end
    elseif string.find(lowerType, "carkey") then
        counts.carKeys = counts.carKeys + 1
    end
end

local function collectJavaElements(collection)
    local out = {}
    if not collection then return out end
    if type(collection.toArray) == "function" then
        local ok, arr = pcall(collection.toArray, collection)
        if ok and arr then
            for _, elem in pairs(arr) do
                if elem ~= nil then
                    table.insert(out, elem)
                end
            end
            return out
        end
    end
    if type(collection.size) == "function" and type(collection.get) == "function" then
        local sz = tonumber(collection:size()) or 0
        for i = 0, sz - 1 do
            local elem = collection:get(i)
            if elem ~= nil then
                table.insert(out, elem)
            end
        end
    end
    return out
end

function LivingQuestState.countHostileZombiesNear(x, y, z, radiusXY, radiusZ)
    local count = 0
    if type(getCell) ~= "function" or not getCell() then return 0 end
    pcall(function()
        local zList = getCell():getZombieList()
        if not zList then return end
        local rXY = radiusXY or 18
        local rZ = radiusZ or 1
        for i = 0, zList:size() - 1 do
            local zb = zList:get(i)
            if zb and not zb:isDead() then
                local md = type(zb.getModData) == "function" and zb:getModData() or nil
                local isHumanNPC = md and (md.isLivingSurvivor == true or md.ProjectALifeOwned == true)
                if not isHumanNPC then
                    local dz = math.abs((zb:getZ() or 0) - (z or 0))
                    if dz <= rZ then
                        local dx = (zb:getX() or 0) - x
                        local dy = (zb:getY() or 0) - y
                        if (dx * dx + dy * dy) <= (rXY * rXY) then
                            count = count + 1
                        end
                    end
                end
            end
        end
    end)
    return count
end

-- Escaneia a SEGURANCA DA CASA DA CLEMENTINE em Irvington:
--   1. Portas e janelas barricadas (meta >= 3 aberturas barricadas);
--   2. Armarios/recipientes da casa cheios de alimento (>= 5) e agua (>= 2);
--   3. Clementine segura dentro da casa sem zumbis hostis encostados!
function LivingQuestState.scanClemSafeHouse(player, clemEntity)
    local data = LivingQuestState.getData()
    local saved = data.safeHouseStatus or createDefaultSafeHouseStatus()
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)

    if not p or type(getCell) ~= "function" or not getCell() then
        return saved
    end

    local distHouseTiles = LivingQuestState.getDistanceToClemHouse(p)
    if distHouseTiles > 55 then
        return saved
    end

    local cell = getCell()
    local hx = math.floor(tonumber(data.clemHouseX) or LivingQuestState.CLEM_HOUSE.x)
    local hy = math.floor(tonumber(data.clemHouseY) or LivingQuestState.CLEM_HOUSE.y)
    local hz = math.floor(tonumber(data.clemHouseZ) or 0)

    local centerSq = cell:getGridSquare(hx, hy, hz) or cell:getGridSquare(hx, hy, 0)
    if not centerSq then
        return saved
    end

    local targetBuilding = nil
    pcall(function()
        if type(centerSq.getBuilding) == "function" then
            targetBuilding = centerSq:getBuilding()
        end
    end)

    local barricadedCount = 0
    local totalPlanks = 0
    local cabinetFood = 0
    local cabinetWater = 0
    local seenBarricadeAbles = {}
    local seenContainers = {}

    local function countContainerItems(cont)
        if not cont or seenContainers[cont] then return end
        seenContainers[cont] = true
        if type(cont.getItems) ~= "function" then return end
        local items = cont:getItems()
        if not items or type(items.size) ~= "function" or type(items.get) ~= "function" then return end
        for idx = 0, items:size() - 1 do
            local it = items:get(idx)
            if it then
                local isF, isW = classifyFoodOrWaterItem(it)
                if isW then
                    cabinetWater = cabinetWater + 1
                elseif isF then
                    cabinetFood = cabinetFood + 1
                end
            end
        end
    end

    local function checkBarricadeObject(obj)
        if not obj or seenBarricadeAbles[obj] then return end
        local isBarrAble = (type(instanceof) == "function" and instanceof(obj, "BarricadeAble"))
            or (type(obj.getBarricadeOnSameSquare) == "function")
        if not isBarrAble then return end
        seenBarricadeAbles[obj] = true

        local planksHere = 0
        local metalHere = false
        local function inspectBar(bar)
            if not bar then return end
            if type(bar.getNumPlanks) == "function" then
                planksHere = planksHere + (tonumber(bar:getNumPlanks()) or 0)
            end
            if (type(bar.isMetal) == "function" and bar:isMetal() == true)
                    or (type(bar.isMetalBar) == "function" and bar:isMetalBar() == true) then
                metalHere = true
            end
        end

        if type(obj.getBarricadeOnSameSquare) == "function" then
            inspectBar(obj:getBarricadeOnSameSquare())
        end
        if type(obj.getBarricadeOnOppositeSquare) == "function" then
            inspectBar(obj:getBarricadeOnOppositeSquare())
        end

        if planksHere > 0 or metalHere then
            barricadedCount = barricadedCount + 1
            totalPlanks = totalPlanks + math.max(1, planksHere)
        end
    end

    pcall(function()
        for z = 0, 1 do
            for dx = -15, 15 do
                for dy = -15, 15 do
                    local sq = cell:getGridSquare(hx + dx, hy + dy, z)
                    if sq and type(sq.getObjects) == "function" then
                        local sqBld = type(sq.getBuilding) == "function" and sq:getBuilding() or nil
                        local sqRoom = type(sq.getRoom) == "function" and sq:getRoom() or nil
                        local isHouseInterior = false
                        if targetBuilding ~= nil then
                            isHouseInterior = (sqBld == targetBuilding)
                        else
                            isHouseInterior = (sqRoom ~= nil and math.abs(dx) <= 12 and math.abs(dy) <= 12)
                        end

                        -- Checa tambem 1 tile ao redor da parede externa (portas/janelas voltadas p/ Sul/Leste ficam no tile vizinho!)
                        local nearPerimeter = isHouseInterior
                        if not nearPerimeter and (math.abs(dx) <= 14 and math.abs(dy) <= 14) then
                            local sqW = cell:getGridSquare(hx + dx - 1, hy + dy, z)
                            local sqN = cell:getGridSquare(hx + dx, hy + dy - 1, z)
                            if (sqW and type(sqW.getBuilding) == "function" and targetBuilding and sqW:getBuilding() == targetBuilding)
                                    or (sqN and type(sqN.getBuilding) == "function" and targetBuilding and sqN:getBuilding() == targetBuilding)
                                    or (not targetBuilding and ((sqW and type(sqW.getRoom) == "function" and sqW:getRoom() ~= nil) or (sqN and type(sqN.getRoom) == "function" and sqN:getRoom() ~= nil))) then
                                nearPerimeter = true
                            end
                        end

                        if nearPerimeter then
                            local objs = sq:getObjects()
                            if objs and type(objs.size) == "function" and type(objs.get) == "function" then
                                for i = 0, objs:size() - 1 do
                                    local obj = objs:get(i)
                                    if obj then
                                        checkBarricadeObject(obj)
                                        if isHouseInterior then
                                            if type(obj.getContainerCount) == "function" and type(obj.getContainerByIndex) == "function" then
                                                local cc = tonumber(obj:getContainerCount()) or 0
                                                for ci = 0, cc - 1 do
                                                    countContainerItems(obj:getContainerByIndex(ci))
                                                end
                                            end
                                            if type(obj.getContainer) == "function" then
                                                countContainerItems(obj:getContainer())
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
    end)

    local zombiesNearHouse = LivingQuestState.countHostileZombiesNear(hx, hy, 0, 11, 1)
    local clemIndoors = true
    if clemEntity and not clemEntity:isDead() then
        pcall(function()
            local cSq = type(clemEntity.getSquare) == "function" and clemEntity:getSquare() or nil
            if cSq and type(cSq.getRoom) == "function" then
                clemIndoors = (cSq:getRoom() ~= nil)
            end
        end)
    end
    local clemSafeIndoors = clemIndoors and (zombiesNearHouse == 0)

    local updated = {
        barricadedCount = barricadedCount,
        totalPlanks = totalPlanks,
        cabinetFood = cabinetFood,
        cabinetWater = cabinetWater,
        clemSafeIndoors = clemSafeIndoors,
        readyBarricades = (barricadedCount >= 3),
        readyCabinetSupplies = (cabinetFood >= 5 and cabinetWater >= 2),
        readySafeHouse = (barricadedCount >= 3 and cabinetFood >= 5 and cabinetWater >= 2 and clemSafeIndoors)
    }

    data.safeHouseStatus = updated
    return updated
end

-- Escaneia HABILIDADES (Perks + Zumbis Mortos), CASA SEGURA DA CLEM e ARSENAL/SUPRIMENTOS do jogador!
function LivingQuestState.scanPlayerPreparation(player, clemEntity)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local counts = {
        zombieKills = 0,
        bestCombatSkill = 0,
        bestCombatSkillName = "Combate",
        aimingSkill = 0,
        carpentrySkill = 0,
        strengthSkill = 5,
        fitnessSkill = 5,
        firearms = 0,
        meleeWeapons = 0,
        ammoItems = 0,
        medicalItems = 0,
        antibioticsOrDisinfectant = 0,
        foodItems = 0,
        waterSources = 0,
        fuelCans = 0,
        emptyFuelCans = 0,
        carKeys = 0,
        hasNearbyVehicle = false,
        vehicleFuelPercent = 0
    }

    if not p then return counts end

    -- 1. Leitura real de Zumbis Abatidos e Niveis de Perks de Combate/Carpintaria na Build 42
    pcall(function()
        if type(p.getZombieKills) == "function" then
            counts.zombieKills = tonumber(p:getZombieKills()) or 0
        end

        if type(Perks) == "table" and type(p.getPerkLevel) == "function" then
            local weaponPerks = {
                { id = "Aiming",     label = "Mira" },
                { id = "Axe",        label = "Machado" },
                { id = "Blunt",      label = "Contundente Longo" },
                { id = "SmallBlunt", label = "Contundente Curto" },
                { id = "LongBlade",  label = ("L" .. string.char(226) .. "mina Longa") },
                { id = "SmallBlade", label = ("L" .. string.char(226) .. "mina Curta") },
                { id = "Spear",      label = ("Lan" .. string.char(231) .. "a") }
            }
            for _, wp in ipairs(weaponPerks) do
                local pk = Perks[wp.id]
                if pk ~= nil then
                    local lvl = tonumber(p:getPerkLevel(pk)) or 0
                    if wp.id == "Aiming" then
                        counts.aimingSkill = lvl
                    end
                    if lvl > counts.bestCombatSkill then
                        counts.bestCombatSkill = lvl
                        counts.bestCombatSkillName = wp.label
                    end
                end
            end

            if Perks.Woodwork ~= nil then
                counts.carpentrySkill = tonumber(p:getPerkLevel(Perks.Woodwork)) or 0
            end
            if Perks.Strength ~= nil then
                counts.strengthSkill = tonumber(p:getPerkLevel(Perks.Strength)) or 5
            end
            if Perks.Fitness ~= nil then
                counts.fitnessSkill = tonumber(p:getPerkLevel(Perks.Fitness)) or 5
            end
        end
    end)

    -- 2. Varre inventario principal e mochilas equipadas/carregadas
    if type(p.getInventory) == "function" then
        pcall(function()
            local inv = p:getInventory()
            if not inv or type(inv.getItems) ~= "function" then return end
            local items = inv:getItems()
            if not items or type(items.size) ~= "function" or type(items.get) ~= "function" then return end
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it then
                    inspectPrepItem(it, counts)
                    if type(it.getCategory) == "function" and it:getCategory() == "Container" and type(it.getInventory) == "function" then
                        local subInv = it:getInventory()
                        local subItems = subInv and type(subInv.getItems) == "function" and subInv:getItems()
                        if subItems and type(subItems.size) == "function" and type(subItems.get) == "function" then
                            for j = 0, subItems:size() - 1 do
                                inspectPrepItem(subItems:get(j), counts)
                            end
                        end
                    end
                end
            end
        end)
    end

    -- 3. Verifica veiculo proximo e porta-malas
    pcall(function()
        local veh = (type(p.getVehicle) == "function" and p:getVehicle()) or (type(p.getNearVehicle) == "function" and p:getNearVehicle())
        if not veh and type(getCell) == "function" then
            local cell = getCell()
            if cell and type(cell.getVehicles) == "function" then
                local vList = collectJavaElements(cell:getVehicles())
                local px, py = p:getX(), p:getY()
                local bestDist = 28
                for _, v in ipairs(vList) do
                    if v and type(v.getX) == "function" and type(v.getY) == "function" then
                        local d = math.sqrt((v:getX() - px)^2 + (v:getY() - py)^2)
                        if d <= bestDist then
                            bestDist = d
                            veh = v
                        end
                    end
                end
            end
        end

        if veh and type(veh.getPartById) == "function" then
            counts.hasNearbyVehicle = true
            local tank = veh:getPartById("GasTank")
            if tank then
                if type(tank.getContainerContentAmount) == "function" and type(tank.getContainerCapacity) == "function" then
                    local amt = tonumber(tank:getContainerContentAmount()) or 0
                    local cap = tonumber(tank:getContainerCapacity()) or 1
                    if cap > 0 then
                        counts.vehicleFuelPercent = math.floor((amt / cap) * 100)
                    end
                elseif type(tank.getFluidContainer) == "function" then
                    local fc = tank:getFluidContainer()
                    if fc and type(fc.getAmount) == "function" and type(fc.getCapacity) == "function" then
                        local amt = tonumber(fc:getAmount()) or 0
                        local cap = tonumber(fc:getCapacity()) or 1
                        if cap > 0 then
                            counts.vehicleFuelPercent = math.floor((amt / cap) * 100)
                        end
                    end
                end
            end

            local trunk = veh:getPartById("TruckBed") or veh:getPartById("TruckBedOpen")
            local trunkInv = trunk and type(trunk.getItemContainer) == "function" and trunk:getItemContainer()
            local trunkItems = trunkInv and type(trunkInv.getItems) == "function" and trunkInv:getItems()
            if trunkItems and type(trunkItems.size) == "function" and type(trunkItems.get) == "function" then
                for k = 0, trunkItems:size() - 1 do
                    inspectPrepItem(trunkItems:get(k), counts)
                end
            end
        end
    end)

    local safeHouse = LivingQuestState.scanClemSafeHouse(p, clemEntity)
    local qStage = LivingQuestState.getData().stage

    counts.readyCombatTraining = (counts.bestCombatSkill >= 3)
        or (counts.bestCombatSkill >= 2 and counts.zombieKills >= 50)
        or (counts.zombieKills >= 80)
    counts.readyWeapons = (counts.firearms >= 1 and counts.ammoItems >= 2)
        or (counts.meleeWeapons >= 2)
        or (counts.firearms >= 1 and counts.meleeWeapons >= 1)
    counts.readyMedical = (counts.medicalItems >= 2)
    counts.readyFoodWater = (counts.foodItems >= 3 and counts.waterSources >= 1)
    counts.readyVehicleFuel = (counts.hasNearbyVehicle and counts.vehicleFuelPercent >= 25) or (counts.fuelCans >= 1)
    counts.safeHouse = safeHouse

    local missing = {}
    if not LivingQuestState.isClemAloneInHouse(qStage) then
        if not safeHouse.readyBarricades then
            table.insert(missing, "barricar as portas e janelas da casa da Clarice (" .. tostring(safeHouse.barricadedCount) .. "/3 barricadas)")
        end
        if not safeHouse.readyCabinetSupplies then
            table.insert(missing, ("deixar os arm" .. string.char(225) .. "rios da casa cheios de alimento e " .. string.char(225) .. "gua para a Clarice (") .. tostring(safeHouse.cabinetFood) .. "/5 comidas, " .. tostring(safeHouse.cabinetWater) .. ("/2 " .. string.char(225) .. "guas)"))
        end
        if not safeHouse.clemSafeIndoors then
            table.insert(missing, ("limpar os zumbis ao redor da casa e deixar a Clarice segura l" .. string.char(225) .. " dentro"))
        end
    end

    if not counts.readyCombatTraining then
        table.insert(missing, ("estudar os livros/fitas VHS do arm" .. string.char(225) .. "rio e treinar combate contra zumbis (atual: ") .. tostring(counts.zombieKills) .. (" abatidos, n" .. string.char(237) .. "vel ") .. tostring(counts.bestCombatSkill) .. " em " .. tostring(counts.bestCombatSkillName) .. ")")
    end
    if not counts.readyWeapons then
        table.insert(missing, ("armas fortes e bastante muni" .. string.char(231, 227) .. "o para subir os 27 andares em Louisville"))
    end
    if not counts.readyFoodWater then
        table.insert(missing, ("comida e " .. string.char(225) .. "gua de viagem para voc" .. string.char(234)))
    end
    if not counts.readyMedical then
        table.insert(missing, ("curativos e rem" .. string.char(233) .. "dios de primeiros socorros"))
    end
    if not counts.readyVehicleFuel then
        table.insert(missing, ("um carro abastecido ou gal" .. string.char(227) .. "o de gasolina para ir at" .. string.char(233) .. " Louisville"))
    end

    counts.missingList = missing
    counts.isFullyPrepared = (#missing == 0)
    return counts
end

-- Registra primeiro contato no Walkie-Talkie 102.2 MHz (Ato I -> Viagem ate Irvington)
function LivingQuestState.markRadioContactMade()
    local data = LivingQuestState.getData()
    local now = LivingQuestState.getWorldHours()
    data.heardAutoAlert = true
    if not data.firstAlertHour then data.firstAlertHour = now end
    if not data.firstContactHour then data.firstContactHour = now end

    if data.stage == LivingQuestState.STAGES.STAGE_0_BROADCAST then
        data.stage = LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY
    end
end

function LivingQuestState.advanceAfterFirstContactReply()
    local data = LivingQuestState.getData()
    if data.stage == LivingQuestState.STAGES.STAGE_0_BROADCAST then
        data.stage = LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY
    end
end

function LivingQuestState.markParentsFoundDead()
    local data = LivingQuestState.getData()
    local wasAlreadyFound = (data.parentsFoundDead == true)
    data.parentsFoundDead = true
    data.heardAutoAlert = true
    if not data.toldClemParentsDead then
        data.stage = LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD
    end
    return not wasAlreadyFound
end

function LivingQuestState.markToldClemParentsDead()
    local data = LivingQuestState.getData()
    if not data.parentsFoundDead then return false end
    local wasAlreadyTold = (data.toldClemParentsDead == true)
    data.toldClemParentsDead = true
    if data.stage == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
        data.stage = LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO
    end
    return not wasAlreadyTold
end

function LivingQuestState.checkDidPlayerRevealParentsDeath(playerMessage, aiResp)
    local data = LivingQuestState.getData()
    if not data.parentsFoundDead or data.toldClemParentsDead then
        return false
    end
    if aiResp and aiResp.parentsDeathAcknowledged == true then
        return true
    end
    local lower = string.lower(tostring(playerMessage or ""))
    if string.find(lower, "morr") or string.find(lower, "morto") or string.find(lower, "morta")
            or string.find(lower, "nao resist") or string.find(lower, ("n" .. string.char(227) .. "o resist"))
            or string.find(lower, "falec") or string.find(lower, "sem vida")
            or string.find(lower, "corpos") or string.find(lower, "bilhete")
            or string.find(lower, "tarde demais") or string.find(lower, "se foram") then
        return true
    end
    return false
end

function LivingQuestState.updateStageFromWorld(player, clemEntity)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return LivingQuestState.getData().stage end

    local data = LivingQuestState.getData()
    local distSkyTiles = LivingQuestState.getDistanceToSkyscraper(p)
    local pZ = math.floor(p:getZ() or 0)

    -- 1. Se o jogador chegou perto da Clementine na casa em Irvington (ou retornou apos contar dos pais)
    if clemEntity and not clemEntity:isDead() then
        local dx = p:getX() - clemEntity:getX()
        local dy = p:getY() - clemEntity:getY()
        local dClem = math.sqrt(dx * dx + dy * dy)
        local dZ = math.abs(pZ - math.floor(clemEntity:getZ() or 0))

        if dClem <= LivingQuestState.CLEM_HOUSE.rescueRadius and dZ <= 1 then
            if data.stage == LivingQuestState.STAGES.STAGE_0_BROADCAST
                    or data.stage == LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY then
                data.stage = LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED
                data.heardAutoAlert = true
                if not data.firstContactHour then
                    data.firstContactHour = LivingQuestState.getWorldHours()
                end
            elseif data.stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO and data.toldClemParentsDead then
                data.stage = LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND
                if (tonumber(data.act3Step) or 0) < 1 then
                    data.act3Step = 1
                end
            end
        end
    end

    -- 2. Se entrou no perimetro do Edificio Bateman em Louisville APOS a Etapa 2 -> Fase 3
    if data.stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED
            and distSkyTiles <= LivingQuestState.SKYSCRAPER.siegeRadius
            and not data.parentsFoundDead then
        data.stage = LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE
    end

    -- 3. Se chegou ao 27o andar perto dos corpos de Ed e Diana -> Fase 4 (Pais Encontrados Mortos!)
    if data.parentsSceneSpawned and not data.parentsFoundDead then
        local bx = tonumber(data.parentsBodyX) or LivingQuestState.SKYSCRAPER.x
        local by = tonumber(data.parentsBodyY) or LivingQuestState.SKYSCRAPER.y
        local bz = math.floor(tonumber(data.parentsBodyZ) or LivingQuestState.SKYSCRAPER.z)
        local dBodies = math.sqrt((p:getX() - bx)^2 + (p:getY() - by)^2)
        if math.abs(pZ - bz) <= 1 and dBodies <= LivingQuestState.SKYSCRAPER.inspectRadius then
            LivingQuestState.markParentsFoundDead()
        end
    end

    return data.stage
end

-- Classifica qualquer item para troca de inventario, cuidado (Agua, Comida, Medico) e agradecimentos personalizados
function LivingQuestState.classifyTransferItem(item)
    if not item then return "OTHER" end
    local isF, isW = classifyFoodOrWaterItem(item)
    if isW then return "WATER" end
    if isF then return "FOOD" end

    local fullType = ""
    local cat = ""
    local dispCat = ""
    local isWep = false
    pcall(function()
        if type(item.getFullType) == "function" then fullType = tostring(item:getFullType() or "") end
        if type(item.getCategory) == "function" then cat = tostring(item:getCategory() or "") end
        if type(item.getDisplayCategory) == "function" then dispCat = tostring(item:getDisplayCategory() or "") end
        if type(item.IsWeapon) == "function" and item:IsWeapon() == true then isWep = true end
    end)

    local lowType = string.lower(fullType)
    local lowCat = string.lower(cat)
    local lowDisp = string.lower(dispCat)

    if string.find(lowType, "water") or string.find(lowType, "canteen") or string.find(lowType, "pop")
        or string.find(lowType, "soda") or string.find(lowType, "juice") or string.find(lowType, "milk") then
        if not string.find(lowType, "empty") then
            return "WATER"
        end
    end

    if lowCat == "food" or string.find(lowDisp, "food") or string.find(lowType, "canned")
        or string.find(lowType, "tinned") or string.find(lowType, "crisps") or string.find(lowType, "chocolate")
        or string.find(lowType, "cereal") or string.find(lowType, "apple") or string.find(lowType, "banana")
        or string.find(lowType, "peach") or string.find(lowType, "beans") or string.find(lowType, "soup") then
        return "FOOD"
    end

    if string.find(lowDisp, "firstaid") or string.find(lowDisp, "medical")
        or string.find(lowType, "bandage") or string.find(lowType, "rippedsheets")
        or string.find(lowType, "disinfectant") or string.find(lowType, "alcoholwipes")
        or string.find(lowType, "pills") or string.find(lowType, "antibiotics")
        or string.find(lowType, "suture") or string.find(lowType, "firstaid")
        or string.find(lowType, "bandaid") or string.find(lowType, "splint")
        or string.find(lowType, "cottonballs") or string.find(lowType, "tweezers") then
        return "MEDICAL"
    end

    if isWep or lowCat == "weapon" then
        return "WEAPON"
    end

    if string.find(lowDisp, "ammo") or string.find(lowType, "bullets") or string.find(lowType, "shotgunshells")
        or string.find(lowType, "clip") or string.find(lowType, "ammo") then
        return "AMMO"
    end

    if lowCat == "literature" or string.find(lowType, "book") or string.find(lowType, "vhs") or string.find(lowType, "magazine") then
        return "BOOK"
    end

    if string.find(lowType, "walkietalkie") or string.find(lowType, "torch") or string.find(lowType, "flashlight")
        or string.find(lowType, "hammer") or string.find(lowType, "saw") or string.find(lowType, "screwdriver")
        or string.find(lowType, "wrench") then
        return "TOOL"
    end

    return "OTHER"
end

-- Sincroniza a lista de tipos de itens na mochila do sobrevivente para persistencia no Save
function LivingQuestState.addSafeWaterToInventory(inv)
    if not inv or type(inv.AddItem) ~= "function" then return nil end
    local candidates = { "Base.WaterBottle", "Base.WaterBottleFull", "Base.Pop", "Base.Pop2" }
    for _, fullType in ipairs(candidates) do
        local exists = true
        if ScriptManager and ScriptManager.instance and type(ScriptManager.instance.FindItem) == "function" then
            exists = (ScriptManager.instance:FindItem(fullType) ~= nil)
        end
        if exists then
            local it = inv:AddItem(fullType)
            if it then return it end
        end
    end
    return nil
end

function LivingQuestState.addSafeItemToInventory(inv, fullType)
    if not inv or type(inv.AddItem) ~= "function" or not fullType then return nil end
    if fullType == "Base.WaterBottleFull" or fullType == "Base.WaterBottle" then
        return LivingQuestState.addSafeWaterToInventory(inv)
    end
    if ScriptManager and ScriptManager.instance and type(ScriptManager.instance.FindItem) == "function" then
        if ScriptManager.instance:FindItem(fullType) == nil then
            return nil
        end
    end
    return inv:AddItem(fullType)
end

function LivingQuestState.snapshotCharacterInventoryToSurvivor(survivor, npcChar)
    if not survivor or not npcChar or type(npcChar.getInventory) ~= "function" then return end
    local inv = npcChar:getInventory()
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" or type(items.get) ~= "function" then return end
    local list = {}
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then
            local ft = type(it.getFullType) == "function" and tostring(it:getFullType() or "") or ""
            local dn = (type(it.getDisplayName) == "function" and it:getDisplayName())
                or (type(it.getName) == "function" and it:getName())
                or ft
            if ft ~= "" then
                table.insert(list, {
                    fullType = ft,
                    name = tostring(dn),
                    kind = LivingQuestState.classifyTransferItem(it)
                })
            end
        end
    end
    if #list > 0 then
        survivor.savedInventory = list
    end
end

function LivingQuestState.ensureSurvivorInventoryPopulated(survivor, npcChar)
    if not survivor or not npcChar or type(npcChar.getInventory) ~= "function" then return end
    local inv = npcChar:getInventory()
    if not inv then return end
    local items = type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return end

    if items:size() == 0 then
        if type(survivor.savedInventory) == "table" and #survivor.savedInventory > 0 then
            for _, entry in ipairs(survivor.savedInventory) do
                if entry and entry.fullType then
                    LivingQuestState.addSafeItemToInventory(inv, entry.fullType)
                end
            end
        else
            local sId = survivor.id or "survivor_clementine_01"
            if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
                LivingQuestState.addSafeItemToInventory(inv, "Base.WalkieTalkie3")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeItemToInventory(inv, "Base.AlcoholWipes")
                LivingQuestState.addSafeWaterToInventory(inv)
                LivingQuestState.addSafeItemToInventory(inv, "Base.Crisps")
                LivingQuestState.addSafeItemToInventory(inv, "Base.BallPeenHammer")
            else
                LivingQuestState.addSafeItemToInventory(inv, "Base.WalkieTalkie4")
                LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                LivingQuestState.addSafeWaterToInventory(inv)
                LivingQuestState.addSafeItemToInventory(inv, "Base.CannedBeans")
                if sId == "survivor_kenny_01" then
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Shotgun")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.ShotgunShellsBox")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.HuntingKnife")
                elseif sId == "survivor_glenn_01" then
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Crowbar")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Wrench")
                elseif sId == "survivor_maggie_01" then
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Pistol")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Disinfectant")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Bandage")
                elseif sId == "survivor_rick_01" then
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Revolver_Long")
                    LivingQuestState.addSafeItemToInventory(inv, "Base.Bullets9mmBox")
                end
            end
        end
        if LivingWorldNPC and type(LivingWorldNPC.equipWeaponIfAvailable) == "function" then
            LivingWorldNPC.equipWeaponIfAvailable(npcChar)
        end
    end
    LivingQuestState.snapshotCharacterInventoryToSurvivor(survivor, npcChar)
end

-- Gera a fala personalizada de agradecimento de cada personagem para QUALQUER item recebido!
function LivingQuestState.buildThankYouSpeech(survivor, kind, itemName, hadNeed)
    local sId = (survivor and survivor.id) or "survivor_clementine_01"
    local iName = tostring(itemName or "isso")

    if kind == "WATER" then
        if sId == "survivor_kenny_01" then
            return hadNeed
                and ("Muito obrigado, parceiro, eu estava com muita sede! Essa " .. iName .. " salvou o dia!")
                or ("Obrigado pela " .. iName .. ", parceiro! Vou guardar na mochila pra quando bater a sede.")
        elseif sId == "survivor_glenn_01" then
            return hadNeed
                and ("Muito obrigado, cara, eu estava com sede depois de correr tanto! Valeu pela " .. iName .. "!")
                or ("Muito obrigado pela " .. iName .. "! Vou guardar pra mim e pra Hannah.")
        elseif sId == "survivor_maggie_01" then
            return hadNeed
                and ("Muito obrigada, eu estava com sede! Precisava mesmo beber um pouco de " .. iName .. ".")
                or ("Muito obrigada pela " .. iName .. "! Vou guardar na bolsa para mantermos o grupo hidratado.")
        elseif sId == "survivor_rick_01" then
            return hadNeed
                and ("Muito obrigado, irm" .. string.char(227) .. "o, eu estava com sede. " .. string.char(193) .. "gua limpa vale ouro neste mundo.")
                or ("Muito obrigado por " .. iName .. ". Vou guardar para a nossa patrulha.")
        else
            return hadNeed
                and ("Muito obrigada, eu estava com sede! Essa " .. iName .. " me ajudou tanto!")
                or ("Muito obrigada pela " .. iName .. "! Vou guardar na minha mochila pra quando eu tiver sede!")
        end
    elseif kind == "FOOD" then
        if sId == "survivor_kenny_01" then
            return hadNeed
                and ("Muito obrigado, parceiro, eu estava com muita fome! Esse " .. iName .. " vai dar for" .. string.char(231) .. "a pra lutar!")
                or ("Valeu pelo " .. iName .. ", parceiro! Vou guardar na mochila pra estrada.")
        elseif sId == "survivor_glenn_01" then
            return hadNeed
                and ("Muito obrigado! Eu estava com fome, esse " .. iName .. " veio na hora certa!")
                or ("Obrigado por me dar " .. iName .. "! Vou guardar na mochila.")
        elseif sId == "survivor_maggie_01" then
            return hadNeed
                and ("Muito obrigada, eu estava com fome! Comer " .. iName .. " j" .. string.char(225) .. " renovou minhas energias.")
                or ("Muito obrigada por " .. iName .. "! Vou guardar para quando precisarmos.")
        elseif sId == "survivor_rick_01" then
            return hadNeed
                and ("Muito obrigado, irm" .. string.char(227) .. "o, eu estava com fome. Precisamos manter as for" .. string.char(231) .. "as.")
                or ("Obrigado por " .. iName .. ". Vou levar comigo.")
        else
            return hadNeed
                and ("Muito obrigada, eu estava com tanta fome! Minha barriga j" .. string.char(225) .. " estava roncando, adorei " .. iName .. "!")
                or ("Muito obrigada por me dar " .. iName .. "! Vou guardar na minha mochila escolar!")
        end
    elseif kind == "MEDICAL" then
        local curHp = (survivor and survivor.needs and tonumber(survivor.needs.health)) or 100
        if sId == "survivor_kenny_01" then
            return hadNeed
                and ("Muito obrigado por tratar meu ferimento com " .. iName .. ", parceiro! Minha vida subiu para " .. tostring(curHp) .. "%!")
                or ("Obrigado por me entregar " .. iName .. ", parceiro! Bom ter curativo extra no bolso.")
        elseif sId == "survivor_glenn_01" then
            return hadNeed
                and ("Muito obrigado pelo curativo (" .. iName .. ")! Eu estava machucado e agora minha vida est" .. string.char(225) .. " em " .. tostring(curHp) .. "%!")
                or ("Valeu por " .. iName .. "! Vou guardar pra emerg" .. string.char(234) .. "ncia.")
        elseif sId == "survivor_maggie_01" then
            return hadNeed
                and ("Muito obrigada por cuidar do meu ferimento com " .. iName .. "! Minha sa" .. string.char(250) .. "de j" .. string.char(225) .. " subiu para " .. tostring(curHp) .. "%.")
                or ("Muito obrigada por " .. iName .. "! Vou adicionar " .. string.char(224) .. " minha bolsa m" .. string.char(233) .. "dica para cuidar do grupo.")
        elseif sId == "survivor_rick_01" then
            return hadNeed
                and ("Muito obrigado por tratar esse ferimento com " .. iName .. ", irm" .. string.char(227) .. "o. Minha sa" .. string.char(250) .. "de est" .. string.char(225) .. " em " .. tostring(curHp) .. "%, pronto pra luta.")
                or ("Obrigado por " .. iName .. ". Suprimento m" .. string.char(233) .. "dico nunca " .. string.char(233) .. " demais.")
        else
            return hadNeed
                and ("Muito obrigada por cuidar do meu machucado com " .. iName .. "! Estava doendo tanto, agora minha vida j" .. string.char(225) .. " subiu para " .. tostring(curHp) .. "%!")
                or ("Muito obrigada por me dar " .. iName .. "! Vou guardar pra fazer curativo quando algu" .. string.char(233) .. "m se machucar!")
        end
    elseif kind == "WEAPON" then
        if sId == "survivor_kenny_01" then
            return ("Muito obrigado por " .. iName .. ", parceiro! Com essa arma nas m" .. string.char(227) .. "os nenhum infectado passa!")
        elseif sId == "survivor_glenn_01" then
            return ("Muito obrigado por me dar " .. iName .. "! Vai ajudar demais a abrir caminho!")
        elseif sId == "survivor_maggie_01" then
            return ("Muito obrigada por " .. iName .. "! Vou usar para defender a Clarice e o grupo!")
        elseif sId == "survivor_rick_01" then
            return ("Muito obrigado por " .. iName .. ", irm" .. string.char(227) .. "o. Uma boa arma salva vidas.")
        else
            return ("Muito obrigada por me dar " .. iName .. "! Vou segurar firme pra me defender dos monstros!")
        end
    elseif kind == "AMMO" then
        return ("Muito obrigado pela muni" .. string.char(231, 227) .. "o (" .. iName .. ")! Eu estava mesmo precisando recarregar!")
    else
        if sId == "survivor_kenny_01" then
            return ("Muito obrigado por me entregar " .. iName .. ", parceiro! Eu estava precisando disso!")
        elseif sId == "survivor_glenn_01" then
            return ("Muito obrigado por " .. iName .. "! Pode deixar que eu levo na minha mochila!")
        elseif sId == "survivor_maggie_01" then
            return ("Muito obrigada por me dar " .. iName .. "! Vai ser muito " .. string.char(250) .. "til pra gente!")
        elseif sId == "survivor_rick_01" then
            return ("Muito obrigado por " .. iName .. ", irm" .. string.char(227) .. "o. Vou guardar comigo.")
        else
            return ("Muito obrigada por me dar " .. iName .. "! Guardadinho aqui na minha mochila!")
        end
    end
end

function LivingQuestState.buildTakeItemSpeech(survivor, itemName)
    local sId = (survivor and survivor.id) or "survivor_clementine_01"
    local iName = tostring(itemName or "o item")
    if sId == "survivor_kenny_01" then
        return ("Toma a" .. string.char(237) .. " " .. iName .. ", parceiro! Fa" .. string.char(231) .. "a bom uso!")
    elseif sId == "survivor_glenn_01" then
        return ("Aqui est" .. string.char(225) .. " " .. iName .. "! Se precisar de mais alguma coisa da minha mochila " .. string.char(233) .. " s" .. string.char(243) .. " pegar.")
    elseif sId == "survivor_maggie_01" then
        return ("Toma, pode levar " .. iName .. ". Use com cuidado!")
    elseif sId == "survivor_rick_01" then
        return ("Pegue " .. iName .. ", irm" .. string.char(227) .. "o. O que " .. string.char(233) .. " meu " .. string.char(233) .. " do nosso grupo.")
    else
        return ("Toma, pode ficar com " .. iName .. "! Espero que ajude voc" .. string.char(234) .. "!")
    end
end

local function emitSurvivorInteractionFeedback(survivor, npcChar, playerText, survivorReply, animBump, animPreset, animDur)
    if not survivor then return end
    local sId = survivor.id or "survivor_clementine_01"
    local sName = survivor.fullname or "Clarice"

    if npcChar and not npcChar:isDead() and LivingWorldNPC and LivingWorldNPC.playVisualAnimation and animBump then
        LivingWorldNPC.playVisualAnimation(npcChar, animBump, animPreset or animBump, animDur or 1800)
    end

    if LivingSurvivorData and LivingSurvivorData.addMessage then
        if playerText and playerText ~= "" then
            LivingSurvivorData.addMessage(survivor, ("Voc" .. string.char(234)), true, LivingFixText(playerText))
        end
        LivingSurvivorData.addMessage(survivor, sName, false, LivingFixText(survivorReply))
    end

    if sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
        if LivingWorldNPC and LivingWorldNPC.sayOverhead then
            LivingWorldNPC.sayOverhead("Clarice: " .. survivorReply)
        end
    else
        if LivingWorldNPC and LivingWorldNPC.sayCompanionOverhead then
            LivingWorldNPC.sayCompanionOverhead(sId, sName .. ": " .. survivorReply)
        end
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end
end

-- =========================================================================
-- 1. DAR QUALQUER ITEM DO JOGADOR PARA QUALQUER PERSONAGEM (CLEM, KENNY, GLENN, MAGGIE, RICK)
-- =========================================================================
function LivingQuestState.giveItemToSurvivor(player, survivor, npcChar, item)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    if not p or not s or not item then
        return false, "Item ou personagem inv" .. string.char(225) .. "lido."
    end

    if LivingQuestState.isParentsLetterItem and LivingQuestState.isParentsLetterItem(item) and LivingQuestState.isMainCampaignSurvivor(s) then
        LivingQuestState.deliverParentsLetterToClem(p, s)
        return true, "Carta dos pais entregue para a Clarice!"
    end

    local char = npcChar
    if not char and LivingWorldNPC then
        if LivingQuestState.isMainCampaignSurvivor(s) and LivingWorldNPC.findExistingElena then
            char = LivingWorldNPC.findExistingElena()
        elseif LivingWorldNPC.findExistingCompanion then
            char = LivingWorldNPC.findExistingCompanion(s.id)
        end
    end

    local itemName = (type(item.getDisplayName) == "function" and item:getDisplayName())
        or (type(item.getName) == "function" and item:getName())
        or "Item"
    local kind = LivingQuestState.classifyTransferItem(item)
    local data = LivingQuestState.getData()
    data.needsInitialized = true

    s.needs = s.needs or { hunger = 40, thirst = 35, fatigue = 30, health = 92 }
    s.state = s.state or { currentOrder = "Aguardando" }

    -- Remove das maos do jogador se estiver equipado e transfere do inventario do jogador para a mochila do NPC
    pcall(function()
        if type(p.getPrimaryHandItem) == "function" and p:getPrimaryHandItem() == item then
            p:setPrimaryHandItem(nil)
        end
        if type(p.getSecondaryHandItem) == "function" and p:getSecondaryHandItem() == item then
            p:setSecondaryHandItem(nil)
        end
        local pInv = p:getInventory()
        if pInv and type(pInv.Remove) == "function" then
            pInv:Remove(item)
        end
        if char and not char:isDead() and type(char.getInventory) == "function" then
            local cInv = char:getInventory()
            if cInv and type(cInv.AddItem) == "function" then
                cInv:AddItem(item)
            end
        end
    end)

    local hadNeed = false
    local animBump = "ALifeAgreeNod"
    local animPreset = "yes"
    local animDur = 900

    if kind == "WATER" then
        local curThirst = tonumber(s.needs.thirst) or 35
        hadNeed = (curThirst >= 10)
        s.needs.thirst = math.max(0, curThirst - 55)
        if hadNeed and (tonumber(s.needs.health) or 92) < 100 then
            s.needs.health = math.min(100, (tonumber(s.needs.health) or 92) + 5)
        end
        if LivingQuestState.isMainCampaignSurvivor(s) then
            data.suppliesDelivered.waterFood = true
        end
        animBump = "ALifeBottleSip"
        animPreset = "drink"
        animDur = 2000
    elseif kind == "FOOD" then
        local curHunger = tonumber(s.needs.hunger) or 40
        hadNeed = (curHunger >= 10)
        s.needs.hunger = math.max(0, curHunger - 55)
        if hadNeed and (tonumber(s.needs.health) or 92) < 100 then
            s.needs.health = math.min(100, (tonumber(s.needs.health) or 92) + 6)
        end
        if LivingQuestState.isMainCampaignSurvivor(s) then
            data.suppliesDelivered.waterFood = true
        end
        animBump = "ALifeSnackBite"
        animPreset = "eat"
        animDur = 2000
    elseif kind == "MEDICAL" then
        local curHp = tonumber(s.needs.health) or 90
        hadNeed = (curHp < 99) or (s.state.isInjured == true)
        if hadNeed then
            s.needs.health = math.min(100, curHp + 45)
            s.state.isInjured = false
            s.state.isBleeding = false
        end
        if LivingQuestState.isMainCampaignSurvivor(s) then
            data.suppliesDelivered.medical = true
        end
        animBump = "ALifeBandage"
        animPreset = "heal_bandage"
        animDur = 2200
    elseif kind == "WEAPON" then
        if char and not char:isDead() then
            if LivingWorldNPC and type(LivingWorldNPC.safeSetHandItems) == "function" then
                LivingWorldNPC.safeSetHandItems(char, item, nil)
            end
            if LivingWorldNPC and type(LivingWorldNPC.equipWeaponIfAvailable) == "function" then
                LivingWorldNPC.equipWeaponIfAvailable(char)
            end
        end
        s.state.equippedWeapon = tostring(itemName)
        animBump = "ALifeAgreeNod"
        animPreset = "yes"
        animDur = 900
    end

    if s.trust then
        s.trust.playerLevel = math.min(100, (tonumber(s.trust.playerLevel) or 55) + 5)
    end

    if char and not char:isDead() then
        LivingQuestState.snapshotCharacterInventoryToSurvivor(s, char)
    else
        s.savedInventory = type(s.savedInventory) == "table" and s.savedInventory or {}
        local ft = type(item.getFullType) == "function" and tostring(item:getFullType() or "") or "Base.Item"
        table.insert(s.savedInventory, {
            fullType = ft,
            name = tostring(itemName),
            kind = kind
        })
    end
    LivingQuestState.syncSurvivorToSave(s)

    local reply = LivingQuestState.buildThankYouSpeech(s, kind, itemName, hadNeed)
    local pMsg = ("Toma, ") .. tostring(s.forename or s.fullname or "Clarice") .. (", trouxe ") .. tostring(itemName) .. (" para voc" .. string.char(234) .. "!")
    emitSurvivorInteractionFeedback(s, char, pMsg, reply, animBump, animPreset, animDur)

    return true, reply
end

-- =========================================================================
-- 2. RECEBER / PEGAR QUALQUER ITEM DA MOCHILA DO PERSONAGEM PARA O JOGADOR
-- =========================================================================
function LivingQuestState.takeItemFromSurvivor(player, survivor, npcChar, item)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    if not p or not s or not item then
        return false, "Item ou personagem inv" .. string.char(225) .. "lido."
    end

    local char = npcChar
    if not char and LivingWorldNPC then
        if LivingQuestState.isMainCampaignSurvivor(s) and LivingWorldNPC.findExistingElena then
            char = LivingWorldNPC.findExistingElena()
        elseif LivingWorldNPC.findExistingCompanion then
            char = LivingWorldNPC.findExistingCompanion(s.id)
        end
    end

    local isSavedEntry = (type(item) == "table" and item.fullType ~= nil and type(item.getDisplayName) ~= "function")
    local itemName = "Item"
    if isSavedEntry then
        itemName = tostring(item.name or item.fullType or "Item")
    else
        itemName = (type(item.getDisplayName) == "function" and item:getDisplayName())
            or (type(item.getName) == "function" and item:getName())
            or "Item"
    end

    if isSavedEntry then
        local pInv = type(p.getInventory) == "function" and p:getInventory() or nil
        if pInv then
            LivingQuestState.addSafeItemToInventory(pInv, item.fullType)
        end
        if type(s.savedInventory) == "table" then
            for idx, entry in ipairs(s.savedInventory) do
                if entry == item or entry.fullType == item.fullType then
                    table.remove(s.savedInventory, idx)
                    break
                end
            end
        end
    else
        if char and not char:isDead() then
            local prim = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
            local sec = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
            if prim == item or sec == item then
                local nextPrim = (prim == item) and nil or prim
                local nextSec = (sec == item) and nil or sec
                if LivingWorldNPC and type(LivingWorldNPC.safeSetHandItems) == "function" then
                    LivingWorldNPC.safeSetHandItems(char, nextPrim, nextSec)
                end
            end
            local cInv = type(char.getInventory) == "function" and char:getInventory() or nil
            if cInv and type(cInv.Remove) == "function" then
                cInv:Remove(item)
            end
            if LivingWorldNPC and type(LivingWorldNPC.equipWeaponIfAvailable) == "function" then
                LivingWorldNPC.equipWeaponIfAvailable(char)
            end
        end

        local pInv = type(p.getInventory) == "function" and p:getInventory() or nil
        if pInv and type(pInv.AddItem) == "function" then
            pInv:AddItem(item)
        end
    end

    if char and not char:isDead() then
        LivingQuestState.snapshotCharacterInventoryToSurvivor(s, char)
    end
    LivingQuestState.syncSurvivorToSave(s)

    local reply = LivingQuestState.buildTakeItemSpeech(s, itemName)
    local pMsg = ("Pode me passar ") .. tostring(itemName) .. (" da sua mochila, ") .. tostring(s.forename or s.fullname or "Clarice") .. "?"
    emitSurvivorInteractionFeedback(s, char, pMsg, reply, "ALifeAgreeNod", "yes", 850)

    return true, reply
end

-- =========================================================================
-- 3. TRATAR FERIMENTOS E RESTAURAR A VIDA (SAUDE) DE QUALQUER PERSONAGEM
-- =========================================================================
function LivingQuestState.treatSurvivorWounds(player, survivor, npcChar)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    if not p or not s then return false, "Personagem n" .. string.char(227) .. "o encontrado." end

    local char = npcChar
    if not char and LivingWorldNPC then
        if LivingQuestState.isMainCampaignSurvivor(s) and LivingWorldNPC.findExistingElena then
            char = LivingWorldNPC.findExistingElena()
        elseif LivingWorldNPC.findExistingCompanion then
            char = LivingWorldNPC.findExistingCompanion(s.id)
        end
    end

    local data = LivingQuestState.getData()
    data.needsInitialized = true
    s.needs = s.needs or { hunger = 35, thirst = 30, fatigue = 30, health = 90 }
    s.state = s.state or { currentOrder = "Aguardando" }

    -- Procura item medico no inventario do jogador (ou na propria mochila do personagem)
    local medItem = nil
    local fromPlayer = false
    pcall(function()
        local pInv = type(p.getInventory) == "function" and p:getInventory() or nil
        local pItems = pInv and type(pInv.getItems) == "function" and pInv:getItems() or nil
        if pItems then
            for i = 0, pItems:size() - 1 do
                local it = pItems:get(i)
                if it and LivingQuestState.classifyTransferItem(it) == "MEDICAL" then
                    medItem = it
                    fromPlayer = true
                    break
                end
            end
        end
        if not medItem and char and not char:isDead() and type(char.getInventory) == "function" then
            local cInv = char:getInventory()
            local cItems = cInv and type(cInv.getItems) == "function" and cInv:getItems() or nil
            if cItems then
                for i = 0, cItems:size() - 1 do
                    local it = cItems:get(i)
                    if it and LivingQuestState.classifyTransferItem(it) == "MEDICAL" then
                        medItem = it
                        fromPlayer = false
                        break
                    end
                end
            end
        end
    end)

    local medName = "Curativo"
    if medItem then
        medName = (type(medItem.getDisplayName) == "function" and medItem:getDisplayName())
            or (type(medItem.getName) == "function" and medItem:getName())
            or "Curativo"
        pcall(function()
            if fromPlayer and p:getInventory() then
                p:getInventory():Remove(medItem)
            elseif not fromPlayer and char and char:getInventory() then
                char:getInventory():Remove(medItem)
            end
        end)
    end

    local prevHp = tonumber(s.needs.health) or 80
    s.needs.health = math.min(100, math.max(prevHp + 50, 95))
    s.state.isInjured = false
    s.state.isBleeding = false
    if LivingQuestState.isMainCampaignSurvivor(s) then
        data.suppliesDelivered.medical = true
    end

    if char and not char:isDead() then
        pcall(function()
            if type(char.setHealth) == "function" then char:setHealth(2.5) end
            local vis = (type(char.getHumanVisual) == "function" and char:getHumanVisual())
                or (type(char.getVisual) == "function" and char:getVisual())
            if vis and type(vis.removeBlood) == "function" then
                vis:removeBlood()
            end
        end)
        LivingQuestState.snapshotCharacterInventoryToSurvivor(s, char)
    end

    if s.trust then
        s.trust.playerLevel = math.min(100, (tonumber(s.trust.playerLevel) or 55) + 7)
    end
    LivingQuestState.syncSurvivorToSave(s)

    local reply = LivingQuestState.buildThankYouSpeech(s, "MEDICAL", medName, true)
    local pMsg = ("Deixa eu cuidar dos seus ferimentos com ") .. tostring(medName) .. (", ") .. tostring(s.forename or s.fullname or "Clarice") .. "!"
    emitSurvivorInteractionFeedback(s, char, pMsg, reply, "ALifeBandage", "heal_bandage", 2200)

    return true, reply
end

-- =========================================================================
-- 4. DAR AGUA E/OU COMIDA RAPIDAMENTE PARA QUALQUER PERSONAGEM
-- =========================================================================
function LivingQuestState.feedOrHydrateSurvivor(player, survivor, npcChar, mode)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    if not p or not s then return false, "Personagem inv" .. string.char(225) .. "lido." end

    local char = npcChar
    if not char and LivingWorldNPC then
        if LivingQuestState.isMainCampaignSurvivor(s) and LivingWorldNPC.findExistingElena then
            char = LivingWorldNPC.findExistingElena()
        elseif LivingWorldNPC.findExistingCompanion then
            char = LivingWorldNPC.findExistingCompanion(s.id)
        end
    end

    local wantWater = (mode == "WATER" or mode == "FOOD_WATER" or mode == "ALL")
    local wantFood = (mode == "FOOD" or mode == "FOOD_WATER" or mode == "ALL")
    local foundWaterItem = nil
    local foundFoodItem = nil

    if type(p.getInventory) == "function" then
        pcall(function()
            local inv = p:getInventory()
            local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
            if not items then return end
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if it then
                    local kind = LivingQuestState.classifyTransferItem(it)
                    if wantWater and not foundWaterItem and kind == "WATER" then
                        foundWaterItem = it
                    elseif wantFood and not foundFoodItem and kind == "FOOD" then
                        foundFoodItem = it
                    end
                    if (not wantWater or foundWaterItem) and (not wantFood or foundFoodItem) then
                        break
                    end
                end
            end
        end)
    end

    if mode == "WATER" and foundWaterItem then
        return LivingQuestState.giveItemToSurvivor(p, s, char, foundWaterItem)
    elseif mode == "FOOD" and foundFoodItem then
        return LivingQuestState.giveItemToSurvivor(p, s, char, foundFoodItem)
    elseif foundWaterItem or foundFoodItem then
        local lastOk, lastReply = false, ""
        if foundWaterItem then
            lastOk, lastReply = LivingQuestState.giveItemToSurvivor(p, s, char, foundWaterItem)
        end
        if foundFoodItem then
            lastOk, lastReply = LivingQuestState.giveItemToSurvivor(p, s, char, foundFoodItem)
        end
        return lastOk, lastReply
    end

    -- Fallback amigavel mesmo se o jogador nao tiver o item no inventario no momento
    local data = LivingQuestState.getData()
    data.needsInitialized = true
    s.needs = s.needs or { hunger = 35, thirst = 30, fatigue = 30, health = 92 }

    local kindUsed = (mode == "WATER") and "WATER" or "FOOD"
    local itemLabel = (kindUsed == "WATER") and ("Garrafa de " .. string.char(193) .. "gua") or "Racao de Suprimento"
    local hadNeed = true

    if wantWater then
        hadNeed = (tonumber(s.needs.thirst) or 35) >= 10
        s.needs.thirst = math.max(0, (tonumber(s.needs.thirst) or 35) - 50)
    end
    if wantFood then
        hadNeed = (tonumber(s.needs.hunger) or 40) >= 10
        s.needs.hunger = math.max(0, (tonumber(s.needs.hunger) or 40) - 50)
    end
    if (tonumber(s.needs.health) or 92) < 100 then
        s.needs.health = math.min(100, (tonumber(s.needs.health) or 92) + 5)
    end
    if LivingQuestState.isMainCampaignSurvivor(s) then
        data.suppliesDelivered.waterFood = true
    end
    if s.trust then
        s.trust.playerLevel = math.min(100, (tonumber(s.trust.playerLevel) or 55) + 5)
    end
    LivingQuestState.syncSurvivorToSave(s)

    local animBump = (kindUsed == "WATER") and "ALifeBottleSip" or "ALifeSnackBite"
    local animPreset = (kindUsed == "WATER") and "drink" or "eat"
    local reply = LivingQuestState.buildThankYouSpeech(s, kindUsed, itemLabel, hadNeed)
    emitSurvivorInteractionFeedback(s, char, ("Trouxe ") .. itemLabel .. (" para voc" .. string.char(234) .. "!"), reply, animBump, animPreset, 2000)
    return true, reply
end

function LivingQuestState.deliverSuppliesToElena(player, survivor, supplyKind)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    if supplyKind == "MEDICAL" then
        return LivingQuestState.treatSurvivorWounds(p, s, nil)
    elseif supplyKind == "WATER" then
        return LivingQuestState.feedOrHydrateSurvivor(p, s, nil, "WATER")
    elseif supplyKind == "FOOD" then
        return LivingQuestState.feedOrHydrateSurvivor(p, s, nil, "FOOD")
    else
        return LivingQuestState.feedOrHydrateSurvivor(p, s, nil, "FOOD_WATER")
    end
end

LivingQuestState.deliverSuppliesToClementine = LivingQuestState.deliverSuppliesToElena

-- Helper de Debug: Simula treino de combate (+Nivel 4 Armas/Mira/Carpintaria, +95 zumbis mortos) + kit basico
function LivingQuestState.debugGrantCombatTraining(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return false end

    pcall(function()
        if type(p.setZombieKills) == "function" then
            local cur = (type(p.getZombieKills) == "function" and tonumber(p:getZombieKills())) or 0
            p:setZombieKills(math.max(cur + 95, 100))
        end

        if type(Perks) == "table" and type(p.getXp) == "function" then
            local xp = p:getXp()
            local targetPerks = { Perks.Aiming, Perks.Reloading, Perks.Blunt, Perks.Axe, Perks.Woodwork }
            for _, pk in ipairs(targetPerks) do
                if pk ~= nil then
                    if xp and type(xp.setXPToLevel) == "function" then
                        pcall(xp.setXPToLevel, xp, pk, 4)
                    end
                    if type(p.LevelPerk) == "function" and type(p.getPerkLevel) == "function" then
                        while (tonumber(p:getPerkLevel(pk)) or 0) < 4 do
                            p:LevelPerk(pk)
                        end
                    end
                end
            end
        end

        if type(p.getInventory) == "function" then
            local inv = p:getInventory()
            if inv and type(inv.AddItem) == "function" then
                inv:AddItem("Base.BaseballBat")
                inv:AddItem("Base.Pistol")
                inv:AddItem("Base.9mmClip")
                inv:AddItem("Base.Bullets9mmBox")
                inv:AddItem("Base.Bullets9mmBox")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.Bandage")
                inv:AddItem("Base.Crisps")
                inv:AddItem("Base.CannedPeaches")
                inv:AddItem("Base.TinnedBeans")
                inv:AddItem("Base.WaterBottle")
            end
        end
    end)

    return true
end

-- Banner de objetivo da interface (Sem spoilers de Louisville no Ato I, e guiando Barricada + Armarios na Etapa 2!)
function LivingQuestState.getObjectiveBanner(player)
    local data = LivingQuestState.getData()
    local st = data.stage
    if st == LivingQuestState.STAGES.STAGE_0_BROADCAST then
        return ("Sinal Desconhecido: Sintonize um Walkie-Talkie na frequ" .. string.char(234) .. "ncia 102.2 MHz")
    elseif st == LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY then
        local _, kmHouse = LivingQuestState.getDistanceToClemHouse(player)
        return "Ato I (" .. tostring(kmHouse) .. (" km): Viaje at" .. string.char(233) .. " Irvington (Sudoeste) e resgate a Clarice (12 anos)!")
    elseif st == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED then
        local _, kmLv = LivingQuestState.getDistanceToSkyscraper(player)
        local prep = LivingQuestState.scanPlayerPreparation(player)
        local sh = prep.safeHouse or data.safeHouseStatus or createDefaultSafeHouseStatus()
        if not sh.readyBarricades or not sh.readyCabinetSupplies then
            return "Casa Segura: Barrique portas/janelas (" .. tostring(sh.barricadedCount) .. ("/3) e encha arm" .. string.char(225) .. "rios (") .. tostring(sh.cabinetFood) .. "/5 comidas, " .. tostring(sh.cabinetWater) .. ("/2 " .. string.char(225) .. "guas)!")
        elseif not prep.readyCombatTraining then
            return ("Treino p/ Louisville: Use os livros/VHS no arm" .. string.char(225) .. "rio do pai ex-soldado e treine habilidades!")
        end
        return "Ato II (" .. tostring(kmLv) .. (" km): Clarice segura! V" .. string.char(225) .. " ao Sagu" .. string.char(227) .. "o do Aeroporto de Louisville buscar os pais dela!")
    elseif st == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
        return ("Aeroporto de Louisville: Entre no Sagu" .. string.char(227) .. "o Principal (15510, 2935) procurando Guilherme (Gui) e Cristiane (Cris)!")
    elseif st == LivingQuestState.STAGES.STAGE_4_PARENTS_FOUND_DEAD then
        return ("TRAG" .. string.char(201) .. "DIA NO SAGU" .. string.char(195) .. "O DO AEROPORTO: Pegue o Walkie-Talkie (102.2 MHz) e avise a Clarice sobre os pais!")
    elseif st == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO then
        return "Retorno: Saia do Aeroporto de Louisville com vida e volte para buscar a Clarice em Irvington!"
    else
        local step = LivingQuestState.checkAct3Progression()
        if step == 1 then
            local _, km = LivingQuestState.getDirectionAndDistanceToPoint(player, 8066, 11735)
            return "Ato III - Passo 1/3 (" .. string.format("%.1f", km) .. (" km): V" .. string.char(225) .. " " .. string.char(224) .. " Delegacia de Rosewood (94.8 MHz) e conven" .. string.char(231) .. "a Frank!")
        elseif step == 2 then
            local _, km = LivingQuestState.getDirectionAndDistanceToPoint(player, 6438, 5268)
            return "Ato III - Passo 2/3 (" .. string.format("%.1f", km) .. (" km): V" .. string.char(225) .. " " .. string.char(224) .. " Cl" .. string.char(237) .. "nica de Riverside (98.6 MHz) e conven" .. string.char(231) .. "a o casal Daniel e Hannah!")
        elseif step == 3 then
            local _, km = LivingQuestState.getDirectionAndDistanceToPoint(player, 11907, 6946)
            return "Ato III - Passo 3/3 (" .. string.format("%.1f", km) .. (" km): V" .. string.char(225) .. " " .. string.char(224) .. " Delegacia de West Point (107.4 MHz) e conven" .. string.char(231) .. "a Marcus Vance!")
        else
            return ("Ato III Conclu" .. string.char(237) .. "do: Clarice, Frank, Daniel, Hannah e Marcus unidos na sua fam" .. string.char(237) .. "lia de sobreviventes!")
        end
    end
end

function LivingQuestState.resetCampaign()
    local data = LivingQuestState.getData()
    local def = createDefaultQuestData()
    for k, v in pairs(def) do
        data[k] = v
    end
    data.savedHistory = nil
    data.suppliesDelivered = { waterFood = false, medical = false }
    data.safeHouseStatus = createDefaultSafeHouseStatus()
    if LivingSurvivorData and type(LivingSurvivorData.resetCache) == "function" then
        LivingSurvivorData.resetCache()
    end
    return data
end

LivingQuestState.PROACTIVE_CALLS = {
    PT = {
        STAGE_1 = {
            NAME_INQUIRY = {
                text = "*kzzzzt*... C" .. string.char(226) .. "mbio? Eu... percebi que ainda n" .. string.char(227) .. "o sei o seu nome. Como posso te chamar quando voc" .. string.char(234) .. " chegar?",
                mood = "SCARED",
                reqNameUnknown = true
            },
            RAIN = {
                text = "*chiado*... T" .. string.char(225) .. " chovendo muito forte no telhado aqui da casa... o barulho me d" .. string.char(225) .. " medo dos monstros. Voc" .. string.char(234) .. " t" .. string.char(225) .. " bem a" .. string.char(237) .. " na chuva?",
                mood = "SCARED",
                reqRain = true
            },
            NIGHT = {
                text = "*kzzzzt*... Ficou tudo t" .. string.char(227) .. "o escuro l" .. string.char(225) .. " fora... T" .. string.char(244) .. " segurando o walkie-talkie embaixo do cobertor. Falta muito pra voc" .. string.char(234) .. " chegar em Irvington?",
                mood = "SCARED",
                reqNight = true
            },
            TREEHOUSE = {
                text = "*chiado*... Eu olhei pela janela do quarto e vi a casa na " .. string.char(225) .. "rvore no quintal... achei que vi uma sombra perto da cerca. Por favor, toma cuidado na estrada!",
                mood = "SCARED"
            },
            PARENTS_CAP = {
                text = "*kzzzzt*... Eu achei uma foto dos meus pais na estante e apertei a aba do meu bon" .. string.char(233) .. "... Meu pai sempre disse pra ser forte. N" .. string.char(227) .. "o demora pra chegar, t" .. string.char(225) .. " bom?",
                mood = "SCARED"
            },
            SUPPLIES = {
                text = "*chiado*... Minha garrafinha d'" .. string.char(225) .. "gua t" .. string.char(225) .. " quase no finzinho... t" .. string.char(244) .. " tentando n" .. string.char(227) .. "o beber tudo. Voc" .. string.char(234) .. " acha que consegue achar minha casa logo?",
                mood = "SCARED"
            },
            CONCERN = {
                text = "*kzzzzt*... Ei... voc" .. string.char(234) .. " t" .. string.char(225) .. " bem? As ruas devem estar t" .. string.char(227) .. "o perigosas... Se tiver muitos monstros na estrada, n" .. string.char(227) .. "o se arrisca " .. string.char(224) .. " toa por mim, t" .. string.char(225) .. "?",
                mood = "SCARED"
            }
        },
        STAGE_2 = {
            BARRICADES = {
                text = "*chiado*... *kzzzzt*... Eu t" .. string.char(244) .. " aqui dentro da casa olhando as t" .. string.char(225) .. "buas que voc" .. string.char(234) .. " colocou... Me sinto bem mais protegida com voc" .. string.char(234) .. " cuidando de mim!",
                mood = "SCARED"
            },
            CABINET = {
                text = "*kzzzzt*... Os livros de treino militar do meu pai ainda est" .. string.char(227) .. "o no arm" .. string.char(225) .. "rio... N" .. string.char(227) .. "o esquece de estudar tudo antes de viajar pra Louisville!",
                mood = "SCARED"
            }
        },
        STAGE_3 = {
            LOUISVILLE_BUILDING = {
                text = "*kzzzzt*... C" .. string.char(226) .. "mbio! Voc" .. string.char(234) .. " j" .. string.char(225) .. " conseguiu entrar no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville? Por favor, toma muito cuidado l" .. string.char(225) .. " dentro!",
                mood = "SCARED"
            },
            HOPE_PARENTS = {
                text = "*chiado*... Eu rezei tanto pelo meu pai Ed e pela minha m" .. string.char(227) .. "e Cristiane hoje... Voc" .. string.char(234) .. " acha que eles ainda est" .. string.char(227) .. "o no sagu" .. string.char(227) .. "o do aeroporto esperando a gente?",
                mood = "SCARED"
            }
        },
        STAGE_5 = {
            GRIEF = {
                text = "*solu" .. string.char(231) .. "o*... *kzzzzt*... Eu guardei o bilhete do meu pai e da minha m" .. string.char(227) .. "e bem guardadinho na mochila... Por favor, volta logo pra casa. Eu t" .. string.char(244) .. " com medo de ficar sozinha...",
                mood = "HEARTBROKEN"
            }
        }
    },
    EN = {
        STAGE_1 = {
            NAME_INQUIRY = {
                text = "*kzzzzt*... Over? I... just realized I still don't know your name. What should I call you when you get here?",
                mood = "SCARED",
                reqNameUnknown = true
            },
            RAIN = {
                text = "*static*... It's raining really hard on the roof of the house... the noise makes me scared of the walkers. Are you okay out there in the rain?",
                mood = "SCARED",
                reqRain = true
            },
            NIGHT = {
                text = "*kzzzzt*... It got so dark outside... I'm holding the walkie-talkie under my blanket. Is it going to take long for you to reach Irvington?",
                mood = "SCARED",
                reqNight = true
            },
            TREEHOUSE = {
                text = "*static*... I looked out my bedroom window and saw the treehouse in the yard... I thought I saw a shadow near the fence. Please be careful on the road!",
                mood = "SCARED"
            },
            PARENTS_CAP = {
                text = "*kzzzzt*... I found a picture of my parents on the shelf and pulled down the brim of my cap... My dad always told me to be strong. Don't take too long, okay?",
                mood = "SCARED"
            },
            SUPPLIES = {
                text = "*static*... My water bottle is almost empty... I'm trying not to drink it all. Do you think you can find my house soon?",
                mood = "SCARED"
            },
            CONCERN = {
                text = "*kzzzzt*... Hey... are you okay? The streets must be so dangerous... If there are too many walkers out there, don't risk your life for me, okay?",
                mood = "SCARED"
            }
        },
        STAGE_2 = {
            BARRICADES = {
                text = "*static*... *kzzzzt*... I'm inside the house looking at the barricades you put up... I feel so much safer with you looking out for me!",
                mood = "SCARED"
            },
            CABINET = {
                text = "*kzzzzt*... My dad's military training books and VHS tapes are still in the closet... Don't forget to study them before heading to Louisville!",
                mood = "SCARED"
            }
        },
        STAGE_3 = {
            LOUISVILLE_BUILDING = {
                text = "*kzzzzt*... Over! Did you make it into the Louisville Airport Lobby yet? Please be really careful in there!",
                mood = "SCARED"
            },
            HOPE_PARENTS = {
                text = "*static*... I prayed so hard for my dad Ed and my mom Cristiane today... Do you think they're still in the airport lobby waiting for us?",
                mood = "SCARED"
            }
        },
        STAGE_5 = {
            GRIEF = {
                text = "*sniffle*... *kzzzzt*... I tucked my parents' note safely inside my backpack... Please come back home soon. I'm scared to be alone now...",
                mood = "HEARTBROKEN"
            }
        }
    }
}

function LivingQuestState.getNextProactiveCall(player, qData)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local data = qData or LivingQuestState.getData()
    local stage = data.stage or LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY

    local isRaining = false
    pcall(function()
        if type(RainManager) == "table" and type(RainManager.isRaining) == "function" then
            isRaining = RainManager.isRaining()
        end
    end)

    local isNight = false
    pcall(function()
        if type(getGameTime) == "function" then
            local h = getGameTime():getHour()
            if h >= 21 or h < 6 then isNight = true end
        end
    end)

    local lang = data.preferredLanguage or "PT"
    local pool = (LivingQuestState.PROACTIVE_CALLS and LivingQuestState.PROACTIVE_CALLS[lang]) or (LivingQuestState.PROACTIVE_CALLS and LivingQuestState.PROACTIVE_CALLS.PT) or {}
    local list = {}

    if stage == LivingQuestState.STAGES.STAGE_0_BROADCAST or stage == LivingQuestState.STAGES.STAGE_1_HOUSE_JOURNEY then
        local s1 = pool.STAGE_1 or {}
        if not data.playerNameKnown and s1.NAME_INQUIRY then
            table.insert(list, s1.NAME_INQUIRY)
            table.insert(list, s1.NAME_INQUIRY) -- prioridade inicial
        end
        if isRaining and s1.RAIN then table.insert(list, s1.RAIN) end
        if isNight and s1.NIGHT then table.insert(list, s1.NIGHT) end
        if s1.TREEHOUSE then table.insert(list, s1.TREEHOUSE) end
        if s1.PARENTS_CAP then table.insert(list, s1.PARENTS_CAP) end
        if s1.SUPPLIES then table.insert(list, s1.SUPPLIES) end
        if s1.CONCERN then table.insert(list, s1.CONCERN) end
    elseif stage == LivingQuestState.STAGES.STAGE_2_CLEM_RESCUED then
        local s2 = pool.STAGE_2 or {}
        if s2.BARRICADES then table.insert(list, s2.BARRICADES) end
        if s2.CABINET then table.insert(list, s2.CABINET) end
    elseif stage == LivingQuestState.STAGES.STAGE_3_LOUISVILLE_SIEGE then
        local s3 = pool.STAGE_3 or {}
        if s3.LOUISVILLE_BUILDING then table.insert(list, s3.LOUISVILLE_BUILDING) end
        if s3.HOPE_PARENTS then table.insert(list, s3.HOPE_PARENTS) end
    elseif stage == LivingQuestState.STAGES.STAGE_5_TOLD_CLEM_BY_RADIO then
        local s5 = pool.STAGE_5 or {}
        if s5.GRIEF then table.insert(list, s5.GRIEF) end
    end

    if #list == 0 then return nil end

    data.proactiveCallIndex = ((tonumber(data.proactiveCallIndex) or 0) % #list) + 1
    local chosen = list[data.proactiveCallIndex]
    return chosen
end

-- =========================================================================
-- SCANNER DE VISAO 3D EM TEMPO REAL (FAZ A IA ENXERGAR O CENARIO REAL DO JOGO!)
-- =========================================================================

local function translateRoomNamePT(rawName)
    local r = string.lower(tostring(rawName or ""))
    if r == "" then return ("ao ar livre (na rua / quintal)") end
    if string.find(r, "kitchen") then return "dentro de uma cozinha"
    elseif string.find(r, "bedroom") then return "dentro de um quarto"
    elseif string.find(r, "bathroom") or string.find(r, "toilet") or string.find(r, "restroom") then return "dentro de um banheiro"
    elseif string.find(r, "living") then return "na sala de estar"
    elseif string.find(r, "dining") then return "na sala de jantar"
    elseif string.find(r, "garage") or string.find(r, "shed") then return "dentro de uma garagem"
    elseif string.find(r, "hall") or string.find(r, "foyer") or string.find(r, "corridor") then return "em um corredor interno"
    elseif string.find(r, "medical") or string.find(r, "clinic") or string.find(r, "pharmacy") or string.find(r, "hospital") then return ("dentro da cl" .. string.char(237) .. "nica m" .. string.char(233) .. "dica")
    elseif string.find(r, "police") or string.find(r, "gun") or string.find(r, "armory") or string.find(r, "security") then return "dentro da delegacia / armaria"
    elseif string.find(r, "office") then return ("dentro de um escrit" .. string.char(243) .. "rio")
    elseif string.find(r, "store") or string.find(r, "grocery") or string.find(r, "market") or string.find(r, "shop") then return "dentro de uma loja / mercado"
    elseif string.find(r, "storage") or string.find(r, "closet") or string.find(r, "warehouse") then return ("em um dep" .. string.char(243) .. "sito / despensa")
    elseif string.find(r, "laundry") then return "na lavanderia"
    elseif string.find(r, "class") or string.find(r, "school") then return "em uma sala de aula"
    elseif string.find(r, "bar") or string.find(r, "restaurant") or string.find(r, "cafe") then return "dentro de um restaurante / bar"
    end
    return ("dentro de um c" .. string.char(244) .. "modo interno (" .. rawName .. ")")
end

function LivingQuestState.scanLiveWorldVision(player, survivor, commMode)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil
    local sId = (s and s.id) or "survivor_clementine_01"

    local npcChar = nil
    if LivingWorldNPC then
        if type(LivingWorldNPC.findSurvivorChar) == "function" then
            npcChar = LivingWorldNPC.findSurvivorChar(sId)
        elseif sId == "survivor_clementine_01" or sId == "survivor_elena_01" then
            npcChar = LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena() or nil
        elseif LivingWorldNPC.findExistingCompanion then
            npcChar = LivingWorldNPC.findExistingCompanion(sId)
        end
    end

    local vision = {
        active = true,
        playerLocationDesc = "Knox County",
        npcLocationDesc = "Knox County",
        playerVisuals = "Sobrevivente",
        playerHeldItem = ("M" .. string.char(227) .. "os vazias"),
        playerPosture = ("Em p" .. string.char(233)),
        playerWounds = ("Sem ferimentos vis" .. string.char(237) .. "veis"),
        playerClothes = "",
        furnitureNearby = "",
        itemsNearby = "",
        corpsesNearby = 0,
        zombiesSummary = ("Nenhum zumbi vis" .. string.char(237) .. "vel neste exato momento"),
        nearbyVehicleDesc = "Nenhum carro visivel imediatamente ao lado",
        companionsPresent = "",
        npcHeldWeapon = ("M" .. string.char(227) .. "os vazias"),
        npcBackpackItems = "",
        timeAndWeatherDesc = "Dia"
    }

    if not p then return vision end

    local cell = type(getCell) == "function" and getCell() or nil
    local pX, pY, pZ = p:getX(), p:getY(), math.floor(p:getZ() or 0)
    local pTown = LivingQuestState.getTownAt(pX, pY)

    -- 1. Horario exato no relogio do jogo e clima
    local hourNum = 12
    local minNum = 0
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt then
            if type(gt.getHour) == "function" then hourNum = math.floor(tonumber(gt:getHour()) or 12) end
            if type(gt.getMinutes) == "function" then minNum = math.floor(tonumber(gt:getMinutes()) or 0) end
        end
    end
    local period = "Manh" .. string.char(227)
    if hourNum >= 12 and hourNum < 18 then period = "Tarde"
    elseif hourNum >= 18 and hourNum < 21 then period = "Anoitecer"
    elseif hourNum >= 21 or hourNum < 6 then period = "Noite escura" end

    local raining = (type(RainManager) == "table" and type(RainManager.isRaining) == "function" and RainManager.isRaining() == true)
    local weatherStr = raining and ("Chovendo l" .. string.char(225) .. " fora") or "Tempo sem chuva"
    vision.timeAndWeatherDesc = string.format("%02d:%02d (%s) | %s", hourNum, minNum, period, weatherStr)

    local function safeItemLabel(it, fallback)
        if not it then return fallback end
        if type(it.getDisplayName) == "function" then
            local dn = it:getDisplayName()
            if dn and dn ~= "" then return tostring(dn) end
        end
        if type(it.getName) == "function" then
            local nm = it:getName()
            if nm and nm ~= "" then return tostring(nm) end
        end
        if type(it.getType) == "function" then
            local tp = it:getType()
            if tp and tp ~= "" then return tostring(tp) end
        end
        return fallback
    end

    -- 2. O que a IA enxerga olhando para o JOGADOR (arma na mao, postura, sangue/curativos, roupas)
    local prim = type(p.getPrimaryHandItem) == "function" and p:getPrimaryHandItem() or nil
    local sec = type(p.getSecondaryHandItem) == "function" and p:getSecondaryHandItem() or nil
    if prim then
        vision.playerHeldItem = "Segurando " .. safeItemLabel(prim, "Arma/Item") .. (" na m" .. string.char(227) .. "o")
    elseif sec then
        vision.playerHeldItem = "Segurando " .. safeItemLabel(sec, "Item")
    else
        vision.playerHeldItem = ("De m" .. string.char(227) .. "os vazias (sem arma empunhada)")
    end

    if type(p.getVehicle) == "function" and p:getVehicle() ~= nil then
        vision.playerPosture = ("Sentado dentro de um ve" .. string.char(237) .. "culo")
    elseif type(p.isSneaking) == "function" and p:isSneaking() == true then
        vision.playerPosture = "Agachado em modo furtivo (sneaking)"
    elseif type(p.isSprinting) == "function" and p:isSprinting() == true then
        vision.playerPosture = "Correndo em alta velocidade (sprint)"
    elseif type(p.isRunning) == "function" and p:isRunning() == true then
        vision.playerPosture = "Correndo"
    elseif type(p.isAiming) == "function" and p:isAiming() == true then
        vision.playerPosture = "Mirando em posicao de combate"
    else
        vision.playerPosture = ("Em p" .. string.char(233))
    end

    local bd = type(p.getBodyDamage) == "function" and p:getBodyDamage() or nil
    if bd then
        local hp = (type(bd.getOverallBodyHealth) == "function" and math.floor(tonumber(bd:getOverallBodyHealth()) or 100)) or 100
        local bleedCount, bandageCount, scratchCount = 0, 0, 0
        local parts = type(bd.getBodyParts) == "function" and bd:getBodyParts() or nil
        if parts and type(parts.size) == "function" and type(parts.get) == "function" then
            for i = 0, parts:size() - 1 do
                local pt = parts:get(i)
                if pt then
                    if type(pt.bleeding) == "function" and pt:bleeding() == true then bleedCount = bleedCount + 1 end
                    if type(pt.bandaged) == "function" and pt:bandaged() == true then bandageCount = bandageCount + 1 end
                    if (type(pt.scratched) == "function" and pt:scratched() == true)
                        or (type(pt.isCut) == "function" and pt:isCut() == true) then
                        scratchCount = scratchCount + 1
                    end
                end
            end
        end
        local wParts = {}
        if bleedCount > 0 then table.insert(wParts, "SANGRANDO (" .. tostring(bleedCount) .. " ferimento(s) aberto(s)!)") end
        if bandageCount > 0 then table.insert(wParts, tostring(bandageCount) .. " curativo(s)/atadura(s) no corpo") end
        if scratchCount > 0 and bleedCount == 0 then table.insert(wParts, tostring(scratchCount) .. " arranhao/corte") end
        if #wParts == 0 then
            vision.playerWounds = ("Saud" .. string.char(225) .. "vel e sem ferimentos (Vida: ") .. tostring(hp) .. "%)"
        else
            vision.playerWounds = table.concat(wParts, ", ") .. " (Vida: " .. tostring(hp) .. "%)"
        end
    end

    local worn = type(p.getWornItems) == "function" and p:getWornItems() or nil
    if worn and type(worn.size) == "function" and type(worn.get) == "function" then
        local clothesList = {}
        for i = 0, math.min(worn:size() - 1, 6) do
            local wi = worn:get(i)
            local it = wi and type(wi.getItem) == "function" and wi:getItem() or nil
            if it then
                local dn = safeItemLabel(it, nil)
                if dn and dn ~= "" then
                    table.insert(clothesList, dn)
                end
            end
        end
        if #clothesList > 0 then
            vision.playerClothes = table.concat(clothesList, ", ")
        end
    end

    -- 3. Comodo exato do Jogador e do NPC
    local function describeSquareRoom(sq, townName, floorZ)
        local floorStr = (floorZ == 0) and ("T" .. string.char(233) .. "rreo") or (tostring(floorZ + 1) .. string.char(186) .. " andar")
        if not sq then return townName .. " (" .. floorStr .. ")" end
        local room = type(sq.getRoom) == "function" and sq:getRoom() or nil
        local rName = (room and type(room.getName) == "function" and room:getName()) or ""
        return translateRoomNamePT(rName) .. " no " .. floorStr .. " em " .. townName
    end

    local pSq = (type(p.getCurrentSquare) == "function" and p:getCurrentSquare())
        or (type(p.getSquare) == "function" and p:getSquare())
        or nil
    vision.playerLocationDesc = describeSquareRoom(pSq, pTown, pZ)
    if npcChar and type(npcChar.isDead) == "function" and not npcChar:isDead() then
        local nTown = LivingQuestState.getTownAt(npcChar:getX(), npcChar:getY())
        local nZ = math.floor((tonumber(npcChar:getZ()) or 0) + 0.5)
        local nSq = (type(npcChar.getCurrentSquare) == "function" and npcChar:getCurrentSquare())
            or (type(npcChar.getSquare) == "function" and npcChar:getSquare())
            or nil
        vision.npcLocationDesc = describeSquareRoom(nSq, nTown, nZ)
    else
        vision.npcLocationDesc = vision.playerLocationDesc
    end

    -- 4. Escaneia moveis, portas, janelas, escadas, cercas, itens no chao, veiculos e corpos ao redor (raio de 5 blocos)
    local centerChar = (npcChar and type(npcChar.isDead) == "function" and not npcChar:isDead() and commMode ~= "RADIO") and npcChar or p
    local cX = math.floor(tonumber(centerChar:getX()) or pX)
    local cY = math.floor(tonumber(centerChar:getY()) or pY)
    local cZ = math.floor((tonumber(centerChar:getZ()) or pZ) + 0.5)

    local bestVehicleDist = 999
    if type(p.getVehicle) == "function" and p:getVehicle() ~= nil then
        bestVehicleDist = 0
        vision.nearbyVehicleDesc = ("Dentro de um carro/ve" .. string.char(237) .. "culo agora")
    elseif type(p.getNearVehicle) == "function" and p:getNearVehicle() ~= nil then
        local nv = p:getNearVehicle()
        if nv and type(nv.getX) == "function" and type(nv.getY) == "function" then
            bestVehicleDist = math.sqrt((cX - nv:getX())^2 + (cY - nv:getY())^2)
            vision.nearbyVehicleDesc = ("H" .. string.char(225) .. " um carro/ve" .. string.char(237) .. "culo a ") .. string.format("%.1f", bestVehicleDist) .. " metros de distancia"
        end
    end

    if cell and type(cell.getGridSquare) == "function" then
        local seenFurniture = {}
        local furnitureList = {}
        local seenItems = {}
        local itemsList = {}
        local corpsesCount = 0

        local function addUnique(map, arr, label, maxCount)
            if not label or label == "" or map[label] or #arr >= (maxCount or 10) then return end
            map[label] = true
            table.insert(arr, label)
        end

        for dx = -5, 5 do
            for dy = -5, 5 do
                local sq = cell:getGridSquare(cX + dx, cY + dy, cZ)
                if sq then
                    if bestVehicleDist > 0 and type(sq.getVehicleContainer) == "function" then
                        local vCont = sq:getVehicleContainer()
                        if vCont and type(vCont.getX) == "function" and type(vCont.getY) == "function" then
                            local vd = math.sqrt((cX - vCont:getX())^2 + (cY - vCont:getY())^2)
                            if vd < bestVehicleDist then
                                bestVehicleDist = vd
                                vision.nearbyVehicleDesc = ("H" .. string.char(225) .. " um carro/ve" .. string.char(237) .. "culo a ") .. string.format("%.1f", vd) .. " metros de distancia"
                            end
                        end
                    end

                    if type(sq.HasStairs) == "function" and sq:HasStairs() == true then
                        addUnique(seenFurniture, furnitureList, "escada para outro andar", 10)
                    end
                    local bodies = type(sq.getDeadBodys) == "function" and sq:getDeadBodys() or nil
                    if bodies and type(bodies.size) == "function" then
                        corpsesCount = corpsesCount + (tonumber(bodies:size()) or 0)
                    end

                    -- Itens jogados visivelmente no chao
                    local wObjs = type(sq.getWorldObjects) == "function" and sq:getWorldObjects() or nil
                    if wObjs and type(wObjs.size) == "function" and type(wObjs.get) == "function" then
                        for i = 0, wObjs:size() - 1 do
                            local wo = wObjs:get(i)
                            local it = wo and type(wo.getItem) == "function" and wo:getItem() or nil
                            if it then
                                local dn = safeItemLabel(it, nil)
                                if dn then addUnique(seenItems, itemsList, dn .. (" (no ch" .. string.char(227) .. "o)"), 8) end
                            end
                        end
                    end

                    -- Objetos, moveis, portas, janelas e containers
                    local objs = type(sq.getObjects) == "function" and sq:getObjects() or nil
                    if objs and type(objs.size) == "function" and type(objs.get) == "function" then
                        for i = 0, objs:size() - 1 do
                            local obj = objs:get(i)
                            if obj then
                                if type(instanceof) == "function" and instanceof(obj, "IsoWindow") then
                                    local isBar = (type(obj.isBarricaded) == "function" and obj:isBarricaded() == true)
                                    local isSmash = (type(obj.isSmashed) == "function" and obj:isSmashed() == true)
                                    local isOp = (type(obj.IsOpen) == "function" and obj:IsOpen() == true)
                                    if isBar then addUnique(seenFurniture, furnitureList, ("janela barricada com t" .. string.char(225) .. "buas"), 10)
                                    elseif isSmash then addUnique(seenFurniture, furnitureList, "janela com vidro quebrado", 10)
                                    elseif isOp then addUnique(seenFurniture, furnitureList, "janela aberta", 10)
                                    else addUnique(seenFurniture, furnitureList, "janela", 10) end
                                elseif type(instanceof) == "function" and instanceof(obj, "IsoDoor") then
                                    local isBar = (type(obj.isBarricaded) == "function" and obj:isBarricaded() == true)
                                    local isOp = (type(obj.IsOpen) == "function" and obj:IsOpen() == true)
                                    if isBar then addUnique(seenFurniture, furnitureList, "porta barricada", 10)
                                    elseif isOp then addUnique(seenFurniture, furnitureList, "porta aberta", 10)
                                    else addUnique(seenFurniture, furnitureList, "porta fechada", 10) end
                                else
                                    local cont = type(obj.getContainer) == "function" and obj:getContainer() or nil
                                    if cont then
                                        local cType = string.lower(tostring((type(cont.getType) == "function" and cont:getType()) or ""))
                                        if string.find(cType, "fridge") or string.find(cType, "freezer") then addUnique(seenFurniture, furnitureList, "geladeira", 10)
                                        elseif string.find(cType, "stove") or string.find(cType, "microwave") then addUnique(seenFurniture, furnitureList, ("fog" .. string.char(227) .. "o"), 10)
                                        elseif string.find(cType, "wardrobe") or string.find(cType, "dresser") then addUnique(seenFurniture, furnitureList, "guarda-roupa", 10)
                                        elseif string.find(cType, "medicine") then addUnique(seenFurniture, furnitureList, ("arm" .. string.char(225) .. "rio de rem" .. string.char(233) .. "dios"), 10)
                                        elseif string.find(cType, "shelves") then addUnique(seenFurniture, furnitureList, "prateleiras", 10)
                                        elseif string.find(cType, "crate") then addUnique(seenFurniture, furnitureList, "caixotes", 10)
                                        elseif string.find(cType, "counter") or string.find(cType, "cupboard") or string.find(cType, "cabinet") then addUnique(seenFurniture, furnitureList, ("arm" .. string.char(225) .. "rio/balc" .. string.char(227) .. "o"), 10)
                                        end

                                        -- Amostra alguns itens reais dentro dos moveis proximos (ate 3 blocos)
                                        if math.abs(dx) <= 3 and math.abs(dy) <= 3 and type(cont.getItems) == "function" then
                                            local cItems = cont:getItems()
                                            if cItems and type(cItems.size) == "function" and type(cItems.get) == "function" then
                                                for ci = 0, math.min(cItems:size() - 1, 2) do
                                                    local cit = cItems:get(ci)
                                                    if cit then
                                                        local cdn = safeItemLabel(cit, nil)
                                                        if cdn then addUnique(seenItems, itemsList, cdn .. (" (no arm" .. string.char(225) .. "rio)"), 8) end
                                                    end
                                                end
                                            end
                                        end
                                    end

                                    local sp = type(obj.getSprite) == "function" and obj:getSprite() or nil
                                    local spName = string.lower(tostring((sp and type(sp.getName) == "function" and sp:getName()) or ""))
                                    local oName = string.lower(tostring((type(obj.getName) == "function" and obj:getName()) or ""))
                                    local combined = spName .. " " .. oName
                                    if string.find(combined, "bed") then addUnique(seenFurniture, furnitureList, "cama", 10)
                                    elseif string.find(combined, "couch") or string.find(combined, "sofa") then addUnique(seenFurniture, furnitureList, ("sof" .. string.char(225)), 10)
                                    elseif string.find(combined, "chair") then addUnique(seenFurniture, furnitureList, "cadeira", 10)
                                    elseif string.find(combined, "table") or string.find(combined, "desk") then addUnique(seenFurniture, furnitureList, "mesa", 10)
                                    elseif string.find(combined, "sink") then addUnique(seenFurniture, furnitureList, "pia", 10)
                                    elseif string.find(combined, "toilet") then addUnique(seenFurniture, furnitureList, ("vaso sanit" .. string.char(225) .. "rio"), 10)
                                    elseif string.find(combined, "tv") or string.find(combined, "television") then addUnique(seenFurniture, furnitureList, ("televis" .. string.char(227) .. "o"), 10)
                                    elseif string.find(combined, "fence") then addUnique(seenFurniture, furnitureList, "cerca", 10)
                                    elseif string.find(combined, "tree") then addUnique(seenFurniture, furnitureList, (string.char(225) .. "rvores"), 10)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        vision.corpsesNearby = corpsesCount
        vision.furnitureNearby = (#furnitureList > 0) and table.concat(furnitureList, ", ") or "ambiente aberto sem moveis proximos"
        vision.itemsNearby = (#itemsList > 0) and table.concat(itemsList, ", ") or "nenhum item solto visivel"

        -- 5. Zumbis visiveis em tempo real (distancia e direcao exata!)
        local zList = type(cell.getZombieList) == "function" and cell:getZombieList() or nil
        if zList and type(zList.size) == "function" and type(zList.get) == "function" then
            local count18 = 0
            local countClose5 = 0
            local nearestDist = 999
            local nearestDir = ""
            for i = 0, zList:size() - 1 do
                local z = zList:get(i)
                if z and type(z.isDead) == "function" and not z:isDead() then
                    local zMd = type(z.getModData) == "function" and z:getModData() or nil
                    if not zMd or not zMd.isLivingSurvivor then
                        local dz = math.abs((tonumber(z:getZ()) or 0) - cZ)
                        if dz <= 1.2 then
                            local dx = (tonumber(z:getX()) or cX) - cX
                            local dy = (tonumber(z:getY()) or cY) - cY
                            local d = math.sqrt(dx * dx + dy * dy)
                            if d <= 18.0 then
                                count18 = count18 + 1
                                if d <= 5.5 then countClose5 = countClose5 + 1 end
                                if d < nearestDist then
                                    nearestDist = d
                                    if math.abs(dx) > math.abs(dy) then
                                        nearestDir = (dx >= 0) and "a Leste" or "a Oeste"
                                    else
                                        nearestDir = (dy >= 0) and "ao Sul" or "ao Norte"
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if count18 == 0 then
                vision.zombiesSummary = ("Nenhum zumbi vis" .. string.char(237) .. "vel num raio de 18 metros (" .. string.char(225) .. "rea limpa no momento)")
            else
                vision.zombiesSummary = tostring(count18) .. (" zumbi(s) vis" .. string.char(237) .. "vel(is) ao redor! O mais pr" .. string.char(243) .. "ximo est" .. string.char(225) .. " a ")
                    .. string.format("%.1f", nearestDist) .. " metros (" .. nearestDir .. ")"
                    .. ((countClose5 > 0) and (" [PERIGO IMEDIATO: " .. tostring(countClose5) .. " muito perto!]") or "")
            end
        end
    end

    -- 6. Estado visual do proprio NPC (arma nas maos, itens na mochila) e outros companheiros presentes juntos
    if npcChar and type(npcChar.isDead) == "function" and not npcChar:isDead() then
        local nPrim = type(npcChar.getPrimaryHandItem) == "function" and npcChar:getPrimaryHandItem() or nil
        if nPrim then
            vision.npcHeldWeapon = safeItemLabel(nPrim, "Arma")
        end
        local nInv = type(npcChar.getInventory) == "function" and npcChar:getInventory() or nil
        local nItems = nInv and type(nInv.getItems) == "function" and nInv:getItems() or nil
        if nItems and type(nItems.size) == "function" and type(nItems.get) == "function" then
            local bList = {}
            for i = 0, math.min(nItems:size() - 1, 8) do
                local it = nItems:get(i)
                if it then
                    local dn = safeItemLabel(it, nil)
                    if dn then table.insert(bList, dn) end
                end
            end
            vision.npcBackpackItems = (#bList > 0) and table.concat(bList, ", ") or "mochila vazia"
        end
    end

    local presentNames = {}
    local knownNames = {}
    local qData = LivingQuestState.getData()
    local metPairs = (qData and type(qData.metSurvivorPairs) == "table") and qData.metSurvivorPairs or {}
    local myNormId = (sId == "survivor_elena_01") and "survivor_clementine_01" or sId
    local allCheck = {
        { id = "survivor_clementine_01", name = "Clarice",    role = "Garota protegida (12 anos)" },
        { id = "survivor_kenny_01",      name = "Frank",         role = "Veterano / Armeiro" },
        { id = "survivor_glenn_01",      name = "Daniel",    role = "Batedor / Mec" .. string.char(226) .. "nico" },
        { id = "survivor_maggie_01",     name = "Hannah", role = "M" .. string.char(233) .. "dica de Campo" },
        { id = "survivor_rick_01",       name = "Marcus Vance",   role = "Ex-Xerife / L" .. string.char(237) .. "der" }
    }
    for _, entry in ipairs(allCheck) do
        if entry.id ~= myNormId then
            local pKey = (myNormId < entry.id) and (myNormId .. "|" .. entry.id) or (entry.id .. "|" .. myNormId)
            local alreadyMet = (metPairs[pKey] == true)
            if alreadyMet then
                table.insert(knownNames, entry.name .. " (" .. entry.role .. ")")
            end
            if LivingWorldNPC and type(LivingWorldNPC.findSurvivorChar) == "function" then
                local ch = LivingWorldNPC.findSurvivorChar(entry.id)
                if ch and type(ch.isDead) == "function" and not ch:isDead() then
                    local dx = (tonumber(ch:getX()) or cX) - cX
                    local dy = (tonumber(ch:getY()) or cY) - cY
                    local dz = math.abs((tonumber(ch:getZ()) or cZ) - cZ)
                    local d = math.sqrt(dx * dx + dy * dy)
                    if dz <= 1.2 and d <= 18.0 then
                        local dirStr = ""
                        if math.abs(dx) > math.abs(dy) then
                            dirStr = (dx >= 0) and "a Leste" or "a Oeste"
                        else
                            dirStr = (dy >= 0) and "ao Sul" or "ao Norte"
                        end
                        local cPrim = type(ch.getPrimaryHandItem) == "function" and ch:getPrimaryHandItem() or nil
                        local weapStr = cPrim and (", segurando " .. safeItemLabel(cPrim, "arma")) or ""
                        local metTag = alreadyMet and (" [J" .. string.char(193) .. " SE CONHECEM]") or " [ACABOU DE VER NA VISAO 3D]"
                        table.insert(presentNames, entry.name .. " (" .. entry.role .. ", a " .. string.format("%.1f", d) .. "m " .. dirStr .. weapStr .. ")" .. metTag)
                    end
                end
            end
        end
    end
    vision.companionsPresent = (#presentNames > 0) and table.concat(presentNames, "; ") or "apenas voce e o jogador"
    vision.knownCompanions = (#knownNames > 0) and table.concat(knownNames, ", ") or "nenhum outro companheiro conhecido pessoalmente ainda"
    if LivingSocialSystem and type(LivingSocialSystem.getSummaryForSurvivor) == "function" then
        vision.socialMemorySummary = LivingSocialSystem.getSummaryForSurvivor(sId)
    else
        vision.socialMemorySummary = ""
    end
    if LivingWorldNPC and type(LivingWorldNPC.getRecentHeardSoundsSummary) == "function" then
        vision.recentSoundsHeard = LivingWorldNPC.getRecentHeardSoundsSummary()
    else
        vision.recentSoundsHeard = "Ambiente silencioso no momento"
    end

    return vision
end

-- Monta pacote completo de telemetria para o servidor Node.js (IA + Voz Infantil + Visao 3D em Tempo Real!)
function LivingQuestState.buildBridgeQuestContext(player, survivor, commMode)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local data = LivingQuestState.getData()
    local urg = LivingQuestState.getUrgencyInfo()
    local clem3D = (LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.findExistingElena()) or nil
    local prep = LivingQuestState.scanPlayerPreparation(p, clem3D)
    local sh = prep.safeHouse or data.safeHouseStatus or createDefaultSafeHouseStatus()
    local distHouseMeters, distHouseKm = LivingQuestState.getDistanceToClemHouse(p)
    local distSkyMeters, distSkyKm = LivingQuestState.getDistanceToSkyscraper(p)
    local pX = p and p:getX() or 0
    local pY = p and p:getY() or 0
    local pZ = p and math.floor(p:getZ() or 0) or 0

    local mode = commMode or "RADIO"
    local zombiesNearPlayer = p and LivingQuestState.countHostileZombiesNear(pX, pY, pZ, 18, 1) or 0

    local isRaining = false
    pcall(function()
        if type(RainManager) == "table" and type(RainManager.isRaining) == "function" then
            isRaining = RainManager.isRaining()
        end
    end)
    local isNight = false
    pcall(function()
        if type(getGameTime) == "function" then
            local h = getGameTime():getHour()
            if h >= 21 or h < 6 then isNight = true end
        end
    end)
    local pHealth = 100
    pcall(function()
        if p and p:getBodyDamage() then
            pHealth = math.floor(p:getBodyDamage():getOverallBodyHealth() or 100)
        end
    end)
    local charForename = ""
    pcall(function()
        if p and p:getDescriptor() then
            charForename = tostring(p:getDescriptor():getForename() or "")
        end
    end)

    data.dialogueCount = (tonumber(data.dialogueCount) or 0) + 1
    local sId = (survivor and survivor.id) or "survivor_clementine_01"
    local compLoc = LivingQuestState.COMPANION_LOCATIONS and LivingQuestState.COMPANION_LOCATIONS[sId] or nil

    local canClemFollow = false
    local distToClem = 9999
    if LivingWorldNPC and type(LivingWorldNPC.canClementineFollowPlayer) == "function" then
        canClemFollow, distToClem = LivingWorldNPC.canClementineFollowPlayer(p)
    elseif p and clem3D and not clem3D:isDead() then
        local dx = (p:getX() or 0) - (clem3D:getX() or 0)
        local dy = (p:getY() or 0) - (clem3D:getY() or 0)
        distToClem = math.sqrt(dx * dx + dy * dy)
        local dZ = math.abs((p:getZ() or 0) - (clem3D:getZ() or 0))
        canClemFollow = (distToClem <= 10.0 and dZ <= 1.5)
    end

    local liveVision = LivingQuestState.scanLiveWorldVision(p, survivor, mode)
    local psych = (LivingPsychology and type(LivingPsychology.buildTelemetry) == "function")
        and LivingPsychology.buildTelemetry(survivor, p, zombiesNearPlayer, isNight, isRaining)
        or nil
    local decisionsSummary = (LivingDecisions and type(LivingDecisions.getSummaryForAI) == "function")
        and LivingDecisions.getSummaryForAI()
        or ""
    local selectedLang = (LivingI18n and type(LivingI18n.getLang) == "function")
        and LivingI18n.getLang()
        or (data.selectedLanguage or "PT")

    return {
        survivorId = sId,
        communicationMode = mode,
        selectedLanguage = selectedLang,
        playerNearClementine = (canClemFollow == true),
        psychology = psych,
        playerDecisionsSummary = decisionsSummary,
        distanceToClementineMeters = math.floor(distToClem),
        liveVision = liveVision,
        frequency = (compLoc and compLoc.freqText) or LivingQuestState.CLEM_FREQUENCY_TEXT,
        stage = data.stage,
        act3Step = tonumber(data.act3Step) or 0,
        playerName = data.playerName or "",
        playerNameKnown = (data.playerNameKnown == true),
        characterForename = charForename,
        dialogueCount = tonumber(data.dialogueCount) or 1,
        environment = {
            isRaining = isRaining,
            isNight = isNight,
            playerHealth = pHealth
        },
        parentsFoundDead = (data.parentsFoundDead == true),
        toldClemParentsDead = (data.toldClemParentsDead == true),
        urgencyLevel = urg.level,
        daysSinceContact = urg.days,
        radioBatteryPercent = urg.batteryPercent,
        urgencySummary = urg.summary,
        suppliesDelivered = {
            waterFood = data.suppliesDelivered.waterFood == true,
            medical = data.suppliesDelivered.medical == true
        },
        safeHouse = {
            barricadedCount = sh.barricadedCount,
            totalPlanks = sh.totalPlanks,
            cabinetFood = sh.cabinetFood,
            cabinetWater = sh.cabinetWater,
            clemSafeIndoors = sh.clemSafeIndoors,
            readyBarricades = sh.readyBarricades,
            readyCabinetSupplies = sh.readyCabinetSupplies,
            readySafeHouse = sh.readySafeHouse
        },
        clemHouse = {
            name = LivingQuestState.CLEM_HOUSE.fullName,
            city = LivingQuestState.CLEM_HOUSE.city,
            distanceMeters = distHouseMeters,
            distanceKm = distHouseKm
        },
        skyscraper = {
            name = LivingQuestState.SKYSCRAPER.fullName,
            city = LivingQuestState.SKYSCRAPER.city,
            topFloor = LivingQuestState.SKYSCRAPER.displayFloor,
            distanceMeters = distSkyMeters,
            distanceKm = distSkyKm
        },
        playerStatus = {
            town = LivingQuestState.getTownAt(pX, pY),
            distanceToHouseMeters = distHouseMeters,
            distanceToHouseKm = distHouseKm,
            distanceMeters = distSkyMeters,
            distanceKm = distSkyKm,
            currentFloor = pZ + 1,
            zombiesNearPlayer = zombiesNearPlayer
        },
        preparation = {
            zombieKills = prep.zombieKills,
            bestCombatSkill = prep.bestCombatSkill,
            bestCombatSkillName = prep.bestCombatSkillName,
            aimingSkill = prep.aimingSkill,
            carpentrySkill = prep.carpentrySkill,
            readyCombatTraining = prep.readyCombatTraining,
            firearms = prep.firearms,
            meleeWeapons = prep.meleeWeapons,
            ammoItems = prep.ammoItems,
            medicalItems = prep.medicalItems,
            foodItems = prep.foodItems,
            waterSources = prep.waterSources,
            hasNearbyVehicle = prep.hasNearbyVehicle,
            vehicleFuelPercent = prep.vehicleFuelPercent,
            fuelCans = prep.fuelCans,
            readyWeapons = prep.readyWeapons,
            readyMedical = prep.readyMedical,
            readyFoodWater = prep.readyFoodWater,
            readyVehicleFuel = prep.readyVehicleFuel,
            missingList = prep.missingList,
            isFullyPrepared = prep.isFullyPrepared
        }
    }
end

-- Calcula direcao cardinal e distancia em tempo real para qualquer ponto (X, Y)
function LivingQuestState.getDirectionAndDistanceToPoint(player, targetX, targetY)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p then return 0, 0, "Desconhecido", "-" end
    local px = p:getX()
    local py = p:getY()
    local dx = (tonumber(targetX) or LivingQuestState.CLEM_HOUSE.x) - px
    local dy = (tonumber(targetY) or LivingQuestState.CLEM_HOUSE.y) - py
    local distTiles = math.sqrt(dx * dx + dy * dy)
    local distKm = distTiles / 1000.0

    local angleDeg = math.atan2(dy, dx) * (180.0 / math.pi)
    local dirLabel = "Norte"
    local arrow = "^"
    if angleDeg >= -22.5 and angleDeg < 22.5 then
        dirLabel = "Leste" arrow = ">"
    elseif angleDeg >= 22.5 and angleDeg < 67.5 then
        dirLabel = "Sudeste" arrow = "SE"
    elseif angleDeg >= 67.5 and angleDeg < 112.5 then
        dirLabel = "Sul" arrow = "v"
    elseif angleDeg >= 112.5 and angleDeg < 157.5 then
        dirLabel = "Sudoeste" arrow = "SO"
    elseif angleDeg >= 157.5 or angleDeg < -157.5 then
        dirLabel = "Oeste" arrow = "<"
    elseif angleDeg >= -157.5 and angleDeg < -112.5 then
        dirLabel = "Noroeste" arrow = "NO"
    elseif angleDeg >= -112.5 and angleDeg < -67.5 then
        dirLabel = "Norte" arrow = "^"
    elseif angleDeg >= -67.5 and angleDeg < -22.5 then
        dirLabel = "Nordeste" arrow = "NE"
    end
    return math.floor(distTiles), distKm, dirLabel, arrow
end

-- Calcula direcao cardinal e distancia em tempo real para a Casa da Clementine em Irvington
function LivingQuestState.getHouseDirectionAndDistance(player)
    return LivingQuestState.getDirectionAndDistanceToPoint(player, LivingQuestState.CLEM_HOUSE.x, LivingQuestState.CLEM_HOUSE.y)
end

-- Abre o Mapa Mundial do PZ focado em um Sobrevivente do Ato III (Kenny, Glenn & Maggie ou Rick)
function LivingQuestState.showCompanionOnWorldMap(player, survivorId)
    local loc = LivingQuestState.COMPANION_LOCATIONS[survivorId]
    if not loc then return end
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local pNum = p and p:getPlayerNum() or 0
    local targetX = loc.x
    local targetY = loc.y

    if ISWorldMap and ISWorldMap.ShowWorldMap then
        ISWorldMap.ShowWorldMap(pNum, targetX, targetY, 19.0)
        if ISWorldMap_instance and ISWorldMap_instance.mapAPI then
            local symAPI = ISWorldMap_instance.mapAPI:getSymbolsAPI()
            LivingQuestState.companionSymbolsAdded = LivingQuestState.companionSymbolsAdded or {}
            if symAPI and not LivingQuestState.companionSymbolsAdded[survivorId] then
                LivingQuestState.companionSymbolsAdded[survivorId] = true
                local layerID = symAPI:getDefaultTextLayerID()
                local note = symAPI:addUntranslatedText(loc.name .. " (" .. loc.freqText .. ")", layerID, targetX, targetY)
                if note then
                    note:setRGBA(0.95, 0.75, 0.25, 1.0)
                    note:setAnchor(0.5, 0.5)
                end
            end
        end
    end

    if p and p.Say then
        p:Say(LivingFixText(loc.name .. (" est" .. string.char(225) .. " em ") .. loc.placeName .. " (" .. loc.city .. " - " .. tostring(targetX) .. ", " .. tostring(targetY) .. (" | R" .. string.char(225) .. "dio ") .. loc.freqText .. ")."))
    end
end

-- Abre o Mapa Mundial do PZ focado na Casa da Clementine em Irvington (1978, 14382)
function LivingQuestState.showHouseOnWorldMap(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local pNum = p and p:getPlayerNum() or 0
    local targetX = LivingQuestState.CLEM_HOUSE.x
    local targetY = LivingQuestState.CLEM_HOUSE.y

    if ISWorldMap and ISWorldMap.ShowWorldMap then
        ISWorldMap.ShowWorldMap(pNum, targetX, targetY, 19.0)
        if ISWorldMap_instance and ISWorldMap_instance.mapAPI then
            local symAPI = ISWorldMap_instance.mapAPI:getSymbolsAPI()
            if symAPI and not LivingQuestState.mapSymbolAdded then
                LivingQuestState.mapSymbolAdded = true
                local layerID = symAPI:getDefaultTextLayerID()
                local note = symAPI:addUntranslatedText("Casa da Clarice (102.2 MHz)", layerID, targetX, targetY)
                if note then
                    note:setRGBA(0.15, 0.85, 0.45, 1.0)
                    note:setAnchor(0.5, 0.5)
                end
            end
        end
    end

    if p and p.Say then
        p:Say(LivingFixText(("Clarice est" .. string.char(225) .. " em Irvington nas coordenadas (1978, 14382), perto da casa na " .. string.char(225) .. "rvore no quintal.")))
    end
end

-- =========================================================================
-- CARTA EMOCIONANTE DOS PAIS DA CLEMENTINE (ED E DIANA)
-- =========================================================================

LivingQuestState.PARENTS_LETTER_ITEM_NAME = ("Carta de Despedida dos Pais da Clarice (Guilherme (Gui) e Cristiane (Cris))")

LivingQuestState.PARENTS_LETTER_FULL_TEXT = (
    "Para a nossa querida filha Clarice,\n\n"
    .. "Se algu" .. string.char(233) .. "m de bom cora" .. string.char(231, 227) .. "o encontrar esta carta aqui no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville, imploramos: entregue-a em m" .. string.char(227) .. "os para a nossa pequena Clarice em nossa casa em Irvington.\n\n"
    .. "\"Minha doce Clarice, nosso voo pousou em Louisville, mas o aeroporto foi tomado por aqueles monstros. Eu e sua m" .. string.char(227) .. "e tentamos correr at" .. string.char(233) .. " um carro para voltar para voc" .. string.char(234) .. " e para a sua bab" .. string.char(225) .. ", mas fomos mordidos protegendo um ao outro... Estamos abra" .. string.char(231) .. "ados aqui no ch" .. string.char(227) .. "o usando nossas " .. string.char(250) .. "ltimas for" .. string.char(231) .. "as para escrever para voc" .. string.char(234) .. ".\n\n"
    .. "Por favor, n" .. string.char(227) .. "o deixe a tristeza apagar o seu brilho, meu amor. Voc" .. string.char(234) .. " sempre foi a menina mais doce, esperta e corajosa deste mundo. Continue usando o bon" .. string.char(233) .. " azul e branco do papai para sentir meu abra" .. string.char(231) .. "o, lembre-se das can" .. string.char(231, 245) .. "es que a mam" .. string.char(227) .. "e cantava para voc" .. string.char(234) .. " dormir, e acima de tudo: segure firme a m" .. string.char(227) .. "o da pessoa boa que atravessou este inferno para te entregar esta carta. Agora ela " .. string.char(233) .. " a sua nova fam" .. string.char(237) .. "lia e o seu anjo da guarda.\n\n"
    .. "Viva por n" .. string.char(243) .. "s, cres" .. string.char(231) .. "a forte e nunca perca a bondade do seu cora" .. string.char(231, 227) .. "o. N" .. string.char(243) .. "s te amamos mais do que a pr" .. string.char(243) .. "pria vida, hoje e por toda a eternidade.\n"
    .. "Com todo o nosso amor, Papai (Ed) e Mam" .. string.char(227) .. "e (Cristiane, chamada carinhosamente de Cris).\""
)

LivingQuestState.CLEM_READS_LETTER_SPEECH = (
    "*pegando a carta com as m" .. string.char(227) .. "ozinhas tremendo*... " .. string.char(201) .. " a letra da mam" .. string.char(227) .. "e e do papai! Deixa eu ler em voz alta pra voc" .. string.char(234) .. "... "
    .. "'Minha doce Clarice, nosso voo pousou em Louisville, mas fomos mordidos no sagu" .. string.char(227) .. "o tentando voltar para voc" .. string.char(234) .. "... "
    .. "Por favor, n" .. string.char(227) .. "o deixe a tristeza apagar o seu brilho, meu amor. Continue usando o bon" .. string.char(233) .. " do papai, lembre-se das can" .. string.char(231, 245) .. "es da mam" .. string.char(227) .. "e, e segure firme a m" .. string.char(227) .. "o da pessoa boa que te entregou esta carta, agora ela " .. string.char(233) .. " a sua nova fam" .. string.char(237) .. "lia. "
    .. "Viva por n" .. string.char(243) .. "s, n" .. string.char(243) .. "s te amamos mais do que a pr" .. string.char(243) .. "pria vida, para sempre. Papai e Mam" .. string.char(227) .. "e...' "
    .. "*solu" .. string.char(231) .. "ando muito e te abra" .. string.char(231) .. "ando bem forte* Obrigada por trazer a " .. string.char(250) .. "ltima carta deles pra mim... Eu prometo ser forte por eles e nunca vou te abandonar!"
)

function LivingQuestState.configureParentsLetterItem(item)
    if not item then return nil end
    pcall(function()
        if type(item.setName) == "function" then
            item:setName(LivingFixText(LivingQuestState.PARENTS_LETTER_ITEM_NAME))
        end
        if type(item.getModData) == "function" then
            local md = item:getModData()
            if md then
                md.isClemParentsLetter = true
            end
        end
        if type(item.addPage) == "function" then
            item:addPage(1, LivingFixText(LivingQuestState.PARENTS_LETTER_FULL_TEXT))
        end
        if type(item.setCustomName) == "function" then
            item:setCustomName(true)
        end
    end)
    return item
end

function LivingQuestState.isParentsLetterItem(item)
    if not item then return false end
    local isLetter = false
    pcall(function()
        if type(item.getModData) == "function" then
            local md = item:getModData()
            if md and md.isClemParentsLetter == true then
                isLetter = true
                return
            end
        end
        if type(item.getName) == "function" then
            local nm = string.lower(tostring(item:getName() or ""))
            if string.find(nm, "despedida", 1, true) or string.find(nm, "ed e diana", 1, true) or string.find(nm, "bilhete ensanguentado", 1, true) or string.find(nm, "carta dos pais", 1, true) then
                isLetter = true
            end
        end
    end)
    return isLetter
end

function LivingQuestState.findParentsLetterInInventory(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    if not p or type(p.getInventory) ~= "function" then return nil end
    local found = nil
    pcall(function()
        local inv = p:getInventory()
        local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
        if items then
            for i = 0, items:size() - 1 do
                local it = items:get(i)
                if LivingQuestState.isParentsLetterItem(it) then
                    found = it
                    return
                end
            end
        end
    end)
    return found
end

function LivingQuestState.giveParentsLetterToPlayer(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local data = LivingQuestState.getData()
    data.hasParentsLetter = true
    if not p or type(p.getInventory) ~= "function" then return nil end

    local existing = LivingQuestState.findParentsLetterInInventory(p)
    if existing then
        LivingQuestState.configureParentsLetterItem(existing)
        return existing
    end

    local created = nil
    pcall(function()
        local inv = p:getInventory()
        local candidates = { "Base.Note", "Base.SheetPaper2", "Base.Notebook" }
        for _, t in ipairs(candidates) do
            created = inv:AddItem(t)
            if created then break end
        end
        if created then
            LivingQuestState.configureParentsLetterItem(created)
        end
    end)
    return created
end

function LivingQuestState.playerCanDeliverParentsLetter(player)
    local data = LivingQuestState.getData()
    if data.letterDeliveredToClem == true then
        return false
    end
    if data.parentsFoundDead == true or data.hasParentsLetter == true then
        return true
    end
    if LivingQuestState.findParentsLetterInInventory(player) ~= nil then
        data.hasParentsLetter = true
        return true
    end
    return false
end

function LivingQuestState.openParentsLetterReader(player)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local data = LivingQuestState.getData()
    data.hasParentsLetter = true

    local richText = " <CENTRE> <SIZE:medium> <RGB:0.98,0.85,0.45> CARTA DE DESPEDIDA DE ED E DIANA <LINE> <SIZE:small> <RGB:0.75,0.80,0.85> (Encontrada junto aos corpos dos pais da Clarice no Aeroporto de Louisville) <LINE> <LINE> "
        .. "<LEFT> <RGB:0.95,0.95,0.92> "
        .. string.gsub(LivingFixText(LivingQuestState.PARENTS_LETTER_FULL_TEXT), "\n", " <LINE> ")
        .. " <LINE> <LINE> <CENTRE> <RGB:0.45,0.95,0.65> [Entregue esta carta pessoalmente para a Clarice para que ela leia!]"

    if type(ISModalRichText) == "table" and type(ISModalRichText.new) == "function" then
        local sw = (type(getCore) == "function" and getCore() and getCore():getScreenWidth()) or 1280
        local sh = (type(getCore) == "function" and getCore() and getCore():getScreenHeight()) or 720
        local w, h = 540, 390
        local modal = ISModalRichText:new(math.floor((sw - w) / 2), math.floor((sh - h) / 2), w, h, richText, false, nil, nil)
        modal:initialise()
        modal.backgroundColor = { r = 0.07, g = 0.08, b = 0.10, a = 0.96 }
        modal:addToUIManager()
        return modal
    elseif p then
        LivingPlayerSay(p, LivingQuestState.PARENTS_LETTER_FULL_TEXT)
    end
    return nil
end

-- Entrega a carta em maos para a Clementine: ELA SO LE A CARTA QUANDO O JOGADOR ENTREGA!
function LivingQuestState.deliverParentsLetterToClem(player, survivor)
    local p = player or (type(getPlayer) == "function" and getPlayer() or nil)
    local data = LivingQuestState.getData()
    local s = survivor or (LivingSurvivorData and LivingSurvivorData.getOrCreateMock and LivingSurvivorData.getOrCreateMock()) or nil

    data.hasParentsLetter = true
    data.parentsFoundDead = true
    data.toldClemParentsDead = true
    data.letterDeliveredToClem = true
    if data.stage ~= LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND then
        data.stage = LivingQuestState.STAGES.STAGE_6_GUARDIAN_BOND
        if (tonumber(data.act3Step) or 0) < 1 then
            data.act3Step = 1
        end
    end

    if s then
        s.trust = s.trust or { playerLevel = 55 }
        s.trust.playerLevel = math.min(100, (tonumber(s.trust.playerLevel) or 55) + 25)

        if LivingSurvivorData and LivingSurvivorData.addMessage then
            LivingSurvivorData.addMessage(
                s,
                ("Voc" .. string.char(234)),
                true,
                LivingFixText(("Clarice... eu trouxe esta carta que seu pai Ed e sua m" .. string.char(227) .. "e Cristiane deixaram para voc" .. string.char(234) .. " l" .. string.char(225) .. " no Sagu" .. string.char(227) .. "o do Aeroporto de Louisville. Toma, " .. string.char(233) .. " sua... pode ler."))
            )
            LivingSurvivorData.addMessage(
                s,
                "Carta Entregue",
                false,
                LivingFixText(("[Voc" .. string.char(234) .. " entregou a Carta de Despedida de Guilherme (Gui) e Cristiane (Cris) nas m" .. string.char(227) .. "os da Clarice. Com os olhos cheios de l" .. string.char(225) .. "grimas, ela abre o papel dobrado e come" .. string.char(231) .. "a a ler a carta em voz alta para voc" .. string.char(234) .. "...]")),
                true
            )
            LivingSurvivorData.addMessage(
                s,
                "Clarice (Lendo a Carta dos Pais)",
                false,
                LivingFixText(LivingQuestState.CLEM_READS_LETTER_SPEECH)
            )
        end
        LivingQuestState.syncSurvivorToSave(s)
    end

    if LivingWorldNPC and LivingWorldNPC.findExistingElena and LivingWorldNPC.playVisualAnimation then
        local clem = LivingWorldNPC.findExistingElena()
        if clem and not clem:isDead() then
            LivingWorldNPC.playVisualAnimation(clem, "ALifeHeadBow", "bow_head", 2800)
        end
    end

    if LivingWorldNPC and LivingWorldNPC.sayOverhead then
        LivingWorldNPC.sayOverhead(("Clarice: *chorando e lendo a carta dos pais* 'Minha doce Clarice... continue usando o bon" .. string.char(233) .. " do papai e segure firme a m" .. string.char(227) .. "o de quem te entregou esta carta... N" .. string.char(243) .. "s te amamos para sempre!'"))
    end

    -- Dispara a voz infantil emocionante da Clementine lendo a carta dos pais para o jogador!
    if LivingBridgeClient and LivingBridgeClient.sendProactiveVoice then
        LivingBridgeClient.sendProactiveVoice(LivingFixText(LivingQuestState.CLEM_READS_LETTER_SPEECH), "CRYING")
    end

    if LivingRadioClient and LivingRadioClient.syncUnlockedPresetsToNearbyRadios then
        LivingRadioClient.syncUnlockedPresetsToNearbyRadios(p)
    end

    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance:getIsVisible() then
        LivingDialogueUI.instance:updateRadioSwitcherButtons()
        LivingDialogueUI.instance:updateQuickButtonLabels()
        LivingDialogueUI.instance:refreshDialogueDisplay()
    end

    return true
end

if type(Events) == "table" and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(function()
        LivingQuestState._fallbackData = nil
    end)
end

return LivingQuestState
