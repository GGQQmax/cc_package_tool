-- @version 1.0.0
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax
-- @completion file...

local args = { ... }
local n, file = 10, args[1]

if args[1] == "-n" and tonumber(args[2]) then
  n, file = tonumber(args[2]), args[3]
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
