-- UI: Midnight-Violet Bento Command Deck with bottom thumb-zone navigation dock,
-- inset-safe floating toggle (zero drag jump), segmented controls, hero actions, and swipe-safe gestures.
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local UI = {}
UI.tabs = {}
UI._tabOrder = {}
UI._current = nil
UI._controls = {}
UI._currentSea = "Sea1"
UI._seaHooks = {}
UI._pendingDefaults = {}
UI._loadedKeys = {}
UI._activeSlider = nil
UI._activeTap = nil

local MAX_TOASTS = 4
local BASE_W, BASE_H = 528, 348
local HEAD_H, DOCK_H = 38, 40
local FAB_SIZE = 44
local FAB_MARGIN = 6
local DRAG_THRESHOLD = 6
local TAP_SLOP = 8
local SLIDER_SLOP = 6

local TI_FAST = TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_SWITCH = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Palette grounded in Midnight Violet Bento dashboard tokens
local C = {
    bg          = Color3.fromRGB(13, 13, 31),     -- deep midnight shell
    bar         = Color3.fromRGB(20, 19, 43),     -- command header & bottom dock
    card        = Color3.fromRGB(28, 26, 54),     -- bento card surface
    cardPress   = Color3.fromRGB(40, 36, 76),     -- pressed card tint
    control     = Color3.fromRGB(39, 36, 68),     -- pill/track surface
    controlHot  = Color3.fromRGB(54, 49, 92),
    border      = Color3.fromRGB(61, 52, 112),    -- crisp violet outline
    primary     = Color3.fromRGB(124, 58, 237),   -- electric violet
    primarySoft = Color3.fromRGB(50, 29, 94),
    secondary   = Color3.fromRGB(167, 139, 250),  -- soft lavender
    emerald     = Color3.fromRGB(16, 185, 129),   -- start / active status
    emeraldSoft = Color3.fromRGB(14, 56, 48),
    rose        = Color3.fromRGB(244, 63, 94),    -- stop / danger / close
    roseSoft    = Color3.fromRGB(76, 20, 36),
    text        = Color3.fromRGB(241, 245, 249),
    dim         = Color3.fromRGB(154, 160, 191),
}
local TOGGLE_KEY = Enum.KeyCode.RightShift

local function tw(obj, info, props)
    local t = TweenService:Create(obj, info or TI_FAST, props)
    t:Play()
    return t
end

local function seaMatches(tag, sea)
    if not tag then return true end
    return tag == sea or (tag:find(sea, 1, true) ~= nil)
end

local function seaLabel(sea)
    if sea == "Sea3" then return "S3" end
    if sea == "Sea2" then return "S2" end
    return "S1"
end

local function findScroller(inst)
    local cur = inst and inst.Parent
    while cur do
        if cur:IsA("ScrollingFrame") then return cur end
        cur = cur.Parent
    end
    return nil
end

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

local function new(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 10) }, o) end
local function stroke(o, color, thickness, transparency)
    return new("UIStroke", {
        Color = color or C.border,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

local function inputMatches(state, i, isEnd)
    if not state then return false end
    if state.isMouse then
        if isEnd then return i.UserInputType == Enum.UserInputType.MouseButton1 end
        return i.UserInputType == Enum.UserInputType.MouseMovement
    end
    return i == state.input
end

local function bindTap(target, onTap, onPress)
    local conn = target.InputBegan:Connect(function(i)
        local isMouse = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouse or isTouch) then return end
        if UI._activeTap or UI._activeSlider or UI._draggingHeader or UI._draggingFab then return end
        UI._activeTap = {
            input = i,
            isMouse = isMouse,
            start = i.Position,
            moved = false,
            onTap = onTap,
            onPress = onPress,
        }
        if onPress then onPress(true) end
    end)
    if UI._core then UI._core.track(conn) end
    return conn
end

local function bindHover(target, onHover)
    if not UIS.MouseEnabled then return end
    local c1 = target.MouseEnter:Connect(function() onHover(true) end)
    local c2 = target.MouseLeave:Connect(function() onHover(false) end)
    if UI._core then UI._core.track(c1); UI._core.track(c2) end
end

local function cancelActiveGestures()
    if UI._activeSlider and UI._activeSlider.scroller then
        UI._activeSlider.scroller.ScrollingEnabled = true
    end
    if UI._activeSlider and UI._activeSlider.onDragState then
        UI._activeSlider.onDragState(false)
    end
    if UI._activeTap and UI._activeTap.onPress then
        UI._activeTap.onPress(false)
    end
    UI._activeSlider, UI._activeTap = nil, nil
    UI._draggingHeader, UI._draggingFab = nil, nil
end

function UI.setStatus(text, active)
    if not UI._statusLbl then return end
    UI._statusLbl.Text = tostring(text or "IDLE")
    tw(UI._statusLbl, TI_FAST, { TextColor3 = active and C.emerald or C.dim })
    if UI._statusPill then
        tw(UI._statusPill, TI_FAST, { BackgroundColor3 = active and C.emeraldSoft or C.card })
    end
    if UI._statusDot then
        tw(UI._statusDot, TI_FAST, { BackgroundColor3 = active and C.emerald or C.dim })
    end
end

function UI.build(Core)
    local host = (gethui and gethui()) or game:GetService("CoreGui")
    local gui = new("ScreenGui", {
        Name = "NexusHubUI", ResetOnSpawn = false, IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, host)
    UI.gui, UI._core = gui, Core
    Core.onCleanup(function() cancelActiveGestures(); gui:Destroy() end)

    local root = new("Frame", {
        Name = "Root", Visible = false, Size = UDim2.fromOffset(BASE_W, BASE_H),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.bg, BorderSizePixel = 0,
    }, gui)
    corner(root, 14)
    stroke(root, C.border, 1.2, 0.1)
    local uiScale = new("UIScale", { Scale = 1 }, root)
    UI.root = root

    -- Floating toggle button (uses Position offsets directly — zero GuiInset jump!)
    local fab = new("Frame", {
        Name = "ToggleFAB", Size = UDim2.fromOffset(FAB_SIZE, FAB_SIZE),
        Position = UDim2.fromOffset(14, 74), AnchorPoint = Vector2.new(0, 0),
        BackgroundColor3 = C.bg, BorderSizePixel = 0, ZIndex = 30,
    }, gui)
    corner(fab, 14)
    local fabStroke = stroke(fab, C.border, 1.5, 0.05)
    local fabLabel = new("TextLabel", {
        Text = "NX", Font = Enum.Font.GothamBlack, TextSize = 13, TextColor3 = C.secondary,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 31,
    }, fab)
    local fabDot = new("Frame", {
        Size = UDim2.fromOffset(7, 7), Position = UDim2.new(1, -10, 0, 4),
        BackgroundColor3 = C.dim, BorderSizePixel = 0, ZIndex = 32,
    }, fab)
    corner(fabDot, 4)
    local fabScale = new("UIScale", { Scale = 1 }, fab)
    UI.fab = fab

    local fabUserPlaced = false
    local function viewport()
        local cam = workspace.CurrentCamera
        return cam and cam.ViewportSize or Vector2.new(1280, 720)
    end
    local function getInsetY()
        local ok, top = pcall(function() return GuiService:GetGuiInset() end)
        return (ok and top and top.Y) or 36
    end
    local function fabDims()
        local sz = FAB_SIZE * fabScale.Scale
        return sz, sz
    end
    local function clampFabPos(x, y)
        local vp = viewport()
        local w, h = fabDims()
        return math.clamp(x, FAB_MARGIN, math.max(FAB_MARGIN, vp.X - w - FAB_MARGIN)),
               math.clamp(y, FAB_MARGIN, math.max(FAB_MARGIN, vp.Y - h - FAB_MARGIN))
    end
    local function placeDefaultFab()
        local vp = viewport()
        local insetY = getInsetY()
        local targetY = math.max(insetY + 14, math.floor(vp.Y * 0.16))
        local cx, cy = clampFabPos(14, targetY)
        fab.Position = UDim2.fromOffset(cx, cy)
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
        local s = math.clamp(math.min((vp.X * 0.94) / BASE_W, (vp.Y * 0.90) / BASE_H), 0.72, 1)
        uiScale.Scale = s
        fabScale.Scale = math.clamp(s + 0.08, 0.88, 1)
        if root.Visible then root.Position = clampRootPos(root.Position) end
        if fabUserPlaced then
            local cx, cy = clampFabPos(fab.Position.X.Offset, fab.Position.Y.Offset)
            fab.Position = UDim2.fromOffset(cx, cy)
        else
            placeDefaultFab()
        end
    end

    local camConn
    local function bindCamera()
        if camConn then pcall(function() camConn:Disconnect() end); camConn = nil end
        local cam = workspace.CurrentCamera
        if cam then camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyScale) end
        applyScale()
    end
    bindCamera()
    Core.track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera))
    Core.onCleanup(function() if camConn then pcall(function() camConn:Disconnect() end); camConn = nil end end)

    local function setMenuVisible(on)
        if not on then cancelActiveGestures() end
        root.Visible = on
        tw(fabStroke, TI_FAST, { Color = on and C.primary or C.border })
        tw(fabLabel, TI_FAST, { TextColor3 = on and C.text or C.secondary })
        tw(fabDot, TI_FAST, { BackgroundColor3 = on and C.emerald or C.dim })
        tw(fab, TI_FAST, { BackgroundTransparency = on and 0 or 0.1 })
        if on then root.Position = clampRootPos(root.Position) end
    end
    UI.setVisible = setMenuVisible
    setMenuVisible(false)

    -- Top Command Bar
    local header = new("Frame", {
        Name = "Header", Size = UDim2.new(1, 0, 0, HEAD_H),
        BackgroundColor3 = C.bar, BorderSizePixel = 0,
    }, root)
    corner(header, 14)
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 1, -14),
        BackgroundColor3 = C.bar, BorderSizePixel = 0,
    }, header)
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = C.border, BorderSizePixel = 0, BackgroundTransparency = 0.25,
    }, header)

    local brandPill = new("Frame", {
        Size = UDim2.fromOffset(22, 22), Position = UDim2.new(0, 10, 0.5, -11),
        BackgroundColor3 = C.primary, BorderSizePixel = 0,
    }, header)
    corner(brandPill, 7)
    new("TextLabel", {
        Text = "N", Font = Enum.Font.GothamBlack, TextSize = 12, TextColor3 = C.text,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
    }, brandPill)
    new("TextLabel", {
        Text = "NEXUS", Font = Enum.Font.GothamBlack, TextSize = 13, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.fromOffset(58, HEAD_H), Position = UDim2.fromOffset(38, 0),
    }, header)

    local seaPill = new("Frame", {
        Size = UDim2.fromOffset(28, 18), Position = UDim2.new(0, 94, 0.5, -9),
        BackgroundColor3 = C.primarySoft, BorderSizePixel = 0,
    }, header)
    corner(seaPill, 6)
    stroke(seaPill, C.primary, 1, 0.45)
    UI._seaBadge = new("TextLabel", {
        Text = seaLabel(UI._currentSea), Font = Enum.Font.GothamBold, TextSize = 9, TextColor3 = C.secondary,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
    }, seaPill)

    -- Live activity status pill
    local statusPill = new("Frame", {
        Size = UDim2.fromOffset(146, 20), Position = UDim2.new(0, 130, 0.5, -10),
        BackgroundColor3 = C.card, BorderSizePixel = 0,
    }, header)
    corner(statusPill, 10)
    stroke(statusPill, C.border, 1, 0.35)
    local statusDot = new("Frame", {
        Size = UDim2.fromOffset(6, 6), Position = UDim2.new(0, 8, 0.5, -3),
        BackgroundColor3 = C.dim, BorderSizePixel = 0,
    }, statusPill)
    corner(statusDot, 3)
    local statusLbl = new("TextLabel", {
        Text = "IDLE", Font = Enum.Font.GothamBold, TextSize = 9, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.new(1, -22, 1, 0), Position = UDim2.fromOffset(19, 0),
    }, statusPill)
    UI._statusPill, UI._statusDot, UI._statusLbl = statusPill, statusDot, statusLbl

    local function headBtn(txt, color, pressBg, xOff, onTap)
        local b = new("TextButton", {
            Text = txt, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = color,
            AutoButtonColor = false, BackgroundColor3 = C.card, BorderSizePixel = 0,
            Size = UDim2.fromOffset(26, 24), Position = UDim2.new(1, xOff, 0.5, -12),
        }, header)
        corner(b, 7)
        bindTap(b, onTap, function(down) tw(b, TI_FAST, { BackgroundColor3 = down and pressBg or C.card }) end)
        bindHover(b, function(hov) tw(b, TI_FAST, { BackgroundColor3 = hov and C.controlHot or C.card }) end)
        return b
    end
    headBtn("–", C.dim, C.controlHot, -62, function() setMenuVisible(false) end)
    headBtn("×", C.rose, C.roseSoft, -32, function() Core.unload() end)

    -- Main full-width bento content container
    local content = new("Frame", {
        Name = "Content",
        Size = UDim2.new(1, 0, 1, -(HEAD_H + DOCK_H)),
        Position = UDim2.fromOffset(0, HEAD_H),
        BackgroundTransparency = 1, ClipsDescendants = true,
    }, root)
    UI._pages = content

    -- Bottom thumb-zone navigation dock
    local dock = new("Frame", {
        Name = "Dock", Size = UDim2.new(1, 0, 0, DOCK_H),
        Position = UDim2.new(0, 0, 1, -DOCK_H),
        BackgroundColor3 = C.bar, BorderSizePixel = 0,
    }, root)
    corner(dock, 14)
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 0, 0),
        BackgroundColor3 = C.bar, BorderSizePixel = 0,
    }, dock)
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 0, 0),
        BackgroundColor3 = C.border, BorderSizePixel = 0, BackgroundTransparency = 0.25,
    }, dock)
    local tabList = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
        ScrollingDirection = Enum.ScrollingDirection.X,
        Size = UDim2.new(1, 0, 1, 0),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X,
    }, dock)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, tabList)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, tabList)
    UI._tabList = tabList

    -- Single shared gesture dispatcher (multi-touch isolated; FAB reads Position directly)
    Core.track(header.InputBegan:Connect(function(i)
        local isMouse = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouse or isTouch) then return end
        if UI._draggingHeader or UI._activeTap or UI._activeSlider then return end
        UI._draggingHeader = { input = i, isMouse = isMouse, start = i.Position, origin = root.Position }
    end))
    Core.track(fab.InputBegan:Connect(function(i)
        local isMouse = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouse or isTouch) then return end
        if UI._draggingFab or UI._activeSlider then return end
        UI._draggingFab = {
            input = i, isMouse = isMouse, moved = false,
            start = i.Position,
            originX = fab.Position.X.Offset,
            originY = fab.Position.Y.Offset,
        }
        tw(fab, TI_FAST, { BackgroundColor3 = C.card })
    end))
    Core.track(UIS.InputChanged:Connect(function(i)
        local isMove = (i.UserInputType == Enum.UserInputType.MouseMovement)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMove or isTouch) then return end

        local hd = UI._draggingHeader
        if hd and inputMatches(hd, i, false) then
            local d = i.Position - hd.start
            root.Position = clampRootPos(UDim2.new(hd.origin.X.Scale, hd.origin.X.Offset + d.X, hd.origin.Y.Scale, hd.origin.Y.Offset + d.Y))
        end

        local fd = UI._draggingFab
        if fd and inputMatches(fd, i, false) then
            local dx, dy = i.Position.X - fd.start.X, i.Position.Y - fd.start.Y
            if not fd.moved and (dx * dx + dy * dy) >= (DRAG_THRESHOLD * DRAG_THRESHOLD) then
                fd.moved = true
                fabUserPlaced = true
            end
            if fd.moved then
                local nx, ny = clampFabPos(fd.originX + dx, fd.originY + dy)
                fab.Position = UDim2.fromOffset(nx, ny)
            end
        end

        local tap = UI._activeTap
        if tap and not tap.moved and inputMatches(tap, i, false) then
            local dx, dy = i.Position.X - tap.start.X, i.Position.Y - tap.start.Y
            if (dx * dx + dy * dy) >= (TAP_SLOP * TAP_SLOP) then
                tap.moved = true
                if tap.onPress then tap.onPress(false) end
            end
        end

        local sl = UI._activeSlider
        if sl and inputMatches(sl, i, false) then
            if not sl.locked then
                local dx = math.abs(i.Position.X - sl.sx)
                local dy = math.abs(i.Position.Y - sl.sy)
                if dx >= SLIDER_SLOP or dy >= SLIDER_SLOP then
                    if dx >= dy * 1.15 then
                        sl.locked = true
                        if sl.scroller then sl.scroller.ScrollingEnabled = false end
                        if sl.onDragState then sl.onDragState(true) end
                        sl.setFromX(i.Position.X)
                    else
                        UI._activeSlider = nil
                        return
                    end
                end
            else
                sl.setFromX(i.Position.X)
            end
        end
    end))
    Core.track(UIS.InputEnded:Connect(function(i)
        local isMouseUp = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouchEnd = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouseUp or isTouchEnd) then return end

        local fd = UI._draggingFab
        if fd and inputMatches(fd, i, true) then
            local wasTap = not fd.moved
            UI._draggingFab = nil
            tw(fab, TI_FAST, { BackgroundColor3 = C.bg })
            if wasTap then setMenuVisible(not root.Visible) end
        end

        local hd = UI._draggingHeader
        if hd and inputMatches(hd, i, true) then UI._draggingHeader = nil end

        local tap = UI._activeTap
        if tap and inputMatches(tap, i, true) then
            UI._activeTap = nil
            if tap.onPress then tap.onPress(false) end
            if not tap.moved and tap.onTap then tap.onTap() end
        end

        local sl = UI._activeSlider
        if sl and inputMatches(sl, i, true) then
            UI._activeSlider = nil
            if sl.scroller then sl.scroller.ScrollingEnabled = true end
            if sl.onDragState then sl.onDragState(false) end
            if not sl.locked and not sl.isMouse then
                local dx, dy = i.Position.X - sl.sx, i.Position.Y - sl.sy
                if (dx * dx + dy * dy) < (TAP_SLOP * TAP_SLOP) then
                    sl.setFromX(i.Position.X)
                end
            end
        end
    end))

    Core.track(UIS.InputBegan:Connect(function(i, gpe)
        if not gpe and i.KeyCode == TOGGLE_KEY then setMenuVisible(not root.Visible) end
    end))

    Core.info("UI built — toggle:", TOGGLE_KEY.Name)
    return UI
end

function UI.addTab(name, desc, sea)
    local order = #UI._tabOrder + 1
    UI._tabOrder[order] = name

    local btn = new("TextButton", {
        Name = name, Text = name, AutoButtonColor = false, LayoutOrder = order,
        Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.dim,
        BackgroundColor3 = C.card, BackgroundTransparency = 0.7, BorderSizePixel = 0,
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26),
        Visible = seaMatches(sea, UI._currentSea),
    }, UI._tabList)
    corner(btn, 8)
    new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, btn)
    local bStroke = stroke(btn, C.primary, 1, 1)

    local page = new("ScrollingFrame", {
        Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.border,
    }, UI._pages)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, page)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
    }, page)

    bindTap(btn, function() UI.select(name) end, function(down)
        if UI._current ~= name then
            tw(btn, TI_FAST, { BackgroundTransparency = down and 0.15 or 0.7 })
        end
    end)
    UI.tabs[name] = { button = btn, stroke = bStroke, page = page, sea = sea, desc = desc }
    if not UI._current then UI.select(name) end
    return page
end

function UI.page(name) local t = UI.tabs[name]; return t and t.page end

function UI.group(page, seaTag)
    local g = new("Frame", {
        Name = page.Name .. ":" .. tostring(seaTag),
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Visible = seaMatches(seaTag, UI._currentSea),
    }, page)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, g)
    UI.onSea(function(sea) g.Visible = seaMatches(seaTag, sea) end)
    return g
end

function UI.onSea(fn)
    UI._seaHooks[#UI._seaHooks + 1] = fn
    pcall(fn, UI._currentSea)
end

function UI.setSea(sea)
    if sea and sea ~= UI._currentSea then
        UI._currentSea = sea
        if UI._seaBadge then UI._seaBadge.Text = seaLabel(sea) end
        for _, fn in ipairs(UI._seaHooks) do pcall(fn, sea) end
    end
end

function UI.select(name)
    cancelActiveGestures()
    for n, t in pairs(UI.tabs) do
        local on = (n == name)
        t.page.Visible = on
        tw(t.button, TI_FAST, {
            BackgroundColor3 = on and C.primary or C.card,
            BackgroundTransparency = on and 0 or 0.7,
            TextColor3 = on and C.text or C.dim,
        })
        tw(t.stroke, TI_FAST, { Transparency = on and 0.2 or 1 })
    end
    UI._current = name
end

local function cardBase(page, h, title, desc, rightPad)
    local pad = rightPad or 120
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, h or 38),
    }, page)
    corner(f, 9)
    local fStroke = stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -pad, 0, 14), Position = UDim2.fromOffset(10, desc and 6 or math.floor(((h or 38) - 14) * 0.5)),
    }, f)
    if desc then
        new("TextLabel", {
            Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = 9, TextColor3 = C.dim,
            TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
            Size = UDim2.new(1, -pad, 0, 12), Position = UDim2.fromOffset(10, 20),
        }, f)
    end
    return f, fStroke
end

function UI.section(page, title)
    local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18) }, page)
    local dot = new("Frame", {
        BackgroundColor3 = C.secondary, BorderSizePixel = 0,
        Size = UDim2.fromOffset(6, 6), Position = UDim2.new(0, 2, 1, -9), Rotation = 45,
    }, f)
    corner(dot, 1)
    new("TextLabel", {
        Text = title, Font = Enum.Font.GothamBlack, TextSize = 9, TextColor3 = C.secondary,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
        BackgroundTransparency = 1, Size = UDim2.new(1, -16, 1, -2), Position = UDim2.fromOffset(13, 0),
    }, f)
    return f
end

-- Bold hero action card (e.g., Start Farming / Stop Farming)
function UI.primaryAction(page, startText, stopText, desc, cb)
    local f = new("Frame", {
        BackgroundColor3 = C.emeraldSoft, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 44),
    }, page)
    corner(f, 10)
    local fStroke = stroke(f, C.emerald, 1.3, 0.15)
    local titleLbl = new("TextLabel", {
        Text = startText, Font = Enum.Font.GothamBlack, TextSize = 13, TextColor3 = C.emerald,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -60, 0, 17), Position = UDim2.fromOffset(12, 6),
    }, f)
    local descLbl = new("TextLabel", {
        Text = desc or "", Font = Enum.Font.Gotham, TextSize = 9, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.new(1, -60, 0, 13), Position = UDim2.fromOffset(12, 24),
    }, f)
    local badge = new("TextLabel", {
        Text = "▶", Font = Enum.Font.GothamBlack, TextSize = 13, TextColor3 = C.text,
        BackgroundColor3 = C.emerald, BorderSizePixel = 0,
        Size = UDim2.fromOffset(30, 26), Position = UDim2.new(1, -40, 0.5, -13),
    }, f)
    corner(badge, 7)
    local hit = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), ZIndex = 3,
    }, f)

    local active = false
    local api = {}
    function api.SetActive(on, subText)
        active = on and true or false
        titleLbl.Text = active and stopText or startText
        if subText then descLbl.Text = subText end
        badge.Text = active and "■" or "▶"
        tw(f, TI_SWITCH, { BackgroundColor3 = active and C.roseSoft or C.emeraldSoft })
        tw(fStroke, TI_SWITCH, { Color = active and C.rose or C.emerald })
        tw(titleLbl, TI_SWITCH, { TextColor3 = active and C.rose or C.emerald })
        tw(badge, TI_SWITCH, { BackgroundColor3 = active and C.rose or C.emerald })
    end
    function api.IsActive() return active end
    bindTap(hit, function() if cb then cb(not active) end end, function(down)
        tw(f, TI_FAST, { BackgroundTransparency = down and 0.15 or 0 })
    end)
    return api
end

-- Segmented horizontal selector bar (used for Fast Attack 4 modes, Weapon Farm, etc.)
function UI.segmented(page, title, options, default, cb)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 56),
    }, page)
    corner(f, 9)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 14), Position = UDim2.fromOffset(10, 5),
    }, f)
    local bar = new("Frame", {
        BackgroundColor3 = C.bar, BorderSizePixel = 0,
        Size = UDim2.new(1, -20, 0, 26), Position = UDim2.fromOffset(10, 23),
    }, f)
    corner(bar, 7)
    new("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2), PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2) }, bar)

    local count = #options
    local current = default or options[1]
    local btns = {}
    local api = {}
    local function paint(instant)
        for opt, b in pairs(btns) do
            local sel = (opt == current)
            local bg = sel and C.primary or C.bar
            local tc = sel and C.text or C.dim
            if instant then
                b.BackgroundColor3 = bg
                b.BackgroundTransparency = sel and 0 or 1
                b.TextColor3 = tc
            else
                tw(b, TI_SWITCH, { BackgroundColor3 = bg, BackgroundTransparency = sel and 0 or 1, TextColor3 = tc })
            end
        end
    end
    function api.Set(opt)
        current = opt
        paint(false)
        if cb then cb(opt) end
    end
    function api.Get() return current end

    for i, opt in ipairs(options) do
        local b = new("TextButton", {
            Text = opt, AutoButtonColor = false,
            Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.dim,
            BackgroundColor3 = C.bar, BackgroundTransparency = 1, BorderSizePixel = 0,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Size = UDim2.new(1 / count, -2, 1, 0),
            Position = UDim2.new((i - 1) / count, 1, 0, 0),
        }, bar)
        corner(b, 5)
        btns[opt] = b
        bindTap(b, function() api.Set(opt) end, function(down)
            if opt ~= current then tw(b, TI_FAST, { BackgroundTransparency = down and 0.45 or 1 }) end
        end)
    end
    paint(true)
    register(page, title, api)
    return api
end

function UI.button(page, title, desc, cb)
    local f, fStroke = cardBase(page, 38, title, desc, 36)
    local chev = new("TextLabel", {
        Text = "›", Font = Enum.Font.GothamBold, TextSize = 17, TextColor3 = C.secondary,
        BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 38), Position = UDim2.new(1, -24, 0, 0),
    }, f)
    local hit = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), ZIndex = 3,
    }, f)
    bindTap(hit, function() if cb then cb() end end, function(down)
        tw(f, TI_FAST, { BackgroundColor3 = down and C.cardPress or C.card })
        tw(fStroke, TI_FAST, { Color = down and C.primary or C.border, Transparency = down and 0.05 or 0.35 })
        tw(chev, TI_FAST, { Position = down and UDim2.new(1, -20, 0, 0) or UDim2.new(1, -24, 0, 0) })
    end)
    bindHover(hit, function(hov) tw(f, TI_FAST, { BackgroundColor3 = hov and C.cardPress or C.card }) end)
    return hit
end

function UI.toggle(page, title, desc, default, cb)
    local f, fStroke = cardBase(page, 40, title, desc, 60)
    local knob = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.fromOffset(38, 20), Position = UDim2.new(1, -48, 0.5, -10),
    }, f)
    corner(knob, 10)
    local kStroke = stroke(knob, C.border, 1, 0.3)
    local dot = new("Frame", {
        BackgroundColor3 = C.dim, BorderSizePixel = 0,
        Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(3, 3),
    }, knob)
    corner(dot, 7)

    local hit = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), ZIndex = 3,
    }, f)

    local state = default and true or false
    local api = {}
    local function paint(instant)
        local dPos = state and UDim2.new(1, -17, 0, 3) or UDim2.fromOffset(3, 3)
        local dCol = state and Color3.new(1, 1, 1) or C.dim
        local kCol = state and C.primary or C.control
        local ksCol = state and C.secondary or C.border
        if instant then
            dot.Position = dPos; dot.BackgroundColor3 = dCol
            knob.BackgroundColor3 = kCol; kStroke.Color = ksCol
            kStroke.Transparency = state and 0.1 or 0.3
        else
            tw(dot, TI_SWITCH, { Position = dPos, BackgroundColor3 = dCol })
            tw(knob, TI_SWITCH, { BackgroundColor3 = kCol })
            tw(kStroke, TI_SWITCH, { Color = ksCol, Transparency = state and 0.1 or 0.3 })
        end
    end
    function api.Set(v)
        state = v and true or false
        paint(false)
        if cb then cb(state) end
    end
    function api.Get() return state end
    bindTap(hit, function() api.Set(not state) end, function(down)
        tw(f, TI_FAST, { BackgroundColor3 = down and C.cardPress or C.card })
        tw(fStroke, TI_FAST, { Color = down and C.primary or C.border, Transparency = down and 0.15 or 0.35 })
    end)
    bindHover(hit, function(hov) tw(f, TI_FAST, { BackgroundColor3 = hov and C.cardPress or C.card }) end)
    if state then
        paint(true)
        if cb then
            UI._pendingDefaults[#UI._pendingDefaults + 1] = { key = page.Name .. "/" .. title, api = api, cb = cb }
        end
    end
    register(page, title, api)
    return api
end

function UI.chipRow(page, title, desc, items)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 56),
    }, page)
    corner(f, 9)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 14), Position = UDim2.fromOffset(10, 5),
    }, f)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 26), Position = UDim2.fromOffset(10, 23),
    }, f)
    local gap = 5
    local count = #items
    local apis = {}
    for idx, item in ipairs(items) do
        local chip = new("TextButton", {
            Text = item.label, AutoButtonColor = false,
            Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.dim,
            BackgroundColor3 = C.control, BorderSizePixel = 0,
            Size = UDim2.new(1 / count, -gap * (count - 1) / count, 1, 0),
            Position = UDim2.new((idx - 1) / count, (idx - 1) * (gap / count), 0, 0),
        }, row)
        corner(chip, 7)
        local cStroke = stroke(chip, C.border, 1, 0.3)
        local state = item.default and true or false
        local api = {}
        local function paint(instant)
            local bg = state and C.primarySoft or C.control
            local tc = state and C.secondary or C.dim
            local sc = state and C.primary or C.border
            local st = state and 0.05 or 0.3
            if instant then
                chip.BackgroundColor3 = bg; chip.TextColor3 = tc
                cStroke.Color = sc; cStroke.Transparency = st
            else
                tw(chip, TI_SWITCH, { BackgroundColor3 = bg, TextColor3 = tc })
                tw(cStroke, TI_SWITCH, { Color = sc, Transparency = st })
            end
        end
        function api.Set(v)
            state = v and true or false
            paint(false)
            if item.cb then item.cb(state) end
        end
        function api.Get() return state end
        bindTap(chip, function() api.Set(not state) end, function(down)
            tw(chip, TI_FAST, { BackgroundColor3 = down and C.controlHot or (state and C.primarySoft or C.control) })
        end)
        paint(true)
        if state and item.cb then
            UI._pendingDefaults[#UI._pendingDefaults + 1] = { key = page.Name .. "/" .. item.key, api = api, cb = item.cb }
        end
        register(page, item.key, api)
        apis[idx] = api
    end
    return apis
end

function UI.slider(page, title, desc, min, max, default, cb)
    local f, fStroke = cardBase(page, 50, title, desc, 66)
    local valPill = new("Frame", {
        BackgroundColor3 = C.primarySoft, BorderSizePixel = 0,
        Size = UDim2.fromOffset(44, 18), Position = UDim2.new(1, -54, 0, 7),
    }, f)
    corner(valPill, 5)
    local val = new("TextLabel", {
        Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.secondary,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
    }, valPill)

    local hit = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 22), Position = UDim2.new(0, 10, 1, -22),
    }, f)
    local track = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 6), Position = UDim2.new(0, 0, 0.5, -3),
    }, hit)
    corner(track, 3)
    local fill = new("Frame", { BackgroundColor3 = C.primary, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)
    corner(fill, 3)
    local thumb = new("Frame", {
        BackgroundColor3 = C.text, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12), Position = UDim2.new(0, 0, 0.5, 0),
    }, track)
    corner(thumb, 6)
    local thStroke = stroke(thumb, C.secondary, 1.5, 0.45)

    local value = math.clamp(default or min, min, max)
    local api = {}
    function api.Set(v)
        value = math.clamp(math.floor(v + 0.5), min, max)
        local a = (max > min) and (value - min) / (max - min) or 0
        fill.Size = UDim2.new(a, 0, 1, 0)
        thumb.Position = UDim2.new(a, 0, 0.5, 0)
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
    local function onDragState(active)
        tw(thumb, TI_FAST, { Size = active and UDim2.fromOffset(15, 15) or UDim2.fromOffset(12, 12) })
        tw(thStroke, TI_FAST, { Transparency = active and 0 or 0.45 })
        tw(fStroke, TI_FAST, { Color = active and C.primary or C.border, Transparency = active and 0.1 or 0.35 })
    end

    local scroller
    local conn = hit.InputBegan:Connect(function(i)
        local isMouse = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouse or isTouch) then return end
        if UI._activeSlider or UI._draggingHeader or UI._draggingFab then return end
        if not scroller then scroller = findScroller(hit) end
        UI._activeSlider = {
            input = i, isMouse = isMouse, sx = i.Position.X, sy = i.Position.Y,
            locked = isMouse, scroller = scroller, setFromX = setFromX, onDragState = onDragState,
        }
        if isMouse then
            if scroller then scroller.ScrollingEnabled = false end
            onDragState(true)
            setFromX(i.Position.X)
        end
    end)
    if UI._core then UI._core.track(conn) end
    api.Set(value)
    register(page, title, api)
    return api
end

function UI.dropdown(page, title, desc, options, cb)
    local ROW, ITEM = 40, 27
    local listH = math.min(#options, 5) * ITEM
    local f, fStroke = cardBase(page, ROW, title, desc, 160)
    f.ClipsDescendants = false
    local pill = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.fromOffset(144, 25), Position = UDim2.new(1, -154, 0, 7),
    }, f)
    corner(pill, 6)
    local pStroke = stroke(pill, C.border, 1, 0.3)
    local btn = new("TextButton", {
        Text = (options[1] or "-") .. "  ▾", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0), ZIndex = 3,
    }, pill)
    local list = new("ScrollingFrame", {
        Visible = false, BackgroundColor3 = C.control, BorderSizePixel = 0, ZIndex = 6,
        Size = UDim2.new(1, -16, 0, listH), Position = UDim2.new(0, 8, 0, ROW + 2),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.border,
    }, f)
    corner(list, 8)
    stroke(list, C.border, 1, 0.15)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, list)

    local current = options[1]
    local optBtns = {}
    local api = { Get = function() return current end, frame = f }
    local function paintSelected()
        for opt, ob in pairs(optBtns) do
            local sel = (opt == current)
            ob.BackgroundColor3 = sel and C.primarySoft or C.control
            ob.TextColor3 = sel and C.secondary or C.text
        end
    end
    local function setOpen(v)
        list.Visible = v
        f.Size = UDim2.new(1, 0, 0, v and (ROW + listH + 7) or ROW)
        btn.Text = tostring(current) .. (v and "  ▴" or "  ▾")
        tw(pStroke, TI_FAST, { Color = v and C.primary or C.border, Transparency = v and 0.1 or 0.3 })
        tw(fStroke, TI_FAST, { Color = v and C.primary or C.border, Transparency = v and 0.2 or 0.35 })
    end
    function api.Set(opt)
        current = opt
        btn.Text = tostring(opt) .. (list.Visible and "  ▴" or "  ▾")
        paintSelected()
        if cb then cb(opt) end
    end
    for _, opt in ipairs(options) do
        local o = new("TextButton", {
            Text = "   " .. opt, Font = Enum.Font.Gotham, TextSize = 10, TextColor3 = C.text,
            TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.control, BorderSizePixel = 0,
            AutoButtonColor = false, Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
        }, list)
        optBtns[opt] = o
        bindTap(o, function() api.Set(opt); setOpen(false) end, function(down)
            tw(o, TI_FAST, { BackgroundColor3 = down and C.controlHot or (opt == current and C.primarySoft or C.control) })
        end)
    end
    paintSelected()
    bindTap(btn, function() setOpen(not list.Visible) end, function(down)
        tw(pill, TI_FAST, { BackgroundColor3 = down and C.controlHot or C.control })
    end)
    register(page, title, api)
    return api
end

function UI.statGrid(page)
    local g = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, page)
    new("UIGridLayout", {
        CellSize = UDim2.new(0.5, -3, 0, 34),
        CellPadding = UDim2.fromOffset(6, 5),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, g)
    return g
end

function UI.stat(page, label)
    local f = new("Frame", { BackgroundColor3 = C.card, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 34) }, page)
    corner(f, 9)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Text = label:upper(), Font = Enum.Font.GothamBold, TextSize = 8, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -16, 0, 11), Position = UDim2.fromOffset(9, 4),
    }, f)
    local v = new("TextLabel", {
        Text = "-", Font = Enum.Font.GothamBlack, TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -16, 0, 15), Position = UDim2.fromOffset(9, 15),
    }, f)
    return v
end

function UI.textbox(page, placeholder, cb)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 36),
    }, page)
    corner(f, 9)
    stroke(f, C.border, 1, 0.35)
    local box = new("TextBox", {
        PlaceholderText = placeholder or "", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text, PlaceholderColor3 = C.dim,
        BackgroundColor3 = C.control, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -12, 0, 24), Position = UDim2.fromOffset(6, 6),
    }, f)
    corner(box, 6)
    local bStroke = stroke(box, C.border, 1, 0.35)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, box)
    if UI._core then
        UI._core.track(box.Focused:Connect(function() tw(bStroke, TI_FAST, { Color = C.primary, Transparency = 0.05 }) end))
        UI._core.track(box.FocusLost:Connect(function(enter)
            tw(bStroke, TI_FAST, { Color = C.border, Transparency = 0.35 })
            if cb then cb(box.Text, enter) end
        end))
    else
        box.FocusLost:Connect(function(enter) if cb then cb(box.Text, enter) end end)
    end
    return box
end

function UI.output(page)
    local f = new("Frame", { Size = UDim2.new(1, 0, 0, 148), BackgroundColor3 = C.bar, BorderSizePixel = 0 }, page)
    corner(f, 9)
    stroke(f, C.border, 1, 0.25)
    return new("TextLabel", {
        Text = "", Font = Enum.Font.Code, TextSize = 10, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true, BackgroundTransparency = 1,
        Size = UDim2.new(1, -12, 1, -12), Position = UDim2.fromOffset(6, 6),
    }, f)
end

function UI.notify(text, duration)
    if not UI.gui then return end
    local holder = UI._toasts
    if not holder then
        holder = new("Frame", {
            Name = "Toasts", BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
            Position = UDim2.new(1, -10, 1, -10), Size = UDim2.fromOffset(220, 130),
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
        Text = "  " .. text, Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 26), TextWrapped = true,
    }, holder)
    corner(t, 8)
    stroke(t, C.primary, 1, 0.35)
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
    cancelActiveGestures()
    UI._pendingDefaults, UI._loadedKeys, UI._toastList = {}, {}, {}
    if UI.gui then UI.gui:Destroy() end
    UI.tabs, UI._tabOrder, UI._current, UI.root, UI.fab = {}, {}, nil, nil, nil
end

return UI
