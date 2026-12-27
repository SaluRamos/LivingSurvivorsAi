--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingSurvivorData.lua
    Descricao: Modelo de dados para os sobreviventes e Lore Oficial da Clementine (12 anos):
               - Sozinha em sua casa distante em Irvington (com sua casa na arvore no quintal)
                 segurando o Walkie-Talkie (102.2 MHz) que o pai deixou;
               - Pede ajuda incansavelmente para encontrar os pais (Ed e Diana), que falaram
                 com ela pela ultima vez presos no 27o andar do Edificio Bateman em Louisville.
--]]

require "LivingQuestState"
require "LivingRoster"

LivingSurvivorData = {}
LivingSurvivorData.Survivors = {}

-- Categorias de confianca baseadas no valor de 0 a 100
function LivingSurvivorData.getTrustInfo(level)
    level = math.max(0, math.min(100, level or 55))
    if level < 25 then
        return {
            category = LivingFixText(("Magoada / Com Medo de Voc" .. string.char(234))),
            label = LivingFixText("Assustada"),
            r = 0.9, g = 0.2, b = 0.2,
            behavior = LivingFixText(("Com medo e magoada; amea" .. string.char(231) .. "a desligar o walkie-talkie ou se afastar."))
        }
    elseif level < 45 then
        return {
            category = LivingFixText("Desconfiada"),
            label = LivingFixText("Arisca"),
            r = 0.9, g = 0.55, b = 0.15,
            behavior = LivingFixText(("Lembra do conselho dos pais para n" .. string.char(227) .. "o confiar f" .. string.char(225) .. "cil em estranhos."))
        }
    elseif level < 70 then
        return {
            category = LivingFixText(("Cautelosa / Esperan" .. string.char(231) .. "osa")),
            label = LivingFixText(("Esperan" .. string.char(231) .. "osa")),
            r = 0.9, g = 0.85, b = 0.2,
            behavior = LivingFixText("Fala pelo walkie-talkie e implora ajuda para ser resgatada da casa em Irvington.")
        }
    elseif level < 90 then
        return {
            category = LivingFixText("Confiante"),
            label = LivingFixText("Confiante"),
            r = 0.3, g = 0.8, b = 0.35,
            behavior = LivingFixText(("Confia em voc" .. string.char(234) .. " como protetor e segue suas orienta" .. string.char(231, 245) .. "es."))
        }
    else
        return {
            category = LivingFixText(("V" .. string.char(237) .. "nculo de Fam" .. string.char(237) .. "lia")),
            label = LivingFixText(("Fam" .. string.char(237) .. "lia")),
            r = 0.2, g = 0.85, b = 0.75,
            behavior = LivingFixText(("V" .. string.char(234) .. " voc" .. string.char(234) .. " como sua " .. string.char(250) .. "nica fam" .. string.char(237) .. "lia no apocalipse."))
        }
    end
end

-- Fabrica da Clementine (12 anos) com a Lore Oficial de 2 Atos (Irvington -> Saguao do Aeroporto de Louisville)
function LivingSurvivorData.createDefaultMock()
    local survivor = {
        id = "survivor_clementine_01",
        forename = "Clarice",
        surname = "",
        fullname = "Clarice",
        profession = LivingFixText("Garota Sobrevivente (12 anos)"),
        gender = "Feminino",
        age = 12,

        -- Personalidade e Lore Oficial: Ato I sem spoilers de Louisville
        personality = {
            trait = LivingFixText("Garota de 12 anos corajosa, doce, observadora e assustada esperando por socorro"),
            tone = LivingFixText(("Voz infantil emotiva e sincera; pede socorro para sair da casa cercada de monstros em Irvington, e teme perder voc" .. string.char(234) .. " tamb" .. string.char(233) .. "m")),
            backstory = LivingFixText(("Quando os pais da Clarice (Guilherme (Gui) e Cristiane (Cris)) estavam voltando de viagem pelo Aeroporto de Louisville, ela ficou em casa em Irvington com a bab" .. string.char(225) .. ". Durante o surto, a bab" .. string.char(225) .. " morreu e Clarice ficou sozinha trancada dentro de casa perto de sua casa na " .. string.char(225) .. "rvore no quintal, usando o bon" .. string.char(233) .. " azul e branco do pai e o walkie-talkie na 102.2 MHz.")),
            speechStyle = LivingFixText(("Fala em portugu" .. string.char(234) .. "s brasileiro como uma menina doce e sens" .. string.char(237) .. "vel de 12 anos. Chama os zumbis de 'monstros' ou 'infectados', conta que a bab" .. string.char(225) .. " morreu e que fala com carinho e saudade do pai (Guilherme, chamado carinhosamente de Gui) e da m" .. string.char(227) .. "e (Cristiane, chamada carinhosamente de Cris)."))
        },

        -- Necessidades fisiologicas
        needs = {
            hunger = 45,
            thirst = 40,
            fatigue = 50,
            health = 92
        },

        -- Confianca no jogador (0 a 100)
        trust = {
            playerLevel = 55,
            notes = LivingFixText(("Espera que algu" .. string.char(233) .. "m bom venha busc" .. string.char(225) .. "-la em Irvington e a tire do perigo."))
        },

        -- Estado fisico e localizacao
        state = {
            currentOrder = "Aguardando",
            location = LivingFixText(("Casa com Casa na " .. string.char(193) .. "rvore (Sub" .. string.char(250) .. "rbio de Irvington - Sudoeste)")),
            equippedWeapon = LivingFixText("Martelo Pequeno & Walkie-Talkie do Pai (102.2 MHz)")
        },

        -- Primeira mensagem ouvida ao sintonizar o Walkie-Talkie em 102.2 MHz (Sem Spoilers de Louisville!)
        dialogueHistory = {
            {
                sender = "Clarice [102.2 MHz]",
                isPlayer = false,
                text = LivingFixText(("*KZZZT*... Al" .. string.char(244) .. "? Papai? Mam" .. string.char(227) .. "e?! ... Ah, voc" .. string.char(234) .. " n" .. string.char(227) .. "o " .. string.char(233) .. " meu pai... Oi! Meu nome " .. string.char(233) .. " Clarice, eu tenho 12 anos. Eu fiquei com a minha bab" .. string.char(225) .. " enquanto meus pais voltavam de viagem, mas a bab" .. string.char(225) .. " morreu e eu fiquei sozinha trancada aqui dentro da minha casa em Irvington, perto da minha casa na " .. string.char(225) .. "rvore... A comida est" .. string.char(225) .. " acabando e tem monstros l" .. string.char(225) .. " fora! Por favor, vem me buscar!"))
            }
        },

        -- Missoes vinculadas a campanha (Ato I: Resgate em Irvington)
        quests = {
            available = {
                id = "quest_clementine_campaign",
                title = LivingFixText("O Resgate de Clarice em Irvington"),
                description = LivingFixText("Resgate a jovem Clarice (12 anos) em sua casa distante em Irvington antes que os monstros quebrem as defesas."),
                reward = LivingFixText("Companheira sobrevivente e pistas sobre o paradeiro dos pais.")
            }
        }
    }
    return survivor
end

-- Fabrica do Kenny (O Veterano Militar / Armeiro em Rosewood - Radio 94.8 MHz)
function LivingSurvivorData.createKennyMock()
    return {
        id = "survivor_kenny_01",
        forename = "Frank",
        surname = "",
        fullname = "Frank",
        profession = LivingFixText("Veterano Militar / Armeiro"),
        gender = "Masculino",
        age = 50,
        personality = {
            trait = LivingFixText(("Veterano calejado, explosivo, desconfiado, mas ferozmente leal " .. string.char(224) .. " fam" .. string.char(237) .. "lia e crian" .. string.char(231) .. "as")),
            tone = LivingFixText(("Voz r" .. string.char(250) .. "stica, rouca e firme; aponta a arma para desconhecidos at" .. string.char(233) .. " provarem que protegem os seus")),
            backstory = LivingFixText(("Ap" .. string.char(243) .. "s perder sua esposa Katjaa e seu filho meu filho no surto, Frank trancou-se na Delegacia de Pol" .. string.char(237) .. "cia e Armaria de Rosewood (8066, 11735) vigiando armas e muni" .. string.char(231, 245) .. "es na frequ" .. string.char(234) .. "ncia 94.8 MHz.")),
            speechStyle = LivingFixText(("Fala direta de veterano ('parceiro', 'escuta aqui'). S" .. string.char(243) .. " aceita se juntar a quem protege crian" .. string.char(231) .. "as como a Clarice (precisa atingir 60% de confian" .. string.char(231) .. "a)."))
        },
        needs = { hunger = 35, thirst = 30, fatigue = 35, health = 98 },
        trust = {
            playerLevel = 22,
            notes = LivingFixText(("Desconfiado e armado. Conven" .. string.char(231) .. "a-o (60%+ de confian" .. string.char(231) .. "a) falando sobre proteger a Clarice e formar uma fam" .. string.char(237) .. "lia leal!"))
        },
        state = {
            currentOrder = "Aguardando",
            location = LivingFixText(("Delegacia de Pol" .. string.char(237) .. "cia de Rosewood (8066, 11735)")),
            equippedWeapon = LivingFixText(("Espingarda T" .. string.char(225) .. "tica & R" .. string.char(225) .. "dio 94.8 MHz"))
        },
        dialogueHistory = {
            {
                sender = "Frank [94.8 MHz]",
                isPlayer = false,
                text = LivingFixText(("*KZZZT*... Parado a" .. string.char(237) .. " na linha, parceiro! Aqui " .. string.char(233) .. " o Frank na Delegacia de Rosewood. Tenho espingarda carregada e n" .. string.char(227) .. "o confio em estranhos desde que perdi minha esposa Katjaa e meu filho... Quem " .. string.char(233) .. " voc" .. string.char(234) .. " e o que quer aqui?!"))
            }
        }
    }
end

-- Fabrica do Glenn Rhee (O Mecanico & Batedor em Riverside junto com a Maggie - Radio 98.6 MHz)
function LivingSurvivorData.createGlennMock()
    return {
        id = "survivor_glenn_01",
        forename = "Daniel",
        surname = "",
        fullname = "Daniel",
        profession = LivingFixText(("Mec" .. string.char(226) .. "nico & Batedor")),
        gender = "Masculino",
        age = 30,
        personality = {
            trait = LivingFixText((string.char(193) .. "gil, esperto com motores e rotas de fuga, e extremamente protetor com sua esposa Hannah")),
            tone = LivingFixText(("Voz jovem, alerta e cautelosa; n" .. string.char(227) .. "o confia em estranhos at" .. string.char(233) .. " saber que a Hannah estar" .. string.char(225) .. " segura")),
            backstory = LivingFixText(("Daniel e sua parceira Hannah abrigaram-se na Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside (6438, 5268), operando na frequ" .. string.char(234) .. "ncia 98.6 MHz.")),
            speechStyle = LivingFixText(("Fala r" .. string.char(225) .. "pida, inteligente e leal " .. string.char(224) .. " Hannah. S" .. string.char(243) .. " aceita entrar no grupo (60%+ de confian" .. string.char(231) .. "a) se sentir que o casal estar" .. string.char(225) .. " seguro com voc" .. string.char(234) .. "."))
        },
        needs = { hunger = 30, thirst = 28, fatigue = 30, health = 96 },
        trust = {
            playerLevel = 28,
            notes = LivingFixText(("Desconfiado para proteger a Hannah. Conven" .. string.char(231) .. "a o casal (60%+ de confian" .. string.char(231) .. "a) para que ambos se juntem ao seu grupo!"))
        },
        state = {
            currentOrder = "Aguardando",
            location = LivingFixText(("Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside (6438, 5268)")),
            equippedWeapon = LivingFixText(("Chave Inglesa Pesada & R" .. string.char(225) .. "dio 98.6 MHz"))
        },
        dialogueHistory = {
            {
                sender = "Daniel [98.6 MHz]",
                isPlayer = false,
                text = LivingFixText(("*KZZZT*... Ei, calma a" .. string.char(237) .. "! Eu sou o Daniel e estou aqui na Cl" .. string.char(237) .. "nica de Riverside protegendo a Hannah! J" .. string.char(225) .. " fomos atacados por saqueadores na estrada... me d" .. string.char(225) .. " um bom motivo pra acreditar que voc" .. string.char(234) .. " veio em paz!"))
            }
        }
    }
end

-- Fabrica da Maggie Greene (A Medica de Campo em Riverside junto com o Glenn - Radio 98.6 MHz)
function LivingSurvivorData.createMaggieMock()
    return {
        id = "survivor_maggie_01",
        forename = "Hannah",
        surname = "",
        fullname = "Hannah",
        profession = LivingFixText(("M" .. string.char(233) .. "dica de Campo")),
        gender = "Feminino",
        age = 25,
        personality = {
            trait = LivingFixText(("M" .. string.char(233) .. "dica corajosa, firme, decidida e insepar" .. string.char(225) .. "vel do seu marido Daniel")),
            tone = LivingFixText(("Voz feminina madura e determinada; avalia o car" .. string.char(225) .. "ter de estranhos antes de abrir a guarda")),
            backstory = LivingFixText(("Filha de Hershel, aprendeu medicina de emerg" .. string.char(234) .. "ncia e trauma. Est" .. string.char(225) .. " abrigada junto com Daniel na Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside (6440, 5268) na frequ" .. string.char(234) .. "ncia 98.6 MHz.")),
            speechStyle = LivingFixText(("Fala firme, protetora com o Daniel e compassiva com crian" .. string.char(231) .. "as. Ao chegar a 60%+ de confian" .. string.char(231) .. "a, ela e Daniel entram juntos para o seu grupo."))
        },
        needs = { hunger = 30, thirst = 28, fatigue = 30, health = 98 },
        trust = {
            playerLevel = 28,
            notes = LivingFixText(("Desconfiada ap" .. string.char(243) .. "s a queda da fazenda do pai. Conven" .. string.char(231) .. "a o casal (60%+ de confian" .. string.char(231) .. "a) para ter uma m" .. string.char(233) .. "dica de elite no grupo!"))
        },
        state = {
            currentOrder = "Aguardando",
            location = LivingFixText(("Cl" .. string.char(237) .. "nica M" .. string.char(233) .. "dica de Riverside (6440, 5268)")),
            equippedWeapon = LivingFixText(("Bolsa M" .. string.char(233) .. "dica Cir" .. string.char(250) .. "rgica & Pistola 9mm"))
        },
        dialogueHistory = {
            {
                sender = "Hannah [98.6 MHz]",
                isPlayer = false,
                text = LivingFixText(("*KZZZT*... N" .. string.char(227) .. "o d" .. string.char(234) .. " mais um passo sem se identificar! Eu sou a Hannah, estou com o Daniel aqui na Cl" .. string.char(237) .. "nica de Riverside. Depois que destru" .. string.char(237) .. "ram a fazenda do meu pai, n" .. string.char(227) .. "o confiamos em estranhos. Quem " .. string.char(233) .. " voc" .. string.char(234) .. "?"))
            }
        }
    }
end

-- Fabrica do Rick Grimes (O Mentor & Protetor Ex-Xerife em West Point - Radio 107.4 MHz)
function LivingSurvivorData.createRickMock()
    return {
        id = "survivor_rick_01",
        forename = "Marcus",
        surname = "Vance",
        fullname = "Marcus Vance",
        profession = LivingFixText("Mentor & Protetor (Ex-Xerife)"),
        gender = "Masculino",
        age = 45,
        personality = {
            trait = LivingFixText(("L" .. string.char(237) .. "der nato, ex-xerife estrat" .. string.char(233) .. "gico e protetor implac" .. string.char(225) .. "vel dos inocentes (estilo Lee Everett & Marcus Vance)")),
            tone = LivingFixText("Voz grave, serena mas imponente; testa a honra do jogador com as 3 perguntas antes de confiar"),
            backstory = LivingFixText(("Ex-subxerife que manteve posi" .. string.char(231, 227) .. "o na Delegacia de Pol" .. string.char(237) .. "cia de West Point (11907, 6946) monitorando a frequ" .. string.char(234) .. "ncia policial 107.4 MHz.")),
            speechStyle = LivingFixText(("Fala com autoridade moral, perguntando quantos infectados voc" .. string.char(234) .. " matou, quantas pessoas vivas matou e por qu" .. string.char(234) .. ". Exige 60%+ de confian" .. string.char(231) .. "a para se unir ao grupo."))
        },
        needs = { hunger = 25, thirst = 25, fatigue = 30, health = 100 },
        trust = {
            playerLevel = 25,
            notes = LivingFixText(("Ex-Xerife cauteloso. Responda " .. string.char(224) .. "s perguntas dele e mostre que voc" .. string.char(234) .. " protege a Clarice e o grupo (60%+ de confian" .. string.char(231) .. "a)!"))
        },
        state = {
            currentOrder = "Aguardando",
            location = LivingFixText(("Delegacia de Pol" .. string.char(237) .. "cia de West Point (11907, 6946)")),
            equippedWeapon = LivingFixText(("Rev" .. string.char(243) .. "lver Magnum .44 & R" .. string.char(225) .. "dio 107.4 MHz"))
        },
        dialogueHistory = {
            {
                sender = "Marcus Vance [107.4 MHz]",
                isPlayer = false,
                text = LivingFixText(("*KZZZT*... Aqui " .. string.char(233) .. " o xerife Marcus Vance na Delegacia de West Point. Antes de baixar minha arma ou caminhar ao seu lado, preciso te fazer tr" .. string.char(234) .. "s perguntas: quantos infectados voc" .. string.char(234) .. " j" .. string.char(225) .. " matou? Quantas pessoas vivas voc" .. string.char(234) .. " matou? E por qu" .. string.char(234) .. "?"))
            }
        }
    }
end

-- Fabrica do Vilao: O Governador (Antagonista Hostil pelo Radio 88.4 MHz - Nao spawna fisicamente por enquanto!)
function LivingSurvivorData.createGovernorMock()
    return {
        id = "survivor_governor_01",
        forename = "Comandante",
        surname = "",
        fullname = "O Comandante",
        profession = LivingFixText("Vil" .. string.char(227) .. "o / L" .. string.char(237) .. "der Hostil"),
        gender = "Masculino",
        age = 46,
        isVillain = true,
        personality = {
            trait = LivingFixText("Frio, s" .. string.char(225) .. "dico, arrogante, controlador e extremamente amea" .. string.char(231) .. "ador"),
            tone = LivingFixText("Voz masculina grave, calma e intimidadora; trata outros sobreviventes como vermes"),
            backstory = LivingFixText("L" .. string.char(237) .. "der implac" .. string.char(225) .. "vel que monitora as frequ" .. string.char(234) .. "ncias de r" .. string.char(225) .. "dio de Knox County na 88.4 MHz. Descobriu que o jogador resgatou a Clarice em Irvington e passou a amea" .. string.char(231) .. "ar os dois pelo r" .. string.char(225) .. "dio."),
            speechStyle = LivingFixText("Curto, grosso, debochado e amea" .. string.char(231) .. "ador. Desliga o r" .. string.char(225) .. "dio na cara do jogador ap" .. string.char(243) .. "s 1 contato por dia.")
        },
        needs = { hunger = 10, thirst = 10, fatigue = 10, health = 100 },
        trust = {
            playerLevel = 0,
            notes = LivingFixText("INIMIGO HOSTIL. Mant" .. string.char(233) .. "m contato no m" .. string.char(225) .. "ximo 1 vez por dia pelo r" .. string.char(225) .. "dio 88.4 MHz e corta o sinal.")
        },
        state = {
            currentOrder = "Hostil",
            location = LivingFixText("Localiza" .. string.char(231, 227) .. "o Desconhecida (Sinal Pirata 88.4 MHz)"),
            equippedWeapon = LivingFixText("Transmissor Militar 88.4 MHz")
        },
        dialogueHistory = {}
    }
end

-- Constroi um sobrevivente dinamico a partir de um registro de living_npc_roster.json
function LivingSurvivorData.createFromRosterEntry(npc)
    if not npc then
        return {
            id = "custom_empty_01",
            forename = "Sobrevivente",
            surname = "",
            fullname = "Nenhum NPC no Roster",
            profession = "Sobrevivente",
            gender = "Masculino",
            age = 30,
            isCustomRosterNpc = true,
            personality = {
                trait = "Aguardando NPCs do painel LivingSurvivorsAI-Bridge.",
                tone = "Natural",
                backstory = "Crie um NPC no painel web (http://localhost:3000) para sincronizar living_npc_roster.json.",
                speechStyle = "Portugues do Brasil natural."
            },
            needs = { hunger = 25, thirst = 25, fatigue = 25, health = 100 },
            trust = { playerLevel = 50, notes = "Sincronizado via living_npc_roster.json." },
            trustScore = 0.5,
            friendshipScore = 0.5,
            romanceScore = 0.0,
            state = { currentOrder = "Aguardando", location = "Knox Country", equippedWeapon = "Maos vazias" },
            dialogueHistory = {}
        }
    end

    local tScore = LivingRoster.normalizeScore(npc.trust, 0.5)
    local fScore = LivingRoster.normalizeScore(npc.friendship, 0.5)
    local rScore = (tonumber(npc.age) or 30) < 18 and 0.0 or LivingRoster.normalizeScore(npc.romance, 0.0)
    local locText = tostring(npc.town or "Knox Country")
    if npc.street and npc.street ~= "" then
        locText = locText .. " - " .. tostring(npc.street)
    end
    locText = locText .. " (" .. tostring(npc.x) .. ", " .. tostring(npc.y) .. ", Z=" .. tostring(npc.z or 0) .. ")"

    return {
        id = npc.id,
        forename = npc.forename or npc.fullname,
        surname = npc.surname or "",
        fullname = npc.fullname or "Sobrevivente",
        profession = npc.profession or "Sobrevivente",
        gender = npc.gender or "Masculino",
        age = tonumber(npc.age) or 30,
        frequency = npc.freq,
        frequencyText = npc.freqText,
        isCustomRosterNpc = true,
        spawnLocation = {
            town = npc.town or "Knox Country",
            street = npc.street or "",
            x = npc.x,
            y = npc.y,
            z = npc.z or 0
        },
        personality = {
            trait = "Sobrevivente personalizado do LivingSurvivorsAI-Bridge",
            tone = "Natural e coerente com a ficha criada no painel web",
            backstory = tostring(npc.profession or "Sobrevivente") .. " em " .. locText,
            speechStyle = "Portugues do Brasil natural."
        },
        needs = { hunger = 25, thirst = 25, fatigue = 25, health = 100 },
        trust = {
            playerLevel = math.floor(tScore * 100 + 0.5),
            notes = string.format("Conf: %.2f | Amiz: %.2f | Rom: %.2f", tScore, fScore, rScore)
        },
        trustScore = tScore,
        friendshipScore = fScore,
        romanceScore = rScore,
        state = {
            currentOrder = "Aguardando",
            location = locText,
            equippedWeapon = "Walkie-Talkie (" .. tostring(npc.freqText or "100.1 MHz") .. ")"
        },
        dialogueHistory = {}
    }
end

function LivingSurvivorData.getStatusScores(survivor)
    return {
        trust = LivingRoster.getTrustScore(survivor),
        friendship = LivingRoster.getFriendshipScore(survivor),
        romance = LivingRoster.getRomanceScore(survivor)
    }
end

function LivingSurvivorData.applyStatusDeltas(survivor, trustDelta, friendshipDelta, romanceDelta)
    if not survivor then return nil end
    local res = LivingRoster.applyDeltas(survivor, trustDelta, friendshipDelta, romanceDelta)
    if survivor.trust and type(survivor.trust) == "table" then
        survivor.trust.notes = string.format("Conf: %.2f | Amiz: %.2f | Rom: %.2f", res.trust, res.friendship, res.romance)
    end
    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
        LivingQuestState.syncSurvivorToSave(survivor)
    end
    return res
end

function LivingSurvivorData.enforceOriginalNames(s)
    -- Mantido como no-op no fork custom roster (preserva nomes vindos do Bridge)
    return
end

-- Recupera ou inicializa qualquer sobrevivente exclusivamente via living_npc_roster.json
function LivingSurvivorData.getOrCreateSurvivor(survivorId)
    local npc = nil
    if survivorId and LivingRoster and LivingRoster.getNpcById then
        npc = LivingRoster.getNpcById(survivorId)
    end
    if not npc and LivingRoster and LivingRoster.getFirstNpc then
        npc = LivingRoster.getFirstNpc()
    end

    local sId = (npc and npc.id) or survivorId or "custom_empty_01"
    if not LivingSurvivorData.Survivors[sId] then
        local s = LivingSurvivorData.createFromRosterEntry(npc)
        if LivingQuestState and LivingQuestState.restoreSurvivorFromSave then
            LivingQuestState.restoreSurvivorFromSave(s)
        end
        LivingSurvivorData.Survivors[sId] = s
    elseif npc then
        local existing = LivingSurvivorData.Survivors[sId]
        existing.fullname = npc.fullname or existing.fullname
        existing.forename = npc.forename or existing.forename
        existing.surname = npc.surname or existing.surname
        existing.age = npc.age or existing.age
        existing.gender = npc.gender or existing.gender
        existing.profession = npc.profession or existing.profession
        existing.frequency = npc.freq or existing.frequency
        existing.frequencyText = npc.freqText or existing.frequencyText
        existing.spawnLocation = {
            town = npc.town or "Knox Country",
            street = npc.street or "",
            x = npc.x,
            y = npc.y,
            z = npc.z or 0
        }
    end

    return LivingSurvivorData.Survivors[sId]
end

-- Compatibilidade com chamadores legados: retorna o primeiro NPC do roster customizado
function LivingSurvivorData.getOrCreateMock()
    return LivingSurvivorData.getOrCreateSurvivor(nil)
end

function LivingSurvivorData.resetCache()
    LivingSurvivorData.Survivors = {}
end

function LivingSurvivorData.addMessage(survivor, sender, isPlayer, text, isSystemAlert)
    if not survivor or not survivor.dialogueHistory then return end
    table.insert(survivor.dialogueHistory, {
        sender = sender,
        isPlayer = isPlayer,
        isSystemAlert = (isSystemAlert == true),
        text = text,
        timestamp = os.time and os.time() or 0
    })

    if isPlayer == true and not isSystemAlert
        and (survivor.id == "survivor_clementine_01" or survivor.id == "survivor_elena_01")
        and LivingQuestState and type(LivingQuestState.recordClariceConversationExchange) == "function" then
        LivingQuestState.recordClariceConversationExchange()
    end

    if #survivor.dialogueHistory > 50 then
        table.remove(survivor.dialogueHistory, 1)
    end

    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
        LivingQuestState.syncSurvivorToSave(survivor)
    end
end

if type(Events) == "table" and Events.OnMainMenuEnter then
    Events.OnMainMenuEnter.Add(LivingSurvivorData.resetCache)
end
