-- @version 1.0.0
-- @description Why this is missing on CC:Tweaked
-- @author ggqqmax
-- @completion file...

local args = { ... }
if #args == 0 then print("Usage: touch <file...>") return end

for _, arg in ipairs(args) do
  local p = shell.resolve(arg)
  if not fs.exists(p) then
    local f = fs.open(p, "w")
    if f then f.close() else printError("touch: cannot create " .. arg) end
  end
end
