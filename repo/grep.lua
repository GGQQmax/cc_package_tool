-- @version 1.0.0
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax
-- @completion none file...

local args = { ... }
if #args < 2 then print("Usage: grep <pattern> <file...>") return end

local pat = args[1]
for i = 2, #args do
  local p = shell.resolve(args[i])
  if fs.exists(p) and not fs.isDir(p) then
    local f = fs.open(p, "r")
    local ln = 0
    while true do
      local line = f.readLine()
      if not line then break end
      ln = ln + 1
      if line:find(pat) then
        local prefix = (#args > 2) and (args[i] .. ":" .. ln .. ":") or ""
        print(prefix .. line)
      end
    end
    f.close()
  else
    printError("grep: " .. args[i] .. ": No such file")
  end
end
