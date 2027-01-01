local ok, errorMagnifier = pcall(require, "errorMagnifier_Main")
if not ok or type(errorMagnifier) ~= "table" then return false end
if errorMagnifier._livingSurvivorsCaptureInstalled then return true end

errorMagnifier._livingSurvivorsCaptureInstalled = true
errorMagnifier.parsedErrors = errorMagnifier.parsedErrors or {}
errorMagnifier.parsedErrorsKeyed = errorMagnifier.parsedErrorsKeyed or {}
errorMagnifier.errorTimestamps = errorMagnifier.errorTimestamps or {}

local historyFile = "errorMagnifier_history.txt"

local function encodeLine(value)
    local out = {}
    value = tostring(value or "")
    for i = 1, #value do
        local ch = value:sub(i, i)
        if ch == "\\" then
            out[#out + 1] = "\\\\"
        elseif ch == "\n" then
            out[#out + 1] = "\\n"
        elseif ch == "\r" then
            out[#out + 1] = "\\r"
        elseif ch == "\t" then
            out[#out + 1] = "\\t"
        else
            out[#out + 1] = ch
        end
    end
    return table.concat(out)
end

local function decodeLine(value)
    local out = {}
    local i = 1
    while i <= #value do
        local ch = value:sub(i, i)
        if ch == "\\" and i < #value then
            local escaped = value:sub(i + 1, i + 1)
            if escaped == "n" then
                out[#out + 1] = "\n"
            elseif escaped == "r" then
                out[#out + 1] = "\r"
            elseif escaped == "t" then
                out[#out + 1] = "\t"
            elseif escaped == "\\" then
                out[#out + 1] = "\\"
            else
                out[#out + 1] = "\\" .. escaped
            end
            i = i + 2
        else
            out[#out + 1] = ch
            i = i + 1
        end
    end
    return table.concat(out)
end

local function getDate()
    if type(errorMagnifier.getRealTimeStamp) == "function" then
        local dateOk, date = pcall(errorMagnifier.getRealTimeStamp)
        if dateOk and date then return tostring(date) end
    end
    return "unknown"
end

local function appendHistory(text, date)
    if type(getFileWriter) ~= "function" then return false end
    local writer
    local writerOk = pcall(function()
        writer = getFileWriter(historyFile, true, true)
    end)
    if not writerOk or not writer then return false end
    local wrote = pcall(function()
        writer:write(tostring(date or getDate()) .. "\t" .. encodeLine(text) .. "\n")
        writer:close()
    end)
    if not wrote then
        pcall(function() writer:close() end)
    end
    return wrote
end

local function rememberError(text, date, shouldPersist)
    if type(text) ~= "string" or text == "" then return false end
    text = text:gsub("\t", "    ")
    if not errorMagnifier.parsedErrors[text] then
        errorMagnifier.parsedErrors[text] = 0
        errorMagnifier.parsedErrorsKeyed[#errorMagnifier.parsedErrorsKeyed + 1] = text
        errorMagnifier.errorTimestamps[text] = date or getDate()
    end
    errorMagnifier.parsedErrors[text] = errorMagnifier.parsedErrors[text] + 1
    if shouldPersist then appendHistory(text, date) end
    return true
end

local liveErrorsBeforeLoad = {}
for _, text in ipairs(errorMagnifier.parsedErrorsKeyed) do
    liveErrorsBeforeLoad[#liveErrorsBeforeLoad + 1] = {
        text = text,
        count = tonumber(errorMagnifier.parsedErrors[text]) or 1,
        date = errorMagnifier.errorTimestamps[text]
    }
end

local function loadHistory()
    if type(getFileReader) ~= "function" then return end
    local reader
    local readerOk = pcall(function()
        reader = getFileReader(historyFile, false)
    end)
    if not readerOk or not reader then return end

    while true do
        local lineOk, line = pcall(function() return reader:readLine() end)
        if not lineOk or not line then break end
        local date, encoded = line:match("^([^\t]+)\t(.*)$")
        if date and encoded then rememberError(decodeLine(encoded), date, false) end
    end
    pcall(function() reader:close() end)
end

loadHistory()
for _, entry in ipairs(liveErrorsBeforeLoad) do
    for _ = 1, entry.count do
        rememberError(entry.text, entry.date, true)
    end
end
local hadLiveErrorsBeforeLoad = #liveErrorsBeforeLoad > 0

local lastObservedCount = tonumber(errorMagnifier.errorCount) or 0
local initialTotal = 0
local initialErrors = nil
local initialCountOk = pcall(function() initialTotal = tonumber(getLuaDebuggerErrorCount()) or 0 end)
local initialListOk = pcall(function() initialErrors = getLuaDebuggerErrors() end)
local initialSize = 0
if initialListOk and initialErrors then
    pcall(function() initialSize = initialErrors:size() end)
end

if not hadLiveErrorsBeforeLoad and initialCountOk and initialSize > 0 then
    local unavailable = math.max(0, initialTotal - initialSize)
    lastObservedCount = unavailable
    if unavailable > 0 then
        errorMagnifier.missedErrorCount = (tonumber(errorMagnifier.missedErrorCount) or 0) + unavailable
        rememberError(
            "ErrorMagnifier could not recover " .. tostring(unavailable)
                .. " earlier Lua error(s) because the game only exposes its current error buffer.",
            getDate(),
            true
        )
    end
end

function errorMagnifier.parseErrors()
    local countOk, totalErrors = pcall(function() return tonumber(getLuaDebuggerErrorCount()) or 0 end)
    if not countOk then return false end

    local errorsOk, errors = pcall(getLuaDebuggerErrors)
    if not errorsOk or not errors then
        errorMagnifier.errorCount = totalErrors
        lastObservedCount = totalErrors
        return false
    end

    local sizeOk, errorsSize = pcall(function() return errors:size() end)
    if not sizeOk then return false end
    errorsSize = tonumber(errorsSize) or 0

    if totalErrors < lastObservedCount then lastObservedCount = 0 end
    local delta = math.max(0, totalErrors - lastObservedCount)
    local changed = false
    local available = math.min(delta, errorsSize)
    local dropped = math.max(0, delta - errorsSize)
    if dropped > 0 then
        errorMagnifier.missedErrorCount = (tonumber(errorMagnifier.missedErrorCount) or 0) + dropped
        changed = rememberError(
            "ErrorMagnifier could not recover " .. tostring(dropped)
                .. " Lua error(s) because the game had already discarded their original records.",
            getDate(),
            true
        ) or changed
    end

    local firstIndex = errorsSize - available + 1
    for index = firstIndex, errorsSize do
        local entryOk, text = pcall(function() return errors:get(index - 1) end)
        if entryOk and type(text) == "string" then
            changed = rememberError(text, getDate(), true) or changed
        end
    end

    lastObservedCount = totalErrors
    errorMagnifier.errorCount = totalErrors
    if errorMagnifier.Button and changed then
        pcall(function() errorMagnifier.Button:setVisible(not errorMagnifier.hiddenMode) end)
    end
    if changed and errorMagnifier.MainWindow.instance
        and errorMagnifier.MainWindow.instance:isVisible()
        and errorMagnifier.currentTab == "errors" then
        errorMagnifier.refreshErrorDisplay()
        errorMagnifier.MainWindow.instance:updateTabAppearance()
    end
    return changed
end

local mainWindow = errorMagnifier.MainWindow
if mainWindow and type(mainWindow.onClear) == "function" then
    local originalOnClear = mainWindow.onClear
    mainWindow.onClear = function(self, ...)
        local shouldClearHistory = errorMagnifier.currentTab == "errors"
            and #errorMagnifier.parsedErrorsKeyed > 0
        local result = originalOnClear(self, ...)
        if shouldClearHistory then
            local writer
            pcall(function()
                writer = getFileWriter(historyFile, true, false)
                if writer then writer:close() end
            end)
            errorMagnifier.missedErrorCount = 0
            lastObservedCount = tonumber(getLuaDebuggerErrorCount()) or lastObservedCount
        end
        return result
    end
end

errorMagnifier.parseErrors()
return true
