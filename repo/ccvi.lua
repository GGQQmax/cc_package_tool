
-- Vim for CC:Tweaked
-- Usage: vim <filename>
-- TAB replaces ESC

local args = {...}
local filename = args[1] or "untitled.txt"

local lines = {""}
local y, x = 1, 1
local scroll = 0
local mode = "NORMAL"
local clipboard = {}
local running = true
local message = ""
local pending = ""
local commandBuffer = ""

local hasColor = term.isColor and term.isColor() or false

local function detectSyntax(name)
    if not name then return "lua" end
    local lower = name:lower()
    if lower:match("%.lua$") then
        return "lua"
    elseif lower:match("%.json$") then
        return "json"
    elseif lower:match("%.[^/%.]+$") then
        return "none"
    else
        return "lua"
    end
end

local syntax = detectSyntax(filename)

local SYNTAX_COLORS = {
    text = colors.white,
    keyword = colors.yellow,
    constant = colors.orange,
    builtin = colors.lightBlue,
    func = colors.lightBlue,
    string = colors.red,
    comment = colors.green,
    number = colors.cyan,
    operator = colors.lightGray,
}

local LUA_KEYWORDS = {
    ["and"] = true, ["break"] = true, ["do"] = true, ["else"] = true,
    ["elseif"] = true, ["end"] = true, ["for"] = true, ["function"] = true,
    ["goto"] = true, ["if"] = true, ["in"] = true, ["local"] = true,
    ["not"] = true, ["or"] = true, ["repeat"] = true, ["return"] = true,
    ["then"] = true, ["until"] = true, ["while"] = true,
}

local LUA_CONSTANTS = {
    ["true"] = true, ["false"] = true, ["nil"] = true,
}

local LUA_BUILTINS = {
    ["_G"] = true, ["self"] = true, ["term"] = true, ["fs"] = true,
    ["os"] = true, ["colors"] = true, ["colours"] = true, ["keys"] = true,
    ["turtle"] = true, ["rednet"] = true, ["peripheral"] = true,
    ["redstone"] = true, ["rs"] = true, ["textutils"] = true,
    ["shell"] = true, ["settings"] = true, ["http"] = true,
    ["paintutils"] = true, ["parallel"] = true, ["window"] = true,
    ["multishell"] = true, ["pocket"] = true, ["gps"] = true,
    ["math"] = true, ["string"] = true, ["table"] = true, ["bit32"] = true,
    ["coroutine"] = true, ["io"] = true, ["print"] = true, ["write"] = true,
    ["read"] = true, ["sleep"] = true, ["pairs"] = true, ["ipairs"] = true,
    ["next"] = true, ["tostring"] = true, ["tonumber"] = true,
    ["type"] = true, ["pcall"] = true, ["xpcall"] = true, ["error"] = true,
    ["assert"] = true, ["require"] = true, ["load"] = true,
    ["loadfile"] = true, ["dofile"] = true, ["select"] = true,
    ["unpack"] = true, ["setmetatable"] = true, ["getmetatable"] = true,
}

local function addSegment(segments, s, e, color)
    if s > e then return end
    local last = segments[#segments]
    if last and last.color == color and last.e + 1 == s then
        last.e = e
    else
        segments[#segments + 1] = { s = s, e = e, color = color }
    end
end

local function tokenizeLuaLine(text, state, collectSegments)
    local segments = collectSegments and {} or nil
    local len = #text
    local pos = 1

    while pos <= len do
        if state then
            local closePat = "]" .. string.rep("=", state.eq) .. "]"
            local _, ce = text:find(closePat, pos, true)
            local color = (state.kind == "comment") and SYNTAX_COLORS.comment or SYNTAX_COLORS.string
            if ce then
                if segments then addSegment(segments, pos, ce, color) end
                pos = ce + 1
                state = nil
            else
                if segments then addSegment(segments, pos, len, color) end
                pos = len + 1
            end
        else
            local ch = text:sub(pos, pos)

            -- Whitespace
            local _, wsEnd = text:find("^%s+", pos)
            if wsEnd then
                if segments then addSegment(segments, pos, wsEnd, SYNTAX_COLORS.text) end
                pos = wsEnd + 1

            -- Comment (-- or --[=[)
            elseif ch == "-" and text:sub(pos, pos + 1) == "--" then
                local eq = text:match("^%-%-%[(=*)%[", pos)
                if eq then
                    local closePat = "]" .. eq .. "]"
                    local _, ce = text:find(closePat, pos + 4 + #eq, true)
                    if ce then
                        if segments then addSegment(segments, pos, ce, SYNTAX_COLORS.comment) end
                        pos = ce + 1
                    else
                        if segments then addSegment(segments, pos, len, SYNTAX_COLORS.comment) end
                        pos = len + 1
                        state = { kind = "comment", eq = #eq }
                    end
                else
                    if segments then addSegment(segments, pos, len, SYNTAX_COLORS.comment) end
                    pos = len + 1
                end

            -- Long string ([=[ ... ]=])
            elseif ch == "[" and text:match("^%[(=*)%[", pos) then
                local eq = text:match("^%[(=*)%[", pos)
                local closePat = "]" .. eq .. "]"
                local _, ce = text:find(closePat, pos + 2 + #eq, true)
                if ce then
                    if segments then addSegment(segments, pos, ce, SYNTAX_COLORS.string) end
                    pos = ce + 1
                else
                    if segments then addSegment(segments, pos, len, SYNTAX_COLORS.string) end
                    pos = len + 1
                    state = { kind = "string", eq = #eq }
                end

            -- Quoted string ("..." or '...')
            elseif ch == '"' or ch == "'" then
                local i = pos + 1
                while i <= len do
                    local c = text:sub(i, i)
                    if c == "\\" then
                        i = i + 2
                    elseif c == ch then
                        break
                    else
                        i = i + 1
                    end
                end
                local endPos = math.min(i, len)
                if segments then addSegment(segments, pos, endPos, SYNTAX_COLORS.string) end
                pos = endPos + 1

            -- Numbers
            elseif ch:match("%d") or (ch == "." and text:sub(pos + 1, pos + 1):match("%d")) then
                local _, ne = text:find("^0[xX][%da-fA-F]+", pos)
                if not ne then
                    _, ne = text:find("^%d+%.?%d*", pos)
                    if not ne then
                        _, ne = text:find("^%.%d+", pos)
                    end
                    if ne then
                        local _, expEnd = text:find("^[eE][%+%-]?%d+", ne + 1)
                        if expEnd then ne = expEnd end
                    end
                end
                ne = ne or pos
                if segments then addSegment(segments, pos, ne, SYNTAX_COLORS.number) end
                pos = ne + 1

            -- Identifiers / keywords / builtins / function calls
            elseif ch:match("[%a_]") then
                local _, ie = text:find("^[%a_][%w_]*", pos)
                if segments then
                    local word = text:sub(pos, ie)
                    local color = SYNTAX_COLORS.text
                    if LUA_KEYWORDS[word] then
                        color = SYNTAX_COLORS.keyword
                    elseif LUA_CONSTANTS[word] then
                        color = SYNTAX_COLORS.constant
                    elseif LUA_BUILTINS[word] then
                        color = SYNTAX_COLORS.builtin
                    elseif text:match("^%s*%(", ie + 1) then
                        color = SYNTAX_COLORS.func
                    end
                    addSegment(segments, pos, ie, color)
                end
                pos = ie + 1

            -- Operators & punctuation
            else
                local _, oe = text:find("^%.%.%.?", pos)
                if not oe then
                    _, oe = text:find("^[=~<>]=", pos)
                end
                if not oe then
                    _, oe = text:find("^[%+%-%*/%%%^#=~<>%(%)%{%}%[%];:,%.]", pos)
                end
                if oe then
                    if segments then addSegment(segments, pos, oe, SYNTAX_COLORS.operator) end
                    pos = oe + 1
                else
                    if segments then addSegment(segments, pos, pos, SYNTAX_COLORS.text) end
                    pos = pos + 1
                end
            end
        end
    end

    return segments, state
end

local function tokenizeJsonLine(text)
    local segments = {}
    local len = #text
    local pos = 1

    while pos <= len do
        local ch = text:sub(pos, pos)
        local _, wsEnd = text:find("^%s+", pos)
        if wsEnd then
            addSegment(segments, pos, wsEnd, SYNTAX_COLORS.text)
            pos = wsEnd + 1
        elseif ch == '"' then
            local i = pos + 1
            while i <= len do
                local c = text:sub(i, i)
                if c == "\\" then
                    i = i + 2
                elseif c == '"' then
                    break
                else
                    i = i + 1
                end
            end
            local endPos = math.min(i, len)
            local color = text:match("^%s*:", endPos + 1) and SYNTAX_COLORS.builtin or SYNTAX_COLORS.string
            addSegment(segments, pos, endPos, color)
            pos = endPos + 1
        elseif ch == "-" or ch:match("%d") then
            local _, ne = text:find("^%-?%d+%.?%d*", pos)
            if ne then
                local _, expEnd = text:find("^[eE][%+%-]?%d+", ne + 1)
                if expEnd then ne = expEnd end
                addSegment(segments, pos, ne, SYNTAX_COLORS.number)
                pos = ne + 1
            else
                addSegment(segments, pos, pos, SYNTAX_COLORS.operator)
                pos = pos + 1
            end
        elseif ch:match("[%a]") then
            local _, ie = text:find("^%a+", pos)
            local word = text:sub(pos, ie)
            local color = (word == "true" or word == "false" or word == "null")
                and SYNTAX_COLORS.constant or SYNTAX_COLORS.text
            addSegment(segments, pos, ie, color)
            pos = ie + 1
        elseif ch:match("[%{%}%[%]:,]") then
            addSegment(segments, pos, pos, SYNTAX_COLORS.operator)
            pos = pos + 1
        else
            addSegment(segments, pos, pos, SYNTAX_COLORS.text)
            pos = pos + 1
        end
    end

    return segments
end

local function writeHighlightedSlice(text, segments, chunkStart, chunkEnd)
    if not segments or #segments == 0 then
        term.setTextColor(SYNTAX_COLORS.text)
        term.write(text:sub(chunkStart, chunkEnd))
        return
    end

    for _, seg in ipairs(segments) do
        if seg.e >= chunkStart and seg.s <= chunkEnd then
            local s = math.max(seg.s, chunkStart)
            local e = math.min(seg.e, chunkEnd)
            term.setTextColor(seg.color)
            term.write(text:sub(s, e))
        elseif seg.s > chunkEnd then
            break
        end
    end
end

-- Load file
if fs.exists(filename) then
    local file = fs.open(filename, "r")
    if file then
        local content = file.readAll() or ""
        file.close()

        lines = {}
        for line in (content .. "\n"):gmatch("(.-)\n") do
            lines[#lines + 1] = line:gsub("\r$", "")
        end

        if #lines == 0 then lines = {""} end
    end
end

local function save()
    local file = fs.open(filename, "w")
    if file then
        file.write(table.concat(lines, "\n"))
        file.close()
        message = '"' .. filename .. '" saved'
    else
        message = 'Error: could not save "' .. filename .. '"'
    end
end

local function clamp()
    y = math.max(1, math.min(y, #lines))
    local maxX = (mode == "INSERT") and (#lines[y] + 1) or math.max(1, #lines[y])
    x = math.max(1, math.min(x, maxX))
end

local function getLineVisualRows(lineIdx, textWidth)
    local len = #lines[lineIdx]
    if lineIdx == y and x > len then
        len = x
    end
    if len == 0 then
        return 1
    end
    return math.floor((len - 1) / textWidth) + 1
end

local function redraw()
    local w, h = term.getSize()
    local contentHeight = math.max(1, h - 2)
    local gutterWidth = math.max(3, #tostring(#lines)) + 1
    local textWidth = math.max(1, w - gutterWidth)

    term.setCursorBlink(false)

    -- Compute total visual rows and cursor visual row (1-based)
    local totalVisualRows = 0
    local cursorVisualY = 1
    for i = 1, #lines do
        local rows = getLineVisualRows(i, textWidth)
        if i == y then
            cursorVisualY = totalVisualRows + math.floor((x - 1) / textWidth) + 1
        end
        totalVisualRows = totalVisualRows + rows
    end

    -- Adjust vertical scroll (0-based visual row offset)
    if scroll > math.max(0, totalVisualRows - contentHeight) then
        scroll = math.max(0, totalVisualRows - contentHeight)
    end
    if cursorVisualY <= scroll then
        scroll = cursorVisualY - 1
    elseif cursorVisualY > scroll + contentHeight then
        scroll = cursorVisualY - contentHeight
    end
    if scroll < 0 then scroll = 0 end

    -- Render wrapped text lines
    local currentVisualRow = 1
    local lastScreenRow = 0
    local numFormat = "%" .. (gutterWidth - 1) .. "d "
    local blankGutter = string.rep(" ", gutterWidth)
    local useHighlight = hasColor and syntax ~= "none"
    local luaState = nil

    for lineIdx = 1, #lines do
        local rows = getLineVisualRows(lineIdx, textWidth)
        local lineEndRow = currentVisualRow + rows - 1
        local isVisible = lineEndRow >= scroll + 1 and currentVisualRow <= scroll + contentHeight

        local segments = nil
        if useHighlight then
            if syntax == "lua" then
                segments, luaState = tokenizeLuaLine(lines[lineIdx], luaState, isVisible)
            elseif syntax == "json" and isVisible then
                segments = tokenizeJsonLine(lines[lineIdx])
            end
        end

        if isVisible then
            local text = lines[lineIdx]
            for sub = 0, rows - 1 do
                local vRow = currentVisualRow + sub
                if vRow >= scroll + 1 and vRow <= scroll + contentHeight then
                    local screenRow = vRow - scroll
                    lastScreenRow = screenRow

                    term.setCursorPos(1, screenRow)
                    term.setBackgroundColor(colors.black)
                    term.clearLine()

                    term.setTextColor(colors.gray)
                    if sub == 0 then
                        term.write(string.format(numFormat, lineIdx))
                    else
                        term.write(blankGutter)
                    end

                    local chunkStart = sub * textWidth + 1
                    local chunkEnd = chunkStart + textWidth - 1
                    if segments then
                        writeHighlightedSlice(text, segments, chunkStart, chunkEnd)
                    else
                        term.setTextColor(colors.white)
                        term.write(text:sub(chunkStart, chunkEnd))
                    end
                end
            end
        end

        currentVisualRow = currentVisualRow + rows
        if currentVisualRow > scroll + contentHeight then
            break
        end
    end

    -- Clear remaining empty rows in content area
    term.setBackgroundColor(colors.black)
    for screenRow = lastScreenRow + 1, contentHeight do
        term.setCursorPos(1, screenRow)
        term.clearLine()
    end

    -- Status bar
    term.setCursorPos(1, h - 1)
    term.setBackgroundColor(colors.blue)
    term.setTextColor(colors.white)
    term.clearLine()
    local status = " " .. filename .. " | " .. mode .. " | " .. y .. ":" .. x
    term.write(status:sub(1, w))

    -- Message / command bar
    term.setCursorPos(1, h)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.yellow)
    term.clearLine()

    local cmdCursorX = 1
    if mode == "COMMAND" then
        local cmdText = ":" .. commandBuffer
        local cmdScroll = math.max(0, #cmdText - (w - 1))
        term.write(cmdText:sub(cmdScroll + 1, cmdScroll + w))
        cmdCursorX = #cmdText - cmdScroll + 1
    else
        local barText = message ~= "" and message or
            "TAB:normal  i:insert  yy:copy  p:paste  :w:save"
        term.write(barText:sub(1, w))
    end

    -- Cursor
    term.setBackgroundColor(colors.black)
    if mode == "COMMAND" then
        term.setTextColor(colors.yellow)
        term.setCursorPos(math.min(cmdCursorX, w), h)
    else
        term.setTextColor(colors.white)
        local cursorX = gutterWidth + ((x - 1) % textWidth) + 1
        local cursorY = math.max(1, math.min(cursorVisualY - scroll, contentHeight))
        term.setCursorPos(math.min(cursorX, w), cursorY)
    end
    term.setCursorBlink(true)
end

local function insertText(text)
    local parts = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do
        parts[#parts + 1] = line:gsub("\r$", "")
    end

    local current = lines[y]
    local before = current:sub(1, x - 1)
    local after = current:sub(x)

    if #parts == 1 then
        lines[y] = before .. parts[1] .. after
        x = x + #parts[1]
    else
        lines[y] = before .. parts[1]

        for i = 2, #parts do
            table.insert(lines, y + i - 1, parts[i])
        end

        lines[y + #parts - 1] =
            lines[y + #parts - 1] .. after

        y = y + #parts - 1
        x = #parts[#parts] + 1
    end
end

local function backspace()
    if x > 1 then
        local line = lines[y]
        lines[y] = line:sub(1, x - 2) .. line:sub(x)
        x = x - 1
    elseif y > 1 then
        local previousLength = #lines[y - 1]
        lines[y - 1] = lines[y - 1] .. lines[y]
        table.remove(lines, y)
        y = y - 1
        x = previousLength + 1
    end
end

local function newLine()
    local line = lines[y]
    local before = line:sub(1, x - 1)
    local after = line:sub(x)

    lines[y] = before
    table.insert(lines, y + 1, after)

    y = y + 1
    x = 1
end

local function deleteLine()
    table.remove(lines, y)
    if #lines == 0 then lines = {""} end
    clamp()
end

local function pasteLines()
    if #clipboard == 0 then return end

    for i = 1, #clipboard do
        table.insert(lines, y + i, clipboard[i])
    end

    y = y + 1
    x = 1
end

local function command(cmd)
    cmd = cmd:gsub("^%s+", ""):gsub("%s+$", "")

    if cmd == "w" then
        save()
    elseif cmd == "q" then
        running = false
    elseif cmd == "wq" then
        save()
        running = false
    elseif cmd == "q!" then
        running = false
    elseif cmd:match("^w%s+") then
        filename = cmd:match("^w%s+(.+)")
        syntax = detectSyntax(filename)
        save()
    elseif cmd == "syntax off" then
        syntax = "none"
        message = "Syntax highlighting off"
    elseif cmd == "syntax on" then
        syntax = detectSyntax(filename)
        if syntax == "none" then syntax = "lua" end
        message = "Syntax: " .. syntax
    elseif cmd == "syntax lua" or cmd == "syntax json" then
        syntax = cmd:match("^syntax%s+(.+)")
        message = "Syntax: " .. syntax
    else
        message = "Unknown command: " .. cmd
    end
end

redraw()

while running do
    local event, a = os.pullEvent()
    local shouldRedraw = false

    if event == "term_resize" then
        shouldRedraw = true

    elseif event == "paste" then
        if mode == "INSERT" then
            insertText(a)
            message = "Pasted"
            shouldRedraw = true
        end

    elseif event == "char" then
        shouldRedraw = true
        if mode == "INSERT" then
            insertText(a)

        elseif mode == "COMMAND" then
            commandBuffer = commandBuffer .. a

        else
            if a == "i" then
                mode = "INSERT"

            elseif a == "a" then
                mode = "INSERT"
                x = x + 1
                clamp()

            elseif a == "o" then
                x = #lines[y] + 1
                newLine()
                mode = "INSERT"

            elseif a == "x" then
                local line = lines[y]
                lines[y] = line:sub(1, x - 1) ..
                    line:sub(x + 1)
                clamp()

            elseif a == "p" then
                pasteLines()

            elseif a == "y" then
                if pending == "y" then
                    clipboard = {lines[y]}
                    pending = ""
                    message = "1 line yanked"
                else
                    pending = "y"
                end

            elseif a == "d" then
                if pending == "d" then
                    deleteLine()
                    pending = ""
                    message = "1 line deleted"
                else
                    pending = "d"
                end

            elseif a == ":" then
                mode = "COMMAND"
                commandBuffer = ""

            else
                pending = ""
            end
        end

    elseif event == "key" then

        -- INSERT MODE
        if mode == "INSERT" then
            if a == keys.left then
                x = math.max(1, x - 1)
                shouldRedraw = true

            elseif a == keys.right then
                x = math.min(#lines[y] + 1, x + 1)
                shouldRedraw = true

            elseif a == keys.up then
                y = math.max(1, y - 1)
                clamp()
                shouldRedraw = true

            elseif a == keys.down then
                y = math.min(#lines, y + 1)
                clamp()
                shouldRedraw = true

            elseif a == keys.backspace then
                backspace()
                shouldRedraw = true

            elseif a == keys.enter then
                newLine()
                shouldRedraw = true

            elseif a == keys.delete then
                local line = lines[y]
                lines[y] = line:sub(1, x - 1) ..
                    line:sub(x + 1)
                shouldRedraw = true

            elseif a == keys.tab then
                mode = "NORMAL"
                x = math.max(1, x - 1)
                clamp()
                message = "NORMAL mode"
                shouldRedraw = true

            end

        -- COMMAND MODE
        elseif mode == "COMMAND" then
            if a == keys.enter then
                command(commandBuffer)
                mode = "NORMAL"
                shouldRedraw = true

            elseif a == keys.backspace then
                commandBuffer = commandBuffer:sub(1, -2)
                shouldRedraw = true

            elseif a == keys.tab then
                mode = "NORMAL"
                message = "Command cancelled"
                shouldRedraw = true
            end

        -- NORMAL MODE
        else
            if a == keys.left then
                x = math.max(1, x - 1)
                shouldRedraw = true

            elseif a == keys.right then
                x = math.min(math.max(1, #lines[y]), x + 1)
                shouldRedraw = true

            elseif a == keys.up then
                y = math.max(1, y - 1)
                clamp()
                shouldRedraw = true

            elseif a == keys.down then
                y = math.min(#lines, y + 1)
                clamp()
                shouldRedraw = true

            elseif a == keys.home then
                x = 1
                shouldRedraw = true

            elseif a == keys["end"] then
                x = math.max(1, #lines[y])
                shouldRedraw = true

            elseif a == keys.pageUp then
                y = math.max(1, y - 10)
                clamp()
                shouldRedraw = true

            elseif a == keys.pageDown then
                y = math.min(#lines, y + 10)
                clamp()
                shouldRedraw = true
            end
        end
    end

    if shouldRedraw and running then
        if mode == "COMMAND" then
            message = ":" .. commandBuffer
        end
        redraw()
    end
end

term.setCursorBlink(false)
term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
print("Exited Vim.")
