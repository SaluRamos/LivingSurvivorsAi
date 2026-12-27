--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingDecisions.lua
    Descricao: Sistema de Dilemas Decisivos e Consequencias Persistentes
               (estilo Telltale / Detroit: Become Human) integrado a Psicologia
               Humana, Relacionamentos Sociais e memoria de longo prazo da IA.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "LivingQuestState"
require "LivingPsychology"
require "LivingSocialSystem"
require "LivingSurvivorData"

LivingDecisions = LivingDecisions or {}
LivingDecisions.DECISION_TIMER_SECONDS = 15.0
LivingDecisions.MIN_GAME_HOURS_BETWEEN_DILEMMAS = 24.0

local function C(n) return string.char(n) end
local a_ac = C(225) -- a agudo
local a_ti = C(227) -- a til
local a_ci = C(226) -- a circ
local e_ac = C(233) -- e agudo
local e_ci = C(234) -- e circ
local i_ac = C(237) -- i agudo
local o_ac = C(243) -- o agudo
local o_ci = C(244) -- o circ
local o_ti = C(245) -- o til
local u_ac = C(250) -- u agudo
local c_ce = C(231) -- c cedilha

LivingDecisions.CATALOG = {
    CLARICE_TRUTH = {
        id = "CLARICE_TRUTH",
        title = "DILEMA DECISIVO: A Verdade sobre Gui e Cris",
        prompt = "Clarice olha nos seus olhos, segurando o bon" .. e_ac .. " do pai com as m" .. a_ti .. "os tremendo: 'Me promete que n" .. a_ti .. "o vai mentir pra mim... o que aconteceu com o Gui e a Cris?'",
        leadSurvivorId = "survivor_clementine_01",
        involved = { "survivor_clementine_01" },
        choices = {
            {
                id = "truth_gentle",
                label = "[1] Contar a verdade com carinho e prometer nunca abandon" .. a_ac .. "-la",
                tag = "EMP" .. C(193) .. "TICO",
                memory = "O lider contou a verdade sobre Gui e Cris com carinho e prometeu ser familia para Clarice.",
                toast = "Clarice vai lembrar da sua promessa para sempre.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "HEARTBROKEN",
                replyAnim = "ALifeAgreeNod",
                replyText = "Obrigada por n" .. a_ti .. "o mentir pra mim... D" .. o_ac .. "i muito, mas saber que voc" .. e_ci .. " n" .. a_ti .. "o vai me deixar sozinha me d" .. a_ac .. " for" .. c_ce .. "a.",
                effects = {
                    { id = "survivor_clementine_01", trust = 12, stress = -6, morale = 6, feeling = "Agradeceu pela honestidade e promessa do lider sobre seus pais." }
                }
            },
            {
                id = "soften_hope",
                label = "[2] Suavizar dizendo que talvez eles tenham conseguido escapar",
                tag = "ESPERAN" .. C(199) .. "A",
                memory = "O lider suavizou a morte de Gui e Cris dando falsa esperanca para poupar Clarice.",
                toast = "Clarice se apegou a essa esperanca... e vai lembrar disso.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "SCARED",
                replyAnim = "ALifeWaveGreet",
                replyText = "S" .. e_ac .. "rio mesmo?! Ent" .. a_ti .. "o a gente ainda pode achar o Gui e a Cris vivos? Por favor, n" .. a_ti .. "o me d" .. e_ci .. " esperan" .. c_ce .. "a " .. C(224) .. " toa...",
                effects = {
                    { id = "survivor_clementine_01", trust = 2, stress = 4, morale = 4, feeling = "Ficou em duvida se o lider escondeu a verdade sobre os pais." }
                }
            },
            {
                id = "tough_reality",
                label = "[3] Ser duro: 'Eles se foram. Voc" .. e_ci .. " precisa ser forte agora.'",
                tag = "DURO",
                memory = "O lider foi duro e frio ao falar da morte de Gui e Cris, exigindo que Clarice endurecesse.",
                toast = "Clarice ficou magoada com a sua frieza.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "ANGRY",
                replyAnim = "ALifeNoThanks",
                replyText = "Voc" .. e_ci .. " n" .. a_ti .. "o precisava falar desse jeito! Eles eram tudo pra mim... eu n" .. a_ti .. "o sou feita de pedra!",
                effects = {
                    { id = "survivor_clementine_01", trust = -10, stress = 16, morale = -12, feeling = "Ficou magoada com a frieza do lider ao falar de Gui e Cris." }
                }
            },
            {
                id = "silent_hug",
                label = "[4] N" .. a_ti .. "o dizer nada - apenas se abaixar e confortar Clarice",
                tag = "SIL" .. C(202) .. "NCIO",
                memory = "O lider ficou em silencio acolhedor e confortou Clarice sem precisar de palavras.",
                toast = "Clarice sentiu o seu apoio no silencio.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "HEARTBROKEN",
                replyAnim = "ALifeAgreeNod",
                replyText = "...Eu entendi pelo seu olhar. Obrigada por ficar aqui comigo em sil" .. e_ci .. "ncio.",
                effects = {
                    { id = "survivor_clementine_01", trust = 8, stress = -4, morale = 3, feeling = "Sentiu conforto no silencio respeitoso do lider." }
                }
            }
        },
        silenceChoice = {
            id = "timeout_silence",
            memory = "O lider travou em silencio quando Clarice perguntou sobre Gui e Cris.",
            toast = "Clarice percebeu a sua hesitacao.",
            replySurvivorId = "survivor_clementine_01",
            replyMood = "SCARED",
            replyAnim = "ALifeNoThanks",
            replyText = "Por que voc" .. e_ci .. " n" .. a_ti .. "o responde nada...? Esse sil" .. e_ci .. "ncio j" .. a_ac .. " me diz tudo.",
            effects = {
                { id = "survivor_clementine_01", trust = -3, stress = 8, morale = -5, feeling = "Ficou angustiada com o silencio do lider." }
            }
        }
    },

    FRANK_VS_MARCUS = {
        id = "FRANK_VS_MARCUS",
        title = "CONFLITO NO GRUPO: Frank vs. Xerife Marcus",
        prompt = "Frank e Xerife Marcus discutem firme. Frank quer sair AGORA buscar armas; Marcus insiste em fortificar o abrigo primeiro. Os dois olham para voc" .. e_ci .. ": 'Voc" .. e_ci .. " " .. e_ac .. " o l" .. i_ac .. "der. De que lado voc" .. e_ci .. " est" .. a_ac .. "?'",
        leadSurvivorId = "survivor_kenny_01",
        involved = { "survivor_kenny_01", "survivor_rick_01" },
        choices = {
            {
                id = "side_frank",
                label = "[1] Apoiar Frank: 'Sem armas pesadas a gente n" .. a_ti .. "o dura nada!'",
                tag = "LADO DO FRANK",
                memory = "Na discussao sobre armas vs abrigo, o lider ficou do lado de Frank contra o Xerife Marcus.",
                toast = "Frank gostou do seu apoio. Xerife Marcus discordou da decisao.",
                replySurvivorId = "survivor_kenny_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeWaveGreet",
                replyText = "A" .. i_ac .. " sim! Finalmente algu" .. e_ac .. "m com coragem aqui! Ouviu, xerife? Hora de garantir poder de fogo!",
                effects = {
                    { id = "survivor_kenny_01", trust = 12, stress = -8, morale = 10, feeling = "O lider apoiou sua estrategia de buscar armas." },
                    { id = "survivor_rick_01",  trust = -8, stress = 10, morale = -6, feeling = "Discordou quando o lider preferiu o plano impulsivo de Frank." }
                },
                pairShift = { a = "survivor_kenny_01", b = "survivor_rick_01", affinity = -4, tension = 8 }
            },
            {
                id = "side_marcus",
                label = "[2] Apoiar Xerife Marcus: 'Primeiro garantimos um abrigo seguro.'",
                tag = "LADO DO MARCUS",
                memory = "Na discussao sobre armas vs abrigo, o lider ficou do lado do Xerife Marcus contra Frank.",
                toast = "Xerife Marcus valorizou sua cautela. Frank ficou irritado.",
                replySurvivorId = "survivor_rick_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Decis" .. a_ti .. "o sensata, l" .. i_ac .. "der. Sem paredes firmes, qualquer arma vira peso morto. Respira fundo, Frank.",
                effects = {
                    { id = "survivor_rick_01",  trust = 12, stress = -6, morale = 8, feeling = "O lider apoiou sua tatica prudente de fortificar o abrigo." },
                    { id = "survivor_kenny_01", trust = -8, stress = 12, morale = -6, feeling = "Ficou irritado por o lider sempre dar razao ao Xerife Marcus." }
                },
                pairShift = { a = "survivor_kenny_01", b = "survivor_rick_01", affinity = -3, tension = 7 }
            },
            {
                id = "balanced_plan",
                label = "[3] Propor meio-termo: 'Fortificamos agora e buscamos armas cedo.'",
                tag = "ESTRAT" .. C(201) .. "GICO",
                memory = "O lider mediou o conflito entre Frank e Marcus com um plano equilibrado.",
                toast = "Frank e Xerife Marcus respeitaram sua lideranca.",
                replySurvivorId = "survivor_rick_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Justo. Assim atendemos os dois lados sem arriscar a Clarice. Bom trabalho mantendo a cabe" .. c_ce .. "a fria.",
                effects = {
                    { id = "survivor_kenny_01", trust = 6, stress = -4, morale = 5, feeling = "Respeitou a mediacao justa do lider." },
                    { id = "survivor_rick_01",  trust = 7, stress = -4, morale = 6, feeling = "Admirou a calma estrategica do lider." }
                },
                pairShift = { a = "survivor_kenny_01", b = "survivor_rick_01", affinity = 5, tension = -6 }
            },
            {
                id = "iron_fist",
                label = "[4] Cortar os dois: 'Chega de briga! Aqui quem decide sou eu!'",
                tag = "AUTORIT" .. C(193) .. "RIO",
                memory = "O lider cortou a discussao de Frank e Marcus impondo autoridade dura.",
                toast = "O grupo sentiu o peso da sua autoridade.",
                replySurvivorId = "survivor_kenny_01",
                replyMood = "ANGRY",
                replyAnim = "ALifeNoThanks",
                replyText = "Calma a" .. i_ac .. ", chefe! N" .. a_ti .. "o somos seus empregados, somos sobreviventes. Mas t" .. a_ac .. " certo, vamos ver onde isso vai dar.",
                effects = {
                    { id = "survivor_kenny_01", trust = -6, stress = 12, morale = -6, feeling = "Nao gostou do tom autoritario do lider." },
                    { id = "survivor_rick_01",  trust = -4, stress = 8,  morale = -4, feeling = "Preocupado com o lider agir de forma autoritaria demais." }
                },
                pairShift = { a = "survivor_kenny_01", b = "survivor_rick_01", affinity = 2, tension = 4 }
            }
        },
        silenceChoice = {
            id = "timeout_silence",
            memory = "O lider ficou calado durante o conflito entre Frank e Marcus.",
            toast = "Frank e Marcus notaram que voce nao tomou partido.",
            replySurvivorId = "survivor_rick_01",
            replyMood = "TENSE",
            replyAnim = "ALifeNoThanks",
            replyText = "O sil" .. e_ci .. "ncio n" .. a_ti .. "o resolve um grupo dividido, l" .. i_ac .. "der. Vamos precisar de pulso firme.",
            effects = {
                { id = "survivor_kenny_01", trust = -4, stress = 6, morale = -4, feeling = "Achou o lider indeciso." },
                { id = "survivor_rick_01",  trust = -4, stress = 6, morale = -4, feeling = "Achou que o lider hesitou num momento importante." }
            }
        }
    },

    COMMANDER_ULTIMATUM = {
        id = "COMMANDER_ULTIMATUM",
        title = "AMEA" .. C(199) .. "A NA 88.4 MHz: O Ultimato do Comandante",
        prompt = "O Comandante invade o r" .. a_ac .. "dio: 'Voc" .. e_ci .. " tem suprimentos no meu territ" .. o_ac .. "rio. Deixe metade na estrada ou eu vou ca" .. c_ce .. "ar voc" .. e_ci .. " e essa garota.' Como voc" .. e_ci .. " responde na frente do grupo?",
        leadSurvivorId = "survivor_governor_01",
        involved = { "survivor_clementine_01", "survivor_kenny_01", "survivor_rick_01" },
        choices = {
            {
                id = "defy_commander",
                label = "[1] Desafiar no r" .. a_ac .. "dio: 'Pode vir tentar, n" .. a_ti .. "o vou entregar nada!'",
                tag = "DESAFIADOR",
                memory = "O lider desafiou O Comandante abertamente na 88.4 MHz e recusou entregar suprimentos.",
                toast = "O Comandante vai lembrar da sua audacia. O grupo viu sua coragem.",
                replySurvivorId = "survivor_kenny_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeReadyKneel",
                replyText = "Isso a" .. i_ac .. "! N" .. a_ti .. "o nos ajoelhamos pra nenhum tirano de r" .. a_ac .. "dio! Se ele vier, vai conhecer minha escopeta!",
                effects = {
                    { id = "survivor_kenny_01",      trust = 8, stress = 4,  morale = 10, feeling = "Admirou o lider peitar O Comandante no radio." },
                    { id = "survivor_rick_01",       trust = 6, stress = 6,  morale = 6,  feeling = "Respeitou a firmeza contra O Comandante." },
                    { id = "survivor_clementine_01", trust = 2, stress = 10, morale = -4, feeling = "Ficou com medo da ameaca do Comandante apos o desafio." }
                }
            },
            {
                id = "bluff_time",
                label = "[2] Blefar para ganhar tempo: 'Preciso de alguns dias pra reunir tudo.'",
                tag = "ESTRAT" .. C(201) .. "GICO",
                memory = "O lider blefou com O Comandante no radio para ganhar tempo e preparar o grupo.",
                toast = "Daniel aprovou a astucia. O Comandante ficou desconfiado.",
                replySurvivorId = "survivor_glenn_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Jogada esperta! Ganhamos tempo pra nos equipar sem chamar os homens dele hoje.",
                effects = {
                    { id = "survivor_glenn_01", trust = 10, stress = -4, morale = 8, feeling = "Achou genial o blefe do lider com O Comandante." },
                    { id = "survivor_rick_01",  trust = 3,  stress = 4,  morale = 2, feeling = "Ficou cauteloso com o blefe, mas entendeu o ganho de tempo." }
                }
            },
            {
                id = "negotiate_clarice",
                label = "[3] Negociar pela seguran" .. c_ce .. "a da Clarice: 'Deixe a garota fora disso!'",
                tag = "PROTETOR",
                memory = "O lider enfrentou O Comandante exigindo que Clarice fosse deixada fora do conflito.",
                toast = "Clarice e Hannah vao lembrar de voce colocando ela em primeiro lugar.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Voc" .. e_ci .. " enfrentou aquele homem assustador pra me proteger... Eu nunca vou esquecer isso!",
                effects = {
                    { id = "survivor_clementine_01", trust = 12, stress = -4, morale = 10, feeling = "Sentiu que o lider a protege acima de tudo." },
                    { id = "survivor_maggie_01",     trust = 10, stress = -2, morale = 8,  feeling = "Admirou o instinto protetor do lider com Clarice." }
                }
            },
            {
                id = "cut_radio_cold",
                label = "[4] Desligar o transmissor na cara dele sem responder nada",
                tag = "FRIO",
                memory = "O lider desligou o radio na cara do Comandante sem dar satisfacao.",
                toast = "O Comandante ficou furioso com o silencio.",
                replySurvivorId = "survivor_rick_01",
                replyMood = "TENSE",
                replyAnim = "ALifeAgreeNod",
                replyText = "N" .. a_ti .. "o dar palco pra chantagista " .. e_ac .. " inteligente... mas a partir de agora, guarda redobrada.",
                effects = {
                    { id = "survivor_rick_01", trust = 6, stress = 4, morale = 4, feeling = "Aprovou nao ceder a chantagem psicologica do Comandante." }
                }
            }
        },
        silenceChoice = {
            id = "timeout_silence",
            memory = "O lider permaneceu em silencio enquanto O Comandante fazia o ultimato no radio.",
            toast = "A estatica tomou conta da 88.4 MHz. Todos ficaram tensos.",
            replySurvivorId = "survivor_clementine_01",
            replyMood = "SCARED",
            replyAnim = "ALifeNoThanks",
            replyText = "A voz daquele homem me deu arrepio... O que a gente vai fazer agora?",
            effects = {
                { id = "survivor_clementine_01", trust = 0, stress = 10, morale = -6, feeling = "Ficou assustada com o ultimato sem resposta." }
            }
        }
    },

    CLARICE_WEAPON = {
        id = "CLARICE_WEAPON",
        title = "DILEMA DO GRUPO: Clarice Deve Aprender a Lutar?",
        prompt = "Frank quer treinar Clarice para usar armas contra os infectados. Hannah discorda na hora: 'Ela s" .. o_ac .. " tem 12 anos!' Clarice olha para voc" .. e_ci .. " esperando sua decis" .. a_ti .. "o.",
        leadSurvivorId = "survivor_clementine_01",
        involved = { "survivor_clementine_01", "survivor_kenny_01", "survivor_maggie_01" },
        choices = {
            {
                id = "train_combat",
                label = "[1] Apoiar Frank: 'Ela precisa saber se defender nesse mundo.'",
                tag = "SOBREVIV" .. C(202) .. "NCIA",
                memory = "O lider decidiu que Clarice deve aprender a usar armas para sobreviver.",
                toast = "Frank concordou. Hannah discordou fortemente da decisao.",
                replySurvivorId = "survivor_maggie_01",
                replyMood = "ANGRY",
                replyAnim = "ALifeNoThanks",
                replyText = "Ela " .. e_ac .. " s" .. o_ac .. " uma crian" .. c_ce .. "a! Espero que voc" .. e_ci .. " saiba o peso do que est" .. a_ac .. " colocando nas m" .. a_ti .. "os dela.",
                effects = {
                    { id = "survivor_kenny_01",      trust = 10, stress = -4, morale = 8,  feeling = "Aprovou preparar Clarice para a realidade do apocalipse." },
                    { id = "survivor_maggie_01",     trust = -10, stress = 12, morale = -8, feeling = "Discordou de colocar armas nas maos de Clarice." },
                    { id = "survivor_clementine_01", trust = 5,  stress = 4,  morale = 6,  feeling = "Sentiu que o lider confia na capacidade dela de se defender." }
                },
                pairShift = { a = "survivor_kenny_01", b = "survivor_maggie_01", affinity = -5, tension = 8 }
            },
            {
                id = "keep_protected",
                label = "[2] Apoiar Hannah: 'N" .. a_ti .. "o! Enquanto eu estiver vivo, eu protejo ela.'",
                tag = "PROTETOR",
                memory = "O lider proibiu Clarice de entrar em combate direto para preservar a infancia dela.",
                toast = "Hannah agradeceu. Clarice ficou um pouco emburrada.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "TENSE",
                replyAnim = "ALifeNoThanks",
                replyText = "Eu sei que voc" .. e_ci .. " quer me proteger... mas eu n" .. a_ti .. "o sou um beb" .. e_ci .. "! E se um dia voc" .. e_ci .. " precisar da minha ajuda?",
                effects = {
                    { id = "survivor_maggie_01",     trust = 12, stress = -6, morale = 10, feeling = "Ficou aliviada por o lider proteger a inocencia de Clarice." },
                    { id = "survivor_kenny_01",      trust = -6, stress = 8,  morale = -4, feeling = "Achou ingenuidade nao treinar Clarice." },
                    { id = "survivor_clementine_01", trust = -2, stress = 6,  morale = -2, feeling = "Nao gostou de ser tratada como indefesa." }
                }
            },
            {
                id = "self_defense_only",
                label = "[3] Meio-termo: 'S" .. o_ac .. " autodefesa de emerg" .. e_ci .. "ncia, nunca na linha de frente.'",
                tag = "EQUILIBRADO",
                memory = "O lider optou por ensinar apenas autodefesa basica para Clarice, longe da linha de frente.",
                toast = "Frank, Hannah e Clarice aceitaram o equilibrio.",
                replySurvivorId = "survivor_maggie_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Se for apenas pra ela conseguir escapar caso fique cercada... posso aceitar. Mas nada de coloc" .. a_ac .. "-la em risco.",
                effects = {
                    { id = "survivor_maggie_01",     trust = 6, stress = -2, morale = 5, feeling = "Respeitou o bom senso do lider." },
                    { id = "survivor_kenny_01",      trust = 5, stress = -2, morale = 4, feeling = "Aceitou o treino basico de autodefesa." },
                    { id = "survivor_clementine_01", trust = 8, stress = -4, morale = 8, feeling = "Ficou feliz por ser tratada com respeito e cuidado." }
                }
            },
            {
                id = "let_clarice_choose",
                label = "[4] Deixar a pr" .. o_ac .. "pria Clarice decidir o que ela quer fazer",
                tag = "CONFIAN" .. C(199) .. "A",
                memory = "O lider deu voz a Clarice para escolher se queria aprender a se defender.",
                toast = "Clarice vai lembrar que voce respeitou a voz dela.",
                replySurvivorId = "survivor_clementine_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeWaveGreet",
                replyText = "Obrigada por me perguntar! Eu quero aprender a me defender sim... mas prometo nunca fazer loucura e sempre te ouvir!",
                effects = {
                    { id = "survivor_clementine_01", trust = 15, stress = -8, morale = 12, feeling = "Sentiu enorme orgulho por o lider ouvir sua opiniao." },
                    { id = "survivor_maggie_01",     trust = 2,  stress = 2,  morale = 2,  feeling = "Respeitou a maturidade de Clarice, embora preocupada." }
                }
            }
        },
        silenceChoice = {
            id = "timeout_silence",
            memory = "O lider evitou decidir sobre o treinamento de combate de Clarice.",
            toast = "O debate ficou em aberto no grupo.",
            replySurvivorId = "survivor_kenny_01",
            replyMood = "TENSE",
            replyAnim = "ALifeNoThanks",
            replyText = "Uma hora esse mundo vai decidir por n" .. o_ac .. "s se voc" .. e_ci .. " n" .. a_ti .. "o escolher, parceiro.",
            effects = {
                { id = "survivor_kenny_01", trust = -3, stress = 5, morale = -3, feeling = "Achou que o lider fugiu da decisao sobre Clarice." }
            }
        }
    },

    HANNAH_WOUNDED_STOP = {
        id = "HANNAH_WOUNDED_STOP",
        title = "PRESS" .. C(195) .. "O NO GRUPO: Descansar ou Seguir Marcha?",
        prompt = "Hannah segura seu bra" .. c_ce .. "o, s" .. e_ac .. "ria: 'Tem gente ferida e exausta no grupo! Se continuarmos andando sem parar para cuidar dos ferimentos, algu" .. e_ac .. "m vai morrer!'",
        leadSurvivorId = "survivor_maggie_01",
        involved = { "survivor_maggie_01", "survivor_glenn_01", "survivor_rick_01" },
        choices = {
            {
                id = "rest_and_heal",
                label = "[1] Ouvir Hannah: 'Voc" .. e_ci .. " tem raz" .. a_ti .. "o. Vamos parar e tratar todos.'",
                tag = "CUIDADO",
                memory = "O lider ouviu o alerta medico de Hannah e priorizou a saude do grupo.",
                toast = "Hannah e Daniel vao lembrar que voce colocou vidas acima da pressa.",
                replySurvivorId = "survivor_maggie_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "Obrigada por me ouvir! Vou preparar as ataduras agora mesmo. Um grupo inteiro vale mais do que qualquer pressa.",
                effects = {
                    { id = "survivor_maggie_01", trust = 12, stress = -10, morale = 10, feeling = "Agradeceu ao lider por respeitar sua autoridade medica." },
                    { id = "survivor_glenn_01",  trust = 6,  stress = -6,  morale = 6,  feeling = "Ficou aliviado por cuidarem de Hannah e do grupo." }
                }
            },
            {
                id = "push_forward",
                label = "[2] For" .. c_ce .. "ar marcha: 'N" .. a_ti .. "o podemos parar agora, " .. e_ac .. " perigoso demais!'",
                tag = "URG" .. C(202) .. "NCIA",
                memory = "O lider ignorou o alerta medico de Hannah e forcou o grupo a continuar andando ferido.",
                toast = "Hannah discordou seriamente da sua decisao.",
                replySurvivorId = "survivor_maggie_01",
                replyMood = "ANGRY",
                replyAnim = "ALifeNoThanks",
                replyText = "Isso " .. e_ac .. " loucura! Voc" .. e_ci .. " est" .. a_ac .. " colocando todo mundo em risco - se algu" .. e_ac .. "m cair no caminho, a culpa vai ser sua!",
                effects = {
                    { id = "survivor_maggie_01", trust = -12, stress = 16, morale = -12, feeling = "Ficou revoltada com o lider ignorar ferimentos graves." },
                    { id = "survivor_glenn_01",  trust = -6,  stress = 10, morale = -6,  feeling = "Ficou preocupado ao ver Hannah irritada e o grupo exausto." }
                }
            },
            {
                id = "split_safely",
                label = "[3] Dividir tarefas: 'Hannah e Clarice descansam; eu e os outros fazemos guarda.'",
                tag = "T" .. C(193) .. "TICO",
                memory = "O lider organizou turnos de guarda para Hannah e Clarice descansarem em seguranca.",
                toast = "O grupo aprovou a organizacao tatica.",
                replySurvivorId = "survivor_glenn_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeWaveGreet",
                replyText = "Gostei! Eu fico de olho nas janelas enquanto a Hannah cuida dos curativos.",
                effects = {
                    { id = "survivor_maggie_01", trust = 8, stress = -6, morale = 6, feeling = "Aprovou o plano seguro de turnos." },
                    { id = "survivor_glenn_01",  trust = 8, stress = -4, morale = 6, feeling = "Ficou satisfeito protegendo Hannah durante o descanso." }
                }
            },
            {
                id = "ask_marcus",
                label = "[4] Consultar Xerife Marcus: 'O que voc" .. e_ci .. " acha, meu bra" .. c_ce .. "o direito?'",
                tag = "CONSELHO",
                memory = "O lider consultou Xerife Marcus como braco direito diante do impasse medico de Hannah.",
                toast = "Xerife Marcus valorizou sua confianca nele.",
                replySurvivorId = "survivor_rick_01",
                replyMood = "HOPEFUL",
                replyAnim = "ALifeAgreeNod",
                replyText = "A Hannah est" .. a_ac .. " certa, l" .. i_ac .. "der. Soldado ferido n" .. a_ti .. "o segura linha. Montamos per" .. i_ac .. "metro por uma hora e seguimos fortes.",
                effects = {
                    { id = "survivor_rick_01",   trust = 10, stress = -5, morale = 8, feeling = "Sentiu-se valorizado como braco direito do lider." },
                    { id = "survivor_maggie_01", trust = 6,  stress = -4, morale = 5, feeling = "Ficou contente por o lider e Marcus apoiarem o descanso." }
                }
            }
        },
        silenceChoice = {
            id = "timeout_silence",
            memory = "O lider nao respondeu ao apelo medico de Hannah.",
            toast = "Hannah balancou a cabeca, decepcionada.",
            replySurvivorId = "survivor_maggie_01",
            replyMood = "TENSE",
            replyAnim = "ALifeNoThanks",
            replyText = "Tudo bem... se voc" .. e_ci .. " n" .. a_ti .. "o vai decidir, eu mesma vou cuidar de quem precisa aqui.",
            effects = {
                { id = "survivor_maggie_01", trust = -5, stress = 8, morale = -5, feeling = "Achou o lider omisso diante da saude do grupo." }
            }
        }
    }
}

function LivingDecisions.getStore()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if not qData then return nil end
    if type(qData.playerDecisions) ~= "table" then
        qData.playerDecisions = {
            completed = {},
            history = {},
            lastDecisionHour = -999
        }
    end
    local st = qData.playerDecisions
    if type(st.completed) ~= "table" then st.completed = {} end
    if type(st.history) ~= "table" then st.history = {} end
    if type(st.lastDecisionHour) ~= "number" then st.lastDecisionHour = -999 end
    return st
end

function LivingDecisions.hasCompleted(dilemmaId)
    local st = LivingDecisions.getStore()
    return st ~= nil and st.completed[dilemmaId] == true
end

function LivingDecisions.canTriggerNewDilemma()
    local st = LivingDecisions.getStore()
    if not st then return false end
    local curH = (LivingQuestState and LivingQuestState.getWorldHours and LivingQuestState.getWorldHours()) or 0
    return (curH - (tonumber(st.lastDecisionHour) or -999)) >= LivingDecisions.MIN_GAME_HOURS_BETWEEN_DILEMMAS
end

function LivingDecisions.resolveChoice(dilemmaId, choiceIndex, isTimeout)
    local dilemma = LivingDecisions.CATALOG[dilemmaId]
    if not dilemma then return nil end

    local picked = nil
    if isTimeout or not choiceIndex then
        picked = dilemma.silenceChoice
    else
        picked = dilemma.choices[choiceIndex] or dilemma.silenceChoice
    end
    if not picked then return nil end

    local st = LivingDecisions.getStore()
    if st then
        local curH = (LivingQuestState and LivingQuestState.getWorldHours and LivingQuestState.getWorldHours()) or 0
        st.completed[dilemmaId] = true
        st.lastDecisionHour = curH
        local dayNum = math.max(1, math.floor(curH / 24.0) + 1)
        table.insert(st.history, "Dia " .. tostring(dayNum) .. ": " .. tostring(picked.memory or ""))
        while #st.history > 10 do
            table.remove(st.history, 1)
        end
    end

    -- Aplica efeitos reais em Confianca e Psicologia Humana de todos os afetados!
    if type(picked.effects) == "table" then
        for _, ef in ipairs(picked.effects) do
            local sv = (ef.id == "survivor_clementine_01")
                and LivingSurvivorData.getOrCreateMock()
                or LivingSurvivorData.getOrCreateSurvivor(ef.id)
            if sv then
                if ef.trust and ef.trust ~= 0 then
                    sv.trust = sv.trust or { playerLevel = 55 }
                    sv.trust.playerLevel = math.max(0, math.min(100, (tonumber(sv.trust.playerLevel) or 55) + ef.trust))
                    if LivingQuestState and LivingQuestState.syncSurvivorToSave then
                        LivingQuestState.syncSurvivorToSave(sv)
                    end
                end
                if LivingPsychology and LivingPsychology.applyInteractionFeedback then
                    LivingPsychology.applyInteractionFeedback(
                        ef.id,
                        ef.stress or 0,
                        ef.morale or 0,
                        (ef.trust or 0) < 0,
                        ef.feeling or picked.memory
                    )
                end
            end
        end
    end

    -- Aplica impacto no relacionamento social entre duplas, se houver
    if picked.pairShift and LivingSocialSystem and LivingSocialSystem.RelationshipSystem then
        local ps = picked.pairShift
        LivingSocialSystem.RelationshipSystem.applyDelta(ps.a, ps.b, ps.affinity or 0, ps.tension or 0)
        if LivingSocialSystem.SocialMemory and picked.memory then
            LivingSocialSystem.SocialMemory.addMemory(ps.a, ps.b, picked.memory, dilemmaId)
        end
    end

    -- Registra no historico do personagem que respondeu
    if picked.replySurvivorId and LivingSurvivorData and LivingSurvivorData.addMessage then
        local rSv = (picked.replySurvivorId == "survivor_clementine_01")
            and LivingSurvivorData.getOrCreateMock()
            or LivingSurvivorData.getOrCreateSurvivor(picked.replySurvivorId)
        if rSv then
            local choiceTxt = (not isTimeout and picked.label) or "[Ficou em sil" .. e_ci .. "ncio]"
            LivingSurvivorData.addMessage(rSv, "Voc" .. e_ci .. " [Decis" .. a_ti .. "o]", true, LivingFixText(choiceTxt))
            LivingSurvivorData.addMessage(rSv, rSv.fullname or "Sobrevivente", false, LivingFixText(picked.replyText or ""))
        end
    end

    return picked
end

function LivingDecisions.getSummaryForAI()
    local st = LivingDecisions.getStore()
    if not st or type(st.history) ~= "table" or #st.history == 0 then
        return "Nenhuma decisao critica tomada ainda."
    end
    local out = {}
    local startIdx = math.max(1, #st.history - 4)
    for i = startIdx, #st.history do
        table.insert(out, tostring(st.history[i]))
    end
    return table.concat(out, " | ")
end
