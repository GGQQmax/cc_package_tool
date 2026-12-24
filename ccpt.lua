-- ccpt - ComputerCraft Package Tool
-- @version 1.1.0
-- @description Simple package manager for CC:Tweaked

local REPO_BASE_URL = "https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/repo/"
local BIN_DIR = "/ccpt/bin"
local DB_DIR = "/.ccpt"
local DB_PATH = DB_DIR .. "/installed.json"
local STARTUP_DIR = "/startup"
local STARTUP_PATH_HOOK = STARTUP_DIR .. "/99_ccpt_path.lua"
local HEADER_SCAN_LINES = 30

local function printColor(color, text)
    if term.isColor and term.isColor() then
        local prev = term.getTextColor()
        term.setTextColor(color)
        print(text)
        term.setTextColor(prev)
    else
        print(text)
    end
end

local function printErrorMsg(msg)
    printColor(colors.red, "Error: " .. msg)
end

local function printSuccess(msg)
    printColor(colors.lime, msg)
end

local function printInfo(msg)
    printColor(colors.lightBlue, msg)
end

local function printWarn(msg)
    printColor(colors.yellow, "Warning: " .. msg)
end

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function sanitizePackageName(rawName)
    if not rawName or rawName == "" then
        return nil, "Package name is required."
    end
    local name = rawName:gsub("%.lua$", "")
    if not name:match("^[A-Za-z0-9_%-]+$") then
        return nil, "Invalid package name '" .. rawName .. "'. Use only letters, numbers, '_' or '-'."
    end
    return name
end

local function ensureDir(dir)
    if not fs.exists(dir) then
        fs.makeDir(dir)
    end
end

local function ensurePathConfigured()
    if not shell or not shell.path or not shell.setPath then
        return
    end

    local currentPath = shell.path()
    local found = false
    for entry in currentPath:gmatch("[^:]+") do
        if entry == BIN_DIR or entry == BIN_DIR:sub(2) then
            found = true
            break
        end
    end

    if not found then
        shell.setPath(currentPath .. ":" .. BIN_DIR)
    end

    -- Persist BIN_DIR in PATH across reboots using CC:Tweaked's /startup directory
    if fs.exists(STARTUP_DIR) and not fs.isDir(STARTUP_DIR) then
        -- Legacy /startup file exists; avoid overwriting it
        if not found then
            printWarn("Add 'shell.setPath(shell.path() .. \":" .. BIN_DIR .. "\")' to /startup to keep commands in PATH after reboot.")
        end
        return
    end

    if not fs.exists(STARTUP_PATH_HOOK) then
        ensureDir(STARTUP_DIR)
        local f = fs.open(STARTUP_PATH_HOOK, "w")
        if f then
            f.writeLine("-- Added automatically by ccpt")
            f.writeLine("if shell and shell.path and shell.setPath then")
            f.writeLine("    local p = shell.path()")
            f.writeLine("    if not p:find(\"" .. BIN_DIR .. "\", 1, true) then")
            f.writeLine("        shell.setPath(p .. \":" .. BIN_DIR .. "\")")
            f.writeLine("    end")
            f.writeLine("end")
            f.close()
        end
    end
end

local function loadDB()
    if not fs.exists(DB_PATH) then
        return { packages = {} }
    end

    local f = fs.open(DB_PATH, "r")
    if not f then
        printWarn("Could not open " .. DB_PATH .. "; starting with empty package database.")
        return { packages = {} }
    end

    local raw = f.readAll()
    f.close()

    if not raw or trim(raw) == "" then
        return { packages = {} }
    end

    local ok, data = pcall(textutils.unserialiseJSON, raw)
    if not ok or type(data) ~= "table" then
        printWarn("Corrupted " .. DB_PATH .. "; resetting package database.")
        return { packages = {} }
    end

    if type(data.packages) ~= "table" then
        data.packages = {}
    end
    return data
end

local function saveDB(db)
    ensureDir(DB_DIR)
    local json = textutils.serialiseJSON(db)
    local f = fs.open(DB_PATH, "w")
    if not f then
        return false, "Failed to write " .. DB_PATH
    end
    f.write(json)
    f.close()
    return true
end

-- Parse header metadata comments from the top of a Lua file:
--   -- @version 1.0.0
--   -- @description Some description
--   -- @author Name
--   -- @dependence PackageName [PackageName2 ...]
local function parseHeaderMetadata(content)
    local meta = {
        version = nil,
        description = nil,
        author = nil,
        dependence = {},
    }
    local seenDeps = {}

    local lineCount = 0
    for line in (content .. "\n"):gmatch("(.-)\r?\n") do
        lineCount = lineCount + 1
        if lineCount > HEADER_SCAN_LINES then
            break
        end

        local tag, value = line:match("^%s*%-%-%s*@([%w_%-]+)%s+(.+)$")
        if tag and value then
            tag = tag:lower()
            value = trim(value)
            if tag == "version" and not meta.version then
                meta.version = value:gsub("^[vV]", "")
            elseif tag == "description" and not meta.description then
                meta.description = value
            elseif tag == "author" and not meta.author then
                meta.author = value
            elseif tag == "dependence" or tag == "dependency" or tag == "depends" or tag == "dependencies" then
                for rawDep in value:gmatch("[^,%s]+") do
                    local depName = sanitizePackageName(rawDep)
                    if depName and not seenDeps[depName] then
                        seenDeps[depName] = true
                        table.insert(meta.dependence, depName)
                    end
                end
            end
        end
    end

    return meta
end

-- Compare semantic-like version strings (returns -1 if a < b, 0 if a == b, 1 if a > b)
local function compareVersions(a, b)
    if a == b then return 0 end
    if not a then return -1 end
    if not b then return 1 end

    local function splitParts(v)
        local parts = {}
        for part in v:gmatch("[^%.%-]+") do
            local num = tonumber(part)
            parts[#parts + 1] = num or part
        end
        return parts
    end

    local pa, pb = splitParts(a), splitParts(b)
    local maxLen = math.max(#pa, #pb)
    for i = 1, maxLen do
        local va = pa[i] or 0
        local vb = pb[i] or 0
        if type(va) == "number" and type(vb) == "number" then
            if va < vb then return -1 end
            if va > vb then return 1 end
        else
            local sa, sb = tostring(va), tostring(vb)
            if sa < sb then return -1 end
            if sa > sb then return 1 end
        end
    end
    return 0
end

local function fetchRemoteScript(pkgName)
    if not http then
        return nil, nil, "HTTP API is disabled in ComputerCraft configuration."
    end

    local url = REPO_BASE_URL .. pkgName .. ".lua"
    printInfo("Fetching " .. url .. " ...")

    local response, errMsg, errResponse = http.get(url)
    if not response then
        local status = errResponse and errResponse.getResponseCode and errResponse.getResponseCode() or nil
        if errResponse then errResponse.close() end
        if status == 404 then
            return nil, url, "Package '" .. pkgName .. "' not found in repository (HTTP 404)."
        end
        return nil, url, "Failed to download '" .. pkgName .. "': " .. tostring(errMsg or status or "unknown error")
    end

    local code = response.getResponseCode and response.getResponseCode() or 200
    local content = response.readAll()
    response.close()

    if code ~= 200 then
        return nil, url, "Unexpected HTTP status " .. tostring(code) .. " for '" .. pkgName .. "'."
    end
    if not content or content == "" then
        return nil, url, "Downloaded file for '" .. pkgName .. "' is empty."
    end

    return content, url
end

local function installPackage(rawName, force, state)
    local pkgName, nameErr = sanitizePackageName(rawName)
    if not pkgName then
        printErrorMsg(nameErr)
        return false
    end

    state = state or {}
    local visiting = state.visiting or {}
    local isDep = state.isDep == true

    if visiting[pkgName] then
        return true
    end
    visiting[pkgName] = true

    local function installDependencies(deps)
        if not deps or #deps == 0 then
            return true
        end
        for _, dep in ipairs(deps) do
            if dep ~= pkgName and not visiting[dep] then
                local depDB = loadDB()
                local depExisting = depDB.packages[dep]
                local depPath = (depExisting and depExisting.path) or (BIN_DIR .. "/" .. dep .. ".lua")
                if not (depExisting and fs.exists(depPath)) then
                    printInfo("Installing dependency '" .. dep .. "' for '" .. pkgName .. "'...")
                end
                local ok = installPackage(dep, false, { visiting = visiting, isDep = true })
                if not ok then
                    printErrorMsg("Failed to install dependency '" .. dep .. "' required by '" .. pkgName .. "'.")
                    return false
                end
            end
        end
        return true
    end

    local db = loadDB()
    local existing = db.packages[pkgName]
    local targetPath = BIN_DIR .. "/" .. pkgName .. ".lua"

    if isDep and existing and fs.exists(existing.path or targetPath) and not force then
        local depsOk = installDependencies(existing.dependencies)
        visiting[pkgName] = nil
        return depsOk
    end

    local content, url, fetchErr = fetchRemoteScript(pkgName)
    if not content then
        printErrorMsg(fetchErr)
        visiting[pkgName] = nil
        return false
    end

    local meta = parseHeaderMetadata(content)
    local remoteVersion = meta.version or "0.0.0"
    if not meta.version then
        printWarn("No '-- @version' header found in " .. pkgName .. ".lua; defaulting to v0.0.0.")
    end

    if existing and fs.exists(existing.path or targetPath) and not force then
        local cmp = compareVersions(remoteVersion, existing.version)
        if cmp == 0 then
            local depsOk = installDependencies(meta.dependence)
            visiting[pkgName] = nil
            if not depsOk then
                return false
            end
            printInfo(pkgName .. " v" .. remoteVersion .. " is already installed and up to date. (use --force to reinstall)")
            return true
        elseif cmp < 0 then
            printWarn(pkgName .. " remote v" .. remoteVersion .. " is older than installed v" .. tostring(existing.version) .. ". (use --force to downgrade)")
            visiting[pkgName] = nil
            return false
        end
    end

    if not installDependencies(meta.dependence) then
        visiting[pkgName] = nil
        return false
    end

    -- Reload DB after installing dependencies so their entries are preserved
    db = loadDB()
    existing = db.packages[pkgName]

    ensureDir(BIN_DIR)
    local f = fs.open(targetPath, "w")
    if not f then
        printErrorMsg("Could not write to " .. targetPath)
        visiting[pkgName] = nil
        return false
    end
    f.write(content)
    f.close()

    local now = (os.epoch and math.floor(os.epoch("utc") / 1000)) or 0
    local prevVersion = existing and existing.version or nil

    db.packages[pkgName] = {
        version = remoteVersion,
        description = meta.description or "",
        author = meta.author or "",
        dependencies = meta.dependence,
        path = targetPath,
        source = url,
        installed_at = now,
    }

    local saved, saveErr = saveDB(db)
    if not saved then
        printErrorMsg(saveErr)
        visiting[pkgName] = nil
        return false
    end

    ensurePathConfigured()

    if prevVersion and prevVersion ~= remoteVersion then
        printSuccess("Updated " .. pkgName .. ": v" .. prevVersion .. " -> v" .. remoteVersion)
    elseif prevVersion then
        printSuccess("Reinstalled " .. pkgName .. " v" .. remoteVersion)
    else
        printSuccess("Installed " .. pkgName .. " v" .. remoteVersion .. " -> " .. targetPath)
    end
    visiting[pkgName] = nil
    return true
end

local function removePackage(rawName, force)
    local pkgName, nameErr = sanitizePackageName(rawName)
    if not pkgName then
        printErrorMsg(nameErr)
        return false
    end

    local db = loadDB()
    local entry = db.packages[pkgName]
    local targetPath = (entry and entry.path) or (BIN_DIR .. "/" .. pkgName .. ".lua")

    if not entry and not fs.exists(targetPath) then
        printErrorMsg("Package '" .. pkgName .. "' is not installed.")
        return false
    end

    if not force then
        local dependents = {}
        for otherName, otherInfo in pairs(db.packages) do
            if otherName ~= pkgName and type(otherInfo.dependencies) == "table" then
                for _, dep in ipairs(otherInfo.dependencies) do
                    if dep == pkgName then
                        dependents[#dependents + 1] = otherName
                        break
                    end
                end
            end
        end
        if #dependents > 0 then
            table.sort(dependents)
            printErrorMsg("Cannot remove '" .. pkgName .. "': required by " .. table.concat(dependents, ", ") .. ". (use --force to remove anyway)")
            return false
        end
    end

    if fs.exists(targetPath) then
        fs.delete(targetPath)
    end

    db.packages[pkgName] = nil
    local saved, saveErr = saveDB(db)
    if not saved then
        printErrorMsg(saveErr)
        return false
    end

    printSuccess("Removed " .. pkgName .. (entry and entry.version and (" (v" .. entry.version .. ")") or ""))
    return true
end

local function listPackages()
    local db = loadDB()
    local names = {}
    for name in pairs(db.packages) do
        names[#names + 1] = name
    end
    table.sort(names)

    if #names == 0 then
        printInfo("No packages installed.")
        return
    end

    printColor(colors.cyan, "Installed packages (" .. #names .. "):")
    for _, name in ipairs(names) do
        local info = db.packages[name]
        local ver = info.version or "0.0.0"
        local missing = (info.path and not fs.exists(info.path)) and " [MISSING]" or ""
        local deps = (type(info.dependencies) == "table" and #info.dependencies > 0)
            and (" [deps: " .. table.concat(info.dependencies, ", ") .. "]") or ""
        local desc = (info.description and info.description ~= "") and (" - " .. info.description) or ""
        print("  " .. name .. " v" .. ver .. missing .. deps .. desc)
    end
end

local function printUsage()
    printColor(colors.cyan, "ccpt - ComputerCraft Package Tool")
    print("Usage:")
    print("  ccpt install <pkg> [pkg2 ...] [--force]")
    print("  ccpt remove <pkg> [pkg2 ...] [--force]")
    print("  ccpt list")
    print("  ccpt help")
    print("")
    print("Paths:")
    print("  Scripts : " .. BIN_DIR)
    print("  Database: " .. DB_PATH)
end

local function main(args)
    local cmd = args[1]
    if not cmd or cmd == "help" or cmd == "-h" or cmd == "--help" then
        printUsage()
        return
    end

    cmd = cmd:lower()

    if cmd == "install" or cmd == "i" then
        local pkgs = {}
        local force = false
        for i = 2, #args do
            if args[i] == "--force" or args[i] == "-f" then
                force = true
            else
                pkgs[#pkgs + 1] = args[i]
            end
        end

        if #pkgs == 0 then
            printErrorMsg("Please specify at least one package to install.")
            print("Usage: ccpt install <pkg> [--force]")
            return
        end

        for _, pkg in ipairs(pkgs) do
            installPackage(pkg, force)
        end
    elseif cmd == "remove" or cmd == "rm" or cmd == "uninstall" then
        local pkgs = {}
        local force = false
        for i = 2, #args do
            if args[i] == "--force" or args[i] == "-f" then
                force = true
            else
                pkgs[#pkgs + 1] = args[i]
            end
        end

        if #pkgs == 0 then
            printErrorMsg("Please specify at least one package to remove.")
            print("Usage: ccpt remove <pkg> [--force]")
            return
        end

        for _, pkg in ipairs(pkgs) do
            removePackage(pkg, force)
        end
    elseif cmd == "list" or cmd == "ls" then
        listPackages()
    else
        printErrorMsg("Unknown command: " .. tostring(cmd))
        printUsage()
    end
end

main({ ... })
