-- ccpt - ComputerCraft Package Tool
-- @version 1.2.0
-- @description Simple package manager for CC:Tweaked

local REPO_BASE_URL = "https://raw.githubusercontent.com/GGQQmax/cc_package_tool/refs/heads/master/repo/"
local BIN_DIR = "/ccpt/bin"
local DB_DIR = "/.ccpt"
local DB_PATH = DB_DIR .. "/installed.json"
local STARTUP_DIR = "/startup"
local STARTUP_PATH_HOOK = STARTUP_DIR .. "/99_ccpt_path.lua"
local STARTUP_COMPLETION_HOOK = STARTUP_DIR .. "/99_ccpt_completion.lua"
local COMPLETION_HOOK_HEADER = "-- Added automatically by ccpt (completion v2)"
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

local function normalizeProgramPath(path)
    if not path or path == "" then
        return nil
    end
    if fs and fs.combine then
        return fs.combine("", path)
    end
    return (path:gsub("^/+", ""))
end

local function getCompletionLib()
    if not require then
        return nil
    end
    local ok, lib = pcall(require, "cc.shell.completion")
    if ok and type(lib) == "table" then
        return lib
    end
    return nil
end

local function buildCompletionFunction(specStr)
    if type(specStr) ~= "string" or trim(specStr) == "" then
        return nil
    end
    local completion = getCompletionLib()
    if not completion or not completion.build then
        return nil
    end

    local named = {
        file = completion.file,
        dir = completion.dir,
        dirorfile = completion.dirOrFile,
        program = completion.program,
        programwithargs = completion.programWithArgs,
        peripheral = completion.peripheral,
        side = completion.side,
        setting = completion.setting,
        help = completion.help,
        command = completion.command,
    }

    local specs = {}
    local count = 0
    for token in specStr:gmatch("%S+") do
        count = count + 1
        local many = false
        if token:sub(-3) == "..." then
            many = true
            token = token:sub(1, -4)
        elseif token:sub(-1) == "*" then
            many = true
            token = token:sub(1, -2)
        end

        local lower = token:lower()
        if lower == "none" or lower == "-" then
            specs[count] = nil
        elseif lower:sub(1, 7) == "choice:" then
            local rawChoices = token:sub(8)
            local choices = {}
            for item in rawChoices:gmatch("[^,|]+") do
                item = trim(item)
                if item ~= "" then
                    choices[#choices + 1] = item
                end
            end
            if #choices > 0 and completion.choice then
                local entry = { completion.choice, choices }
                if many then
                    entry.many = true
                end
                specs[count] = entry
            else
                specs[count] = nil
            end
        else
            local fn = named[lower]
            if fn then
                specs[count] = many and { fn, many = true } or fn
            else
                specs[count] = nil
            end
        end
    end

    if count == 0 then
        return nil
    end

    local unpackFn = table.unpack or unpack
    return completion.build(unpackFn(specs, 1, count))
end

local function registerPackageCompletion(path, specStr)
    if not shell or not shell.setCompletionFunction then
        return
    end
    local normPath = normalizeProgramPath(path)
    if not normPath then
        return
    end
    local fn = buildCompletionFunction(specStr)
    if fn then
        shell.setCompletionFunction(normPath, fn)
    end
end

local function clearPackageCompletion(path)
    if not shell or not shell.setCompletionFunction then
        return
    end
    local normPath = normalizeProgramPath(path)
    if not normPath then
        return
    end
    shell.setCompletionFunction(normPath, function() return {} end)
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

local function completeChoice(text, choices, addSpace)
    text = type(text) == "string" and text or ""
    local results = {}
    for _, item in ipairs(choices) do
        if item:sub(1, #text) == text then
            results[#results + 1] = item:sub(#text + 1) .. (addSpace and " " or "")
        end
    end
    return results
end

local function buildCcptCompletion()
    local subcommands = { "install", "remove", "list", "help" }
    return function(_, index, argument, previous)
        if index == 1 then
            return completeChoice(argument, subcommands, true)
        end

        local cmd = (type(previous) == "table" and type(previous[2]) == "string") and previous[2]:lower() or ""
        if cmd == "remove" or cmd == "rm" or cmd == "uninstall" or cmd == "install" or cmd == "i" then
            local used = {}
            for i = 3, #previous do
                used[previous[i]] = true
            end

            local choices = {}
            if not used["--force"] and not used["-f"] then
                choices[#choices + 1] = "--force"
            end

            local db = loadDB()
            local names = {}
            for name in pairs(db.packages) do
                if not used[name] then
                    names[#names + 1] = name
                end
            end
            table.sort(names)
            for _, name in ipairs(names) do
                choices[#choices + 1] = name
            end

            return completeChoice(argument, choices, true)
        end

        return {}
    end
end

local function writeCompletionStartupHook(ccptProgramPath)
    if fs.exists(STARTUP_DIR) and not fs.isDir(STARTUP_DIR) then
        return
    end

    if fs.exists(STARTUP_COMPLETION_HOOK) then
        local rf = fs.open(STARTUP_COMPLETION_HOOK, "r")
        if rf then
            local firstLine = rf.readLine()
            rf.close()
            if firstLine == COMPLETION_HOOK_HEADER then
                return
            end
            if not firstLine or not firstLine:find("^%-%- Added automatically by ccpt") then
                return
            end
        end
    end

    ensureDir(STARTUP_DIR)
    local f = fs.open(STARTUP_COMPLETION_HOOK, "w")
    if not f then
        return
    end

    local fallbackProgram = normalizeProgramPath(ccptProgramPath) or "ccpt.lua"
    local script = table.concat({
        COMPLETION_HOOK_HEADER,
        "if not shell or not shell.setCompletionFunction or not require then return end",
        "local ok, completion = pcall(require, \"cc.shell.completion\")",
        "if not ok or type(completion) ~= \"table\" then return end",
        "",
        "local DB_PATH = " .. string.format("%q", DB_PATH),
        "local FALLBACK_CCPT = " .. string.format("%q", fallbackProgram),
        "",
        "local function trim(s) return (s:gsub(\"^%s+\", \"\"):gsub(\"%s+$\", \"\")) end",
        "local function norm(p) return (fs and fs.combine) and fs.combine(\"\", p) or (p:gsub(\"^/+\", \"\")) end",
        "",
        "local function loadInstalledNames()",
        "    if not fs.exists(DB_PATH) then return {} end",
        "    local rf = fs.open(DB_PATH, \"r\")",
        "    if not rf then return {} end",
        "    local raw = rf.readAll()",
        "    rf.close()",
        "    local okJ, data = pcall(textutils.unserialiseJSON, raw or \"\")",
        "    if not okJ or type(data) ~= \"table\" or type(data.packages) ~= \"table\" then return {} end",
        "    return data.packages",
        "end",
        "",
        "local function buildSpec(specStr)",
        "    if type(specStr) ~= \"string\" or trim(specStr) == \"\" or not completion.build then return nil end",
        "    local named = {",
        "        file = completion.file,",
        "        dir = completion.dir,",
        "        dirorfile = completion.dirOrFile,",
        "        program = completion.program,",
        "        programwithargs = completion.programWithArgs,",
        "        peripheral = completion.peripheral,",
        "        side = completion.side,",
        "        setting = completion.setting,",
        "        help = completion.help,",
        "        command = completion.command,",
        "    }",
        "    local specs, count = {}, 0",
        "    for token in specStr:gmatch(\"%S+\") do",
        "        count = count + 1",
        "        local many = false",
        "        if token:sub(-3) == \"...\" then",
        "            many = true",
        "            token = token:sub(1, -4)",
        "        elseif token:sub(-1) == \"*\" then",
        "            many = true",
        "            token = token:sub(1, -2)",
        "        end",
        "        local lower = token:lower()",
        "        if lower == \"none\" or lower == \"-\" then",
        "            specs[count] = nil",
        "        elseif lower:sub(1, 7) == \"choice:\" then",
        "            local choices = {}",
        "            for item in token:sub(8):gmatch(\"[^,|]+\") do",
        "                item = trim(item)",
        "                if item ~= \"\" then choices[#choices + 1] = item end",
        "            end",
        "            if #choices > 0 and completion.choice then",
        "                local entry = { completion.choice, choices }",
        "                if many then entry.many = true end",
        "                specs[count] = entry",
        "            else",
        "                specs[count] = nil",
        "            end",
        "        else",
        "            local fn = named[lower]",
        "            specs[count] = fn and (many and { fn, many = true } or fn) or nil",
        "        end",
        "    end",
        "    if count == 0 then return nil end",
        "    local unpackFn = table.unpack or unpack",
        "    return completion.build(unpackFn(specs, 1, count))",
        "end",
        "",
        "local function completeChoice(text, choices, addSpace)",
        "    text = type(text) == \"string\" and text or \"\"",
        "    local results = {}",
        "    for _, item in ipairs(choices) do",
        "        if item:sub(1, #text) == text then",
        "            results[#results + 1] = item:sub(#text + 1) .. (addSpace and \" \" or \"\")",
        "        end",
        "    end",
        "    return results",
        "end",
        "",
        "do",
        "    local subcommands = { \"install\", \"remove\", \"list\", \"help\" }",
        "    local ccptComplete = function(_, index, argument, previous)",
        "        if index == 1 then",
        "            return completeChoice(argument, subcommands, true)",
        "        end",
        "        local cmd = (type(previous) == \"table\" and type(previous[2]) == \"string\") and previous[2]:lower() or \"\"",
        "        if cmd == \"remove\" or cmd == \"rm\" or cmd == \"uninstall\" or cmd == \"install\" or cmd == \"i\" then",
        "            local used = {}",
        "            for i = 3, #previous do used[previous[i]] = true end",
        "            local choices = {}",
        "            if not used[\"--force\"] and not used[\"-f\"] then choices[#choices + 1] = \"--force\" end",
        "            local pkgs = loadInstalledNames()",
        "            local names = {}",
        "            for name in pairs(pkgs) do",
        "                if not used[name] then names[#names + 1] = name end",
        "            end",
        "            table.sort(names)",
        "            for _, name in ipairs(names) do choices[#choices + 1] = name end",
        "            return completeChoice(argument, choices, true)",
        "        end",
        "        return {}",
        "    end",
        "    local resolved = shell.resolveProgram and shell.resolveProgram(\"ccpt\") or nil",
        "    if resolved and resolved ~= \"\" then",
        "        local target = norm(resolved)",
        "        if target ~= \"\" then shell.setCompletionFunction(target, ccptComplete) end",
        "    elseif fs.exists(\"/\" .. FALLBACK_CCPT) then",
        "        shell.setCompletionFunction(FALLBACK_CCPT, ccptComplete)",
        "    end",
        "end",
        "",
        "local pkgs = loadInstalledNames()",
        "for _, info in pairs(pkgs) do",
        "    if type(info) == \"table\" and type(info.completion) == \"string\" and info.completion ~= \"\" and type(info.path) == \"string\" and fs.exists(info.path) then",
        "        local fn = buildSpec(info.completion)",
        "        if fn then",
        "            shell.setCompletionFunction(norm(info.path), fn)",
        "        end",
        "    end",
        "end",
        "",
    }, "\n")

    f.write(script)
    f.close()
end

local function ensureCompletionConfigured()
    if not shell or not shell.setCompletionFunction then
        return
    end

    local ccptFn = buildCcptCompletion()
    local running = shell.getRunningProgram and normalizeProgramPath(shell.getRunningProgram()) or nil
    local resolved = shell.resolveProgram and normalizeProgramPath(shell.resolveProgram("ccpt")) or nil

    if ccptFn then
        if running then
            shell.setCompletionFunction(running, ccptFn)
        end
        if resolved and resolved ~= running then
            shell.setCompletionFunction(resolved, ccptFn)
        end
    end

    writeCompletionStartupHook(running or resolved or "ccpt.lua")
end

-- Parse header metadata comments from the top of a Lua file:
--   -- @version 1.0.0
--   -- @description Some description
--   -- @author Name
--   -- @dependence PackageName [PackageName2 ...]
--   -- @completion choice:pwd,cat,touch,head,tail,grep,wc file...
local function parseHeaderMetadata(content)
    local meta = {
        version = nil,
        description = nil,
        author = nil,
        dependence = {},
        completion = nil,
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
            elseif (tag == "completion" or tag == "complete") and not meta.completion then
                meta.completion = value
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
        completion = meta.completion,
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
    if meta.completion then
        registerPackageCompletion(targetPath, meta.completion)
    elseif existing and existing.completion then
        clearPackageCompletion(targetPath)
    end
    ensureCompletionConfigured()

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

    clearPackageCompletion(targetPath)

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
    ensurePathConfigured()
    ensureCompletionConfigured()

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
