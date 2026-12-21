-- UI: Dark/Red "Blox Fruits Script" window, tabs, toggles/sliders/dropdowns, config registry.
-- Tabs/sections carry a sea tag so Sea-2/Sea-3-only features stay hidden in other seas.
local UIS = game:GetService("UserInputService")

local UI = {}
UI.tabs = {}
UI._current = nil
UI._controls = {}
UI._searchQ = ""
UI._currentSea = "Sea1"
UI._seaHooks = {}
UI._pendingDefaults = {}
UI._loadedKeys = {}
UI._activeSlider = nil
local MAX_TOASTS = 4
local BASE_W, BASE_H = 480, 320
local SIDE_W, HEAD_H = 132, 40
local FAB_SIZE = 44
local DRAG_THRESHOLD = 6

local function register(page, title, api)
    if page and title and api and api.Get and api.Set then
        local key = page.Name .. "/" .. title
        local origSet = api.Set
        UI._controls[key] = {
            get = api.Get,
            set = function(v)
                UI._loadedKeys[key] = true
                return origSet(v)
            end,
        }
    end
end

function UI.flushDefaults()
    local pending = UI._pendingDefaults
    UI._pendingDefaults = {}
    for _, item in ipairs(pending) do
        if not UI._loadedKeys[item.key] and item.api.Get() then
            item.cb(true)
        end
    end
end

-- tag can list several seas ("Sea2,Sea3"); no tag = shown in every sea.
local function seaMatches(tag, sea)
    if not tag then return true end
    return tag == sea or (tag:find(sea, 1, true) ~= nil)
end

local C = {
    bg     = Color3.fromRGB(34, 34, 37),
    side   = Color3.fromRGB(42, 42, 46),
    panel  = Color3.fromRGB(52, 52, 57),
    line   = Color3.fromRGB(80, 80, 86),
    accent = Color3.fromRGB(214, 48, 60),
    text   = Color3.fromRGB(238, 238, 240),
    dim    = Color3.fromRGB(160, 160, 166),
}
local TOGGLE_KEY = Enum.KeyCode.RightShift

local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 6) }, o) end

function UI.build(Core)
    local host = (gethui and gethui()) or game:GetService("CoreGui")
    local gui = new("ScreenGui", {
        Name = "BloxFruitsScript", ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, host)
    UI.gui, UI._core = gui, Core
    Core.onCleanup(function() gui:Destroy() end)

    local root = new("Frame", {
        Name = "Root", Visible = false, Size = UDim2.fromOffset(BASE_W, BASE_H),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.bg, BorderSizePixel = 0,
    }, gui)
    corner(root, 10)
    new("UIStroke", { Color = C.line, Thickness = 1, Transparency = 0.35 }, root)
    local uiScale = new("UIScale", { Scale = 1 }, root)
    UI.root = root

    -- Floating rounded-square toggle button (tap to show/hide menu, drag to move)
    local fab = new("Frame", {
        Name = "ToggleFAB", Size = UDim2.fromOffset(FAB_SIZE, FAB_SIZE),
        Position = UDim2.new(0, 14, 0.28, 0), AnchorPoint = Vector2.new(0, 0),
        BackgroundColor3 = C.bg, BorderSizePixel = 0, ZIndex = 20,
    }, gui)
    corner(fab, 12)
    local fabStroke = new("UIStroke", { Color = C.accent, Thickness = 1.5, Transparency = 0.1 }, fab)
    local fabLabel = new("TextLabel", {
        Text = "NH", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.text,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 21,
    }, fab)
    local fabScale = new("UIScale", { Scale = 1 }, fab)
    UI.fab = fab

    local function viewport()
        local cam = workspace.CurrentCamera
        return cam and cam.ViewportSize or Vector2.new(1280, 720)
    end
    local function clampFabPos(x, y)
        local vp = viewport()
        local s = fabScale.Scale
        local sz = FAB_SIZE * s
        return math.clamp(x, 4, math.max(4, vp.X - sz - 4)),
               math.clamp(y, 4, math.max(4, vp.Y - sz - 4))
    end
    local function clampRootPos(pos)
        local vp = viewport()
        local s = uiScale.Scale
        local hw, hh = (BASE_W * s) * 0.5, (BASE_H * s) * 0.5
        local cx = pos.X.Scale * vp.X + pos.X.Offset
        local cy = pos.Y.Scale * vp.Y + pos.Y.Offset
        local nx = math.clamp(cx, hw, math.max(hw, vp.X - hw))
        local ny = math.clamp(cy, hh, math.max(hh, vp.Y - hh))
        return UDim2.fromOffset(nx, ny)
    end
    local function applyScale()
        local vp = viewport()
        local s = math.clamp(math.min((vp.X * 0.9) / BASE_W, (vp.Y * 0.86) / BASE_H), 0.72, 1)
        uiScale.Scale = s
        fabScale.Scale = math.clamp(s + 0.08, 0.85, 1)
        if root.Visible then root.Position = clampRootPos(root.Position) end
        local fx = fab.AbsolutePosition.X
        local fy = fab.AbsolutePosition.Y
        if vp.X > 0 and vp.Y > 0 and (fx > 0 or fy > 0) then
            local cx, cy = clampFabPos(fx, fy)
            fab.Position = UDim2.fromOffset(cx, cy)
        end
    end
    local camConn
    local function bindCamera()
        if camConn then pcall(function() camConn:Disconnect() end); camConn = nil end
        local cam = workspace.CurrentCamera
        if cam then
            camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale)
        end
        applyScale()
    end
    bindCamera()
    Core.track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera))
    Core.onCleanup(function() if camConn then pcall(function() camConn:Disconnect() end); camConn = nil end end)

    local function setMenuVisible(on)
        root.Visible = on
        fabStroke.Color = on and C.accent or C.line
        fabLabel.TextColor3 = on and C.text or C.dim
        fab.BackgroundTransparency = on and 0 or 0.15
        if on then root.Position = clampRootPos(root.Position) end
    end
    UI.setVisible = setMenuVisible
    setMenuVisible(false)

    local header = new("Frame", { Name = "Header", Size = UDim2.new(1, 0, 0, HEAD_H), BackgroundTransparency = 1 }, root)
    new("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, header)
    new("TextLabel", {
        Text = "Nexus Hub", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -88, 1, 0), Position = UDim2.fromOffset(12, 0),
    }, header)

    local function headBtn(txt, color, xOff)
        local b = new("TextButton", {
            Text = txt, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = color,
            AutoButtonColor = true, BackgroundColor3 = C.panel, BorderSizePixel = 0,
            Size = UDim2.fromOffset(24, 24), Position = UDim2.new(1, xOff, 0.5, -12),
        }, header)
        corner(b, 6)
        return b
    end
    local minBtn = headBtn("–", C.text, -60)
    local closeBtn = headBtn("×", C.accent, -30)

    local side = new("Frame", {
        Name = "Side", Size = UDim2.new(0, SIDE_W, 1, -HEAD_H), Position = UDim2.fromOffset(0, HEAD_H),
        BackgroundColor3 = C.side, BorderSizePixel = 0,
    }, root)
    local searchWrap = new("Frame", {
        BackgroundColor3 = C.panel, BorderSizePixel = 0,
        Size = UDim2.new(1, -12, 0, 26), Position = UDim2.fromOffset(6, 6),
    }, side)
    corner(searchWrap, 6)
    local search = new("TextBox", {
        PlaceholderText = "Search...", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text, PlaceholderColor3 = C.dim,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0),
    }, searchWrap)
    local tabList = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
        Size = UDim2.new(1, 0, 1, -38), Position = UDim2.fromOffset(0, 38),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, side)
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, tabList)
    new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 6) }, tabList)
    UI._tabList = tabList

    local content = new("Frame", {
        Name = "Content", Size = UDim2.new(1, -SIDE_W, 1, -HEAD_H), Position = UDim2.fromOffset(SIDE_W, HEAD_H),
        BackgroundTransparency = 1, ClipsDescendants = true,
    }, root)
    UI._pages = content

    Core.track(search:GetPropertyChangedSignal("Text"):Connect(function()
        UI._searchQ = search.Text:lower()
        UI.refreshTabs()
    end))

    local dragging, ds, sp
    local fabDragging, fabMoved, fds, fsp = false, false, nil, nil
    Core.track(header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging, ds, sp = true, i.Position, root.Position
        end
    end))
    Core.track(fab.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            fabDragging, fabMoved, fds, fsp = true, false, i.Position, fab.AbsolutePosition
        end
    end))
    Core.track(UIS.InputChanged:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                local d = i.Position - ds
                root.Position = clampRootPos(UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y))
            elseif fabDragging then
                local dx, dy = i.Position.X - fds.X, i.Position.Y - fds.Y
                if not fabMoved and (dx * dx + dy * dy) >= (DRAG_THRESHOLD * DRAG_THRESHOLD) then
                    fabMoved = true
                end
                if fabMoved then
                    local nx, ny = clampFabPos(fsp.X + dx, fsp.Y + dy)
                    fab.Position = UDim2.fromOffset(nx, ny)
                end
            end
            if UI._activeSlider then UI._activeSlider(i.Position.X) end
        end
    end))
    Core.track(UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            if fabDragging then
                local wasTap = not fabMoved
                fabDragging, fabMoved = false, false
                if wasTap then setMenuVisible(not root.Visible) end
            end
            dragging = false
            UI._activeSlider = nil
        end
    end))

    Core.track(minBtn.MouseButton1Click:Connect(function() setMenuVisible(false) end))
    Core.track(closeBtn.MouseButton1Click:Connect(function() Core.unload() end))
    Core.track(UIS.InputBegan:Connect(function(i, gpe)
        if not gpe and i.KeyCode == TOGGLE_KEY then setMenuVisible(not root.Visible) end
    end))

    Core.info("UI built — toggle:", TOGGLE_KEY.Name)
    return UI
end

function UI.addTab(name, desc, sea)
    local btn = new("TextButton", {
        Name = name, Text = "", AutoButtonColor = false, BackgroundColor3 = C.side,
        BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 36),
        Visible = seaMatches(sea, UI._currentSea),
    }, UI._tabList)
    corner(btn, 6)
    new("TextLabel", {
        Name = "Name", Text = name, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -12, 0, 15), Position = UDim2.fromOffset(8, 4),
    }, btn)
    new("TextLabel", {
        Name = "Desc", Text = desc or "", Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -12, 0, 12), Position = UDim2.fromOffset(8, 19),
    }, btn)

    local page = new("ScrollingFrame", {
        Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
    }, UI._pages)
    new("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, page)
    new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, page)

    if UI._core then UI._core.track(btn.MouseButton1Click:Connect(function() UI.select(name) end))
    else btn.MouseButton1Click:Connect(function() UI.select(name) end) end
    UI.tabs[name] = { button = btn, page = page, sea = sea }
    if not UI._current then UI.select(name) end
    return page
end

function UI.page(name) local t = UI.tabs[name]; return t and t.page end

function UI.refreshTabs()
    local firstVisible
    for name, t in pairs(UI.tabs) do
        local seaOk = seaMatches(t.sea, UI._currentSea)
        local sOk = UI._searchQ == "" or (name:lower():find(UI._searchQ, 1, true) ~= nil)
        t.button.Visible = seaOk and sOk
        if seaOk and sOk then firstVisible = firstVisible or name end
    end
    local cur = UI.tabs[UI._current]
    if firstVisible and (not cur or not cur.button.Visible) then UI.select(firstVisible) end
end

function UI.onSea(fn)
    UI._seaHooks[#UI._seaHooks + 1] = fn
    pcall(fn, UI._currentSea)
end

function UI.setSea(sea)
    if sea and sea ~= UI._currentSea then
        UI._currentSea = sea
        UI.refreshTabs()
        for _, fn in ipairs(UI._seaHooks) do pcall(fn, sea) end
    end
end

function UI.select(name)
    for n, t in pairs(UI.tabs) do
        local on = (n == name)
        t.page.Visible = on
        t.button.BackgroundColor3 = on and C.panel or C.side
        t.button:FindFirstChild("Name").TextColor3 = on and C.accent or C.text
    end
    UI._current = name
end

local function rowBase(page, h, title, desc, rightPad)
    local pad = rightPad or 120
    local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, h or 40) }, page)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -pad, 0, 15), Position = UDim2.fromOffset(2, desc and 6 or 12),
    }, f)
    if desc then
        new("TextLabel", {
            Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = C.dim,
            TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
            Size = UDim2.new(1, -pad, 0, 13), Position = UDim2.fromOffset(2, 21),
        }, f)
    end
    new("Frame", { BackgroundColor3 = C.line, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }, f)
    return f
end

function UI.section(page, title)
    local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22) }, page)
    new("TextLabel", {
        Text = title, Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
        BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -3),
    }, f)
    return f
end

function UI.button(page, title, desc, cb)
    local f = rowBase(page, 40, title, desc, 28)
    new("TextLabel", {
        Text = "›", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = C.dim,
        BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 40), Position = UDim2.new(1, -22, 0, 0),
    }, f)
    local hit = new("TextButton", { Text = "", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, 0), ZIndex = 3 }, f)
    local conn = hit.MouseButton1Click:Connect(function() if cb then cb() end end)
    if UI._core then UI._core.track(conn) end
    return hit
end

function UI.toggle(page, title, desc, default, cb)
    local f = rowBase(page, 40, title, desc, 50)
    local knob = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundColor3 = C.panel, BorderSizePixel = 0,
        Size = UDim2.fromOffset(36, 20), Position = UDim2.new(1, -40, 0.5, -10),
    }, f)
    corner(knob, 10)
    local dot = new("Frame", { BackgroundColor3 = C.dim, BorderSizePixel = 0, Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3) }, knob)
    corner(dot, 7)
    local state = default and true or false
    local api = {}
    local function paint()
        dot.Position = state and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
        dot.BackgroundColor3 = state and Color3.new(1, 1, 1) or C.dim
        knob.BackgroundColor3 = state and C.accent or C.panel
    end
    function api.Set(v)
        state = v and true or false
        paint()
        if cb then cb(state) end
    end
    function api.Get() return state end
    local conn = knob.MouseButton1Click:Connect(function() api.Set(not state) end)
    if UI._core then UI._core.track(conn) end
    if state then
        paint()
        if cb then
            UI._pendingDefaults[#UI._pendingDefaults + 1] = { key = page.Name .. "/" .. title, api = api, cb = cb }
        end
    end
    register(page, title, api)
    return api
end

function UI.slider(page, title, desc, min, max, default, cb)
    local f = rowBase(page, 50, title, desc, 56)
    local val = new("TextLabel", {
        Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1,
        Size = UDim2.fromOffset(48, 15), Position = UDim2.new(1, -50, 0, 6),
    }, f)
    -- Taller invisible touch zone for comfortable dragging on mobile
    local hit = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -4, 0, 20), Position = UDim2.new(0, 2, 1, -20),
    }, f)
    local track = new("Frame", {
        BackgroundColor3 = C.panel, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 6), Position = UDim2.new(0, 0, 0.5, -3),
    }, hit)
    corner(track, 3)
    local fill = new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)
    corner(fill, 3)
    local value = math.clamp(default or min, min, max)
    local api = {}
    function api.Set(v)
        value = math.clamp(math.floor(v + 0.5), min, max)
        local a = (max > min) and (value - min) / (max - min) or 0
        fill.Size = UDim2.new(a, 0, 1, 0)
        val.Text = tostring(value)
        if cb then cb(value) end
    end
    function api.Get() return value end
    local function setFromX(x)
        local w = track.AbsoluteSize.X
        if w <= 0 then return end
        local a = math.clamp((x - track.AbsolutePosition.X) / w, 0, 1)
        api.Set(min + a * (max - min))
    end
    local conn = hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            UI._activeSlider = setFromX
            setFromX(i.Position.X)
        end
    end)
    if UI._core then UI._core.track(conn) end
    api.Set(value)
    register(page, title, api)
    return api
end

function UI.dropdown(page, title, desc, options, cb)
    local ROW, ITEM = 40, 26
    local listH = math.min(#options, 5) * ITEM
    local f = rowBase(page, ROW, title, desc, 134)
    f.ClipsDescendants = false
    local btn = new("TextButton", {
        Text = (options[1] or "-") .. " ▾", Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.fromOffset(124, ROW), Position = UDim2.new(1, -126, 0, 0), ZIndex = 3,
    }, f)
    local list = new("ScrollingFrame", {
        Visible = false, BackgroundColor3 = C.panel, BorderSizePixel = 0, ZIndex = 6,
        Size = UDim2.new(1, -4, 0, listH), Position = UDim2.new(0, 2, 0, ROW - 2),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
    }, f)
    corner(list, 6)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)
    local current = options[1]
    local api = { Get = function() return current end, frame = f }
    local function setOpen(v)
        list.Visible = v
        f.Size = UDim2.new(1, 0, 0, v and (ROW + listH) or ROW)
    end
    function api.Set(opt)
        current = opt
        btn.Text = tostring(opt) .. " ▾"
        if cb then cb(opt) end
    end
    for _, opt in ipairs(options) do
        local o = new("TextButton", {
            Text = "  " .. opt, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text,
            TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.panel, BorderSizePixel = 0,
            AutoButtonColor = true, Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
        }, list)
        local oc = o.MouseButton1Click:Connect(function() api.Set(opt); setOpen(false) end)
        if UI._core then UI._core.track(oc) end
    end
    local bc = btn.MouseButton1Click:Connect(function() setOpen(not list.Visible) end)
    if UI._core then UI._core.track(bc) end
    register(page, title, api)
    return api
end

function UI.stat(page, label)
    local f = new("Frame", { BackgroundColor3 = C.panel, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 26) }, page)
    corner(f, 6)
    new("TextLabel", {
        Text = label, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(0.42, -10, 1, 0), Position = UDim2.fromOffset(10, 0),
    }, f)
    local v = new("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(0.58, -10, 1, 0), Position = UDim2.new(0.42, 0, 0, 0),
    }, f)
    new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 3) }, page)
    return v
end

function UI.textbox(page, placeholder, cb)
    local f = rowBase(page, 38)
    local box = new("TextBox", {
        PlaceholderText = placeholder or "", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text, PlaceholderColor3 = C.dim,
        BackgroundColor3 = C.panel, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -4, 0, 26), Position = UDim2.new(0, 2, 0, 6),
    }, f)
    corner(box, 6)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8) }, box)
    local tc = box.FocusLost:Connect(function(enter) if cb then cb(box.Text, enter) end end)
    if UI._core then UI._core.track(tc) end
    return box
end

function UI.output(page)
    local f = new("Frame", { Size = UDim2.new(1, 0, 0, 165), BackgroundColor3 = C.side, BorderSizePixel = 0 }, page)
    corner(f, 6)
    return new("TextLabel", {
        Text = "", Font = Enum.Font.Code, TextSize = 10, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true, BackgroundTransparency = 1,
        Size = UDim2.new(1, -10, 1, -10), Position = UDim2.fromOffset(5, 5),
    }, f)
end

function UI.notify(text, duration)
    if not UI.gui then return end
    local holder = UI._toasts
    if not holder then
        holder = new("Frame", {
            Name = "Toasts", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
            Position = UDim2.new(1, -10, 1, -10), Size = UDim2.fromOffset(210, 140),
        }, UI.gui)
        local l = new("UIListLayout", { Padding = UDim.new(0, 4), VerticalAlignment = Enum.VerticalAlignment.Bottom }, holder)
        l.HorizontalAlignment = Enum.HorizontalAlignment.Right
        UI._toasts = holder
    end
    UI._toastList = UI._toastList or {}
    while #UI._toastList >= MAX_TOASTS do
        local old = table.remove(UI._toastList, 1)
        if old and old.Parent then old:Destroy() end
    end
    local t = new("TextLabel", {
        Text = "  " .. text, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.panel, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 26), TextWrapped = true,
    }, holder)
    corner(t, 6)
    UI._toastList[#UI._toastList + 1] = t
    task.delay(duration or 3, function()
        if t and t.Parent then t:Destroy() end
        for i, v in ipairs(UI._toastList or {}) do
            if v == t then table.remove(UI._toastList, i); break end
        end
    end)
    return t
end

function UI.stop()
    UI._activeSlider = nil
    UI._pendingDefaults, UI._loadedKeys, UI._toastList = {}, {}, {}
    if UI.gui then UI.gui:Destroy() end
    UI.tabs, UI._current, UI.root, UI.fab = {}, nil, nil, nil
end

return UI
