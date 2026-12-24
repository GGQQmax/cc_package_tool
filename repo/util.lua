-- @version 1.0.0
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax

local args = { ... }

local cmds = {}

function cmds.pwd()
  print("/" .. shell.dir())
end

function cmds.cat(...)
  local files = { ... }
  if #files == 0 then print("Usage: cat <file...>") return end
  for _, arg in ipairs(files) do
    local p = shell.resolve(arg)
    if not fs.exists(p) then
      printError("cat: " .. arg .. ": No such file")
    elseif fs.isDir(p) then
      printError("cat: " .. arg .. ": Is a directory")
    else
      local f = fs.open(p, "r")
      local s = f.readAll()
      f.close()
      write(s)
      if #s > 0 and s:sub(-1) ~= "\n" then print() end
    end
  end
end

function cmds.touch(...)
  local files = { ... }
  if #files == 0 then print("Usage: touch <file...>") return end
  for _, arg in ipairs(files) do
    local p = shell.resolve(arg)
    if not fs.exists(p) then
      local f = fs.open(p, "w")
      if f then f.close() else printError("touch: cannot create " .. arg) end
    end
  end
end

function cmds.head(...)
  local a = { ... }
  local n, file = 10, a[1]
  if a[1] == "-n" and tonumber(a[2]) then
    n, file = tonumber(a[2]), a[3]
  end
  if not file then print("Usage: head [-n lines] <file>") return end
  local p = shell.resolve(file)
  if not fs.exists(p) or fs.isDir(p) then printError("head: invalid file") return end
  local f = fs.open(p, "r")
  for i = 1, n do
    local line = f.readLine()
    if not line then break end
    print(line)
  end
  f.close()
end

function cmds.tail(...)
  local a = { ... }
  local n, file = 10, a[1]
  if a[1] == "-n" and tonumber(a[2]) then
    n, file = tonumber(a[2]), a[3]
  end
  if not file then print("Usage: tail [-n lines] <file>") return end
  local p = shell.resolve(file)
  if not fs.exists(p) or fs.isDir(p) then printError("tail: invalid file") return end
  local f = fs.open(p, "r")
  local lines = {}
  while true do
    local line = f.readLine()
    if not line then break end
    table.insert(lines, line)
  end
  f.close()
  for i = math.max(1, #lines - n + 1), #lines do
    print(lines[i])
  end
end

function cmds.grep(...)
  local a = { ... }
  if #a < 2 then print("Usage: grep <pattern> <file...>") return end
  local pat = a[1]
  for i = 2, #a do
    local p = shell.resolve(a[i])
    if fs.exists(p) and not fs.isDir(p) then
      local f = fs.open(p, "r")
      local ln = 0
      while true do
        local line = f.readLine()
        if not line then break end
        ln = ln + 1
        if line:find(pat) then
          local prefix = (#a > 2) and (a[i] .. ":" .. ln .. ":") or ""
          print(prefix .. line)
        end
      end
      f.close()
    else
      printError("grep: " .. a[i] .. ": No such file")
    end
  end
end

function cmds.wc(...)
  local files = { ... }
  if #files == 0 then print("Usage: wc <file...>") return end
  for _, arg in ipairs(files) do
    local p = shell.resolve(arg)
    if fs.exists(p) and not fs.isDir(p) then
      local f = fs.open(p, "r")
      local s = f.readAll()
      f.close()
      local _, lines = s:gsub("\n", "")
      local _, words = s:gsub("%S+", "")
      print(string.format(" %d %d %d %s", lines, words, #s, arg))
    else
      printError("wc: " .. arg .. ": No such file")
    end
  end
end

-- Dispatch by invoked name (if aliased) or first subcommand argument
local invoked = fs.getName(shell.getRunningProgram()):gsub("%.lua$", "")

if cmds[invoked] then
  cmds[invoked](table.unpack(args))
elseif args[1] and cmds[args[1]] then
  local sub = table.remove(args, 1)
  cmds[sub](table.unpack(args))
else
  print("Usage: " .. invoked .. " <command> [args...]")
  print("Commands: pwd, cat, touch, head, tail, grep, wc")
end
