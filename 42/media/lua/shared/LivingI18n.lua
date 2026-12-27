--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingI18n.lua
    Descricao: Sistema Multi-Idioma (PT-BR, EN, ES) com deteccao automatica do idioma
               do Project Zomboid, persistencia no ModData e troca instantanea em jogo.
               100% ASCII puro para compatibilidade total com Lua/Windows-1252.
--]]

require "LivingJSON"
require "LivingQuestState"

LivingI18n = LivingI18n or {}

local function C(n) return string.char(n) end
local a_ac, a_ti, a_ci = C(225), C(227), C(226)
local e_ac, e_ci, i_ac = C(233), C(234), C(237)
local o_ac, o_ti, u_ac = C(243), C(245), C(250)
local c_ce, n_ti       = C(231), C(241)
local A_ac, A_ti, E_ac, O_ac, inv_ex = C(193), C(195), C(201), C(211), C(161)

LivingI18n.SUPPORTED = {
    { code = "PT", label = "Portugu" .. e_ci .. "s (BR)", short = "PT" },
    { code = "EN", label = "English",                    short = "EN" },
    { code = "ES", label = "Espa" .. n_ti .. "ol",       short = "ES" }
}

LivingI18n.STRINGS = {
    PT = {
        lang_btn           = "Idioma: PT",
        lang_title         = "Selecionar Idioma / Language",
        lang_menu_opt      = "[Idioma / Language] Idioma Atual: Portugu" .. e_ci .. "s (BR)",
        lang_changed       = "Idioma alterado para Portugu" .. e_ci .. "s (BR)!",
        btn_talk_all       = "Falar c/ Todos",
        btn_all_mini       = "Todos",
        btn_backpack       = "Mochila [I]",
        btn_map            = "Mapa [M]",
        btn_voice_on       = "Voz: ON",
        btn_voice_off      = "Voz: OFF",
        btn_minimize       = "Minimizar [-]",
        btn_maximize       = "Maximizar [+]",
        btn_cycle_radio    = "Mudar R" .. a_ac .. "dio >",
        btn_talk_mic       = "Falar [V]",
        btn_recording      = "Gravando! [V]",
        btn_transmit       = "Transmitir",
        btn_send           = "Enviar",
        lbl_hunger         = "Fome",
        lbl_thirst         = "Sede",
        lbl_health         = "Sa" .. u_ac .. "de",
        lbl_trust          = "Confian" .. c_ce .. "a",
        lbl_objective      = "Objetivo",
        lbl_hostile_signal = "SINAL HOSTIL",
        lbl_threat_high    = "Amea" .. c_ce .. "a: ALTA",
        lbl_hostile_status = "Status: INIMIGO HOSTIL (1 contato/dia)",
        lbl_gov_obj        = "Amea" .. c_ce .. "a no r" .. a_ac .. "dio 88.4 MHz - Proteja a Clarice!",
        lbl_radio_tag      = "R" .. A_ac .. "DIO",
        lbl_face_tag       = "PRESENCIAL",
        hint_elena         = "Bot" .. a_ti .. "o Falar ou Tecla [V] = Microfone | Enter = Texto | Tecla [K] = Fechar",
        hint_other         = "Enter envia | Tecla [K] fecha | Roda do mouse rola o hist" .. o_ac .. "rico",
        -- Squad Panel
        squad_title        = "Falar com Todos - Ordens ao Grupo (At" .. e_ac .. " 18m)",
        squad_listening    = "Ouvindo agora (%s pr" .. o_ac .. "ximo(s)):",
        squad_none_title   = "Nenhum sobrevivente do grupo est" .. a_ac .. " pr" .. o_ac .. "ximo agora!",
        squad_none_sub     = "Aproxime-se a at" .. e_ac .. " 18 metros dos seus companheiros para dar ordens em grupo.",
        squad_hint         = "Digite uma ordem livre abaixo ou clique em um comando t" .. a_ac .. "tico acima.",
        squad_send         = "Falar p/ Todos",
        squad_ctx_menu     = "[Falar com Todos (%s perto)] Ordens ao Grupo",
        squad_open_panel   = "[Abrir Painel] Falar com Todos (Bot" .. o_ti .. "es + Texto)",
        cmd_follow         = "Me Sigam!",
        cmd_stay           = "Fiquem Aqui",
        cmd_attack         = "Ataquem!",
        cmd_retreat        = "Recuar!",
        cmd_silence        = "Fa" .. c_ce .. "am Sil" .. e_ci .. "ncio",
        cmd_stealth        = "Abaixar (Furtivo)",
        cmd_hide           = "Escondam-se!",
        cmd_scavenge       = "Vasculhar",
        cmd_enter_car      = "Entrar no Carro",
        cmd_exit_car       = "Sair do Carro",
        cmd_heal           = "Me Curem! (Curativo)",
        cmd_status         = "Relat" .. o_ac .. "rio Status",
        -- Context Menu
        ctx_backpack_top   = "[Mochila / Invent" .. a_ac .. "rio da Clarice] Trocar Itens e Cuidados (Vida: %s%%)",
        ctx_main_menu      = "Sobreviventes (Clarice)",
        -- Decisions UI
        dec_recorded       = "DECIS" .. A_ti .. "O REGISTRADA",
        dec_timer          = "Tempo para decidir: %ss  (Teclas [1]-[4] ou clique | Sil" .. e_ci .. "ncio ao zerar)"
    },

    EN = {
        lang_btn           = "Lang: EN",
        lang_title         = "Select Language / Idioma",
        lang_menu_opt      = "[Language / Idioma] Current: English",
        lang_changed       = "Language changed to English!",
        btn_talk_all       = "Talk to All",
        btn_all_mini       = "All",
        btn_backpack       = "Backpack [I]",
        btn_map            = "Map [M]",
        btn_voice_on       = "Voice: ON",
        btn_voice_off      = "Voice: OFF",
        btn_minimize       = "Minimize [-]",
        btn_maximize       = "Maximize [+]",
        btn_cycle_radio    = "Switch Radio >",
        btn_talk_mic       = "Talk [V]",
        btn_recording      = "Recording! [V]",
        btn_transmit       = "Transmit",
        btn_send           = "Send",
        lbl_hunger         = "Hunger",
        lbl_thirst         = "Thirst",
        lbl_health         = "Health",
        lbl_trust          = "Trust",
        lbl_objective      = "Objective",
        lbl_hostile_signal = "HOSTILE SIGNAL",
        lbl_threat_high    = "Threat: HIGH",
        lbl_hostile_status = "Status: HOSTILE ENEMY (1 contact/day)",
        lbl_gov_obj        = "Radio threat on 88.4 MHz - Protect Clarice!",
        lbl_radio_tag      = "RADIO",
        lbl_face_tag       = "IN PERSON",
        hint_elena         = "Talk button or [V] = Mic | Enter = Send | [K] = Close",
        hint_other         = "Enter sends | [K] closes | Mouse wheel scrolls history",
        -- Squad Panel
        squad_title        = "Talk to All - Squad Orders (Within 18m)",
        squad_listening    = "Listening now (%s nearby):",
        squad_none_title   = "No squad survivors are close enough right now!",
        squad_none_sub     = "Move within 18 meters of your companions to give group orders.",
        squad_hint         = "Type a custom order below or click any tactical command above.",
        squad_send         = "Talk to All",
        squad_ctx_menu     = "[Talk to All (%s nearby)] Squad Orders",
        squad_open_panel   = "[Open Panel] Talk to All (Buttons + Text)",
        cmd_follow         = "Follow Me!",
        cmd_stay           = "Stay Here",
        cmd_attack         = "Attack!",
        cmd_retreat        = "Retreat!",
        cmd_silence        = "Be Quiet",
        cmd_stealth        = "Crouch (Stealth)",
        cmd_hide           = "Hide!",
        cmd_scavenge       = "Scavenge",
        cmd_enter_car      = "Enter Car",
        cmd_exit_car       = "Exit Car",
        cmd_heal           = "Heal Me! (First Aid)",
        cmd_status         = "Status Report",
        -- Context Menu
        ctx_backpack_top   = "[Clarice's Backpack / Inventory] Trade Items & Care (HP: %s%%)",
        ctx_main_menu      = "Survivors (Clarice)",
        -- Decisions UI
        dec_recorded       = "DECISION RECORDED",
        dec_timer          = "Time to decide: %ss  (Keys [1]-[4] or click | Silence at 0s)"
    },

    ES = {
        lang_btn           = "Idioma: ES",
        lang_title         = "Seleccionar Idioma / Language",
        lang_menu_opt      = "[Idioma / Language] Actual: Espa" .. n_ti .. "ol",
        lang_changed       = inv_ex .. "Idioma cambiado a Espa" .. n_ti .. "ol!",
        btn_talk_all       = "Hablar Todos",
        btn_all_mini       = "Todos",
        btn_backpack       = "Mochila [I]",
        btn_map            = "Mapa [M]",
        btn_voice_on       = "Voz: ON",
        btn_voice_off      = "Voz: OFF",
        btn_minimize       = "Minimizar [-]",
        btn_maximize       = "Maximizar [+]",
        btn_cycle_radio    = "Cambiar Radio >",
        btn_talk_mic       = "Hablar [V]",
        btn_recording      = "Grabando! [V]",
        btn_transmit       = "Transmitir",
        btn_send           = "Enviar",
        lbl_hunger         = "Hambre",
        lbl_thirst         = "Sed",
        lbl_health         = "Salud",
        lbl_trust          = "Confianza",
        lbl_objective      = "Objetivo",
        lbl_hostile_signal = "SE" .. C(209) .. "AL HOSTIL",
        lbl_threat_high    = "Amenaza: ALTA",
        lbl_hostile_status = "Estado: ENEMIGO HOSTIL (1 contacto/d" .. i_ac .. "a)",
        lbl_gov_obj        = "Amenaza en 88.4 MHz - " .. inv_ex .. "Protege a Clarice!",
        lbl_radio_tag      = "RADIO",
        lbl_face_tag       = "EN PERSONA",
        hint_elena         = "Bot" .. o_ac .. "n Hablar o Tecla [V] = Micr" .. o_ac .. "fono | Enter = Texto | [K] = Cerrar",
        hint_other         = "Enter env" .. i_ac .. "a | [K] cierra | Rueda del rat" .. o_ac .. "n desplaza historial",
        -- Squad Panel
        squad_title        = "Hablar con Todos - " .. O_ac .. "rdenes al Grupo (Hasta 18m)",
        squad_listening    = "Escuchando ahora (%s cerca):",
        squad_none_title   = inv_ex .. "Ning" .. u_ac .. "n superviviente del grupo est" .. a_ac .. " cerca ahora!",
        squad_none_sub     = "Ac" .. e_ac .. "rcate a menos de 18 metros de tus compa" .. n_ti .. "eros para dar " .. o_ac .. "rdenes.",
        squad_hint         = "Escribe una orden libre abajo o haz clic en un comando t" .. a_ac .. "ctico arriba.",
        squad_send         = "Hablar Todos",
        squad_ctx_menu     = "[Hablar con Todos (%s cerca)] " .. O_ac .. "rdenes al Grupo",
        squad_open_panel   = "[Abrir Panel] Hablar con Todos (Botones + Texto)",
        cmd_follow         = inv_ex .. "S" .. i_ac .. "ganme!",
        cmd_stay           = "Qu" .. e_ac .. "dense Aqu" .. i_ac,
        cmd_attack         = inv_ex .. "Ataquen!",
        cmd_retreat        = inv_ex .. "Retirada!",
        cmd_silence        = "Silencio Total",
        cmd_stealth        = "Agacharse (Sigilo)",
        cmd_hide           = inv_ex .. "Esc" .. o_ac .. "ndanse!",
        cmd_scavenge       = "Buscar Recursos",
        cmd_enter_car      = "Subir al Auto",
        cmd_exit_car       = "Bajar del Auto",
        cmd_heal           = inv_ex .. "C" .. u_ac .. "renme!",
        cmd_status         = "Informe Estado",
        -- Context Menu
        ctx_backpack_top   = "[Mochila / Inventario de Clarice] Intercambiar y Cuidar (Salud: %s%%)",
        ctx_main_menu      = "Supervivientes (Clarice)",
        -- Decisions UI
        dec_recorded       = "DECISI" .. O_ac .. "N REGISTRADA",
        dec_timer          = "Tiempo para decidir: %ss  (Teclas [1]-[4] o clic | Silencio al llegar a 0)"
    }
}

function LivingI18n.detectGameDefaultLang()
    local detected = "PT"
    pcall(function()
        if Translator and type(Translator.getLanguage) == "function" then
            local lObj = Translator.getLanguage()
            local lName = lObj and type(lObj.name) == "function" and string.upper(tostring(lObj:name() or "")) or ""
            if string.find(lName, "EN", 1, true) then
                detected = "EN"
            elseif string.find(lName, "ES", 1, true) then
                detected = "ES"
            elseif string.find(lName, "PT", 1, true) then
                detected = "PT"
            end
        end
    end)
    return detected
end

function LivingI18n.getLang()
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if qData then
        if qData.selectedLanguage == "PT" or qData.selectedLanguage == "EN" or qData.selectedLanguage == "ES" then
            return qData.selectedLanguage
        end
        qData.selectedLanguage = LivingI18n.detectGameDefaultLang()
        return qData.selectedLanguage
    end
    return LivingI18n._fallbackLang or "PT"
end

function LivingI18n.setLang(langCode)
    local code = string.upper(tostring(langCode or "PT"))
    if code ~= "PT" and code ~= "EN" and code ~= "ES" then
        code = "PT"
    end
    LivingI18n._fallbackLang = code
    local qData = LivingQuestState and LivingQuestState.getData and LivingQuestState.getData() or nil
    if qData then
        qData.selectedLanguage = code
        qData.preferredLanguage = code
    end
    if LivingDialogueUI and LivingDialogueUI.instance and LivingDialogueUI.instance.applyLanguageLabels then
        LivingDialogueUI.instance:applyLanguageLabels()
    end
    if LivingSquadCommandUI and LivingSquadCommandUI.instance and LivingSquadCommandUI.instance:getIsVisible() then
        LivingSquadCommandUI.instance:close()
        LivingSquadCommandUI.open()
    end
    local p = type(getPlayer) == "function" and getPlayer() or nil
    if p and type(LivingPlayerSay) == "function" then
        LivingPlayerSay(p, LivingI18n.t("lang_changed"))
    end
    return code
end

function LivingI18n.t(key, arg1)
    local lang = LivingI18n.getLang()
    local tbl = LivingI18n.STRINGS[lang] or LivingI18n.STRINGS.PT
    local raw = tbl[key] or LivingI18n.STRINGS.PT[key] or tostring(key or "")
    if arg1 ~= nil then
        local ok, formatted = pcall(string.format, raw, tostring(arg1))
        if ok and formatted then
            return LivingFixText(formatted)
        end
    end
    return LivingFixText(raw)
end
