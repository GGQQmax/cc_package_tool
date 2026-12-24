-- ccpt installer / updater for CC:Tweaked
-- Usage: wget run https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/install.lua

local CCPT_URL = "https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/ccpt.lua"
local TARGET_PATH = "/ccpt.lua"

local function printColor(color, text)
    if term and term.isColor and term.isColor() then
        local prev = term.getTextColor()
        term.setTextColor(color)
        print(text)
        term.setTextColor(prev)
    else
        print(text)
    end
end

if not http then
    printColor(colors.red, "Error: HTTP API is disabled in ComputerCraft configuration.")
    return
end

local isUpdate = fs.exists(TARGET_PATH)
printColor(colors.lightBlue, (isUpdate and "Updating" or "Installing") .. " ccpt from " .. CCPT_URL .. " ...")

local response, errMsg, errResponse = http.get(CCPT_URL)
if not response then
    local status = errResponse and errResponse.getResponseCode and errResponse.getResponseCode() or nil
    if errResponse then errResponse.close() end
    printColor(colors.red, "Error: Failed to download ccpt.lua (" .. tostring(errMsg or status or "unknown error") .. ").")
    return
end

local code = response.getResponseCode and response.getResponseCode() or 200
local content = response.readAll()
response.close()

if code ~= 200 or not content or content == "" then
    printColor(colors.red, "Error: Unexpected response (HTTP " .. tostring(code) .. ") while downloading ccpt.lua.")
    return
end

local f = fs.open(TARGET_PATH, "w")
if not f then
    printColor(colors.red, "Error: Could not write to " .. TARGET_PATH)
    return
end
f.write(content)
f.close()

local version = content:match("%-%-%s*@version%s+([%w%.%-]+)")
local verStr = version and (" v" .. version) or ""
printColor(colors.lime, (isUpdate and "Updated" or "Installed") .. " ccpt" .. verStr .. " -> " .. TARGET_PATH)

-- Initialize PATH/completion hooks by invoking ccpt
if shell and shell.run then
    shell.run(TARGET_PATH, "help")
end
