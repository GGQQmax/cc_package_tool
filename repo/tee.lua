-- @version 1.1.0
-- @description save the output of a command to a file while displaying it, similar to bash's `tee`
-- @author ggqqmax
-- @completion file program arguments...

local args = { ... }
if #args < 2 then
    print("Usage: outputsaveas <file> <program> [arguments...]")
    return
end

local filepath = args[1]
local program = args[2]
local program_args = { table.unpack(args, 3) }

local output_buffer = {}
local current_term = term.current()

-- Create a redirect target that mirrors everything to current_term
local redirect_target = {}
for k, v in pairs(current_term) do
    redirect_target[k] = v
end

-- Intercept normal write: save to buffer AND draw to screen
redirect_target.write = function(text)
    local str = tostring(text)
    table.insert(output_buffer, str)
    current_term.write(str)
end

-- Intercept colored blit: save to buffer AND draw to screen
redirect_target.blit = function(text, textColor, bgColor)
    local str = tostring(text)
    table.insert(output_buffer, str)
    current_term.blit(str, textColor, bgColor)
end

-- Track cursor newlines when programs move down a line
redirect_target.setCursorPos = function(x, y)
    local _, old_y = current_term.getCursorPos()
    if y > old_y then
        table.insert(output_buffer, string.rep("\n", y - old_y))
    end
    current_term.setCursorPos(x, y)
end

-- Also track scrolling (essential when output exceeds screen height)
redirect_target.scroll = function(n)
    if n > 0 then
        table.insert(output_buffer, string.rep("\n", n))
    end
    current_term.scroll(n)
end

-- Redirect, run the target program safely, and restore terminal
term.redirect(redirect_target)
local ok, err = pcall(function()
    shell.run(program, table.unpack(program_args))
end)
term.redirect(current_term)

if not ok then
    printError(err)
end

-- Convert collected table into text and write to file
local final_text = table.concat(output_buffer)

local handle = fs.open(filepath, "w")
if handle then
    handle.write(final_text)
    handle.close()
else
    printError("Could not open file for writing: " .. filepath)
end
