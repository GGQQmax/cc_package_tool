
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

    for lineIdx = 1, #lines do
        local rows = getLineVisualRows(lineIdx, textWidth)
        local lineEndRow = currentVisualRow + rows - 1

        if lineEndRow >= scroll + 1 and currentVisualRow <= scroll + contentHeight then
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

                    term.setTextColor(colors.white)
                    local chunkStart = sub * textWidth + 1
                    local chunkEnd = chunkStart + textWidth - 1
                    term.write(text:sub(chunkStart, chunkEnd))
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
        save()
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
