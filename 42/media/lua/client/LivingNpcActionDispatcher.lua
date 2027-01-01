-- Aplica somente ações permitidas e já validadas pelo Bridge.
require "LivingNpcSettings"
LivingNpcActionDispatcher = LivingNpcActionDispatcher or {}

local ACTIVITY_BY_ACTION = {
    CUT_TREES = "chop_tree",
    GATHER = "scavenge",
    LOOT_HOUSE = "loot_house",
    FISH = "fishing",
    EAT = "eat",
    DRINK = "drink"
}

local function setActivity(npcId, activityId, enabled)
    if not LivingWorldNPC or type(LivingWorldNPC.setNpcActivityEnabled) ~= "function" then
        return false, "Sistema de atividades indisponivel"
    end
    local ok = LivingWorldNPC.setNpcActivityEnabled(npcId, activityId, enabled == true)
    return ok == true, ok == true and nil or "Nao foi possivel alterar a atividade"
end

function LivingNpcActionDispatcher.apply(npcId, actionId, actionArgs)
    if not npcId then return false, "NPC sem identificador" end
    local action = string.upper(tostring(actionId or "NONE"))
    local switches = LivingNpcSettings.get().llmActionSwitches
    local permission = action == "HEAL" and "TREAT_INJURIES" or action
    if switches[permission] == false then return false, "Acao da LLM desativada no mod" end
    local args = type(actionArgs) == "table" and actionArgs or {}

    if action == "EAT" or action == "DRINK" then
        local survivor = LivingSurvivorData and type(LivingSurvivorData.getOrCreateSurvivor) == "function"
            and LivingSurvivorData.getOrCreateSurvivor(npcId) or nil
        if action == "EAT" and survivor and survivor.allowNpcEating == false then
            return false, "Comer est" .. string.char(225) .. " desativado para este NPC"
        end
        if action == "DRINK" and survivor and survivor.allowNpcDrinking == false then
            return false, "Beber est" .. string.char(225) .. " desativado para este NPC"
        end
    end

    local activityId = ACTIVITY_BY_ACTION[action]
    if activityId then
        local enabled = args.enabled ~= false
        return setActivity(npcId, activityId, enabled)
    end

    if action == "TREAT_INJURIES" or action == "HEAL" then
        local target = string.upper(tostring(args.target or "SELF"))
        if target == "PLAYER" then
            return setActivity(npcId, "treat_player", true)
        end
        return setActivity(npcId, "self_treat", true)
    end

    if action == "IDLE" or action == "WAIT" then
        if action == "IDLE" then
            for _, idleActivityId in pairs(ACTIVITY_BY_ACTION) do
                setActivity(npcId, idleActivityId, false)
            end
            setActivity(npcId, "self_treat", false)
            setActivity(npcId, "treat_player", false)
        end
        if LivingWorldNPC and type(LivingWorldNPC.setNpcAction) == "function" then
            local ok, err = LivingWorldNPC.setNpcAction(npcId, "none", { silent = true })
            return ok == true, err
        end
        return false, "Sistema de acoes indisponivel"
    end

    if action == "FOLLOW" then
        if LivingWorldNPC and type(LivingWorldNPC.setNpcAction) == "function" then
            local ok, err = LivingWorldNPC.setNpcAction(npcId, "follow", { silent = true })
            return ok == true, err
        end
        return false, "Sistema de acoes indisponivel"
    end

    -- NONE e REFUSE são estados conversacionais, sem mudança física.
    if action == "NONE" or action == "REFUSE" then return true end
    return false, "Acao sem executor no mod: " .. action
end

return LivingNpcActionDispatcher
