--[[
    Living Survivors AI - Mod para Project Zomboid (Build 42)
    Arquivo: media/lua/shared/LivingJSON.lua
    Descricao: Parser e serializador JSON leve em puro Lua, sem dependencias externas.
--]]

LivingJSON = {}

local MOJIBAKE_MAP = {
    [160] = 224, [161] = 225, [162] = 226, [163] = 227, [164] = 228,
    [167] = 231, [168] = 232, [169] = 233, [170] = 234, [171] = 235,
    [172] = 236, [173] = 237, [174] = 238, [175] = 239, [178] = 242,
    [179] = 243, [180] = 244, [181] = 245, [182] = 246, [185] = 249,
    [186] = 250, [187] = 251, [188] = 252,
    [128] = 192, [129] = 193, [130] = 194, [131] = 195, [132] = 196,
    [135] = 199, [136] = 200, [137] = 201, [138] = 202, [139] = 203,
    [140] = 204, [141] = 205, [142] = 206, [143] = 207, [146] = 210,
    [147] = 211, [148] = 212, [149] = 213, [150] = 214, [153] = 217,
    [154] = 218, [155] = 219, [156] = 220
}

local C_a_acute = string.char(225)
local C_a_grave = string.char(224)
local C_a_circ  = string.char(226)
local C_a_tilde = string.char(227)
local C_c_cedil = string.char(231)
local C_e_acute = string.char(233)
local C_e_circ  = string.char(234)
local C_i_acute = string.char(237)
local C_o_acute = string.char(243)
local C_o_circ  = string.char(244)
local C_o_tilde = string.char(245)
local C_u_acute = string.char(250)
local C_A_acute = string.char(193)
local C_E_acute = string.char(201)
local C_I_acute = string.char(205)
local C_O_acute = string.char(211)
local C_U_acute = string.char(218)
local C_C_cedil = string.char(199)
local C_A_tilde = string.char(195)
local C_cao     = C_c_cedil .. C_a_tilde .. "o"
local C_coes    = C_c_cedil .. C_o_tilde .. "es"

local QUESTION_WORD_REPAIRS = {
    { "Aten%?%?o", "Aten" .. C_cao },
    { "aten%?%?o", "aten" .. C_cao },
    { "Aten%?ao", "Aten" .. C_cao },
    { "aten%?ao", "aten" .. C_cao },
    { "Cora%?%?o", "Cora" .. C_cao },
    { "cora%?%?o", "cora" .. C_cao },
    { "cora%?ao", "cora" .. C_cao },
    { "Muni%?%?o", "Muni" .. C_cao },
    { "muni%?%?o", "muni" .. C_cao },
    { "muni%?ao", "muni" .. C_cao },
    { "Muni%?%?es", "Muni" .. C_coes },
    { "muni%?%?es", "muni" .. C_coes },
    { "Posi%?%?o", "Posi" .. C_cao },
    { "posi%?%?o", "posi" .. C_cao },
    { "Situa%?%?o", "Situa" .. C_cao },
    { "situa%?%?o", "situa" .. C_cao },
    { "Informa%?%?o", "Informa" .. C_cao },
    { "informa%?%?o", "informa" .. C_cao },
    { "Dire%?%?o", "Dire" .. C_cao },
    { "dire%?%?o", "dire" .. C_cao },
    { "Prote%?%?o", "Prote" .. C_cao },
    { "prote%?%?o", "prote" .. C_cao },
    { "Op%?%?o", "Op" .. C_cao },
    { "op%?%?o", "op" .. C_cao },
    { "Confian%?a", "Confian" .. C_c_cedil .. "a" },
    { "confian%?a", "confian" .. C_c_cedil .. "a" },
    { "Esperan%?osa", "Esperan" .. C_c_cedil .. "osa" },
    { "esperan%?osa", "esperan" .. C_c_cedil .. "osa" },
    { "Esperan%?a", "Esperan" .. C_c_cedil .. "a" },
    { "esperan%?a", "esperan" .. C_c_cedil .. "a" },
    { "Seguran%?a", "Seguran" .. C_c_cedil .. "a" },
    { "seguran%?a", "seguran" .. C_c_cedil .. "a" },
    { "Crian%?a", "Crian" .. C_c_cedil .. "a" },
    { "crian%?a", "crian" .. C_c_cedil .. "a" },
    { "For%?a", "For" .. C_c_cedil .. "a" },
    { "for%?a", "for" .. C_c_cedil .. "a" },
    { "Cabe%?a", "Cabe" .. C_c_cedil .. "a" },
    { "cabe%?a", "cabe" .. C_c_cedil .. "a" },
    { "Solu%?o", "Solu" .. C_c_cedil .. "o" },
    { "solu%?o", "solu" .. C_c_cedil .. "o" },
    { "Solu%?ando", "Solu" .. C_c_cedil .. "ando" },
    { "solu%?ando", "solu" .. C_c_cedil .. "ando" },
    { "Fa%?a", "Fa" .. C_c_cedil .. "a" },
    { "fa%?a", "fa" .. C_c_cedil .. "a" },
    { "Come%?a", "Come" .. C_c_cedil .. "a" },
    { "come%?a", "come" .. C_c_cedil .. "a" },
    { "Come%?ou", "Come" .. C_c_cedil .. "ou" },
    { "come%?ou", "come" .. C_c_cedil .. "ou" },
    { "Abra%?ad", "Abra" .. C_c_cedil .. "ad" },
    { "abra%?ad", "abra" .. C_c_cedil .. "ad" },
    { "Sagu%?o", "Sagu" .. C_a_tilde .. "o" },
    { "sagu%?o", "sagu" .. C_a_tilde .. "o" },
    { "Est%?o", "Est" .. C_a_tilde .. "o" },
    { "est%?o", "est" .. C_a_tilde .. "o" },
    { "N%?o", "N" .. C_a_tilde .. "o" },
    { "n%?o", "n" .. C_a_tilde .. "o" },
    { "S%?o", "S" .. C_a_tilde .. "o" },
    { "s%?o", "s" .. C_a_tilde .. "o" },
    { "V%?o", "V" .. C_a_tilde .. "o" },
    { "v%?o", "v" .. C_a_tilde .. "o" },
    { "M%?e", "M" .. C_a_tilde .. "e" },
    { "m%?e", "m" .. C_a_tilde .. "e" },
    { "Irm%?o", "Irm" .. C_a_tilde .. "o" },
    { "irm%?o", "irm" .. C_a_tilde .. "o" },
    { "Ch%?o", "Ch" .. C_a_tilde .. "o" },
    { "ch%?o", "ch" .. C_a_tilde .. "o" },
    { "M%?o", "M" .. C_a_tilde .. "o" },
    { "m%?o", "m" .. C_a_tilde .. "o" },
    { "P%?o", "P" .. C_a_tilde .. "o" },
    { "p%?o", "p" .. C_a_tilde .. "o" },
    { "Ent%?o", "Ent" .. C_a_tilde .. "o" },
    { "ent%?o", "ent" .. C_a_tilde .. "o" },
    { "Miss%?o", "Miss" .. C_a_tilde .. "o" },
    { "miss%?o", "miss" .. C_a_tilde .. "o" },
    { "Transmiss%?o", "Transmiss" .. C_a_tilde .. "o" },
    { "transmiss%?o", "transmiss" .. C_a_tilde .. "o" },
    { "Caminh%?o", "Caminh" .. C_a_tilde .. "o" },
    { "caminh%?o", "caminh" .. C_a_tilde .. "o" },
    { "Avi%?o", "Avi" .. C_a_tilde .. "o" },
    { "avi%?o", "avi" .. C_a_tilde .. "o" },
    { "Port%?o", "Port" .. C_a_tilde .. "o" },
    { "port%?o", "port" .. C_a_tilde .. "o" },
    { "Bot%?o", "Bot" .. C_a_tilde .. "o" },
    { "bot%?o", "bot" .. C_a_tilde .. "o" },
    { "Gal%?o", "Gal" .. C_a_tilde .. "o" },
    { "gal%?o", "gal" .. C_a_tilde .. "o" },
    { "Voc%?", "Voc" .. C_e_circ },
    { "voc%?", "voc" .. C_e_circ },
    { "Tr%?s", "Tr" .. C_e_circ .. "s" },
    { "tr%?s", "tr" .. C_e_circ .. "s" },
    { "Sil%?ncio", "Sil" .. C_e_circ .. "ncio" },
    { "sil%?ncio", "sil" .. C_e_circ .. "ncio" },
    { "Frequ%?ncia", "Frequ" .. C_e_circ .. "ncia" },
    { "frequ%?ncia", "frequ" .. C_e_circ .. "ncia" },
    { "Urg%?ncia", "Urg" .. C_e_circ .. "ncia" },
    { "urg%?ncia", "urg" .. C_e_circ .. "ncia" },
    { "Emerg%?ncia", "Emerg" .. C_e_circ .. "ncia" },
    { "emerg%?ncia", "emerg" .. C_e_circ .. "ncia" },
    { "Sobreviv%?ncia", "Sobreviv" .. C_e_circ .. "ncia" },
    { "sobreviv%?ncia", "sobreviv" .. C_e_circ .. "ncia" },
    { "Refer%?ncia", "Refer" .. C_e_circ .. "ncia" },
    { "refer%?ncia", "refer" .. C_e_circ .. "ncia" },
    { "Dist%?ncia", "Dist" .. C_a_circ .. "ncia" },
    { "dist%?ncia", "dist" .. C_a_circ .. "ncia" },
    { "C%?mbio", "C" .. C_a_circ .. "mbio" },
    { "c%?mbio", "c" .. C_a_circ .. "mbio" },
    { "Mec%?nico", "Mec" .. C_a_circ .. "nico" },
    { "mec%?nico", "mec" .. C_a_circ .. "nico" },
    { "(%s)Al%?(%s)", "%1Al" .. C_o_circ .. "%2" },
    { "(%s)al%?(%s)", "%1al" .. C_o_circ .. "%2" },
    { "V%?nculo", "V" .. C_i_acute .. "nculo" },
    { "v%?nculo", "v" .. C_i_acute .. "nculo" },
    { "Fam%?lia", "Fam" .. C_i_acute .. "lia" },
    { "fam%?lia", "fam" .. C_i_acute .. "lia" },
    { "Edif%?cio", "Edif" .. C_i_acute .. "cio" },
    { "edif%?cio", "edif" .. C_i_acute .. "cio" },
    { "In%?cio", "In" .. C_i_acute .. "cio" },
    { "in%?cio", "in" .. C_i_acute .. "cio" },
    { "Pol%?cia", "Pol" .. C_i_acute .. "cia" },
    { "pol%?cia", "pol" .. C_i_acute .. "cia" },
    { "Cl%?nica", "Cl" .. C_i_acute .. "nica" },
    { "cl%?nica", "cl" .. C_i_acute .. "nica" },
    { "Ve%?culo", "Ve" .. C_i_acute .. "culo" },
    { "ve%?culo", "ve" .. C_i_acute .. "culo" },
    { "N%?vel", "N" .. C_i_acute .. "vel" },
    { "n%?vel", "n" .. C_i_acute .. "vel" },
    { "Poss%?vel", "Poss" .. C_i_acute .. "vel" },
    { "poss%?vel", "poss" .. C_i_acute .. "vel" },
    { "Dif%?cil", "Dif" .. C_i_acute .. "cil" },
    { "dif%?cil", "dif" .. C_i_acute .. "cil" },
    { "F%?cil", "F" .. C_a_acute .. "cil" },
    { "f%?cil", "f" .. C_a_acute .. "cil" },
    { "Bab%?", "Bab" .. C_a_acute },
    { "bab%?", "bab" .. C_a_acute },
    { "R%?dio", "R" .. C_a_acute .. "dio" },
    { "r%?dio", "r" .. C_a_acute .. "dio" },
    { "R%?pido", "R" .. C_a_acute .. "pido" },
    { "r%?pido", "r" .. C_a_acute .. "pido" },
    { "T%?tica", "T" .. C_a_acute .. "tica" },
    { "t%?tica", "t" .. C_a_acute .. "tica" },
    { "T%?tico", "T" .. C_a_acute .. "tico" },
    { "t%?tico", "t" .. C_a_acute .. "tico" },
    { "Arm%?rio", "Arm" .. C_a_acute .. "rio" },
    { "arm%?rio", "arm" .. C_a_acute .. "rio" },
    { "%?gua", C_A_acute .. "gua" },
    { "d'%?gua", "d'" .. C_a_acute .. "gua" },
    { "M%?dica", "M" .. C_e_acute .. "dica" },
    { "m%?dica", "m" .. C_e_acute .. "dica" },
    { "M%?dico", "M" .. C_e_acute .. "dico" },
    { "m%?dico", "m" .. C_e_acute .. "dico" },
    { "Rem%?dio", "Rem" .. C_e_acute .. "dio" },
    { "rem%?dio", "rem" .. C_e_acute .. "dio" },
    { "Pr%?dio", "Pr" .. C_e_acute .. "dio" },
    { "pr%?dio", "pr" .. C_e_acute .. "dio" },
    { "T%?rreo", "T" .. C_e_acute .. "rreo" },
    { "t%?rreo", "t" .. C_e_acute .. "rreo" },
    { "Ex%?rcito", "Ex" .. C_e_acute .. "rcito" },
    { "ex%?rcito", "ex" .. C_e_acute .. "rcito" },
    { "Algu%?m", "Algu" .. C_e_acute .. "m" },
    { "algu%?m", "algu" .. C_e_acute .. "m" },
    { "Ningu%?m", "Ningu" .. C_e_acute .. "m" },
    { "ningu%?m", "ningu" .. C_e_acute .. "m" },
    { "Tamb%?m", "Tamb" .. C_e_acute .. "m" },
    { "tamb%?m", "tamb" .. C_e_acute .. "m" },
    { "(%s)At%?(%s)", "%1At" .. C_e_acute .. "%2" },
    { "(%s)at%?(%s)", "%1at" .. C_e_acute .. "%2" },
    { "Est%?", "Est" .. C_a_acute },
    { "est%?", "est" .. C_a_acute },
    { "Atr%?s", "Atr" .. C_a_acute .. "s" },
    { "atr%?s", "atr" .. C_a_acute .. "s" },
    { "(%s)L%?(%s)", "%1L" .. C_a_acute .. "%2" },
    { "(%s)l%?(%s)", "%1l" .. C_a_acute .. "%2" },
    { "(%s)J%?(%s)", "%1J" .. C_a_acute .. "%2" },
    { "(%s)j%?(%s)", "%1j" .. C_a_acute .. "%2" },
    { "(%s)S%?(%s)", "%1S" .. C_o_acute .. "%2" },
    { "(%s)s%?(%s)", "%1s" .. C_o_acute .. "%2" },
    { "N%?s", "N" .. C_o_acute .. "s" },
    { "n%?s", "n" .. C_o_acute .. "s" },
    { "Pr%?ximo", "Pr" .. C_o_acute .. "ximo" },
    { "pr%?ximo", "pr" .. C_o_acute .. "ximo" },
    { "Hist%?ria", "Hist" .. C_o_acute .. "ria" },
    { "hist%?ria", "hist" .. C_o_acute .. "ria" }
}

function LivingFixText(str)
    if not str or type(str) ~= "string" then return str end
    local len = string.len(str)
    if len == 0 then return str end

    -- 1. Converte U+FFFD (65533) e par UTF-8 (195/194 + byte) para caracteres Latin-1 validos
    local needsScan = false
    for i = 1, len do
        local b = string.byte(str, i)
        if b and (b > 255 or b == 195 or b == 194) then
            needsScan = true
            break
        end
    end

    local s = str
    if needsScan then
        local out = {}
        local i = 1
        while i <= len do
            local b1 = string.byte(s, i)
            local b2 = (i < len) and string.byte(s, i + 1) or nil
            if b1 and b1 > 255 then
                table.insert(out, "?")
                i = i + 1
            elseif b1 == 195 and b2 and MOJIBAKE_MAP[b2] then
                table.insert(out, string.char(MOJIBAKE_MAP[b2]))
                i = i + 2
            elseif b1 == 194 and b2 and b2 >= 160 and b2 <= 191 then
                table.insert(out, string.char(b2))
                i = i + 2
            else
                table.insert(out, string.sub(s, i, i))
                i = i + 1
            end
        end
        s = table.concat(out)
    end

    -- 2. Se houver '?' dentro de palavras (de historicos antigos salvos no ModData), repara
    if string.find(s, "?", 1, true) then
        for _, pair in ipairs(QUESTION_WORD_REPAIRS) do
            s = string.gsub(s, pair[1], pair[2])
        end
    end

    return s
end

-- Escapa string para JSON 100% ASCII puro (\u00xx para acentos), imune a diferencas UTF-8 vs Windows-1252 no getFileWriter
local function escapeJsonString(rawStr)
    local s = rawStr
    if type(LivingFixText) == "function" then
        s = LivingFixText(s)
    end
    local out = { '"' }
    local len = string.len(s)
    for i = 1, len do
        local b = string.byte(s, i)
        if not b then
            -- ignora
        elseif b == 34 then
            table.insert(out, '\\"')
        elseif b == 92 then
            table.insert(out, '\\\\')
        elseif b == 8 then
            table.insert(out, '\\b')
        elseif b == 12 then
            table.insert(out, '\\f')
        elseif b == 10 then
            table.insert(out, '\\n')
        elseif b == 13 then
            table.insert(out, '\\r')
        elseif b == 9 then
            table.insert(out, '\\t')
        elseif b < 32 or b >= 127 then
            table.insert(out, string.format("\\u%04x", b))
        else
            table.insert(out, string.char(b))
        end
    end
    table.insert(out, '"')
    return table.concat(out)
end

-- Codificador: Converte tabela/valores Lua em string JSON
local function encodeValue(val)
    local t = type(val)
    if t == "nil" then
        return "null"
    elseif t == "boolean" then
        return val and "true" or "false"
    elseif t == "number" then
        return tostring(val)
    elseif t == "string" then
        return escapeJsonString(val)
    elseif t == "table" then
        -- Verifica se e um array sequencial numerico
        local isArray = true
        local maxIdx = 0
        local count = 0
        for k, v in pairs(val) do
            count = count + 1
            if type(k) == "number" and math.floor(k) == k and k >= 1 then
                if k > maxIdx then maxIdx = k end
            else
                isArray = false
            end
        end
        if count == 0 then
            return "[]"
        end
        if isArray and maxIdx == count then
            local items = {}
            for i = 1, count do
                table.insert(items, encodeValue(val[i]))
            end
            return "[" .. table.concat(items, ",") .. "]"
        else
            local items = {}
            for k, v in pairs(val) do
                table.insert(items, '"' .. tostring(k) .. '":' .. encodeValue(v))
            end
            return "{" .. table.concat(items, ",") .. "}"
        end
    else
        return '"' .. tostring(val) .. '"'
    end
end

function LivingJSON.encode(tbl)
    return encodeValue(tbl)
end

-- Decodificador: Converte string JSON em tabela Lua
function LivingJSON.decode(str)
    if not str or type(str) ~= "string" or string.len(str) == 0 then
        return nil
    end

    local index = 1
    local len = string.len(str)

    local function skipWhitespace()
        while index <= len do
            local c = string.sub(str, index, index)
            if c == ' ' or c == '\t' or c == '\n' or c == '\r' then
                index = index + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        index = index + 1 -- pula a aspas de abertura
        local startPos = index
        local parts = {}
        while index <= len do
            local c = string.sub(str, index, index)
            if c == '"' then
                if index > startPos then
                    table.insert(parts, string.sub(str, startPos, index - 1))
                end
                index = index + 1
                return table.concat(parts)
            elseif c == '\\' then
                if index > startPos then
                    table.insert(parts, string.sub(str, startPos, index - 1))
                end
                local nextChar = string.sub(str, index + 1, index + 1)
                if nextChar == '"' or nextChar == '\\' or nextChar == '/' then
                    table.insert(parts, nextChar)
                    index = index + 2
                    startPos = index
                elseif nextChar == 'b' then
                    table.insert(parts, '\b')
                    index = index + 2
                    startPos = index
                elseif nextChar == 'f' then
                    table.insert(parts, '\f')
                    index = index + 2
                    startPos = index
                elseif nextChar == 'n' then
                    table.insert(parts, '\n')
                    index = index + 2
                    startPos = index
                elseif nextChar == 'r' then
                    table.insert(parts, '\r')
                    index = index + 2
                    startPos = index
                elseif nextChar == 't' then
                    table.insert(parts, '\t')
                    index = index + 2
                    startPos = index
                elseif nextChar == 'u' then
                    local hex = string.sub(str, index + 2, index + 5)
                    local code = tonumber(hex, 16)
                    if code then
                        if code <= 255 then
                            table.insert(parts, string.char(code))
                        elseif code == 0x2013 or code == 0x2014 then
                            table.insert(parts, "-")
                        elseif code == 0x2018 or code == 0x2019 then
                            table.insert(parts, "'")
                        elseif code == 0x201C or code == 0x201D then
                            table.insert(parts, '"')
                        elseif code == 0x2026 then
                            table.insert(parts, "...")
                        elseif code ~= 0xFFFD then
                            table.insert(parts, "")
                        end
                    end
                    index = index + 6
                    startPos = index
                else
                    table.insert(parts, nextChar)
                    index = index + 2
                    startPos = index
                end
            else
                index = index + 1
            end
        end
        if len >= startPos then
            table.insert(parts, string.sub(str, startPos, len))
        end
        return table.concat(parts)
    end

    local function parseNumber()
        local startPos = index
        while index <= len do
            local c = string.sub(str, index, index)
            if (c >= '0' and c <= '9') or c == '-' or c == '+' or c == '.' or c == 'e' or c == 'E' then
                index = index + 1
            else
                break
            end
        end
        local numStr = string.sub(str, startPos, index - 1)
        return tonumber(numStr) or 0
    end

    local function parseArray()
        index = index + 1 -- pula '['
        local arr = {}
        skipWhitespace()
        if string.sub(str, index, index) == ']' then
            index = index + 1
            return arr
        end
        while index <= len do
            local val = parseValue()
            table.insert(arr, val)
            skipWhitespace()
            local c = string.sub(str, index, index)
            if c == ']' then
                index = index + 1
                return arr
            elseif c == ',' then
                index = index + 1
                skipWhitespace()
            else
                index = index + 1
            end
        end
        return arr
    end

    local function parseObject()
        index = index + 1 -- pula '{'
        local obj = {}
        skipWhitespace()
        if string.sub(str, index, index) == '}' then
            index = index + 1
            return obj
        end
        while index <= len do
            skipWhitespace()
            if string.sub(str, index, index) ~= '"' then break end
            local key = parseString()
            skipWhitespace()
            if string.sub(str, index, index) == ':' then
                index = index + 1
            end
            skipWhitespace()
            local val = parseValue()
            obj[key] = val
            skipWhitespace()
            local c = string.sub(str, index, index)
            if c == '}' then
                index = index + 1
                return obj
            elseif c == ',' then
                index = index + 1
            else
                index = index + 1
            end
        end
        return obj
    end

    parseValue = function()
        skipWhitespace()
        if index > len then return nil end
        local c = string.sub(str, index, index)
        if c == '"' then
            return parseString()
        elseif c == '{' then
            return parseObject()
        elseif c == '[' then
            return parseArray()
        elseif c == 't' and string.sub(str, index, index + 3) == "true" then
            index = index + 4
            return true
        elseif c == 'f' and string.sub(str, index, index + 4) == "false" then
            index = index + 5
            return false
        elseif c == 'n' and string.sub(str, index, index + 3) == "null" then
            index = index + 4
            return nil
        else
            return parseNumber()
        end
    end

    local ok, res = pcall(parseValue)
    if ok then return res end
    return nil
end
