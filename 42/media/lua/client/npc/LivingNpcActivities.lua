-- Registry for manually enabled NPC activities.
-- Animation names and action variables mirror the Build 42 player action graph.

LivingWorldNPC = LivingWorldNPC or {}
LivingNpcActivities = LivingNpcActivities or {}

local Activities = LivingNpcActivities
local ActorLib = LivingWorldNPC.ActorLib

local C_a_grave = string.char(224)
local C_a_acute = string.char(225)
local C_a_tilde = string.char(227)
local C_c_cedil = string.char(231)
local C_e_acute = string.char(233)
local C_i_acute = string.char(237)
local C_o_acute = string.char(243)
local C_o_tilde = string.char(245)

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function nowMs()
    if LivingWorldNPC._internal and type(LivingWorldNPC._internal.getNowMs) == "function" then
        local ok, value = pcall(LivingWorldNPC._internal.getNowMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) then return tonumber(value) end
    end
    return (os.time and os.time() or 0) * 1000
end

local function copyParams(source, defaults)
    local out = {}
    for key, defaultValue in pairs(defaults or {}) do
        local value = type(source) == "table" and source[key] or nil
        if type(defaultValue) == "number" then
            value = tonumber(value) or defaultValue
            out[key] = value
        elseif type(defaultValue) == "string" then
            out[key] = (type(value) == "string" and value ~= "") and value or defaultValue
        else
            out[key] = value ~= nil and value or defaultValue
        end
    end
    return out
end

local function getConfig(survivor, id)
    if type(survivor.npcActivities) ~= "table" then survivor.npcActivities = {} end
    local definition = Activities.definitionsById[id]
    if not definition then return nil end
    local current = survivor.npcActivities[id]
    if type(current) ~= "table" then current = {} end
    current.enabled = current.enabled == true
    current.params = copyParams(current.params, definition.defaultParams)
    survivor.npcActivities[id] = current
    return current
end

local function objectDescription(object)
    if not object then return "" end
    local parts = {}
    pcall(function()
        if object.getObjectName then table.insert(parts, tostring(object:getObjectName() or "")) end
    end)
    pcall(function()
        if object.getName then table.insert(parts, tostring(object:getName() or "")) end
    end)
    pcall(function()
        local sprite = object.getSprite and object:getSprite() or nil
        if sprite then
            if sprite.getName then table.insert(parts, tostring(sprite:getName() or "")) end
            local props = sprite.getProperties and sprite:getProperties() or nil
            if props and props.get then
                table.insert(parts, tostring(props:get("GroupName") or ""))
                table.insert(parts, tostring(props:get("CustomName") or ""))
            end
        end
    end)
    pcall(function()
        local props = object.getProperties and object:getProperties() or nil
        if props and props.get then
            table.insert(parts, tostring(props:get("GroupName") or ""))
            table.insert(parts, tostring(props:get("CustomName") or ""))
        end
    end)
    pcall(function()
        if object.getClass then table.insert(parts, tostring(object:getClass() or "")) end
    end)
    return lower(table.concat(parts, " "))
end

local function squareObjects(square)
    local out = {}
    if not square then return out end
    local objects = nil
    pcall(function() objects = square:getObjects() end)
    if not objects then return out end
    local ok, size = pcall(function() return objects:size() end)
    if not ok then return out end
    for index = 0, size - 1 do
        local object = nil
        pcall(function() object = objects:get(index) end)
        if object then table.insert(out, object) end
    end
    return out
end

local function getSquare(x, y, z)
    if type(getCell) ~= "function" then return nil end
    local ok, cell = pcall(getCell)
    if not ok or not cell or type(cell.getGridSquare) ~= "function" then return nil end
    local good, square = pcall(cell.getGridSquare, cell, math.floor(x), math.floor(y), math.floor(z))
    return good and square or nil
end

local function withinRadius(char, object, radius)
    local x, y, z = nil, nil, nil
    if object and object.getSquare then
        pcall(function()
            local square = object:getSquare()
            if square then x, y, z = square:getX() + 0.5, square:getY() + 0.5, square:getZ() end
        end)
    end
    if x == nil then
        pcall(function()
            if object.getX then x = object:getX() end
            if object.getY then y = object:getY() end
            if object.getZ then z = object:getZ() end
        end)
    end
    if x == nil then return nil end
    local dz = math.abs((tonumber(char:getZ()) or 0) - (tonumber(z) or 0))
    if dz > 0.75 then return nil end
    local dx = x - (tonumber(char:getX()) or 0)
    local dy = y - (tonumber(char:getY()) or 0)
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > (tonumber(radius) or 0) then return nil end
    return distance
end

local function findObject(char, radius, predicate)
    if not char or type(predicate) ~= "function" then return nil end
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(tonumber(radius) or 1))
    local best, bestDistance = nil, math.huge
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square then
                for _, object in ipairs(squareObjects(square)) do
                    local distance = withinRadius(char, object, radius)
                    if distance and predicate(object, square) and distance < bestDistance then
                        best, bestDistance = object, distance
                    end
                end
            end
        end
    end
    return best
end

local function isItemBroken(item)
    if not item then return true end
    local broken = false
    pcall(function()
        if type(item.isBroken) == "function" and item:isBroken() == true then
            broken = true
        elseif type(item.getCondition) == "function" and type(item.getConditionMax) == "function" then
            local cMax = tonumber(item:getConditionMax()) or 0
            local c = tonumber(item:getCondition()) or 0
            if cMax > 0 and c <= 0 then
                broken = true
            end
        end
    end)
    return broken
end

local function hasItem(char, predicate)
    if not char or type(predicate) ~= "function" then return nil end
    local handPrimary, handSecondary = nil, nil
    pcall(function()
        if type(char.getPrimaryHandItem) == "function" then handPrimary = char:getPrimaryHandItem() end
        if type(char.getSecondaryHandItem) == "function" then handSecondary = char:getSecondaryHandItem() end
    end)
    if handPrimary and predicate(handPrimary) then return handPrimary end
    if handSecondary and predicate(handSecondary) then return handSecondary end

    local inventory = nil
    pcall(function() inventory = char:getInventory() end)
    if not inventory then return nil end
    local items = nil
    pcall(function() items = inventory:getItems() end)
    if not items then return nil end
    local ok, count = pcall(function() return items:size() end)
    if not ok then return nil end
    local containers = {}
    for index = 0, count - 1 do
        local item = nil
        pcall(function() item = items:get(index) end)
        if item then
            if predicate(item) then return item end
            pcall(function()
                if type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() == true then
                    local sub = type(item.getItemContainer) == "function" and item:getItemContainer() or nil
                    if sub then table.insert(containers, sub) end
                end
            end)
        end
    end
    for _, subInv in ipairs(containers) do
        local subItems = nil
        pcall(function() subItems = subInv:getItems() end)
        if subItems then
            local okSub, subCount = pcall(function() return subItems:size() end)
            if okSub then
                for si = 0, subCount - 1 do
                    local sItem = nil
                    pcall(function() sItem = subItems:get(si) end)
                    if sItem and predicate(sItem) then return sItem end
                end
            end
        end
    end
    return nil
end

local function getItemFluidContainer(item)
    local fluid = nil
    pcall(function()
        if item and type(item.getFluidContainer) == "function" then fluid = item:getFluidContainer() end
    end)
    return fluid
end

local function isFilledSafeFluidContainer(item)
    local fluid = getItemFluidContainer(item)
    if not fluid then return false end
    local empty, tainted, isBleach = true, false, false
    pcall(function()
        if type(fluid.isEmpty) == "function" then
            empty = fluid:isEmpty() == true
        elseif type(fluid.getAmount) == "function" then
            local amount = tonumber(fluid:getAmount())
            empty = amount == nil or amount <= 0
        end
        tainted = type(fluid.isTainted) == "function" and fluid:isTainted() == true
        local primary = type(fluid.getPrimaryFluid) == "function" and fluid:getPrimaryFluid() or nil
        local fluidType = primary and type(primary.getFluidType) == "function" and primary:getFluidType() or nil
        isBleach = FluidType and FluidType.Bleach ~= nil and fluidType == FluidType.Bleach
    end)
    return not empty and not tainted and not isBleach
end

local function isUnsafeConsumableItem(item)
    local unsafe = false
    pcall(function()
        if item.isRotten and item:isRotten() == true then unsafe = true end
        if item.isPoison and item:isPoison() == true then unsafe = true end
        if item.isbDangerousUncooked and item:isbDangerousUncooked() == true then unsafe = true end
        if item.isBurnt and item:isBurnt() == true then unsafe = true end
    end)
    return unsafe
end

local function isNpcDrinkItem(item)
    if not item or isUnsafeConsumableItem(item) then return false end
    if isFilledSafeFluidContainer(item) then return true end
    local isFood, eatType, menuOption = false, "", ""
    pcall(function()
        isFood = type(item.IsFood) == "function" and item:IsFood() == true
        if isFood then
            eatType = lower(item:getEatType())
            menuOption = lower(item:getCustomMenuOption())
        end
    end)
    return isFood and (string.find(eatType, "drink", 1, true) ~= nil
        or string.find(eatType, "bottle", 1, true) ~= nil
        or string.find(eatType, "popcan", 1, true) ~= nil
        or string.find(menuOption, "drink", 1, true) ~= nil
        or string.find(menuOption, "beber", 1, true) ~= nil)
end

local function isNpcSafeFoodItem(item)
    if not item or isUnsafeConsumableItem(item) or isNpcDrinkItem(item) then return false end
    local isFood = false
    local fullType, calories, hunger = "", 0, 0
    pcall(function()
        isFood = type(item.IsFood) == "function" and item:IsFood() == true
        if not isFood then return end
        fullType = lower(item:getFullType())
        calories = tonumber(item:getCalories()) or 0
        hunger = tonumber(item:getHungerChange()) or 0
    end)
    return isFood and fullType ~= "base.cigarettes" and (calories > 0 or hunger < 0)
end

local function findNpcConsumptionItem(char, kind)
    local predicate = kind == "drink" and isNpcDrinkItem or isNpcSafeFoodItem
    return hasItem(char, predicate)
end

local function npcHasBodyDamage(char)
    local hasBodyDamage = false
    pcall(function()
        hasBodyDamage = type(char.getBodyDamage) == "function" and char:getBodyDamage() ~= nil
    end)
    return hasBodyDamage
end

local function addNpcStat(char, stat, amount)
    if not stat or (tonumber(amount) or 0) == 0 then return end
    pcall(function()
        local stats = type(char.getStats) == "function" and char:getStats() or nil
        if stats and type(stats.add) == "function" then stats:add(stat, tonumber(amount) or 0) end
    end)
end

local function consumeNpcFoodWithoutBodyDamage(char, item)
    if not CharacterStat then return false end
    local function read(method)
        local ok, value = pcall(function()
            return type(item[method]) == "function" and tonumber(item[method](item)) or 0
        end)
        return ok and (tonumber(value) or 0) or 0
    end
    addNpcStat(char, CharacterStat.HUNGER, read("getHungerChange"))
    addNpcStat(char, CharacterStat.THIRST, read("getThirstChange"))
    addNpcStat(char, CharacterStat.ENDURANCE, read("getEnduranceChange"))
    addNpcStat(char, CharacterStat.STRESS, read("getStressChange"))
    addNpcStat(char, CharacterStat.FATIGUE, read("getFatigueChange"))
    local ok = pcall(function()
        if type(item.UseAndSync) == "function" then
            item:UseAndSync()
        elseif type(item.Use) == "function" then
            item:Use()
        else
            error("Food item has no consumption method")
        end
    end)
    return ok
end

local function consumeNpcFluidWithoutBodyDamage(char, fluid, amount, percentage)
    if not fluid or not CharacterStat then return false end
    local consume
    local ok = pcall(function()
        consume = fluid:removeFluid(amount * percentage, true)
    end)
    if not ok or not consume then return false end
    local function read(method)
        local readOk, value = pcall(function()
            return type(consume[method]) == "function" and tonumber(consume[method](consume)) or 0
        end)
        return readOk and (tonumber(value) or 0) or 0
    end
    addNpcStat(char, CharacterStat.THIRST, read("getThirstChange"))
    addNpcStat(char, CharacterStat.HUNGER, read("getHungerChange"))
    addNpcStat(char, CharacterStat.ENDURANCE, read("getEnduranceChange"))
    addNpcStat(char, CharacterStat.STRESS, read("getStressChange"))
    addNpcStat(char, CharacterStat.FATIGUE, read("getFatigueChange"))
    addNpcStat(char, CharacterStat.BOREDOM, read("getUnhappyChange"))
    addNpcStat(char, CharacterStat.UNHAPPINESS, read("getUnhappyChange"))
    return true
end

local function consumeNpcItem(char, survivorId, item, kind)
    if not char or not item then return false end
    local inventory = type(char.getInventory) == "function" and char:getInventory() or nil
    local stillInInventory = false
    pcall(function()
        stillInInventory = inventory and type(inventory.contains) == "function" and inventory:contains(item) == true
    end)
    if not stillInInventory then return false end

    local realConsumption = (kind == "eat" and LivingWorldNPC.activateRealHungry == true)
        or (kind == "drink" and LivingWorldNPC.activateRealThirst == true)
    if not realConsumption then
        return true, false
    end

    local consumed = false
    local consumedFraction = 1.0
    local nutritionSnapshot = nil
    if kind == "drink" and getItemFluidContainer(item) then
        local fluid = getItemFluidContainer(item)
        local amount = 0
        pcall(function() amount = type(fluid.getAmount) == "function" and tonumber(fluid:getAmount()) or 0 end)
        if amount > 0 and type(char.DrinkFluid) == "function" then
            local thirst = 0
            pcall(function()
                local stats = type(char.getStats) == "function" and char:getStats() or nil
                if stats and CharacterStat and CharacterStat.THIRST ~= nil and type(stats.get) == "function" then
                    thirst = math.max(0, tonumber(stats:get(CharacterStat.THIRST)) or 0)
                end
            end)
            local desiredAmount = math.max(amount * 0.25, thirst * 2)
            local percentage = math.max(0, math.min(1, desiredAmount / amount))
            if LivingWorldNPC.activateRealHungry == true
                and type(LivingWorldNPC.captureNpcNutritionIntake) == "function" then
                local okSnapshot, snapshot = pcall(LivingWorldNPC.captureNpcNutritionIntake, item, percentage)
                if okSnapshot then nutritionSnapshot = snapshot end
            end
            if npcHasBodyDamage(char) then
                local ok, result = pcall(char.DrinkFluid, char, item, percentage)
                consumed = ok and result == true
            else
                consumed = consumeNpcFluidWithoutBodyDamage(char, fluid, amount, percentage)
            end
            if consumed then consumedFraction = percentage end
        end
    elseif type(char.Eat) == "function" then
        if LivingWorldNPC.activateRealHungry == true
            and type(LivingWorldNPC.captureNpcNutritionIntake) == "function" then
            local okSnapshot, snapshot = pcall(LivingWorldNPC.captureNpcNutritionIntake, item, 1.0)
            if okSnapshot then nutritionSnapshot = snapshot end
        end
        if npcHasBodyDamage(char) then
            local ok, result = pcall(char.Eat, char, item, 1.0)
            consumed = ok and result == true
        else
            consumed = consumeNpcFoodWithoutBodyDamage(char, item)
        end
    end

    if consumed and LivingWorldNPC.activateRealHungry == true
        and type(LivingWorldNPC.recordNpcNutritionIntake) == "function" then
        pcall(LivingWorldNPC.recordNpcNutritionIntake, survivorId, nutritionSnapshot or item, consumedFraction)
    end
    if consumed and survivorId and type(LivingWorldNPC.saveNpcInventory) == "function" then
        pcall(LivingWorldNPC.saveNpcInventory, char, survivorId)
    end
    return consumed, consumed
end

local function clearConsumedActivityItemFromHands(char, state, item)
    if not char or not item or (state and state.npcActivityHandCaptured) then return end
    local inventory = type(char.getInventory) == "function" and char:getInventory() or nil
    local stillInInventory = true
    pcall(function()
        stillInInventory = inventory and type(inventory.contains) == "function"
            and inventory:contains(item) == true
    end)
    if stillInInventory then return end

    pcall(function()
        local changed = false
        if type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() == item then
            char:setPrimaryHandItem(nil)
            changed = true
        end
        if type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() == item then
            char:setSecondaryHandItem(nil)
            changed = true
        end
        if changed and type(char.resetEquippedHandsModels) == "function" then
            char:resetEquippedHandsModels()
        end
    end)
end

local function setCharacterHandModelOverride(char, fieldName, model)
    if not char or type(fieldName) ~= "string" then return false end
    local value = model ~= nil and tostring(model) or ""
    if type(char) == "table" then
        local ok = pcall(function() char[fieldName] = value end)
        if not ok then return false end
        local readOk, current = pcall(function() return char[fieldName] end)
        return not readOk or tostring(current or "") == value
    end

    local setterName = fieldName == "overridePrimaryHandModel" and "setOverridePrimaryHandModel"
        or fieldName == "overrideSecondaryHandModel" and "setOverrideSecondaryHandModel"
        or nil
    local vp = _G and _G["LivingViewpointTopDown"] or nil
    local setter = setterName and vp and vp[setterName] or nil
    if type(setter) == "function" then
        local callOk, applied = pcall(setter, char, value)
        return callOk and applied == true
    end
    return false
end

local function getCharacterHandModelOverride(char, fieldName)
    if not char or type(fieldName) ~= "string" then return nil end
    if type(char) == "table" then
        local ok, value = pcall(function() return char[fieldName] end)
        return ok and value or nil
    end

    local getterName = fieldName == "overridePrimaryHandModel" and "getOverridePrimaryHandModel"
        or fieldName == "overrideSecondaryHandModel" and "getOverrideSecondaryHandModel"
        or nil
    local vp = _G and _G["LivingViewpointTopDown"] or nil
    local getter = getterName and vp and vp[getterName] or nil
    if type(getter) == "function" then
        local callOk, value = pcall(getter, char)
        if callOk then return value end
    end
    return nil
end

local function getItemStaticHandModel(item)
    local staticModel = nil
    pcall(function()
        if type(item.getStaticModel) == "function" then
            staticModel = tostring(item:getStaticModel() or "")
        end
    end)
    if not staticModel or staticModel == "" then return nil end

    -- Match ModelManager's filled-container hand model choice for bottles and cans.
    pcall(function()
        local fluid = type(item.getFluidContainer) == "function" and item:getFluidContainer() or nil
        local ratio = fluid and type(fluid.getFilledRatio) == "function" and tonumber(fluid:getFilledRatio()) or 0
        local worldStatic = type(item.getWorldStaticItem) == "function" and tostring(item:getWorldStaticItem() or "") or ""
        local fluidModel = worldStatic ~= "" and (worldStatic .. "_Fluid") or ""
        local manager = ScriptManager and ScriptManager.instance or nil
        if ratio and ratio > 0.5 and fluidModel ~= "" and manager
            and type(manager.getModelScript) == "function" and manager:getModelScript(fluidModel) then
            staticModel = fluidModel
        end
    end)
    return staticModel
end

local function captureConsumptionItemVisualState(char, state)
    if not char or not state or state.npcActivityConsumptionModelCaptured then return end
    state.npcActivityOriginalOverridePrimary = nil
    state.npcActivityOriginalOverrideSecondary = nil
    state.npcActivityOriginalOverridePrimary = getCharacterHandModelOverride(char, "overridePrimaryHandModel")
    state.npcActivityOriginalOverrideSecondary = getCharacterHandModelOverride(char, "overrideSecondaryHandModel")
    state.npcActivityPreviousHideWeaponModel = type(char.isHideWeaponModel) == "function" and char:isHideWeaponModel() or false
    state.npcActivityPreviousHideHandL = type(char.isHideEquippedHandL) == "function" and char:isHideEquippedHandL() or false
    state.npcActivityPreviousHideHandR = type(char.isHideEquippedHandR) == "function" and char:isHideEquippedHandR() or false
    state.npcActivityConsumptionModelCaptured = true
end

local function refreshConsumptionItemModel(char, state)
    if not char or not state or state.npcActivityConsumptionModelRefreshPending ~= true
        or nowMs() < (state.npcActivityConsumptionModelRefreshAtMs or 0) then
        return
    end
    local activeModel = true
    if type(char.hasActiveModel) == "function" then
        local ok, active = pcall(char.hasActiveModel, char)
        activeModel = ok and active == true
    end
    if not activeModel then
        state.npcActivityConsumptionModelRefreshAtMs = nowMs() + 250
        return
    end
    pcall(function()
        if type(char.resetEquippedHandsModels) == "function" then
            char:resetEquippedHandsModels()
        elseif type(char.resetModelNextFrame) == "function" then
            char:resetModelNextFrame()
        end
    end)
    state.npcActivityConsumptionModelRefreshPending = nil
    state.npcActivityConsumptionModelRefreshAtMs = nil
end

local function applyConsumptionItemModel(char, state, item)
    local activityId = state and state.npcActivityId or nil
    if not char or not state or not item or (activityId ~= "eat" and activityId ~= "drink") then return false end
    local staticModel = getItemStaticHandModel(item)
    if not staticModel then return false end

    captureConsumptionItemVisualState(char, state)

    local modelField = activityId == "drink" and "overrideSecondaryHandModel" or "overridePrimaryHandModel"
    local otherField = activityId == "drink" and "overridePrimaryHandModel" or "overrideSecondaryHandModel"
    local eatType = type(item.getEatType) == "function" and tostring(item:getEatType() or "") or ""
    local foodType = eatType
    if activityId == "drink" then
        if foodType == "" then foodType = "bottle" end
    else
        if eatType == "Can" then
            foodType = "can"
        elseif eatType == "Candrink" or eatType == "Popcan" then
            foodType = "drink"
        elseif eatType == "EatBox" then
            foodType = "eatBox"
        elseif eatType == "Plate" then
            foodType = "NoSpoon"
        elseif eatType == "2handbowl" then
            foodType = "bowl"
        end
    end
    pcall(function()
        if foodType ~= "" then
            char:setVariable("FoodType", foodType)
        elseif type(char.clearVariable) == "function" then
            char:clearVariable("FoodType")
        else
            char:setVariable("FoodType", "")
        end
    end)
    local currentModel = getCharacterHandModelOverride(char, modelField)
    if state.npcActivityConsumptionModel == staticModel and tostring(currentModel or "") == staticModel then
        refreshConsumptionItemModel(char, state)
        return true
    end
    local applied = setCharacterHandModelOverride(char, otherField, nil)
        and setCharacterHandModelOverride(char, modelField, staticModel)
    if not applied then return false end

    pcall(function()
        if type(char.setPrimaryHandItem) == "function" then char:setPrimaryHandItem(nil) end
        if type(char.setSecondaryHandItem) == "function" then char:setSecondaryHandItem(nil) end
        if type(char.setHideEquippedHandL) == "function" then char:setHideEquippedHandL(false) end
        if type(char.setHideEquippedHandR) == "function" then char:setHideEquippedHandR(false) end
        if type(char.setHideWeaponModel) == "function" then char:setHideWeaponModel(false) end
        if type(char.resetEquippedHandsModels) == "function" then
            char:resetEquippedHandsModels()
        elseif type(char.resetModelNextFrame) == "function" then
            char:resetModelNextFrame()
        end
    end)
    state.npcActivityConsumptionModel = staticModel
    state.npcActivityConsumptionModelRefreshPending = true
    state.npcActivityConsumptionModelRefreshAtMs = nowMs() + 100
    return true
end

local function hasTag(item, tagName)
    if not item or type(item.hasTag) ~= "function" or not ItemTag then return false end
    local tag = ItemTag[tagName]
    if tag == nil then return false end
    local ok, found = pcall(item.hasTag, item, tag)
    return ok and found == true
end

local function isAxe(item)
    if not item or isItemBroken(item) then return false end
    if hasTag(item, "CHOP_TREE") then return true end
    local ok, damage = pcall(function() return item and item.getTreeDamage and item:getTreeDamage() end)
    return ok and (tonumber(damage) or 0) > 0
end

local function isFishingRod(item)
    if not item or isItemBroken(item) then return false end
    if hasTag(item, "FISHING_ROD") then return true end
    local text = ""
    pcall(function()
        text = tostring((item.getFullType and item:getFullType()) or (item.getType and item:getType()) or "")
    end)
    return string.find(lower(text), "fishingrod", 1, true) ~= nil
end

local function isDirtyBandageName(text)
    return string.find(text, "dirty", 1, true) ~= nil
end

local function isCleanBandage(item)
    if not item or isItemBroken(item) then return false end
    local text = ""
    pcall(function()
        text = lower((item.getFullType and item:getFullType()) or (item.getType and item:getType()) or "")
    end)
    if isDirtyBandageName(text) then return false end
    if hasTag(item, "REUSABLE_BANDAGE") or hasTag(item, "BANDAGE") then return true end
    local power = 0
    pcall(function()
        if type(item.getBandagePower) == "function" then power = tonumber(item:getBandagePower()) or 0 end
    end)
    if power > 0 then return true end
    return string.find(text, "bandage", 1, true) ~= nil
        or string.find(text, "rippedsheets", 1, true) ~= nil
        or string.find(text, "rippedcloth", 1, true) ~= nil
        or string.find(text, "denimstrips", 1, true) ~= nil
        or string.find(text, "leatherstrips", 1, true) ~= nil
end

local function hasBandage(item)
    if isCleanBandage(item) then return true end
    if not item or isItemBroken(item) then return false end
    local power = 0
    pcall(function()
        if type(item.getBandagePower) == "function" then power = tonumber(item:getBandagePower()) or 0 end
    end)
    if power > 0 then return true end
    local text = ""
    pcall(function()
        text = lower((item.getFullType and item:getFullType()) or (item.getType and item:getType()) or "")
    end)
    return string.find(text, "bandage", 1, true) ~= nil
        or string.find(text, "rippedsheets", 1, true) ~= nil
        or string.find(text, "rippedcloth", 1, true) ~= nil
        or string.find(text, "denimstrips", 1, true) ~= nil
        or string.find(text, "leatherstrips", 1, true) ~= nil
end

local function hasWound(survivor)
    local health = survivor and survivor.health or nil
    if type(health) ~= "table" then return false end
    if (tonumber(health.hp) or 100) < 99.5 then return true end
    if type(health.wounds) == "table" and #health.wounds > 0 then return true end
    if type(health.bodyPartDamage) == "table" then
        for _, dmg in pairs(health.bodyPartDamage) do
            if (tonumber(dmg) or 0) > 0 then return true end
        end
    end
    return false
end

local function isWaterSquare(square)
    if not square then return false end
    local water = false
    pcall(function()
        if type(square.hasFloorOverWater) == "function" and square:hasFloorOverWater() == true then
            return
        end
        if IsoFlagType and IsoFlagType.water ~= nil and type(square.getProperties) == "function" then
            local props = square:getProperties()
            if props and type(props.has) == "function" and props:has(IsoFlagType.water) == true then
                water = true
                return
            end
        end
        if type(square.isWaterSquare) == "function" and square:isWaterSquare() == true then
            water = true
            return
        end
        if type(square.getWaterObject) == "function" and square:getWaterObject() ~= nil then
            water = true
            return
        end
    end)
    return water
end

local function findBestAdjacentStandable(char, tx, ty, tz, avoidWater)
    local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
    local floorZ = math.floor((tonumber(tz) or 0) + 0.5)
    local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
    local bestSq, bestDist = nil, math.huge
    local offsets = {
        { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
        { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 }
    }
    for _, off in ipairs(offsets) do
        local sq = getSquare(tx + off[1], ty + off[2], floorZ)
        if sq and (not avoidWater or not isWaterSquare(sq)) and (not standFn or standFn(sq)) then
            local ax, ay = sq:getX() + 0.5, sq:getY() + 0.5
            local d = math.sqrt((ax - cx)^2 + (ay - cy)^2)
            if d < bestDist then
                bestSq, bestDist = sq, d
            end
        end
    end
    return bestSq, bestDist
end

local function hasAdjacentStandableShore(square)
    if not square then return false end
    local sx, sy, sz = square:getX(), square:getY(), square:getZ()
    local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
    for ox = -1, 1 do
        for oy = -1, 1 do
            if ox ~= 0 or oy ~= 0 then
                local adj = getSquare(sx + ox, sy + oy, sz)
                if adj and not isWaterSquare(adj) then
                    if not standFn or standFn(adj) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function findWaterSquare(char, radius)
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local searchR = math.max(1, tonumber(radius) or 1)
    local tileRadius = math.max(1, math.ceil(searchR))
    local bestShore, bestShoreDist = nil, math.huge
    local sawAnyWater = false
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square and isWaterSquare(square) then
                local dx, dy = (x + 0.5) - cx, (y + 0.5) - cy
                local distance = math.sqrt(dx * dx + dy * dy)
                if distance <= searchR then
                    sawAnyWater = true
                    if distance <= 1.55 or hasAdjacentStandableShore(square) then
                        if distance < bestShoreDist then
                            bestShore, bestShoreDist = square, distance
                        end
                    end
                end
            end
        end
    end
    if bestShore then return bestShore, nil end
    if sawAnyWater then return nil, "requer margem acess" .. C_i_acute .. "vel perto da " .. C_a_acute .. "gua" end
    return nil, "requer " .. C_a_acute .. "gua dentro do raio"
end

local function isFurnitureCandidate(object)
    return ActorLib and type(ActorLib.isFurnitureSpriteCandidate) == "function"
        and ActorLib.isFurnitureSpriteCandidate(object) == true
end

local function resolveSeat(char, object)
    if not ActorLib or type(ActorLib.resolveFurnitureSeatPlan) ~= "function" then return nil end
    local ok, plan = pcall(ActorLib.resolveFurnitureSeatPlan, char, object)
    return ok and plan or nil
end

local function isSinkObject(object)
    if not object then return false end
    local spriteName = ""
    pcall(function()
        local sprite = object.getSprite and object:getSprite() or nil
        if sprite and sprite.getName then
            spriteName = lower(sprite:getName() or "")
        end
    end)
    if string.find(spriteName, "fixtures_sinks_", 1, true) ~= nil then
        return true
    end
    local name = objectDescription(object)
    return string.find(name, "sink", 1, true) ~= nil
        or string.find(name, "sinks", 1, true) ~= nil
        or string.find(name, "washbasin", 1, true) ~= nil
        or string.find(name, "lavatorio", 1, true) ~= nil
end

local function resolveObjectApproachPlan(char, object)
    if not char or not object then return nil end
    local objSq = nil
    pcall(function() if object.getSquare then objSq = object:getSquare() end end)
    if not objSq then return nil end

    local facingStr = nil
    pcall(function()
        local sprite = object.getSprite and object:getSprite() or nil
        local props = sprite and sprite.getProperties and sprite:getProperties() or nil
        if props and props.get then
            local f = props:get("Facing")
            if type(f) == "string" and f ~= "" then facingStr = f end
        end
        if not facingStr then
            local objProps = object.getProperties and object:getProperties() or nil
            if objProps and objProps.get then
                local f = objProps:get("Facing")
                if type(f) == "string" and f ~= "" then facingStr = f end
            end
        end
        if not facingStr and type(object.getFacing) == "function" then
            local dir = object:getFacing()
            if dir and ActorLib and type(ActorLib.dirToName) == "function" then
                local name = ActorLib.dirToName(dir)
                if type(name) == "string" and name ~= "" then facingStr = name end
            end
        end
    end)

    local preferredDir = facingStr
    if not preferredDir and ActorLib and type(ActorLib.deltaToCardinalDir) == "function" and type(ActorLib.dirToName) == "function" then
        local _, dirName = ActorLib.deltaToCardinalDir(
            (tonumber(char:getX()) or 0) - (objSq:getX() + 0.5),
            (tonumber(char:getY()) or 0) - (objSq:getY() + 0.5)
        )
        preferredDir = dirName
    end

    local approachSq = nil
    if ActorLib and type(ActorLib.resolveFurnitureApproachSquare) == "function" then
        local ok, sq = pcall(ActorLib.resolveFurnitureApproachSquare, objSq, preferredDir or "S", char:getX(), char:getY())
        if ok and sq then approachSq = sq end
    end
    if not approachSq then
        local tx, ty, tz = objSq:getX(), objSq:getY(), objSq:getZ()
        local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
        local canStepFn = ActorLib and ActorLib.canStepBetween
        local bestDist = math.huge
        for _, off in ipairs({ { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }) do
            local sq = getSquare(tx + off[1], ty + off[2], tz)
            if sq and (not standFn or standFn(sq)) and (not canStepFn or canStepFn(sq, objSq)) then
                local d = math.sqrt((sq:getX() + 0.5 - (tonumber(char:getX()) or 0))^2 + (sq:getY() + 0.5 - (tonumber(char:getY()) or 0))^2)
                if d < bestDist then
                    bestDist = d
                    approachSq = sq
                end
            end
        end
    end
    if not approachSq then return nil end
    local ax = approachSq:getX()
    local ay = approachSq:getY()
    local ox = objSq:getX() or ax
    local oy = objSq:getY() or ay
    local dx = ox - ax
    local dy = oy - ay
    local dLen = math.sqrt(dx * dx + dy * dy)
    local closeX = ax + 0.5
    local closeY = ay + 0.5
    if dLen > 0.01 then
        -- Aproxima o ponto de parada até quase encostar na pia/objeto
        closeX = closeX + (dx / dLen) * 0.24
        closeY = closeY + (dy / dLen) * 0.24
    end
    return {
        approachSq = approachSq,
        approachX = closeX,
        approachY = closeY,
        approachZ = approachSq:getZ(),
        tightArrival = true
    }
end

local function findNearestObjectPlan(char, radius, defaultRadius, predicate, notFoundMsg, blockedMsg)
    if not char then return nil, notFoundMsg end
    local searchR = math.max(1, tonumber(radius) or defaultRadius)
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(searchR))
    local candidates = {}
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square then
                for _, object in ipairs(squareObjects(square)) do
                    local distance = withinRadius(char, object, searchR)
                    if distance and predicate(object, square) then
                        table.insert(candidates, { object = object, distance = distance })
                    end
                end
            end
        end
    end
    if #candidates == 0 then
        return nil, notFoundMsg
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    for _, candidate in ipairs(candidates) do
        local plan = resolveObjectApproachPlan(char, candidate.object)
        if plan then
            return { object = candidate.object, approachPlan = plan }, nil
        end
    end
    return nil, blockedMsg
end

local function findNearestSinkPlan(char, radius)
    return findNearestObjectPlan(
        char,
        radius,
        4,
        isSinkObject,
        "requer pia pr" .. C_o_acute .. "xima",
        "requer espa" .. C_c_cedil .. "o livre em frente " .. C_a_grave .. " pia"
    )
end

local function isCookingSurfaceObject(object)
    if not object then return false end
    local isCookObj = false
    pcall(function()
        if type(instanceof) == "function" then
            isCookObj = (instanceof(object, "IsoStove") == true)
                or (instanceof(object, "IsoBarbecue") == true)
        end
    end)
    if isCookObj then return true end
    local name = objectDescription(object)
    return string.find(name, "stove", 1, true) ~= nil
        or string.find(name, "oven", 1, true) ~= nil
        or string.find(name, "bbq", 1, true) ~= nil
        or string.find(name, "barbecue", 1, true) ~= nil
        or string.find(name, "microwave", 1, true) ~= nil
        or string.find(name, "appliances_cooking", 1, true) ~= nil
        or string.find(name, "woodstove", 1, true) ~= nil
        or string.find(name, "fogao", 1, true) ~= nil
end

local function findNearestCookPlan(char, radius)
    return findNearestObjectPlan(
        char,
        radius,
        15,
        isCookingSurfaceObject,
        "requer fog" .. C_a_tilde .. "o, forno ou churrasqueira pr" .. C_o_acute .. "xima",
        "requer espa" .. C_c_cedil .. "o livre em frente ao fog" .. C_a_tilde .. "o"
    )
end

local function isToiletObject(object)
    if ActorLib and type(ActorLib.isToiletObject) == "function" then
        return ActorLib.isToiletObject(object)
    end
    return false
end

local function findNearestToiletPlan(char, radius)
    if not char then return nil, "requer vaso sanit" .. C_a_acute .. "rio pr" .. C_o_acute .. "ximo" end
    local searchR = math.max(1, tonumber(radius) or 12)
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(searchR))
    local candidates = {}
    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square then
                for _, object in ipairs(squareObjects(square)) do
                    local distance = withinRadius(char, object, searchR)
                    if distance and isToiletObject(object) then
                        table.insert(candidates, { object = object, distance = distance })
                    end
                end
            end
        end
    end
    if #candidates == 0 then
        return nil, "requer vaso sanit" .. C_a_acute .. "rio pr" .. C_o_acute .. "ximo"
    end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)

    local sawWithSeatingData = false
    for _, candidate in ipairs(candidates) do
        local toilet = candidate.object
        local plan = resolveSeat(char, toilet)
        if plan then
            return { object = toilet, seatPlan = plan }, nil
        end
        if ActorLib and type(ActorLib.getFurnitureFacingAndOffset) == "function" then
            local okInfo, info = pcall(ActorLib.getFurnitureFacingAndOffset, toilet)
            if okInfo and info and info.hasSeatingData then
                sawWithSeatingData = true
            end
        end
    end
    if sawWithSeatingData then
        return nil, "requer espa" .. C_c_cedil .. "o livre ao redor do vaso sanit" .. C_a_acute .. "rio"
    end
    return nil, "vaso sem assento compat" .. C_i_acute .. "vel com seating data"
end

local function getCardinalObjectFacing(object)
    if not object then return nil end
    local facingName = nil
    pcall(function()
        if type(object.getFacing) == "function" then
            local facing = object:getFacing()
            if ActorLib and type(ActorLib.dirToName) == "function" then
                facingName = ActorLib.dirToName(facing)
            elseif type(facing) == "string" then
                facingName = facing
            end
        end
    end)
    if facingName == "N" or facingName == "S" or facingName == "E" or facingName == "W" then
        return facingName
    end

    pcall(function()
        local sprite = type(object.getSprite) == "function" and object:getSprite() or nil
        local props = sprite and type(sprite.getProperties) == "function" and sprite:getProperties() or nil
        local facing = props and type(props.get) == "function" and props:get("Facing") or nil
        if type(facing) == "string" and (facing == "N" or facing == "S" or facing == "E" or facing == "W") then
            facingName = facing
        end
    end)
    return facingName
end

local function findSeatNearObject(char, target, radius, toiletOnly)
    if not target then return nil end
    if toiletOnly then
        if isFurnitureCandidate(target) then return resolveSeat(char, target) end
        return nil
    end
    local tx, ty, tz = nil, nil, nil
    pcall(function()
        local square = target:getSquare()
        if square then tx, ty, tz = square:getX(), square:getY(), square:getZ() end
    end)
    if tx == nil then return nil end
    local tvFacing = getCardinalObjectFacing(target)
    local frontDx, frontDy = nil, nil
    if tvFacing == "N" then
        frontDx, frontDy = 0, -1
    elseif tvFacing == "S" then
        frontDx, frontDy = 0, 1
    elseif tvFacing == "E" then
        frontDx, frontDy = 1, 0
    elseif tvFacing == "W" then
        frontDx, frontDy = -1, 0
    end
    if not frontDx then return nil end
    local seatRange = math.max(2, math.min(4, math.floor((tonumber(radius) or 4) / 2)))
    local bestPlan, bestDistance, bestLateralDistance = nil, math.huge, math.huge
    for x = tx - seatRange, tx + seatRange do
        for y = ty - seatRange, ty + seatRange do
            local square = getSquare(x, y, tz)
            for _, object in ipairs(squareObjects(square)) do
                if isFurnitureCandidate(object) and not isToiletObject(object) then
                    local plan = resolveSeat(char, object)
                    if plan then
                        local dx = (tonumber(plan.seatX) or (x + 0.5)) - (tx + 0.5)
                        local dy = (tonumber(plan.seatY) or (y + 0.5)) - (ty + 0.5)
                        local forwardDistance = dx * frontDx + dy * frontDy
                        local distance = math.sqrt(dx * dx + dy * dy)
                        local lateralDistance = math.abs(dx * frontDy - dy * frontDx)
                        if forwardDistance > 0.01 and (
                            distance < bestDistance - 0.0001
                            or (math.abs(distance - bestDistance) <= 0.0001 and lateralDistance < bestLateralDistance)
                        ) then
                            bestPlan, bestDistance, bestLateralDistance = plan, distance, lateralDistance
                        end
                    end
                end
            end
        end
    end
    return bestPlan
end

local function currentSquare(char)
    local ok, square = pcall(function() return char:getCurrentSquare() end)
    if ok and square then return square end
    return getSquare(char:getX(), char:getY(), char:getZ())
end

local function startBumpAnimation(char, bumpType, hideWeapon)
    if not char or type(bumpType) ~= "string" or bumpType == "" then return end
    local md = char.getModData and char:getModData() or nil
    if md then
        md.livingActivityBumpType = bumpType
        md.livingActivityHideWeapon = (hideWeapon == true)
    end
    pcall(function()
        local bh = char.getPathFindBehavior2 and char:getPathFindBehavior2() or nil
        if bh then pcall(function() bh:cancel() end) end
        if char.setMoving then char:setMoving(false) end
        if char.setRunning then char:setRunning(false) end
        if char.setHideWeaponModel then char:setHideWeaponModel(hideWeapon == true) end
        if char.setBumpFall then char:setBumpFall(false) end
        if char.setBumpDone then char:setBumpDone(false) end
        char:setVariable("ALifeActor", true)
        if hideWeapon == true then
            char:setVariable("ALifeWeaponHeld", false)
            char:setVariable("ALifeAimWalk", false)
        end
        char:setVariable("BumpFall", false)
        char:setVariable("BumpDone", false)
        char:setVariable("BumpAnimFinished", false)
        char:setVariable("bMoving", false)
        char:setVariable("bPathfind", false)
        char:setVariable("BumpType", bumpType)
        if char.setBumpType then char:setBumpType(bumpType) end
        if BumpedState and char.changeState and char.getCurrentState
            and char:getCurrentState() ~= BumpedState.instance() then
            char:changeState(BumpedState.instance())
        end
    end)
end

local function stopBumpAnimation(char)
    if not char then return end
    local md = char.getModData and char:getModData() or nil
    if md then
        md.livingActivityBumpType = nil
        md.livingActivityHideWeapon = nil
    end
    pcall(function()
        if char.setHideWeaponModel then char:setHideWeaponModel(false) end
        if char.clearVariable then char:clearVariable("BumpType") else char:setVariable("BumpType", "") end
        char:setVariable("BumpDone", true)
        char:setVariable("BumpAnimFinished", true)
        char:setVariable("BumpFall", false)
        if char.setBumpType then char:setBumpType("") end
        if BumpedState and ZombieIdleState and char.changeState and char.getCurrentState
            and char:getCurrentState() == BumpedState.instance() then
            char:changeState(ZombieIdleState.instance())
        end
    end)
end

local function activityCondition(definition, char, survivor, params)
    if type(definition.condition) ~= "function" then
        return nil, "atividade sem condi" .. C_c_cedil .. C_a_tilde .. "o de in" .. C_i_acute .. "cio"
    end
    return definition.condition(char, survivor, params)
end

local function resolveBumpType(definition, params, target, survivor)
    if type(definition.getBumpType) == "function" then
        return definition.getBumpType(params, target, survivor)
    end
    return definition.bumpType
end

local equipActivityItem
local clearAnimation
local disableActivityAndResetAction

local definitions = {
    {
        id = "fishing", label = "Pescar", bumpType = "ALifeFishingIdle", targetKind = "water",
        conditionText = "Vara de pesca equipada ou no invent" .. C_a_acute .. "rio e " .. C_a_acute .. "gua no raio.",
        defaultParams = { durationSec = 20, searchRadius = 8 }
    },
    {
        id = "exercise", label = "Exercitar-se", targetKind = "none", hideWeapon = true,
        conditionText = "Sem combate ativo. O tipo de exerc" .. C_i_acute .. "cio escolhe o clipe do jogador.",
        defaultParams = { durationSec = 20, exerciseType = "squats" }
    },
    {
        id = "dance", label = "Dan" .. C_c_cedil .. "ar", bumpType = "ALifeDance", targetKind = "none", hideWeapon = true,
        conditionText = "Sem combate ativo. O NPC dan" .. C_c_cedil .. "a no local por alguns segundos.",
        defaultParams = { durationSec = 30, danceType = "hiphop" }
    },
    {
        id = "wash_sink", label = "Lavar-se na pia", bumpType = "ALifeWashFace", targetKind = "sink", hideWeapon = true,
        conditionText = "Pia dentro do raio configurado.",
        defaultParams = { durationSec = 12, searchRadius = 4 }
    },
    {
        id = "scavenge", label = "Coletar recursos", targetKind = "outdoors",
        conditionText = "NPC em " .. C_a_acute .. "rea externa e sem zumbis pr" .. C_o_acute .. "ximos.",
        defaultParams = { durationSec = 18, searchRadius = 50, focusCategory = "None" }
    },
    {
        id = "chop_tree", label = "Cortar arvore", bumpType = "ALifeChopTree", targetKind = "tree",
        conditionText = "Machado dispon" .. C_i_acute .. "vel e " .. C_a_acute .. "rvore dentro do raio.",
        defaultParams = { durationSec = 20, searchRadius = 10 }
    },
    {
        id = "watch_tv", label = "Assistir TV", targetKind = "television_seat", requiresSeat = true,
        conditionText = "TV e assento com SeatingData pr" .. C_o_acute .. "ximos.",
        defaultParams = { durationSec = 30, searchRadius = 8 }
    },
    {
        id = "cook", label = "Cozinhar", bumpType = "ALifeCook", targetKind = "cooking_surface",
        hideWeapon = true, faceBeforeStart = true,
        conditionText = "Fog" .. C_a_tilde .. "o, forno ou churrasqueira dentro do raio.",
        defaultParams = { durationSec = 18, searchRadius = 15 }
    },
    {
        id = "self_treat", label = "Tratar ferimentos", targetKind = "bandage", hideWeapon = true,
        conditionText = "Ferimento registrado no NPC. Usa atadura/tecido rasgado ou busca tecidos sem prote" .. C_c_cedil .. C_a_tilde .. "o pr" .. C_o_acute .. "ximos para rasgar.",
        defaultParams = { durationSec = 6, searchRadius = 15 }
    },
    {
        id = "treat_player", label = "Tratar ferimento do player", bumpType = "ALifeSearchMid", targetKind = "player", hideWeapon = true,
        conditionText = "Player ferido dentro do raio. N" .. C_a_tilde .. "o requer itens no invent" .. C_a_acute .. "rio.",
        defaultParams = { durationSec = 5, searchRadius = 20 }
    },
    {
        id = "toilet", label = "Usar o banheiro", targetKind = "toilet_seat", requiresSeat = true,
        conditionText = "Vaso sanit" .. C_a_acute .. "rio com assento compat" .. C_i_acute .. "vel com SeatingData.",
        defaultParams = { durationSec = 15, searchRadius = 12 }
    },
    {
        id = "loot_house", label = "Lotear casa", targetKind = "loot_house",
        conditionText = "Itens dispon" .. C_i_acute .. "veis na resid" .. string.char(234) .. "ncia atual ou dentro do raio em " .. C_a_acute .. "rea externa.",
        defaultParams = { durationSec = 120, searchRadius = 15 }
    },
    {
        id = "eat", label = "Comer", bumpType = "ALifeSnackBite", targetKind = "inventory", hideWeapon = true, oneShot = true,
        conditionText = "Comida segura no invent" .. C_a_acute .. "rio do NPC.",
        defaultParams = { durationSec = 2.2 }
    },
    {
        id = "drink", label = "Beber de lata/garrafa", bumpType = "ALifeBottleSip", targetKind = "inventory", hideWeapon = true, oneShot = true,
        conditionText = "Bebida segura em lata ou garrafa no invent" .. C_a_acute .. "rio do NPC.",
        defaultParams = { durationSec = 2.2 }
    },
    {
        id = "transfer_items", label = "Transferir itens", bumpType = "ALifeSearchMid", targetKind = "inventory",
        hideInDetailsUI = true,
        conditionText = "Invent" .. C_a_acute .. "rio do NPC cont" .. C_e_acute .. "m pelo menos um item.",
        defaultParams = { durationSec = 8 }
    }
}

local function stopActivitySound(char, soundRef)
    if not char or soundRef == nil then return end
    pcall(function()
        if type(char.stopOrTriggerSound) == "function" then
            char:stopOrTriggerSound(soundRef)
        elseif type(char.getEmitter) == "function" then
            local em = char:getEmitter()
            if em and type(em.stopSound) == "function" then
                em:stopSound(soundRef)
            end
        end
    end)
end

local function playActivitySound(char, soundName)
    if not char or type(soundName) ~= "string" or soundName == "" then return nil end
    local ref = nil
    pcall(function()
        if type(char.playSound) == "function" then
            ref = char:playSound(soundName)
        elseif type(char.getEmitter) == "function" then
            local em = char:getEmitter()
            if em and type(em.playSound) == "function" then
                ref = em:playSound(soundName)
            end
        end
    end)
    return ref
end

local function randomUnitFloat()
    if type(ZombRandFloat) == "function" then
        local ok, v = pcall(ZombRandFloat, 0.0, 1.0)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if type(ZombRand) == "function" then
        local ok, v = pcall(ZombRand, 10000)
        if ok and tonumber(v) then return tonumber(v) / 10000.0 end
    end
    if type(math) == "table" and type(math.random) == "function" then
        return math.random()
    end
    return 0.5
end

local function randomInt(minVal, maxVal)
    local lo = math.floor(tonumber(minVal) or 1)
    local hi = math.floor(tonumber(maxVal) or lo)
    if hi <= lo then return lo end
    if type(ZombRand) == "function" then
        local ok, v = pcall(ZombRand, hi - lo + 1)
        if ok and tonumber(v) then
            return lo + math.floor(tonumber(v))
        end
    end
    if type(math) == "table" and type(math.random) == "function" then
        return math.random(lo, hi)
    end
    return lo
end

local function createTrashItemForNpc()
    local trashItem = nil
    pcall(function()
        if type(Fishing) == "table" and type(Fishing.trashItems) == "table" and #Fishing.trashItems > 0
            and type(instanceItem) == "function" then
            local idx = randomInt(1, #Fishing.trashItems)
            trashItem = instanceItem(Fishing.trashItems[idx])
        end
    end)
    if not trashItem and type(instanceItem) == "function" then
        local fallbacks = { "Base.Seaweed", "Base.RippedSheetsDirty", "Base.BrokenFishingNet", "Base.TinCanEmpty", "Base.WaterBottleEmpty" }
        local idx = randomInt(1, #fallbacks)
        pcall(function() trashItem = instanceItem(fallbacks[idx]) end)
    end
    return trashItem
end

local function tryAttachInventoryBaitForNpc(char, rod)
    if not char or not rod or type(rod.getModData) ~= "function" then return nil end
    local rodMd = rod:getModData()
    if not rodMd then return nil end
    if rodMd.fishing_Lure ~= nil then return rodMd.fishing_Lure end
    if type(Fishing) ~= "table" or type(Fishing.lure) ~= "table" or type(Fishing.lure.All) ~= "table" then
        return nil
    end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    local items = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if not items or type(items.size) ~= "function" then return nil end
    local okCount, count = pcall(function() return items:size() end)
    if not okCount then return nil end
    for i = 0, count - 1 do
        local it = nil
        pcall(function() it = items:get(i) end)
        local ft = nil
        pcall(function() ft = it and it.getFullType and tostring(it:getFullType()) or nil end)
        if ft and Fishing.lure.All[ft] ~= nil then
            rodMd.fishing_Lure = ft
            pcall(function()
                if not (type(Fishing.lure.ArtificalLure) == "table" and Fishing.lure.ArtificalLure[ft] ~= nil) then
                    if type(inv.Remove) == "function" then inv:Remove(it) end
                end
            end)
            return ft
        end
    end
    return nil
end

local function resolveNpcFishingAttempt(char, survivorId, waterSquare, rod)
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(survivorId) or {}
    local fishLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Pesca"]) or 0)))
    local wx = (waterSquare and waterSquare.getX and waterSquare:getX()) or math.floor(char:getX())
    local wy = (waterSquare and waterSquare.getY and waterSquare:getY()) or math.floor(char:getY())

    local tempCoeff, weatherCoeff, timeCoeff = 1.0, 1.0, 1.0
    local hookCoeff, rodCoeff = 0.90, 1.0
    local fishNum, fishNumCoeff = 15.0, 1.0
    local trashFactor = 0.30
    local lure = nil
    local rodMd = (rod and type(rod.getModData) == "function") and rod:getModData() or nil

    pcall(function()
        lure = tryAttachInventoryBaitForNpc(char, rod)
        if type(Fishing) == "table" and type(Fishing.Utils) == "table" then
            if type(Fishing.Utils.getTemperatureParams) == "function" then
                local td = Fishing.Utils.getTemperatureParams(char)
                if td and tonumber(td.coeff) then tempCoeff = tonumber(td.coeff) end
            end
            if type(Fishing.Utils.getWeatherParams) == "function" then
                local wd = Fishing.Utils.getWeatherParams()
                if wd and tonumber(wd.coeff) then weatherCoeff = tonumber(wd.coeff) end
            end
            if type(Fishing.Utils.getTimeParams) == "function" then
                local tm = Fishing.Utils.getTimeParams()
                if tm and tonumber(tm.coeff) then timeCoeff = tonumber(tm.coeff) end
            end
            if rodMd and rodMd.fishing_HookType and type(Fishing.Utils.getHookParams) == "function" then
                local hd = Fishing.Utils.getHookParams(rodMd.fishing_HookType)
                if hd and tonumber(hd.coeff) and tonumber(hd.coeff) > 0 then hookCoeff = tonumber(hd.coeff) end
            end
            if type(Fishing.Utils.getFishNumParams) == "function" then
                local fn = Fishing.Utils.getFishNumParams(wx, wy)
                if fn then
                    if tonumber(fn.value) then fishNum = tonumber(fn.value) end
                    if tonumber(fn.coeff) then fishNumCoeff = tonumber(fn.coeff) end
                end
            end
        end
        if FishSchoolManager and type(FishSchoolManager.getInstance) == "function" then
            local mgr = FishSchoolManager.getInstance()
            if mgr then
                if type(mgr.getFishAbundance) == "function" then
                    fishNum = tonumber(mgr:getFishAbundance(wx, wy)) or fishNum
                end
                if type(mgr.getTrashAbundance) == "function" then
                    trashFactor = tonumber(mgr:getTrashAbundance(wx, wy)) or trashFactor
                end
            end
        end
        if type(Fishing) == "table" and type(Fishing.rods) == "table" and rod and type(rod.getFullType) == "function" then
            local rc = tonumber(Fishing.rods[rod:getFullType()])
            if rc and rc > 0 then rodCoeff = rc end
        end
    end)

    -- Fase 1: Mordida (espelha Bobber:attractFish do jogo base)
    local lureBiteMult = lure and 1.0 or 0.65
    local skillBiteBonus = math.min(0.20, fishLvl * 0.02)
    local attractChance = math.max(0.12, math.min(0.92, (0.80 * tempCoeff * weatherCoeff * timeCoeff * hookCoeff * fishNumCoeff * lureBiteMult) + skillBiteBonus))
    if randomUnitFloat() > attractChance then
        return { outcome = "no_bite", message = "Nada mordeu a isca.", xp = 0, item = nil }
    end

    -- Fase 2: Fisgada / tensao na linha (pode escapar em niveis baixos ou vara improvisada)
    local landChance = math.max(0.38, math.min(0.95, (0.50 + fishLvl * 0.045) * rodCoeff))
    if randomUnitFloat() > landChance then
        local isArtificial = (lure ~= nil and type(Fishing) == "table" and type(Fishing.lure) == "table"
            and type(Fishing.lure.ArtificalLure) == "table" and Fishing.lure.ArtificalLure[lure] ~= nil)
        if rodMd and lure and not isArtificial then
            rodMd.fishing_Lure = nil
        end
        if survivorId and rod and type(LivingWorldNPC.applyWeaponWear) == "function" then
            pcall(LivingWorldNPC.applyWeaponWear, char, survivorId, rod, fishLvl)
        end
        return { outcome = "escaped", message = "O peixe escapou!", xp = 0, item = nil }
    end

    -- Fase 3: Peixe vs Lixo (espelha Fish:getFishByLure do PZ B42)
    local effTrashFactor = trashFactor
    if fishLvl >= 9 then
        effTrashFactor = effTrashFactor * 0.2
    elseif fishLvl >= 7 then
        effTrashFactor = effTrashFactor * 0.6
    elseif fishLvl >= 5 then
        effTrashFactor = effTrashFactor * 0.8
    end

    local lureFishMult = lure and 1.0 or 0.72
    local caughtFish = false
    if fishNum <= 0.0 then
        caughtFish = (randomUnitFloat() * 4.0) < ((0.1 + fishLvl / 20.0) * lureFishMult)
    else
        local low = (fishLvl / 30.0) * lureFishMult
        local high = (0.5 + fishLvl / 20.0) * lureFishMult
        local roll = low + randomUnitFloat() * math.max(0.05, high - low)
        caughtFish = (roll > effTrashFactor)
    end

    if not caughtFish then
        local trashItem = createTrashItemForNpc()
        if not trashItem then
            return { outcome = "no_bite", message = "Nada mordeu a isca.", xp = 0, item = nil }
        end
        if survivorId and rod and type(LivingWorldNPC.applyWeaponWear) == "function" then
            pcall(LivingWorldNPC.applyWeaponWear, char, survivorId, rod, fishLvl)
        end
        return { outcome = "trash", isTrash = true, item = trashItem, xp = 0.5 }
    end

    local fishItem = nil
    pcall(function()
        if type(Fishing) == "table" and type(Fishing.fishes) == "table" and #Fishing.fishes > 0 then
            local isRiver = (type(Fishing.isRiver) == "function") and Fishing.isRiver(wx, wy) or true
            local sizeLimit = (type(Fishing.Utils) == "table" and type(Fishing.Utils.skillSizeLimit) == "table")
                and (tonumber(Fishing.Utils.skillSizeLimit[fishLvl]) or 1.4) or 1.4
            local candidates = {}
            local weightSum = 0
            for _, cfg in ipairs(Fishing.fishes) do
                local okLoc = (isRiver and cfg.isRiver) or ((not isRiver) and cfg.isLake)
                local okWeight = (tonumber(cfg.maxWeight) or 99) <= sizeLimit
                if okLoc and okWeight then
                    local w = (lure and cfg.lure and tonumber(cfg.lure[lure])) or (not lure and (not cfg.isPredator) and 1.0) or 0
                    if w > 0 then
                        table.insert(candidates, { cfg = cfg, w = w })
                        weightSum = weightSum + w
                    end
                end
            end
            if #candidates == 0 then
                for _, cfg in ipairs(Fishing.fishes) do
                    local okLoc = (isRiver and cfg.isRiver) or ((not isRiver) and cfg.isLake) or true
                    if okLoc and (tonumber(cfg.maxWeight) or 99) <= math.max(1.5, sizeLimit) then
                        table.insert(candidates, { cfg = cfg, w = 1.0 })
                        weightSum = weightSum + 1.0
                    end
                end
            end
            local chosen = nil
            if #candidates > 0 and weightSum > 0 then
                local pickVal = randomUnitFloat() * weightSum
                local acc = 0
                for _, c in ipairs(candidates) do
                    acc = acc + c.w
                    if acc >= pickVal then
                        chosen = c.cfg
                        break
                    end
                end
                chosen = chosen or candidates[1].cfg
            else
                local pickIdx = randomInt(1, #Fishing.fishes)
                chosen = Fishing.fishes[pickIdx]
            end

            if chosen and type(Fishing.Fish) == "table" and type(Fishing.Fish.new) == "function"
                and type(Fishing.Fish.createFish) == "function" then
                local fishChar = (type(char.getPerkLevel) == "function") and char or {
                    getPerkLevel = function() return fishLvl end
                }
                local fishObj = Fishing.Fish:new(fishChar, lure, false, wx, wy)
                fishObj.fishingLvl = fishLvl
                fishItem = fishObj:createFish(chosen)
            elseif chosen and chosen.itemType and type(instanceItem) == "function" then
                fishItem = instanceItem(chosen.itemType)
            end
        end
    end)

    if not fishItem and type(instanceItem) == "function" then
        local fallbacks = { "Base.Bluegill", "Base.YellowPerch", "Base.WhiteCrappie", "Base.SmallmouthBass" }
        local pickIdx = randomInt(1, #fallbacks)
        pcall(function() fishItem = instanceItem(fallbacks[pickIdx]) end)
    end
    if not fishItem then
        return { outcome = "no_bite", message = "Nada mordeu a isca.", xp = 0, item = nil }
    end

    pcall(function()
        if FishSchoolManager and type(FishSchoolManager.getInstance) == "function" then
            local mgr = FishSchoolManager.getInstance()
            if mgr and type(mgr.catchFish) == "function" then mgr:catchFish(wx, wy) end
        end
        if rodMd and lure then
            local isArtificial = (type(Fishing) == "table" and type(Fishing.lure) == "table"
                and type(Fishing.lure.ArtificalLure) == "table" and Fishing.lure.ArtificalLure[lure] ~= nil)
            if isArtificial then
                local c = randomInt(0, 30 * (fishLvl + 1) - 1)
                if c == 0 then rodMd.fishing_Lure = nil end
            else
                local c = randomInt(0, 19)
                if c > fishLvl then rodMd.fishing_Lure = nil end
            end
        end
    end)

    if survivorId and rod and type(LivingWorldNPC.applyWeaponWear) == "function" then
        pcall(LivingWorldNPC.applyWeaponWear, char, survivorId, rod, fishLvl)
    end

    local lengthCm = 25
    pcall(function()
        local fMd = fishItem.getModData and fishItem:getModData() or nil
        if fMd and tonumber(fMd.fishing_FishSize) then
            lengthCm = tonumber(fMd.fishing_FishSize)
        end
    end)
    -- Peixes dao muito mais XP do que itens ruins (0.5 XP para lixo vs 2.0..6.0 XP para peixe)
    local fishXp = math.max(2.0, math.min(6.0, math.floor((2.0 + (lengthCm / 25.0)) * 10 + 0.5) / 10))
    return { outcome = "fish", isTrash = false, item = fishItem, xp = fishXp }
end

local function startFishingCycle(char, state, params, now)
    local remainingMs = math.max(4000, (tonumber(state.npcActivityEndsAtMs) or (now + 20000)) - now)
    local cycleMs = math.min(remainingMs, math.max(5500, math.min(12000, (tonumber(params and params.durationSec) or 20) * 1000)))
    local castMs = math.min(1400, math.floor(cycleMs * 0.20))
    local pullMs = math.min(2200, math.floor(cycleMs * 0.30))
    local idleMs = math.max(1200, cycleMs - castMs - pullMs)
    state.fishingData = {
        stage = "cast",
        splashDone = false,
        splashAtMs = now + math.floor(castMs * 0.72),
        idleAtMs = now + castMs,
        pullAtMs = now + castMs + idleMs,
        catchAtMs = now + castMs + idleMs + pullMs,
        soundRef = playActivitySound(char, "CastFishingLine")
    }
    state.npcActivityBumpType = "ALifeFishingCast"
end

local FORAGE_FOCUS_LABELS = {
    { id = "None", label = "Sem foco (Geral)", level = 0 },
    { id = "Firewood", label = "Lenha", level = 0 },
    { id = "Stones", label = "Pedras", level = 0 },
    { id = "ForestGoods", label = "Itens da floresta", level = 0 },
    { id = "Berries", label = "Frutas silvestres", level = 3 },
    { id = "Mushrooms", label = "Cogumelos", level = 3 },
    { id = "Insects", label = "Insetos", level = 4 },
    { id = "FishBait", label = "Iscas de pesca", level = 4 },
    { id = "WildPlants", label = "Plantas silvestres", level = 4 },
    { id = "WildHerbs", label = "Ervas silvestres", level = 4 },
    { id = "Trash", label = "Lixo", level = 4 },
    { id = "Junk", label = "Sucata", level = 4 },
    { id = "JunkFood", label = "Comida industrializada", level = 4 },
    { id = "Clothing", label = "Roupas", level = 4 },
    { id = "JunkWeapons", label = "Armas improvisadas", level = 4 },
    { id = "Animals", label = "Animais", level = 5 },
    { id = "Crops", label = "Planta" .. C_c_cedil .. C_o_tilde .. "es", level = 5 },
    { id = "MedicinalPlants", label = "Plantas medicinais", level = 6 },
    { id = "Fruits", label = "Frutas", level = 7 },
    { id = "Vegetables", label = "Legumes", level = 7 },
    { id = "ForestRarities", label = "Raridades da floresta", level = 8 },
    { id = "CraftingMaterials", label = "Materiais de cria" .. C_c_cedil .. C_a_tilde .. "o", level = 8 },
    { id = "Bones", label = "Ossos", level = 8 },
    { id = "Artifacts", label = "Artefatos", level = 8 },
    { id = "Ammunition", label = "Muni" .. C_c_cedil .. C_a_tilde .. "o", level = 8 },
    { id = "Medical", label = "Suprimentos m" .. C_e_acute .. "dicos", level = 8 },
}

local FORAGE_FALLBACK_DROPS = {
    Firewood = { { item = "Base.Twigs", skill = 0 }, { item = "Base.TreeBranch2", skill = 0 }, { item = "Base.Log", skill = 4 } },
    Stones = { { item = "Base.Stone2", skill = 0 }, { item = "Base.SharpedStone", skill = 2 } },
    ForestGoods = { { item = "Base.Twigs", skill = 0 }, { item = "Base.Pinecone", skill = 0 }, { item = "Base.Acorn", skill = 1 } },
    Berries = { { item = "Base.BerryGeneric1", skill = 3 }, { item = "Base.BerryGeneric2", skill = 3 } },
    Mushrooms = { { item = "Base.MushroomGeneric1", skill = 3 }, { item = "Base.MushroomGeneric2", skill = 3 } },
    Insects = { { item = "Base.Cricket", skill = 4 }, { item = "Base.Grasshopper", skill = 4 }, { item = "Base.Cockroach", skill = 4 } },
    FishBait = { { item = "Base.Worm", skill = 4 }, { item = "Base.Cricket", skill = 4 } },
    WildPlants = { { item = "Base.Violets", skill = 4 }, { item = "Base.Rosehips", skill = 4 } },
    WildHerbs = { { item = "Base.CommonMallow", skill = 4 }, { item = "Base.LemonGrass", skill = 4 } },
    MedicinalPlants = { { item = "Base.Plantain", skill = 6 }, { item = "Base.Comfrey", skill = 6 }, { item = "Base.WildGarlic2", skill = 6 } },
    Trash = { { item = "Base.TinCanEmpty", skill = 4 }, { item = "Base.RippedSheetsDirty", skill = 4 } },
    Junk = { { item = "Base.ScrapMetal", skill = 4 }, { item = "Base.Nails", skill = 4 } },
    Medical = { { item = "Base.Bandage", skill = 8 }, { item = "Base.Pills", skill = 8 } },
}

local function getForageCategoryDef(catId)
    if type(forageSystem) ~= "table" or not catId then return nil end
    if type(forageSystem.catDefs) == "table" and forageSystem.catDefs[catId] then
        return forageSystem.catDefs[catId]
    end
    if type(forageSystem.categoryDefinitions) == "table" and forageSystem.categoryDefinitions[catId] then
        return forageSystem.categoryDefinitions[catId]
    end
    return nil
end

local function pickEligibleForageCategory(lootTbl, zoneName, coletaLvl)
    if type(lootTbl) ~= "table" or type(lootTbl.categories) ~= "table" then return nil end
    local candidates = {}
    local totalW = 0
    for catName, catEntry in pairs(lootTbl.categories) do
        local hasItems = false
        if type(catEntry) == "table" and type(catEntry.items) == "table" then
            for _ in pairs(catEntry.items) do
                hasItems = true
                break
            end
        end
        if hasItems then
            local catDef = getForageCategoryDef(catName) or catEntry.definition
            local unlockLvl = (catDef and tonumber(catDef.identifyCategoryLevel)) or 0
            local zoneWeight = (catDef and type(catDef.zones) == "table")
                and (tonumber(catDef.zones[zoneName]) or 0) or 1
            if unlockLvl <= coletaLvl and zoneWeight > 0 then
                totalW = totalW + zoneWeight
                table.insert(candidates, { id = catName, weight = zoneWeight })
            end
        end
    end
    if #candidates == 0 or totalW <= 0 then return nil end
    local roll = randomUnitFloat() * totalW
    local acc = 0
    for _, c in ipairs(candidates) do
        acc = acc + c.weight
        if roll <= acc then return c.id end
    end
    return candidates[#candidates].id
end

function LivingWorldNPC.getForagingFocusCategories(survivorId)
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(survivorId) or {}
    local coletaLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Coleta"]) or 0)))
    local out = {}
    for _, entry in ipairs(FORAGE_FOCUS_LABELS) do
        local display = entry.label
        local unlockLvl = entry.level or 0
        pcall(function()
            if entry.id == "None" and type(getTextOrNull) == "function" then
                local loc = getTextOrNull("UI_search_mode_no_focus")
                if loc and loc ~= "" then display = loc end
            elseif entry.id ~= "None" then
                local catDef = getForageCategoryDef(entry.id)
                if catDef then
                    unlockLvl = tonumber(catDef.identifyCategoryLevel) or unlockLvl
                end
                if type(getTextOrNull) == "function" then
                    local loc = getTextOrNull("IGUI_SearchMode_Categories_" .. entry.id)
                    if loc and loc ~= "" then display = loc end
                end
            end
        end)
        if coletaLvl < unlockLvl and unlockLvl > 0 then
            display = display .. " (Nv. " .. tostring(unlockLvl) .. ")"
        end
        table.insert(out, { id = entry.id, label = display, level = unlockLvl })
    end
    return out
end

function LivingWorldNPC.isZombieNearbyForScavenge(char, maxDist)
    if not char then return false end
    local r = tonumber(maxDist) or 9.0
    local cell = type(getCell) == "function" and getCell() or nil
    local zList = cell and type(cell.getZombieList) == "function" and cell:getZombieList() or nil
    if not zList or type(zList.size) ~= "function" then return false end
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local closeSq = 4.2 * 4.2
    local visSq = r * r
    local count = zList:size()
    for i = 0, count - 1 do
        local z = zList:get(i)
        local alive = z and z ~= char and not (z.isDead and z:isDead()) and not (z.isFakeDead and z:isFakeDead())
        if alive and not (type(LivingWorldNPC.isLivingSurvivorShell) == "function" and LivingWorldNPC.isLivingSurvivorShell(z)) then
            local dz = math.abs((tonumber(z:getZ()) or 0) - cz)
            if dz < 0.8 then
                local zx, zy = tonumber(z:getX()) or 0, tonumber(z:getY()) or 0
                local dSq = (zx - cx)^2 + (zy - cy)^2
                if dSq <= closeSq then
                    return true
                elseif dSq <= visSq then
                    local hasLos = true
                    if type(LivingWorldNPC.hasLineOfSight) == "function" then
                        local ok, vis = pcall(LivingWorldNPC.hasLineOfSight, char, z)
                        hasLos = (ok and vis == true)
                    end
                    if hasLos then return true end
                end
            end
        end
    end
    return false
end

local function pickScavengeWaypoint(char, anchorX, anchorY, anchorZ, searchRadius)
    local cx, cy = tonumber(char:getX()) or anchorX, tonumber(char:getY()) or anchorY
    local fz = math.floor((tonumber(anchorZ) or 0) + 0.5)
    local radius = math.max(5, tonumber(searchRadius) or 50)
    local stepMax = math.min(radius, 18)
    local stepMin = math.min(stepMax, 5)
    local cell = type(getCell) == "function" and getCell() or nil

    for _ = 1, 12 do
        local ang = randomUnitFloat() * math.pi * 2
        local step = stepMin + randomUnitFloat() * math.max(1, stepMax - stepMin)
        local candX = cx + math.cos(ang) * step
        local candY = cy + math.sin(ang) * step
        local dFromAnchor = math.sqrt((candX - anchorX)^2 + (candY - anchorY)^2)
        if dFromAnchor > radius then
            local aAng = randomUnitFloat() * math.pi * 2
            local aDist = randomUnitFloat() * math.max(2, radius * 0.85)
            candX = anchorX + math.cos(aAng) * aDist
            candY = anchorY + math.sin(aAng) * aDist
        end
        local sq = cell and cell:getGridSquare(math.floor(candX), math.floor(candY), fz) or nil
        if not cell then
            return candX, candY, fz
        elseif sq and (type(LivingWorldNPC.isStandableSquare) ~= "function" or LivingWorldNPC.isStandableSquare(sq)) then
            local outside = true
            pcall(function()
                if sq.isOutside then outside = (sq:isOutside() == true) end
            end)
            if outside then
                return math.floor(candX) + 0.5, math.floor(candY) + 0.5, fz
            end
        end
    end
    return nil
end

local function makeForageCharAdapter(char, coletaLvl)
    local fallbackProf = { getName = function() return "unemployed" end }
    local fallbackDesc = { getCharacterProfession = function() return fallbackProf end }
    local safeDesc = nil
    pcall(function()
        local rawDesc = char and char.getDescriptor and char:getDescriptor() or nil
        if rawDesc and type(rawDesc.getCharacterProfession) == "function" then
            local prof = rawDesc:getCharacterProfession()
            if prof and type(prof.getName) == "function" then
                safeDesc = rawDesc
            end
        end
    end)
    safeDesc = safeDesc or fallbackDesc

    return {
        getPerkLevel = function(_, perk)
            if perk == nil then return coletaLvl end
            return coletaLvl
        end,
        getDescriptor = function()
            return safeDesc
        end,
        getPlayerNum = function() return 0 end,
        getSquare = function() return currentSquare(char) end,
        getCurrentSquare = function() return currentSquare(char) end,
        getTorchStrength = function()
            local ok, v = pcall(function()
                return char and char.getTorchStrength and char:getTorchStrength() or 0
            end)
            return (ok and tonumber(v)) or 0
        end,
        getPrimaryHandItem = function()
            return char and char.getPrimaryHandItem and char:getPrimaryHandItem() or nil
        end,
        getSecondaryHandItem = function()
            return char and char.getSecondaryHandItem and char:getSecondaryHandItem() or nil
        end,
        getInventory = function()
            return char and char.getInventory and char:getInventory() or nil
        end,
        getWornItems = function()
            return char and char.getWornItems and char:getWornItems() or nil
        end,
        getStats = function()
            return char and char.getStats and char:getStats() or nil
        end,
        isRecipeActuallyKnown = function() return false end,
        hasTrait = function() return false end,
        isSneaking = function() return true end,
        isAiming = function() return false end,
        isPlayerMoving = function() return true end,
        isRunning = function() return false end,
        isSprinting = function() return false end,
        getX = function() return char:getX() end,
        getY = function() return char:getY() end,
        getZ = function() return char:getZ() end,
    }
end

local function rollNpcForageAttempt(char, survivorId, focusCategory, distanceTravelled)
    local skills = (survivorId and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(survivorId) or {}
    local coletaLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Coleta"]) or 0)))
    local focus = tostring(focusCategory or "None")
    if focus == "" then focus = "None" end

    local catDefFocused = (focus ~= "None") and getForageCategoryDef(focus) or nil
    if catDefFocused and (tonumber(catDefFocused.identifyCategoryLevel) or 0) > coletaLvl then
        if survivorId and type(LivingWorldNPC.sayNpcOverhead) == "function" then
            pcall(LivingWorldNPC.sayNpcOverhead, survivorId, "Coleta nv. " .. tostring(catDefFocused.identifyCategoryLevel) .. " necessaria para " .. tostring(focus) .. ".")
        end
        focus = "None"
        catDefFocused = nil
    end

    -- Chance base alinhada ao sistema do jogador (bonus por nivel + agachado 1.1x)
    local levelBonus = coletaLvl * 0.045
    local sneakBonus = 1.10
    local envMult = 1.0
    local sq = currentSquare(char)
    local forageChar = makeForageCharAdapter(char, coletaLvl)
    pcall(function()
        if type(forageSystem) == "table" then
            if type(forageSystem.getWeatherPenalty) == "function" and sq then
                local wp = tonumber(forageSystem.getWeatherPenalty(forageChar, sq)) or 1.0
                envMult = envMult * math.max(0.55, math.min(1.15, wp))
            end
            if type(forageSystem.getLightLevelPenalty) == "function" and sq then
                local lp = tonumber(forageSystem.getLightLevelPenalty(forageChar, sq, true)) or 1.0
                envMult = envMult * math.max(0.50, math.min(1.10, lp))
            end
        end
    end)

    local findChance = math.max(0.18, math.min(0.88, (0.36 + levelBonus) * sneakBonus * envMult))
    if randomUnitFloat() > findChance then
        return nil, math.max(0.2, math.floor((0.25 + (tonumber(distanceTravelled) or 3) * 0.03) * 10 + 0.5) / 10)
    end

    local cx, cy = math.floor(tonumber(char:getX()) or 0), math.floor(tonumber(char:getY()) or 0)
    local spawnedItems = {}
    local itemSkillReq = 0

    pcall(function()
        if type(forageSystem) ~= "table" or type(forageSystem.pickRandomItemType) ~= "function" then
            return
        end
        local zoneName = "Forest"
        if type(forageSystem.getDefinedZoneAt) == "function" then
            local okZ, zDef = pcall(forageSystem.getDefinedZoneAt, cx, cy)
            if okZ and type(zDef) == "table" and zDef.name then
                zoneName = zDef.name
            end
        elseif type(forageSystem.getForageZoneAt) == "function" then
            local okZ, zoneData = pcall(forageSystem.getForageZoneAt, cx, cy)
            if okZ and type(zoneData) == "table" and zoneData.name then
                zoneName = zoneData.name
            end
        end

        local lootTbl = type(forageSystem.lootTable) == "table" and forageSystem.lootTable[zoneName] or nil
        if not lootTbl and type(forageSystem.lootTable) == "table" then
            for k, v in pairs(forageSystem.lootTable) do
                zoneName, lootTbl = k, v
                break
            end
        end

        local rolledItemType, rolledCat = nil, nil
        for attempt = 1, 14 do
            local reqCat = nil
            if focus ~= "None" then
                local minC = (catDefFocused and tonumber(catDefFocused.focusChanceMin)) or 20.0
                local maxC = (catDefFocused and tonumber(catDefFocused.focusChanceMax)) or 45.0
                local focusPct = math.max(35.0, math.min(75.0, maxC + coletaLvl * 2.5))
                if attempt <= 8 and (randomUnitFloat() * 100.0) <= focusPct then
                    reqCat = focus
                elseif attempt == 1 and minC > 0 then
                    reqCat = focus
                end
            end
            -- Evita chamar forageSystem.pickRandomItemType(zoneName, nil) quando ha lootTable,
            -- pois na B42 processedEntries[zoneName].totalRolls e numerico e pode falhar em pairs().
            if reqCat == nil and lootTbl then
                reqCat = pickEligibleForageCategory(lootTbl, zoneName, coletaLvl)
                if reqCat == nil then break end
            end
            local okPick, candType, candCat = pcall(forageSystem.pickRandomItemType, zoneName, reqCat)
            if okPick and candType then
                local itemDef = forageSystem.itemDefs and forageSystem.itemDefs[candType] or nil
                local catDef = getForageCategoryDef(candCat)
                if itemDef then
                    local reqSkill = tonumber(itemDef.skill) or 0
                    local catReqSkill = (catDef and tonumber(catDef.identifyCategoryLevel)) or 0
                    if reqSkill <= coletaLvl and catReqSkill <= coletaLvl then
                        local okSq = true
                        if sq and catDef and (catDef.validFunc or type(catDef.validFloors) == "table")
                            and type(forageSystem.isValidSquare) == "function" then
                            local okV, resV = pcall(forageSystem.isValidSquare, sq, itemDef, catDef)
                            if okV then okSq = (resV == true) end
                        end
                        if okSq then
                            rolledItemType, rolledCat = candType, candCat
                            itemSkillReq = reqSkill
                            break
                        end
                    end
                end
            end
        end

        -- Fallback na tabela da categoria focada se sorteios aleatorios bateram apenas itens de nivel maior
        if (not rolledItemType) and focus ~= "None" and lootTbl and lootTbl.categories and lootTbl.categories[focus]
            and type(lootTbl.categories[focus].items) == "table" then
            local validCandidates = {}
            for itemTypeKey, entry in pairs(lootTbl.categories[focus].items) do
                local def = (entry and entry.definition) or (forageSystem.itemDefs and forageSystem.itemDefs[itemTypeKey])
                local reqSkill = (def and tonumber(def.skill)) or 0
                if reqSkill <= coletaLvl then
                    table.insert(validCandidates, { itemType = itemTypeKey, def = def, skill = reqSkill })
                end
            end
            if #validCandidates > 0 then
                local pick = validCandidates[randomInt(1, #validCandidates)]
                rolledItemType = pick.itemType
                rolledCat = focus
                itemSkillReq = pick.skill
            end
        end

        if rolledItemType and type(instanceItem) == "function" then
            local item = instanceItem(rolledItemType)
            if item then
                local itemDef = forageSystem.itemDefs and forageSystem.itemDefs[rolledItemType] or nil
                if itemDef and type(itemDef.spawnFuncs) == "table" and ArrayList and type(ArrayList.new) == "function" then
                    local list = ArrayList.new()
                    list:add(item)
                    local inv = char.getInventory and char:getInventory() or nil
                    for _, fn in ipairs(itemDef.spawnFuncs) do
                        if type(fn) == "function" then
                            pcall(fn, forageChar, inv, itemDef, list)
                        end
                    end
                    for li = 0, list:size() - 1 do
                        local spawned = list:get(li)
                        if spawned then table.insert(spawnedItems, spawned) end
                    end
                else
                    table.insert(spawnedItems, item)
                end
            end
        end
    end)

    -- Fallback seguro para ambientes reduzidos (ex. testes) ou zonas sem tabela
    if #spawnedItems == 0 and type(instanceItem) == "function" then
        local pool = (focus ~= "None" and FORAGE_FALLBACK_DROPS[focus]) or nil
        if not pool then
            pool = {}
            for catKey, list in pairs(FORAGE_FALLBACK_DROPS) do
                local lvlReq = 0
                for _, fDef in ipairs(FORAGE_FOCUS_LABELS) do
                    if fDef.id == catKey then lvlReq = fDef.level or 0 break end
                end
                if lvlReq <= coletaLvl then
                    for _, it in ipairs(list) do table.insert(pool, it) end
                end
            end
        end
        local eligible = {}
        for _, it in ipairs(pool or {}) do
            if (it.skill or 0) <= coletaLvl then table.insert(eligible, it) end
        end
        if #eligible == 0 then
            eligible = { { item = "Base.Twigs", skill = 0 }, { item = "Base.Stone2", skill = 0 } }
        end
        local chosen = eligible[randomInt(1, #eligible)]
        local created = nil
        pcall(function() created = instanceItem(chosen.item) end)
        if created then
            itemSkillReq = chosen.skill or 0
            table.insert(spawnedItems, created)
        end
    end

    if #spawnedItems == 0 then
        return nil, 0.25
    end

    local diminishing = math.max(0.4, 1.0 - math.max(0, coletaLvl - itemSkillReq) * 0.08)
    local distBonus = math.min(1.5, (tonumber(distanceTravelled) or 3.0) * 0.08)
    local xpGain = math.max(0.8, math.floor(((1.2 + itemSkillReq * 0.25 + distBonus) * diminishing) * 10 + 0.5) / 10)
    return spawnedItems, xpGain
end

local function isStandingTree(object)
    if not object then return false end
    local okTree = false
    pcall(function()
        local isTree = (type(instanceof) == "function" and instanceof(object, "IsoTree") == true)
        if not isTree then return end
        local idxOk = (type(object.getObjectIndex) ~= "function") or (object:getObjectIndex() >= 0)
        local hpOk = (type(object.getHealth) ~= "function") or (object:getHealth() > 0)
        okTree = idxOk and hpOk
    end)
    return okTree
end

local function getCharSurvivorId(char)
    local md = char and type(char.getModData) == "function" and char:getModData() or nil
    return md and md.livingSurvivorId or nil
end

local function refreshNpcDetailsUi(survivorId)
    if survivorId and LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        pcall(LivingNpcDetailsUI.refreshIfOpen, survivorId)
    end
end

local function getMainPlayer()
    return (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer() or nil)
end

local function isPlayerBodyPartNeedingBandage(part)
    if not part then return false, false end
    local bandaged = false
    local dirty = false
    local needs = false
    pcall(function()
        bandaged = (type(part.bandaged) == "function" and part:bandaged() == true)
        dirty = (type(part.isBandageDirty) == "function" and part:isBandageDirty() == true)
        if bandaged and not dirty then return end
        if bandaged and dirty then
            needs = true
            return
        end
        if (type(part.scratched) == "function" and part:scratched() == true)
            or (type(part.isCut) == "function" and part:isCut() == true)
            or (type(part.bitten) == "function" and part:bitten() == true)
            or (type(part.isDeepWounded) == "function" and part:isDeepWounded() == true)
            or (type(part.bleeding) == "function" and part:bleeding() == true)
            or (type(part.getBleedingTime) == "function" and (tonumber(part:getBleedingTime()) or 0) > 0)
            or (type(part.needBurnWash) == "function" and part:needBurnWash() == true)
            or (type(part.getBurnTime) == "function" and (tonumber(part:getBurnTime()) or 0) > 0)
            or (type(part.haveGlass) == "function" and part:haveGlass() == true)
            or (type(part.haveBullet) == "function" and part:haveBullet() == true)
            or (type(part.getFractureTime) == "function" and (tonumber(part:getFractureTime()) or 0) > 0)
            or (type(part.HasInjury) == "function" and part:HasInjury() == true) then
            needs = true
        end
    end)
    return needs, dirty
end

local function findPlayerPartNeedingBandage(player)
    if not player or type(player.getBodyDamage) ~= "function" then return nil end
    local bd = player:getBodyDamage()
    if not bd or type(bd.getBodyParts) ~= "function" then return nil end
    local parts = bd:getBodyParts()
    if not parts or type(parts.size) ~= "function" or type(parts.get) ~= "function" then return nil end
    local bestPart, bestScore, bestDirty = nil, -1, false
    local count = parts:size()
    for i = 0, count - 1 do
        local part = parts:get(i)
        local needs, isDirty = isPlayerBodyPartNeedingBandage(part)
        if needs then
            local score = 10
            pcall(function()
                if type(part.bleeding) == "function" and part:bleeding() == true then score = score + 50 end
                if type(part.isDeepWounded) == "function" and part:isDeepWounded() == true then score = score + 40 end
                if type(part.bitten) == "function" and part:bitten() == true then score = score + 35 end
                if type(part.isCut) == "function" and part:isCut() == true then score = score + 30 end
                if type(part.scratched) == "function" and part:scratched() == true then score = score + 20 end
                if isDirty then score = score + 5 end
            end)
            if score > bestScore then
                bestPart, bestScore, bestDirty = part, score, isDirty
            end
        end
    end
    if not bestPart then return nil end
    local label = nil
    pcall(function()
        if BodyPartType and type(BodyPartType.getDisplayName) == "function" and type(bestPart.getType) == "function" then
            label = BodyPartType.getDisplayName(bestPart:getType())
        elseif type(bestPart.getType) == "function" then
            label = tostring(bestPart:getType())
        end
    end)
    return bestPart, bd, label, bestDirty
end

local function findTreatablePlayerTarget(char, params)
    local player = getMainPlayer()
    if not player then return nil, "player indispon" .. C_i_acute .. "vel" end
    local dead = false
    pcall(function()
        dead = (type(player.isDead) == "function" and player:isDead() == true)
    end)
    if dead then return nil, "player indispon" .. C_i_acute .. "vel" end
    local part, bd, label, isDirty = findPlayerPartNeedingBandage(player)
    if not part or not bd then
        return nil, "player sem ferimentos para tratar"
    end
    local radius = math.max(1, math.min(40, tonumber(params and params.searchRadius) or 20))
    local px, py, pz = nil, nil, nil
    pcall(function()
        px, py, pz = tonumber(player:getX()), tonumber(player:getY()), tonumber(player:getZ())
    end)
    if not px or not py or not pz then return nil, "posi" .. C_c_cedil .. C_a_tilde .. "o do player indispon" .. C_i_acute .. "vel" end
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local dist = math.sqrt((px - cx)^2 + (py - cy)^2)
    if dist > radius or math.abs(pz - cz) > 1.5 then
        return nil, "player muito distante"
    end
    return {
        player = player,
        part = part,
        partLabel = label,
        isDirty = isDirty
    }
end

local function consumeNpcBandageUse(char, survivorId, state, item)
    if not char or not item then return false end
    local consumed = false
    pcall(function()
        if state and state.npcActivityPreviousPrimaryHandItem == item then
            state.npcActivityPreviousPrimaryHandItem = nil
        end
        if state and state.npcActivityPreviousSecondaryHandItem == item then
            state.npcActivityPreviousSecondaryHandItem = nil
        end
        if type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() == item and type(char.setPrimaryHandItem) == "function" then
            char:setPrimaryHandItem(nil)
        end
        local uses = (type(item.getCurrentUses) == "function") and tonumber(item:getCurrentUses()) or nil
        if uses and uses > 1 and type(item.Use) == "function" then
            item:Use()
            consumed = true
            return
        end
        local delta = (type(item.getUsedDelta) == "function") and tonumber(item:getUsedDelta()) or nil
        local useDelta = (type(item.getUseDelta) == "function") and tonumber(item:getUseDelta()) or nil
        if delta and useDelta and useDelta > 0 and (delta - useDelta) > 0.001 and type(item.Use) == "function" then
            item:Use()
            consumed = true
            return
        end
        local container = (type(item.getContainer) == "function" and item:getContainer())
            or (type(char.getInventory) == "function" and char:getInventory())
        if container and type(container.Remove) == "function" then
            container:Remove(item)
            consumed = true
        elseif type(item.Use) == "function" then
            item:Use()
            consumed = true
        end
    end)
    if consumed and survivorId and type(LivingWorldNPC.saveNpcInventory) == "function" then
        pcall(LivingWorldNPC.saveNpcInventory, char, survivorId)
    end
    return consumed
end

local function applyNpcSelfTreat(char, survivorId, state, item)
    local sid = survivorId or getCharSurvivorId(char)
    if not sid or not LivingSurvivorData or type(LivingSurvivorData.getOrCreateSurvivor) ~= "function" then
        return false
    end
    local survivor = LivingSurvivorData.getOrCreateSurvivor(sid)
    if not survivor or not hasWound(survivor) then return false end
    local bandageItem = item or hasItem(char, isCleanBandage) or hasItem(char, hasBandage)
    if not bandageItem then return false end
    local clean = isCleanBandage(bandageItem)
    consumeNpcBandageUse(char, sid, state, bandageItem)

    local skills = (type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(sid) or {}
    local firstAidLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Primeiros Socorros"]) or 0)))
    local healAmount = (clean and 30 or 20) + firstAidLvl * 2

    local health = survivor.health or {}
    survivor.health = health
    local wounds = type(health.wounds) == "table" and health.wounds or {}
    local removedWound = (#wounds > 0) and table.remove(wounds, 1) or nil
    health.wounds = wounds

    if removedWound and removedWound.part and type(health.bodyPartDamage) == "table" then
        local partKey = tostring(removedWound.part)
        local curDmg = tonumber(health.bodyPartDamage[partKey]) or 0
        health.bodyPartDamage[partKey] = math.max(0, curDmg - (clean and 45 or 30))
        if health.bodyPartDamage[partKey] <= 0 then
            health.bodyPartDamage[partKey] = nil
        end
    elseif type(health.bodyPartDamage) == "table" then
        local worstKey, worstVal = nil, 0
        for partKey, dmg in pairs(health.bodyPartDamage) do
            local val = tonumber(dmg) or 0
            if val > worstVal then
                worstKey, worstVal = partKey, val
            end
        end
        if worstKey then
            health.bodyPartDamage[worstKey] = math.max(0, worstVal - (clean and 45 or 30))
            if health.bodyPartDamage[worstKey] <= 0 then
                health.bodyPartDamage[worstKey] = nil
            end
        end
    end

    local nextHp = math.min(100, (tonumber(health.hp) or 100) + healAmount)
    if #wounds == 0 and nextHp >= 99.5 and type(LivingWorldNPC.healNpc) == "function" then
        pcall(LivingWorldNPC.healNpc, sid)
    else
        health.hp = nextHp
        if nextHp >= 99.5 and #wounds == 0 and type(LivingWorldNPC.clearNpcVisualDamage) == "function" then
            pcall(LivingWorldNPC.clearNpcVisualDamage, char)
        end
        if type(LivingSurvivorData.saveAll) == "function" then
            pcall(LivingSurvivorData.saveAll)
        end
    end

    if type(LivingWorldNPC.addNpcSkillXp) == "function" then
        pcall(LivingWorldNPC.addNpcSkillXp, sid, "Primeiros Socorros", 2)
    end
    refreshNpcDetailsUi(sid)
    if type(LivingWorldNPC.sayNpcOverhead) == "function" then
        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Apliquei um curativo em mim.")
    end
    return true
end

local function resolveSearchBumpType(object)
    local container = nil
    pcall(function() if object and object.getContainer then container = object:getContainer() end end)
    local position = ""
    pcall(function() if container and container.getContainerPosition then position = lower(container:getContainerPosition()) end end)
    if string.find(position, "low", 1, true) then return "ALifeSearchLow" end
    if string.find(position, "high", 1, true) then return "ALifeSearchHigh" end
    return "ALifeSearchMid"
end

local function isSheetItem(item)
    if not item then return false end
    if hasTag(item, "SHEET") then return true end
    local fullType, itemType = "", ""
    pcall(function()
        fullType = lower(item.getFullType and item:getFullType() or "")
        itemType = lower(item.getType and item:getType() or "")
    end)
    return fullType == "base.sheet" or itemType == "sheet"
end

local function hasAnyClothingProtection(item)
    if not item then return false end
    local protected = false
    pcall(function()
        if type(item.getBiteDefense) == "function" and (tonumber(item:getBiteDefense()) or 0) > 0 then
            protected = true
            return
        end
        if type(item.getScratchDefense) == "function" and (tonumber(item:getScratchDefense()) or 0) > 0 then
            protected = true
            return
        end
        if type(item.getBulletDefense) == "function" and (tonumber(item:getBulletDefense()) or 0) > 0 then
            protected = true
            return
        end
        if type(item.getCorpseSicknessDefense) == "function" and (tonumber(item:getCorpseSicknessDefense()) or 0) > 0 then
            protected = true
            return
        end
        if type(item.getPatchesNumber) == "function" and (tonumber(item:getPatchesNumber()) or 0) > 0 then
            protected = true
        end
    end)
    return protected
end

local function isZeroProtectionRippableCloth(char, item, checkOwnEquipped)
    if not item then return false end
    if hasBandage(item) or isCleanBandage(item) then return false end
    if checkOwnEquipped and char then
        local blocked = false
        pcall(function()
            if type(char.isEquipped) == "function" and char:isEquipped(item) == true then
                blocked = true
                return
            end
            if type(char.isEquippedClothing) == "function" and char:isEquippedClothing(item) == true then
                blocked = true
                return
            end
            if type(item.isFavorite) == "function" and item:isFavorite() == true then
                blocked = true
            end
        end)
        if blocked then return false end
    end
    if isSheetItem(item) then return true end

    local isClothing = false
    local fabricType = nil
    pcall(function()
        if type(instanceof) == "function" then
            isClothing = (instanceof(item, "Clothing") == true)
        end
        if type(item.getFabricType) == "function" then
            fabricType = item:getFabricType()
        end
    end)
    if not isClothing or type(fabricType) ~= "string" or fabricType == "" then
        return false
    end

    local fabricDefs = ClothingRecipesDefinitions and ClothingRecipesDefinitions.FabricType
    local ftDef = fabricDefs and fabricDefs[fabricType] or nil
    if ftDef then
        if ftDef.tools then
            local hasTool = false
            pcall(function()
                local inv = char and type(char.getInventory) == "function" and char:getInventory() or nil
                if inv and type(inv.getItemFromType) == "function" then
                    hasTool = inv:getItemFromType(ftDef.tools, true, true) ~= nil
                end
            end)
            if not hasTool then return false end
        end
    elseif fabricType ~= "Cotton" and not hasTag(item, "RIP_CLOTHING_COTTON") then
        return false
    end

    return not hasAnyClothingProtection(item)
end

local function containerContainsItem(container, targetItem)
    if not container or not targetItem then return false end
    local found = false
    pcall(function()
        local items = type(container.getItems) == "function" and container:getItems() or nil
        if not items or type(items.size) ~= "function" then return end
        for i = 0, items:size() - 1 do
            if items:get(i) == targetItem then
                found = true
                return
            end
        end
    end)
    return found
end

local function collectClothCandidatesFromContainer(char, container, baseCandidate, outCandidates, depth)
    if not container or (depth or 0) > 2 then return end
    local items = nil
    pcall(function() items = container:getItems() end)
    if not items then return end
    local okCount, count = pcall(function() return items:size() end)
    if not okCount or not count then return end
    for i = 0, count - 1 do
        local item = nil
        pcall(function() item = items:get(i) end)
        if item then
            if isZeroProtectionRippableCloth(char, item, false) then
                table.insert(outCandidates, {
                    kind = baseCandidate.kind,
                    square = baseCandidate.square,
                    object = baseCandidate.object,
                    deadBody = baseCandidate.deadBody,
                    worldObject = baseCandidate.worldObject,
                    vehicle = baseCandidate.vehicle,
                    container = container,
                    item = item,
                    distance = baseCandidate.distance
                })
            else
                local subContainer = nil
                pcall(function()
                    if type(item.IsInventoryContainer) == "function" and item:IsInventoryContainer() == true
                        and type(item.getItemContainer) == "function" then
                        subContainer = item:getItemContainer()
                    end
                end)
                if subContainer then
                    collectClothCandidatesFromContainer(char, subContainer, baseCandidate, outCandidates, (depth or 0) + 1)
                end
            end
        end
    end
end

local function isWalkableClothSquare(square)
    if not square or isWaterSquare(square) then return false end
    local standFn = LivingWorldNPC and LivingWorldNPC.isStandableSquare
    if standFn and not standFn(square) then return false end
    if ActorLib and type(ActorLib.isSquareWalkable) == "function" and not ActorLib.isSquareWalkable(square) then
        return false
    end
    return true
end

local function resolveClothCandidateApproachPlan(char, candidate)
    if not char or not candidate then return nil end
    if candidate.object and not candidate.vehicle then
        local plan = resolveObjectApproachPlan(char, candidate.object)
        if plan then return plan end
    end
    local sq = candidate.square
    if not sq then return nil end
    if not candidate.vehicle and isWalkableClothSquare(sq) then
        return {
            approachSq = sq,
            approachX = sq:getX() + 0.5,
            approachY = sq:getY() + 0.5,
            approachZ = sq:getZ(),
            tightArrival = false
        }
    end
    local adjSq = findBestAdjacentStandable(char, sq:getX(), sq:getY(), sq:getZ(), true)
    if adjSq then
        return {
            approachSq = adjSq,
            approachX = adjSq:getX() + 0.5,
            approachY = adjSq:getY() + 0.5,
            approachZ = adjSq:getZ(),
            tightArrival = false
        }
    end
    return nil
end

local function findNearestZeroProtectionClothTarget(char, radius)
    if not char then return nil end
    local invCloth = hasItem(char, function(item)
        return isZeroProtectionRippableCloth(char, item, true)
    end)
    if invCloth then
        return { kind = "rip_inventory", item = invCloth }
    end

    local searchR = tonumber(radius)
    if searchR == nil then searchR = 15 end
    if searchR < 0 then searchR = 0 end
    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local tileRadius = math.max(1, math.ceil(searchR))
    local candidates = {}
    local seenVehicles = {}

    for x = math.floor(cx) - tileRadius, math.floor(cx) + tileRadius do
        for y = math.floor(cy) - tileRadius, math.floor(cy) + tileRadius do
            local square = getSquare(x, y, cz)
            if square then
                local sx, sy = square:getX() + 0.5, square:getY() + 0.5
                local dist = math.sqrt((sx - cx)^2 + (sy - cy)^2)
                if dist <= searchR then
                    -- Floor items (and bags dropped on the floor)
                    local worldObjs = nil
                    pcall(function() worldObjs = square.getWorldObjects and square:getWorldObjects() or nil end)
                    if worldObjs then
                        local okW, wCount = pcall(function() return worldObjs:size() end)
                        if okW and wCount then
                            for wi = 0, wCount - 1 do
                                local worldObj = nil
                                local wItem = nil
                                pcall(function()
                                    worldObj = worldObjs:get(wi)
                                    wItem = worldObj and worldObj.getItem and worldObj:getItem() or nil
                                end)
                                if worldObj and wItem then
                                    if isZeroProtectionRippableCloth(char, wItem, false) then
                                        table.insert(candidates, {
                                            kind = "world_item",
                                            square = square,
                                            worldObject = worldObj,
                                            item = wItem,
                                            distance = dist
                                        })
                                    else
                                        local bagCont = nil
                                        pcall(function()
                                            if type(wItem.IsInventoryContainer) == "function" and wItem:IsInventoryContainer() == true
                                                and type(wItem.getItemContainer) == "function" then
                                                bagCont = wItem:getItemContainer()
                                            end
                                        end)
                                        if bagCont then
                                            collectClothCandidatesFromContainer(char, bagCont, {
                                                kind = "container_item",
                                                square = square,
                                                worldObject = worldObj,
                                                distance = dist
                                            }, candidates, 0)
                                        end
                                    end
                                end
                            end
                        end
                    end

                    -- Any world container on the square (wardrobes, shelves, crates, washers, etc.)
                    for _, obj in ipairs(squareObjects(square)) do
                        local objCont = nil
                        pcall(function()
                            if type(obj.getContainer) == "function" then
                                objCont = obj:getContainer()
                            end
                        end)
                        if objCont then
                            collectClothCandidatesFromContainer(char, objCont, {
                                kind = "container_item",
                                square = square,
                                object = obj,
                                distance = dist
                            }, candidates, 0)
                        end
                    end

                    -- Dead zombies / corpses on the square
                    local deadBodys = nil
                    pcall(function() deadBodys = square.getDeadBodys and square:getDeadBodys() or nil end)
                    if deadBodys then
                        local okD, dCount = pcall(function() return deadBodys:size() end)
                        if okD and dCount then
                            for di = 0, dCount - 1 do
                                local deadBody = nil
                                pcall(function() deadBody = deadBodys:get(di) end)
                                if deadBody then
                                    local corpseValid = false
                                    local corpseCont = nil
                                    pcall(function()
                                        local isSkel = (type(deadBody.isSkeleton) == "function" and deadBody:isSkeleton() == true)
                                        local idxOk = (type(deadBody.getStaticMovingObjectIndex) ~= "function")
                                            or (deadBody:getStaticMovingObjectIndex() >= 0)
                                        if not isSkel and idxOk and type(deadBody.getContainer) == "function" then
                                            corpseCont = deadBody:getContainer()
                                            corpseValid = (corpseCont ~= nil)
                                        end
                                    end)
                                    if corpseValid and corpseCont then
                                        collectClothCandidatesFromContainer(char, corpseCont, {
                                            kind = "corpse_item",
                                            square = square,
                                            deadBody = deadBody,
                                            distance = dist
                                        }, candidates, 0)
                                    end
                                end
                            end
                        end
                    end

                    -- Vehicle containers (seats, trunks, gloveboxes)
                    local vehicle = nil
                    pcall(function()
                        if type(square.getVehicleContainer) == "function" then
                            vehicle = square:getVehicleContainer()
                        end
                    end)
                    if vehicle and not seenVehicles[vehicle] then
                        seenVehicles[vehicle] = true
                        pcall(function()
                            if type(vehicle.getPartCount) == "function" and type(vehicle.getPartByIndex) == "function" then
                                local pCount = vehicle:getPartCount() or 0
                                for pi = 0, pCount - 1 do
                                    local part = vehicle:getPartByIndex(pi)
                                    local partCont = part and type(part.getItemContainer) == "function" and part:getItemContainer() or nil
                                    if partCont then
                                        collectClothCandidatesFromContainer(char, partCont, {
                                            kind = "container_item",
                                            square = square,
                                            vehicle = vehicle,
                                            distance = dist
                                        }, candidates, 0)
                                    end
                                end
                            end
                        end)
                    end
                end
            end
        end
    end

    if #candidates == 0 then return nil end
    table.sort(candidates, function(a, b) return a.distance < b.distance end)
    for _, candidate in ipairs(candidates) do
        local plan = resolveClothCandidateApproachPlan(char, candidate)
        if plan then
            candidate.approachPlan = plan
            return candidate
        end
    end
    return nil
end

local function isSelfTreatClothTarget(target)
    return type(target) == "table"
        and (target.kind == "rip_inventory" or target.kind == "world_item" or target.kind == "container_item" or target.kind == "corpse_item")
        and target.item ~= nil
end

local function isClothTargetStillAvailable(char, target)
    if not char or not isSelfTreatClothTarget(target) then return false end
    local item = target.item
    if target.kind == "rip_inventory" then
        if not isZeroProtectionRippableCloth(char, item, true) then return false end
        local cont = (type(item.getContainer) == "function" and item:getContainer())
            or (type(char.getInventory) == "function" and char:getInventory())
        return containerContainsItem(cont, item)
    end
    if not isZeroProtectionRippableCloth(char, item, false) then return false end
    if target.kind == "world_item" then
        local sq = target.square
        local worldObj = target.worldObject
        if not sq or not worldObj then return false end
        local ok = false
        pcall(function()
            if worldObj:getSquare() == sq and sq:getWorldObjects() and sq:getWorldObjects():contains(worldObj) then
                ok = true
            end
        end)
        return ok
    end
    if target.kind == "corpse_item" then
        local deadBody = target.deadBody
        if not deadBody then return false end
        local corpseOk = false
        pcall(function()
            corpseOk = (type(deadBody.getStaticMovingObjectIndex) ~= "function")
                or (deadBody:getStaticMovingObjectIndex() >= 0)
        end)
        if not corpseOk then return false end
    end
    return containerContainsItem(target.container, item)
end

local function ripZeroProtectionClothTarget(char, survivorId, target)
    if not isClothTargetStillAvailable(char, target) then return nil end
    local item = target.item
    local sid = survivorId or getCharSurvivorId(char)

    local materialClean = "Base.RippedSheets"
    local materialDirty = "Base.RippedSheetsDirty"
    local count = 1
    local grime = 0

    if isSheetItem(item) then
        count = 10
    else
        pcall(function()
            local fabricType = type(item.getFabricType) == "function" and item:getFabricType() or nil
            local fabricDefs = ClothingRecipesDefinitions and ClothingRecipesDefinitions.FabricType
            local ftDef = (fabricType and fabricDefs) and fabricDefs[fabricType] or nil
            if ftDef and type(ftDef.material) == "string" and ftDef.material ~= "" then
                materialClean = ftDef.material
            end
            if ftDef and type(ftDef.materialDirty) == "string" and ftDef.materialDirty ~= "" then
                materialDirty = ftDef.materialDirty
            end
            local covered = (type(item.getNbrOfCoveredParts) == "function" and tonumber(item:getNbrOfCoveredParts())) or 2
            local holes = (type(item.getHolesNumber) == "function" and tonumber(item:getHolesNumber())) or 0
            local patches = (type(item.getPatchesNumber) == "function" and tonumber(item:getPatchesNumber())) or 0
            local maxMat = math.max(1, covered - (holes + patches))
            local minMat = (maxMat == 1) and 1 or 2
            count = (minMat >= maxMat) and maxMat or (minMat + math.floor(randomUnitFloat() * (maxMat - minMat + 1)))
            if count < 1 then count = 1 end
            local dirt = (type(item.getDirtiness) == "function" and tonumber(item:getDirtiness())) or 0
            local blood = (type(item.getBloodLevel) == "function" and tonumber(item:getBloodLevel())) or 0
            grime = math.min(100, math.max(0, dirt + blood))
        end)
    end

    local removed = false
    pcall(function()
        if target.kind == "world_item" then
            local sq = target.square
            local worldObj = target.worldObject
            if sq and worldObj then
                if type(sq.transmitRemoveItemFromSquare) == "function" then
                    sq:transmitRemoveItemFromSquare(worldObj)
                end
                if type(worldObj.removeFromWorld) == "function" then worldObj:removeFromWorld() end
                if type(worldObj.removeFromSquare) == "function" then worldObj:removeFromSquare() end
                if type(worldObj.setSquare) == "function" then worldObj:setSquare(nil) end
                if type(item.setWorldItem) == "function" then item:setWorldItem(nil) end
                removed = true
            end
        else
            local srcCont = target.container
                or (type(item.getContainer) == "function" and item:getContainer())
                or (type(char.getInventory) == "function" and char:getInventory())
            if srcCont and type(srcCont.Remove) == "function" then
                srcCont:Remove(item)
                removed = true
            end
            if target.deadBody and type(target.deadBody.checkClothing) == "function" then
                target.deadBody:checkClothing(item)
            end
        end
    end)
    if not removed then return nil end

    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv then return nil end

    local bestClean, bestAny = nil, nil
    for _ = 1, count do
        local isDirty = (not isSheetItem(item)) and ((math.floor(randomUnitFloat() * 100) + 1) <= grime)
        local itemType = isDirty and materialDirty or materialClean
        local created = nil
        pcall(function()
            if type(instanceItem) == "function" then
                created = instanceItem(itemType)
                if created and type(inv.AddItem) == "function" then
                    inv:AddItem(created)
                end
            elseif type(inv.AddItem) == "function" then
                created = inv:AddItem(itemType)
            end
        end)
        if created then
            if not bestAny then bestAny = created end
            if not isDirty and not bestClean then bestClean = created end
        end
    end

    if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
        pcall(LivingWorldNPC.saveNpcInventory, char, sid)
    end
    if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" and (bestClean or bestAny) then
        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Rasguei tecido para curativo.")
    end
    return bestClean or bestAny
end

local function applyPlayerBandage(char, survivorId, target)
    local sid = survivorId or getCharSurvivorId(char)
    local player = (type(target) == "table" and target.player) or getMainPlayer()
    if not player or type(player.getBodyDamage) ~= "function" then return false end
    local bd = player:getBodyDamage()
    if not bd then return false end

    local part = (type(target) == "table") and target.part or nil
    local label = (type(target) == "table") and target.partLabel or nil
    local needs = false
    if part then
        needs = isPlayerBodyPartNeedingBandage(part)
    end
    if not needs then
        part, bd, label = findPlayerPartNeedingBandage(player)
    end
    if not part or not bd then return false end

    local skills = (sid and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(sid) or {}
    local firstAidLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Primeiros Socorros"]) or 0)))
    local bandageLife = 8.0 + firstAidLvl * 1.2

    local ok = pcall(function()
        if type(bd.SetBandaged) == "function" then
            bd:SetBandaged(part:getIndex(), true, bandageLife, false, "Base.Bandage")
        end
        if type(part.bandaged) ~= "function" or not part:bandaged() then
            if type(part.setBandaged) == "function" then
                part:setBandaged(true, bandageLife, false, "Base.Bandage")
            end
        end
        if type(part.SetBandageDirty) == "function" then
            pcall(part.SetBandageDirty, part, false)
        end
    end)
    if not ok then return false end

    if sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
        pcall(LivingWorldNPC.addNpcSkillXp, sid, "Primeiros Socorros", 3)
    end
    if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
        local msg = (label and label ~= "") and ("Fiz um curativo: " .. tostring(label) .. ".") or "Curativo aplicado no player!"
        pcall(LivingWorldNPC.sayNpcOverhead, sid, msg)
    end
    return true
end

local function getLootItemWeight(item)
    local w = 0
    pcall(function()
        if type(item.getActualWeight) == "function" then
            w = tonumber(item:getActualWeight()) or 0
        elseif type(item.getWeight) == "function" then
            w = tonumber(item:getWeight()) or 0
        end
    end)
    if w < 0 then w = 0 end
    return math.floor(w * 100 + 0.5) / 100
end

local function getLootItemFullType(item)
    local ft = ""
    pcall(function()
        if type(item.getFullType) == "function" then
            ft = tostring(item:getFullType() or "")
        elseif type(item.getType) == "function" then
            ft = tostring(item:getType() or "")
        end
    end)
    return ft
end

local function getLootItemName(item, fullType)
    local name = ""
    pcall(function()
        if type(item.getDisplayName) == "function" then
            name = tostring(item:getDisplayName() or "")
        end
        if name == "" and type(item.getName) == "function" then
            name = tostring(item:getName() or "")
        end
    end)
    if name == "" then
        name = (fullType ~= "" and fullType) or "Item"
    end
    return name
end

local function getLootItemCategory(item)
    local cat = "Item"
    pcall(function()
        if type(item.getCategory) == "function" then
            local c = item:getCategory()
            if c and tostring(c) ~= "" then cat = tostring(c) end
        end
    end)
    return cat
end

local function isLootInventoryItemEquipped(char, item, primary, secondary, worn, attached)
    if not item then return false end
    if item == primary or item == secondary then return true end
    local eq = false
    pcall(function()
        if worn and type(worn.contains) == "function" and worn:contains(item) == true then
            eq = true
            return
        end
        if attached and type(attached.contains) == "function" and attached:contains(item) == true then
            eq = true
            return
        end
        if char then
            if type(char.isEquipped) == "function" and char:isEquipped(item) == true then
                eq = true
                return
            end
            if type(char.isEquippedClothing) == "function" and char:isEquippedClothing(item) == true then
                eq = true
                return
            end
        end
    end)
    return eq
end

local function isLootVirtualBareHands(item, fullType)
    if fullType == "Base.BareHands" then return true end
    local bare = false
    pcall(function()
        if type(item.isBareHands) == "function" and item:isBareHands() == true then
            bare = true
        end
    end)
    return bare
end

local function collectRoomDefListSquares(roomDefs, seen, outSquares)
    if not roomDefs or type(roomDefs.size) ~= "function" then return end
    local count = roomDefs:size() or 0
    for i = 0, count - 1 do
        local rDef = roomDefs:get(i)
        if rDef then
            local rz = (type(rDef.getZ) == "function" and tonumber(rDef:getZ())) or 0
            local rects = type(rDef.getRects) == "function" and rDef:getRects() or nil
            if rects and type(rects.size) == "function" then
                local rCount = rects:size() or 0
                for ri = 0, rCount - 1 do
                    local rect = rects:get(ri)
                    if rect then
                        local rx = tonumber(rect:getX()) or 0
                        local ry = tonumber(rect:getY()) or 0
                        local rx2 = tonumber(rect:getX2()) or rx
                        local ry2 = tonumber(rect:getY2()) or ry
                        for x = rx, rx2 - 1 do
                            for y = ry, ry2 - 1 do
                                local sq = getSquare(x, y, rz)
                                if sq and not seen[sq] then
                                    seen[sq] = true
                                    table.insert(outSquares, sq)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function collectLootTargetSquares(char, searchRadius)
    local curSq = currentSquare(char)
    if not curSq then return {}, "outdoors", tonumber(searchRadius) or 15 end

    local building = nil
    pcall(function()
        if type(curSq.getBuilding) == "function" then
            building = curSq:getBuilding()
        end
    end)

    local seen = {}
    local outSquares = {}

    if building ~= nil then
        pcall(function()
            local def = type(building.getDef) == "function" and building:getDef() or nil
            if def then
                if type(def.getRooms) == "function" then
                    collectRoomDefListSquares(def:getRooms(), seen, outSquares)
                end
                if type(def.getEmptyOutside) == "function" then
                    collectRoomDefListSquares(def:getEmptyOutside(), seen, outSquares)
                end
            end
            if building.rooms and type(building.rooms.size) == "function" then
                local bRoomsCount = building.rooms:size() or 0
                for ri = 0, bRoomsCount - 1 do
                    local isoRoom = building.rooms:get(ri)
                    local list = isoRoom and (
                        (type(isoRoom.getTileList) == "function" and isoRoom:getTileList())
                        or (type(isoRoom.getSquares) == "function" and isoRoom:getSquares())
                    ) or nil
                    if list and type(list.size) == "function" then
                        local lCount = list:size() or 0
                        for si = 0, lCount - 1 do
                            local rSq = list:get(si)
                            if rSq and not seen[rSq] then
                                seen[rSq] = true
                                table.insert(outSquares, rSq)
                            end
                        end
                    end
                end
            end
            if #outSquares == 0 and def and type(def.getSquares) == "function" then
                local defSquares = def:getSquares()
                if defSquares and type(defSquares.size) == "function" then
                    for si = 0, (defSquares:size() or 0) - 1 do
                        local dSq = defSquares:get(si)
                        if dSq and not seen[dSq] then
                            seen[dSq] = true
                            table.insert(outSquares, dSq)
                        end
                    end
                end
            end
        end)
        if not seen[curSq] then
            seen[curSq] = true
            table.insert(outSquares, curSq)
        end
        return outSquares, "residence", tonumber(searchRadius) or 15
    end

    local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
    local searchR = math.max(1, tonumber(searchRadius) or 15)
    local tileR = math.max(1, math.ceil(searchR))
    local floorZ = math.floor(cz + 0.5)
    for x = math.floor(cx) - tileR, math.floor(cx) + tileR do
        for y = math.floor(cy) - tileR, math.floor(cy) + tileR do
            local dx = (x + 0.5) - cx
            local dy = (y + 0.5) - cy
            if (dx * dx + dy * dy) <= (searchR * searchR) then
                local sq = getSquare(x, y, floorZ)
                if sq and not seen[sq] then
                    seen[sq] = true
                    table.insert(outSquares, sq)
                end
            end
        end
    end
    return outSquares, "outdoors", searchR
end

local function ensureLootContainerPopulated(container)
    if not container then return end
    pcall(function()
        if type(container.isExplored) == "function" and not container:isExplored() then
            local clientMode = (type(isClient) == "function" and isClient() == true)
            if (not clientMode) and ItemPicker and type(ItemPicker.fillContainer) == "function" then
                local player = getMainPlayer()
                if player then
                    ItemPicker.fillContainer(container, player)
                end
            end
            if type(container.setExplored) == "function" then
                container:setExplored(true)
            end
        end
    end)
end

local function scanLootEnvironment(char, params)
    if not char then return nil, "personagem indispon" .. C_i_acute .. "vel" end
    local searchR = math.max(1, tonumber(params and params.searchRadius) or 15)
    local targetSquares, scope, usedRadius = collectLootTargetSquares(char, searchR)

    local compactItems = {}
    local itemRefs = {}
    local nextId = 1
    local worldItemCount = 0

    local cxTile = math.floor(tonumber(char:getX()) or 0)
    local cyTile = math.floor(tonumber(char:getY()) or 0)
    local czTile = math.floor((tonumber(char:getZ()) or 0) + 0.5)

    local function pushItem(item, location, equipped, sx, sy, sz, ref)
        if not item then return end
        local ft = getLootItemFullType(item)
        if isLootVirtualBareHands(item, ft) then return end
        local id = nextId
        nextId = nextId + 1
        local name = getLootItemName(item, ft)
        local weight = getLootItemWeight(item)
        local category = getLootItemCategory(item)
        table.insert(compactItems, {
            id = id,
            name = name,
            fullType = ft,
            category = category,
            weight = weight,
            location = location,
            equipped = (equipped == true),
            x = sx,
            y = sy,
            z = sz
        })
        ref.id = id
        ref.item = item
        ref.name = name
        ref.weight = weight
        itemRefs[id] = ref
        if location ~= "inventory" then
            worldItemCount = worldItemCount + 1
        end
    end

    -- 1. Inventario atual do NPC
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if inv then
        local invItems = type(inv.getItems) == "function" and inv:getItems() or nil
        if invItems and type(invItems.size) == "function" then
            local primary = type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() or nil
            local secondary = type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() or nil
            local worn = type(char.getWornItems) == "function" and char:getWornItems() or nil
            local attached = type(char.getAttachedItems) == "function" and char:getAttachedItems() or nil
            local okCount, count = pcall(function() return invItems:size() end)
            if okCount and count then
                for i = 0, count - 1 do
                    local it = nil
                    pcall(function() it = invItems:get(i) end)
                    if it then
                        local eq = isLootInventoryItemEquipped(char, it, primary, secondary, worn, attached)
                        pushItem(it, "inventory", eq, cxTile, cyTile, czTile, {
                            sourceKind = "inventory",
                            container = inv,
                            equipped = eq,
                            x = cxTile + 0.5,
                            y = cyTile + 0.5,
                            z = czTile
                        })
                    end
                end
            end
        end
    end

    -- 2. Itens na residencia ou raio externo
    local seenContainers = {}
    local seenBodies = {}
    local seenVehicles = {}

    local function scanContainerItems(cont, locationName, sx, sy, sz, extraRef)
        if not cont or seenContainers[cont] then return end
        seenContainers[cont] = true
        ensureLootContainerPopulated(cont)
        local cItems = nil
        pcall(function() cItems = cont:getItems() end)
        if not cItems or type(cItems.size) ~= "function" then return end
        local okC, cCount = pcall(function() return cItems:size() end)
        if not okC or not cCount then return end
        for ci = 0, cCount - 1 do
            local cItem = nil
            pcall(function() cItem = cItems:get(ci) end)
            if cItem then
                local ref = {
                    sourceKind = extraRef.sourceKind,
                    square = extraRef.square,
                    object = extraRef.object,
                    deadBody = extraRef.deadBody,
                    vehicle = extraRef.vehicle,
                    container = cont,
                    x = sx + 0.5,
                    y = sy + 0.5,
                    z = sz
                }
                pushItem(cItem, locationName, false, sx, sy, sz, ref)
            end
        end
    end

    for _, sq in ipairs(targetSquares) do
        local sx, sy, sz = sq:getX(), sq:getY(), sq:getZ()

        -- Floor items
        local worldObjs = nil
        pcall(function() worldObjs = sq.getWorldObjects and sq:getWorldObjects() or nil end)
        if worldObjs then
            local okW, wCount = pcall(function() return worldObjs:size() end)
            if okW and wCount then
                for wi = 0, wCount - 1 do
                    local worldObj = nil
                    local wItem = nil
                    pcall(function()
                        worldObj = worldObjs:get(wi)
                        wItem = worldObj and worldObj.getItem and worldObj:getItem() or nil
                    end)
                    if worldObj and wItem then
                        pushItem(wItem, "floor", false, sx, sy, sz, {
                            sourceKind = "world_item",
                            square = sq,
                            worldObject = worldObj,
                            x = sx + 0.5,
                            y = sy + 0.5,
                            z = sz
                        })
                    end
                end
            end
        end

        -- Container objects on square (including secondary containers on multi-compartment objects)
        for _, obj in ipairs(squareObjects(sq)) do
            local objContainers = {}
            pcall(function()
                if type(obj.getContainerCount) == "function" and type(obj.getContainerByIndex) == "function" then
                    local cNum = tonumber(obj:getContainerCount()) or 0
                    for ci = 0, cNum - 1 do
                        local c = obj:getContainerByIndex(ci)
                        if c then table.insert(objContainers, c) end
                    end
                elseif type(obj.getContainer) == "function" then
                    local c = obj:getContainer()
                    if c then table.insert(objContainers, c) end
                end
            end)
            for _, objCont in ipairs(objContainers) do
                local contType = "container"
                pcall(function()
                    local t = type(objCont.getType) == "function" and objCont:getType() or nil
                    if t and tostring(t) ~= "" then contType = tostring(t) end
                end)
                scanContainerItems(objCont, contType, sx, sy, sz, {
                    sourceKind = "container_item",
                    square = sq,
                    object = obj
                })
            end
        end

        -- Dead bodies on square
        local deadBodys = nil
        pcall(function() deadBodys = sq.getDeadBodys and sq:getDeadBodys() or nil end)
        if deadBodys then
            local okD, dCount = pcall(function() return deadBodys:size() end)
            if okD and dCount then
                for di = 0, dCount - 1 do
                    local deadBody = nil
                    pcall(function() deadBody = deadBodys:get(di) end)
                    if deadBody and not seenBodies[deadBody] then
                        seenBodies[deadBody] = true
                        local corpseValid = false
                        local corpseCont = nil
                        pcall(function()
                            local isSkel = (type(deadBody.isSkeleton) == "function" and deadBody:isSkeleton() == true)
                            local idxOk = (type(deadBody.getStaticMovingObjectIndex) ~= "function")
                                or (deadBody:getStaticMovingObjectIndex() >= 0)
                            if not isSkel and idxOk and type(deadBody.getContainer) == "function" then
                                corpseCont = deadBody:getContainer()
                                corpseValid = (corpseCont ~= nil)
                            end
                        end)
                        if corpseValid and corpseCont then
                            scanContainerItems(corpseCont, "corpse", sx, sy, sz, {
                                sourceKind = "corpse_item",
                                square = sq,
                                deadBody = deadBody
                            })
                        end
                    end
                end
            end
        end

        -- Vehicles intersecting square
        local vehicle = nil
        pcall(function()
            if type(sq.getVehicleContainer) == "function" then
                vehicle = sq:getVehicleContainer()
            end
        end)
        if vehicle and not seenVehicles[vehicle] then
            seenVehicles[vehicle] = true
            pcall(function()
                if type(vehicle.getPartCount) == "function" and type(vehicle.getPartByIndex) == "function" then
                    local pCount = tonumber(vehicle:getPartCount()) or 0
                    for pi = 0, pCount - 1 do
                        local part = vehicle:getPartByIndex(pi)
                        local partCont = part and type(part.getItemContainer) == "function" and part:getItemContainer() or nil
                        if partCont then
                            scanContainerItems(partCont, "vehicle", sx, sy, sz, {
                                sourceKind = "vehicle_item",
                                square = sq,
                                vehicle = vehicle
                            })
                        end
                    end
                end
            end)
        end
    end

    if worldItemCount < 1 then
        return nil, "nenhum item encontrado pr" .. C_o_acute .. "ximo/na resid" .. string.char(234) .. "ncia"
    end

    return {
        scope = scope,
        radius = usedRadius,
        items = compactItems,
        itemRefs = itemRefs,
        worldCount = worldItemCount
    }
end

local function isLootItemRefAvailable(char, ref)
    if not char or type(ref) ~= "table" or not ref.item then return false end
    local item = ref.item
    if ref.sourceKind == "inventory" then
        local inv = type(char.getInventory) == "function" and char:getInventory() or nil
        local cont = (type(item.getContainer) == "function" and item:getContainer()) or ref.container or inv
        return cont ~= nil and containerContainsItem(cont, item)
    end
    if ref.sourceKind == "world_item" then
        local sq = ref.square
        local worldObj = ref.worldObject
        if not sq or not worldObj then return false end
        local ok = false
        pcall(function()
            if worldObj:getSquare() == sq and sq:getWorldObjects() and sq:getWorldObjects():contains(worldObj) then
                ok = true
            end
        end)
        return ok
    end
    if ref.sourceKind == "corpse_item" then
        local deadBody = ref.deadBody
        if not deadBody then return false end
        local corpseOk = false
        pcall(function()
            corpseOk = (type(deadBody.getStaticMovingObjectIndex) ~= "function")
                or (deadBody:getStaticMovingObjectIndex() >= 0)
        end)
        if not corpseOk then return false end
    elseif ref.sourceKind == "container_item" and ref.object then
        local objOk = false
        pcall(function()
            objOk = (type(ref.object.getObjectIndex) ~= "function") or (ref.object:getObjectIndex() >= 0)
        end)
        if not objOk then return false end
    end
    return containerContainsItem(ref.container, item)
end

local function dropLootInventoryItemRef(char, ref)
    if not char or type(ref) ~= "table" or ref.sourceKind ~= "inventory" or not ref.item then
        return false
    end
    local item = ref.item
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    local sq = currentSquare(char)
    if not inv or not sq then return false end

    local srcCont = (type(item.getContainer) == "function" and item:getContainer()) or ref.container or inv
    if not containerContainsItem(srcCont, item) then
        return false
    end

    pcall(function()
        if type(char.getPrimaryHandItem) == "function" and char:getPrimaryHandItem() == item and type(char.setPrimaryHandItem) == "function" then
            char:setPrimaryHandItem(nil)
        end
        if type(char.getSecondaryHandItem) == "function" and char:getSecondaryHandItem() == item and type(char.setSecondaryHandItem) == "function" then
            char:setSecondaryHandItem(nil)
        end
        if type(char.removeWornItem) == "function" then
            pcall(char.removeWornItem, char, item)
        end
        if type(char.removeAttachedItem) == "function" then
            pcall(char.removeAttachedItem, char, item)
        end
    end)

    local dropped = false
    pcall(function()
        if type(srcCont.Remove) == "function" and type(sq.AddWorldInventoryItem) == "function" then
            srcCont:Remove(item)
            sq:AddWorldInventoryItem(item, 0.0, 0.0, 0.0)
            dropped = true
        end
    end)
    return dropped
end

local function takeLootWorldItemRef(char, ref)
    if not isLootItemRefAvailable(char, ref) then return false end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    if not inv or type(inv.AddItem) ~= "function" then return false end
    local item = ref.item
    local taken = false

    if ref.sourceKind == "world_item" then
        pcall(function()
            local sq = ref.square
            local worldObj = ref.worldObject
            if sq and worldObj then
                if type(sq.transmitRemoveItemFromSquare) == "function" then
                    sq:transmitRemoveItemFromSquare(worldObj)
                end
                if type(worldObj.removeFromWorld) == "function" then worldObj:removeFromWorld() end
                if type(worldObj.removeFromSquare) == "function" then worldObj:removeFromSquare() end
                if type(worldObj.setSquare) == "function" then worldObj:setSquare(nil) end
                if type(item.setWorldItem) == "function" then item:setWorldItem(nil) end
                inv:AddItem(item)
                taken = true
            end
        end)
        return taken
    end

    pcall(function()
        local cont = ref.container or (type(item.getContainer) == "function" and item:getContainer())
        if cont and type(cont.Remove) == "function" then
            cont:Remove(item)
            if ref.deadBody and type(ref.deadBody.checkClothing) == "function" then
                pcall(ref.deadBody.checkClothing, ref.deadBody, item)
            end
            if type(cont.setHasBeenLooted) == "function" then
                pcall(cont.setHasBeenLooted, cont, true)
            end
            inv:AddItem(item)
            taken = true
        end
    end)
    return taken
end

local function resolveLootTakeApproach(char, ref, now)
    local tx, ty, tz = tonumber(ref.x) or 0, tonumber(ref.y) or 0, tonumber(ref.z) or 0
    local apX, apY, apZ = tx, ty, tz
    if ref.object and not ref.vehicle then
        local plan = resolveObjectApproachPlan(char, ref.object)
        if plan and plan.approachX and plan.approachY and plan.approachZ then
            apX, apY, apZ = plan.approachX, plan.approachY, plan.approachZ
        end
    elseif ref.square then
        if (not ref.vehicle) and isWalkableClothSquare(ref.square) then
            apX = ref.square:getX() + 0.5
            apY = ref.square:getY() + 0.5
            apZ = ref.square:getZ()
        else
            local adj = findBestAdjacentStandable(char, ref.square:getX(), ref.square:getY(), ref.square:getZ(), true)
            if adj then
                apX = adj:getX() + 0.5
                apY = adj:getY() + 0.5
                apZ = adj:getZ()
            end
        end
    end
    local cz = tonumber(char:getZ()) or 0
    local walkTimeout = (math.abs(apZ - cz) > 0.5) and 30000 or 20000
    return {
        x = apX,
        y = apY,
        z = apZ,
        deadlineMs = now + walkTimeout,
        blockedSinceMs = nil
    }
end

local function startLootHouseRequest(char, state, params, target, survivor)
    local scanData = target
    if type(scanData) ~= "table" or type(scanData.items) ~= "table" or type(scanData.itemRefs) ~= "table" then
        scanData = scanLootEnvironment(char, params)
    end
    local sid = getCharSurvivorId(char) or (survivor and survivor.id)
    local now = nowMs()
    if type(scanData) ~= "table" then
        state.lootHouseData = {
            phase = "error",
            errorMsg = "nenhum item encontrado pr" .. C_o_acute .. "ximo/na resid" .. string.char(234) .. "ncia"
        }
        return
    end

    local capInfo = (sid and type(LivingWorldNPC.calculateNpcMaxCarry) == "function")
        and LivingWorldNPC.calculateNpcMaxCarry(char, sid) or nil
    local curWeight = (type(LivingWorldNPC.getNpcCarryWeight) == "function" and tonumber(LivingWorldNPC.getNpcCarryWeight(char))) or 0
    local maxCarry = (capInfo and tonumber(capInfo.maxCarry)) or 13.0
    local overloadCarry = (capInfo and tonumber(capInfo.overloadCarry)) or (math.floor(maxCarry * 1.5 * 10 + 0.5) / 10)
    local skills = (sid and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(sid) or nil

    local requestId = tostring(sid or "npc") .. "_loot_" .. tostring(now)
    local payload = {
        requestId = requestId,
        npc = {
            id = tostring(sid or ""),
            fullname = tostring((survivor and (survivor.fullname or survivor.name)) or "Sobrevivente"),
            profession = tostring((survivor and survivor.profession) or ""),
            skills = skills,
            currentWeight = curWeight,
            maxCarry = maxCarry,
            overloadCarry = overloadCarry
        },
        scope = tostring(scanData.scope or "outdoors"),
        radius = tonumber(scanData.radius) or tonumber(params and params.searchRadius) or 15,
        items = scanData.items
    }

    local sent = false
    if LivingBridgeClient and type(LivingBridgeClient.sendLootRequest) == "function" then
        local okSend, resSend = pcall(LivingBridgeClient.sendLootRequest, payload)
        sent = (okSend and resSend == true)
    end

    state.npcActivityEndsAtMs = math.max(tonumber(state.npcActivityEndsAtMs) or 0, now + 50000)
    state.npcActivityBumpType = "ALifeSearchMid"
    state.lootHouseData = {
        phase = sent and "waiting_llm" or "error",
        errorMsg = (not sent) and ("Bridge indispon" .. C_i_acute .. "vel para planejar loot") or nil,
        requestId = requestId,
        itemRefs = scanData.itemRefs,
        startedAtMs = now,
        llmTimeoutAtMs = now + 45000,
        nextPollAtMs = now + 200,
        nextThinkMsgAtMs = now + 6000,
        dropQueue = {},
        takeQueue = {},
        dropIndex = 1,
        takeIndex = 1,
        droppedCount = 0,
        takenCount = 0,
        currentTakeApproach = nil,
        pickupBumpUntilMs = 0
    }

    if sent and sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Analisando itens (" .. tostring(scanData.worldCount or #scanData.items) .. ")...")
    end
end

local activityBehaviors = {
    eat = {
        condition = function(char)
            local item = findNpcConsumptionItem(char, "eat")
            if item then return item end
            return nil, "requer comida segura no invent" .. C_a_acute .. "rio"
        end,
        onStart = function(char, state, _, target)
            equipActivityItem(char, state, target)
        end,
        onUpdate = function(char, state, _, target)
            applyConsumptionItemModel(char, state, target)
        end,
        onStop = function(char, state, _, target)
            if not state or state.npcActivityCompleted ~= true then return end
            local sid = getCharSurvivorId(char)
            local itemName = "comida"
            pcall(function()
                itemName = tostring((target.getDisplayName and target:getDisplayName())
                    or (target.getName and target:getName()) or itemName)
            end)
            local actionOk, actuallyConsumed = consumeNpcItem(char, sid, target, "eat")
            if actionOk then
                clearConsumedActivityItemFromHands(char, state, target)
                if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                    local message = actuallyConsumed and ("Comeu " .. itemName .. ".") or ("Simulou comer " .. itemName .. ".")
                    pcall(LivingWorldNPC.sayNpcOverhead, sid, message)
                end
            elseif sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                pcall(LivingWorldNPC.sayNpcOverhead, sid, "N" .. C_a_tilde .. "o conseguiu comer o item do invent" .. C_a_acute .. "rio.")
            end
        end
    },
    drink = {
        condition = function(char)
            local item = findNpcConsumptionItem(char, "drink")
            if item then return item end
            return nil, "requer bebida segura em lata ou garrafa"
        end,
        onStart = function(char, state, _, target)
            equipActivityItem(char, state, target)
        end,
        onUpdate = function(char, state, _, target)
            applyConsumptionItemModel(char, state, target)
        end,
        onStop = function(char, state, _, target)
            if not state or state.npcActivityCompleted ~= true then return end
            local sid = getCharSurvivorId(char)
            local itemName = "bebida"
            pcall(function()
                itemName = tostring((target.getDisplayName and target:getDisplayName())
                    or (target.getName and target:getName()) or itemName)
            end)
            local actionOk, actuallyConsumed = consumeNpcItem(char, sid, target, "drink")
            if actionOk then
                clearConsumedActivityItemFromHands(char, state, target)
                if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                    local message = actuallyConsumed and ("Bebeu " .. itemName .. ".") or ("Simulou beber " .. itemName .. ".")
                    pcall(LivingWorldNPC.sayNpcOverhead, sid, message)
                end
            elseif sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                pcall(LivingWorldNPC.sayNpcOverhead, sid, "N" .. C_a_tilde .. "o conseguiu beber o item do invent" .. C_a_acute .. "rio.")
            end
        end
    },
    fishing = {
        condition = function(char, _, params)
            if not hasItem(char, isFishingRod) then return nil, "requer vara de pesca no invent" .. C_a_acute .. "rio" end
            local water, waterReason = findWaterSquare(char, params.searchRadius)
            if not water then return nil, waterReason or ("requer " .. C_a_acute .. "gua dentro do raio") end
            return water
        end,
        onStart = function(char, state, params)
            equipActivityItem(char, state, hasItem(char, isFishingRod))
            startFishingCycle(char, state, params, nowMs())
        end,
        onUpdate = function(char, state, params, target)
            local rod = hasItem(char, isFishingRod)
            if not rod then
                local md = char.getModData and char:getModData() or nil
                local sid = md and md.livingSurvivorId or nil
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            equipActivityItem(char, state, rod)
            if target and target.getX and target.getY and type(char.faceLocation) == "function" then
                pcall(char.faceLocation, char, target:getX() + 0.5, target:getY() + 0.5)
            end
            local fd = state.fishingData
            if not fd then
                startFishingCycle(char, state, params, nowMs())
                return
            end
            local now = nowMs()
            if fd.stage == "cast" then
                if (not fd.splashDone) and now >= (fd.splashAtMs or 0) then
                    fd.splashDone = true
                    if target and type(target.startWaterSplash) == "function" then
                        pcall(target.startWaterSplash, target, true, 0, 0)
                    end
                end
                if now >= (fd.idleAtMs or 0) then
                    stopActivitySound(char, fd.soundRef)
                    fd.soundRef = nil
                    fd.stage = "idle"
                    state.npcActivityBumpType = "ALifeFishingIdle"
                end
            elseif fd.stage == "idle" then
                if now >= (fd.pullAtMs or 0) then
                    fd.stage = "pull"
                    state.npcActivityBumpType = "ALifeFishingPull"
                    if target and type(target.startWaterSplash) == "function" then
                        pcall(target.startWaterSplash, target, true, 0, 0)
                    end
                    fd.soundRef = playActivitySound(char, "ReelFishingLineSlow")
                end
            elseif fd.stage == "pull" then
                if now >= (fd.catchAtMs or 0) then
                    stopActivitySound(char, fd.soundRef)
                    fd.soundRef = nil
                    local md = char.getModData and char:getModData() or nil
                    local sid = md and md.livingSurvivorId or nil
                    local attempt = resolveNpcFishingAttempt(char, sid, target, rod)
                    if attempt and attempt.item then
                        playActivitySound(char, "PickUpFish")
                        pcall(function()
                            local inv = char:getInventory()
                            if inv and type(inv.AddItem) == "function" then
                                inv:AddItem(attempt.item)
                            end
                        end)
                        local catchName = attempt.isTrash and "Item ruim" or "Peixe"
                        pcall(function()
                            catchName = tostring((attempt.item.getDisplayName and attempt.item:getDisplayName())
                                or (attempt.item.getName and attempt.item:getName()) or catchName)
                        end)
                        if sid then
                            if type(LivingWorldNPC.saveNpcInventory) == "function" then
                                LivingWorldNPC.saveNpcInventory(char, sid)
                            end
                            if attempt.xp and attempt.xp > 0 and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                                LivingWorldNPC.addNpcSkillXp(sid, "Pesca", attempt.xp)
                            end
                            if type(LivingWorldNPC.sayNpcOverhead) == "function" then
                                LivingWorldNPC.sayNpcOverhead(sid, "+1 " .. catchName)
                            end
                        end
                    elseif sid and attempt and attempt.message and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                        LivingWorldNPC.sayNpcOverhead(sid, attempt.message)
                    end
                    local rem = (tonumber(state.npcActivityEndsAtMs) or 0) - now
                    if rem >= 5500 then
                        startFishingCycle(char, state, params, now)
                    else
                        fd.stage = "done"
                        state.npcActivityBumpType = "ALifeFishingIdle"
                    end
                end
            end
        end,
        onStop = function(char, state)
            if state and state.fishingData then
                stopActivitySound(char, state.fishingData.soundRef)
                state.fishingData = nil
            end
        end
    },
    exercise = {
        condition = function() return true end,
        getBumpType = function(params)
            local byExercise = {
                squats = "ALifeExerciseSquats",
                pushups = "ALifeExercisePushups",
                situp = "ALifeExerciseSitup",
                burpees = "ALifeExerciseBurpees"
            }
            return byExercise[string.lower(tostring(params.exerciseType or "squats"))] or "ALifeExerciseSquats"
        end,
        onStart = function(char, _, params)
            pcall(function()
                char:setVariable("ExerciseType", params.exerciseType or "squats")
                char:setVariable("ExerciseStarted", true)
                char:setVariable("ExerciseEnded", false)
            end)
        end
    },
    dance = {
        condition = function() return true end,
        getBumpType = function(params)
            local bumpTypes = {
                hiphop = "ALifeDance",
                gangnam = "ALifeGangnamStyle",
                thriller = "ALifeThriller",
                snake = "ALifeSnakeHipHop",
                headspin = "ALifeHeadspin",
                breakdance_freeze = "ALifeBreakdanceFreeze",
                twerk = "ALifeTwerk",
                breakdance_1990 = "ALifeBreakdance1990",
                flair = "ALifeFlair",
                flying_kick = "ALifeFlyingKick",
                hurricane_kick = "ALifeHurricaneKick"
            }
            return bumpTypes[string.lower(tostring(params.danceType or "hiphop"))] or "ALifeDance"
        end
    },
    wash_sink = {
        condition = function(char, _, params)
            return findNearestSinkPlan(char, params.searchRadius)
        end,
        onUpdate = function(char, _, _, target)
            local obj = (type(target) == "table" and target.object) or nil
            if not obj then return end
            pcall(function()
                if type(char.faceThisObject) == "function" then
                    char:faceThisObject(obj)
                elseif obj.getSquare and type(char.faceLocation) == "function" then
                    local sq = obj:getSquare()
                    if sq then char:faceLocation(sq:getX() + 0.5, sq:getY() + 0.5) end
                end
            end)
        end
    },
    scavenge = {
        condition = function(char)
            local square = currentSquare(char)
            local outside = nil
            pcall(function() if square and square.isOutside then outside = square:isOutside() end end)
            if outside == false then return nil, "requer " .. C_a_acute .. "rea externa" end
            if LivingWorldNPC.isZombieNearbyForScavenge(char, 9.0) then
                return nil, "zumbi pr" .. C_o_acute .. "ximo"
            end
            return true
        end,
        getBumpType = function()
            return nil
        end,
        onStart = function(char, state, params)
            local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0
            local md = char.getModData and char:getModData() or nil
            if md then md.isCrouching = true end
            state.npcActivityBumpType = nil
            local radius = math.max(5, math.min(80, tonumber(params and params.searchRadius) or 50))
            local wpX, wpY, wpZ = pickScavengeWaypoint(char, cx, cy, cz, radius)
            state.scavengeData = {
                anchorX = cx,
                anchorY = cy,
                anchorZ = math.floor(cz + 0.5),
                wpX = wpX,
                wpY = wpY,
                wpZ = wpZ,
                phase = "search",
                lastX = cx,
                lastY = cy,
                distSinceRoll = 0,
                nextRollDist = 3.8,
                nextWpAtMs = nowMs() + 9000,
                gatherUntilMs = 0
            }
        end,
        onUpdate = function(char, state, params)
            local sid = getCharSurvivorId(char)
            local md = char.getModData and char:getModData() or nil
            if LivingWorldNPC.isZombieNearbyForScavenge(char, 9.0) then
                if md then md.isCrouching = false end
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                    state.npcActivityCooldowns.scavenge = nowMs() + 5000
                    if type(LivingWorldNPC.sayNpcOverhead) == "function" then
                        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Zumbi perto! Parei a coleta.")
                    end
                end
                return
            end

            local sd = state.scavengeData
            if not sd then return end
            local now = nowMs()
            local cx, cy, cz = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0, tonumber(char:getZ()) or 0

            if sd.phase == "gather" then
                if md then md.isCrouching = true end
                state.npcActivityBumpType = "ALifeGroundGather"
                if LivingWorldNPC.stopMove then pcall(LivingWorldNPC.stopMove, char) end
                if now >= (sd.gatherUntilMs or 0) then
                    sd.phase = "search"
                    state.npcActivityBumpType = nil
                    clearAnimation(char)
                    local radius = math.max(5, math.min(80, tonumber(params and params.searchRadius) or 50))
                    sd.wpX, sd.wpY, sd.wpZ = pickScavengeWaypoint(char, sd.anchorX, sd.anchorY, sd.anchorZ, radius)
                    sd.nextWpAtMs = now + 9000
                end
                return
            end

            -- Fase de busca agachado no raio de ate 50m
            if md then md.isCrouching = true end
            state.npcActivityBumpType = nil
            local radius = math.max(5, math.min(80, tonumber(params and params.searchRadius) or 50))
            local stepDist = math.sqrt((cx - (sd.lastX or cx))^2 + (cy - (sd.lastY or cy))^2)
            sd.lastX, sd.lastY = cx, cy
            if stepDist > 0.01 and stepDist < 5.0 then
                sd.distSinceRoll = (sd.distSinceRoll or 0) + stepDist
            end

            local dToWp = (sd.wpX and sd.wpY) and math.sqrt((sd.wpX - cx)^2 + (sd.wpY - cy)^2) or 0
            if (not sd.wpX) or dToWp <= 1.1 or now >= (sd.nextWpAtMs or 0) then
                sd.wpX, sd.wpY, sd.wpZ = pickScavengeWaypoint(char, sd.anchorX, sd.anchorY, sd.anchorZ, radius)
                sd.nextWpAtMs = now + 9000
            end
            if sd.wpX and sd.wpY then
                if type(LivingWorldNPC.tryOpenDoorAhead) == "function" then
                    pcall(LivingWorldNPC.tryOpenDoorAhead, char, sd.wpX, sd.wpY, true)
                end
                if type(LivingWorldNPC.issueMove) == "function" then
                    pcall(LivingWorldNPC.issueMove, char, sd.wpX, sd.wpY, sd.wpZ or cz, false, false)
                end
                if type(LivingWorldNPC.maintainHumanPosture) == "function" then
                    pcall(LivingWorldNPC.maintainHumanPosture, char, true, false, false)
                end
            end

            if (sd.distSinceRoll or 0) >= (sd.nextRollDist or 3.8) then
                local rolledDist = sd.distSinceRoll or 3.8
                sd.distSinceRoll = 0
                sd.nextRollDist = 3.5 + randomUnitFloat() * 2.0
                local focus = params and params.focusCategory or "None"
                local items, xpGain = rollNpcForageAttempt(char, sid, focus, rolledDist)
                if sid and xpGain and xpGain > 0 and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    pcall(LivingWorldNPC.addNpcSkillXp, sid, "Coleta", xpGain)
                end
                if items and #items > 0 then
                    sd.phase = "gather"
                    sd.gatherUntilMs = now + 1500
                    state.npcActivityEndsAtMs = math.max(tonumber(state.npcActivityEndsAtMs) or 0, now + 2200)
                    state.npcActivityBumpType = "ALifeGroundGather"
                    playActivitySound(char, "ForagingPickup")
                    local inv = char.getInventory and char:getInventory() or nil
                    local sq = currentSquare(char)
                    local firstLabel = nil
                    for _, item in ipairs(items) do
                        local capInfo = (sid and type(LivingWorldNPC.calculateNpcMaxCarry) == "function")
                            and LivingWorldNPC.calculateNpcMaxCarry(char, sid) or nil
                        local hardMax = (capInfo and (tonumber(capInfo.overloadCarry) or (tonumber(capInfo.maxCarry) or 13) * 1.5)) or 19.5
                        local curW = (type(LivingWorldNPC.getNpcCarryWeight) == "function" and tonumber(LivingWorldNPC.getNpcCarryWeight(char))) or 0
                        local itemW = 0
                        pcall(function() itemW = (item.getActualWeight and tonumber(item:getActualWeight())) or (item.getWeight and tonumber(item:getWeight())) or 0 end)
                        if inv and type(inv.AddItem) == "function" and (curW + itemW) <= hardMax then
                            pcall(inv.AddItem, inv, item)
                        elseif sq and type(sq.AddWorldInventoryItem) == "function" then
                            pcall(sq.AddWorldInventoryItem, sq, item, 0.0, 0.0, 0.0)
                        end
                        if not firstLabel then
                            pcall(function()
                                firstLabel = tostring((item.getDisplayName and item:getDisplayName()) or (item.getName and item:getName()) or "Recurso")
                            end)
                        end
                    end
                    if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                        pcall(LivingWorldNPC.saveNpcInventory, char, sid)
                    end
                    if sid and firstLabel and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                        local countSuffix = (#items > 1) and (" x" .. tostring(#items)) or ""
                        pcall(LivingWorldNPC.sayNpcOverhead, sid, "+1 " .. firstLabel .. countSuffix)
                    end
                end
            end
        end,
        onStop = function(char, state)
            local md = char and type(char.getModData) == "function" and char:getModData() or nil
            if md then md.isCrouching = false end
            if state then state.scavengeData = nil end
        end
    },
    chop_tree = {
        condition = function(char, _, params)
            if not hasItem(char, isAxe) then return nil, "requer machado" end
            local tree = findObject(char, params.searchRadius, function(object)
                return isStandingTree(object)
            end)
            if not tree then return nil, "requer " .. C_a_acute .. "rvore pr" .. C_o_acute .. "xima" end
            return tree
        end,
        onStart = function(char, state, _, target)
            local axe = hasItem(char, isAxe)
            equipActivityItem(char, state, axe)
            pcall(function() char:setVariable("ChopTreeSpeed", 1.0) end)
            state.chopTreeData = {
                tree = target,
                axe = axe,
                nextSwingMs = nowMs() + 900
            }
        end,
        onUpdate = function(char, state, _, target)
            local md = char.getModData and char:getModData() or nil
            local sid = md and md.livingSurvivorId or nil
            local td = state.chopTreeData
            local tree = (td and td.tree) or target
            if not isStandingTree(tree) then
                if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                    LivingWorldNPC.saveNpcInventory(char, sid)
                end
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                    state.npcActivityCooldowns.chop_tree = nowMs() + 1200
                end
                return
            end

            local axe = (td and td.axe and not isItemBroken(td.axe)) and td.axe or hasItem(char, isAxe)
            if not axe then
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            if td then td.axe = axe end
            equipActivityItem(char, state, axe)
            if type(char.faceThisObject) == "function" then
                pcall(char.faceThisObject, char, tree)
            end

            local now = nowMs()
            -- Mantém a atividade ativa até a árvore cair
            state.npcActivityEndsAtMs = now + 5000

            if td and now >= (td.nextSwingMs or 0) then
                local skills = (sid and type(LivingWorldNPC.getNpcSkills) == "function") and LivingWorldNPC.getNpcSkills(sid) or {}
                local axeLvl = math.max(0, math.min(10, math.floor(tonumber(skills and skills["Machados"]) or 0)))
                td.nextSwingMs = now + math.max(950, 1550 - (axeLvl * 50))
                local keepAxeCondition = sid
                    and type(LivingWorldNPC.isNpcBreakEquipmentEnabled) == "function"
                    and (not LivingWorldNPC.isNpcBreakEquipmentEnabled(sid))
                local prevAxeCond = nil
                if keepAxeCondition then
                    pcall(function()
                        if axe.getCondition then prevAxeCond = tonumber(axe:getCondition()) end
                    end)
                end
                pcall(function()
                    if type(tree.WeaponHit) == "function" then
                        tree:WeaponHit(char, axe)
                    end
                end)
                if keepAxeCondition and prevAxeCond ~= nil then
                    pcall(function()
                        if axe.getCondition and axe.setCondition and tonumber(axe:getCondition()) ~= prevAxeCond then
                            axe:setCondition(prevAxeCond)
                            if axe.checkSyncItemFields then axe:checkSyncItemFields(true) end
                        end
                    end)
                end
                if sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    LivingWorldNPC.addNpcSkillXp(sid, "Machados", 1)
                    LivingWorldNPC.addNpcSkillXp(sid, "Manutencao", 1)
                end
                if not isStandingTree(tree) then
                    if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                        LivingWorldNPC.saveNpcInventory(char, sid)
                    end
                    if sid then
                        LivingWorldNPC.stopNpcActivity(sid, state)
                        state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                        state.npcActivityCooldowns.chop_tree = now + 1200
                    end
                end
            end
        end,
        onStop = function(_, state)
            if state then state.chopTreeData = nil end
        end
    },
    watch_tv = {
        condition = function(char, _, params)
            local tv = findObject(char, params.searchRadius, function(object)
                local name = objectDescription(object)
                local isTv = false
                pcall(function() isTv = instanceof and instanceof(object, "IsoTelevision") or false end)
                return isTv or string.find(name, "television", 1, true) ~= nil
                    or string.find(name, "tv", 1, true) ~= nil
            end)
            if not tv then return nil, "requer televis" .. C_a_tilde .. "o pr" .. C_o_acute .. "xima" end
            local plan = findSeatNearObject(char, tv, params.searchRadius, false)
            if not plan then return nil, "requer assento utiliz" .. C_a_acute .. "vel perto da TV" end
            return { object = tv, seatPlan = plan }
        end,
        onStart = function(char, _, _, target)
            local sid = getCharSurvivorId(char)
            local tv = (type(target) == "table" and target.object) or nil
            if not tv or type(tv.getDeviceData) ~= "function" then return end
            local dd = nil
            pcall(function() dd = tv:getDeviceData() end)
            if not dd then return end

            local canPower = false
            pcall(function()
                if type(dd.canBePoweredHere) == "function" then
                    canPower = (dd:canBePoweredHere() == true)
                else
                    canPower = true
                end
                if canPower and type(dd.getIsBatteryPowered) == "function" and dd:getIsBatteryPowered() == true then
                    local pwr = type(dd.getPower) == "function" and tonumber(dd:getPower()) or 0
                    if pwr <= 0 then canPower = false end
                end
            end)

            if not canPower then
                if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                    pcall(LivingWorldNPC.sayNpcOverhead, sid, "A TV est" .. C_a_acute .. " sem energia.")
                end
                return
            end

            pcall(function()
                local wasOn = (type(dd.getIsTurnedOn) == "function" and dd:getIsTurnedOn() == true)
                -- Em RadioCom (ISVolumeBar/RWMVolume/IsoWaveSignal), 0.0 significa mudo e 0.1 e o volume minimo audivel.
                if type(dd.setDeviceVolume) == "function" then
                    local curVol = (type(dd.getDeviceVolume) == "function") and tonumber(dd:getDeviceVolume()) or nil
                    if curVol == nil or math.abs(curVol - 0.1) > 0.01 then
                        dd:setDeviceVolume(0.1)
                    end
                end
                if not wasOn then
                    if type(dd.playSoundSend) == "function" then
                        pcall(dd.playSoundSend, dd, "TelevisionOn", false)
                    end
                    if type(dd.setIsTurnedOn) == "function" then
                        dd:setIsTurnedOn(true)
                    end
                end
            end)
        end,
        onUpdate = function(char, state, _, target)
            local tv = (type(target) == "table" and target.object) or nil
            if not tv or type(tv.getDeviceData) ~= "function" then return end
            local seated = false
            pcall(function()
                seated = char:getVariableBoolean("SittingOnFurniture")
                    or char:getVariableBoolean("SitOnFurnitureStarted")
            end)
            if not seated then return end

            local dd = nil
            pcall(function() dd = tv:getDeviceData() end)
            if not dd then return end

            local gameTime = nil
            pcall(function() gameTime = getGameTime():getWorldAgeHours() end)
            gameTime = tonumber(gameTime)
            if not gameTime then return end

            local data = state.watchTvData
            if not data then
                data = { nextTuneAt = gameTime }
                state.watchTvData = data
            end
            if gameTime < (data.nextTuneAt or 0) then return end

            -- RadioScriptManager only includes channels with a current broadcast here.
            -- Empty channels have no airing broadcast and would leave the TV black.
            local candidates = {}
            pcall(function()
                local manager = RadioScriptManager and RadioScriptManager.getInstance and RadioScriptManager.getInstance()
                local channels = manager and manager:getChannelsList() or nil
                if channels then
                    for i = 0, channels:size() - 1 do
                        local channel = channels:get(i)
                        local isTv = channel and channel.IsTv and channel:IsTv()
                        local broadcast = channel and channel.getAiringBroadcast and channel:getAiringBroadcast()
                        local frequency = channel and channel.GetFrequency and tonumber(channel:GetFrequency()) or nil
                        if isTv and broadcast and frequency then
                            local minChannel = type(dd.getMinChannelRange) == "function" and tonumber(dd:getMinChannelRange()) or frequency
                            local maxChannel = type(dd.getMaxChannelRange) == "function" and tonumber(dd:getMaxChannelRange()) or frequency
                            if frequency >= minChannel and frequency <= maxChannel then
                                candidates[#candidates + 1] = { channel = channel, broadcast = broadcast, frequency = frequency }
                            end
                        end
                    end
                end
            end)

            if #candidates > 0 then
                local selected = candidates[ZombRand(#candidates) + 1]
                pcall(function() dd:setChannel(selected.frequency) end)

                -- TV lesson lines use the same interaction codes as radio lessons.
                -- The game awards 50 XP per code amount, capped by LevelForMediaXPCutoff.
                local line = nil
                local lessonKey = tostring(selected.frequency)
                pcall(function()
                    local broadcast = selected.broadcast
                    if broadcast then
                        if broadcast.getCurrentLine then line = broadcast:getCurrentLine() end
                        if broadcast.getCurrentLineNumber then
                            lessonKey = lessonKey .. ":" .. tostring(broadcast:getCurrentLineNumber())
                        end
                    end
                end)
                local effects = nil
                pcall(function() effects = line and line.getEffectsString and line:getEffectsString() end)
                local skills = { CRP = "Carpintaria", COO = "Culinaria" }
                local sid = getCharSurvivorId(char)
                data.seenLessonLines = data.seenLessonLines or {}
                if type(effects) == "string" and not data.seenLessonLines[lessonKey]
                    and sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    data.seenLessonLines[lessonKey] = true
                    local npcSkills = type(LivingWorldNPC.getNpcSkills) == "function" and LivingWorldNPC.getNpcSkills(sid) or nil
                    local cutoff = tonumber(SandboxVars and SandboxVars.LevelForMediaXPCutoff) or 3
                    for code, skill in pairs(skills) do
                        local operator, amount = string.match(effects, code .. "([+-=])([%d%.]+)")
                        if operator and amount and (not npcSkills or (tonumber(npcSkills[skill]) or 0) < cutoff) then
                            local xp = tonumber(amount) or 0
                            if operator == "-" then xp = -xp end
                            if xp > 0 then pcall(LivingWorldNPC.addNpcSkillXp, sid, skill, xp * 50) end
                        end
                    end
                end
            end
            data.nextTuneAt = gameTime + (1 / 60)
        end,
        onStop = function(_, state)
            if state then state.watchTvData = nil end
        end
    },
    cook = {
        condition = function(char, _, params)
            return findNearestCookPlan(char, params.searchRadius)
        end,
        onStart = function(char, state)
            state.cookData = {
                nextXpAtMs = nowMs() + 1500,
                totalXp = 0
            }
        end,
        onUpdate = function(char, state, _, target)
            local sid = getCharSurvivorId(char)
            local obj = (type(target) == "table" and target.object) or target
            if not obj or obj == true then
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            local objValid = true
            pcall(function()
                if type(obj.getObjectIndex) == "function" and obj:getObjectIndex() < 0 then
                    objValid = false
                end
            end)
            if not objValid then
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            pcall(function()
                if type(char.faceThisObject) == "function" then
                    char:faceThisObject(obj)
                elseif obj.getSquare and type(char.faceLocation) == "function" then
                    local sq = obj:getSquare()
                    if sq then char:faceLocation(sq:getX() + 0.5, sq:getY() + 0.5) end
                end
            end)
            local now = nowMs()
            local cd = state.cookData
            if not cd then
                cd = { nextXpAtMs = now + 1500, totalXp = 0 }
                state.cookData = cd
            end
            if now >= (cd.nextXpAtMs or 0) then
                cd.nextXpAtMs = now + 1500
                if sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    pcall(LivingWorldNPC.addNpcSkillXp, sid, "Culinaria", 0.5)
                    cd.totalXp = (cd.totalXp or 0) + 0.5
                end
            end
        end,
        onStop = function(char, state)
            if state and state.npcActivityCompleted then
                local sid = getCharSurvivorId(char)
                if sid and type(LivingWorldNPC.addNpcSkillXp) == "function" then
                    pcall(LivingWorldNPC.addNpcSkillXp, sid, "Culinaria", 1.0)
                end
            end
            if state then state.cookData = nil end
        end
    },
    self_treat = {
        condition = function(char, survivor, params)
            if not hasWound(survivor) then return nil, "sem ferimentos para tratar" end
            local bandage = hasItem(char, isCleanBandage) or hasItem(char, hasBandage)
            if bandage then return bandage end
            local clothTarget = findNearestZeroProtectionClothTarget(char, params and params.searchRadius)
            if clothTarget then return clothTarget end
            return nil, "requer atadura, tecido rasgado ou tecido sem prote" .. C_c_cedil .. C_a_tilde .. "o pr" .. C_o_acute .. "ximo"
        end,
        getBumpType = function(_, target, survivor)
            if isSelfTreatClothTarget(target) then
                if target.kind == "world_item" or target.kind == "corpse_item" then
                    return "ALifeSearchLow"
                end
                if target.kind == "container_item" and target.object then
                    return resolveSearchBumpType(target.object)
                end
                return "ALifeSearchMid"
            end
            local wound = survivor and survivor.health and survivor.health.wounds and survivor.health.wounds[1] or nil
            local part = lower(wound and wound.part or "")
            if string.find(part, "cabe", 1, true) or string.find(part, "head", 1, true)
                or string.find(part, "pesco", 1, true) or string.find(part, "neck", 1, true)
                or string.find(part, "rosto", 1, true) or string.find(part, "face", 1, true) then
                return "ALifeHeadDressing"
            end
            if string.find(part, "antebr", 1, true) or string.find(part, "brac", 1, true)
                or string.find(part, "bra" .. C_c_cedil, 1, true) or string.find(part, "arm", 1, true)
                or string.find(part, "mao", 1, true) or string.find(part, "m" .. C_a_tilde .. "o", 1, true)
                or string.find(part, "hand", 1, true) then
                return "ALifeBandageArm"
            end
            if string.find(part, "torso", 1, true) or string.find(part, "peit", 1, true)
                or string.find(part, "chest", 1, true) or string.find(part, "abdom", 1, true)
                or string.find(part, "virilha", 1, true) or string.find(part, "groin", 1, true) then
                return "ALifeBandageBody"
            end
            if part == "" then
                return "ALifeBandageBody"
            end
            return "ALifeBandage"
        end,
        onStart = function(char, state, _, target)
            if isSelfTreatClothTarget(target) then
                state.npcActivityEndsAtMs = (state.npcActivityStartedAtMs or nowMs()) + 2200
                state.npcActivityRipSound = playActivitySound(char, "ClothesRipping")
            else
                state.npcActivityFirstAidSound = playActivitySound(char, "FirstAidApplyBandage")
            end
        end,
        onUpdate = function(char, state, _, target)
            local sid = getCharSurvivorId(char)
            local survivor = sid and LivingSurvivorData and type(LivingSurvivorData.getOrCreateSurvivor) == "function"
                and LivingSurvivorData.getOrCreateSurvivor(sid) or nil
            if survivor and not hasWound(survivor) then
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    disableActivityAndResetAction(sid, "self_treat")
                end
                return
            end
            if isSelfTreatClothTarget(target) and not isClothTargetStillAvailable(char, target) then
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
            end
        end,
        onStop = function(char, state, _, target)
            stopActivitySound(char, state.npcActivityRipSound)
            state.npcActivityRipSound = nil
            stopActivitySound(char, state.npcActivityFirstAidSound)
            state.npcActivityFirstAidSound = nil
            if state.npcActivityCompleted then
                if isSelfTreatClothTarget(target) then
                    local producedBandage = ripZeroProtectionClothTarget(char, getCharSurvivorId(char), target)
                    if producedBandage then
                        state.npcSelfTreatFollowupBandage = producedBandage
                    end
                else
                    applyNpcSelfTreat(char, getCharSurvivorId(char), state, target)
                end
            end
        end
    },
    treat_player = {
        condition = function(char, _, params)
            return findTreatablePlayerTarget(char, params)
        end,
        getBumpType = function()
            return "ALifeSearchMid"
        end,
        onStart = function(char, state)
            state.npcActivityFirstAidSound = playActivitySound(char, "FirstAidApplyBandage")
        end,
        onUpdate = function(char, state, params, target)
            local player = (type(target) == "table" and target.player) or getMainPlayer()
            local sid = getCharSurvivorId(char)
            local anyPlayerWound = player and (findPlayerPartNeedingBandage(player) ~= nil) or false
            if (not player)
                or ((not isPlayerBodyPartNeedingBandage(type(target) == "table" and target.part or nil))
                    and (not anyPlayerWound)) then
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    if not anyPlayerWound then
                        disableActivityAndResetAction(sid, "treat_player")
                    end
                end
                return
            end
            local px, py = nil, nil
            pcall(function() px, py = tonumber(player:getX()), tonumber(player:getY()) end)
            local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
            if px and py then
                local dist = math.sqrt((px - cx)^2 + (py - cy)^2)
                if dist > 2.2 then
                    stopActivitySound(char, state.npcActivityFirstAidSound)
                    state.npcActivityFirstAidSound = nil
                    clearAnimation(char)
                    state.npcActivityPhase = "approach"
                    state.npcActivityApproachStartedAtMs = nowMs()
                    state.npcActivityApproachDeadlineMs = nowMs() + 20000
                    state.npcActivityStartedAtMs = nil
                    state.npcActivityEndsAtMs = nil
                    state.npcActivityBumpType = nil
                    return
                end
                if type(char.faceThisObject) == "function" then
                    pcall(char.faceThisObject, char, player)
                elseif type(char.faceLocation) == "function" then
                    pcall(char.faceLocation, char, px, py)
                end
            end
        end,
        onStop = function(char, state, _, target)
            stopActivitySound(char, state.npcActivityFirstAidSound)
            state.npcActivityFirstAidSound = nil
            if state.npcActivityCompleted then
                applyPlayerBandage(char, getCharSurvivorId(char), target)
            end
        end
    },
    toilet = {
        condition = function(char, _, params)
            return findNearestToiletPlan(char, params.searchRadius)
        end,
        onStart = function(_, state, params)
            local now = nowMs()
            local durationMs = (tonumber(params and params.durationSec) or 15) * 1000
            local firstDelay = math.min(math.max(600, durationMs * 0.35), 900 + math.floor(randomUnitFloat() * 1400))
            state.npcToiletNextFartMs = now + firstDelay
            state.npcActivityToiletSound = nil
        end,
        onUpdate = function(char, state)
            local now = nowMs()
            local nextAt = tonumber(state.npcToiletNextFartMs)
            if not nextAt or now < nextAt then return end
            local ref = playActivitySound(char, "LivingNpcFart")
            if ref ~= nil and tonumber(ref) ~= 0 then
                state.npcActivityToiletSound = ref
            elseif type(getWorld) == "function" then
                pcall(function()
                    local world = getWorld()
                    if world and type(world.getFreeEmitter) == "function" then
                        local em = world:getFreeEmitter(char:getX(), char:getY(), char:getZ())
                        if em and type(em.playSound) == "function" then
                            em:playSound("LivingNpcFart")
                        end
                    end
                end)
                state.npcActivityToiletSound = nil
            end
            local remainingMs = (tonumber(state.npcActivityEndsAtMs) or 0) - now
            if remainingMs >= 2600 then
                state.npcToiletNextFartMs = now + 2600 + math.floor(randomUnitFloat() * 3000)
            else
                state.npcToiletNextFartMs = nil
            end
        end,
        onStop = function(char, state)
            if state then
                if not state.npcActivityCompleted then
                    stopActivitySound(char, state.npcActivityToiletSound)
                end
                state.npcActivityToiletSound = nil
                state.npcToiletNextFartMs = nil
            end
        end
    },
    loot_house = {
        condition = function(char, _, params)
            return scanLootEnvironment(char, params)
        end,
        getBumpType = function()
            return nil
        end,
        onStart = function(char, state, params, target, survivor)
            startLootHouseRequest(char, state, params, target, survivor)
        end,
        onUpdate = function(char, state)
            local sid = getCharSurvivorId(char)
            local ld = state and state.lootHouseData or nil
            if not ld then
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    disableActivityAndResetAction(sid, "loot_house")
                end
                return
            end

            local now = nowMs()
            if ld.phase == "error" then
                if sid and ld.errorMsg and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                    pcall(LivingWorldNPC.sayNpcOverhead, sid, "Loot cancelado: " .. tostring(ld.errorMsg))
                end
                if sid then
                    LivingWorldNPC.stopNpcActivity(sid, state)
                    disableActivityAndResetAction(sid, "loot_house")
                end
                return
            end

            -- Mantem prazo vivo enquanto aguarda Bridge ou caminha entre comodos
            state.npcActivityEndsAtMs = math.max(tonumber(state.npcActivityEndsAtMs) or 0, now + 10000)

            if ld.phase == "waiting_llm" then
                if type(LivingWorldNPC.stopMove) == "function" then
                    pcall(LivingWorldNPC.stopMove, char)
                end
                if type(LivingWorldNPC.maintainHumanPosture) == "function" then
                    pcall(LivingWorldNPC.maintainHumanPosture, char, false, false, false)
                end
                state.npcActivityBumpType = "ALifeSearchMid"

                if now >= (ld.nextThinkMsgAtMs or 0) then
                    ld.nextThinkMsgAtMs = now + 7000
                    if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Decidindo o que levar...")
                    end
                end

                if now >= (ld.nextPollAtMs or 0) then
                    ld.nextPollAtMs = now + 250
                    local resp = nil
                    if LivingBridgeClient and type(LivingBridgeClient.pollLootResponse) == "function" then
                        local okPoll, resPoll, pollError = pcall(function()
                            return LivingBridgeClient.pollLootResponse(ld.requestId)
                        end)
                        if okPoll then
                            if pollError ~= nil then
                                resp = { ok = false, error = pollError }
                            else
                                resp = resPoll
                            end
                        else
                            resp = { ok = false, error = resPoll }
                        end
                    end
                    if type(resp) == "table" then
                        if resp.ok == false then
                            local errMsg = tostring(resp.error or "erro no planejamento de loot")
                            if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                                pcall(LivingWorldNPC.sayNpcOverhead, sid, "Loot cancelado: " .. errMsg)
                            end
                            if sid then
                                LivingWorldNPC.stopNpcActivity(sid, state)
                                disableActivityAndResetAction(sid, "loot_house")
                            end
                            return
                        elseif resp.ok == true then
                            ld.dropQueue = type(resp.dropIds) == "table" and resp.dropIds or {}
                            ld.takeQueue = type(resp.takeIds) == "table" and resp.takeIds or {}
                            ld.dropIndex = 1
                            ld.takeIndex = 1
                            ld.currentTakeApproach = nil
                            ld.pickupBumpUntilMs = 0
                            ld.phase = "executing"
                            state.npcActivityBumpType = nil
                            clearAnimation(char)
                            return
                        end
                    end
                end

                if now >= (ld.llmTimeoutAtMs or 0) then
                    if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                        pcall(LivingWorldNPC.sayNpcOverhead, sid, "Loot cancelado: tempo esgotado com Bridge")
                    end
                    if sid then
                        LivingWorldNPC.stopNpcActivity(sid, state)
                        disableActivityAndResetAction(sid, "loot_house")
                    end
                    return
                end
                return
            end

            -- Phase == "executing"
            if (ld.dropIndex or 1) <= #(ld.dropQueue or {}) then
                local droppedAny = false
                while (ld.dropIndex or 1) <= #ld.dropQueue do
                    local dropId = tonumber(ld.dropQueue[ld.dropIndex])
                    ld.dropIndex = ld.dropIndex + 1
                    local ref = dropId and ld.itemRefs and ld.itemRefs[dropId] or nil
                    if dropLootInventoryItemRef(char, ref) then
                        ld.droppedCount = (ld.droppedCount or 0) + 1
                        droppedAny = true
                    end
                end
                if droppedAny then
                    if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                        pcall(LivingWorldNPC.syncWornClothesFromInventory, char, false)
                    end
                    if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                        pcall(LivingWorldNPC.saveNpcInventory, char, sid)
                    end
                end
            end

            if (ld.pickupBumpUntilMs or 0) > 0 then
                if now < ld.pickupBumpUntilMs then
                    if type(LivingWorldNPC.stopMove) == "function" then
                        pcall(LivingWorldNPC.stopMove, char)
                    end
                    return
                end
                ld.pickupBumpUntilMs = 0
                state.npcActivityBumpType = nil
                clearAnimation(char)
            end

            while (ld.takeIndex or 1) <= #(ld.takeQueue or {}) do
                local takeId = tonumber(ld.takeQueue[ld.takeIndex])
                local ref = takeId and ld.itemRefs and ld.itemRefs[takeId] or nil
                if not isLootItemRefAvailable(char, ref) then
                    ld.takeIndex = ld.takeIndex + 1
                    ld.currentTakeApproach = nil
                else
                    local capInfo = (sid and type(LivingWorldNPC.calculateNpcMaxCarry) == "function")
                        and LivingWorldNPC.calculateNpcMaxCarry(char, sid) or nil
                    local hardMax = (capInfo and (tonumber(capInfo.overloadCarry) or (tonumber(capInfo.maxCarry) or 13) * 1.5)) or 19.5
                    local curW = (type(LivingWorldNPC.getNpcCarryWeight) == "function" and tonumber(LivingWorldNPC.getNpcCarryWeight(char))) or 0
                    local itemW = getLootItemWeight(ref.item)
                    if (curW + itemW) > (hardMax + 0.15) then
                        ld.takeIndex = ld.takeIndex + 1
                        ld.currentTakeApproach = nil
                    else
                        local ap = ld.currentTakeApproach
                        if not ap then
                            ap = resolveLootTakeApproach(char, ref, now)
                            ld.currentTakeApproach = ap
                        end
                        local cx = tonumber(char:getX()) or 0
                        local cy = tonumber(char:getY()) or 0
                        local cz = tonumber(char:getZ()) or 0
                        local sameFloor = math.abs((tonumber(ref.z) or 0) - cz) <= 0.75
                        local distToItem = math.sqrt(((tonumber(ref.x) or cx) - cx)^2 + ((tonumber(ref.y) or cy) - cy)^2)
                        local distToAp = math.sqrt((ap.x - cx)^2 + (ap.y - cy)^2)

                        if sameFloor and (distToItem <= 1.85 or distToAp <= 0.65) then
                            if type(LivingWorldNPC.stopMove) == "function" then
                                pcall(LivingWorldNPC.stopMove, char)
                            end
                            pcall(function()
                                if ref.object and type(char.faceThisObject) == "function" then
                                    char:faceThisObject(ref.object)
                                elseif type(char.faceLocation) == "function" then
                                    char:faceLocation(ref.x, ref.y)
                                end
                            end)
                            if takeLootWorldItemRef(char, ref) then
                                ld.takenCount = (ld.takenCount or 0) + 1
                                if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                                    pcall(LivingWorldNPC.syncWornClothesFromInventory, char, false)
                                end
                                if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                                    pcall(LivingWorldNPC.saveNpcInventory, char, sid)
                                end
                                local bump = "ALifeSearchMid"
                                if ref.sourceKind == "world_item" or ref.sourceKind == "corpse_item" then
                                    bump = "ALifeSearchLow"
                                elseif ref.sourceKind == "container_item" and ref.object then
                                    bump = resolveSearchBumpType(ref.object)
                                end
                                state.npcActivityBumpType = bump
                                ld.pickupBumpUntilMs = now + 650
                                playActivitySound(char, "PutItemInBag")
                                ld.takeIndex = ld.takeIndex + 1
                                ld.currentTakeApproach = nil
                                return
                            else
                                ld.takeIndex = ld.takeIndex + 1
                                ld.currentTakeApproach = nil
                            end
                        else
                            if now >= (ap.deadlineMs or 0) then
                                ld.takeIndex = ld.takeIndex + 1
                                ld.currentTakeApproach = nil
                            else
                                state.npcActivityBumpType = nil
                                if type(LivingWorldNPC.tryOpenDoorAhead) == "function" then
                                    pcall(LivingWorldNPC.tryOpenDoorAhead, char, ap.x, ap.y, true)
                                end
                                local moveOk = true
                                if type(LivingWorldNPC.issueMove) == "function" then
                                    local okMove, resMove = pcall(LivingWorldNPC.issueMove, char, ap.x, ap.y, ap.z, false, false)
                                    if okMove then moveOk = (resMove ~= false) end
                                end
                                if type(LivingWorldNPC.maintainHumanPosture) == "function" then
                                    pcall(LivingWorldNPC.maintainHumanPosture, char, true, false, false)
                                end
                                if not moveOk then
                                    ap.blockedSinceMs = ap.blockedSinceMs or now
                                    if (now - ap.blockedSinceMs) >= 4000 then
                                        ld.takeIndex = ld.takeIndex + 1
                                        ld.currentTakeApproach = nil
                                    else
                                        return
                                    end
                                else
                                    ap.blockedSinceMs = nil
                                    return
                                end
                            end
                        end
                    end
                end
            end

            -- Concluiu todas as filas (drop + take)
            if type(LivingWorldNPC.syncWornClothesFromInventory) == "function" then
                pcall(LivingWorldNPC.syncWornClothesFromInventory, char, false)
            end
            if sid and type(LivingWorldNPC.saveNpcInventory) == "function" then
                pcall(LivingWorldNPC.saveNpcInventory, char, sid)
            end
            if sid and type(LivingWorldNPC.sayNpcOverhead) == "function" then
                local summary = string.format("Loot concluido: +%d / -%d itens", tonumber(ld.takenCount) or 0, tonumber(ld.droppedCount) or 0)
                pcall(LivingWorldNPC.sayNpcOverhead, sid, summary)
            end
            if sid then
                LivingWorldNPC.stopNpcActivity(sid, state)
                disableActivityAndResetAction(sid, "loot_house")
            end
        end,
        onStop = function(_, state)
            if state then
                state.lootHouseData = nil
            end
            if LivingBridgeClient and type(LivingBridgeClient.clearLootIpc) == "function" then
                pcall(LivingBridgeClient.clearLootIpc)
            end
        end
    },
    transfer_items = {
        condition = function(char)
            local item = hasItem(char, function() return true end)
            if not item then return nil, "invent" .. C_a_acute .. "rio vazio" end
            return item
        end,
        onStart = function(char, state, _, target) equipActivityItem(char, state, target) end
    }
}

Activities.definitions = {}
Activities.definitionsById = {}
Activities.definitionIndexById = {}
function LivingWorldNPC.registerNpcActivity(definition)
    if type(definition) ~= "table" or type(definition.id) ~= "string" or definition.id == "" then
        return false
    end
    if type(definition.label) ~= "string" or definition.label == "" then return false end
    if type(definition.defaultParams) ~= "table" then definition.defaultParams = { durationSec = 12 } end
    local index = Activities.definitionIndexById[definition.id]
    if not index then
        table.insert(Activities.definitions, definition)
        index = #Activities.definitions
        Activities.definitionIndexById[definition.id] = index
    else
        Activities.definitions[index] = definition
    end
    Activities.definitionsById[definition.id] = definition
    return true
end

for _, definition in ipairs(definitions) do
    local behavior = activityBehaviors[definition.id]
    if behavior then
        for key, value in pairs(behavior) do definition[key] = value end
    end
    LivingWorldNPC.registerNpcActivity(definition)
end

function LivingWorldNPC.getNpcActivityDefinitions()
    return Activities.definitions
end

function LivingWorldNPC.getNpcActivityConfig(survivorId, activityId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not survivor then return nil end
    return getConfig(survivor, activityId)
end

local CONDITION_NOTIFY_COOLDOWN_MS = 10000

local function clearConditionReason(state, activityId)
    if not state or not activityId then return end
    if type(state.npcActivityReasons) == "table" then
        state.npcActivityReasons[activityId] = nil
    end
    if type(state.npcActivityLastNotifiedReason) == "table" then
        state.npcActivityLastNotifiedReason[activityId] = nil
    end
end

disableActivityAndResetAction = function(survivorId, activityId)
    if not survivorId then return end
    local survivor = LivingSurvivorData and type(LivingSurvivorData.getOrCreateSurvivor) == "function"
        and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local state = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if survivor and activityId then
        local cfg = getConfig(survivor, activityId)
        if cfg then
            cfg.enabled = false
            if type(LivingSurvivorData.syncToSave) == "function" then
                pcall(LivingSurvivorData.syncToSave, survivor)
            end
        end
    end
    if state then
        if activityId then
            clearConditionReason(state, activityId)
            if type(state.npcActivityConditionNotifyAtMs) == "table" then
                state.npcActivityConditionNotifyAtMs[activityId] = nil
            end
        end
        if state.mode == "activity" then
            state.mode = "normal"
        end
    end
    if type(LivingWorldNPC.setNpcAction) == "function" then
        pcall(LivingWorldNPC.setNpcAction, survivorId, "none", { silent = true })
    end
    refreshNpcDetailsUi(survivorId)
end

local function notifyConditionUnmet(survivorId, state, definition, reason, forceNow)
    if not survivorId or not definition then return end
    local cleanReason = tostring(reason or ("condi" .. C_c_cedil .. C_a_tilde .. "o indispon" .. C_i_acute .. "vel"))
    if state then
        state.npcActivityReasons = state.npcActivityReasons or {}
        state.npcActivityReasons[definition.id] = cleanReason
        state.npcActivityConditionNotifyAtMs = state.npcActivityConditionNotifyAtMs or {}
        state.npcActivityLastNotifiedReason = state.npcActivityLastNotifiedReason or {}
    end
    local now = nowMs()
    local nextAt = (state and tonumber(state.npcActivityConditionNotifyAtMs[definition.id])) or 0
    local prevReason = state and state.npcActivityLastNotifiedReason[definition.id] or nil
    if forceNow == true or now >= nextAt or prevReason ~= cleanReason then
        if state then
            state.npcActivityConditionNotifyAtMs[definition.id] = now + CONDITION_NOTIFY_COOLDOWN_MS
            state.npcActivityLastNotifiedReason[definition.id] = cleanReason
        end
        if type(LivingWorldNPC.sayNpcOverhead) == "function" then
            local msg = tostring(definition.label or definition.id) .. ": " .. cleanReason .. "."
            LivingWorldNPC.sayNpcOverhead(survivorId, msg)
        end
    end
end

function LivingWorldNPC.setNpcActivityEnabled(survivorId, activityId, enabled)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local config = survivor and getConfig(survivor, activityId) or nil
    if not config then return false end
    local flag = (enabled == true)
    if flag and type(LivingWorldNPC.clearOtherNpcActions) == "function" then
        LivingWorldNPC.clearOtherNpcActions(survivorId, "activity", activityId)
    end
    config.enabled = flag
    LivingSurvivorData.syncToSave(survivor)
    local state = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if state then
        if not flag then
            clearConditionReason(state, activityId)
            if type(state.npcActivityConditionNotifyAtMs) == "table" then
                state.npcActivityConditionNotifyAtMs[activityId] = nil
            end
            if state.npcActivityId == activityId then
                LivingWorldNPC.stopNpcActivity(survivorId, state)
            end
        else
            if type(state.npcActivityCooldowns) == "table" then
                state.npcActivityCooldowns[activityId] = nil
            end
            clearConditionReason(state, activityId)
            local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
            local definition = Activities.definitionsById[activityId]
            if char and not char:isDead() and definition then
                local target, reason = activityCondition(definition, char, survivor, config.params)
                if not target then
                    notifyConditionUnmet(survivorId, state, definition, reason, true)
                end
            end
        end
    end
    if LivingNpcDetailsUI and type(LivingNpcDetailsUI.refreshIfOpen) == "function" then
        LivingNpcDetailsUI.refreshIfOpen(survivorId)
    end
    return true
end

function LivingWorldNPC.setNpcActivityParams(survivorId, activityId, values)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local config = survivor and getConfig(survivor, activityId) or nil
    local definition = Activities.definitionsById[activityId]
    if not config or not definition or type(values) ~= "table" then return false end
    for key, defaultValue in pairs(definition.defaultParams) do
        if values[key] ~= nil then
            if type(defaultValue) == "number" then
                local value = tonumber(values[key])
                if value then config.params[key] = value end
            elseif type(defaultValue) == "string" then
                config.params[key] = tostring(values[key])
            end
        end
    end
    config.params = copyParams(config.params, definition.defaultParams)
    config.params.durationSec = math.max(3, math.min(300, tonumber(config.params.durationSec) or 12))
    local maxSearchRadius = (definition.id == "scavenge") and 80 or 30
    config.params.searchRadius = math.max(0, math.min(maxSearchRadius, tonumber(config.params.searchRadius) or 0))
    if definition.id == "scavenge" then
        local validFocus = false
        local requested = tostring(config.params.focusCategory or "None")
        for _, fEntry in ipairs(FORAGE_FOCUS_LABELS) do
            if fEntry.id == requested then
                validFocus = true
                break
            end
        end
        config.params.focusCategory = validFocus and requested or "None"
    end
    local exerciseType = string.lower(tostring(config.params.exerciseType or "squats"))
    local validExerciseTypes = { squats = true, pushups = true, situp = true, burpees = true }
    if not validExerciseTypes[exerciseType] then exerciseType = "squats" end
    if definition.id == "exercise" then config.params.exerciseType = exerciseType end
    if definition.id == "dance" then
        local danceType = string.lower(tostring(config.params.danceType or "hiphop"))
        local validDanceTypes = {
            hiphop = true, gangnam = true, thriller = true, snake = true,
            headspin = true, breakdance_freeze = true, twerk = true,
            breakdance_1990 = true, flair = true, flying_kick = true, hurricane_kick = true
        }
        config.params.danceType = validDanceTypes[danceType] and danceType or "hiphop"
    end
    LivingSurvivorData.syncToSave(survivor)
    return true
end

function LivingWorldNPC.hasEnabledNpcActivity(survivorId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    if not survivor then return false end
    for _, definition in ipairs(definitions) do
        local config = getConfig(survivor, definition.id)
        if config and config.enabled then return true end
    end
    return false
end

clearAnimation = function(char)
    if not char then return end
    stopBumpAnimation(char)
    pcall(function()
        char:setVariable("ExerciseEnded", true)
        char:setVariable("FishingFinished", true)
        if char.clearVariable then
            char:clearVariable("FishingStage")
            char:clearVariable("ExerciseType")
            char:clearVariable("ExerciseStarted")
        end
        if char.resetEquippedHandsModels then char:resetEquippedHandsModels() end
    end)
end

function LivingWorldNPC.stopNpcActivity(survivorId, state)
    state = state or (LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId])
    if not state then return false end
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    if char then
        local definition = Activities.definitionsById[state.npcActivityId]
        if definition and type(definition.onStop) == "function" then
            pcall(definition.onStop, char, state, state.npcActivityParams, state.npcActivityTarget)
        end
        if ActorLib and type(ActorLib.cancelMove) == "function" then
            pcall(ActorLib.cancelMove, char)
        end
        clearAnimation(char)
        if state.npcActivityHandCaptured then
            pcall(function()
                if type(char.setPrimaryHandItem) == "function" then
                    char:setPrimaryHandItem(state.npcActivityPreviousPrimaryHandItem)
                end
                if type(char.setSecondaryHandItem) == "function" then
                    char:setSecondaryHandItem(state.npcActivityPreviousSecondaryHandItem)
                end
                if char.resetEquippedHandsModels then char:resetEquippedHandsModels() end
            end)
        end
        if state.npcActivityConsumptionModelCaptured then
            pcall(function()
                setCharacterHandModelOverride(char, "overridePrimaryHandModel", state.npcActivityOriginalOverridePrimary)
                setCharacterHandModelOverride(char, "overrideSecondaryHandModel", state.npcActivityOriginalOverrideSecondary)
                if type(char.setHideWeaponModel) == "function" then
                    char:setHideWeaponModel(state.npcActivityPreviousHideWeaponModel == true)
                end
                if type(char.setHideEquippedHandL) == "function" then
                    char:setHideEquippedHandL(state.npcActivityPreviousHideHandL == true)
                end
                if type(char.setHideEquippedHandR) == "function" then
                    char:setHideEquippedHandR(state.npcActivityPreviousHideHandR == true)
                end
                if type(char.clearVariable) == "function" then
                    char:clearVariable("FoodType")
                else
                    char:setVariable("FoodType", "")
                end
                if type(char.resetEquippedHandsModels) == "function" then
                    char:resetEquippedHandsModels()
                elseif type(char.resetModelNextFrame) == "function" then
                    char:resetModelNextFrame()
                end
            end)
        end
        if ActorLib and type(ActorLib.clearPoseLock) == "function" then
            pcall(ActorLib.clearPoseLock, char)
        end
    end
    state.npcActivityId = nil
    state.npcActivityPhase = nil
    state.npcActivityApproachStartedAtMs = nil
    state.npcActivityApproachDeadlineMs = nil
    state.npcActivityFaceDeadlineMs = nil
    state.npcActivityStartedAtMs = nil
    state.npcActivityEndsAtMs = nil
    state.npcActivityTarget = nil
    state.npcActivityParams = nil
    state.npcActivitySeatPlan = nil
    state.npcActivityBumpType = nil
    state.npcActivityPreviousPrimaryHandItem = nil
    state.npcActivityPreviousSecondaryHandItem = nil
    state.npcActivityHandCaptured = nil
    state.npcActivityOriginalOverridePrimary = nil
    state.npcActivityOriginalOverrideSecondary = nil
    state.npcActivityPreviousHideWeaponModel = nil
    state.npcActivityPreviousHideHandL = nil
    state.npcActivityPreviousHideHandR = nil
    state.npcActivityConsumptionModelCaptured = nil
    state.npcActivityConsumptionModel = nil
    state.npcActivityRestCleared = nil
    if not state.npcActivityCompleted then
        state.npcSelfTreatFollowupBandage = nil
    end
    state.npcActivityCompleted = nil
    state.npcActivityFirstAidSound = nil
    state.npcActivityRipSound = nil
    state.npcActivityToiletSound = nil
    state.npcToiletNextFartMs = nil
    state.cookData = nil
    state.lootHouseData = nil
    return true
end

local function clearRestForActivity(char, state)
    if state.npcActivityRestCleared then return end
    if type(LivingWorldNPC.clearNpcRestState) == "function" then
        pcall(LivingWorldNPC.clearNpcRestState, state, char)
    end
    state.npcActivityRestCleared = true
end

local function getApproachPosition(char, target, definition)
    if target == nil or target == true then return nil end
    local plan = (type(target) == "table") and (target.seatPlan or target.approachPlan) or nil
    if plan then
        local x, y, z = tonumber(plan.approachX), tonumber(plan.approachY), tonumber(plan.approachZ)
        if x and y and z then
            local dx, dy = x - (tonumber(char:getX()) or 0), y - (tonumber(char:getY()) or 0)
            return x, y, z, math.sqrt(dx * dx + dy * dy)
        end
    end
    local playerObj = (type(target) == "table" and target.player) or nil
    if playerObj then
        local px, py, pz = nil, nil, nil
        pcall(function()
            px, py, pz = tonumber(playerObj:getX()), tonumber(playerObj:getY()), tonumber(playerObj:getZ())
        end)
        if px and py and pz then
            local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
            local dx, dy = px - cx, py - cy
            local distance = math.sqrt(dx * dx + dy * dy)
            if distance <= 1.35 then
                return nil, nil, nil, distance
            end
            local standOff = math.min(0.95, math.max(0.75, distance * 0.4))
            local scale = math.max(0, (distance - standOff) / distance)
            return cx + dx * scale, cy + dy * scale, pz, distance
        end
    end
    local square = nil
    pcall(function()
        if target.getSquare then
            square = target:getSquare()
        elseif target.getX and target.getY and target.getZ then
            square = target
        end
    end)
    if not square then return nil end
    local tx, ty, tz = nil, nil, nil
    pcall(function() tx, ty, tz = square:getX() + 0.5, square:getY() + 0.5, square:getZ() end)
    if tx == nil then return nil end
    local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
    local dx, dy = tx - cx, ty - cy
    local distance = math.sqrt(dx * dx + dy * dy)
    local targetKind = tostring(definition and definition.targetKind or "")
    if targetKind == "water" or targetKind == "tree" then
        if distance <= 1.55 then
            return nil, nil, nil, distance
        end
        local adjSq = findBestAdjacentStandable(char, square:getX(), square:getY(), tz, targetKind == "water")
        if adjSq then
            local ax, ay = adjSq:getX() + 0.5, adjSq:getY() + 0.5
            local dToAdj = math.sqrt((ax - cx)^2 + (ay - cy)^2)
            if dToAdj <= 0.65 then
                return nil, nil, nil, dToAdj
            end
            return ax, ay, tz, distance
        end
    end
    if distance <= 1.5 then return nil, nil, nil, distance end
    local scale = math.max(0, (distance - 1.1) / distance)
    return cx + dx * scale, cy + dy * scale, tz, distance
end

local function isLockedApproachTargetValid(char, target)
    if type(target) ~= "table" then return false end
    if isSelfTreatClothTarget(target) then
        if not isClothTargetStillAvailable(char, target) then return false end
        local plan = target.approachPlan
        if not plan then return target.kind == "rip_inventory" end
        local apSq = plan.approachSq
        if apSq and ActorLib and type(ActorLib.isSquareWalkable) == "function" and not ActorLib.isSquareWalkable(apSq) then
            return false
        end
        return true
    end
    if not target.object then return false end
    local plan = target.seatPlan or target.approachPlan
    if not plan then return false end
    local obj = target.object
    local valid = false
    pcall(function()
        local idxOk = (type(obj.getObjectIndex) ~= "function") or (obj:getObjectIndex() >= 0)
        if not idxOk then return end
        if target.seatPlan then
            local occupied = (type(obj.isFurnitureOccupied) == "function") and (obj:isFurnitureOccupied(char) == true)
            if occupied then return end
        end
        local apSq = plan.approachSq
        if apSq and ActorLib and type(ActorLib.isSquareWalkable) == "function" and not ActorLib.isSquareWalkable(apSq) then
            return
        end
        valid = true
    end)
    return valid
end

local function approachActivityTarget(char, survivorId, state, definition, target)
    clearRestForActivity(char, state)
    if ActorLib and type(ActorLib.isPoseLocked) == "function" and ActorLib.isPoseLocked(char)
        and type(ActorLib.clearPoseLock) == "function" then
        pcall(ActorLib.clearPoseLock, char)
    end
    local hasExplicitPlan = (type(target) == "table" and (target.seatPlan ~= nil or target.approachPlan ~= nil))
    local tightApproach = (type(target) == "table" and type(target.approachPlan) == "table" and target.approachPlan.tightArrival == true)
    local arrivalRadius = (type(target) == "table" and target.seatPlan ~= nil) and 0.70 or (tightApproach and 0.22 or 0.55)
    local x, y, z, distance = getApproachPosition(char, target, definition)
    local dToApproach = (x and y)
        and math.sqrt((x - (tonumber(char:getX()) or 0))^2 + (y - (tonumber(char:getY()) or 0))^2)
        or 0
    local arrived = (not x or not y or not z)
        or (hasExplicitPlan and dToApproach <= arrivalRadius)
        or ((not hasExplicitPlan) and ((tonumber(distance) or 0) <= 1.5 or dToApproach <= 0.65))
    if arrived then
        if LivingWorldNPC.stopMove then pcall(LivingWorldNPC.stopMove, char) end
        state.npcActivityId = nil
        state.npcActivityPhase = nil
        state.npcActivityApproachStartedAtMs = nil
        state.npcActivityApproachDeadlineMs = nil
        state.npcActivityTarget = nil
        return false
    end
    if tightApproach and type(char.getModData) == "function" then
        local md = char:getModData()
        if md then md.livingTightApproachUntilMs = nowMs() + 500 end
    end
    if state.npcActivityId ~= definition.id or state.npcActivityPhase ~= "approach" then
        state.npcActivityId = definition.id
        state.npcActivityPhase = "approach"
        state.npcActivityTarget = target
        state.npcActivityApproachStartedAtMs = nowMs()
        state.npcActivityApproachDeadlineMs = nowMs() + 30000
    end
    state.mode = "activity"
    if type(LivingWorldNPC.updatePendingCloseDoors) == "function" then
        local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer() or nil)
        pcall(LivingWorldNPC.updatePendingCloseDoors, char, p)
    end
    if type(LivingWorldNPC.tryOpenDoorAhead) == "function" then
        pcall(LivingWorldNPC.tryOpenDoorAhead, char, x, y, true)
    end
    local moveOk = true
    if type(LivingWorldNPC.issueMove) == "function" then
        local okCall, res = pcall(LivingWorldNPC.issueMove, char, x, y, z, false)
        if okCall then moveOk = (res ~= false) end
    end
    local targetKind = tostring(definition and definition.targetKind or "")
    local curSq = currentSquare(char)
    local ap = (type(target) == "table" and target.approachPlan) or nil
    if not moveOk and (
        ((targetKind == "water" or targetKind == "tree") and dToApproach <= 1.25)
        or (tightApproach and ((ap and ap.approachSq and curSq == ap.approachSq) or dToApproach <= 0.45))
    ) then
        if LivingWorldNPC.stopMove then pcall(LivingWorldNPC.stopMove, char) end
        state.npcActivityId = nil
        state.npcActivityPhase = nil
        state.npcActivityApproachStartedAtMs = nil
        state.npcActivityApproachDeadlineMs = nil
        state.npcActivityTarget = nil
        return false
    end
    return true
end

local function resolveTargetFaceInfo(target, definition)
    if not target or target == true then return nil, false, false end
    local faceTarget = target
    local isMoving = false
    if type(target) == "table" then
        isMoving = (target.player ~= nil)
        faceTarget = target.player or target.object or target.deadBody or target.worldObject or target.square or target
    end
    if not faceTarget or faceTarget == true then return nil, false, false end
    local isWorldObject = false
    if type(instanceof) == "function" then
        local ok, result = pcall(function()
            return instanceof(faceTarget, "IsoObject") == true
                or instanceof(faceTarget, "IsoStove") == true
                or instanceof(faceTarget, "IsoBarbecue") == true
        end)
        isWorldObject = ok and result == true
    end
    if not isWorldObject then
        local targetKind = tostring(definition and definition.targetKind or "")
        local hasSquareMethod = false
        pcall(function() hasSquareMethod = type(faceTarget.getSquare) == "function" end)
        isWorldObject = targetKind ~= "inventory" and targetKind ~= "bandage" and hasSquareMethod
    end
    return faceTarget, isWorldObject, isMoving
end

local function getTargetFaceCoords(faceTarget, isMoving)
    if not faceTarget or faceTarget == true then return nil, nil end
    local fx, fy = nil, nil
    pcall(function()
        if type(faceTarget.getFacingPosition) == "function" and Vector2 and type(Vector2.new) == "function" then
            local pos = faceTarget:getFacingPosition(Vector2.new())
            if pos and pos.x and pos.y then
                fx, fy = tonumber(pos.x), tonumber(pos.y)
            end
        end
        if (fx == nil or fy == nil) and faceTarget.getSquare then
            local sq = faceTarget:getSquare()
            if sq then
                fx = tonumber(sq:getX()) + 0.5
                fy = tonumber(sq:getY()) + 0.5
            end
        end
        if (fx == nil or fy == nil) and faceTarget.getX and faceTarget.getY then
            fx = tonumber(faceTarget:getX())
            fy = tonumber(faceTarget:getY())
            if fx and fy and (not isMoving) and fx == math.floor(fx) and fy == math.floor(fy) then
                fx = fx + 0.5
                fy = fy + 0.5
            end
        end
    end)
    return fx, fy
end

local function faceActivityTarget(char, target, definition, snapImmediate)
    if not char or (definition and definition.requiresSeat) then return end
    local faceTarget, isWorldObject, isMoving = resolveTargetFaceInfo(target, definition)
    if not faceTarget then return end
    local fx, fy = getTargetFaceCoords(faceTarget, isMoving)
    local cx, cy = tonumber(char:getX()) or 0, tonumber(char:getY()) or 0
    local dx = (fx ~= nil) and (fx - cx) or 0
    local dy = (fy ~= nil) and (fy - cy) or 0

    local faced = false
    if isWorldObject and type(char.faceThisObject) == "function" then
        faced = pcall(char.faceThisObject, char, faceTarget)
    end
    if not faced and fx ~= nil and fy ~= nil then
        if type(char.faceLocationF) == "function" then
            pcall(char.faceLocationF, char, fx, fy)
        elseif type(char.faceLocation) == "function" then
            pcall(char.faceLocation, char, fx, fy)
        end
    end

    if snapImmediate then
        pcall(function()
            local snapDx = (type(char.getForwardDirectionX) == "function" and tonumber(char:getForwardDirectionX())) or dx
            local snapDy = (type(char.getForwardDirectionY) == "function" and tonumber(char:getForwardDirectionY())) or dy
            if (snapDx * snapDx + snapDy * snapDy) <= 0.0001 then
                snapDx, snapDy = dx, dy
            end
            if (snapDx * snapDx + snapDy * snapDy) > 0.0001 and type(char.setTargetAndCurrentDirection) == "function" then
                -- IsoGameCharacter:setTargetAndCurrentDirection snaps AnimationPlayer angle in Java
                -- (AnimationPlayer itself is not exposed to Lua/Kahlua).
                char:setTargetAndCurrentDirection(snapDx, snapDy)
            end
        end)
    end
end

local function isCharFacingActivityTarget(char, target, definition)
    local faceTarget, isWorldObject, isMoving = resolveTargetFaceInfo(target, definition)
    if not faceTarget then return true end
    local facingLogic = true
    if isWorldObject and type(char.isFacingObject) == "function" then
        local ok, res = pcall(char.isFacingObject, char, faceTarget, 0.88)
        if ok then facingLogic = (res == true) end
    else
        local fx, fy = getTargetFaceCoords(faceTarget, isMoving)
        if fx ~= nil and fy ~= nil and type(char.isFacingLocation) == "function" then
            local ok, res = pcall(char.isFacingLocation, char, fx, fy, 0.88)
            if ok then facingLogic = (res == true) end
        end
    end
    if not facingLogic then return false end

    local animAligned = true
    pcall(function()
        if type(char.getAnimAngleRadians) == "function" and type(char.getDirectionAngleRadians) == "function" then
            local angle = tonumber(char:getAnimAngleRadians())
            local targetAngle = tonumber(char:getDirectionAngleRadians())
            if angle and targetAngle then
                local diff = (targetAngle - angle + math.pi) % (2 * math.pi) - math.pi
                if math.abs(diff) > 0.16 then
                    animAligned = false
                end
            end
        end
    end)
    return animAligned
end

local function settleTightApproachPosition(char, target)
    local ap = (type(target) == "table" and target.approachPlan) or nil
    if ap and ap.tightArrival and ap.approachX and ap.approachY and ap.approachZ then
        local curSq = currentSquare(char)
        if curSq and ap.approachSq and curSq == ap.approachSq and ActorLib and type(ActorLib.setPositionImmediate) == "function" then
            pcall(ActorLib.setPositionImmediate, char, ap.approachX, ap.approachY, ap.approachZ)
        end
    end
end

equipActivityItem = function(char, state, item)
    if not char or not item or type(char.setPrimaryHandItem) ~= "function" then return end
    local inv = type(char.getInventory) == "function" and char:getInventory() or nil
    pcall(function()
        local itemContainer = type(item.getContainer) == "function" and item:getContainer() or nil
        if inv and itemContainer and itemContainer ~= inv then
            if type(itemContainer.Remove) == "function" then itemContainer:Remove(item) end
            if type(inv.AddItem) == "function" then inv:AddItem(item) end
        end
    end)
    local isTwoHand = false
    pcall(function()
        isTwoHand = (type(item.isTwoHandWeapon) == "function" and item:isTwoHandWeapon() == true)
            or (type(item.isRequiresEquippedBothHands) == "function" and item:isRequiresEquippedBothHands() == true)
    end)
    local currentPrimary = nil
    local currentSecondary = nil
    pcall(function()
        currentPrimary = char:getPrimaryHandItem()
        if type(char.getSecondaryHandItem) == "function" then
            currentSecondary = char:getSecondaryHandItem()
        end
    end)
    local wantSecondary = isTwoHand and item or nil
    local isConsumption = state.npcActivityId == "eat" or state.npcActivityId == "drink"
    if isConsumption then captureConsumptionItemVisualState(char, state) end
    if not state.npcActivityHandCaptured and (isConsumption or currentPrimary ~= item or currentSecondary ~= wantSecondary) then
        state.npcActivityPreviousPrimaryHandItem = currentPrimary
        state.npcActivityPreviousSecondaryHandItem = currentSecondary
        state.npcActivityHandCaptured = true
    end
    if currentPrimary ~= item or currentSecondary ~= wantSecondary then
        pcall(function()
            if type(char.setHideEquippedHandL) == "function" then char:setHideEquippedHandL(false) end
            if type(char.setHideEquippedHandR) == "function" then char:setHideEquippedHandR(false) end
            if type(char.setHideWeaponModel) == "function" then char:setHideWeaponModel(false) end
            char:setPrimaryHandItem(item)
            if type(char.setSecondaryHandItem) == "function" then
                char:setSecondaryHandItem(wantSecondary)
            end
            if char.resetEquippedHandsModels then
                char:resetEquippedHandsModels()
            elseif char.resetModelNextFrame then
                char:resetModelNextFrame()
            end
        end)
    end
    applyConsumptionItemModel(char, state, item)
end

local function beginActivity(char, survivorId, survivor, state, definition, params, target)
    clearRestForActivity(char, state)
    if ActorLib and type(ActorLib.clearPoseLock) == "function" then
        pcall(ActorLib.clearPoseLock, char)
    end
    if definition.requiresSeat then
        local seatPlan = target and target.seatPlan or nil
        if not seatPlan or not ActorLib or type(ActorLib.enterFurnitureSit) ~= "function" then return false end
        if not ActorLib.enterFurnitureSit(char, seatPlan) then return false end
        state.npcActivitySeatPlan = seatPlan
    else
        state.npcActivitySeatPlan = nil
        if type(LivingWorldNPC.stopMove) == "function" then
            pcall(LivingWorldNPC.stopMove, char)
        elseif ActorLib and type(ActorLib.cancelMove) == "function" then
            pcall(ActorLib.cancelMove, char)
        end
        settleTightApproachPosition(char, target)
    end

    local now = nowMs()
    state.npcActivityId = definition.id
    state.npcActivityStartedAtMs = now
    state.npcActivityEndsAtMs = now + (tonumber(params.durationSec) or 12) * 1000
    state.npcActivityTarget = target
    state.npcActivityParams = params
    state.npcActivityBumpType = resolveBumpType(definition, params, target, survivor)
    state.npcActivityPhase = "running"
    state.npcActivityFaceDeadlineMs = nil
    state.mode = "activity"
    faceActivityTarget(char, target, definition, true)
    if type(definition.onStart) == "function" then
        pcall(definition.onStart, char, state, params, target, survivor)
    end
    local hideWeapon = (definition.hideWeapon == true) or (definition.id == "exercise")
    if state.npcActivityBumpType then
        startBumpAnimation(char, state.npcActivityBumpType, hideWeapon)
    end
    return true
end

local function maintainActivity(char, state, definition)
    if type(definition.onUpdate) == "function" then
        pcall(definition.onUpdate, char, state, state.npcActivityParams, state.npcActivityTarget)
    end
    if not state.npcActivityId or state.npcActivityPhase ~= "running" then return end
    local hideWeapon = (definition.hideWeapon == true) or (definition.id == "exercise")
    if state.npcActivityBumpType then
        startBumpAnimation(char, state.npcActivityBumpType, hideWeapon)
    end
    if definition.id == "exercise" then
        pcall(function() char:setVariable("ExerciseEnded", false) end)
    end
    if state.npcActivitySeatPlan and ActorLib and type(ActorLib.applyPoseLockFrame) == "function" then
        local ok, lock = pcall(ActorLib.getPoseLock, char)
        if ok and lock then
            if lock.objectInvalidated then
                local md = char.getModData and char:getModData() or nil
                local sid = md and md.livingSurvivorId or nil
                if sid then LivingWorldNPC.stopNpcActivity(sid, state) end
                return
            end
            pcall(ActorLib.applyPoseLockFrame, char, lock)
        end
    end
end

function LivingWorldNPC.isNpcActivityHoldingSpot(survivorId, state)
    state = state or (LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId])
    if not survivorId or not state then return false end
    local survivor = LivingSurvivorData.getOrCreateSurvivor(survivorId)
    if not survivor then return false end
    local now = nowMs()
    for _, definition in ipairs(definitions) do
        local config = getConfig(survivor, definition.id)
        if config and config.enabled then
            local cooldownUntil = state.npcActivityCooldowns and tonumber(state.npcActivityCooldowns[definition.id]) or 0
            local hasUnmetReason = type(state.npcActivityReasons) == "table" and state.npcActivityReasons[definition.id] ~= nil
            if now < cooldownUntil and not hasUnmetReason then
                return true
            end
        end
    end
    return false
end

local function startOrTurnToActivity(char, survivorId, survivor, state, definition, params, target)
    if definition.faceBeforeStart == true then
        if type(LivingWorldNPC.stopMove) == "function" then
            pcall(LivingWorldNPC.stopMove, char)
        elseif ActorLib and type(ActorLib.cancelMove) == "function" then
            pcall(ActorLib.cancelMove, char)
        end
        settleTightApproachPosition(char, target)
        faceActivityTarget(char, target, definition, false)
        if not isCharFacingActivityTarget(char, target, definition) then
            state.npcActivityId = definition.id
            state.npcActivityPhase = "face"
            state.npcActivityTarget = target
            state.npcActivityParams = params
            state.npcActivityFaceDeadlineMs = nowMs() + 900
            state.mode = "activity"
            return true
        end
    end
    return beginActivity(char, survivorId, survivor, state, definition, params, target)
end

function LivingWorldNPC.stepNpcActivities(char, survivorId, survivor, state)
    if not char or not survivor or not state then return false end
    local activeId = state.npcActivityId
    local now = nowMs()
    if activeId then
        local definition = Activities.definitionsById[activeId]
        local config = definition and getConfig(survivor, activeId) or nil
        if not definition or not config or not config.enabled then
            LivingWorldNPC.stopNpcActivity(survivorId, state)
        elseif state.npcActivityPhase == "approach" then
            if now >= (tonumber(state.npcActivityApproachDeadlineMs) or 0) then
                state.npcActivityCooldowns = state.npcActivityCooldowns or {}
                state.npcActivityCooldowns[activeId] = now + 5000
                notifyConditionUnmet(survivorId, state, definition, "n" .. C_a_tilde .. "o foi poss" .. C_i_acute .. "vel alcan" .. C_c_cedil .. "ar o local", true)
                LivingWorldNPC.stopNpcActivity(survivorId, state)
                return false
            end
            local target, reason = nil, nil
            if isLockedApproachTargetValid(char, state.npcActivityTarget) then
                target = state.npcActivityTarget
            else
                target, reason = activityCondition(definition, char, survivor, config.params)
            end
            if not target then
                notifyConditionUnmet(survivorId, state, definition, reason, true)
                LivingWorldNPC.stopNpcActivity(survivorId, state)
                return false
            end
            clearConditionReason(state, activeId)
            if approachActivityTarget(char, survivorId, state, definition, target) then return true end
            if startOrTurnToActivity(char, survivorId, survivor, state, definition, config.params, target) then return true end
            return false
        elseif state.npcActivityPhase == "face" then
            local target, reason = nil, nil
            if isLockedApproachTargetValid(char, state.npcActivityTarget) then
                target = state.npcActivityTarget
            else
                target, reason = activityCondition(definition, char, survivor, config.params)
            end
            if not target then
                notifyConditionUnmet(survivorId, state, definition, reason, true)
                LivingWorldNPC.stopNpcActivity(survivorId, state)
                return false
            end
            clearConditionReason(state, activeId)
            if type(LivingWorldNPC.stopMove) == "function" then
                pcall(LivingWorldNPC.stopMove, char)
            end
            if type(LivingWorldNPC.maintainHumanPosture) == "function" then
                pcall(LivingWorldNPC.maintainHumanPosture, char, false, false, false)
            end
            settleTightApproachPosition(char, target)
            faceActivityTarget(char, target, definition, false)
            if isCharFacingActivityTarget(char, target, definition) or now >= (tonumber(state.npcActivityFaceDeadlineMs) or 0) then
                faceActivityTarget(char, target, definition, true)
                return beginActivity(char, survivorId, survivor, state, definition, config.params, target)
            end
            return true
        elseif now >= (tonumber(state.npcActivityEndsAtMs) or 0) then
            state.npcActivityCompleted = true
            LivingWorldNPC.stopNpcActivity(survivorId, state)
            local followupBandage = (activeId == "self_treat") and state.npcSelfTreatFollowupBandage or nil
            state.npcSelfTreatFollowupBandage = nil
            if followupBandage and hasWound(survivor)
                and beginActivity(char, survivorId, survivor, state, definition, config.params, followupBandage) then
                return true
            end
            if activeId == "self_treat" and not hasWound(survivor) then
                disableActivityAndResetAction(survivorId, "self_treat")
                return false
            elseif activeId == "treat_player" then
                local player = getMainPlayer()
                if not player or not findPlayerPartNeedingBandage(player) then
                    disableActivityAndResetAction(survivorId, "treat_player")
                    return false
                end
            elseif definition.oneShot == true then
                disableActivityAndResetAction(survivorId, activeId)
                return false
            end
            state.npcActivityCooldowns = state.npcActivityCooldowns or {}
            state.npcActivityCooldowns[activeId] = now + 2500
            state.npcActivityCursor = ((Activities.definitionIndexById[activeId] or 0) % #definitions) + 1
            return false
        else
            maintainActivity(char, state, definition)
            return state.npcActivityId ~= nil
        end
    end

    state.npcActivityCooldowns = state.npcActivityCooldowns or {}
    local startIndex = math.max(1, math.min(#definitions, math.floor(tonumber(state.npcActivityCursor) or 1)))
    for offset = 0, #definitions - 1 do
        local definitionIndex = ((startIndex + offset - 1) % #definitions) + 1
        local definition = definitions[definitionIndex]
        local config = getConfig(survivor, definition.id)
        if config and config.enabled and now >= (tonumber(state.npcActivityCooldowns[definition.id]) or 0) then
            local target, reason = activityCondition(definition, char, survivor, config.params)
            if target then
                clearConditionReason(state, definition.id)
                if approachActivityTarget(char, survivorId, state, definition, target) then
                    return true
                elseif startOrTurnToActivity(char, survivorId, survivor, state, definition, config.params, target) then
                    return true
                end
            else
                notifyConditionUnmet(survivorId, state, definition, reason, false)
                if definition.oneShot == true then
                    disableActivityAndResetAction(survivorId, definition.id)
                    return false
                end
            end
        end
    end
    return false
end

function LivingWorldNPC.getNpcActivityStatus(survivorId, activityId)
    local survivor = survivorId and LivingSurvivorData.getOrCreateSurvivor(survivorId) or nil
    local definition = Activities.definitionsById[activityId]
    local config = survivor and getConfig(survivor, activityId) or nil
    if not survivor or not definition or not config then return "Indispon" .. C_i_acute .. "vel" end
    if not config.enabled then return "Desativada" end
    local state = LivingWorldNPC.aiState and LivingWorldNPC.aiState[survivorId] or nil
    if state and state.npcActivityId == activityId then
        if state.npcActivityPhase == "approach" then return "Indo at" .. C_e_acute .. " o local" end
        if state.npcActivityPhase == "face" then return "Posicionando-se" end
        return "Executando"
    end
    if state and state.npcActivityId then return "Aguardando outra a" .. C_c_cedil .. C_a_tilde .. "o" end
    if state and state.npcActivityCooldowns
        and nowMs() < (tonumber(state.npcActivityCooldowns[activityId]) or 0) then
        return "Aguardando intervalo"
    end
    local char = LivingWorldNPC.findExistingCompanion and LivingWorldNPC.findExistingCompanion(survivorId) or nil
    if not char then return "Aguardando NPC no mundo" end
    local target, reason = activityCondition(definition, char, survivor, config.params)
    if not target then return "Aguardando: " .. tostring(reason or ("condi" .. C_c_cedil .. C_a_tilde .. "o")) end
    return "Pronta"
end

return Activities
