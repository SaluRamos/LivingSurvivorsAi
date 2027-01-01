local installedPredicate

local function install()
    local qol = ProjectViewpointQOL
    local original = qol and qol.isCompanionBodyRaw
    if type(original) ~= "function" or original == installedPredicate then
        return
    end

    installedPredicate = function(body)
        if body and body:hasModData() then
            local data = body:getModData()
            if data and (data.isLivingSurvivor == true or data.livingSurvivorId ~= nil) then
                return data.livingSurvivorHostile ~= true
            end
        end
        return original(body)
    end
    qol.isCompanionBodyRaw = installedPredicate
    -- Recheck nearby threats with the new companion predicate.
    qol.zombieScanAt = 0
    qol.zombieScanIndex = 0
    qol.zombieScanAccum = false
    qol.zombieScanResult = false
end

Events.OnGameStart.Add(install)
