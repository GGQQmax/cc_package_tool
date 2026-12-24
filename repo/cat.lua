-- @version 1.0.0
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax
-- @completion file...

local args = { ... }
if #args == 0 then print("Usage: cat <file...>") return end

for _, arg in ipairs(args) do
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
