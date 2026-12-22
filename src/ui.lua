-- UI: Matte Charcoal & Crimson "Nexus Hub" shell (sidebar + search + vector icons + diagonal header stripes),
-- inset-safe floating toggle (zero drag jump), segmented controls, hero actions, and swipe-safe gestures.
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local TweenService = game:GetService("TweenService")

local UI = {}
UI.LOGO_URL = "https://raw.githubusercontent.com/tuankhanhh11/Nexus-Hub/main/assets/logo-hud.png"
UI.LOGO_FILE = "NexusHub_logo_hud_v1.png"
UI.LOGO_ASSET = "" -- Optional fallback Roblox asset ID
UI.TOGGLE_LOGO_URL = "https://raw.githubusercontent.com/tuankhanhh11/Nexus-Hub/main/assets/logo-toggle.png"
UI.TOGGLE_LOGO_FILE = "NexusHub_logo_toggle_v1.png"
UI.TOGGLE_LOGO_ASSET = "" -- Optional fallback Roblox asset ID
UI.tabs = {}
UI._tabOrder = {}
UI._current = nil
UI._controls = {}
UI._searchQ = ""
UI._currentSea = "Sea1"
UI._seaHooks = {}
UI._pendingDefaults = {}
UI._loadedKeys = {}
UI._activeSlider = nil
UI._activeTap = nil

local MAX_TOASTS = 4
local BASE_W, BASE_H = 540, 344
local HEAD_H, SIDE_W = 44, 160
local FAB_SIZE = 44
local FAB_MARGIN = 6
local DRAG_THRESHOLD = 6
local TAP_SLOP = 6
local SCROLL_SLOP = 2
local SLIDER_SLOP = 6

local TI_FAST = TweenInfo.new(0.11, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_SWITCH = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- Matte Charcoal & Crimson palette matching reference design
local C = {
    bg          = Color3.fromRGB(15, 15, 19),     -- deep matte charcoal window
    head        = Color3.fromRGB(17, 17, 22),     -- top header bar
    side        = Color3.fromRGB(17, 17, 22),     -- left sidebar
    card        = Color3.fromRGB(36, 36, 43),     -- rounded pill row / card
    cardPress   = Color3.fromRGB(48, 48, 56),     -- pressed row highlight
    control     = Color3.fromRGB(27, 27, 33),     -- recessed track / input / pill
    controlHot  = Color3.fromRGB(44, 44, 53),
    border      = Color3.fromRGB(49, 49, 59),     -- crisp dark divider/border
    divider     = Color3.fromRGB(35, 35, 43),
    accent      = Color3.fromRGB(229, 50, 62),    -- signature Nexus crimson
    accentDark  = Color3.fromRGB(130, 26, 34),
    accentSoft  = Color3.fromRGB(36, 20, 24),     -- subtle active tab/row tint
    emerald     = Color3.fromRGB(34, 197, 94),    -- Start Farming / active dot
    emeraldSoft = Color3.fromRGB(18, 46, 30),
    roseSoft    = Color3.fromRGB(64, 22, 28),
    text        = Color3.fromRGB(242, 242, 246),
    sub         = Color3.fromRGB(182, 182, 194),
    dim         = Color3.fromRGB(128, 128, 142),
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

local function findScroller(inst)
    local cur = inst and inst.Parent
    while cur do
        if cur.IsA and cur:IsA("ScrollingFrame") then return cur end
        cur = cur.Parent
    end
    return nil
end

local function register(page, title, api, kind)
    if page and title and api and api.Get and api.Set then
        local key = page.Name .. "/" .. title
        local origSet = api.Set
        UI._controls[key] = {
            kind = kind or "setting",
            get = api.Get,
            set = function(v)
                UI._loadedKeys[key] = true
                return origSet(v)
            end,
        }
    end
end
local function notifyAutoSave()
    if UI._core and UI._core.queueAutoSave then UI._core.queueAutoSave() end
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
local function corner(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) end
local function stroke(o, color, thickness, transparency)
    return new("UIStroke", {
        Color = color or C.border,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

-- Brand mark: draws stylized "N" immediately, then swaps in custom PNG via getcustomasset (cached locally)
-- or optional Roblox assetId so logos load reliably across games without Roblox 403/moderation blanks.
local _getAsset = getcustomasset or getsynasset
local function loadCustomImage(url, fileName, fallbackAsset, cb)
    if _getAsset and isfile and writefile and fileName and fileName ~= "" then
        local okHas, exists = pcall(isfile, fileName)
        if okHas and exists then
            local okUri, uri = pcall(_getAsset, fileName)
            if okUri and uri and uri ~= "" then cb(uri); return end
        end
        if url and url ~= "" and game.HttpGet then
            task.spawn(function()
                local okGet, bytes = pcall(function() return game:HttpGet(url) end)
                if okGet and type(bytes) == "string" and #bytes > 128 and bytes:sub(2, 4) == "PNG" then
                    if pcall(writefile, fileName, bytes) then
                        local okUri, uri = pcall(_getAsset, fileName)
                        if okUri and uri and uri ~= "" then cb(uri); return end
                    end
                end
                if fallbackAsset and fallbackAsset ~= "" then cb(fallbackAsset) end
            end)
            return
        end
    end
    if fallbackAsset and fallbackAsset ~= "" then cb(fallbackAsset) end
end

local function buildLogoMark(parent, w, h, pos, color, opts)
    opts = opts or {}
    local z = opts.zIndex or 5
    local fbSize = math.min(w, h)
    local wrap = new("Frame", {
        Size = UDim2.fromOffset(fbSize, fbSize),
        Position = UDim2.new(pos.X.Scale, pos.X.Offset + math.floor((w - fbSize) * 0.5), pos.Y.Scale, pos.Y.Offset + math.floor((h - fbSize) * 0.5)),
        BackgroundTransparency = 1, ZIndex = z,
    }, parent)
    local t = math.max(2, math.floor(fbSize * 0.22))
    local left = new("Frame", {
        Size = UDim2.fromOffset(t, fbSize - 2), Position = UDim2.fromOffset(2, 1),
        BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 14, ZIndex = z,
    }, wrap); corner(left, 2)
    local diag = new("Frame", {
        Size = UDim2.fromOffset(t, fbSize), Position = UDim2.fromOffset(math.floor((fbSize - t) * 0.5), 0),
        BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -26, ZIndex = z,
    }, wrap); corner(diag, 2)
    local right = new("Frame", {
        Size = UDim2.fromOffset(t, fbSize - 2), Position = UDim2.fromOffset(fbSize - t - 2, 1),
        BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 14, ZIndex = z,
    }, wrap); corner(right, 2)
    local parts = {
        { obj = left, prop = "BackgroundColor3" },
        { obj = diag, prop = "BackgroundColor3" },
        { obj = right, prop = "BackgroundColor3" },
    }
    local alive = true
    loadCustomImage(opts.url, opts.file, opts.asset, function(uri)
        if not (alive and parent and parent.Parent) then return end
        local img = new("ImageLabel", {
            Image = uri, ImageColor3 = Color3.new(1, 1, 1),
            ScaleType = Enum.ScaleType.Fit, BackgroundTransparency = 1,
            Size = UDim2.fromOffset(w, h), Position = pos, ZIndex = z,
        }, parent)
        if opts.cornerRadius and opts.cornerRadius > 0 then corner(img, opts.cornerRadius) end
        wrap.Visible = false
        if opts.onLoaded then opts.onLoaded(img) end
    end)
    return parts
end

-- Crisp pure-primitive icons for sidebar tabs (no external image or inconsistent Unicode glyphs)
local function buildTabIcon(parent, name, color)
    local box = new("Frame", {
        Size = UDim2.fromOffset(18, 18), Position = UDim2.new(0, 11, 0.5, -9),
        BackgroundTransparency = 1,
    }, parent)
    local parts = {}
    local function addStroke(o) parts[#parts + 1] = { obj = o, prop = "Color" } end
    local function addBg(o) parts[#parts + 1] = { obj = o, prop = "BackgroundColor3" } end
    local function addTxt(o) parts[#parts + 1] = { obj = o, prop = "TextColor3" } end

    local n = name:lower()
    if n == "home" or n == "info" then
        local ring = new("Frame", { Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(1, 1), BackgroundTransparency = 1 }, box)
        corner(ring, 8); addStroke(stroke(ring, color, 1.5, 0))
        local lbl = new("TextLabel", {
            Text = "i", Font = Enum.Font.GothamBlack, TextSize = 11, TextColor3 = color,
            BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
        }, ring); addTxt(lbl)
    elseif n == "farm" then
        local blade = new("Frame", { Size = UDim2.fromOffset(3, 13), Position = UDim2.fromOffset(9, 1), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 45 }, box)
        corner(blade, 1); addBg(blade)
        local guard = new("Frame", { Size = UDim2.fromOffset(8, 2), Position = UDim2.fromOffset(3, 10), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 45 }, box)
        corner(guard, 1); addBg(guard)
        local hilt = new("Frame", { Size = UDim2.fromOffset(2, 5), Position = UDim2.fromOffset(4, 12), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 45 }, box)
        corner(hilt, 1); addBg(hilt)
    elseif n == "combat" then
        local b1 = new("Frame", { Size = UDim2.fromOffset(2, 15), Position = UDim2.fromOffset(8, 1), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 45 }, box)
        local b2 = new("Frame", { Size = UDim2.fromOffset(2, 15), Position = UDim2.fromOffset(8, 1), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -45 }, box)
        local g1 = new("Frame", { Size = UDim2.fromOffset(6, 2), Position = UDim2.fromOffset(2, 11), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 45 }, box)
        local g2 = new("Frame", { Size = UDim2.fromOffset(6, 2), Position = UDim2.fromOffset(10, 11), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -45 }, box)
        corner(b1, 1); corner(b2, 1); corner(g1, 1); corner(g2, 1)
        addBg(b1); addBg(b2); addBg(g1); addBg(g2)
    elseif n == "pvp" then
        local sh = new("Frame", { Size = UDim2.fromOffset(12, 13), Position = UDim2.fromOffset(3, 2), BackgroundTransparency = 1 }, box)
        corner(sh, 4); addStroke(stroke(sh, color, 1.5, 0))
        local tip = new("Frame", { Size = UDim2.fromOffset(8, 8), Position = UDim2.fromOffset(5, 8), BackgroundTransparency = 1, Rotation = 45 }, box)
        corner(tip, 2); addStroke(stroke(tip, color, 1.3, 0))
    elseif n == "fruits" then
        -- Isometric cube silhouette (outer hexagon-like rotated square + 3 inner crease lines)
        local outer = new("Frame", { Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(3, 3), BackgroundTransparency = 1, Rotation = 45 }, box)
        corner(outer, 2); addStroke(stroke(outer, color, 1.4, 0))
        local midV = new("Frame", { Size = UDim2.fromOffset(1.5, 7), Position = UDim2.fromOffset(8, 9), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        local midL = new("Frame", { Size = UDim2.fromOffset(6, 1.5), Position = UDim2.fromOffset(3, 7), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 28 }, box)
        local midR = new("Frame", { Size = UDim2.fromOffset(6, 1.5), Position = UDim2.fromOffset(9, 7), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -28 }, box)
        addBg(midV); addBg(midL); addBg(midR)
    elseif n == "raid" then
        local s1 = new("Frame", { Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(3, 3), BackgroundTransparency = 1 }, box)
        corner(s1, 2); addStroke(stroke(s1, color, 1.4, 0))
        local s2 = new("Frame", { Size = UDim2.fromOffset(10, 10), Position = UDim2.fromOffset(4, 4), BackgroundTransparency = 1, Rotation = 45 }, box)
        corner(s2, 2); addStroke(stroke(s2, color, 1.3, 0))
    elseif n == "sea event" then
        for i, y in ipairs({ 4, 8, 12 }) do
            local w = new("Frame", { Size = UDim2.fromOffset(i == 2 and 14 or 10, 2), Position = UDim2.fromOffset(i == 2 and 2 or 4, y), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
            corner(w, 1); addBg(w)
        end
    elseif n == "esp" then
        local eye = new("Frame", { Size = UDim2.fromOffset(16, 10), Position = UDim2.fromOffset(1, 4), BackgroundTransparency = 1 }, box)
        corner(eye, 5); addStroke(stroke(eye, color, 1.5, 0))
        local pupil = new("Frame", { Size = UDim2.fromOffset(4, 4), Position = UDim2.fromOffset(7, 7), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        corner(pupil, 2); addBg(pupil)
    elseif n == "travel" then
        -- Pure-primitive paper plane arrow (renders identically on Android and PC)
        local topWing = new("Frame", { Size = UDim2.fromOffset(14, 2), Position = UDim2.fromOffset(2, 6), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -20 }, box)
        local botWing = new("Frame", { Size = UDim2.fromOffset(10, 2), Position = UDim2.fromOffset(6, 10), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -62 }, box)
        local fold = new("Frame", { Size = UDim2.fromOffset(8, 2), Position = UDim2.fromOffset(2, 9), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 18 }, box)
        corner(topWing, 1); corner(botWing, 1); corner(fold, 1)
        addBg(topWing); addBg(botWing); addBg(fold)
    elseif n == "farm other" then
        local outer = new("Frame", { Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(2, 2), BackgroundTransparency = 1 }, box)
        corner(outer, 7); addStroke(stroke(outer, color, 1.4, 0))
        local dot = new("Frame", { Size = UDim2.fromOffset(4, 4), Position = UDim2.fromOffset(7, 7), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        corner(dot, 2); addBg(dot)
        local top = new("Frame", { Size = UDim2.fromOffset(2, 4), Position = UDim2.fromOffset(8, 0), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        local bot = new("Frame", { Size = UDim2.fromOffset(2, 4), Position = UDim2.fromOffset(8, 14), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        addBg(top); addBg(bot)
    elseif n == "items" then
        local bag = new("Frame", { Size = UDim2.fromOffset(12, 11), Position = UDim2.fromOffset(3, 5), BackgroundTransparency = 1 }, box)
        corner(bag, 3); addStroke(stroke(bag, color, 1.4, 0))
        local strap = new("Frame", { Size = UDim2.fromOffset(6, 4), Position = UDim2.fromOffset(6, 2), BackgroundTransparency = 1 }, box)
        corner(strap, 2); addStroke(stroke(strap, color, 1.3, 0))
        local clasp = new("Frame", { Size = UDim2.fromOffset(4, 2), Position = UDim2.fromOffset(7, 10), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        corner(clasp, 1); addBg(clasp)
    elseif n == "shop" then
        -- Complete shopping cart with angled handle + basket + 2 wheels
        local handle = new("Frame", { Size = UDim2.fromOffset(5, 2), Position = UDim2.fromOffset(0, 3), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = 18 }, box)
        local stem = new("Frame", { Size = UDim2.fromOffset(2, 8), Position = UDim2.fromOffset(4, 4), BackgroundColor3 = color, BorderSizePixel = 0, Rotation = -10 }, box)
        local basket = new("Frame", { Size = UDim2.fromOffset(11, 7), Position = UDim2.fromOffset(5, 5), BackgroundTransparency = 1 }, box)
        corner(basket, 2); addStroke(stroke(basket, color, 1.4, 0))
        local w1 = new("Frame", { Size = UDim2.fromOffset(3, 3), Position = UDim2.fromOffset(5, 13), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        local w2 = new("Frame", { Size = UDim2.fromOffset(3, 3), Position = UDim2.fromOffset(12, 13), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        corner(handle, 1); corner(stem, 1); corner(w1, 2); corner(w2, 2)
        addBg(handle); addBg(stem); addBg(w1); addBg(w2)
    else -- Settings
        local g = new("Frame", { Size = UDim2.fromOffset(12, 12), Position = UDim2.fromOffset(3, 3), BackgroundTransparency = 1 }, box)
        corner(g, 6); addStroke(stroke(g, color, 2.2, 0))
        local inner = new("Frame", { Size = UDim2.fromOffset(4, 4), Position = UDim2.fromOffset(7, 7), BackgroundColor3 = color, BorderSizePixel = 0 }, box)
        corner(inner, 2); addBg(inner)
    end
    return parts
end

local function tintParts(parts, color)
    for i = 1, #parts do
        local p = parts[i]
        tw(p.obj, TI_FAST, { [p.prop] = color })
    end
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
    local scroller = findScroller(target)
    local conn = target.InputBegan:Connect(function(i)
        local isMouse = (i.UserInputType == Enum.UserInputType.MouseButton1)
        local isTouch = (i.UserInputType == Enum.UserInputType.Touch)
        if not (isMouse or isTouch) then return end
        if UI._activeTap or UI._activeSlider or UI._draggingHeader or UI._draggingFab then return end
        UI._activeTap = {
            input = i, isMouse = isMouse, start = i.Position, moved = false,
            scroller = scroller,
            startCanvas = scroller and scroller.CanvasPosition or nil,
            onTap = onTap, onPress = onPress,
        }
        if onPress then onPress(true) end
    end)
    if UI._core then UI._core.track(conn) end
    return conn
end

local function tapDragged(tap, curPos)
    if not tap then return true end
    if curPos and tap.start then
        local dx, dy = curPos.X - tap.start.X, curPos.Y - tap.start.Y
        if (dx * dx + dy * dy) >= (TAP_SLOP * TAP_SLOP) then return true end
    end
    if tap.scroller and tap.startCanvas then
        local cp = tap.scroller.CanvasPosition
        local cdx, cdy = cp.X - tap.startCanvas.X, cp.Y - tap.startCanvas.Y
        if (cdx * cdx + cdy * cdy) >= (SCROLL_SLOP * SCROLL_SLOP) then return true end
    end
    return false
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
    local show = active and text ~= nil and text ~= "" and text ~= "IDLE"
    UI._statusLbl.Visible = show
    UI._statusLbl.Text = show and tostring(text) or ""
    if UI._statusDot then
        UI._statusDot.Visible = show
        if show then
            UI._statusDot.Position = UDim2.new(1, -184, 0.5, -3)
            tw(UI._statusDot, TI_FAST, { BackgroundColor3 = C.emerald })
        end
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

    -- Main Window
    local root = new("Frame", {
        Name = "Root", Visible = false, Size = UDim2.fromOffset(BASE_W, BASE_H),
        Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = C.bg, BorderSizePixel = 0, ClipsDescendants = true,
    }, gui)
    corner(root, 14)
    local rootStroke = stroke(root, Color3.fromRGB(68, 30, 36), 1.4, 0.15)
    new("UIGradient", {
        Rotation = 25,
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(58, 58, 68)),
            ColorSequenceKeypoint.new(0.55, Color3.fromRGB(52, 34, 38)),
            ColorSequenceKeypoint.new(1, C.accent),
        }),
    }, rootStroke)
    local uiScale = new("UIScale", { Scale = 1 }, root)
    UI.root = root

    -- Independent Floating Toggle Button (zero GuiInset jump — reads Position offsets directly!)
    local fab = new("Frame", {
        Name = "ToggleFAB", Size = UDim2.fromOffset(FAB_SIZE, FAB_SIZE),
        Position = UDim2.fromOffset(14, 74), AnchorPoint = Vector2.new(0, 0),
        BackgroundColor3 = C.bg, BorderSizePixel = 0, ZIndex = 30,
    }, gui)
    corner(fab, 13)
    local fabStroke = stroke(fab, C.border, 1.5, 0.05)
    local fabImg
    local fabLogo = buildLogoMark(fab, FAB_SIZE, FAB_SIZE, UDim2.fromOffset(0, 0), C.accent, {
        url = UI.TOGGLE_LOGO_URL,
        file = UI.TOGGLE_LOGO_FILE,
        asset = UI.TOGGLE_LOGO_ASSET,
        zIndex = 31,
        onLoaded = function(img)
            fabImg = img
            fab.BackgroundTransparency = 1
            fabStroke.Transparency = 1
        end,
    })
    local fabDot = new("Frame", {
        Size = UDim2.fromOffset(7, 7), Position = UDim2.new(1, -9, 0, 3),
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
        tw(fabDot, TI_FAST, { BackgroundColor3 = on and C.emerald or C.dim })
        if fabImg then
            fab.BackgroundTransparency = 1
            fabStroke.Transparency = 1
        else
            tw(fabStroke, TI_FAST, { Color = on and C.accent or C.border })
            tw(fab, TI_FAST, { BackgroundTransparency = on and 0 or 0.1 })
            for i = 1, #fabLogo do
                local part = fabLogo[i]
                tw(part.obj, TI_FAST, { [part.prop] = on and C.accent or C.sub })
            end
        end
        if on then root.Position = clampRootPos(root.Position) end
    end
    UI.setVisible = setMenuVisible
    setMenuVisible(false)

    -- Header with rounded top corners (matches root 14px so edges never poke out) + smooth fading diagonal ribbons
    local header = new("Frame", {
        Name = "Header", Size = UDim2.new(1, 0, 0, HEAD_H),
        BackgroundColor3 = C.head, BorderSizePixel = 0, ClipsDescendants = true,
    }, root)
    corner(header, 14)
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 1, -14),
        BackgroundColor3 = C.head, BorderSizePixel = 0, ZIndex = 0,
    }, header)
    local function addRibbon(xScale, width, colTop, colBot, baseTrans)
        local r = new("Frame", {
            Size = UDim2.fromOffset(width, 108), Position = UDim2.new(xScale, 0, 0, -32),
            BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = baseTrans,
            BorderSizePixel = 0, Rotation = 34,
        }, header)
        new("UIGradient", {
            Rotation = 90,
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, colTop),
                ColorSequenceKeypoint.new(1, colBot),
            }),
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, 0.2),
                NumberSequenceKeypoint.new(0.65, 0.55),
                NumberSequenceKeypoint.new(1, 1),
            }),
        }, r)
    end
    addRibbon(0.50, 26, Color3.fromRGB(58, 58, 68), Color3.fromRGB(22, 22, 28), 0.35)
    addRibbon(0.58, 36, C.accentDark, Color3.fromRGB(48, 12, 18), 0.25)
    addRibbon(0.66, 6, C.accent, C.accentDark, 0.55)

    -- Bottom header hairline
    new("Frame", {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = C.divider, BorderSizePixel = 0, ZIndex = 4,
    }, header)

    -- Brand mark + clean "Nexus Hub" split color title (logo-hud.png ratio 160:114 ≈ 32:23)
    buildLogoMark(header, 32, 23, UDim2.new(0, 10, 0.5, -11), C.accent, {
        url = UI.LOGO_URL,
        file = UI.LOGO_FILE,
        asset = UI.LOGO_ASSET,
        zIndex = 5,
    })
    new("TextLabel", {
        Text = "Nexus", Font = Enum.Font.GothamBlack, TextSize = 16, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.fromOffset(52, HEAD_H), Position = UDim2.fromOffset(47, 0), ZIndex = 4,
    }, header)
    new("TextLabel", {
        Text = "Hub", Font = Enum.Font.GothamBlack, TextSize = 16, TextColor3 = C.accent,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.fromOffset(40, HEAD_H), Position = UDim2.fromOffset(99, 0), ZIndex = 4,
    }, header)

    -- Status indicator placed neatly on the far right before window buttons (hidden when IDLE for a cleaner header)
    local statusDot = new("Frame", {
        Size = UDim2.fromOffset(6, 6), Position = UDim2.new(1, -172, 0.5, -3),
        BackgroundColor3 = C.emerald, BorderSizePixel = 0, ZIndex = 4, Visible = false,
    }, header)
    corner(statusDot, 3)
    local statusLbl = new("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = 9, TextColor3 = C.emerald,
        TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.fromOffset(96, HEAD_H), Position = UDim2.new(1, -174, 0, 0), ZIndex = 4,
        Visible = false,
    }, header)
    UI._statusDot, UI._statusLbl = statusDot, statusLbl

    -- Window control buttons (rounded squares: minimize – & close ×)
    local function headBtn(txt, pressBg, xOff, onTap)
        local b = new("TextButton", {
            Text = txt, Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.text,
            AutoButtonColor = false, BackgroundColor3 = Color3.fromRGB(30, 30, 36), BorderSizePixel = 0,
            Size = UDim2.fromOffset(28, 24), Position = UDim2.new(1, xOff, 0.5, -12), ZIndex = 5,
        }, header)
        corner(b, 7)
        stroke(b, Color3.fromRGB(58, 58, 68), 1, 0.25)
        bindTap(b, onTap, function(down) tw(b, TI_FAST, { BackgroundColor3 = down and pressBg or Color3.fromRGB(30, 30, 36) }) end)
        bindHover(b, function(hov) tw(b, TI_FAST, { BackgroundColor3 = hov and C.controlHot or Color3.fromRGB(30, 30, 36) }) end)
        return b
    end
    headBtn("–", C.controlHot, -68, function() setMenuVisible(false) end)
    headBtn("×", C.roseSoft, -36, function() Core.unload() end)

    -- Left Sidebar (rounded bottom-left corner matches root 14px so it never pokes past the outer frame)
    local side = new("Frame", {
        Name = "Side", Size = UDim2.new(0, SIDE_W, 1, -HEAD_H), Position = UDim2.fromOffset(0, HEAD_H),
        BackgroundColor3 = C.side, BorderSizePixel = 0,
    }, root)
    corner(side, 14)
    new("Frame", { Size = UDim2.new(1, 0, 0, 14), Position = UDim2.new(0, 0, 0, 0), BackgroundColor3 = C.side, BorderSizePixel = 0, ZIndex = 0 }, side)
    new("Frame", { Size = UDim2.new(0, 14, 1, 0), Position = UDim2.new(1, -14, 0, 0), BackgroundColor3 = C.side, BorderSizePixel = 0, ZIndex = 0 }, side)
    new("Frame", {
        Size = UDim2.new(0, 1, 1, 0), Position = UDim2.new(1, -1, 0, 0),
        BackgroundColor3 = C.divider, BorderSizePixel = 0,
    }, side)

    -- Search bar with primitive magnifying glass icon
    local searchWrap = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.new(1, -20, 0, 28), Position = UDim2.fromOffset(10, 10),
    }, side)
    corner(searchWrap, 8)
    local searchStroke = stroke(searchWrap, C.border, 1, 0.2)
    local lens = new("Frame", {
        Size = UDim2.fromOffset(10, 10), Position = UDim2.new(0, 10, 0.5, -6),
        BackgroundTransparency = 1,
    }, searchWrap)
    corner(lens, 5); stroke(lens, C.sub, 1.4, 0.1)
    local handle = new("Frame", {
        Size = UDim2.fromOffset(2, 5), Position = UDim2.new(0, 19, 0.5, 2),
        BackgroundColor3 = C.sub, BorderSizePixel = 0, Rotation = -45,
    }, searchWrap)
    corner(handle, 1)
    local search = new("TextBox", {
        PlaceholderText = "Search...", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text, PlaceholderColor3 = C.dim,
        BackgroundTransparency = 1, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -34, 1, 0), Position = UDim2.fromOffset(28, 0),
    }, searchWrap)
    Core.track(search.Focused:Connect(function() tw(searchStroke, TI_FAST, { Color = C.accent, Transparency = 0.1 }) end))
    Core.track(search.FocusLost:Connect(function() tw(searchStroke, TI_FAST, { Color = C.border, Transparency = 0.2 }) end))

    local tabList = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
        ScrollBarImageColor3 = C.border,
        Size = UDim2.new(1, -1, 1, -46), Position = UDim2.fromOffset(0, 44),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, side)
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, tabList)
    new("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 0), PaddingRight = UDim.new(0, 6) }, tabList)
    UI._tabList = tabList

    -- Right Content Area
    local content = new("Frame", {
        Name = "Content", Size = UDim2.new(1, -SIDE_W, 1, -HEAD_H), Position = UDim2.fromOffset(SIDE_W, HEAD_H),
        BackgroundTransparency = 1, ClipsDescendants = true,
    }, root)
    UI._pages = content

    Core.track(search:GetPropertyChangedSignal("Text"):Connect(function()
        UI._searchQ = search.Text:lower()
        UI.refreshTabs()
    end))

    -- Single shared gesture dispatcher (multi-touch aware; FAB uses Position directly)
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
        if fabImg then
            tw(fabImg, TI_FAST, { ImageColor3 = Color3.fromRGB(210, 210, 210) })
        else
            tw(fab, TI_FAST, { BackgroundColor3 = C.card })
        end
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
            if tapDragged(tap, i.Position) then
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
            if fabImg then
                tw(fabImg, TI_FAST, { ImageColor3 = Color3.new(1, 1, 1) })
            else
                tw(fab, TI_FAST, { BackgroundColor3 = C.bg })
            end
            if wasTap then setMenuVisible(not root.Visible) end
        end

        local hd = UI._draggingHeader
        if hd and inputMatches(hd, i, true) then UI._draggingHeader = nil end

        local tap = UI._activeTap
        if tap and inputMatches(tap, i, true) then
            UI._activeTap = nil
            local scrolled = tap.moved or tapDragged(tap, i.Position)
            if tap.onPress then tap.onPress(false) end
            if not scrolled and tap.onTap then tap.onTap() end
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
        Name = name, Text = "", AutoButtonColor = false, LayoutOrder = order,
        BackgroundColor3 = C.accentSoft, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 42),
        Visible = seaMatches(sea, UI._currentSea),
    }, UI._tabList)
    corner(btn, 7)
    -- Soft horizontal fade from crimson-tinted left edge into sidebar background
    new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.65, 0.4),
            NumberSequenceKeypoint.new(1, 0.9),
        }),
    }, btn)

    -- Left crimson active indicator bar (matching mockup)
    local bar = new("Frame", {
        Size = UDim2.fromOffset(3, 28), Position = UDim2.new(0, 0, 0.5, -14),
        BackgroundColor3 = C.accent, BorderSizePixel = 0, Visible = false,
    }, btn)
    corner(bar, 2)

    local iconParts = buildTabIcon(btn, name, C.text)

    local titleLbl = new("TextLabel", {
        Name = "Name", Text = name, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.new(1, -44, 0, 15), Position = UDim2.fromOffset(38, 7),
    }, btn)
    local descLbl = new("TextLabel", {
        Name = "Desc", Text = desc or "", Font = Enum.Font.Gotham, TextSize = 9, TextColor3 = C.dim,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.new(1, -44, 0, 12), Position = UDim2.fromOffset(38, 22),
    }, btn)

    local page = new("ScrollingFrame", {
        Name = name, Visible = false, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0), CanvasSize = UDim2.new(),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.border,
    }, UI._pages)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, page)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 12),
        PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14),
    }, page)

    bindTap(btn, function() UI.select(name) end, function(down)
        if UI._current ~= name then
            tw(btn, TI_FAST, { BackgroundTransparency = down and 0.45 or 1 })
        end
    end)
    UI.tabs[name] = {
        button = btn, bar = bar, title = titleLbl, descLbl = descLbl,
        icon = iconParts, page = page, sea = sea, desc = desc,
    }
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

function UI.refreshTabs()
    local firstVisible
    for _, name in ipairs(UI._tabOrder) do
        local t = UI.tabs[name]
        if t then
            local seaOk = seaMatches(t.sea, UI._currentSea)
            local q = UI._searchQ
            local sOk = q == "" or (name:lower():find(q, 1, true) ~= nil)
                or (t.desc and t.desc:lower():find(q, 1, true) ~= nil)
            t.button.Visible = seaOk and sOk
            if seaOk and sOk and not firstVisible then firstVisible = name end
        end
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
    cancelActiveGestures()
    for n, t in pairs(UI.tabs) do
        local on = (n == name)
        t.page.Visible = on
        t.bar.Visible = on
        tw(t.button, TI_FAST, { BackgroundTransparency = on and 0.1 or 1 })
        tw(t.title, TI_FAST, { TextColor3 = on and C.accent or C.text })
        tw(t.descLbl, TI_FAST, { TextColor3 = on and C.sub or C.dim })
        tintParts(t.icon, on and C.accent or C.text)
    end
    UI._current = name
end

local function cardBase(page, h, title, desc, rightPad)
    local pad = rightPad or 120
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, h or 38),
    }, page)
    corner(f, 8)
    local fStroke = stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -pad, 0, 14), Position = UDim2.fromOffset(12, desc and 6 or math.floor(((h or 38) - 14) * 0.5)),
    }, f)
    if desc then
        new("TextLabel", {
            Name = "Desc", Text = desc, Font = Enum.Font.Gotham, TextSize = 9, TextColor3 = C.dim,
            TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
            Size = UDim2.new(1, -pad, 0, 12), Position = UDim2.fromOffset(12, 20),
        }, f)
    end
    return f, fStroke
end

function UI.section(page, title)
    local f = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20) }, page)
    new("TextLabel", {
        Text = title, Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.sub,
        TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Bottom,
        BackgroundTransparency = 1, Size = UDim2.new(1, -4, 1, -2), Position = UDim2.fromOffset(2, 0),
    }, f)
    return f
end

function UI.primaryAction(page, startText, stopText, desc, cb)
    local f = new("Frame", {
        BackgroundColor3 = C.emeraldSoft, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 44),
    }, page)
    corner(f, 9)
    local fStroke = stroke(f, C.emerald, 1.2, 0.2)
    local titleLbl = new("TextLabel", {
        Text = startText, Font = Enum.Font.GothamBlack, TextSize = 12, TextColor3 = C.emerald,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -60, 0, 16), Position = UDim2.fromOffset(12, 6),
    }, f)
    local descLbl = new("TextLabel", {
        Text = desc or "", Font = Enum.Font.Gotham, TextSize = 9, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
        BackgroundTransparency = 1, Size = UDim2.new(1, -60, 0, 13), Position = UDim2.fromOffset(12, 24),
    }, f)
    local badge = new("TextLabel", {
        Text = "▶", Font = Enum.Font.GothamBlack, TextSize = 12, TextColor3 = C.text,
        BackgroundColor3 = C.emerald, BorderSizePixel = 0,
        Size = UDim2.fromOffset(28, 26), Position = UDim2.new(1, -38, 0.5, -13),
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
        tw(fStroke, TI_SWITCH, { Color = active and C.accent or C.emerald })
        tw(titleLbl, TI_SWITCH, { TextColor3 = active and C.accent or C.emerald })
        tw(badge, TI_SWITCH, { BackgroundColor3 = active and C.accent or C.emerald })
    end
    function api.IsActive() return active end
    bindTap(hit, function() if cb then cb(not active) end; notifyAutoSave() end, function(down)
        tw(f, TI_FAST, { BackgroundTransparency = down and 0.18 or 0 })
    end)
    register(page, startText, {
        Get = api.IsActive,
        Set = function(v)
            local on = v and true or false
            api.SetActive(on)
            if cb then cb(on) end
        end,
    }, "action")
    return api
end

function UI.segmented(page, title, options, default, cb)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 56),
    }, page)
    corner(f, 8)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 5),
    }, f)
    local bar = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.new(1, -24, 0, 26), Position = UDim2.fromOffset(12, 23),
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
            local bg = sel and C.accent or C.control
            local tc = sel and C.text or C.sub
            if instant then
                b.BackgroundColor3 = bg; b.BackgroundTransparency = sel and 0 or 1; b.TextColor3 = tc
            else
                tw(b, TI_SWITCH, { BackgroundColor3 = bg, BackgroundTransparency = sel and 0 or 1, TextColor3 = tc })
            end
        end
    end
    function api.Set(opt) current = opt; paint(false); if cb then cb(opt) end; notifyAutoSave() end
    function api.Get() return current end

    for i, opt in ipairs(options) do
        local b = new("TextButton", {
            Text = opt, AutoButtonColor = false,
            Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.sub,
            BackgroundColor3 = C.control, BackgroundTransparency = 1, BorderSizePixel = 0,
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
        Text = "›", Font = Enum.Font.GothamBold, TextSize = 17, TextColor3 = C.accent,
        BackgroundTransparency = 1, Size = UDim2.fromOffset(20, 38), Position = UDim2.new(1, -24, 0, 0),
    }, f)
    local hit = new("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), ZIndex = 3,
    }, f)
    bindTap(hit, function() if cb then cb() end end, function(down)
        tw(f, TI_FAST, { BackgroundColor3 = down and C.cardPress or C.card })
        tw(fStroke, TI_FAST, { Color = down and C.accent or C.border, Transparency = down and 0.1 or 0.35 })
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
    local kStroke = stroke(knob, C.border, 1, 0.25)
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
        local kCol = state and C.accent or C.control
        local ksCol = state and C.accent or C.border
        if instant then
            dot.Position = dPos; dot.BackgroundColor3 = dCol
            knob.BackgroundColor3 = kCol; kStroke.Color = ksCol
            kStroke.Transparency = state and 0.1 or 0.25
        else
            tw(dot, TI_SWITCH, { Position = dPos, BackgroundColor3 = dCol })
            tw(knob, TI_SWITCH, { BackgroundColor3 = kCol })
            tw(kStroke, TI_SWITCH, { Color = ksCol, Transparency = state and 0.1 or 0.25 })
        end
    end
    function api.Set(v) state = v and true or false; paint(false); if cb then cb(state) end; notifyAutoSave() end
    function api.Get() return state end
    bindTap(hit, function() api.Set(not state) end, function(down)
        tw(f, TI_FAST, { BackgroundColor3 = down and C.cardPress or C.card })
        tw(fStroke, TI_FAST, { Color = down and C.accent or C.border, Transparency = down and 0.18 or 0.35 })
    end)
    bindHover(hit, function(hov) tw(f, TI_FAST, { BackgroundColor3 = hov and C.cardPress or C.card }) end)
    if state then
        paint(true)
        if cb then
            UI._pendingDefaults[#UI._pendingDefaults + 1] = { key = page.Name .. "/" .. title, api = api, cb = cb }
        end
    end
    register(page, title, api, "action")
    return api
end

function UI.chipRow(page, title, desc, items)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 56),
    }, page)
    corner(f, 8)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Name = "Title", Text = title or "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(1, -24, 0, 14), Position = UDim2.fromOffset(12, 5),
    }, f)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -24, 0, 26), Position = UDim2.fromOffset(12, 23),
    }, f)
    local gap = 5
    local count = #items
    local apis = {}
    for idx, item in ipairs(items) do
        local chip = new("TextButton", {
            Text = item.label, AutoButtonColor = false,
            Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.sub,
            BackgroundColor3 = C.control, BorderSizePixel = 0,
            Size = UDim2.new(1 / count, -gap * (count - 1) / count, 1, 0),
            Position = UDim2.new((idx - 1) / count, (idx - 1) * (gap / count), 0, 0),
        }, row)
        corner(chip, 6)
        local cStroke = stroke(chip, C.border, 1, 0.25)
        local state = item.default and true or false
        local api = {}
        local function paint(instant)
            local bg = state and C.accentSoft or C.control
            local tc = state and C.accent or C.sub
            local sc = state and C.accent or C.border
            local st = state and 0.05 or 0.25
            if instant then
                chip.BackgroundColor3 = bg; chip.TextColor3 = tc; cStroke.Color = sc; cStroke.Transparency = st
            else
                tw(chip, TI_SWITCH, { BackgroundColor3 = bg, TextColor3 = tc })
                tw(cStroke, TI_SWITCH, { Color = sc, Transparency = st })
            end
        end
        function api.Set(v) state = v and true or false; paint(false); if item.cb then item.cb(state) end; notifyAutoSave() end
        function api.Get() return state end
        bindTap(chip, function() api.Set(not state) end, function(down)
            tw(chip, TI_FAST, { BackgroundColor3 = down and C.controlHot or (state and C.accentSoft or C.control) })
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
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.fromOffset(44, 18), Position = UDim2.new(1, -54, 0, 7),
    }, f)
    corner(valPill, 5)
    local val = new("TextLabel", {
        Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.accent,
        BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
    }, valPill)

    local hit = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -24, 0, 22), Position = UDim2.new(0, 12, 1, -22),
    }, f)
    local track = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 6), Position = UDim2.new(0, 0, 0.5, -3),
    }, hit)
    corner(track, 3)
    local fill = new("Frame", { BackgroundColor3 = C.accent, BorderSizePixel = 0, Size = UDim2.new(0, 0, 1, 0) }, track)
    corner(fill, 3)
    local thumb = new("Frame", {
        BackgroundColor3 = C.text, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(12, 12), Position = UDim2.new(0, 0, 0.5, 0),
    }, track)
    corner(thumb, 6)
    local thStroke = stroke(thumb, C.accent, 1.5, 0.45)

    local value = math.clamp(default or min, min, max)
    local api = {}
    function api.Set(v)
        value = math.clamp(math.floor(v + 0.5), min, max)
        local a = (max > min) and (value - min) / (max - min) or 0
        fill.Size = UDim2.new(a, 0, 1, 0)
        thumb.Position = UDim2.new(a, 0, 0.5, 0)
        val.Text = tostring(value)
        if cb then cb(value) end
        notifyAutoSave()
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
        tw(fStroke, TI_FAST, { Color = active and C.accent or C.border, Transparency = active and 0.12 or 0.35 })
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

function UI.dropdown(page, title, desc, options, cb, opts)
    local ROW, ITEM, GAP, PAD = 40, 26, 3, 5
    local visCount = math.min(#options, 5)
    local listH = visCount * ITEM + math.max(0, visCount - 1) * GAP + PAD * 2
    local f, fStroke = cardBase(page, ROW, title, desc, 150)
    f.ClipsDescendants = false
    local pill = new("Frame", {
        BackgroundColor3 = C.control, BorderSizePixel = 0,
        Size = UDim2.fromOffset(132, 25), Position = UDim2.new(1, -142, 0, 7),
    }, f)
    corner(pill, 7)
    local pStroke = stroke(pill, C.border, 1, 0.25)
    local btn = new("TextButton", {
        Text = (options[1] or "-") .. "  ▾", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, AutoButtonColor = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(1, -12, 1, 0), Position = UDim2.fromOffset(6, 0), ZIndex = 3,
    }, pill)
    corner(btn, 7)
    local list = new("ScrollingFrame", {
        Visible = false, BackgroundColor3 = C.control, BorderSizePixel = 0, ZIndex = 6,
        Size = UDim2.new(1, -16, 0, listH), Position = UDim2.new(0, 8, 0, ROW + 3),
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.border,
    }, f)
    corner(list, 9)
    stroke(list, C.border, 1, 0.15)
    new("UIListLayout", { Padding = UDim.new(0, GAP), SortOrder = Enum.SortOrder.LayoutOrder }, list)
    new("UIPadding", { PaddingTop = UDim.new(0, PAD), PaddingBottom = UDim.new(0, PAD), PaddingLeft = UDim.new(0, PAD), PaddingRight = UDim.new(0, PAD) }, list)

    local current = options[1]
    local optBtns = {}
    local optStrokes = {}
    local api = { Get = function() return current end, frame = f }
    local function paintSelected()
        for opt, ob in pairs(optBtns) do
            local sel = (opt == current)
            ob.BackgroundColor3 = sel and C.accentSoft or C.card
            ob.TextColor3 = sel and C.accent or C.text
            local os = optStrokes[opt]
            if os then
                os.Color = sel and C.accent or C.border
                os.Transparency = sel and 0.2 or 0.6
            end
        end
    end
    local function setOpen(v)
        list.Visible = v
        f.Size = UDim2.new(1, 0, 0, v and (ROW + listH + 8) or ROW)
        btn.Text = tostring(current) .. (v and "  ▴" or "  ▾")
        tw(pStroke, TI_FAST, { Color = v and C.accent or C.border, Transparency = v and 0.1 or 0.25 })
        tw(fStroke, TI_FAST, { Color = v and C.accent or C.border, Transparency = v and 0.22 or 0.35 })
    end
    function api.Set(opt)
        current = opt
        btn.Text = tostring(opt) .. (list.Visible and "  ▴" or "  ▾")
        paintSelected()
        if cb then cb(opt) end
        notifyAutoSave()
    end
    for _, opt in ipairs(options) do
        local o = new("TextButton", {
            Text = "  " .. opt, Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.text,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
            BackgroundColor3 = C.card, BorderSizePixel = 0,
            AutoButtonColor = false, Size = UDim2.new(1, 0, 0, ITEM), ZIndex = 7,
        }, list)
        corner(o, 6)
        optStrokes[opt] = stroke(o, C.border, 1, 0.6)
        optBtns[opt] = o
        bindTap(o, function() api.Set(opt); setOpen(false) end, function(down)
            tw(o, TI_FAST, { BackgroundColor3 = down and C.controlHot or (opt == current and C.accentSoft or C.card) })
        end)
    end
    paintSelected()
    bindTap(btn, function() setOpen(not list.Visible) end, function(down)
        tw(pill, TI_FAST, { BackgroundColor3 = down and C.controlHot or C.control })
    end)
    if not (opts and opts.noSave) then register(page, title, api, "setting") end
    return api
end

function UI.statGrid(page)
    local g = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, page)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, g)
    return g
end

-- Stacked full-width pill row matching the reference screenshot 1:1 (label left, bold white value right)
function UI.stat(page, label)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 32),
    }, page)
    corner(f, 8)
    stroke(f, C.border, 1, 0.35)
    new("TextLabel", {
        Text = label, Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.sub,
        TextXAlignment = Enum.TextXAlignment.Left, BackgroundTransparency = 1,
        Size = UDim2.new(0.45, -12, 1, 0), Position = UDim2.fromOffset(12, 0),
    }, f)
    local v = new("TextLabel", {
        Text = "-", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.text,
        TextXAlignment = Enum.TextXAlignment.Right, BackgroundTransparency = 1, TextTruncate = Enum.TextTruncate.AtEnd,
        Size = UDim2.new(0.55, -12, 1, 0), Position = UDim2.new(0.45, 0, 0, 0),
    }, f)
    return v
end

function UI.textbox(page, placeholder, cb, opts)
    local f = new("Frame", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 36),
    }, page)
    corner(f, 8)
    stroke(f, C.border, 1, 0.35)
    local box = new("TextBox", {
        PlaceholderText = placeholder or "", Text = "", ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 11, TextColor3 = C.text, PlaceholderColor3 = C.dim,
        BackgroundColor3 = C.control, BorderSizePixel = 0, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -12, 0, 24), Position = UDim2.fromOffset(6, 6),
    }, f)
    corner(box, 6)
    local bStroke = stroke(box, C.border, 1, 0.3)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, box)
    local function onLost(enter)
        if cb then cb(box.Text, enter) end
        if not (opts and opts.noSave) then notifyAutoSave() end
    end
    if UI._core then
        UI._core.track(box.Focused:Connect(function() tw(bStroke, TI_FAST, { Color = C.accent, Transparency = 0.05 }) end))
        UI._core.track(box.FocusLost:Connect(function(enter)
            tw(bStroke, TI_FAST, { Color = C.border, Transparency = 0.3 })
            onLost(enter)
        end))
    else
        box.FocusLost:Connect(onLost)
    end
    if not (opts and opts.noSave) then
        register(page, placeholder, {
            Get = function() return box.Text end,
            Set = function(v)
                box.Text = tostring(v or "")
                if cb then cb(box.Text, false) end
            end,
        }, "setting")
    end
    return box
end

function UI.output(page)
    local f = new("Frame", { Size = UDim2.new(1, 0, 0, 148), BackgroundColor3 = C.head, BorderSizePixel = 0 }, page)
    corner(f, 8)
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
    corner(t, 7)
    stroke(t, C.accent, 1, 0.35)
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
