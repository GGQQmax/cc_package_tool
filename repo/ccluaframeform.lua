-- @version 1.0.0
-- @description CC-LuaFrameForm UI framework library for CC:Tweaked
-- @author ggqqmax

local LuaFrameForm = {}

-- ------------------------------------------------------------
-- Drawing Helpers
-- ------------------------------------------------------------
local function fillRect(screen, x, y, w, h, bg, fg, ch)
    screen.setBackgroundColor(bg)
    if fg then screen.setTextColor(fg) end
    local row = string.rep(ch or " ", math.max(0, w))
    for dy = 0, h - 1 do
        screen.setCursorPos(x, y + dy)
        screen.write(row)
    end
end

local function clampText(str, maxLen)
    str = tostring(str or "")
    if #str > maxLen then return string.sub(str, 1, math.max(0, maxLen)) end
    return str
end

local function drawAlignedText(screen, x, y, w, text, align, bg, fg)
    local s = clampText(text, w)
    local ox = x
    if align == "center" then
        ox = x + math.floor((w - #s) / 2)
    elseif align == "right" then
        ox = x + (w - #s)
    end
    screen.setBackgroundColor(bg)
    screen.setTextColor(fg)
    screen.setCursorPos(ox, y)
    screen.write(s)
end

local function hitTest(c, px, py)
    return c.visible ~= false
        and px >= c.x and px <= c.x + c.w - 1
        and py >= c.y and py <= c.y + c.h - 1
end

LuaFrameForm.fillRect = fillRect
LuaFrameForm.clampText = clampText
LuaFrameForm.drawAlignedText = drawAlignedText
LuaFrameForm.hitTest = hitTest

-- ------------------------------------------------------------
-- Component Renderers
-- ------------------------------------------------------------
local renderers = {}

function renderers.panel(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    if c.border == "single" and c.w >= 2 and c.h >= 2 then
        screen.setBackgroundColor(c.bgColor)
        screen.setTextColor(c.borderColor)
        screen.setCursorPos(c.x, c.y)
        screen.write("+" .. string.rep("-", c.w - 2) .. "+")
        screen.setCursorPos(c.x, c.y + c.h - 1)
        screen.write("+" .. string.rep("-", c.w - 2) .. "+")
        for dy = 1, c.h - 2 do
            screen.setCursorPos(c.x, c.y + dy)
            screen.write("|")
            screen.setCursorPos(c.x + c.w - 1, c.y + dy)
            screen.write("|")
        end
    end
    if c.showTitle and c.title and #c.title > 0 then
        local titleStr = " " .. clampText(c.title, math.max(0, c.w - 4)) .. " "
        screen.setBackgroundColor(c.bgColor)
        screen.setTextColor(c.fgColor)
        screen.setCursorPos(c.x + 2, c.y)
        screen.write(titleStr)
    end
end

function renderers.window(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    fillRect(screen, c.x, c.y, c.w, 1, c.accentColor, c.titleFgColor, " ")
    local titleW = c.showClose and math.max(0, c.w - 4) or math.max(0, c.w - 2)
    screen.setCursorPos(c.x + 1, c.y)
    screen.write(clampText(c.title, titleW))
    if c.showClose and c.w >= 4 then
        screen.setBackgroundColor(colors.red)
        screen.setTextColor(colors.white)
        screen.setCursorPos(c.x + c.w - 3, c.y)
        screen.write(" X ")
    end
end

function renderers.label(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    drawAlignedText(screen, c.x, c.y, c.w, c.text, c.align, c.bgColor, c.fgColor)
end

function renderers.button(form, c)
    local screen = form.screen
    local bg = c.pressed and c.activeBgColor or c.bgColor
    fillRect(screen, c.x, c.y, c.w, c.h, bg, c.fgColor, " ")
    local midY = c.y + math.floor((c.h - 1) / 2)
    drawAlignedText(screen, c.x, midY, c.w, c.text, c.align, bg, c.fgColor)
end

function renderers.toggle(form, c)
    local screen = form.screen
    local bg = c.checked and c.activeBgColor or c.bgColor
    local fg = c.checked and c.activeFgColor or c.fgColor
    local txt = c.checked and c.onText or c.text
    fillRect(screen, c.x, c.y, c.w, c.h, bg, fg, " ")
    local midY = c.y + math.floor((c.h - 1) / 2)
    drawAlignedText(screen, c.x, midY, c.w, txt, "center", bg, fg)
end

function renderers.checkbox(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, 1, c.bgColor, c.fgColor, " ")
    screen.setCursorPos(c.x, c.y)
    screen.setBackgroundColor(c.bgColor)
    screen.setTextColor(c.checked and c.accentColor or c.fgColor)
    screen.write(c.checked and "[X]" or "[ ]")
    screen.setTextColor(c.fgColor)
    screen.write(" " .. clampText(c.text, math.max(0, c.w - 4)))
end

function renderers.textfield(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, 1, c.bgColor, c.fgColor, " ")
    screen.setCursorPos(c.x, c.y)
    local isFocused = (form.focused == c)
    if #c.text == 0 and not isFocused then
        screen.setTextColor(c.placeholderColor)
        screen.write(clampText(c.placeholder, c.w))
    else
        screen.setTextColor(c.fgColor)
        local display = c.text
        if isFocused then display = display .. "_" end
        if #display > c.w then display = string.sub(display, #display - c.w + 1) end
        screen.write(display)
    end
end

function renderers.textarea(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    for i = 1, math.min(#c.lines, c.h) do
        screen.setCursorPos(c.x, c.y + i - 1)
        screen.setBackgroundColor(c.bgColor)
        screen.setTextColor(c.fgColor)
        screen.write(clampText(c.lines[i], c.w))
    end
end

function renderers.slider(form, c)
    local screen = form.screen
    local ratio = (c.value - c.min) / math.max(1, c.max - c.min)
    local fillW = math.floor(ratio * c.w + 0.5)
    fillRect(screen, c.x, c.y, c.w, 1, c.bgColor, c.fgColor, "-")
    if fillW > 0 then
        fillRect(screen, c.x, c.y, fillW, 1, c.accentColor, c.fgColor, "=")
    end
    local knobX = c.x + math.max(0, math.min(c.w - 1, fillW - 1))
    screen.setCursorPos(knobX, c.y)
    screen.setBackgroundColor(c.fgColor)
    screen.setTextColor(c.bgColor)
    screen.write("|")
end

function renderers.progressbar(form, c)
    local screen = form.screen
    local ratio = math.max(0, math.min(1, (c.value - c.min) / math.max(1, c.max - c.min)))
    local fillW = math.floor(ratio * c.w + 0.5)
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    if fillW > 0 then
        fillRect(screen, c.x, c.y, fillW, c.h, c.accentColor, c.fgColor, " ")
    end
    if c.showPercent then
        local pct = tostring(math.floor(ratio * 100 + 0.5)) .. "%"
        local midY = c.y + math.floor((c.h - 1) / 2)
        local startX = c.x + math.floor((c.w - #pct) / 2)
        for i = 1, #pct do
            local px = startX + i - 1
            local inFill = (px - c.x) < fillW
            screen.setBackgroundColor(inFill and c.accentColor or c.bgColor)
            screen.setTextColor(c.fgColor)
            screen.setCursorPos(px, midY)
            screen.write(string.sub(pct, i, i))
        end
    end
end

function renderers.listbox(form, c)
    local screen = form.screen
    fillRect(screen, c.x, c.y, c.w, c.h, c.bgColor, c.fgColor, " ")
    for i = 1, math.min(#c.items, c.h) do
        local selected = (i == c.selectedIndex)
        local bg = selected and c.accentColor or c.bgColor
        local fg = selected and c.selectedFgColor or c.fgColor
        fillRect(screen, c.x, c.y + i - 1, c.w, 1, bg, fg, " ")
        screen.setCursorPos(c.x + 1, c.y + i - 1)
        screen.write(clampText(c.items[i], math.max(0, c.w - 1)))
    end
end

LuaFrameForm.renderers = renderers

-- ------------------------------------------------------------
-- Form Object
-- ------------------------------------------------------------
local Form = {}
Form.__index = Form

function LuaFrameForm.new(opts)
    opts = opts or {}
    local form = setmetatable({
        screen = opts.screen or term.current(),
        title = opts.title or "Form",
        width = opts.width or 51,
        height = opts.height or 19,
        bgColor = opts.bgColor or colors.black,
        updateEnabled = opts.updateEnabled ~= false,
        updateInterval = opts.updateInterval or 5,
        running = true,
        focused = nil,
        components = {},
        byName = {},
        onInit = opts.onInit,
        onUpdate = opts.onUpdate,
    }, Form)
    return form
end

function Form:addComponent(comp)
    table.insert(self.components, comp)
    if comp.name then
        self.byName[comp.name] = comp
    end
    return comp
end

function Form:draw()
    local screen = self.screen
    screen.setBackgroundColor(self.bgColor)
    screen.clear()
    for _, c in ipairs(self.components) do
        if c.visible ~= false and renderers[c.type] then
            renderers[c.type](self, c)
        end
    end
end

function Form:handlePointer(px, py)
    self.focused = nil
    -- Walk top-most components first
    for i = #self.components, 1, -1 do
        local c = self.components[i]
        if hitTest(c, px, py) then
            if c.type == "button" then
                c.pressed = true; self:draw(); sleep(0.08); c.pressed = false; self:draw()
                if c.onClick then c:onClick() end
                return
            elseif c.type == "toggle" or c.type == "checkbox" then
                c.checked = not c.checked
                if c.onChange then c:onChange(c.checked) end
                return
            elseif c.type == "textfield" then
                self.focused = c
                return
            elseif c.type == "slider" then
                local ratio = (px - c.x) / math.max(1, c.w - 1)
                c.value = math.floor(c.min + ratio * (c.max - c.min) + 0.5)
                if c.onChange then c:onChange(c.value) end
                return
            elseif c.type == "listbox" then
                local idx = (py - c.y) + 1
                if idx >= 1 and idx <= #c.items then
                    c.selectedIndex = idx
                    if c.onChange then c:onChange(c.items[idx], idx) end
                end
                return
            elseif c.type == "window" and c.showClose and py == c.y and px >= c.x + c.w - 3 then
                if c.onClose then c:onClose() end
                return
            end
        end
    end
end

function Form:close()
    self.running = false
end

function Form:run()
    self.running = true
    if self.onInit then
        self.onInit(self)
    end
    local tickCount = 0
    local updateTimer = nil
    if self.updateEnabled and self.onUpdate then
        updateTimer = os.startTimer(math.max(0.05, self.updateInterval))
    end
    while self.running do
        self:draw()
        local ev, p1, p2, p3 = os.pullEvent()
        if ev == "mouse_click" or ev == "mouse_drag" then
            self:handlePointer(p2, p3)
        elseif ev == "timer" and updateTimer and p1 == updateTimer then
            tickCount = tickCount + 1
            if self.onUpdate then
                self.onUpdate(self, tickCount)
            end
            if self.updateEnabled and self.onUpdate then
                updateTimer = os.startTimer(math.max(0.05, self.updateInterval))
            else
                updateTimer = nil
            end
        elseif ev == "char" and self.focused then
            local f = self.focused
            f.text = f.text .. p1
            if f.onChange then f:onChange(f.text) end
        elseif ev == "key" then
            if self.focused then
                local f = self.focused
                if p1 == keys.backspace then
                    f.text = string.sub(f.text, 1, math.max(0, #f.text - 1))
                    if f.onChange then f:onChange(f.text) end
                elseif p1 == keys.enter then
                    if f.onSubmit then f:onSubmit(f.text) end
                    self.focused = nil
                elseif p1 == keys.escape then
                    self.focused = nil
                end
            elseif p1 == keys.q then
                self.running = false
            end
        end
    end
    local screen = self.screen
    screen.setBackgroundColor(colors.black)
    screen.setTextColor(colors.white)
    screen.clear()
    screen.setCursorPos(1, 1)
end

return LuaFrameForm
