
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

-- Load file
if fs.exists(filename) then
    local file = fs.open(filename, "r")
    local content = file.readAll()
    file.close()

    lines = {}
    for line in (content .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
    end

    if #lines == 0 then lines = {""} end
end

local function save()
    local file = fs.open(filename, "w")
    file.write(table.concat(lines, "\n"))
    file.close()
    message = '"' .. filename .. '" saved'
end

local function clamp()
    y = math.max(1, math.min(y, #lines))
    x = math.max(1, math.min(x, #lines[y] + 1))
end

local function redraw()
    local w, h = term.getSize()
    local contentHeight = h - 2

    if y <= scroll then scroll = y - 1 end
    if y > scroll + contentHeight then
        scroll = y - contentHeight
    end

    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    term.clear()

    for i = 1, contentHeight do
        local lineNum = i + scroll
        if lines[lineNum] then
            term.setCursorPos(1, i)
            term.setTextColor(colors.gray)
            term.write(string.format("%3d ", lineNum))
            term.setTextColor(colors.white)
            term.write(lines[lineNum]:sub(1, w - 4))
        end
    end

    -- Status bar
    term.setCursorPos(1, h - 1)
    term.setBackgroundColor(colors.blue)
    term.setTextColor(colors.white)
    term.clearLine()
    term.write(" " .. filename .. " | " .. mode ..
        " | " .. y .. ":" .. x)

    term.setCursorPos(1, h)
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.yellow)
    term.clearLine()
    term.write(message ~= "" and message or
        "TAB:normal  i:insert  yy:copy  p:paste  :w:save")

    -- Cursor
    term.setBackgroundColor(colors.black)
    term.setTextColor(colors.white)
    local cursorX = math.min(x + 3, w)
    local cursorY = math.max(1, math.min(y - scroll, h - 2))
    term.setCursorPos(cursorX, cursorY)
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

local pending = ""
local commandBuffer = ""

redraw()

while running do
    local event, a = os.pullEvent()

    if event == "term_resize" then
        redraw()

    elseif event == "paste" then
        if mode == "INSERT" then
            insertText(a)
            message = "Pasted"
        end

    elseif event == "char" then
        if mode == "INSERT" then
            insertText(a)

        elseif mode == "COMMAND" then
            commandBuffer = commandBuffer .. a

        else
            if a == "i" then
                mode = "INSERT"

            elseif a == "a" then
                x = x + 1
                clamp()
                mode = "INSERT"

            elseif a == "o" then
                x = #lines[y] + 1
                newLine()
                mode = "INSERT"

            elseif a == "x" then
                local line = lines[y]
                lines[y] = line:sub(1, x - 1) ..
                    line:sub(x + 1)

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

            elseif a == keys.right then
                x = math.min(#lines[y] + 1, x + 1)

            elseif a == keys.up then
                y = math.max(1, y - 1)
                clamp()

            elseif a == keys.down then
                y = math.min(#lines, y + 1)
                clamp()

            elseif a == keys.backspace then
                backspace()

            elseif a == keys.enter then
                newLine()

            elseif a == keys.delete then
                local line = lines[y]
                lines[y] = line:sub(1, x - 1) ..
                    line:sub(x + 1)

            elseif a == keys.tab then
                mode = "NORMAL"
                x = math.max(1, x - 1)
                message = "NORMAL mode"

            end

        -- COMMAND MODE
        elseif mode == "COMMAND" then
            if a == keys.enter then
                command(commandBuffer)
                mode = "NORMAL"

            elseif a == keys.backspace then
                commandBuffer = commandBuffer:sub(1, -2)

            elseif a == keys.tab then
                mode = "NORMAL"
                message = "Command cancelled"
            end

        -- NORMAL MODE
        else
            if a == keys.left then
                x = math.max(1, x - 1)

            elseif a == keys.right then
                x = math.min(math.max(1, #lines[y]), x + 1)

            elseif a == keys.up then
                y = math.max(1, y - 1)
                clamp()

            elseif a == keys.down then
                y = math.min(#lines, y + 1)
                clamp()

            elseif a == keys.home then
                x = 1

            elseif a == keys["end"] then
                x = math.max(1, #lines[y])

            elseif a == keys.pageUp then
                y = math.max(1, y - 10)
                clamp()

            elseif a == keys.pageDown then
                y = math.min(#lines, y + 10)
                clamp()
            end
        end
    end

    if mode == "COMMAND" then
        message = ":" .. commandBuffer
    end

    redraw()
end

term.setBackgroundColor(colors.black)
term.setTextColor(colors.white)
term.clear()
term.setCursorPos(1, 1)
print("Exited Vim.")
