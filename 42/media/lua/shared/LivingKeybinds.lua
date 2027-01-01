--[[
    Living Survivors AI (Fork) - Project Zomboid Build 42
    Arquivo: 42/media/lua/shared/LivingKeybinds.lua
    Descricao: Fonte unica dos atalhos de teclado do mod.

    Para trocar um atalho, altere o nome da tecla na tabela bindings.
    Os modulos de interface, combate, voz, seguimento e lista de NPCs leem esta tabela.
--]]

LivingKeybinds = LivingKeybinds or {}

-- Edite somente esta tabela para remapear os atalhos do mod.
LivingKeybinds.bindings = LivingKeybinds.bindings or {
    inspectNpc = "T",
    combat = "V",
    talk = "X",
    follow = "N",
    openNpcList = "F8",
}

local FALLBACK_CODES = {
    T = 20,
    V = 47,
    X = 45,
    N = 49,
    F8 = 66,
}

local function getBindingName(action)
    local name = LivingKeybinds.bindings and LivingKeybinds.bindings[action]
    if type(name) ~= "string" or name == "" then return nil end
    name = string.upper(name)
    if string.sub(name, 1, 4) == "KEY_" then
        name = string.sub(name, 5)
    end
    return name
end

function LivingKeybinds.getKeyCode(action)
    local name = getBindingName(action)
    if not name then return nil end

    local keyboard = rawget(_G, "Keyboard")
    if keyboard then
        local code = tonumber(keyboard["KEY_" .. name])
        if code then return code end
    end

    return FALLBACK_CODES[name]
end

function LivingKeybinds.getKeyLabel(action)
    local name = getBindingName(action)
    if not name then return "?" end

    local code = LivingKeybinds.getKeyCode(action)
    local keyboard = rawget(_G, "Keyboard")
    if code and keyboard and type(keyboard.getKeyName) == "function" then
        local ok, label = pcall(keyboard.getKeyName, code)
        if ok and type(label) == "string" and label ~= "" then
            return string.upper(label)
        end
    end

    return name
end

return LivingKeybinds
