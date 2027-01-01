require "LivingRoster"
require "LivingSurvivorData"

LivingNpcSettings = {}

LivingNpcSettings.actions = {
    { id = "CUT_TREES", label = "Cortar arvores" },
    { id = "GATHER", label = "Coletar recursos" },
    { id = "LOOT_HOUSE", label = "Lotear residencias" },
    { id = "FISH", label = "Pescar" },
    { id = "EAT", label = "Comer" },
    { id = "DRINK", label = "Beber de lata/garrafa" },
    { id = "IDLE", label = "Ficar sem fazer nada" },
    { id = "TREAT_INJURIES", label = "Tratar ferimentos" },
}

local function bounded(value, fallback, low, high)
    local number = tonumber(value)
    if not number or number ~= number then return fallback end
    return math.max(low, math.min(high, number))
end

local function normalize(input)
    local social = type(input.npcSocial) == "table" and input.npcSocial or {}
    local switches = type(input.llmActionSwitches) == "table" and input.llmActionSwitches or {}
    local minInterval = bounded(social.minIntervalMinutes, 8, 1, 1440)
    local result = {
        npcSocial = {
            enabled = social.enabled ~= false,
            minIntervalMinutes = minInterval,
            maxIntervalMinutes = math.max(minInterval, bounded(social.maxIntervalMinutes, 20, 1, 1440)),
            chancePerAttempt = bounded(social.chancePerAttempt, 0.35, 0, 1),
            maxRounds = math.floor(bounded(social.maxRounds, 3, 1, 4) + 0.5),
            timeWindowEnabled = social.timeWindowEnabled == true,
            startHour = math.floor(bounded(social.startHour, 7, 0, 23) + 0.5),
            endHour = math.floor(bounded(social.endHour, 22, 0, 23) + 0.5),
            pauseBetweenTurnsSeconds = bounded(social.pauseBetweenTurnsSeconds, 0.5, 0, 5),
        },
        llmActionSwitches = {},
    }
    for _, action in ipairs(LivingNpcSettings.actions) do
        result.llmActionSwitches[action.id] = switches[action.id] ~= false
    end
    return result
end

function LivingNpcSettings.get()
    local save = LivingSurvivorData.getSaveRoot()
    if type(save.npcSettings) == "table" then return save.npcSettings end
    LivingRoster.getNpcs(false)
    local legacy = LivingRoster.legacyNpcSettings
    if type(legacy) == "table" then
        save.npcSettings = normalize(legacy)
        return save.npcSettings
    end
    return normalize({})
end

function LivingNpcSettings.save(input)
    local settings = normalize(input)
    LivingSurvivorData.getSaveRoot().npcSettings = settings
    return settings
end
