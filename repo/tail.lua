-- @version 1.0.1
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax
-- @completion file...

local args = { ... }
local n, file = 10, args[1]

if args[1] == "-n" and tonumber(args[2]) then
  n, file = tonumber(args[2]), args[3]
elseif type(args[1]) == "number" then
  n, file = args[1], args[2]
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
