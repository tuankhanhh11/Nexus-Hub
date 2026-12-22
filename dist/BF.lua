-- BUILT FILE - do not edit. Edit src/ then run scripts/build.py

local genv = (getgenv and getgenv()) or _G

genv.__BF_CORE = (function()
local Core = {}
Core.config = {}
Core.logs = {}
Core._conns = {}
Core._threads = {}
Core._threadSet = {}
Core._tasks = {}
Core._cleanups = {}
Core.modules = {}

local LOG_CAP = 2000
local _logHead, _logCount = 1, 0
local spawn = (task and task.spawn) or function(f, ...) return coroutine.wrap(f)(...) end
local cancel = task and task.cancel

Core.config = {
    prefix = "[BF]",
    verbose = true,
    logToFile = false,
}
function Core.configure(overrides)
    for k, v in pairs(overrides or {}) do Core.config[k] = v end
    return Core.config
end

function Core.log(level, ...)
    local n = select("#", ...)
    local parts = table.create and table.create(n) or {}
    for i = 1, n do parts[i] = tostring((select(i, ...))) end
    local msg = table.concat(parts, " ")
    local now = (os.clock and os.clock()) or 0
    if _logCount > 0 and next(Core.logs) == nil then _logHead, _logCount = 1, 0 end
    local idx
    if _logCount < LOG_CAP then
        _logCount = _logCount + 1
        idx = ((_logHead + _logCount - 2) % LOG_CAP) + 1
    else
        idx = _logHead
        _logHead = (_logHead % LOG_CAP) + 1
    end
    Core.logs[idx] = { t = now, level = level, msg = msg }
    if Core.config.verbose then print(("%s %s: %s"):format(Core.config.prefix, level, msg)) end
    if Core.config.logToFile and writefile and appendfile then
        pcall(appendfile, "bf_script.log", ("%.2f %s %s\n"):format(now, level, msg))
    end
    return msg
end
function Core.info(...) return Core.log("INFO", ...) end
function Core.warn(...) return Core.log("WARN", ...) end
function Core.dumpLogs()
    if _logCount > 0 and next(Core.logs) == nil then _logHead, _logCount = 1, 0 end
    local out = table.create and table.create(_logCount) or {}
    for i = 1, _logCount do
        local e = Core.logs[((_logHead + i - 2) % LOG_CAP) + 1]
        if e then out[#out + 1] = ("%.2f %s %s"):format(e.t, e.level, e.msg) end
    end
    return table.concat(out, "\n")
end

function Core.track(conn)
    Core._conns[#Core._conns + 1] = conn
    return conn
end
function Core.spawn(fn, ...)
    local th, done
    local wrapped = function(...)
        local ok, err = pcall(fn, ...)
        done = true
        if th then Core._threadSet[th] = nil end
        if not ok then Core.warn("thread error:", tostring(err)) end
    end
    th = spawn(wrapped, ...)
    if not done and th and type(th) == "thread" then Core._threadSet[th] = true end
    return th
end

function Core.cancelTask(key)
    local entry = Core._tasks[key]
    if entry then
        entry.active = false
        Core._tasks[key] = nil
    end
end
function Core.schedule(key, interval, fn)
    Core.cancelTask(key)
    local entry = { active = true }
    Core._tasks[key] = entry
    Core.spawn(function()
        while entry.active do
            local ok, err = pcall(fn)
            if not ok then Core.warn("task", key, tostring(err)) end
            if not entry.active then break end
            local waitSec = (type(interval) == "function") and interval() or interval
            waitSec = tonumber(waitSec) or 0.1
            if waitSec < 0.02 then waitSec = 0.02 end
            task.wait(waitSec)
        end
        if Core._tasks[key] == entry then Core._tasks[key] = nil end
    end)
    return entry
end
function Core.onCleanup(fn)
    Core._cleanups[#Core._cleanups + 1] = fn
end
function Core.register(name, mod)
    Core.modules[name] = mod
    return mod
end

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")

Core._charParts = {}
Core._charPartsInit = false
local _charConns = {}
local function clearCharWatch()
    for i = 1, #_charConns do pcall(function() _charConns[i]:Disconnect() end) end
    _charConns = {}
end
local function bindChar(ch)
    clearCharWatch()
    local parts = {}
    Core._charParts = parts
    if not ch then return end
    for _, d in ipairs(ch:GetDescendants()) do
        if d:IsA("BasePart") then parts[#parts + 1] = d end
    end
    _charConns[#_charConns + 1] = ch.DescendantAdded:Connect(function(d)
        if d:IsA("BasePart") then parts[#parts + 1] = d end
    end)
    _charConns[#_charConns + 1] = ch.DescendantRemoving:Connect(function(d)
        for i = #parts, 1, -1 do
            if parts[i] == d then table.remove(parts, i); break end
        end
    end)
end
function Core.getCharParts()
    if not Core._charPartsInit then
        Core._charPartsInit = true
        local lp = Players.LocalPlayer
        if lp then
            bindChar(lp.Character)
            Core.track(lp.CharacterAdded:Connect(bindChar))
            Core.onCleanup(clearCharWatch)
        end
    end
    return Core._charParts
end

Core._enemies = {}
Core._enemiesByModel = {}
Core._enemiesInit = false
local _enemyFolder
local _enemyConns = {}
local function clearEnemyWatch()
    for i = 1, #_enemyConns do pcall(function() _enemyConns[i]:Disconnect() end) end
    _enemyConns = {}
end
local function addEnemy(e)
    if not e or Core._enemiesByModel[e] then return end
    local entry = {
        model = e,
        nameLower = e.Name:lower(),
        hum = e:FindFirstChildOfClass("Humanoid"),
        hrp = e:FindFirstChild("HumanoidRootPart") or (e:IsA("Model") and e.PrimaryPart or nil),
    }
    Core._enemiesByModel[e] = entry
    Core._enemies[#Core._enemies + 1] = entry
end
local function removeEnemy(e)
    local entry = Core._enemiesByModel[e]
    if not entry then return end
    Core._enemiesByModel[e] = nil
    local list = Core._enemies
    for i = #list, 1, -1 do
        if list[i] == entry then table.remove(list, i); break end
    end
end
local function bindEnemyFolder(folder)
    clearEnemyWatch()
    _enemyFolder = folder
    Core._enemies = {}
    Core._enemiesByModel = {}
    if not folder then return end
    for _, e in ipairs(folder:GetChildren()) do addEnemy(e) end
    _enemyConns[#_enemyConns + 1] = folder.ChildAdded:Connect(addEnemy)
    _enemyConns[#_enemyConns + 1] = folder.ChildRemoved:Connect(removeEnemy)
end
function Core.getEnemies()
    if not Core._enemiesInit then
        Core._enemiesInit = true
        bindEnemyFolder(workspace:FindFirstChild("Enemies"))
        Core.track(workspace.ChildAdded:Connect(function(c)
            if c.Name == "Enemies" then bindEnemyFolder(c) end
        end))
        Core.track(workspace.ChildRemoved:Connect(function(c)
            if c == _enemyFolder then bindEnemyFolder(nil) end
        end))
        Core.onCleanup(clearEnemyWatch)
    elseif not (_enemyFolder and _enemyFolder.Parent) then
        local f = workspace:FindFirstChild("Enemies")
        if f then bindEnemyFolder(f) end
    end
    return Core._enemies
end
function Core.enemyParts(entry)
    local m = entry.model
    if not (m and m.Parent) then return nil, nil end
    local hum = entry.hum
    if not (hum and hum.Parent) then
        hum = m:FindFirstChildOfClass("Humanoid")
        entry.hum = hum
    end
    local hrp = entry.hrp
    if not (hrp and hrp.Parent) then
        hrp = m:FindFirstChild("HumanoidRootPart") or (m:IsA("Model") and m.PrimaryPart or nil)
        entry.hrp = hrp
    end
    return hum, hrp
end

local CONFIG_FILE = "BF_config.json"
Core._activeConfig = "default"
Core._configReady = false
Core._loadingConfig = false
Core._saveGen = 0
function Core.gatherConfig()
    local t = {}
    local ui = Core.modules.ui
    if ui and ui._controls then
        for key, c in pairs(ui._controls) do
            local ok, v = pcall(c.get)
            if ok and v ~= nil then t[key] = v end
        end
    end
    return t
end
function Core.applyConfig(data)
    local ui = Core.modules.ui
    if not (ui and ui._controls) then return end
    local prev = Core._loadingConfig
    Core._loadingConfig = true
    local deferred = {}
    for key, v in pairs(data or {}) do
        local c = ui._controls[key]
        if c then
            if c.kind == "action" then
                deferred[#deferred + 1] = { c = c, v = v }
            else
                pcall(c.set, v)
            end
        end
    end
    for i = 1, #deferred do
        local item = deferred[i]
        pcall(item.c.set, item.v)
    end
    Core._loadingConfig = prev
end
function Core.queueAutoSave()
    if not Core._configReady or Core._loadingConfig or not writefile then return end
    Core._saveGen = (Core._saveGen or 0) + 1
    local gen = Core._saveGen
    local name = (Core._activeConfig and Core._activeConfig ~= "") and Core._activeConfig or "default"
    if task and task.delay then
        task.delay(0.6, function()
            if Core._saveGen == gen and Core._configReady then
                Core.saveNamedConfig(name)
            end
        end)
    else
        Core.saveNamedConfig(name)
    end
end
function Core.saveConfig(file)
    if not writefile then return false, "no writefile" end
    local ok, s = pcall(function() return HttpService:JSONEncode(Core.gatherConfig()) end)
    if not ok then return false, "encode failed" end
    local wok = pcall(writefile, file or CONFIG_FILE, s)
    return wok
end
function Core.loadConfig(file)
    file = file or CONFIG_FILE
    if not (isfile and readfile) then return false, "no readfile" end
    local ok = pcall(isfile, file)
    if not (ok and isfile(file)) then return false, "no file" end
    local rok, data = pcall(function() return HttpService:JSONDecode(readfile(file)) end)
    if rok and type(data) == "table" then Core.applyConfig(data); return true end
    return false, "decode failed"
end

local LAST_FILE = "BF_lastcfg.txt"
local function cfgFile(name) return "BF_cfg_" .. name .. ".json" end
function Core.listConfigs()
    local names = {}
    if not listfiles then return names end
    local ok, files = pcall(listfiles, "")
    if not ok or not files then ok, files = pcall(listfiles, ".") end
    if files then
        for _, f in ipairs(files) do
            local n = tostring(f):match("BF_cfg_(.+)%.json$")
            if n then names[#names + 1] = n end
        end
    end
    return names
end
function Core.saveNamedConfig(name)
    if not writefile or not name or name == "" then return false end
    Core._activeConfig = name
    local ok, s = pcall(function() return HttpService:JSONEncode(Core.gatherConfig()) end)
    if not ok then return false end
    local wok = pcall(writefile, cfgFile(name), s)
    if wok then pcall(writefile, LAST_FILE, name) end
    return wok
end
function Core.loadNamedConfig(name)
    if not name or name == "" or not (isfile and readfile) then return false end
    local f = cfgFile(name)
    if not (pcall(isfile, f) and isfile(f)) then return false end
    local rok, data = pcall(function() return HttpService:JSONDecode(readfile(f)) end)
    if rok and type(data) == "table" then
        Core._activeConfig = name
        Core.applyConfig(data)
        if writefile then pcall(writefile, LAST_FILE, name) end
        return true
    end
    return false
end
function Core.loadLastConfig()
    if not (isfile and readfile) then return false end
    if pcall(isfile, LAST_FILE) and isfile(LAST_FILE) then
        local ok, name = pcall(readfile, LAST_FILE)
        if ok and name and name ~= "" and Core.loadNamedConfig(name) then return true end
    end
    if Core.loadNamedConfig("default") then return true end
    return Core.loadConfig(CONFIG_FILE)
end

function Core.unload()
    for _, m in pairs(Core.modules) do
        if type(m) == "table" and type(m.stop) == "function" then pcall(m.stop) end
    end
    for _, fn in ipairs(Core._cleanups) do pcall(fn) end
    for _, entry in pairs(Core._tasks) do entry.active = false end
    Core._tasks = {}
    for _, c in ipairs(Core._conns) do pcall(function() c:Disconnect() end) end
    for th in pairs(Core._threadSet) do if cancel then pcall(cancel, th) end end
    for _, th in ipairs(Core._threads) do if cancel then pcall(cancel, th) end end
    Core._conns, Core._threads, Core._threadSet, Core._cleanups, Core.modules = {}, {}, {}, {}, {}
    Core._charParts, Core._charPartsInit = {}, false
    Core._enemies, Core._enemiesByModel, Core._enemiesInit, _enemyFolder = {}, {}, false, nil
    Core._configReady, Core._loadingConfig = false, false
    Core.info("unloaded")
end

function Core.selfTest()
    Core.configure({ verbose = false })
    assert(Core.config.verbose == false, "configure override")
    Core.info("hello", 42)
    assert(Core.logs[#Core.logs].msg == "hello 42", "log join")
    local closed = 0
    Core.track({ Disconnect = function() closed = closed + 1 end })
    Core.onCleanup(function() closed = closed + 1 end)
    local ran = false
    Core.register("t", { stop = function() ran = true end })
    Core.unload()
    assert(ran, "module.stop called")
    assert(closed == 2, "conn + cleanup fired")
    assert(next(Core.modules) == nil and #Core._conns == 0, "state cleared")
    Core.configure({ verbose = true })
    print("core.selfTest OK")
    return true
end

return Core
end)()

genv.__BF_UI = (function()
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

    new("Frame", {
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1),
        BackgroundColor3 = C.divider, BorderSizePixel = 0, ZIndex = 4,
    }, header)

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

    local content = new("Frame", {
        Name = "Content", Size = UDim2.new(1, -SIDE_W, 1, -HEAD_H), Position = UDim2.fromOffset(SIDE_W, HEAD_H),
        BackgroundTransparency = 1, ClipsDescendants = true,
    }, root)
    UI._pages = content

    Core.track(search:GetPropertyChangedSignal("Text"):Connect(function()
        UI._searchQ = search.Text:lower()
        UI.refreshTabs()
    end))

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
    new("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.65, 0.4),
            NumberSequenceKeypoint.new(1, 0.9),
        }),
    }, btn)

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
end)()

genv.__BF_TELEPORT = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local M = {}
M.config = { speed = 200, autoStop = true }   -- autoStop cancels active tween whenever a feature toggles
M._tween = nil
M._tweenConn = nil
M._tweenTarget = nil
M._flyBV = nil
M._savedCollide = {}
M._charParts = {}
M.waypoints = {}

M.islands = {
    { name = "Middle Town",        pos = Vector3.new(-1193.9, 12, -549.8) },
    { name = "Pirate Starter",     pos = Vector3.new(1038, 15, 1550) },
    { name = "Marine Starter",     pos = Vector3.new(-2674.5, 32.1, 2187.0) },
    { name = "Jungle",             pos = Vector3.new(-1866.3, 29.9, 21.6) },
    { name = "Buggy Island",       pos = Vector3.new(-981.0, 30.4, 3966.8) },
    { name = "Desert Island",      pos = Vector3.new(999.9, 7.6, 4490.3) },
    { name = "Snow Island",        pos = Vector3.new(1519.5, 78.0, -1510.9) },
    { name = "Marineford",         pos = Vector3.new(-4763.7, 13.4, 4288.8) },
    { name = "Sky Islands",        pos = Vector3.new(-4973.7, 280.7, -1119.4) },
    { name = "Mob Island (Saber)", pos = Vector3.new(-1527.2, 34.1, -33.2) },
    { name = "Impel Down",         pos = Vector3.new(5278.6, 7.1, 391.6) },
    { name = "Colosseum",          pos = Vector3.new(-1973.1, 9.0, -2744.9) },
    { name = "Volcano",            pos = Vector3.new(-5623.8, 17.0, 8314.1) },
    { name = "Fishman Island",     pos = Vector3.new(3894.3, 4.0, -1915.2) },
    { name = "Upper Sky Islands",  pos = Vector3.new(-6040.2, 5468.0, 1734.2) },
    { name = "Water 7",            pos = Vector3.new(5430.4, 78.0, 3953.6) },
}
M.islands2 = {
    { name = "Kingdom of Rose",  pos = Vector3.new(-195.1, 155.3, 279.9) },
    { name = "Café",             pos = Vector3.new(-380.4, 72.8, 303.2) },
    { name = "Mansion",          pos = Vector3.new(-393.3, 367.3, 687.5) },
    { name = "Colosseum",        pos = Vector3.new(-1836.4, 72.8, 1360.2) },
    { name = "Swan's Room",      pos = Vector3.new(2293.7, 12.5, 663.1) },
    { name = "Factory",          pos = Vector3.new(431.0, 238.4, -433.2) },
    { name = "Green Zone",       pos = Vector3.new(-2340.8, 155.3, -3396.3) },
    { name = "Dark Arena",       pos = Vector3.new(3807.1, 11.8, -3452.2) },
    { name = "Graveyard Island", pos = Vector3.new(-5577.9, 87.6, -782.2) },
    { name = "Snow Mountain",    pos = Vector3.new(856.2, 50.3, -5278.3) },
    { name = "Hot and Cold",     pos = Vector3.new(-5734.3, 49.4, -5146.4) },
    { name = "Cursed Ship",      pos = Vector3.new(900.9, 144.0, 33072.6) },
    { name = "Ice Castle",       pos = Vector3.new(6062.3, 155.3, -6880.9) },
    { name = "Forgotten Island", pos = Vector3.new(-3194.2, 155.3, -10795.3) },
}
M.bosses2 = {
    { name = "Diamond", pos = Vector3.new(-1711.4, 206.0, -97.1) },
    { name = "Jeremy", pos = Vector3.new(2338.0, 451.4, 700.1) },
    { name = "Smoke Admiral", pos = Vector3.new(-4857.4, 233.7, -5583.2) },
    { name = "Awakened Ice Admiral", pos = Vector3.new(6551.8, 325.3, -6989.9) },
    { name = "rip_indra", pos = Vector3.new(-26952.3, 21.5, 329.4) },
}
M.islands3 = {
    { name = "Port Town",              pos = Vector3.new(-610.4, 57.8, 6436.3) },
    { name = "Dragon Dojo",            pos = Vector3.new(5704.4, 1168.1, 937.0) },
    { name = "Castle on the Sea",      pos = Vector3.new(-5436.6, 815.6, -2701.7) },
    { name = "Floating Turtle",        pos = Vector3.new(-12164.6, -548.9, -8454.9) },
    { name = "Friendly Arena",         pos = Vector3.new(5012.8, 72.8, -1570.6) },
    { name = "Great Tree",             pos = Vector3.new(3036.3, 815.6, -7149.9) },
    { name = "Haunted Castle",         pos = Vector3.new(-9530.6, -132.9, 5763.1) },
    { name = "Beautiful Pirate Domain",pos = Vector3.new(5366.6, 71.2, -225.9) },
    { name = "Mansion",                pos = Vector3.new(-12547.7, 290.1, -7487.1) },
    { name = "North Pole",             pos = Vector3.new(-1141.1, 57.8, -14480.7) },
    { name = "Sea of Treats",          pos = Vector3.new(-1505.3, 57.8, -10724.1) },
    { name = "Secret Temple",          pos = Vector3.new(5226.2, 63.5, 858.8) },
    { name = "Tiki Outpost",           pos = Vector3.new(-16641.5, 213.3, 435.4) },
    { name = "Heavenly Dimension",     pos = Vector3.new(-22709.6, 5259.0, 3886.6) },
    { name = "Hell Dimension",         pos = Vector3.new(-22737.6, 5120.0, 2234.6) },
}
M.bosses3 = {
    { name = "Kilo Admiral", pos = Vector3.new(2998.3, 508.8, -7344.3) },
    { name = "Captain Elephant", pos = Vector3.new(-13365.5, 321.2, -8485.0) },
    { name = "Longma", pos = Vector3.new(-10156.2, 337.8, -9445.9) },
    { name = "Cake Queen", pos = Vector3.new(-678.5, 381.9, -11114.3) },
    { name = "Cake Prince", pos = Vector3.new(-2089.9, 4536.9, -14800.0) },
}
M.bosses = {
    { name = "Chef", pos = Vector3.new(-1120.5, 54.7, 4121.2) },
    { name = "Yeti", pos = Vector3.new(1181.7, 104.0, -1616.9) },
    { name = "Mob Boss", pos = Vector3.new(-2880.7, 6.7, 5430.9) },
    { name = "Saber Expert", pos = Vector3.new(-1527.2, 34.1, -33.2) },
    { name = "Warden", pos = Vector3.new(5623.2, 1.4, 733.8) },
    { name = "Magma General", pos = Vector3.new(-5625.7, 55.4, 8623.0) },
    { name = "Fishman Lord", pos = Vector3.new(61352.9, 67.2, 1029.1) },
    { name = "Sky Warlord", pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
    { name = "Cyborg", pos = Vector3.new(6252.4, 9.3, 4941.4) },
    { name = "Ice Admiral", pos = Vector3.new(1212.4, 20.4, -1429.6) },
}

function M.hrp() local ch = LP and LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
function M.isActive() return M._tween ~= nil end

local function restoreCollide()
    local player = M._core and M._core.modules.player
    if player and player.config and player.config.noclip then
        M._savedCollide = {}
        return
    end
    for part, was in pairs(M._savedCollide) do
        if part and part.Parent then pcall(function() part.CanCollide = was end) end
    end
    M._savedCollide = {}
end

local function clearFlyBV()
    if M._flyBV then
        pcall(function() M._flyBV:Destroy() end)
        M._flyBV = nil
    end
end

local function ensureFlyBV(hrp)
    if not hrp then return end
    if M._flyBV and M._flyBV.Parent == hrp then return M._flyBV end
    clearFlyBV()
    local existing = hrp:FindFirstChild("__NexusFlyBV")
    if existing then existing:Destroy() end
    local bv = Instance.new("BodyVelocity")
    bv.Name = "__NexusFlyBV"
    bv.MaxForce = Vector3.new(1e5, 1e5, 1e5)
    bv.Velocity = Vector3.zero
    bv.P = 1250
    bv.Parent = hrp
    M._flyBV = bv
    return bv
end

local function disconnectStepConn()
    if M._stepConn then pcall(function() M._stepConn:Disconnect() end); M._stepConn = nil end
end
local function ensureStepConn()
    if M._stepConn then return end
    M._stepConn = RunService.Stepped:Connect(function()
        if not M._tween then disconnectStepConn(); return end
        local parts = (M._core and M._core.getCharParts and M._core.getCharParts()) or M._charParts
        for i = 1, #parts do
            local part = parts[i]
            if part.Parent and part.CanCollide then
                if M._savedCollide[part] == nil then M._savedCollide[part] = true end
                part.CanCollide = false
            end
        end
    end)
end

function M.cancel()
    M._tweenTarget = nil
    if M._tweenConn then pcall(function() M._tweenConn:Disconnect() end); M._tweenConn = nil end
    if M._tween then pcall(function() M._tween:Cancel() end); M._tween = nil end
    disconnectStepConn()
    clearFlyBV()
    restoreCollide()
end
function M.autoCancel()
    if M.config.autoStop and M._tween then M.cancel() end
end

function M.go(pos)
    local hrp = M.hrp()
    if not hrp or not pos then return end
    local dist = (hrp.Position - pos).Magnitude
    if dist <= 2 then
        M.cancel()
        return
    end
    if M._tween and M._tweenTarget and (M._tweenTarget - pos).Magnitude < 4 then
        return M._tween
    end
    local speed = math.max(M.config.speed, 1)
    local t = math.clamp(dist / speed, 0.05, 90)
    if M._tweenConn then pcall(function() M._tweenConn:Disconnect() end); M._tweenConn = nil end
    if M._tween then pcall(function() M._tween:Cancel() end); M._tween = nil end
    ensureFlyBV(hrp)
    M._tweenTarget = pos
    local goal = CFrame.new(pos) * hrp.CFrame.Rotation
    local tw = TweenService:Create(hrp, TweenInfo.new(t, Enum.EasingStyle.Linear), { CFrame = goal })
    M._tween = tw
    ensureStepConn()
    M._tweenConn = tw.Completed:Connect(function()
        if M._tween == tw then
            M._tween = nil
            M._tweenTarget = nil
            if M._tweenConn then M._tweenConn:Disconnect(); M._tweenConn = nil end
            disconnectStepConn()
            clearFlyBV()
            restoreCollide()
        end
    end)
    tw:Play()
    if M._core then M._core.info("fly ->", pos) end
    return tw
end

M.secondSea = { captain = Vector3.new(-1130.2, 9.2, 1714.9), level = 700 }

local _commF
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = RS:FindFirstChild("Remotes")
    _commF = r and r:FindFirstChild("CommF_")
    return _commF
end
local function playerLevel()
    local ok, lv = pcall(function() return LP.Data.Level.Value end)
    return (ok and lv) or 0
end

function M.setAutoSecondSea(on)
    M.autoCancel()
    M._seaOn = on
    M._seaGen = (M._seaGen or 0) + 1
    if not (on and M._core) then return end
    local gen = M._seaGen
    M._core.spawn(function()
        local function finish(msg)
            if msg and M._ui then M._ui.notify(msg) end
            M._seaOn = false
            if M._seaToggle and M._seaToggle.Get() then M._seaToggle.Set(false) end
        end
        local lv = playerLevel()
        if lv < M.secondSea.level then
            finish(("Auto Second Sea: requires level %d (you are %d)"):format(M.secondSea.level, lv))
            return
        end
        M.go(M.secondSea.captain + Vector3.new(0, 4, 0))
        for _ = 1, 80 do
            if not M._seaOn or M._seaGen ~= gen then return end
            local h = M.hrp()
            if h and (h.Position - M.secondSea.captain).Magnitude < 25 then break end
            task.wait(0.25)
        end
        local c = commF()
        if c then
            local ok, res = pcall(function() return c:InvokeServer("TravelDressrosa") end)
            if M._core then M._core.info("Auto Second Sea", "TravelDressrosa", "ok=" .. tostring(ok), tostring(res)) end
            finish("Traveling to the Second Sea...")
        else
            finish("Auto Second Sea: remote missing")
        end
    end)
end

M.thirdSea = { level = 1500 }
function M.travelMain()
    local c = commF()
    if not c then if M._ui then M._ui.notify("Remote missing") end return end
    local ok, res = pcall(function() return c:InvokeServer("TravelMain") end)
    if M._core then M._core.info("TravelMain", "ok=" .. tostring(ok), tostring(res)) end
    if M._ui then M._ui.notify(ok and "Traveling to First Sea..." or "TravelMain failed") end
end
function M.portal(pos)
    local c = commF()
    if not c then if M._ui then M._ui.notify("Remote missing") end return false end
    M.autoCancel()
    local ok, res = pcall(function() return c:InvokeServer("requestEntrance", pos) end)
    if M._core then M._core.info("requestEntrance", tostring(pos), "ok=" .. tostring(ok), tostring(res)) end
    return ok
end
M.portals = {
    Sea1 = {
        { "Sky Island 2", Vector3.new(-4607.82275, 872.54248, -1667.55688) },
        { "Upper Skylands", Vector3.new(-7894.61768, 5547.14160, -380.29120) },
        { "Underwater City", Vector3.new(61163.85156, 11.67969, 1819.78418) },
    },
    Sea2 = {
        { "Cursed Ship", Vector3.new(923.21252, 126.97601, 32852.83203) },
        { "Flaming (Inside)", Vector3.new(2285, 15, 905) },
        { "Flaming (Outside)", Vector3.new(-6508.55811, 5000.03500, -132.83954) },
    },
    Sea3 = {
        { "Castle on the Sea", Vector3.new(-5097.93164, 316.44702, -3142.66602) },
        { "Floating Mansion", Vector3.new(-12471.16992, 374.94025, -7551.67773) },
        { "Hydra Arena", Vector3.new(5661.53223, 1013.09076, -334.96500) },
        { "Temple of Time", Vector3.new(28310.0234, 14895.1123, 109.45674) },
    },
}
function M.setAutoThirdSea(on)
    M.autoCancel()
    M._sea3On = on
    M._sea3Gen = (M._sea3Gen or 0) + 1
    if not (on and M._core) then return end
    local gen = M._sea3Gen
    M._core.spawn(function()
        if not M._sea3On or M._sea3Gen ~= gen then return end
        local function finish(msg)
            if msg and M._ui then M._ui.notify(msg) end
            M._sea3On = false
            if M._sea3Toggle and M._sea3Toggle.Get() then M._sea3Toggle.Set(false) end
        end
        local lv = playerLevel()
        if lv < M.thirdSea.level then
            finish(("Auto Third Sea: requires level %d (you are %d)"):format(M.thirdSea.level, lv))
            return
        end
        local c = commF()
        if c then
            local ok, res = pcall(function() return c:InvokeServer("TravelZou") end)
            if M._core then M._core.info("Auto Third Sea", "TravelZou", "ok=" .. tostring(ok), tostring(res)) end
            finish("Traveling to the Third Sea...")
        else
            finish("Auto Third Sea: remote missing")
        end
    end)
end

function M.stop() M.cancel(); M._seaOn, M._sea3On = false, false end

function M.init(Core, UI)
    M._core, M._ui = Core, UI

    M._charParts = Core.getCharParts()
    Core.onCleanup(disconnectStepConn)

    local page = UI.page("Travel")

    UI.section(page, "CURRENT LOCATION")
    UI.button(page, "Notify current position", "Show and log your coordinates", function()
        local hrp = M.hrp()
        if not hrp then UI.notify("No character"); return end
        local p = hrp.Position
        UI.notify(("X %.1f   Y %.1f   Z %.1f"):format(p.X, p.Y, p.Z))
        Core.info("pos", ("%.1f, %.1f, %.1f"):format(p.X, p.Y, p.Z))
    end)

    UI.button(page, "Set Spawn Here", "Set your respawn point to this location", function()
        local c = commF()
        if not c then UI.notify("Remote missing"); return end
        local ok, res = pcall(function() return c:InvokeServer("SetSpawnPoint") end)
        local done = ok and res ~= 0 and res ~= nil
        UI.notify(done and "Spawn point set here" or "Set spawn failed (too far from a spawn?)")
        Core.info("SetSpawnPoint", "ok=" .. tostring(ok), tostring(res))
    end)

    local function goList(sea, section, label, hint, list)
        local g = UI.group(page, sea)
        UI.section(g, section)
        local names = {}
        for _, e in ipairs(list) do names[#names + 1] = e.name end
        local dd = UI.dropdown(g, label, hint, names, function(_) end)
        UI.button(g, "Go to " .. label:lower(), "Fly there", function()
            for _, e in ipairs(list) do if e.name == dd.Get() then M.go(e.pos + Vector3.new(0, 5, 0)); break end end
        end)
    end

    goList("Sea1", "ISLANDS", "Island", "Fly to an island", M.islands)
    goList("Sea1", "BOSSES", "Boss", "Fly to a boss", M.bosses)
    goList("Sea2", "ISLANDS", "Island 2", "Fly to an island", M.islands2)
    goList("Sea2", "BOSSES", "Boss 2", "Fly to a boss", M.bosses2)
    goList("Sea3", "ISLANDS", "Island 3", "Fly to an island", M.islands3)
    goList("Sea3", "BOSSES", "Boss 3", "Fly to a boss", M.bosses3)

    local seaGroup = UI.group(page, "Sea1,Sea2,Sea3")
    UI.section(seaGroup, "SEA TRAVEL")
    M._seaToggle = UI.toggle(seaGroup, "Auto Second Sea",
        "Fly to the Experienced Captain and sail to Sea 2 (requires Lv 700)", false,
        function(s) M.setAutoSecondSea(s) end)
    UI.button(seaGroup, "Go to Experienced Captain", "Fly to the Sea 2 ferry NPC", function()
        M.go(M.secondSea.captain + Vector3.new(0, 4, 0))
    end)
    M._sea3Toggle = UI.toggle(seaGroup, "Auto Third Sea",
        "Sail from Sea 2 to Sea 3 via Mr. Captain (requires Lv 1500)", false,
        function(s) M.setAutoThirdSea(s) end)
    UI.button(seaGroup, "Go to First Sea", "Return to Sea 1 (TravelMain)", function() M.travelMain() end)

    for _, sea in ipairs({ "Sea1", "Sea2", "Sea3" }) do
        local list = M.portals[sea]
        if list and #list > 0 then
            local pg = UI.group(page, sea)
            UI.section(pg, "INSTANT PORTALS")
            for _, p in ipairs(list) do
                UI.button(pg, p[1], "Instant portal teleport", function()
                    UI.notify(M.portal(p[2]) and ("Portal: " .. p[1]) or "Portal failed")
                end)
            end
        end
    end

    UI.section(page, "WAYPOINTS")
    local function addBtn(w) UI.button(page, "Go: " .. w.name, "Saved waypoint", function() M.go(w.pos) end) end
    for _, w in ipairs(M.waypoints) do addBtn(w) end
    local nameBox = UI.textbox(page, "New waypoint name...", nil, { noSave = true })
    UI.button(page, "Save current position", "Store your position as a waypoint", function()
        local hrp = M.hrp()
        if not hrp then UI.notify("No character"); return end
        local name = (nameBox.Text ~= "" and nameBox.Text) or ("WP " .. (#M.waypoints + 1))
        local w = { name = name, pos = hrp.Position }
        M.waypoints[#M.waypoints + 1] = w
        addBtn(w); nameBox.Text = ""
        UI.notify("Saved: " .. name)
    end)

    local settingsPage = UI.page("Settings")
    if settingsPage then
        UI.section(settingsPage, "MOVEMENT & TWEEN")
        UI.toggle(settingsPage, "Auto Stop Tween", "Cancel active flight immediately on toggle changes", M.config.autoStop, function(s)
            M.config.autoStop = s
            if s then M.cancel() end
        end)
        UI.slider(settingsPage, "Tween speed", "Flight speed (studs/s)", 80, 350, M.config.speed, function(v) M.config.speed = v end)
        UI.button(settingsPage, "Stop tween now", "Immediately stop any active flight", function() M.cancel(); UI.notify("Tween stopped") end)
    end

    Core.register("teleport", M)
    return M
end

return M
end)()

genv.__BF_COMBAT = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VIM = game:GetService("VirtualInputManager")
local LP = Players.LocalPlayer

local M = {}
M.SPEEDS = {
    Low = 0.25,
    Medium = 0.15,
    Fast = 0.08,
    ["Super Fast"] = 0.04,
}
M.config = {
    range = 120, delay = 0.15,
    targetPlayers = true, playerRange = 60,
    fast = true, fastMode = "Fast",
    auraRange = 60, losCheck = true,
    aimSmooth = 0.15, aimPredict = true, aimPredictScale = 0.14, aimFov = 180,
    comboCycle = false, comboDelay = 0.35,
    orbit = false, orbitRadius = 10, orbitSpeed = 4,
    clickInterval = 0.25,
    keys = { Z = true, X = true, C = false, V = false, F = false },
    followDist = 6, attack1v1 = false,
    spectate = false, aim = false,
}
M._attacking, M._lastAtkAt = false, 0
M.lastHitId = nil
M._combo, M._hooked = 0, false
M._mobAuto, M._playerAuto, M._aura, M._autoClick, M._follow = false, false, false, false, false
M._wasSpectate = false

M.bounty = {
    noFriends = true, noCup = true,
    safePct = 20,
    invisKen = false,
    chatKill = false, chatMsg = "gg",
    maxTime = 20,
    team = "Both",
    method = "Nearest",
}
M._bountyOn, M._noStunOn = false, false
M._bountySkip = {}

local _regAtk, _regHit, _tcs
local function net()
    if _regAtk and _regAtk.Parent and _regHit and _regHit.Parent then
        return _regAtk, _regHit
    end
    local mods = RS:FindFirstChild("Modules")
    local n = mods and mods:FindFirstChild("Net")
    if not n then return end
    _regAtk = n:FindFirstChild("RE/RegisterAttack")
    _regHit = n:FindFirstChild("RE/RegisterHit")
    return _regAtk, _regHit
end
local function effDelay()
    return M.SPEEDS[M.config.fastMode] or (M.config.fast and 0.08 or M.config.delay)
end
local function autoCancelTween()
    local tp = M._core and M._core.modules.teleport
    if tp and tp.autoCancel then tp.autoCancel() end
end
local function fireFruitM1(targetPos, hrpPart)
    local ch = LP.Character
    local tool = ch and ch:FindFirstChildOfClass("Tool")
    if not tool then return end
    local orig = tool:GetAttribute("OriginalName")
    local isFruit = (tool.ToolTip == "Blox Fruit") or (orig and tostring(orig):find("-") ~= nil)
    if not isFruit then return end
    local lcr = tool:FindFirstChild("LeftClickRemote")
    if lcr and hrpPart and targetPos then
        local delta = targetPos - hrpPart.Position
        local dir = (delta.Magnitude > 0.01) and delta.Unit or hrpPart.CFrame.LookVector
        pcall(function() lcr:FireServer(dir, M._combo) end)
    end
end

function M.hrp() local ch = LP and LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

local function isFishingRod(t)
    if not t then return false end
    local tip = t.ToolTip
    return (tip and (tostring(tip):find("Fishing") or tostring(tip):find("Rod"))) or t.Name:find("Rod") ~= nil
end
local function ensureNotRod()
    local ch = LP.Character
    local eq = ch and ch:FindFirstChildOfClass("Tool")
    if eq and isFishingRod(eq) then
        local hum = ch:FindFirstChildOfClass("Humanoid")
        if hum then pcall(function() hum:UnequipTools() end) end
    end
end

local _losParams = RaycastParams.new()
_losParams.FilterType = Enum.RaycastFilterType.Exclude
local _losFilter = { nil, nil }
local function losClear(fromPos, part, ignore)
    _losFilter[1] = LP.Character
    _losFilter[2] = ignore
    _losParams.FilterDescendantsInstances = _losFilter
    return workspace:Raycast(fromPos, part.Position - fromPos, _losParams) == nil
end

local genv = (getgenv and getgenv()) or _G
function M.installCapture()
    if not (hookmetamethod and getnamecallmethod and checkcaller and newcclosure) then
        if M._core then M._core.warn("no hook API: hitId capture unavailable") end
        return
    end
    local _, RegisterHit = net()
    local state = genv.__BF_CAPTURE_STATE
    if state then
        state.active = true
        state.target = RegisterHit
        state.mod = M
        M._hooked = true
        M._capturing = true
        return
    end
    state = { active = true, target = RegisterHit, mod = M }
    genv.__BF_CAPTURE_STATE = state
    M._capturing = true
    local old
    old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        if state.active and not checkcaller() and getnamecallmethod() == "FireServer" and self == state.target then
            local a4 = select(4, ...)
            if a4 ~= nil then
                state.mod.lastHitId = a4
            elseif select("#", ...) == 1 then
                local a1 = select(1, ...)
                if type(a1) == "string" then state.mod.lastHitId = a1 end
            end
        end
        return old(self, ...)
    end))
    M._hooked = true
end

local function isRaidChip(t) return t.Name:find("Microchip") ~= nil end
local function reequipWeapon()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local tool = ch:FindFirstChildOfClass("Tool")
    if tool and (isFishingRod(tool) or isRaidChip(tool)) then tool = nil end
    if not tool then
        local bp = LP:FindFirstChild("Backpack")
        if bp then for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") and not isFishingRod(t) and not isRaidChip(t) then tool = t; break end
        end end
    end
    if tool then
        pcall(function() hum:UnequipTools() end)
        task.wait(0.15)
        pcall(function() hum:EquipTool(tool) end)
    end
end
function M.setupHitId()
    M.installCapture()
    task.spawn(function()
        ensureNotRod()
        reequipWeapon()
        task.wait(0.5)
        if M.lastHitId then
            if M._core then M._core.info("hitId captured", tostring(M.lastHitId)) end
            return
        end
        local _, RegisterHit = net()
        if RegisterHit then
            local id = tostring(LP.UserId):sub(2, 4) .. tostring(coroutine.running()):sub(11, 15)
            pcall(function() RegisterHit:FireServer(id) end)
            M.lastHitId = id
            if M._core then M._core.warn("hitId fallback generated", tostring(id)) end
        end
    end)
end

function M.nearest(range)
    local hrp = M.hrp()
    if not hrp then return end
    local best, bestD
    local myPos = hrp.Position
    if M._core and M._core.getEnemies then
        local entries = M._core.getEnemies()
        for i = 1, #entries do
            local entry = entries[i]
            local hum, part = M._core.enemyParts(entry)
            if hum and hum.Health > 0 and part then
                local d = (part.Position - myPos).Magnitude
                if d <= range and (not bestD or d < bestD) then best, bestD = entry.model, d end
            end
        end
        return best
    end
    local folder = workspace:FindFirstChild("Enemies")
    if not folder then return end
    for _, e in ipairs(folder:GetChildren()) do
        local hum = e:FindFirstChildOfClass("Humanoid")
        local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
        if hum and hum.Health > 0 and part then
            local d = (part.Position - myPos).Magnitude
            if d <= range and (not bestD or d < bestD) then best, bestD = e, d end
        end
    end
    return best
end

local _lastAnyScan = 0
function M.nearestAny(range)
    range = range or 1e9
    local hit = M.nearest(range)
    if hit then return hit end
    local h = M.hrp(); if not h then return end
    local myPos = h.Position
    local best, bestD
    local ok, parts = pcall(function() return workspace:GetPartBoundsInRadius(myPos, math.min(range, 600)) end)
    if ok and type(parts) == "table" then
        local seen = {}
        for i = 1, #parts do
            local model = parts[i]:FindFirstAncestorOfClass("Model")
            if model and not seen[model] and model ~= LP.Character and not Players:GetPlayerFromCharacter(model) then
                seen[model] = true
                local hum = model:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health > 0 then
                    local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
                    if part then
                        local dd = (part.Position - myPos).Magnitude
                        if dd <= range and (not bestD or dd < bestD) then best, bestD = model, dd end
                    end
                end
            end
        end
        if best or range <= 600 then return best end
    end
    local now = os.clock()
    if now - _lastAnyScan < 2 then return end
    _lastAnyScan = now
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Humanoid") and d.Health > 0 then
            local model = d.Parent
            if model and model ~= LP.Character and not Players:GetPlayerFromCharacter(model) then
                local part = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
                if part then
                    local dd = (part.Position - myPos).Magnitude
                    if dd <= range and (not bestD or dd < bestD) then best, bestD = model, dd end
                end
            end
        end
    end
    return best
end

function M.nearestPlayer(range)
    local h = M.hrp()
    if not h then return end
    local best, bestD
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p ~= LP and p.Character
        local ph = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if ph and hum and hum.Health > 0 then
            local d = (ph.Position - h.Position).Magnitude
            if (not range or d <= range) and (not bestD or d < bestD) then best, bestD = ch, d end
        end
    end
    return best
end

function M.attackOnce(enemy)
    if not enemy or M._attacking then return end
    local now = os.clock()
    if (now - M._lastAtkAt) < effDelay() then return end
    M._attacking = true
    M._lastAtkAt = now
    ensureNotRod()
    local RegisterAttack, RegisterHit = net()
    local part = enemy:FindFirstChild("HumanoidRootPart") or enemy.PrimaryPart
        or enemy:FindFirstChildWhichIsA("BasePart")
    if RegisterAttack and RegisterHit and part then
        M._combo = (M._combo % 4) + 1
        pcall(function()
            RegisterAttack:FireServer(0.4, M._combo)
            RegisterHit:FireServer(part, {}, nil, M.lastHitId)
        end)
        fireFruitM1(part.Position, M.hrp())
    end
    M._attacking = false
end

function M.attackMany(list)
    if #list == 0 or M._attacking then return end
    local now = os.clock()
    if (now - M._lastAtkAt) < effDelay() then return end
    M._attacking = true
    M._lastAtkAt = now
    ensureNotRod()
    local RegisterAttack, RegisterHit = net()
    if RegisterAttack and RegisterHit then
        M._combo = (M._combo % 4) + 1
        pcall(function() RegisterAttack:FireServer(0.4, M._combo) end)
        local h, firstPos = M.hrp(), nil
        for _, e in ipairs(list) do
            local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
            if part then
                if not firstPos then firstPos = part.Position end
                pcall(function() RegisterHit:FireServer(part, {}, nil, M.lastHitId) end)
            end
        end
        if firstPos then fireFruitM1(firstPos, h) end
    end
    M._attacking = false
end

function M.playersInRange(range)
    local h, list = M.hrp(), {}
    if not h then return list end
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p ~= LP and p.Character
        local ph = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if ph and hum and hum.Health > 0 and (ph.Position - h.Position).Magnitude <= range then
            list[#list + 1] = ch
        end
    end
    return list
end
function M.attackPlayersInRange(range)
    local list = M.playersInRange(range)
    if #list > 0 then M.attackMany(list) end
end

function M.setMobAuto(on)
    M._mobAuto = on and true or false
    if not M._core then return end
    if M._mobAuto then
        M._core.schedule("combat.mobAuto", effDelay, function()
            M.attackOnce(M.nearest(M.config.range))
        end)
    else
        M._core.cancelTask("combat.mobAuto")
    end
end

function M.setPlayerAuto(on)
    autoCancelTween()
    M._playerAuto = on and true or false
    if not M._core then return end
    if M._playerAuto then
        M._core.schedule("combat.playerAuto", effDelay, function()
            M.attackPlayersInRange(M.config.playerRange)
        end)
    else
        M._core.cancelTask("combat.playerAuto")
    end
end

function M.setAura(on)
    autoCancelTween()
    M._aura = on and true or false
    if not M._core then return end
    if M._aura then
        M._core.schedule("combat.aura", effDelay, function()
            local h = M.hrp()
            if h then
                local myPos = h.Position
                local list = {}
                local entries = M._core.getEnemies and M._core.getEnemies()
                if entries then
                    for i = 1, #entries do
                        local entry = entries[i]
                        local hum, part = M._core.enemyParts(entry)
                        if hum and hum.Health > 0 and part and (part.Position - myPos).Magnitude <= M.config.auraRange then
                            if not M.config.losCheck or losClear(myPos, part, entry.model) then list[#list + 1] = entry.model end
                        end
                    end
                else
                    local folder = workspace:FindFirstChild("Enemies")
                    if folder then
                        for _, e in ipairs(folder:GetChildren()) do
                            local hum = e:FindFirstChildOfClass("Humanoid")
                            local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
                            if hum and hum.Health > 0 and part and (part.Position - myPos).Magnitude <= M.config.auraRange then
                                if not M.config.losCheck or losClear(myPos, part, e) then list[#list + 1] = e end
                            end
                        end
                    end
                end
                M.attackMany(list)
            end
            if M.config.targetPlayers then M.attackPlayersInRange(M.config.auraRange) end
        end)
    else
        M._core.cancelTask("combat.aura")
    end
end

function M.pressKey(name)
    local kc = Enum.KeyCode[name]
    if not kc then return end
    pcall(function()
        VIM:SendKeyEvent(true, kc, false, game)
        task.wait(0.03)
        VIM:SendKeyEvent(false, kc, false, game)
    end)
end
function M.setAutoClick(on)
    M._autoClick = on and true or false
    if not M._core then return end
    if M._autoClick then
        M._core.schedule("combat.autoClick", function() return M.config.clickInterval end, function()
            for k, enabled in pairs(M.config.keys) do
                if not M._autoClick then break end
                if enabled then M.pressKey(k) end
            end
        end)
    else
        M._core.cancelTask("combat.autoClick")
    end
end

function M.setFollow(on)
    autoCancelTween()
    M._follow = on and true or false
    if not M._core then return end
    if M._follow then
        M._core.schedule("combat.follow", 0.3, function()
            local tp = M._core.modules.teleport
            local ch = M.nearestPlayer()
            local ph = ch and ch:FindFirstChild("HumanoidRootPart")
            if tp and ph then tp.go(ph.Position + ph.CFrame.LookVector * -M.config.followDist) end
            if M.config.attack1v1 and ch then M.attackOnce(ch) end
        end)
    else
        M._core.cancelTask("combat.follow")
    end
end

local function myHealthPct()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if hum and hum.MaxHealth > 0 then return hum.Health / hum.MaxHealth * 100 end
    return 100
end
local function holdingCup(ch)
    for _, t in ipairs(ch:GetChildren()) do if t:IsA("Tool") and t.Name == "Cup" then return true end end
    return false
end
local function bountyValid(p)
    if p == LP then return false end
    local ch = p.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local ph = ch and ch:FindFirstChild("HumanoidRootPart")
    if not (hum and ph and hum.Health > 0) then return false end
    if M.bounty.noFriends then
        M._friendCache = M._friendCache or {}
        local cached = M._friendCache[p.UserId]
        if cached == nil then
            local ok, f = pcall(function() return LP:IsFriendsWith(p.UserId) end)
            if ok then cached = f and true or false; M._friendCache[p.UserId] = cached end
        end
        if cached then return false end
    end
    if M.bounty.noCup and holdingCup(ch) then return false end
    if M.bounty.team ~= "Both" and p.Team and p.Team.Name:lower():find(M.bounty.team:lower()) == nil then return false end
    local sk = M._bountySkip[p.UserId]
    if sk and sk > os.clock() then return false end
    return true
end
local function pickBounty()
    local h = M.hrp(); if not h then return end
    local best, bestScore
    for _, p in ipairs(Players:GetPlayers()) do
        if bountyValid(p) then
            local ch = p.Character
            local ph, hum = ch:FindFirstChild("HumanoidRootPart"), ch:FindFirstChildOfClass("Humanoid")
            local score = (M.bounty.method == "Lowest HP") and hum.Health or (ph.Position - h.Position).Magnitude
            if not bestScore or score < bestScore then best, bestScore = p, score end
        end
    end
    return best
end
function M.chat(msg)
    pcall(function()
        _tcs = _tcs or game:GetService("TextChatService")
        if _tcs.ChatVersion == Enum.ChatVersion.TextChatService then
            _tcs.TextChannels.RBXGeneral:SendAsync(msg)
        else
            RS.DefaultChatSystemChatEvents.SayMessageRequest:FireServer(msg, "All")
        end
    end)
end
function M.setNoStun(on)
    M._noStunOn = on and true or false
    if not M._core then return end
    if M._noStunOn then
        M._core.schedule("combat.noStun", 0.1, function()
            local ch = LP.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if ch and hum then
                if hum.PlatformStand then hum.PlatformStand = false end
                for _, a in ipairs({ "Stun", "Stunned" }) do
                    if ch:GetAttribute(a) then ch:SetAttribute(a, false) end
                end
            end
        end)
    else
        M._core.cancelTask("combat.noStun")
    end
end
function M.setBounty(on)
    autoCancelTween()
    M._bountyOn = on and true or false
    M._bountyGen = (M._bountyGen or 0) + 1
    if M._ui and M._ui.setStatus then
        M._ui.setStatus(M._bountyOn and "BOUNTY HUNT" or "IDLE", M._bountyOn)
    end
    if not (M._bountyOn and M._core) then return end
    local gen = M._bountyGen
    M._core.spawn(function()
        local tp = M._core.modules.teleport
        while M._bountyOn and M._bountyGen == gen do
            if myHealthPct() < M.bounty.safePct then
                local h = M.hrp()
                if tp and h then tp.go(h.Position + Vector3.new(0, 220, 0)) end
                if M._ui then M._ui.notify("Safe zone: low HP, retreating") end
                task.wait(1.2)
            else
                local target = pickBounty()
                if not target then task.wait(0.5) else
                    local start = os.clock()
                    while M._bountyOn and M._bountyGen == gen and (os.clock() - start) < M.bounty.maxTime do
                        if myHealthPct() < M.bounty.safePct then break end
                        local ch = target.Character
                        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                        local ph = ch and ch:FindFirstChild("HumanoidRootPart")
                        if not (ch and hum and ph and hum.Health > 0) then
                            if M.bounty.chatKill then M.chat(M.bounty.chatMsg) end
                            break
                        end
                        local off = M.config.followDist
                        local dest = ph.Position + ph.CFrame.LookVector * -off + Vector3.new(0, M.bounty.invisKen and 4 or 0, 0)
                        if tp then tp.go(dest) end
                        M.attackOnce(ch)
                        task.wait(effDelay())
                    end
                    if os.clock() - start >= M.bounty.maxTime then M._bountySkip[target.UserId] = os.clock() + 8 end
                end
            end
        end
    end)
end

function M.nearestPlayerInFov(range, fovPx)
    local h, cam = M.hrp(), workspace.CurrentCamera
    if not (h and cam) then return M.nearestPlayer(range) end
    local center = cam.ViewportSize * 0.5
    local best, bestD
    for _, p in ipairs(Players:GetPlayers()) do
        local ch = p ~= LP and p.Character
        local ph = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if ph and hum and hum.Health > 0 then
            local wd = (ph.Position - h.Position).Magnitude
            if not range or wd <= range then
                local sp, onScreen = cam:WorldToViewportPoint(ph.Position)
                if onScreen then
                    local sd = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                    if sd <= fovPx and (not bestD or sd < bestD) then best, bestD = ch, sd end
                end
            end
        end
    end
    return best
end

function M.setComboCycle(on)
    M.config.comboCycle = on and true or false
    if not M._core then return end
    if not M.config.comboCycle then
        M._core.cancelTask("combat.combo")
        return
    end
    local order = { "Melee", "Sword", "Fruit" }
    local step = 1
    M._core.schedule("combat.combo", function() return math.max(M.config.comboDelay or 0.35, 0.15) end, function()
        local farm = M._core.modules.farm
        if farm and farm.equipWeapon then farm.equipWeapon(order[step]) end
        for _, k in ipairs({ "Z", "X", "C", "V", "F" }) do
            if not M.config.comboCycle then break end
            if M.config.keys[k] then M.pressKey(k) end
        end
        step = (step % #order) + 1
    end)
end

function M.stop()
    M._mobAuto, M._playerAuto, M._aura, M._autoClick, M._follow, M._capturing = false, false, false, false, false, false
    M._bountyOn, M._noStunOn, M.config.comboCycle, M.config.orbit = false, false, false, false
    M.config.aim, M.config.spectate = false, false
    if M._core then M._core.cancelTask("combat.combo") end
    if M._orbitConn then pcall(function() M._orbitConn:Disconnect() end); M._orbitConn = nil end
    if genv.__BF_CAPTURE_STATE and genv.__BF_CAPTURE_STATE.mod == M then
        genv.__BF_CAPTURE_STATE.active = false
    end
    if M._camConn then pcall(function() M._camConn:Disconnect() end); M._camConn = nil end
    local cam = workspace.CurrentCamera
    local myHum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
    if cam and myHum then cam.CameraSubject = myHum end
    M._wasSpectate = false
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI
    M.installCapture()

    local function syncCamConn()
        if not (M.config.aim or M.config.spectate) then
            if M._camConn then pcall(function() M._camConn:Disconnect() end); M._camConn = nil end
            if M._wasSpectate then
                local cam = workspace.CurrentCamera
                local myHum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
                if cam and myHum then cam.CameraSubject = myHum end
                M._wasSpectate = false
            end
            return
        end
        if M._camConn then return end
        M._camConn = RunService.RenderStepped:Connect(function()
            local cam = workspace.CurrentCamera
            if not cam then return end
            if M.config.aim then
                local ch = M.nearestPlayerInFov(400, M.config.aimFov or 180)
                local ph = ch and ch:FindFirstChild("HumanoidRootPart")
                if ph then
                    local aimPos = ph.Position
                    if M.config.aimPredict then
                        aimPos = aimPos + ph.AssemblyLinearVelocity * (M.config.aimPredictScale or 0.14)
                    end
                    cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, aimPos), M.config.aimSmooth)
                end
            end
            if M.config.spectate then
                local ch = M.nearestPlayer()
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                if hum then cam.CameraSubject = hum; M._wasSpectate = true end
            elseif M._wasSpectate then
                local myHum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
                if myHum then cam.CameraSubject = myHum end
                M._wasSpectate = false
            end
        end)
    end
    M._syncCamConn = syncCamConn
    local orbitAngle = 0
    local function syncOrbitConn()
        if not M.config.orbit then
            if M._orbitConn then pcall(function() M._orbitConn:Disconnect() end); M._orbitConn = nil end
            return
        end
        if M._orbitConn then return end
        M._orbitConn = RunService.Heartbeat:Connect(function(dt)
            if not M.config.orbit then
                if M._orbitConn then pcall(function() M._orbitConn:Disconnect() end); M._orbitConn = nil end
                return
            end
            local h = M.hrp()
            local ch = M.nearestPlayer(120)
            local ph = ch and ch:FindFirstChild("HumanoidRootPart")
            if h and ph then
                orbitAngle = orbitAngle + dt * (M.config.orbitSpeed or 4)
                local r = M.config.orbitRadius or 10
                local p = ph.Position + Vector3.new(math.cos(orbitAngle) * r, 3, math.sin(orbitAngle) * r)
                h.CFrame = CFrame.lookAt(p, ph.Position)
            end
        end)
    end
    M._syncOrbitConn = syncOrbitConn
    Core.onCleanup(function()
        if M._camConn then pcall(function() M._camConn:Disconnect() end); M._camConn = nil end
        if M._orbitConn then pcall(function() M._orbitConn:Disconnect() end); M._orbitConn = nil end
    end)
    syncCamConn()
    syncOrbitConn()

    local page = UI.page("Combat")
    UI.section(page, "ATTACK & SPEED")
    UI.segmented(page, "Fast Attack", { "Low", "Medium", "Fast", "Super Fast" }, M.config.fastMode, function(mode)
        M.config.fastMode = mode
        M.config.fast = (mode == "Fast" or mode == "Super Fast")
    end)
    UI.toggle(page, "Auto attack (mobs)", "Attack the nearest mob (supports Fruit M1)", true, function(s) M.setMobAuto(s) end)
    UI.slider(page, "Attack range", "Mob detection radius", 1, 300, M.config.range, function(v) M.config.range = v end)

    UI.section(page, "KILL AURA")
    UI.toggle(page, "Kill aura", "Hit everything in range (mobs + players)", false, function(s) M.setAura(s) end)
    UI.slider(page, "Aura range", "Radius", 10, 200, M.config.auraRange, function(v) M.config.auraRange = v end)
    UI.toggle(page, "Line of sight", "Only hit visible targets", M.config.losCheck, function(s) M.config.losCheck = s end)

    UI.section(page, "AUTO SKILLS")
    UI.toggle(page, "Auto skills", "Auto-press the skill keys", false, function(s) M.setAutoClick(s) end)
    local keyItems = {}
    for _, k in ipairs({ "Z", "X", "C", "V", "F" }) do
        keyItems[#keyItems + 1] = {
            label = k,
            key = "Key " .. k,
            default = M.config.keys[k],
            cb = function(s) M.config.keys[k] = s end,
        }
    end
    UI.chipRow(page, "Skill keys", "Toggle keys in rotation", keyItems)
    UI.slider(page, "Skill interval (ms)", "Delay between key series", 100, 1000, math.floor(M.config.clickInterval * 1000), function(v) M.config.clickInterval = v / 1000 end)

    local pvp = UI.page("PvP")
    UI.section(pvp, "PLAYER COMBAT")
    UI.toggle(pvp, "Auto attack players", "Attack nearby players", false, function(s) M.setPlayerAuto(s) end)
    UI.slider(pvp, "Player range", "Player detection radius", 10, 200, M.config.playerRange, function(v) M.config.playerRange = v end)
    UI.toggle(pvp, "Attack players while farming", "Hit nearby players during auto-farm too", M.config.targetPlayers, function(s) M.config.targetPlayers = s end)
    UI.toggle(pvp, "Aimbot", "Lock camera on the nearest player in FOV", false, function(s) M.config.aim = s; if M._syncCamConn then M._syncCamConn() end end)
    UI.toggle(pvp, "Aimbot prediction", "Lead moving targets by velocity", M.config.aimPredict, function(s) M.config.aimPredict = s end)
    UI.slider(pvp, "Aim FOV", "Screen-space lock radius (px)", 40, 500, M.config.aimFov, function(v) M.config.aimFov = v end)
    UI.slider(pvp, "Prediction x100", "Velocity lead factor (0.00 - 0.40)", 0, 40, math.floor(M.config.aimPredictScale * 100), function(v) M.config.aimPredictScale = v / 100 end)
    UI.slider(pvp, "Smoothness", "Lower = smoother", 3, 100, math.floor(M.config.aimSmooth * 100), function(v) M.config.aimSmooth = v / 100 end)
    UI.toggle(pvp, "Pro Combo Cycle", "Rotate Melee -> Sword -> Fruit with enabled skill keys", false, function(s) M.setComboCycle(s) end)
    UI.slider(pvp, "Combo delay (ms)", "Delay between weapon switches", 150, 1200, math.floor(M.config.comboDelay * 1000), function(v) M.config.comboDelay = v / 1000 end)
    UI.toggle(pvp, "Orbit target", "Strafe in a circle around nearest player", false, function(s) M.config.orbit = s; if M._syncOrbitConn then M._syncOrbitConn() end end)
    UI.slider(pvp, "Orbit radius", "Distance around target", 5, 30, M.config.orbitRadius, function(v) M.config.orbitRadius = v end)
    UI.slider(pvp, "Orbit speed", "Angular speed", 1, 12, M.config.orbitSpeed, function(v) M.config.orbitSpeed = v end)
    UI.toggle(pvp, "Follow nearest", "Teleport onto the nearest player", false, function(s) M.setFollow(s) end)
    UI.toggle(pvp, "1v1 (attack target)", "Attack the followed player", false, function(s) M.config.attack1v1 = s end)
    UI.toggle(pvp, "Spectate nearest", "Camera on the nearest player", false, function(s) M.config.spectate = s; if M._syncCamConn then M._syncCamConn() end end)
    UI.button(pvp, "Show captured hit id", "hitId from your last real M1", function()
        UI.notify(M.lastHitId and ("hitId: " .. tostring(M.lastHitId)) or "No hitId yet — do one real M1")
    end)

    UI.section(pvp, "AUTO BOUNTY V4")
    UI.toggle(pvp, "Auto Bounty", "Hunt players (fly to target, attack, guards)", false, function(s) M.setBounty(s) end)
    UI.dropdown(pvp, "Target team", "Which team to hunt", { "Both", "Pirates", "Marines" }, function(s) M.bounty.team = s end)
    UI.dropdown(pvp, "Farm method", "How to pick the target", { "Nearest", "Lowest HP" }, function(s) M.bounty.method = s end)
    UI.toggle(pvp, "Don't attack friends", "Skip your Roblox friends", M.bounty.noFriends, function(s) M.bounty.noFriends = s end)
    UI.toggle(pvp, "Don't attack Cup holders", "Skip players holding a Cup (truce)", M.bounty.noCup, function(s) M.bounty.noCup = s end)
    UI.toggle(pvp, "No stun", "Counter stun (PlatformStand / stun attributes)", false, function(s) M.setNoStun(s) end)
    UI.toggle(pvp, "Invisible from Ken", "Best-effort: strike from behind/above", M.bounty.invisKen, function(s) M.bounty.invisKen = s end)
    UI.toggle(pvp, "Chat after kill", "Send a message when a target dies", M.bounty.chatKill, function(s) M.bounty.chatKill = s end)
    UI.textbox(pvp, "Kill message (default: gg)", function(t) M.bounty.chatMsg = (t ~= "" and t) or "gg" end)
    UI.slider(pvp, "Safe zone HP %", "Retreat below this health", 0, 100, M.bounty.safePct, function(v) M.bounty.safePct = v end)
    UI.slider(pvp, "Max time on target (s)", "Switch after this many seconds", 5, 60, M.bounty.maxTime, function(v) M.bounty.maxTime = v end)

    Core.register("combat", M)
    return M
end

return M
end)()

genv.__BF_FARM = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local M = {}
M.config = {
    questInterval = 5, attackInterval = 0.2, heightOffset = 12,
    hoverRange = 28,
    attackRange = 65,
    bring = false,
    equip = true, equipType = "Melee",
    stat = "Melee", statAmount = 1,
}
M.modes = { "Level", "Nearest", "Boss", "Material", "Bones", "Chest" }
M.farmMode = "Level"
M._boneOn = false
M.boneSpawn = Vector3.new(-9508.5, 141.2, 6086.1)
M.boneMobs = { ["reborn skeleton"] = true, ["living zombie"] = true, ["demonic soul"] = true, ["posessed mummy"] = true }
M._mobName = nil
M._anchor, M._collecting = nil, false
M._fruitSkip = setmetatable({}, { __mode = "k" })
M._fruitTries = setmetatable({}, { __mode = "k" })
M._decollided = setmetatable({}, { __mode = "k" })
M.stats = { "Melee", "Defense", "Sword", "Gun", "Blox Fruit" }

M.sea1 = {
    { id = "BanditQuest1",  tier = 1, level = 1,   mob = "Bandit",              label = "Bandit (Lv 1)" },
    { id = "JungleQuest",   tier = 1, level = 10,  mob = "Monkey",              label = "Monkey (Lv 10)" },
    { id = "JungleQuest",   tier = 2, level = 15,  mob = "Gorilla",             label = "Gorilla (Lv 15)" },
    { id = "BuggyQuest1",   tier = 1, level = 30,  mob = "Pirate",              label = "Pirate (Lv 30)" },
    { id = "BuggyQuest1",   tier = 2, level = 40,  mob = "Brute",               label = "Brute (Lv 40)" },
    { id = "DesertQuest",   tier = 1, level = 60,  mob = "Desert Bandit",       label = "Desert Bandit (Lv 60)" },
    { id = "DesertQuest",   tier = 2, level = 75,  mob = "Desert Officer",      label = "Desert Officer (Lv 75)" },
    { id = "SnowQuest",     tier = 1, level = 90,  mob = "Snow Bandit",         label = "Snow Bandit (Lv 90)" },
    { id = "SnowQuest",     tier = 2, level = 100, mob = "Snowman",             label = "Snowman (Lv 100)" },
    { id = "MarineQuest2",  tier = 1, level = 120, mob = "Chief Petty Officer", label = "Chief Petty Officer (Lv 120)" },
    { id = "MarineQuest2",  tier = 2, level = 130, mob = "Vice Admiral",        label = "Vice Admiral (Lv 130)" },
    { id = "SkyQuest",      tier = 1, level = 150, mob = "Sky Bandit",          label = "Sky Bandit (Lv 150)" },
    { id = "SkyQuest",      tier = 2, level = 175, mob = "Dark Master",         label = "Dark Master (Lv 175)" },
    { id = "PrisonerQuest", tier = 1, level = 190, mob = "Prisoner",            label = "Prisoner (Lv 190)" },
    { id = "PrisonerQuest", tier = 2, level = 210, mob = "Dangerous Prisoner",  label = "Dangerous Prisoner (Lv 210)" },
    { id = "ColosseumQuest",tier = 1, level = 250, mob = "Toga Warrior",        label = "Toga Warrior (Lv 250)" },
    { id = "ColosseumQuest",tier = 2, level = 275, mob = "Gladiator",           label = "Gladiator (Lv 275)" },
    { id = "MagmaQuest",    tier = 1, level = 300, mob = "Military Soldier",    label = "Military Soldier (Lv 300)" },
    { id = "MagmaQuest",    tier = 2, level = 325, mob = "Military Spy",        label = "Military Spy (Lv 325)" },
    { id = "FishmanQuest",  tier = 1, level = 375, mob = "Fishman Warrior",     label = "Fishman Warrior (Lv 375)" },
    { id = "FishmanQuest",  tier = 2, level = 400, mob = "Fishman Commando",    label = "Fishman Commando (Lv 400)" },
    { id = "SkyExp1Quest",  tier = 1, level = 450, mob = "God's Guard",         label = "God's Guard (Lv 450)" },
    { id = "SkyExp1Quest",  tier = 2, level = 475, mob = "Shanda",             label = "Shanda (Lv 475)" },
    { id = "SkyExp2Quest",  tier = 1, level = 525, mob = "Royal Squad",        label = "Royal Squad (Lv 525)" },
    { id = "SkyExp2Quest",  tier = 2, level = 550, mob = "Royal Soldier",      label = "Royal Soldier (Lv 550)" },
    { id = "FountainQuest", tier = 1, level = 625, mob = "Galley Pirate",      label = "Galley Pirate (Lv 625)" },
    { id = "FountainQuest", tier = 2, level = 650, mob = "Galley Captain",     label = "Galley Captain (Lv 650)" },
}
M.sea2 = {
    { id = "Area1Quest",       tier = 1, level = 700,  mob = "Raider",             label = "Raider (Lv 700)" },
    { id = "Area1Quest",       tier = 2, level = 725,  mob = "Mercenary",          label = "Mercenary (Lv 725)" },
    { id = "Area2Quest",       tier = 1, level = 775,  mob = "Swan Pirate",        label = "Swan Pirate (Lv 775)" },
    { id = "Area2Quest",       tier = 2, level = 800,  mob = "Factory Staff",      label = "Factory Staff (Lv 800)" },
    { id = "MarineQuest3",     tier = 1, level = 875,  mob = "Marine Lieutenant",  label = "Marine Lieutenant (Lv 875)" },
    { id = "MarineQuest3",     tier = 2, level = 900,  mob = "Marine Captain",     label = "Marine Captain (Lv 900)" },
    { id = "ZombieQuest",      tier = 1, level = 950,  mob = "Zombie",             label = "Zombie (Lv 950)" },
    { id = "ZombieQuest",      tier = 2, level = 975,  mob = "Vampire",            label = "Vampire (Lv 975)" },
    { id = "SnowMountainQuest",tier = 1, level = 1000, mob = "Snow Trooper",       label = "Snow Trooper (Lv 1000)" },
    { id = "SnowMountainQuest",tier = 2, level = 1050, mob = "Winter Warrior",     label = "Winter Warrior (Lv 1050)" },
    { id = "IceSideQuest",     tier = 1, level = 1100, mob = "Lab Subordinate",    label = "Lab Subordinate (Lv 1100)" },
    { id = "IceSideQuest",     tier = 2, level = 1125, mob = "Horned Warrior",     label = "Horned Warrior (Lv 1125)" },
    { id = "FireSideQuest",    tier = 1, level = 1175, mob = "Magma Ninja",        label = "Magma Ninja (Lv 1175)" },
    { id = "FireSideQuest",    tier = 2, level = 1200, mob = "Lava Pirate",        label = "Lava Pirate (Lv 1200)" },
    { id = "ShipQuest1",       tier = 1, level = 1250, mob = "Ship Deckhand",      label = "Ship Deckhand (Lv 1250)" },
    { id = "ShipQuest1",       tier = 2, level = 1275, mob = "Ship Engineer",      label = "Ship Engineer (Lv 1275)" },
    { id = "ShipQuest2",       tier = 1, level = 1300, mob = "Ship Steward",       label = "Ship Steward (Lv 1300)" },
    { id = "ShipQuest2",       tier = 2, level = 1325, mob = "Ship Officer",       label = "Ship Officer (Lv 1325)" },
    { id = "FrostQuest",       tier = 1, level = 1350, mob = "Arctic Warrior",     label = "Arctic Warrior (Lv 1350)" },
    { id = "FrostQuest",       tier = 2, level = 1375, mob = "Snow Lurker",        label = "Snow Lurker (Lv 1375)" },
    { id = "ForgottenQuest",   tier = 1, level = 1425, mob = "Sea Soldier",        label = "Sea Soldier (Lv 1425)" },
    { id = "ForgottenQuest",   tier = 2, level = 1450, mob = "Water Fighter",      label = "Water Fighter (Lv 1450)" },
    { id = "BartiloQuest",     tier = 1, level = 775,  mob = "Swan Pirate",        kills = 50, label = "Bartilo Quest (50 Swan Pirates)" },
}
M.sea3 = {
    { id = "PiratePortQuest",    tier = 1, level = 1500, mob = "Pirate Millionaire",    label = "Pirate Millionaire (Lv 1500)" },
    { id = "PiratePortQuest",    tier = 2, level = 1525, mob = "Pistol Billionaire",    label = "Pistol Billionaire (Lv 1525)" },
    { id = "DragonCrewQuest",    tier = 1, level = 1575, mob = "Dragon Crew Warrior",   label = "Dragon Crew Warrior (Lv 1575)" },
    { id = "VenomCrewQuest",     tier = 4, level = 1700, mob = "Marine Commodore",      label = "Marine Commodore (Lv 1700)" },
    { id = "VenomCrewQuest",     tier = 5, level = 1725, mob = "Marine Rear Admiral",   label = "Marine Rear Admiral (Lv 1725)" },
    { id = "VenomCrewQuest",     tier = 7, level = 1775, mob = "Fishman Raider",        label = "Fishman Raider (Lv 1775)" },
    { id = "VenomCrewQuest",     tier = 8, level = 1800, mob = "Fishman Captain",       label = "Fishman Captain (Lv 1800)" },
    { id = "VenomCrewQuest",     tier = 9, level = 1825, mob = "Forest Pirate",         label = "Forest Pirate (Lv 1825)" },
    { id = "VenomCrewQuest",     tier = 10, level = 1850, mob = "Mythological Pirate",  label = "Mythological Pirate (Lv 1850)" },
    { id = "VenomCrewQuest",     tier = 12, level = 1900, mob = "Jungle Pirate",        label = "Jungle Pirate (Lv 1900)" },
    { id = "VenomCrewQuest",     tier = 13, level = 1925, mob = "Musketeer Pirate",     label = "Musketeer Pirate (Lv 1925)" },
    { id = "HauntedQuest1",      tier = 1, level = 1975, mob = "Reborn Skeleton",       label = "Reborn Skeleton (Lv 1975)" },
    { id = "HauntedQuest1",      tier = 2, level = 2000, mob = "Living Zombie",         label = "Living Zombie (Lv 2000)" },
    { id = "HauntedQuest2",      tier = 2, level = 2050, mob = "Posessed Mummy",        label = "Posessed Mummy (Lv 2050)" },
    { id = "NutsIslandQuest",    tier = 1, level = 2075, mob = "Peanut Scout",          label = "Peanut Scout (Lv 2075)" },
    { id = "NutsIslandQuest",    tier = 2, level = 2100, mob = "Peanut President",      label = "Peanut President (Lv 2100)" },
    { id = "IceCreamIslandQuest",tier = 1, level = 2125, mob = "Ice Cream Chef",        label = "Ice Cream Chef (Lv 2125)" },
    { id = "IceCreamIslandQuest",tier = 2, level = 2150, mob = "Ice Cream Commander",   label = "Ice Cream Commander (Lv 2150)" },
    { id = "CakeQuest2",         tier = 1, level = 2250, mob = "Baking Staff",          label = "Baking Staff (Lv 2250)" },
    { id = "CakeQuest2",         tier = 2, level = 2275, mob = "Head Baker",            label = "Head Baker (Lv 2275)" },
    { id = "ChocQuest1",         tier = 1, level = 2300, mob = "Cocoa Warrior",         label = "Cocoa Warrior (Lv 2300)" },
    { id = "ChocQuest1",         tier = 2, level = 2325, mob = "Chocolate Bar Battler", label = "Chocolate Bar Battler (Lv 2325)" },
    { id = "ChocQuest2",         tier = 1, level = 2350, mob = "Sweet Thief",           label = "Sweet Thief (Lv 2350)" },
    { id = "ChocQuest2",         tier = 2, level = 2375, mob = "Candy Rebel",           label = "Candy Rebel (Lv 2375)" },
    { id = "CandyQuest1",        tier = 1, level = 2400, mob = "Candy Pirate",          label = "Candy Pirate (Lv 2400)" },
    { id = "CandyQuest1",        tier = 2, level = 2425, mob = "Snow Demon",            label = "Snow Demon (Lv 2425)" },
    { id = "TikiQuest1",         tier = 1, level = 2450, mob = "Isle Outlaw",           label = "Isle Outlaw (Lv 2450)" },
    { id = "TikiQuest1",         tier = 2, level = 2475, mob = "Island Boy",            label = "Island Boy (Lv 2475)" },
    { id = "TikiQuest2",         tier = 1, level = 2500, mob = "Sun-kissed Warrior",    label = "Sun-kissed Warrior (Lv 2500)" },
    { id = "TikiQuest2",         tier = 2, level = 2525, mob = "Isle Champion",         label = "Isle Champion (Lv 2525)" },
    { id = "TikiQuest3",         tier = 1, level = 2550, mob = "Serpent Hunter",        label = "Serpent Hunter (Lv 2550)" },
    { id = "TikiQuest3",         tier = 2, level = 2575, mob = "Skull Slayer",          label = "Skull Slayer (Lv 2575)" },
    { id = "SubmergedQuest1",    tier = 1, level = 2600, mob = "Reef Bandit",           label = "Reef Bandit (Lv 2600)" },
    { id = "SubmergedQuest1",    tier = 2, level = 2625, mob = "Coral Pirate",          label = "Coral Pirate (Lv 2625)" },
    { id = "SubmergedQuest2",    tier = 1, level = 2650, mob = "Sea Chanter",           label = "Sea Chanter (Lv 2650)" },
    { id = "SubmergedQuest2",    tier = 2, level = 2675, mob = "Ocean Prophet",         label = "Ocean Prophet (Lv 2675)" },
    { id = "SubmergedQuest3",    tier = 2, level = 2700, mob = "Grand Devotee",         label = "Grand Devotee (Lv 2700)" },
}
M.spawns = {
    ["Monkey"] = Vector3.new(-1866.3, 29.9, 21.6),
    ["Gorilla"] = Vector3.new(-1266.6, 14.5, -462.0),
    ["Pirate"] = Vector3.new(-981.0, 30.4, 3966.8),
    ["Brute"] = Vector3.new(-1085.9, 28.1, 4342.7),
    ["Desert Bandit"] = Vector3.new(999.9, 7.6, 4490.3),
    ["Desert Officer"] = Vector3.new(1523.8, 15.3, 4095.4),
    ["Snow Bandit"] = Vector3.new(1519.5, 78.0, -1510.9),
    ["Snowman"] = Vector3.new(1121.5, 98.2, -1669.0),
    ["Chief Petty Officer"] = Vector3.new(-4763.7, 13.4, 4288.8),
    ["Sky Bandit"] = Vector3.new(-4973.7, 280.7, -1119.4),
    ["Dark Master"] = Vector3.new(-5283.2, 505.1, -221.0),
    ["Prisoner"] = Vector3.new(5278.6, 7.1, 391.6),
    ["Dangerous Prisoner"] = Vector3.new(5058.3, 9.1, 900.9),
    ["Toga Warrior"] = Vector3.new(-1973.1, 9.0, -2744.9),
    ["Gladiator"] = Vector3.new(-1161.9, 11.6, -3097.2),
    ["Military Soldier"] = Vector3.new(-5623.8, 17.0, 8314.1),
    ["Military Spy"] = Vector3.new(-5952.5, 76.9, 8742.4),
    ["Fishman Warrior"] = Vector3.new(60736.8, 23.8, 1396.3),
    ["Fishman Commando"] = Vector3.new(61808.1, 24.6, 1328.6),
    ["God's Guard"] = Vector3.new(-4082.9, 1087.3, -414.1),
    ["Shanda"] = Vector3.new(-6040.2, 5468.0, 1734.2),
    ["Royal Squad"] = Vector3.new(-6706.9, 5551.4, 1155.4),
    ["Royal Soldier"] = Vector3.new(-7138.5, 5541.1, 1050.8),
    ["Galley Pirate"] = Vector3.new(5430.4, 78.0, 3953.6),
    ["Galley Captain"] = Vector3.new(5409.5, 77.7, 4687.0),
    ["Raider"] = Vector3.new(-612.4, 40.0, 2557.4),
    ["Mercenary"] = Vector3.new(-1135.9, 72.9, 1248.3),
    ["Swan Pirate"] = Vector3.new(1067.0, 72.8, 1080.9),
    ["Factory Staff"] = Vector3.new(386.1, 72.8, 91.8),
    ["Marine Lieutenant"] = Vector3.new(-2583.9, 71.0, -3039.6),
    ["Marine Captain"] = Vector3.new(-2103.9, 73.0, -3259.3),
    ["Zombie"] = Vector3.new(-5615.0, 49.3, -938.5),
    ["Vampire"] = Vector3.new(-6132.4, 9.0, -1466.2),
    ["Snow Trooper"] = Vector3.new(484.3, 400.8, -5472.4),
    ["Winter Warrior"] = Vector3.new(1226.3, 428.8, -5216.0),
    ["Lab Subordinate"] = Vector3.new(-5998.3, 90.0, -4386.5),
    ["Horned Warrior"] = Vector3.new(-6540.0, 29.2, -5718.0),
    ["Magma Ninja"] = Vector3.new(-5711.4, 47.4, -5658.5),
    ["Lava Pirate"] = Vector3.new(-5111.3, 32.2, -5115.9),
    ["Ship Deckhand"] = Vector3.new(1157.3, 125.6, 32930.1),
    ["Ship Engineer"] = Vector3.new(834.8, 43.7, 32720.9),
    ["Ship Steward"] = Vector3.new(801.4, 125.8, 33505.2),
    ["Ship Officer"] = Vector3.new(694.5, 179.9, 33112.6),
    ["Arctic Warrior"] = Vector3.new(6271.3, 27.6, -6151.5),
    ["Snow Lurker"] = Vector3.new(5524.2, 27.6, -6583.8),
    ["Sea Soldier"] = Vector3.new(-2550.9, 28.5, -9840.0),
    ["Water Fighter"] = Vector3.new(-3331.7, 239.1, -10553.4),
    ["Pirate Millionaire"] = Vector3.new(-232.9, 57.0, 5757.8),
    ["Pistol Billionaire"] = Vector3.new(-54.8, 83.8, 5947.8),
    ["Dragon Crew Warrior"] = Vector3.new(7217.8, 56.6, -680.8),
    ["Marine Commodore"] = Vector3.new(2577.3, 75.6, -7739.9),
    ["Marine Rear Admiral"] = Vector3.new(3920.1, 146.2, -7175.2),
    ["Fishman Raider"] = Vector3.new(-10223.1, 332.6, -8482.5),
    ["Fishman Captain"] = Vector3.new(-10736.7, 331.8, -8807.6),
    ["Forest Pirate"] = Vector3.new(-13105.5, 332.2, -7705.8),
    ["Mythological Pirate"] = Vector3.new(-13221.0, 519.1, -6689.0),
    ["Jungle Pirate"] = Vector3.new(-12321.3, 331.4, -10669.3),
    ["Musketeer Pirate"] = Vector3.new(-13556.1, 391.4, -9735.9),
    ["Reborn Skeleton"] = Vector3.new(-8710.1, 141.0, 6112.9),
    ["Living Zombie"] = Vector3.new(-10170.9, 141.2, 6159.6),
    ["Posessed Mummy"] = Vector3.new(-9399.6, 12.2, 6118.8),
    ["Peanut Scout"] = Vector3.new(-1924.0, 37.3, -10199.7),
    ["Peanut President"] = Vector3.new(-1993.4, 37.2, -10682.9),
    ["Ice Cream Chef"] = Vector3.new(-502.4, 64.6, -10873.8),
    ["Ice Cream Commander"] = Vector3.new(-366.8, 64.7, -11094.4),
    ["Baking Staff"] = Vector3.new(-1774.1, 34.7, -12850.5),
    ["Head Baker"] = Vector3.new(-2389.2, 51.0, -13018.3),
    ["Cocoa Warrior"] = Vector3.new(-128.7, 26.2, -12249.8),
    ["Chocolate Bar Battler"] = Vector3.new(598.8, 25.6, -12395.1),
    ["Sweet Thief"] = Vector3.new(-77.6, 25.6, -12765.6),
    ["Candy Rebel"] = Vector3.new(166.8, 25.6, -13035.3),
    ["Candy Pirate"] = Vector3.new(-1226.8, 36.3, -14777.6),
    ["Snow Demon"] = Vector3.new(-936.2, 14.0, -14552.5),
    ["Isle Outlaw"] = Vector3.new(-16351.8, 23.5, -282.5),
    ["Island Boy"] = Vector3.new(-16736.2, 22.2, -131.7),
    ["Sun-kissed Warrior"] = Vector3.new(-16413.5, 56.7, 1054.4),
    ["Isle Champion"] = Vector3.new(-16735.7, 23.3, 1110.6),
    ["Serpent Hunter"] = Vector3.new(-16536.0, 106.9, 1347.1),
    ["Skull Slayer"] = Vector3.new(-16829.4, 193.2, 1753.4),
    ["Reef Bandit"] = Vector3.new(10899.9, -2145.2, 9279.3),
    ["Coral Pirate"] = Vector3.new(10703.7, -2087.3, 9255.4),
    ["Sea Chanter"] = Vector3.new(10680.1, -2056.7, 9933.9),
    ["Ocean Prophet"] = Vector3.new(11129.8, -2007.8, 10051.5),
    ["Grand Devotee"] = Vector3.new(9559.2, -1994.4, 9798.7),
}
M.kills = {
    Bandit = 5, Monkey = 6, Gorilla = 8, Pirate = 8, Brute = 8,
    ["Desert Bandit"] = 8, ["Desert Officer"] = 6, ["Snow Bandit"] = 7, Snowman = 8,
    ["Chief Petty Officer"] = 8, ["Vice Admiral"] = 1, ["Sky Bandit"] = 7, ["Dark Master"] = 8,
    Prisoner = 8, ["Dangerous Prisoner"] = 8, ["Toga Warrior"] = 7, Gladiator = 8,
    ["Military Soldier"] = 7, ["Military Spy"] = 8, ["Fishman Warrior"] = 8, ["Fishman Commando"] = 7,
    Shanda = 9, ["Royal Squad"] = 8, ["Royal Soldier"] = 8, ["Galley Pirate"] = 8, ["Galley Captain"] = 9,
    Raider = 8, Mercenary = 8, ["Swan Pirate"] = 8, ["Factory Staff"] = 8,
    ["Marine Lieutenant"] = 8, ["Marine Captain"] = 9, Zombie = 8, Vampire = 8,
    ["Snow Trooper"] = 8, ["Winter Warrior"] = 9, ["Lab Subordinate"] = 8, ["Horned Warrior"] = 9,
    ["Magma Ninja"] = 8, ["Lava Pirate"] = 8, ["Ship Deckhand"] = 8, ["Ship Engineer"] = 8,
    ["Ship Steward"] = 8, ["Ship Officer"] = 8, ["Arctic Warrior"] = 8, ["Snow Lurker"] = 8,
    ["Sea Soldier"] = 8, ["Water Fighter"] = 8,
    ["Pirate Millionaire"] = 8, ["Pistol Billionaire"] = 8, ["Dragon Crew Warrior"] = 8,
    ["Marine Commodore"] = 8, ["Marine Rear Admiral"] = 8, ["Fishman Raider"] = 8, ["Fishman Captain"] = 8,
    ["Forest Pirate"] = 8, ["Mythological Pirate"] = 8, ["Jungle Pirate"] = 8, ["Musketeer Pirate"] = 8,
    ["Reborn Skeleton"] = 8, ["Living Zombie"] = 8, ["Posessed Mummy"] = 8, ["Peanut Scout"] = 8,
    ["Peanut President"] = 8, ["Ice Cream Chef"] = 8, ["Ice Cream Commander"] = 8, ["Baking Staff"] = 8,
    ["Head Baker"] = 8, ["Cocoa Warrior"] = 8, ["Chocolate Bar Battler"] = 8, ["Sweet Thief"] = 8,
    ["Candy Rebel"] = 8, ["Candy Pirate"] = 8, ["Snow Demon"] = 8, ["Isle Outlaw"] = 8, ["Island Boy"] = 8,
    ["Sun-kissed Warrior"] = 8, ["Isle Champion"] = 8, ["Serpent Hunter"] = 8, ["Skull Slayer"] = 8,
    ["Reef Bandit"] = 8, ["Coral Pirate"] = 8, ["Sea Chanter"] = 8, ["Ocean Prophet"] = 8, ["Grand Devotee"] = 8,
}

M.bosses = {
    { name = "Chef", level = 55, pos = Vector3.new(-1120.5, 54.7, 4121.2) },
    { name = "Yeti", level = 110, pos = Vector3.new(1181.7, 104.0, -1616.9) },
    { name = "Mob Boss", level = 120, pos = Vector3.new(-2880.7, 6.7, 5430.9) },
    { name = "Saber Expert", level = 200, pos = Vector3.new(-1527.2, 34.1, -33.2) },
    { name = "Warden", level = 230, pos = Vector3.new(5623.2, 1.4, 733.8) },
    { name = "Magma General", level = 350, pos = Vector3.new(-5625.7, 55.4, 8623.0) },
    { name = "Fishman Lord", level = 425, pos = Vector3.new(61352.9, 67.2, 1029.1) },
    { name = "Sky Warlord", level = 500, pos = Vector3.new(-6271.6, 5472.8, 1887.8) },
    { name = "Cyborg", level = 675, pos = Vector3.new(6252.4, 9.3, 4941.4) },
    { name = "Ice Admiral", level = 700, pos = Vector3.new(1212.4, 20.4, -1429.6) },
}
M.bosses2 = {
    { name = "Diamond", level = 750, pos = Vector3.new(-1711.4, 206.0, -97.1) },
    { name = "Jeremy", level = 850, pos = Vector3.new(2338.0, 451.4, 700.1) },
    { name = "Smoke Admiral", level = 1150, pos = Vector3.new(-4857.4, 233.7, -5583.2) },
    { name = "Awakened Ice Admiral", level = 1400, pos = Vector3.new(6551.8, 325.3, -6989.9) },
    { name = "rip_indra", level = 1500, pos = Vector3.new(-26952.3, 21.5, 329.4) },
}
M.bosses3 = {
    { name = "Kilo Admiral", level = 1750, pos = Vector3.new(2998.3, 508.8, -7344.3) },
    { name = "Captain Elephant", level = 1875, pos = Vector3.new(-13365.5, 321.2, -8485.0) },
    { name = "Longma", level = 2000, pos = Vector3.new(-10156.2, 337.8, -9445.9) },
    { name = "Cake Queen", level = 2175, pos = Vector3.new(-678.5, 381.9, -11114.3) },
    { name = "Cake Prince", level = 2200, pos = Vector3.new(-2089.9, 4536.9, -14800.0) },
}
M.sea3materials = {
    { mat = "Fish Tail",       mob = "Fishman Raider" },
    { mat = "Mystic Droplet",  mob = "Ocean Prophet" },
    { mat = "Ectoplasm",       mob = "Reborn Skeleton" },
    { mat = "Dragon Scale",    mob = "Dragon Crew Warrior" },
    { mat = "Gunpowder",       mob = "Pirate Millionaire" },
}
M.sea2materials = {
    { mat = "Scrap Metal",    mob = "Factory Staff" },
    { mat = "Vampire Fang",   mob = "Vampire" },
    { mat = "Magma Ore",      mob = "Magma Ninja" },
    { mat = "Conjured Cocoa", mob = "Ship Deckhand" },
    { mat = "Mystic Droplet", mob = "Water Fighter" },
}
M.selectedBoss = nil
M.selected = nil
M._statAuto, M._farmOn, M._bossOn, M._nearestOn, M._warn = false, false, false, false, 0
M._curKey, M._target = nil, nil
M._killCount, M._killReq, M._prevAlive = 0, 8, nil

local _commF
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = RS:FindFirstChild("Remotes")
    _commF = r and r:FindFirstChild("CommF_")
    return _commF
end
local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

function M.playerLevel()
    local ok, lv = pcall(function() return LP.Data.Level.Value end)
    return (ok and lv) or 1
end

function M.currentList()
    local info = M._core and M._core.modules.info
    local sea = info and info.sea
    if sea == "Sea3" then return M.sea3 end
    if sea == "Sea2" then return M.sea2 end
    return M.sea1
end

function M.bestForLevel()
    local list = M.currentList()
    local lv, best = M.playerLevel(), list[1]
    for _, q in ipairs(list) do if q.level <= lv then best = q else break end end
    return best
end

function M.aliveMobs(name)
    local want, list = name:lower(), {}
    if M._core and M._core.getEnemies then
        local entries = M._core.getEnemies()
        for i = 1, #entries do
            local entry = entries[i]
            if entry.nameLower == want then
                local hum = M._core.enemyParts(entry)
                if hum and hum.Health > 0 then list[#list + 1] = entry.model end
            end
        end
        return list
    end
    local folder = workspace:FindFirstChild("Enemies")
    if folder then
        for _, e in ipairs(folder:GetChildren()) do
            if e.Name:lower() == want then
                local hum = e:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health > 0 then list[#list + 1] = e end
            end
        end
    end
    return list
end

function M.nearestMob(name)
    local h = hrp()
    if not h then return end
    local want, myPos, best, bestD = name:lower(), h.Position, nil, nil
    if M._core and M._core.getEnemies then
        local entries = M._core.getEnemies()
        for i = 1, #entries do
            local entry = entries[i]
            if entry.nameLower == want then
                local hum, part = M._core.enemyParts(entry)
                if hum and hum.Health > 0 and part then
                    local d = (part.Position - myPos).Magnitude
                    if not bestD or d < bestD then best, bestD = entry.model, d end
                end
            end
        end
        return best
    end
    local folder = workspace:FindFirstChild("Enemies")
    if not folder then return end
    for _, e in ipairs(folder:GetChildren()) do
        if e.Name:lower() == want then
            local hum = e:FindFirstChildOfClass("Humanoid")
            local part = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
            if hum and hum.Health > 0 and part then
                local d = (part.Position - myPos).Magnitude
                if not bestD or d < bestD then best, bestD = e, d end
            end
        end
    end
    return best
end

function M.warnEnemies(want)
    if os.clock() - M._warn < 4 then return end
    M._warn = os.clock()
    local folder, seen, list = workspace:FindFirstChild("Enemies"), {}, {}
    if folder then for _, e in ipairs(folder:GetChildren()) do if not seen[e.Name] then seen[e.Name] = true; list[#list + 1] = e.Name end end end
    if M._core then M._core.warn("no '" .. want .. "' nearby; enemies:", table.concat(list, ", ")) end
end

local function isKind(t, kind)
    if kind == "Fruit" then
        local o = t:GetAttribute("OriginalName")
        return (o and tostring(o):find("-") ~= nil) or t.ToolTip == "Blox Fruit"
    end
    return t.ToolTip == kind
end
function M.equipWeapon(kind)
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not (ch and hum) then return end
    local eq = ch:FindFirstChildOfClass("Tool")
    if eq and isKind(eq, kind) then return end
    for _, pool in ipairs({ ch, LP:FindFirstChild("Backpack") }) do
        if pool then
            for _, t in ipairs(pool:GetChildren()) do
                if t:IsA("Tool") and isKind(t, kind) then hum:EquipTool(t); return end
            end
        end
    end
end

function M.startQuest()
    local c = commF()
    if not c then return end
    local q = M.selected or M.bestForLevel()
    pcall(function() return c:InvokeServer("StartQuest", q.id, q.tier) end)
    if M._core then M._core.info("StartQuest", q.id, q.tier, q.label) end
end

function M.addPoint(stat, amount)
    local c = commF()
    if not c then return end
    stat, amount = stat or M.config.stat, amount or M.config.statAmount
    pcall(function() return c:InvokeServer("AddPoint", stat, amount) end)
    if M._core then M._core.info("AddPoint", stat, amount) end
end

local function autoCancelTween()
    local tp = M._core and M._core.modules.teleport
    if tp and tp.autoCancel then tp.autoCancel() end
end

function M.setStatAuto(on)
    M._statAuto = on
    if not M._core then return end
    if on then
        M._core.schedule("farm.stats", 1, function() M.addPoint() end)
    else
        M._core.cancelTask("farm.stats")
    end
end

function M._farmStep(combat, teleport)
    local q = M.selected or M.bestForLevel()
    M._mobName = q.mob
    local key = q.id .. "#" .. q.tier

    local fr = M._core.modules.fruits
    local ffruit, fpart = nil, nil
    if fr and fr._collect then ffruit, fpart = fr.nearestGroundFruit(M._fruitSkip) end
    if ffruit and fpart and teleport then
        M._collecting = true
        teleport.go(fpart.Position)
        M._fruitTries[ffruit] = (M._fruitTries[ffruit] or 0) + 1
        if M._fruitTries[ffruit] > 5 then M._fruitSkip[ffruit] = true end
        task.wait(0.5)
        return
    end
    M._collecting = false

    local list = M.aliveMobs(q.mob)
    local curr = {}
    for _, e in ipairs(list) do curr[e] = true end
    if M._prevAlive then
        for e in pairs(M._prevAlive) do if not curr[e] then M._killCount = M._killCount + 1 end end
    end
    M._prevAlive = curr
    if key ~= M._curKey then
        M._curKey, M._target, M._anchor = key, nil, nil
        M._killCount, M._killReq, M._prevAlive = 0, (q.kills or M.kills[q.mob] or 8), nil
        M.startQuest()
    elseif M._killCount >= M._killReq then
        M._killCount = 0
        M.startQuest()
    end

    local target
    local h = hrp()
    if h and #list > 0 then
        local bestD, myPos = nil, h.Position
        for _, e in ipairs(list) do
            local ep = e:FindFirstChild("HumanoidRootPart") or e.PrimaryPart
            if ep then
                local d = (ep.Position - myPos).Magnitude
                if not bestD or d < bestD then target, bestD = e, d end
            end
        end
    elseif #list > 0 then
        target = list[1]
    end
    if target and teleport and combat then
        if target ~= M._target then M._target = target end
        local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
        local dist = (part and h) and (part.Position - h.Position).Magnitude or 1e9
        if M.config.bring then
            if not M._anchor and part and h then
                if dist > M.config.hoverRange then
                    teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
                else
                    M._anchor = part.Position
                    if teleport then teleport.cancel() end
                end
            end
        elseif part and h and dist > M.config.hoverRange then
            teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
        end
        if M.config.equip then M.equipWeapon(M.config.equipType) end
        if dist <= M.config.attackRange then
            if M.config.bring then
                combat.attackMany(list)
            else
                combat.attackOnce(target)
            end
            if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
        end
        task.wait(M.config.attackInterval)
    elseif M.config.bring and M._anchor then
        task.wait(1)
    else
        local sp = M.spawns[q.mob]
        if sp and teleport and h then
            local dist = (h.Position - sp).Magnitude
            if dist > 150 then
                teleport.go(sp + Vector3.new(0, M.config.heightOffset, 0))
                local waitTime = math.clamp(dist / ((teleport.config and teleport.config.speed) or 100), 0.3, 90) + 0.4
                M._busyUntil = os.clock() + waitTime + 2
                task.wait(waitTime)
                M._busyUntil = 0
            else
                task.wait(1.2)
            end
        else
            M.warnEnemies(q.mob)
            task.wait(M.config.attackInterval)
        end
    end
end

function M._runFarmLoop()
    local gen = M._farmGen
    M._core.spawn(function()
        local combat, teleport = M._core.modules.combat, M._core.modules.teleport
        if combat and combat.setupHitId then combat.setupHitId() end   -- re-equip weapon -> register a valid hitId
        while M._farmOn and M._farmGen == gen do
            M._lastTick = os.clock()
            local ok, err = pcall(M._farmStep, combat, teleport)
            if not ok and M._core then M._core.warn("farm step:", tostring(err)); task.wait(0.3) end
        end
    end)
end

function M.startWatchdog()
    M._watchGen = (M._watchGen or 0) + 1
    local wgen = M._watchGen
    M._watchdogOn = true
    M._core.spawn(function()
        while M._farmOn and M._watchGen == wgen do
            local now = os.clock()
            if M._lastTick and now > (M._busyUntil or 0) and (now - M._lastTick) > 4 then
                if M._core then M._core.warn("farm watchdog: restarting loop") end
                M._farmGen = (M._farmGen or 0) + 1
                M._lastTick = now
                M._busyUntil = 0
                M._runFarmLoop()
            end
            task.wait(2)
        end
        if M._watchGen == wgen then M._watchdogOn = false end
    end)
end

function M._syncFarmUI(mode, active)
    if M._farmAction then
        M._farmAction.SetActive(active, active and ("Active: " .. tostring(mode) .. "  •  Weapon: " .. M.config.equipType) or ("Selected: " .. tostring(M.farmMode) .. "  •  Weapon: " .. M.config.equipType))
    end
    if M._ui and M._ui.setStatus then
        M._ui.setStatus(active and ("FARM: " .. tostring(mode):upper()) or "IDLE", active)
    end
end

function M.stopAll()
    autoCancelTween()
    M._farmOn, M._bossOn, M._nearestOn, M._boneOn = false, false, false, false
    M._farmGen = (M._farmGen or 0) + 1
    M._watchGen = (M._watchGen or 0) + 1
    M._nearestGen = (M._nearestGen or 0) + 1
    M._bossGen = (M._bossGen or 0) + 1
    M._boneGen = (M._boneGen or 0) + 1
    M._target, M._anchor, M._collecting = nil, nil, false
    if M._syncStepConn then M._syncStepConn() end
    local fr = M._core and M._core.modules.fruits
    if fr and fr._chestOn then fr.setChestFarm(false) end
    M._syncFarmUI(M.farmMode, false)
end

function M.setBoneFarm(on)
    autoCancelTween()
    M._boneOn = on and true or false
    M._boneGen = (M._boneGen or 0) + 1
    if on then M._farmOn, M._bossOn, M._nearestOn = false, false, false end
    if M._syncStepConn then M._syncStepConn() end
    if not (on and M._core) then return end
    local gen = M._boneGen
    M._target, M._anchor = nil, nil
    M._core.spawn(function()
        local combat, teleport = M._core.modules.combat, M._core.modules.teleport
        if combat and combat.setupHitId then combat.setupHitId() end
        while M._boneOn and M._boneGen == gen do
            local h = hrp()
            local list, best, bestD = {}, nil, nil
            if h then
                local myPos = h.Position
                local entries = M._core.getEnemies()
                for i = 1, #entries do
                    local entry = entries[i]
                    if M.boneMobs[entry.nameLower] then
                        local hum, ep = M._core.enemyParts(entry)
                        if hum and hum.Health > 0 and ep then
                            list[#list + 1] = entry.model
                            local d = (ep.Position - myPos).Magnitude
                            if not bestD or d < bestD then best, bestD = entry.model, d end
                        end
                    end
                end
            end
            if best and teleport and combat then
                M._target = best
                local ep = best:FindFirstChild("HumanoidRootPart") or best.PrimaryPart
                local dist = (ep and h) and (ep.Position - h.Position).Magnitude or 1e9
                if ep and h and dist > M.config.hoverRange then
                    teleport.go(ep.Position + Vector3.new(0, M.config.heightOffset, 0))
                end
                M.equipWeapon(M.config.equipType)
                if dist <= M.config.attackRange then
                    if M.config.bring then combat.attackMany(list) else combat.attackOnce(best) end
                    if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
                end
                task.wait(M.config.attackInterval)
            elseif teleport and h then
                M._target = nil
                local dist = (h.Position - M.boneSpawn).Magnitude
                if dist > 150 then
                    teleport.go(M.boneSpawn + Vector3.new(0, M.config.heightOffset, 0))
                    task.wait(math.clamp(dist / math.max((teleport.config and teleport.config.speed) or 200, 1), 0.3, 40))
                else
                    task.wait(1.0)
                end
            else
                task.wait(0.8)
            end
        end
    end)
    M._core.info("bone farm", on and "ON" or "OFF")
end

function M.startMode(mode)
    mode = mode or M.farmMode or "Level"
    M.farmMode = mode
    M.stopAll()
    if mode == "Level" then
        M.setFarm(true)
    elseif mode == "Nearest" then
        M.setNearestFarm(true)
    elseif mode == "Boss" then
        M.setBossFarm(true)
    elseif mode == "Material" then
        M.setMaterialFarm(true)
    elseif mode == "Bones" then
        M.setBoneFarm(true)
    elseif mode == "Chest" then
        local fr = M._core and M._core.modules.fruits
        if fr then fr.setChestFarm(true) end
    end
    M._syncFarmUI(mode, true)
end

function M.setFarm(on)
    autoCancelTween()
    M._farmOn = on
    if on then M._bossOn, M._nearestOn, M._boneOn = false, false, false end
    if M._syncStepConn then M._syncStepConn() end
    if not M._core then return end
    M._curKey, M._target, M._collecting, M._anchor = nil, nil, false, nil
    M._killCount, M._killReq, M._prevAlive = 0, 8, nil
    M._fruitSkip = setmetatable({}, { __mode = "k" })
    M._fruitTries = setmetatable({}, { __mode = "k" })
    M._decollided = setmetatable({}, { __mode = "k" })
    if on and not M.selected and M._ui then M._ui.notify("Auto quest: " .. M.bestForLevel().label) end
    if on then
        M._farmGen = (M._farmGen or 0) + 1
        M._lastTick = os.clock()
        M._busyUntil = 0
        M._runFarmLoop()
        M.startWatchdog()
    end
    M._core.info("level farm", on and "ON" or "OFF")
end

function M.setNearestFarm(on)
    autoCancelTween()
    M._nearestOn = on
    M._nearestGen = (M._nearestGen or 0) + 1
    if on then M._farmOn, M._bossOn, M._boneOn = false, false, false end
    if M._syncStepConn then M._syncStepConn() end
    if not (on and M._core) then return end
    local gen = M._nearestGen
    M._mobName, M._anchor, M._target = nil, nil, nil
    M._core.spawn(function()
        local combat, teleport = M._core.modules.combat, M._core.modules.teleport
        if combat and combat.setupHitId then combat.setupHitId() end
        while M._nearestOn and M._nearestGen == gen do
            local target = combat and combat.nearest(1e9)
            if target and teleport and combat then
                M._target = target
                local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
                local h = hrp()
                local dist = (part and h) and (part.Position - h.Position).Magnitude or 1e9
                if part and h and dist > M.config.hoverRange then
                    teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
                end
                if M.config.equip then M.equipWeapon(M.config.equipType) end
                if dist <= M.config.attackRange then
                    combat.attackOnce(target)
                    if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
                end
            else
                M._target = nil
            end
            task.wait(M.config.attackInterval)
        end
    end)
    M._core.info("nearest farm", on and "ON" or "OFF")
end

function M.setBossFarm(on)
    autoCancelTween()
    M._bossOn = on
    M._bossGen = (M._bossGen or 0) + 1
    if on then M._farmOn, M._nearestOn, M._boneOn = false, false, false end
    if M._syncStepConn then M._syncStepConn() end
    if not (on and M._core) then return end
    local gen = M._bossGen
    M._target = nil
    M._core.spawn(function()
        local combat, teleport = M._core.modules.combat, M._core.modules.teleport
        if combat and combat.setupHitId then combat.setupHitId() end
        while M._bossOn and M._bossGen == gen do
            local b = M.selectedBoss
            if not b then task.wait(1) else
                local target = M.nearestMob(b.name)
                if target then
                    M._target = target
                    local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
                    local h = hrp()
                    local dist = (part and h) and (part.Position - h.Position).Magnitude or 1e9
                    if part and h and teleport and dist > M.config.hoverRange then
                        teleport.go(part.Position + Vector3.new(0, M.config.heightOffset, 0))
                    end
                    if M.config.equip then M.equipWeapon(M.config.equipType) end
                    if combat and dist <= M.config.attackRange then
                        combat.attackOnce(target)
                        if combat.config.targetPlayers then combat.attackPlayersInRange(combat.config.playerRange) end
                    end
                    task.wait(M.config.attackInterval)
                else
                    M._target = nil
                    if teleport and b.pos then teleport.go(b.pos + Vector3.new(0, M.config.heightOffset, 0)) end
                    task.wait(2)
                end
            end
        end
    end)
    M._core.info("boss farm", on and ("ON " .. (M.selectedBoss and M.selectedBoss.name or "")) or "OFF")
end

local function entryByMob(list, mob)
    for _, q in ipairs(list) do if q.mob == mob then return q end end
end

function M.setMaterialFarm(on)
    if on then
        local list = M.currentList()
        local src = M._matMob or (list[1] and list[1].mob)
        local q = src and entryByMob(list, src)
        if not q then if M._ui then M._ui.notify("Pick a material first") end return end
        M.selected, M._curKey = q, nil
        if M._ui then M._ui.notify("Material farm: " .. src) end
    end
    M.setFarm(on)
end

function M.setAutoNextIsland(on)
    if on then M.selected, M._curKey = nil, nil end
    M.setFarm(on)
end

function M.stop()
    M._statAuto, M._farmOn, M._bossOn, M._nearestOn, M._boneOn = false, false, false, false, false
    M._watchGen = (M._watchGen or 0) + 1
    if M._syncStepConn then M._syncStepConn() end
    local h = hrp()
    if h and h.Anchored then h.Anchored = false end
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI

    local cachedY, cachedOffset = nil, Vector3.zero
    local cachedMobName, cachedMobLower = nil, nil
    local function dropStepConn()
        if M._stepConn then pcall(function() M._stepConn:Disconnect() end); M._stepConn = nil end
    end
    M._syncStepConn = function()
        if not (M._farmOn or M._bossOn or M._nearestOn or M._boneOn) then dropStepConn(); return end
        if M._stepConn then return end
        M._stepConn = RunService.Stepped:Connect(function()
            if not (M._farmOn or M._bossOn or M._nearestOn or M._boneOn) then dropStepConn(); return end
            local tp = M._core and M._core.modules.teleport
            if tp and tp.isActive and tp.isActive() then return end
            local h = hrp()
            if not h then return end
            if h.Anchored then h.Anchored = false end
            if M._collecting then return end

            local oy = M.config.heightOffset
            if oy ~= cachedY then cachedY, cachedOffset = oy, Vector3.new(0, oy, 0) end

            if M.config.bring and M._anchor then
                if (h.Position - (M._anchor + cachedOffset)).Magnitude <= M.config.hoverRange then
                    h.CFrame = CFrame.new(M._anchor + cachedOffset) * h.CFrame.Rotation
                    h.AssemblyLinearVelocity = Vector3.zero
                end
                local mobName = M._mobName
                if mobName then
                    if mobName ~= cachedMobName then cachedMobName, cachedMobLower = mobName, mobName:lower() end
                    local anchorCF = CFrame.new(M._anchor)
                    local entries = Core.getEnemies()
                    for i = 1, #entries do
                        local entry = entries[i]
                        if entry.nameLower == cachedMobLower then
                            local hum, ep = Core.enemyParts(entry)
                            if hum and hum.Health > 0 and ep then
                                local e = entry.model
                                if not M._decollided[e] then
                                    for _, bp in ipairs(e:GetDescendants()) do
                                        if bp:IsA("BasePart") then bp.CanCollide = false end
                                    end
                                    M._decollided[e] = true
                                end
                                ep.CFrame = anchorCF
                                ep.AssemblyLinearVelocity = Vector3.zero
                            end
                        end
                    end
                end
            else
                local t = M._target
                local part = t and (t:FindFirstChild("HumanoidRootPart") or t.PrimaryPart)
                if part and (part.Position - h.Position).Magnitude <= M.config.hoverRange then
                    h.CFrame = CFrame.new(part.Position + cachedOffset) * h.CFrame.Rotation
                    h.AssemblyLinearVelocity = Vector3.zero
                end
            end
        end)
    end
    Core.onCleanup(dropStepConn)
    M._syncStepConn()

    local page = UI.page("Farm")

    UI.section(page, "AUTO FARM")
    UI.dropdown(page, "Farm mode", "Choose what to farm, then press Start", M.modes, function(sel)
        M.farmMode = sel
        if M._farmAction and M._farmAction.IsActive() then
            M.startMode(sel)
        else
            M._syncFarmUI(sel, false)
        end
    end)
    M._farmAction = UI.primaryAction(page, "Start Farming", "Stop Farming", "Selected: Level  •  Weapon: Melee", function(shouldStart)
        if shouldStart then M.startMode(M.farmMode) else M.stopAll() end
    end)

    UI.section(page, "WEAPON & FARM SETTINGS")
    UI.segmented(page, "Weapon Farm", { "Melee", "Sword", "Gun", "Fruit" }, M.config.equipType, function(w)
        M.config.equipType = w
        M.config.equip = true
        local active = (M._farmAction and M._farmAction.IsActive()) or false
        M._syncFarmUI(M.farmMode, active)
    end)
    UI.slider(page, "Height offset", "Studs above the mob", 0, 40, M.config.heightOffset, function(v) M.config.heightOffset = v end)
    UI.toggle(page, "Bring mob", "Stack mobs on one spot under you", false, function(s) M.config.bring = s end)

    local function buildSeaFarm(seaTag, mobs, bosses, materials)
        local g = UI.group(page, seaTag)
        UI.section(g, "TARGETS (" .. seaTag:upper() .. ")")
        local labels = { "Auto (by level)" }
        for _, q in ipairs(mobs) do labels[#labels + 1] = q.label end
        UI.dropdown(g, "Quest", "Target mob for Level mode (Auto = by level)", labels, function(sel)
            if sel == "Auto (by level)" then M.selected = nil
            else for _, q in ipairs(mobs) do if q.label == sel then M.selected = q; break end end end
            M._curKey = nil
        end)

        local bl = {}
        for _, b in ipairs(bosses) do bl[#bl + 1] = ("%s (Lv %d)"):format(b.name, b.level) end
        UI.dropdown(g, "Boss", "Target boss for Boss mode (incl. Saber Expert)", bl, function(sel)
            for _, b in ipairs(bosses) do if ("%s (Lv %d)"):format(b.name, b.level) == sel then M.selectedBoss = b; break end end
        end)

        if materials then
            local mlabels = {}
            for _, m in ipairs(materials) do mlabels[#mlabels + 1] = m.mat .. "  (" .. m.mob .. ")" end
            UI.dropdown(g, "Material", "Target material for Material mode", mlabels, function(sel)
                for _, m in ipairs(materials) do if (m.mat .. "  (" .. m.mob .. ")") == sel then M._matMob = m.mob; break end end
            end)
        end
    end

    buildSeaFarm("Sea1", M.sea1, M.bosses, nil)
    buildSeaFarm("Sea2", M.sea2, M.bosses2, M.sea2materials)
    buildSeaFarm("Sea3", M.sea3, M.bosses3, M.sea3materials)

    UI.section(page, "AUTO STATS")
    UI.dropdown(page, "Stat", "Stat to level up", M.stats, function(s) M.config.stat = s end)
    UI.slider(page, "Amount", "Points per add", 1, 100, M.config.statAmount, function(v) M.config.statAmount = v end)
    UI.toggle(page, "Auto add points", "Spend points continuously", false, function(s) M.setStatAuto(s) end)

    Core.register("farm", M)
    return M
end

return M
end)()

genv.__BF_PLAYER = (function()
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

local M = {}
M._esp = {}
M._espOn = false
M.config = {
    noclip = false, walkWater = false, speedOn = false, walkSpeed = 50, jumpOn = false, jumpPower = 120,
    ken = false, buso = false,
    antiAfk = true,
}
M._platform, M._hakiRunning = nil, false

local function hrp(ch) return ch and ch:FindFirstChild("HumanoidRootPart") end
local function myHrp() return LP.Character and LP.Character:FindFirstChild("HumanoidRootPart") end
local function myHum() return LP.Character and LP.Character:FindFirstChildOfClass("Humanoid") end

local function makeEsp(ch)
    local hl = Instance.new("Highlight")
    hl.FillColor = Color3.fromRGB(255, 80, 80)
    hl.OutlineColor = Color3.fromRGB(255, 255, 255)
    hl.FillTransparency = 0.6
    hl.Adornee = ch; hl.Parent = ch
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(120, 28); bb.StudsOffset = Vector3.new(0, 3, 0)
    bb.AlwaysOnTop = true
    bb.Adornee = ch:FindFirstChild("HumanoidRootPart") or ch; bb.Parent = ch
    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1; lbl.Size = UDim2.fromScale(1, 1)
    lbl.Font = Enum.Font.Gotham; lbl.TextSize = 11; lbl.TextColor3 = Color3.new(1, 1, 1)
    lbl.TextStrokeTransparency = 0.5; lbl.Parent = bb
    return { hl = hl, bb = bb, lbl = lbl, char = ch }
end

function M.others()
    local t = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP and p.Character then t[#t + 1] = p end
    end
    return t
end

local function dropConn(key)
    local c = M[key]
    if c then pcall(function() c:Disconnect() end); M[key] = nil end
end

function M.setESP(on)
    M._espOn = on
    if not on then
        dropConn("_espConn")
        for _, e in pairs(M._esp) do pcall(function() e.hl:Destroy(); e.bb:Destroy() end) end
        M._esp = {}
    elseif M._syncEspConn then
        M._syncEspConn()
    end
end

local _remotes
local function remotes()
    if _remotes and _remotes.Parent then return _remotes end
    _remotes = RS:FindFirstChild("Remotes")
    return _remotes
end
function M.hakiLoop()
    if not M._core then return end
    if M.config.ken or M.config.buso then
        M._hakiRunning = true
        M._core.schedule("player.haki", 0.5, function()
            if not (M.config.ken or M.config.buso) then
                M._hakiRunning = false
                M._core.cancelTask("player.haki")
                return
            end
            local ch = LP.Character
            local r = remotes()
            if ch and r then
                local kenOn = LP:GetAttribute("KenActive") or ch:GetAttribute("KenActive")
                local busoOn = ch:GetAttribute("BusoEnabled") or LP:GetAttribute("BusoEnabled")
                if M.config.ken and not kenOn then
                    local ce = r:FindFirstChild("CommE")
                    if ce then pcall(function() ce:FireServer("Ken", true) end) end
                end
                if M.config.buso and not busoOn then
                    local cf = r:FindFirstChild("CommF_")
                    if cf then pcall(function() cf:InvokeServer("Buso") end) end
                end
            end
        end)
    else
        M._hakiRunning = false
        M._core.cancelTask("player.haki")
    end
end
function M.setKen(on)
    M.config.ken = on
    if on then M.hakiLoop()
    else
        local r = remotes(); local ce = r and r:FindFirstChild("CommE")
        if ce and LP:GetAttribute("KenActive") then pcall(function() ce:FireServer("Ken", false) end) end
    end
end
function M.setBuso(on)
    M.config.buso = on
    if on then M.hakiLoop()
    else
        local ch = LP.Character; local r = remotes(); local cf = r and r:FindFirstChild("CommF_")
        if ch and cf and ch:GetAttribute("BusoEnabled") then pcall(function() cf:InvokeServer("Buso") end) end
    end
end

function M.setAntiAfk(on) M.config.antiAfk = on and true or false end

function M.stop()
    M.setESP(false)
    M.config.ken, M.config.buso = false, false
    dropConn("_espConn"); dropConn("_noclipConn"); dropConn("_statConn"); dropConn("_waterConn")
    if M._platform then M._platform:Destroy(); M._platform = nil end
    local h = myHum()
    if h then h.WalkSpeed = 16 end
end

function M.init(Core, UI)
    M._core = Core

    local VirtualUser = game:GetService("VirtualUser")
    Core.track(LP.Idled:Connect(function()
        if not M.config.antiAfk then return end
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new())
        end)
    end))

    local espPage = UI.page("ESP")
    if espPage then
        UI.section(espPage, "PLAYERS")
        UI.toggle(espPage, "Player ESP", "Highlight players and show distance", true, function(s) M.setESP(s) end)
    end

    local page = UI.page("Settings")

    UI.section(page, "MOBILITY")
    UI.toggle(page, "NoClip", "Walk through walls", false, function(s) M.config.noclip = s; if M._syncNoclipConn then M._syncNoclipConn() end end)
    UI.toggle(page, "Walk on Water", "Invisible platform over water", true, function(s) M.config.walkWater = s; if M._syncWaterConn then M._syncWaterConn() end end)
    UI.toggle(page, "Speed boost", "Faster walk speed", false, function(s) M.config.speedOn = s; if M._syncStatConn then M._syncStatConn() end end)
    UI.slider(page, "Walk speed", "Speed value", 16, 300, M.config.walkSpeed, function(v) M.config.walkSpeed = v end)
    UI.toggle(page, "Super jump", "Higher jump", false, function(s) M.config.jumpOn = s; if M._syncStatConn then M._syncStatConn() end end)
    UI.slider(page, "Jump power", "Jump value", 50, 500, M.config.jumpPower, function(v) M.config.jumpPower = v end)

    UI.section(page, "HAKI")
    UI.toggle(page, "Auto Ken", "Keep Observation Haki on (must be unlocked)", true, function(s) M.setKen(s) end)
    UI.toggle(page, "Auto Buso", "Keep Armament Haki on (must be unlocked)", true, function(s) M.setBuso(s) end)

    UI.section(page, "UTILITY")
    UI.toggle(page, "Anti-AFK", "Prevent the 20-min idle kick (on by default)", true, function(s) M.setAntiAfk(s) end)
    M.config.team = M.config.team or "Pirates"
    UI.segmented(page, "Team", { "Pirates", "Marines" }, M.config.team, function(t) M.config.team = t end)
    UI.button(page, "Join selected team", "Switch team (SetTeam)", function()
        local r = remotes(); local cf = r and r:FindFirstChild("CommF_")
        if not cf then UI.notify("Remote missing"); return end
        local ok = pcall(function() return cf:InvokeServer("SetTeam", M.config.team) end)
        UI.notify(ok and ("Joined: " .. M.config.team) or "SetTeam failed")
    end)
    UI.button(page, "Enable PvP", "Turn PvP on (EnablePvp)", function()
        local r = remotes(); local cf = r and r:FindFirstChild("CommF_")
        if not cf then UI.notify("Remote missing"); return end
        local ok = pcall(function() return cf:InvokeServer("EnablePvp") end)
        UI.notify(ok and "PvP enabled" or "EnablePvp failed")
    end)

    Core.track(Players.PlayerRemoving:Connect(function(p)
        local e = M._esp[p]
        if e then
            pcall(function() e.hl:Destroy(); e.bb:Destroy() end)
            M._esp[p] = nil
        end
    end))

    local espAcc = 0
    M._syncEspConn = function()
        if not M._espOn then dropConn("_espConn"); return end
        if M._espConn then return end
        espAcc = 0.15
        M._espConn = RunService.Heartbeat:Connect(function(dt)
            if not M._espOn then dropConn("_espConn"); return end
            espAcc = espAcc + dt
            if espAcc < 0.15 then return end
            espAcc = 0
            local mh = myHrp()
            local myPos = mh and mh.Position
            for _, p in ipairs(Players:GetPlayers()) do
                local ch = p ~= LP and p.Character
                if ch then
                    local e = M._esp[p]
                    if e and e.char ~= ch then pcall(function() e.hl:Destroy(); e.bb:Destroy() end); e, M._esp[p] = nil, nil end
                    if not e then e = makeEsp(ch); M._esp[p] = e end
                    local h = hrp(ch)
                    local d = (h and myPos) and math.floor((h.Position - myPos).Magnitude) or 0
                    if e.lastDist ~= d then
                        e.lastDist = d
                        e.lbl.Text = p.Name .. "\n" .. d .. "m"
                    end
                end
            end
        end)
    end

    M._syncNoclipConn = function()
        if not M.config.noclip then dropConn("_noclipConn"); return end
        if M._noclipConn then return end
        M._noclipConn = RunService.Stepped:Connect(function()
            if not M.config.noclip then dropConn("_noclipConn"); return end
            local charParts = Core.getCharParts()
            for i = 1, #charParts do
                local part = charParts[i]
                if part.Parent and part.CanCollide then part.CanCollide = false end
            end
        end)
    end

    M._syncStatConn = function()
        if not (M.config.speedOn or M.config.jumpOn) then dropConn("_statConn"); return end
        if M._statConn then return end
        M._statConn = RunService.RenderStepped:Connect(function()
            if not (M.config.speedOn or M.config.jumpOn) then dropConn("_statConn"); return end
            local h = myHum()
            if h then
                if M.config.speedOn and h.WalkSpeed ~= M.config.walkSpeed then h.WalkSpeed = M.config.walkSpeed end
                if M.config.jumpOn then
                    if not h.UseJumpPower then h.UseJumpPower = true end
                    if h.JumpPower ~= M.config.jumpPower then h.JumpPower = M.config.jumpPower end
                end
            end
        end)
    end

    M._syncWaterConn = function()
        if not M.config.walkWater then
            dropConn("_waterConn")
            if M._platform then M._platform:Destroy(); M._platform = nil end
            return
        end
        if M._waterConn then return end
        M._waterConn = RunService.Heartbeat:Connect(function()
            if not M.config.walkWater then
                dropConn("_waterConn")
                if M._platform then M._platform:Destroy(); M._platform = nil end
                return
            end
            local hp = myHrp()
            local h = myHum()
            local farm = M._core and M._core.modules.farm
            local farming = farm and (farm._farmOn or farm._boneOn or farm._bossOn or farm._nearestOn)
            if not farming and hp and h then
                local swimming = (h:GetState() == Enum.HumanoidStateType.Swimming)
                if swimming and not M._platform then
                    M._platform = Instance.new("Part")
                    M._platform.Size = Vector3.new(30, 1, 30); M._platform.Anchored = true
                    M._platform.CanCollide = true; M._platform.Transparency = 1; M._platform.Parent = workspace
                    M._waterY = hp.Position.Y - 1
                end
                if M._platform then
                    M._platform.Position = Vector3.new(hp.Position.X, M._waterY, hp.Position.Z)
                    if hp.Position.Y < M._waterY + 1 then
                        hp.CFrame = CFrame.new(hp.Position.X, M._waterY + 3, hp.Position.Z)
                    end
                end
            elseif M._platform then
                M._platform:Destroy(); M._platform = nil
            end
        end)
    end

    Core.onCleanup(function()
        dropConn("_espConn"); dropConn("_noclipConn"); dropConn("_statConn"); dropConn("_waterConn")
    end)
    M._syncEspConn(); M._syncNoclipConn(); M._syncStatConn(); M._syncWaterConn()

    Core.register("player", M)
    return M
end

return M
end)()

genv.__BF_FRUITS = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

local M = {}
M.config = { chestCooldown = 3.5, randomCooldown = 90, storePoll = 3, storeHandPoll = 2 }
function M._setStatus(_) end
M.FRUITS = {
    "Barrier", "Blade", "Blizzard", "Bomb", "Buddha", "Chop", "Control", "Creation", "Dark",
    "Diamond", "Door", "Dough", "Dragon", "Eagle", "Falcon", "Flame", "Gas", "Ghost", "Gravity",
    "Ice", "Kilo", "Kitsune", "Leopard", "Light", "Lightning", "Love", "Magma", "Mammoth",
    "Mochi", "Pain", "Paw", "Phoenix", "Portal", "Quake", "Revive", "Rocket", "Rubber", "Rumble",
    "Sand", "Shadow", "Smoke", "Sound", "Spider", "Spike", "Spin", "Spirit", "Spring", "String",
    "T-Rex", "Venom", "Yeti",
}
M.selectedFruit = nil
M._fruitEsp, M._collect, M._snipe, M._store, M._random = false, false, false, false, false
M._chestOn, M._chestEspOn, M._chestEsp, M._collected, M._fruitEspMap = false, false, {}, {}, {}

local fireprompt = fireproximityprompt or function() end

local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end
local function teleport() return M._core and M._core.modules.teleport end
local _commF, _gachaRF
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = RS:FindFirstChild("Remotes")
    _commF = r and r:FindFirstChild("CommF_")
    return _commF
end

function M.getStock()
    local c = commF()
    if not c then return {} end
    local ok, map = pcall(function() return c:InvokeServer("GetFruits", false) end)
    return (ok and type(map) == "table") and map or {}
end

function M.fruitNames()
    local names = table.clone(M.FRUITS)
    table.sort(names)
    return names
end

function M.buy(name)
    local c = commF()
    if not (c and name) then return end
    local ok, res = pcall(function() return c:InvokeServer("PurchaseRawFruit", name, false) end)
    if M._core then M._core.info("PurchaseRawFruit", name, "ok=" .. tostring(ok), "res=" .. tostring(res)) end
    return res
end

function M.setSnipe(on)
    M._snipe = on
    if not M._core then return end
    if on then
        M._core.schedule("fruits.snipe", function() return M.config.storePoll end, function()
            if M.selectedFruit then
                for _, v in pairs(M.getStock()) do
                    if type(v) == "table" and v.OnSale and v.ColorName == M.selectedFruit then
                        M.buy(v.ColorName)
                        if M._ui then M._ui.notify("Sniped: " .. v.ColorName) end
                    end
                end
            end
        end)
    else
        M._core.cancelTask("fruits.snipe")
    end
end

function M.storeHeld()
    local c = commF()
    if not c then return end
    local pools = {}
    if LP.Character then pools[#pools + 1] = LP.Character end
    local bp = LP:FindFirstChild("Backpack")
    if bp then pools[#pools + 1] = bp end
    for _, pool in ipairs(pools) do
        for _, t in ipairs(pool:GetChildren()) do
            if t:IsA("Tool") then
                local orig = t:GetAttribute("OriginalName")
                if orig and tostring(orig):find("-") then
                    pcall(function() c:InvokeServer("StoreFruit", orig, t) end)
                    if M._core then M._core.info("StoreFruit", orig) end
                end
            end
        end
    end
end

function M.setStore(on)
    M._store = on
    if not M._core then return end
    if on then
        M._core.schedule("fruits.store", function() return M.config.storeHandPoll end, function()
            M.storeHeld()
        end)
    else
        M._core.cancelTask("fruits.store")
    end
end

local function dealerName()
    local info = M._core and M._core.modules.info
    return (info and info.sea == "Sea2") and "AdvancedFruitDealer" or "FruitDealer"
end

function M.openDealer()
    local ok, err = pcall(function()
        require(RS.Controllers.UI.FruitShop):Open(dealerName())
    end)
    if not ok and M._core then M._core.warn("openDealer failed:", tostring(err)) end
    if not ok and M._ui then M._ui.notify("Dealer menu unavailable") end
end

function M.awakenAll()
    local c = commF()
    if not c then return end
    local bought = 0
    for _ = 1, 30 do
        local ok, v = pcall(function() return c:InvokeServer("Awakener", "Awaken") end)
        if ok and v == 1 then bought = bought + 1 else break end
        task.wait(0.25)
    end
    if M._ui then M._ui.notify(bought > 0 and ("Awakened " .. bought .. " ability(ies)") or "Nothing to awaken (need fragments / equipped fruit)") end
    if M._core then M._core.info("Awaken all", "count=" .. bought) end
end

function M.openAwakening()
    local c = commF()
    if c then pcall(function() c:InvokeServer("AwakeningChanger", "Check") end) end
    local ok = pcall(function() require(RS.Controllers.UI.Awakening):Open() end)
    if M._ui then M._ui.notify(ok and "Awakening menu opened" or "Awaken needs a raid (see logs)") end
    if M._core then M._core.info("Awakening", "open ok=" .. tostring(ok)) end
end

local function gachaRF()
    if _gachaRF and _gachaRF.Parent then return _gachaRF end
    local mods = RS:FindFirstChild("Modules")
    local n = mods and mods:FindFirstChild("Net")
    _gachaRF = n and n:FindFirstChild("RF/GachaNetworkRF")
    return _gachaRF
end

function M.rollGacha()
    local rf = gachaRF()
    if not rf then if M._core then M._core.warn("GachaNetworkRF not found") end return end
    local p = table.pack(pcall(function() return rf:InvokeServer({ Context = "Purchase", BoxName = "ZiolesGacha" }) end))
    if M._core then
        local parts = {}
        for i = 2, p.n do parts[#parts + 1] = tostring(p[i]) end
        M._core.info("Gacha result:", table.concat(parts, " | "))
    end
    return p
end

function M.setRandom(on)
    M._random = on
    M._randomGen = (M._randomGen or 0) + 1
    if not (on and M._core) then return end
    local gen = M._randomGen
    M._core.spawn(function()
        while M._random and M._randomGen == gen do
            local ok, p = pcall(M.rollGacha)
            if M._ui then M._ui.notify("Fruit gacha roll") end
            local cd = M.config.randomCooldown
            if ok and p then
                for i = 2, p.n do
                    if type(p[i]) == "number" and p[i] > 3 then cd = math.clamp(math.floor(p[i]), 30, 300); break end
                end
            end
            while M._random and M._randomGen == gen and cd > 0 do
                M._setStatus(("Gacha: next roll in %ds"):format(cd))
                task.wait(1); cd = cd - 1
            end
        end
        M._setStatus("Gacha: off")
    end)
end

local function fruitPart(f)
    return f:FindFirstChild("Handle") or f:FindFirstChildWhichIsA("BasePart")
end
function M.groundFruits()
    local t = {}
    for _, c in ipairs(workspace:GetChildren()) do
        if c:IsA("Tool") and (c:GetAttribute("OriginalName") or c.Name:find("-")) and fruitPart(c) then
            t[#t + 1] = c
        end
    end
    return t
end

local function clearConns(list)
    if not list then return end
    for i = 1, #list do pcall(function() list[i]:Disconnect() end) end
end
local function attachFruitEsp(f)
    if M._fruitEspMap[f] then return end
    local part = fruitPart(f)
    if not part then return end
    local hl = Instance.new("Highlight")
    hl.FillColor = Color3.fromRGB(120, 220, 255)
    hl.OutlineColor = Color3.fromRGB(255, 255, 255)
    hl.Adornee = part; hl.Parent = part
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.fromOffset(150, 20); bb.StudsOffset = Vector3.new(0, 2.5, 0)
    bb.AlwaysOnTop = true; bb.Adornee = part; bb.Parent = part
    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1; lbl.Size = UDim2.fromScale(1, 1)
    lbl.Font = Enum.Font.GothamBold; lbl.TextSize = 13
    lbl.TextColor3 = Color3.fromRGB(120, 220, 255); lbl.TextStrokeTransparency = 0.4
    lbl.Parent = bb
    M._fruitEspMap[f] = { hl = hl, bb = bb, lbl = lbl, part = part, lastDist = -1 }
end
local function removeFruitEsp(f)
    local e = M._fruitEspMap[f]
    if not e then return end
    pcall(function() e.hl:Destroy(); e.bb:Destroy() end)
    M._fruitEspMap[f] = nil
end

function M.setFruitESP(on)
    M._fruitEsp = on
    M._fruitEspGen = (M._fruitEspGen or 0) + 1
    clearConns(M._fruitEspConns); M._fruitEspConns = nil
    if not on then
        for _, e in pairs(M._fruitEspMap) do pcall(function() e.hl:Destroy(); e.bb:Destroy() end) end
        M._fruitEspMap = {}
        return
    end
    if not M._core then return end
    for _, f in ipairs(M.groundFruits()) do attachFruitEsp(f) end
    M._fruitEspConns = {
        workspace.ChildAdded:Connect(function(c)
            if M._fruitEsp and c:IsA("Tool") and (c:GetAttribute("OriginalName") or c.Name:find("-")) then
                task.defer(function() if M._fruitEsp and c.Parent then attachFruitEsp(c) end end)
            end
        end),
        workspace.ChildRemoved:Connect(removeFruitEsp),
    }
    local gen = M._fruitEspGen
    M._core.spawn(function()
        while M._fruitEsp and M._fruitEspGen == gen do
            local h = hrp()
            local myPos = h and h.Position
            for f, e in pairs(M._fruitEspMap) do
                if not (f.Parent and e.part and e.part.Parent) then
                    removeFruitEsp(f)
                else
                    local d = myPos and math.floor((e.part.Position - myPos).Magnitude) or 0
                    if e.lastDist ~= d then
                        e.lastDist = d
                        e.lbl.Text = ("%s  %dm"):format(f.Name, d)
                    end
                end
            end
            task.wait(0.5)
        end
    end)
end

function M.nearestGroundFruit(skip)
    local h = hrp()
    local best, bestPart, bestD
    for _, f in ipairs(M.groundFruits()) do
        local p = fruitPart(f)
        if p and not (skip and skip[f]) then
            local d = h and (p.Position - h.Position).Magnitude or 0
            if not bestD or d < bestD then best, bestPart, bestD = f, p, d end
        end
    end
    return best, bestPart
end

function M.collectNearestOnce()
    local tp = teleport()
    local f, part = M.nearestGroundFruit()
    if tp and part then
        tp.go(part.Position)
        if M._core then M._core.info("fruit collect", f.Name) end
        return true
    end
    return false
end

function M.setCollect(on)
    local tp = teleport()
    if tp and tp.autoCancel then tp.autoCancel() end
    M._collect = on
    if not M._core then return end
    if on then
        M._core.schedule("fruits.collect", 0.6, function()
            local farm = M._core.modules.farm
            if not (farm and (farm._farmOn or farm._boneOn or farm._bossOn or farm._nearestOn)) then
                M.collectNearestOnce()
            end
        end)
    else
        M._core.cancelTask("fruits.collect")
    end
end

M._chestCache, M._chestCacheAt, M._chestByModel = nil, 0, {}
local function isChestModel(d)
    return d:IsA("Model") and (d.Name:match("^Chest%d*$") or d.Name == "SilverChest")
end
local function addChest(d)
    if not M._chestCache or not d:IsA("Model") or M._chestByModel[d] or not isChestModel(d) then return end
    task.defer(function()
        if not (M._chestCache and d.Parent) or M._chestByModel[d] then return end
        local ok, piv = pcall(function() return d:GetPivot().Position end)
        if ok then
            local entry = { model = d, pos = piv }
            M._chestByModel[d] = entry
            M._chestCache[#M._chestCache + 1] = entry
        end
    end)
end
local function removeChest(d)
    local entry = M._chestByModel[d]
    if not entry or not M._chestCache then return end
    M._chestByModel[d] = nil
    for i = #M._chestCache, 1, -1 do
        if M._chestCache[i] == entry then table.remove(M._chestCache, i); break end
    end
end
local function syncChestWatch()
    if not (M._chestOn or M._chestEspOn) then
        clearConns(M._chestConns); M._chestConns = nil
        return
    end
    if M._chestConns then return end
    M._chestConns = {
        workspace.DescendantAdded:Connect(addChest),
        workspace.DescendantRemoving:Connect(removeChest),
    }
end
function M.chests(forceRefresh)
    local now = os.clock()
    if not forceRefresh and M._chestCache then
        for i = #M._chestCache, 1, -1 do
            local ch = M._chestCache[i]
            if not ch.model.Parent then
                M._chestByModel[ch.model] = nil
                table.remove(M._chestCache, i)
            end
        end
        return M._chestCache
    end
    local t, by = {}, {}
    for _, d in ipairs(workspace:GetDescendants()) do
        if isChestModel(d) then
            local ok, piv = pcall(function() return d:GetPivot().Position end)
            if ok then
                local entry = { model = d, pos = piv }
                by[d] = entry
                t[#t + 1] = entry
            end
        end
    end
    M._chestCache, M._chestByModel, M._chestCacheAt = t, by, now
    syncChestWatch()
    return t
end

function M.setChestFarm(on)
    local tp0 = teleport()
    if tp0 and tp0.autoCancel then tp0.autoCancel() end
    M._chestOn = on
    M._chestGen = (M._chestGen or 0) + 1
    M._collected = setmetatable({}, { __mode = "k" })
    syncChestWatch()
    if not (on and M._core) then return end
    local gen = M._chestGen
    M._core.spawn(function()
        while M._chestOn and M._chestGen == gen do
            local tp, h = teleport(), hrp()
            if not (tp and h) then task.wait(1) else
                local myPos = h.Position
                local best, bestD
                for _, ch in ipairs(M.chests()) do
                    if not M._collected[ch.model] then
                        local d = (ch.pos - myPos).Magnitude
                        if not bestD or d < bestD then best, bestD = ch, d end
                    end
                end
                if not best then
                    if M._ui then M._ui.notify("No chest to collect") end
                    M._collected = setmetatable({}, { __mode = "k" })
                    task.wait(3)
                else
                    local speed = (tp.config and tp.config.speed) or 200
                    tp.go(best.pos + Vector3.new(0, 3, 0))
                    task.wait(math.clamp(bestD / math.max(speed, 1), 0.2, 8) + 0.3)
                    M._collected[best.model] = true
                    if M._core then M._core.info("chest ->", best.model.Name) end
                    task.wait(M.config.chestCooldown)
                end
            end
        end
    end)
end

function M.setChestESP(on)
    M._chestEspOn = on
    syncChestWatch()
    if not on then
        if M._core then M._core.cancelTask("fruits.chestEsp") end
        for _, hl in pairs(M._chestEsp) do pcall(function() hl:Destroy() end) end
        M._chestEsp = {}
        return
    end
    if not M._core then return end
    local first = true
    M._core.schedule("fruits.chestEsp", 2, function()
        local list = M.chests()
        local live = {}
        if first and M._ui then M._ui.notify(#list .. " chest(s) found"); first = false end
        for _, ch in ipairs(list) do
            live[ch.model] = true
            if not M._chestEsp[ch.model] then
                local hl = Instance.new("Highlight")
                hl.FillColor = Color3.fromRGB(255, 210, 60)
                hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                hl.Adornee = ch.model; hl.Parent = ch.model
                M._chestEsp[ch.model] = hl
            end
        end
        for m, hl in pairs(M._chestEsp) do
            if not live[m] or not m.Parent then pcall(function() hl:Destroy() end); M._chestEsp[m] = nil end
        end
    end)
end

function M.stop()
    M._fruitEsp, M._collect, M._snipe, M._store, M._random, M._chestOn, M._chestEspOn = false, false, false, false, false, false, false
    M.setFruitESP(false); M.setChestESP(false)
    clearConns(M._chestConns); M._chestConns = nil
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI
    Core.onCleanup(function()
        clearConns(M._fruitEspConns); M._fruitEspConns = nil
        clearConns(M._chestConns); M._chestConns = nil
    end)

    local fp = UI.page("Fruits")
    UI.section(fp, "WORLD FRUITS")
    UI.toggle(fp, "Grab Fruit", "Pick up the nearest ground fruit", false, function(s) M.setCollect(s) end)
    UI.toggle(fp, "Fruit Store", "Auto-store fruits in your bar", false, function(s) M.setStore(s) end)

    UI.section(fp, "DEALER & GACHA")
    local names = M.fruitNames()
    if #names == 0 then names = { "(open dealer / retry)" } end
    UI.dropdown(fp, "Fruit", "Fruit to snipe in the store", names, function(sel) M.selectedFruit = sel end)
    UI.toggle(fp, "Fruit snipe", "Buy the selected fruit when on sale", false, function(s) M.setSnipe(s) end)
    UI.toggle(fp, "Auto Random Fruit", "Roll the fruit gacha (Zioles) on cooldown", false, function(s) M.setRandom(s) end)
    UI.button(fp, "Fruit stock", "Open the in-game dealer menu (sea-aware)", function() M.openDealer() end)
    local gStat = UI.section(fp, "Gacha: off")
    local gLbl = gStat and gStat:FindFirstChildWhichIsA("TextLabel")
    function M._setStatus(t) if gLbl then gLbl.Text = t end end

    UI.section(fp, "AWAKENING")
    UI.button(fp, "Awaken all abilities", "Buy every awakening for your held fruit (uses fragments)", function() M.awakenAll() end)
    UI.button(fp, "Awaken menu", "Open the awakening menu (full awaken needs a raid)", function() M.openAwakening() end)

    local espPage = UI.page("ESP")
    if espPage then
        UI.section(espPage, "WORLD OBJECTS")
        UI.toggle(espPage, "Fruit ESP", "Highlight fruits on the ground", false, function(s) M.setFruitESP(s) end)
        UI.toggle(espPage, "Chest ESP", "Highlight chests on the map", false, function(s) M.setChestESP(s) end)
    end

    Core.register("fruits", M)
    return M
end

return M
end)()

genv.__BF_SHOP = (function()
local RS = game:GetService("ReplicatedStorage")

local M = {}
local _commF
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = RS:FindFirstChild("Remotes")
    _commF = r and r:FindFirstChild("CommF_")
    return _commF
end

function M.buy(action, ...)
    local c = commF()
    if not c then return end
    local args = table.pack(...)
    local ok, res = pcall(function()
        return c:InvokeServer(action, table.unpack(args, 1, args.n))
    end)
    local label = args.n > 0 and tostring(args[1]) or action
    if M._core then M._core.info("Shop", action, label, "ok=" .. tostring(ok), "res=" .. tostring(res)) end
    if M._ui then
        M._ui.notify(ok and (label .. " (res " .. tostring(res) .. ")") or "Shop error")
    end
end

M.swords = {
    "Katana", "Cutlass", "Iron Mace", "Dual Katana", "Bisento", "Pipe",
    "Dual-Headed Blade", "Soul Cane", "Dark Dagger", "Twin Hooks", "Longsword",
}
M.guns = { "Slingshot", "Refined Slingshot", "Flintlock", "Musket", "Cannon" }
M.styles = {
    { "Black Leg", "BuyBlackLeg" }, { "Electro", "BuyElectro" },
    { "Fishman Karate", "BuyFishmanKarate" }, { "Superhuman", "BuySuperhuman" },
}
M.haki = { "Buso", "Ken", "Geppo", "Soru" }
M.items = { "Black Cape", "Swordsman Hat", "Tomoe Ring" }

M.sea2 = {
    swords = { "Triple Katana" },
    guns = { "Dual Flintlock", "Refined Slingshot" },
    styles = {
        { "Death Step", "BuyDeathStep" }, { "Sharkman Karate", "BuySharkmanKarate" },
        { "Electric Claw", "BuyElectricClaw" }, { "Superhuman", "BuySuperhuman" },
    },
    haki = {},
    items = { "Swan Glasses", "Ghoul Mask", "Musketeer Hat", "Zebra Cap", "Warrior Helmet", "Marine Cap", "Black Spikey Coat" },
}

M.legendary = { "Shark Saw", "Saddi", "Pole (1st Form)" }
M._legendaryWant = "Any"

M.sea3 = {
    swords = {},
    guns = {},
    styles = {
        { "Dragon Talon", "BuyDragonTalon" }, { "Godhuman", "BuyGodhuman" }, { "Sanguine Art", "BuySanguineArt" },
    },
    haki = {},
    items = { "Ghoul Mask", "Pale Scarf", "Dark Coat", "Holy Crown", "Warrior Helmet" },
}

function M.legendaryOnSale()
    local c = commF()
    if not c then return nil end
    local ok, name = pcall(function() return c:InvokeServer("LegendarySwordDealer", "1") end)
    return ok and name or nil
end
function M.buyLegendary()
    local c = commF()
    if not c then return end
    return select(2, pcall(function() return c:InvokeServer("LegendarySwordDealer", "2") end))
end

function M.setAutoLegendary(on)
    M._legendaryOn = on
    if not M._core then return end
    if on then
        M._core.schedule("shop.legendary", 4, function()
            local name = M.legendaryOnSale()
            if name and (M._legendaryWant == "Any" or name == M._legendaryWant) then
                local res = M.buyLegendary()
                if M._core then M._core.info("LegendarySword", name, "res=" .. tostring(res)) end
                if res == 1 then
                    if M._ui then M._ui.notify("Bought legendary: " .. name) end
                elseif res == 2 then
                    if M._ui then M._ui.notify("Already own: " .. name) end
                    M._legendaryOn = false
                    M._core.cancelTask("shop.legendary")
                    if M._legendaryToggle then M._legendaryToggle.Set(false) end
                end
            end
        end)
    else
        M._core.cancelTask("shop.legendary")
    end
end

M.iceCastle = Vector3.new(6062.3, 155.3, -6880.9)
M._rengokuOn = false
M._rengokuPart, M._rengokuScanAt = nil, 0

local function rengokuDetection()
    if M._rengokuPart and M._rengokuPart.Parent then return M._rengokuPart end
    local now = os.clock()
    if now - M._rengokuScanAt < 5 then return nil end
    M._rengokuScanAt = now
    local chest = workspace:FindFirstChild("RengokuChest", true)
    if not chest then return nil end
    local det = chest:FindFirstChild("Detection", true)
    M._rengokuPart = det or (chest:IsA("BasePart") and chest) or chest:FindFirstChildWhichIsA("BasePart")
    return M._rengokuPart
end

function M.setRengoku(on)
    local tp = M._core and M._core.modules.teleport
    if tp and tp.autoCancel then tp.autoCancel() end
    M._rengokuOn = on and true or false
    if not M._core then return end
    if not M._rengokuOn then
        M._core.cancelTask("shop.rengoku")
        return
    end
    local c = commF()
    if not c then if M._ui then M._ui.notify("Remote missing") end return end
    M._rengokuScanAt = 0
    M._core.schedule("shop.rengoku", 1.5, function()
        local part = rengokuDetection()
        if part then
            if tp then tp.go(part.Position + Vector3.new(0, 2, 0)) end
            task.wait(0.8)
            local ok, res = pcall(function() return c:InvokeServer("OpenRengoku") end)
            if M._core then M._core.info("OpenRengoku", "ok=" .. tostring(ok), tostring(res)) end
            if ok and res then
                if M._ui then M._ui.notify("Rengoku chest opened") end
                M._rengokuOn = false
                M._core.cancelTask("shop.rengoku")
                if M._rengokuToggle then M._rengokuToggle.Set(false) end
            end
        else
            if tp then tp.go(M.iceCastle + Vector3.new(0, 40, 0)) end
            if M._ui then M._ui.notify("Locating Rengoku chest...") end
        end
    end)
end

M._colorOn = false
M._busoStage = 0
M._boatWant = "Dinghy"
M.boats = { "Dinghy", "Sloop", "Brigade", "Lantern", "Enforcer", "Beast Hunter" }

function M.setAutoColor(on)
    M._colorOn = on and true or false
    if not M._core then return end
    if on then
        M._core.schedule("shop.colors", 10, function()
            local c = commF(); if not c then return end
            local ok, res = pcall(function() return c:InvokeServer("ColorsDealer", "2") end)
            if ok and res == 1 and M._ui then M._ui.notify("Bought Haki Color!") end
        end)
    else
        M._core.cancelTask("shop.colors")
    end
end

function M.stop()
    M._legendaryOn, M._rengokuOn, M._colorOn = false, false, false
    if M._core then
        M._core.cancelTask("shop.legendary")
        M._core.cancelTask("shop.rengoku")
        M._core.cancelTask("shop.colors")
    end
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI

    local function buildShop(page, d)
        if #d.swords > 0 then
            UI.section(page, "SWORDS")
            for _, s in ipairs(d.swords) do UI.button(page, s, "Buy this sword", function() M.buy("BuyItem", s) end) end
        end
        if #d.guns > 0 then
            UI.section(page, "GUNS")
            for _, g in ipairs(d.guns) do UI.button(page, g, "Buy this gun", function() M.buy("BuyItem", g) end) end
        end
        if #d.styles > 0 then
            UI.section(page, "FIGHTING STYLES")
            for _, st in ipairs(d.styles) do UI.button(page, st[1], "Buy this style", function() M.buy(st[2], true) end) end
        end
        if #d.haki > 0 then
            UI.section(page, "HAKI & MOVEMENT")
            for _, h in ipairs(d.haki) do UI.button(page, h, "Buy " .. h, function() M.buy("BuyHaki", h) end) end
        end
        if #d.items > 0 then
            UI.section(page, "ACCESSORIES")
            for _, it in ipairs(d.items) do UI.button(page, it, "Buy this item", function() M.buy("BuyItem", it) end) end
        end
    end

    local function buildLegendary(page)
        UI.section(page, "LEGENDARY SWORD (random dealer)")
        local want = { "Any" }
        for _, s in ipairs(M.legendary) do want[#want + 1] = s end
        UI.dropdown(page, "Legendary target", "Which sword to buy (Any = whatever is on sale)", want, function(sel) M._legendaryWant = sel end)
        UI.button(page, "Buy now (if present)", "Buy the sword on sale right now", function()
            local name = M.legendaryOnSale()
            if not name then UI.notify("Legendary dealer not available"); return end
            if M._legendaryWant ~= "Any" and name ~= M._legendaryWant then UI.notify("On sale: " .. name .. " (not your target)"); return end
            local res = M.buyLegendary()
            UI.notify(res == 1 and ("Bought: " .. name) or res == 0 and "Not enough money" or res == 2 and "Already owned" or "Gone")
        end)
        M._legendaryToggle = UI.toggle(page, "Auto Buy Legendary Sword", "Poll the random dealer and buy when it appears", false, function(s) M.setAutoLegendary(s) end)
    end

    local shopPage = UI.page("Shop")
    if shopPage then
        buildShop(UI.group(shopPage, "Sea1"), { swords = M.swords, guns = M.guns, styles = M.styles, haki = M.haki, items = M.items })
        buildShop(UI.group(shopPage, "Sea2"), M.sea2)
        buildShop(UI.group(shopPage, "Sea3"), M.sea3)

        UI.section(shopPage, "HAKI STAGES & BOATS")
        UI.button(shopPage, "Buy Observation (Ken)", "KenTalk remote", function() M.buy("KenTalk", "Buy") end)
        UI.dropdown(shopPage, "Buso stage", "Visual aura stage (0-5)", { "0", "1", "2", "3", "4", "5" }, function(s) M._busoStage = tonumber(s) or 0 end)
        UI.button(shopPage, "Apply Buso stage", "ChangeBusoStage remote", function() M.buy("ChangeBusoStage", M._busoStage) end)
        UI.dropdown(shopPage, "Boat", "Choose boat to purchase", M.boats, function(s) M._boatWant = s end)
        UI.button(shopPage, "Buy Boat", "Purchase selected boat", function() M.buy("BuyBoat", M._boatWant) end)

        local ecto = UI.group(shopPage, "Sea2")
        UI.section(ecto, "ECTOPLASM SHOP")
        UI.button(ecto, "Check Ectoplasm", "Check currency/unlock", function() M.buy("Ectoplasm", "BuyCheck", 4) end)
        UI.button(ecto, "Buy Ectoplasm Item #1", "Ectoplasm Buy 1 (e.g. Bizarre Rifle)", function() M.buy("Ectoplasm", "Buy", 1) end)
        UI.button(ecto, "Buy Ectoplasm Item #3", "Ectoplasm Buy 3 (e.g. Midnight Blade)", function() M.buy("Ectoplasm", "Buy", 3) end)

        local col = UI.group(shopPage, "Sea2,Sea3")
        UI.section(col, "HAKI COLORS (BARISTA)")
        UI.button(col, "Check Color Dealer", "See current Haki color on sale", function() M.buy("ColorsDealer", "1") end)
        UI.button(col, "Buy Haki Color", "Buy the color currently on sale", function() M.buy("ColorsDealer", "2") end)
        UI.toggle(col, "Auto Buy Haki Color", "Poll Color Dealer and buy automatically", false, function(s) M.setAutoColor(s) end)
        UI.button(col, "Activate Pure Red", "Trigger Pure Red pad (Indra)", function() M.buy("activateColor", "Pure Red") end)
        UI.button(col, "Activate Snow White", "Trigger Snow White pad (Indra)", function() M.buy("activateColor", "Snow White") end)
        UI.button(col, "Activate Winter Sky", "Trigger Winter Sky pad (Indra)", function() M.buy("activateColor", "Winter Sky") end)
    end

    local itemsPage = UI.page("Items")
    if itemsPage then
        local items1 = UI.group(itemsPage, "Sea1")
        UI.section(items1, "SABER QUEST")
        UI.button(items1, "Get Cup", "ProQuestProgress GetCup", function() M.buy("ProQuestProgress", "GetCup") end)
        UI.button(items1, "Talk Sick Man", "ProQuestProgress SickMan", function() M.buy("ProQuestProgress", "SickMan") end)
        UI.button(items1, "Talk Rich Son", "ProQuestProgress RichSon", function() M.buy("ProQuestProgress", "RichSon") end)
        UI.button(items1, "Place Relic", "ProQuestProgress PlaceRelic", function() M.buy("ProQuestProgress", "PlaceRelic") end)

        local items2 = UI.group(itemsPage, "Sea2")
        UI.section(items2, "SPECIAL SWORDS")
        M._rengokuToggle = UI.toggle(items2, "Auto Rengoku", "Go to the Ice Castle chest and open it (auto-off when done)", false, function(s) M.setRengoku(s) end)
        UI.section(items2, "BARTILO & RACES")
        UI.button(items2, "Bartilo Quest", "Check/accept BartiloQuestProgress", function() M.buy("BartiloQuestProgress", "Bartilo") end)
        UI.button(items2, "Race V2: Step 1 (Check)", "Alchemist 1", function() M.buy("Alchemist", "1") end)
        UI.button(items2, "Race V2: Step 2 (Claim)", "Alchemist 2", function() M.buy("Alchemist", "2") end)
        UI.button(items2, "Race V2: Step 3 (Buy)", "Alchemist 3", function() M.buy("Alchemist", "3") end)
        UI.button(items2, "Buy Cyborg Race", "CyborgTrainer Buy", function() M.buy("CyborgTrainer", "Buy") end)

        local items3 = UI.group(itemsPage, "Sea3")
        UI.section(items3, "CITIZEN & RAINBOW HAKI")
        UI.button(items3, "Check Citizen Quest", "CitizenQuestProgress (Musketeer Hat)", function() M.buy("CitizenQuestProgress") end)
        UI.button(items3, "Start/Claim Citizen", "CitizenQuestProgress Citizen", function() M.buy("CitizenQuestProgress", "Citizen") end)
        UI.button(items3, "Rainbow Haki (Horned Man)", "HornedMan Bet", function() M.buy("HornedMan", "Bet") end)

        UI.section(items3, "SOUL GUITAR")
        UI.button(items3, "Check Guitar Puzzle", "GuitarPuzzleProgress Check", function() M.buy("GuitarPuzzleProgress", "Check") end)
        UI.button(items3, "Finish Ghost Step", "GuitarPuzzleProgress Ghost", function() M.buy("GuitarPuzzleProgress", "Ghost", true) end)
        UI.button(items3, "Buy Soul Guitar", "soulGuitarBuy", function() M.buy("soulGuitarBuy", true) end)
        UI.button(items3, "Gravestone Event", "gravestoneEvent (2, true)", function() M.buy("gravestoneEvent", 2, true) end)

        UI.section(items3, "CURSED DUAL KATANA (CDK)")
        UI.button(items3, "CDK: Check Evil Progress", "CDKQuest Progress Evil", function() M.buy("CDKQuest", "Progress", "Evil") end)
        UI.button(items3, "CDK: Check Good Progress", "CDKQuest Progress Good", function() M.buy("CDKQuest", "Progress", "Good") end)
        UI.button(items3, "CDK: Start Evil Trial", "CDKQuest StartTrial Evil", function() M.buy("CDKQuest", "StartTrial", "Evil") end)
        UI.button(items3, "CDK: Start Good Trial", "CDKQuest StartTrial Good", function() M.buy("CDKQuest", "StartTrial", "Good") end)

        buildLegendary(UI.group(itemsPage, "Sea2,Sea3"))
    end

    Core.register("shop", M)
    return M
end

return M
end)()

genv.__BF_EVENTS = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local TPS = game:GetService("TeleportService")
local LP = Players.LocalPlayer

local M = {}
M.config = { element = "Flame" }
M._raidOn, M._inRaid, M._clearing = false, false, false
M.raidLoc = {
    Sea2 = { tube = Vector3.new(-6546.1, 310.5, -4767.7), button = Vector3.new(-6530.7, 304.8, -4798.4) },
    Sea3 = { tube = Vector3.new(-5010.1, 315.0, -2816.5), button = Vector3.new(-5010.1, 315.0, -2816.5) },
}
function M.currentRaidLoc()
    local info = M._core and M._core.modules.info
    return M.raidLoc[(info and info.sea) or "Sea2"] or M.raidLoc.Sea2
end
M.elements = {
    "Flame", "Ice", "Quake", "Dark", "Light", "Sand", "Magma", "Rumble", "Buddha", "Paw",
    "Gravity", "Dough", "Shadow", "Venom", "Control", "Spirit", "Bomb", "Spike", "Blizzard", "Phoenix",
}

function M._status(_) end
local fireprompt = fireproximityprompt or function() end
local fireclick = fireclickdetector or function() end
local firetouch = firetouchinterest or function() end
local _remotes, _commF, _spiritTree, _raidsEvent, _hintRF
local function getRemotes()
    if _remotes and _remotes.Parent then return _remotes end
    _remotes = RS:FindFirstChild("Remotes")
    return _remotes
end
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = getRemotes(); _commF = r and r:FindFirstChild("CommF_")
    return _commF
end
local function spiritTree()
    if _spiritTree and _spiritTree.Parent then return _spiritTree end
    local r = getRemotes(); _spiritTree = r and r:FindFirstChild("SpiritTree")
    return _spiritTree
end
local function raidsEvent()
    if _raidsEvent and _raidsEvent.Parent then return _raidsEvent end
    local r = getRemotes(); _raidsEvent = r and r:FindFirstChild("Raids")
    return _raidsEvent
end
local function hintRF()
    if _hintRF and _hintRF.Parent then return _hintRF end
    local mods = RS:FindFirstChild("Modules"); local n = mods and mods:FindFirstChild("Net")
    _hintRF = n and n:FindFirstChild("RF/RequestNextRaidHint")
    return _hintRF
end
local function hrp() local ch = LP.Character; return ch and ch:FindFirstChild("HumanoidRootPart") end

function M.raidHint()
    local rf = hintRF(); if not rf then return end
    local ok, res = pcall(function() return rf:InvokeServer() end)
    return ok and type(res) == "table" and res or nil
end
local function isChip(t)
    return t:IsA("Tool") and (t.Name:find("Microchip") or tostring(t:GetAttribute("OriginalName") or ""):find("Microchip"))
end
local function chipTool()
    for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
        if pool then for _, t in ipairs(pool:GetChildren()) do if isChip(t) then return t end end end
    end
end
local function chipEquipped()
    local ch = LP.Character
    if ch then for _, t in ipairs(ch:GetChildren()) do if isChip(t) then return true end end end
    return false
end
local function equipChip()
    if chipEquipped() then return true end
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local chip = chipTool()
    if not (hum and chip) then return false end
    for _ = 1, 4 do
        pcall(function() hum:EquipTool(chip) end)
        if not chipEquipped() then pcall(function() chip.Parent = ch end) end
        task.wait(0.15)
        if chipEquipped() then return true end
    end
    return chipEquipped()
end
local function nearbyParts(pos, radius)
    local ok, parts = pcall(function()
        return workspace:GetPartBoundsInRadius(pos, radius)
    end)
    if ok and type(parts) == "table" then return parts end
    return nil
end
local function firePromptsNear(pos, radius)
    radius = radius or 30
    local n, seen = 0, {}
    local parts = nearbyParts(pos, radius)
    if parts then
        for i = 1, #parts do
            local part = parts[i]
            for _, d in ipairs(part:GetDescendants()) do
                if d:IsA("ProximityPrompt") and not seen[d] then
                    seen[d] = true
                    pcall(fireprompt, d); n = n + 1
                end
            end
        end
        return n
    end
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("ProximityPrompt") then
            local part = d.Parent
            local pp = part and part:IsA("BasePart") and part.Position
            if pp and (pp - pos).Magnitude <= radius then pcall(fireprompt, d); n = n + 1 end
        end
    end
    return n
end
local _raidTrigCache, _raidTrigPos
local function triggerAround(pos, radius)
    radius = radius or 30
    local h = hrp()
    local n = 0
    local list = (_raidTrigPos and (_raidTrigPos - pos).Magnitude < 5 and _raidTrigCache) or nil
    if list then
        local valid = true
        for i = 1, #list do if not list[i].d.Parent then valid = false; break end end
        if not valid then list = nil end
    end
    if not list then
        list = {}
        local seen = {}
        local parts = nearbyParts(pos, radius)
        if parts then
            for i = 1, #parts do
                local part = parts[i]
                for _, d in ipairs(part:GetDescendants()) do
                    if not seen[d] and (d:IsA("ProximityPrompt") or d:IsA("ClickDetector") or d:IsA("TouchTransmitter")) then
                        seen[d] = true
                        list[#list + 1] = { d = d, part = part }
                    end
                end
            end
        else
            for _, d in ipairs(workspace:GetDescendants()) do
                if d:IsA("ProximityPrompt") or d:IsA("ClickDetector") or d:IsA("TouchTransmitter") then
                    local part = d:FindFirstAncestorWhichIsA("BasePart") or (d.Parent and d.Parent:IsA("BasePart") and d.Parent)
                    if part and (part.Position - pos).Magnitude <= radius then
                        list[#list + 1] = { d = d, part = part }
                    end
                end
            end
        end
        if #list > 0 then _raidTrigCache, _raidTrigPos = list, pos end
    end
    for i = 1, #list do
        local d, part = list[i].d, list[i].part
        if d.Parent and part.Parent then
            if d:IsA("ProximityPrompt") then pcall(fireprompt, d)
            elseif d:IsA("ClickDetector") then pcall(fireclick, d)
            elseif d:IsA("TouchTransmitter") and h then
                pcall(firetouch, part, h, 0); task.wait(0.05); pcall(firetouch, part, h, 1)
            end
            n = n + 1
        end
    end
    return n
end
function M.raidCheck()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("RaidsNpc", "Check") end)
    if M._core then M._core.info("RaidsNpc Check", "ok=" .. tostring(ok), tostring(v)) end
    return ok and v
end
function M.buyChip()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("RaidsNpc", "Select", M.config.element) end)
    if M._core then M._core.info("RaidsNpc Select", M.config.element, "ok=" .. tostring(ok), tostring(v)) end
    return v
end

local function setClearing(on)
    if M._clearing == on then return end
    M._clearing = on
    local combat = M._core and M._core.modules.combat
    local farm = M._core and M._core.modules.farm
    if combat then combat.setAura(on) end
    if farm then farm.setNearestFarm(on) end
end

function M.setAutoRaid(on)
    local tp0 = M._core and M._core.modules.teleport
    if tp0 and tp0.autoCancel then tp0.autoCancel() end
    M._raidOn = on and true or false
    M._raidGen = (M._raidGen or 0) + 1
    if M._ui and M._ui.setStatus then
        M._ui.setStatus(M._raidOn and ("RAID: " .. M.config.element:upper()) or "IDLE", M._raidOn)
    end
    if not M._raidOn then
        M._raidClearInit = false
        local combat = M._core and M._core.modules.combat
        if combat then combat.setAura(false) end
        setClearing(false); return
    end
    if not M._core then return end
    local gen = M._raidGen
    M._core.spawn(function()
        local tp = M._core.modules.teleport
        while M._raidOn and M._raidGen == gen do
            if M._inRaid then
                if M._clearing then setClearing(false) end
                local combat = M._core.modules.combat
                if not M._raidClearInit then
                    M._raidClearInit = true
                    if combat and combat.setupHitId then combat.setupHitId() end
                    if combat then combat.setAura(true) end
                end
                local target = combat and combat.nearestAny(1e9)
                if target and combat then
                    local part = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
                    local h = hrp()
                    if part and h and (part.Position - h.Position).Magnitude > 60 and tp then
                        tp.go(part.Position + Vector3.new(0, 12, 0))
                    end
                    combat.attackOnce(target)
                    M._status("Raid: clearing")
                else
                    M._status("Raid: waiting for next wave")
                end
                task.wait(0.35)
            else
                if M._clearing then setClearing(false) end
                if not chipTool() then M.buyChip(); task.wait(0.8) end
                local eq = equipChip()
                if not eq then
                    M._status("Raid: no Microchip — buy/hold one")
                    if M._core then M._core.warn("auto raid: chip not equipped (found=" .. tostring(chipTool() ~= nil) .. ")") end
                    task.wait(1.5)
                else
                    local loc = M.currentRaidLoc()
                    if tp then tp.go(loc.tube + Vector3.new(0, 3, 0)) end
                    task.wait(1.6)
                    equipChip()
                    local n = triggerAround(loc.button, 60)
                    M._status(("Raid: pressing button... chip=%s fired=%d"):format(tostring(chipEquipped()), n))
                    if M._core then M._core.info("auto raid", "tube button", "chip=" .. tostring(chipEquipped()), "n=" .. n) end
                    task.wait(2.5)
                end
            end
        end
    end)
    if M._core then M._core.info("auto raid", "ON " .. M.config.element) end
end

function M.teleportEvent()
    local st = spiritTree()
    if not st then if M._ui then M._ui.notify("Event remote missing") end return end
    local ok = pcall(function() return st:InvokeServer("TeleportToEvent") end)
    if M._ui then M._ui.notify(ok and "Teleporting to event..." or "No active event") end
end
M.ELITE_NAMES = { "Diablo", "Deandre", "Urban" }
M.ELITE_SET = { diablo = true, deandre = true, urban = true }
M._eliteOn = false
M._eliteQuestActive = false
M._eliteStopping = false

local function hasEliteQuest()
    local ok, active = pcall(function()
        local pg = LP:FindFirstChild("PlayerGui")
        local main = pg and pg:FindFirstChild("Main")
        local q = main and main:FindFirstChild("Quest")
        if not (q and q.Visible) then return false end
        local cont = q:FindFirstChild("Container")
        local qTitle = cont and cont:FindFirstChild("QuestTitle")
        local lbl = qTitle and qTitle:FindFirstChild("Title")
        local txt = lbl and tostring(lbl.Text):lower() or ""
        return txt:find("diablo", 1, true) ~= nil
            or txt:find("deandre", 1, true) ~= nil
            or txt:find("urban", 1, true) ~= nil
    end)
    return ok and active or false
end

local function abandonEliteQuest()
    local shouldAbandon = M._eliteQuestActive or hasEliteQuest()
    M._eliteQuestActive = false
    if not shouldAbandon then return false end
    local c = commF()
    if not c then return false end
    local ok, res = pcall(function() return c:InvokeServer("AbandonQuest") end)
    if M._core then M._core.info("AbandonQuest (Elite)", "ok=" .. tostring(ok), tostring(res)) end
    return ok
end

local function finishElite(reason, flipToggle)
    if M._eliteStopping then return end
    M._eliteStopping = true
    M._eliteOn = false
    if M._core then M._core.cancelTask("events.elite") end
    local tp = M._core and M._core.modules.teleport
    if tp and tp.cancel then tp.cancel() end
    abandonEliteQuest()
    if flipToggle and M._eliteToggle and M._eliteToggle.Get() then
        M._eliteToggle.Set(false)
    end
    if reason and M._ui then M._ui.notify(reason) end
    M._eliteStopping = false
end

function M.findElite()
    if M._core and M._core.getEnemies then
        local entries = M._core.getEnemies()
        for i = 1, #entries do
            local e = entries[i]
            if M.ELITE_SET[e.nameLower] then
                local hum, part = M._core.enemyParts(e)
                if hum and hum.Health > 0 and part then return e.model, part, true end
            end
        end
    else
        local folder = workspace:FindFirstChild("Enemies")
        if folder then
            for _, m in ipairs(folder:GetChildren()) do
                if M.ELITE_SET[m.Name:lower()] then
                    local hum = m:FindFirstChildOfClass("Humanoid")
                    local part = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart
                    if hum and hum.Health > 0 and part then return m, part, true end
                end
            end
        end
    end
    for _, name in ipairs(M.ELITE_NAMES) do
        local m = RS:FindFirstChild(name)
        if m then
            local part = m:FindFirstChild("HumanoidRootPart") or (m:IsA("Model") and m.PrimaryPart or nil)
            return m, part, false
        end
    end
    return nil, nil, false
end

function M.setAutoElite(on)
    if not M._core then M._eliteOn = on and true or false; return end
    if not on then
        if M._eliteOn or M._eliteQuestActive then
            finishElite("Elite Hunter stopped — quest abandoned", false)
        else
            M._eliteOn = false
            M._core.cancelTask("events.elite")
        end
        return
    end
    if M._eliteOn then return end
    local tp0 = M._core.modules.teleport
    if tp0 and tp0.autoCancel then tp0.autoCancel() end
    M._eliteOn = true
    M._eliteQuestActive = false

    local combat0 = M._core.modules.combat
    if combat0 and combat0.setupHitId then combat0.setupHitId() end

    if not hasEliteQuest() then
        local c = commF()
        if c then
            local ok = pcall(function() return c:InvokeServer("EliteHunter") end)
            if ok and hasEliteQuest() then M._eliteQuestActive = true end
        end
    else
        M._eliteQuestActive = true
    end

    local sawElite = false
    local missingSince = nil
    local lastClaim = os.clock()
    M._core.schedule("events.elite", 0.25, function()
        if not M._eliteOn then M._core.cancelTask("events.elite"); return end
        local h = hrp()
        local tp = M._core.modules.teleport
        local combat = M._core.modules.combat
        local farm = M._core.modules.farm
        if not h then return end

        local target, part, inWorld = M.findElite()
        if not target then
            local now = os.clock()
            if not missingSince then missingSince = now end
            local grace = sawElite and 1.5 or 2.5
            if (now - missingSince) >= grace then
                finishElite(sawElite and "Elite defeated/lost — stopped & abandoned quest" or "No Elite spawned — stopped & abandoned quest", true)
            end
            return
        end

        sawElite = true
        missingSince = nil
        if not part then return end

        if not hasEliteQuest() then
            local now = os.clock()
            if now - lastClaim >= 3 then
                lastClaim = now
                local c = commF()
                if c then
                    local ok = pcall(function() return c:InvokeServer("EliteHunter") end)
                    if ok and hasEliteQuest() then M._eliteQuestActive = true end
                end
            end
        end

        local offsetY = (farm and farm.config and farm.config.heightOffset) or 14
        local dest = part.Position + Vector3.new(0, offsetY, 0)
        if tp and (h.Position - dest).Magnitude > 22 then
            tp.go(dest)
        end
        if inWorld and combat and (h.Position - part.Position).Magnitude <= 120 then
            if farm and farm.equipWeapon then farm.equipWeapon(farm.config.equipType) end
            combat.attackOnce(target)
        end
    end)
end

function M.eliteHunter()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("EliteHunter") end)
    if M._core then M._core.info("EliteHunter", "ok=" .. tostring(ok), tostring(v)) end
    if M._ui then M._ui.notify(ok and ("Elite Hunter: " .. tostring(v or "claimed")) or "Elite Hunter error") end
end
function M.eliteProgress()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("EliteHunter", "Progress") end)
    if M._ui then M._ui.notify(ok and ("Elite progress: " .. tostring(v)) or "Elite Hunter error") end
end
M._bonesOn = false
function M.setAutoBones(on)
    M._bonesOn = on and true or false
    if not M._core then return end
    if on then
        M._core.schedule("events.bones", 2.5, function()
            local c = commF(); if not c then return end
            pcall(function() return c:InvokeServer("Bones", "Buy", 1, 1) end)
        end)
    else
        M._core.cancelTask("events.bones")
    end
end
function M.rollBonesOnce()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("Bones", "Buy", 1, 1) end)
    if M._ui then M._ui.notify(ok and ("Bones roll: " .. tostring(v)) or "Bones error") end
end
function M.checkBones()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("Bones", "Check") end)
    if M._ui then M._ui.notify(ok and ("Bones: " .. tostring(v)) or "Bones error") end
end
function M.leviathanInfo()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("InfoLeviathan", "1") end)
    if M._ui then M._ui.notify(ok and ("Leviathan: " .. tostring(v)) or "Leviathan error") end
end
function M.sweetChalice()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("SweetChaliceNpc") end)
    if M._ui then M._ui.notify(ok and ("Sweet Chalice: " .. tostring(v)) or "Sweet Chalice error") end
end
function M.cakeKills()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("CakeScientist", "Check") end)
    if M._ui then M._ui.notify(ok and ("Cake kills: " .. tostring(v)) or "CakeScientist error") end
end
function M.playerHunter()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("PlayerHunter") end)
    if M._ui then M._ui.notify(ok and ("Player Hunter: " .. tostring(v)) or "Player Hunter error") end
end
function M.leviathanGate()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("OpenLeviathanGate") end)
    if M._core then M._core.info("OpenLeviathanGate", "ok=" .. tostring(ok), tostring(v)) end
    if M._ui then M._ui.notify(ok and v and "Leviathan gate opened" or "Leviathan unavailable") end
end
function M.serverHop()
    if M._ui then M._ui.notify("Server hopping...") end
    pcall(function() TPS:Teleport(game.PlaceId, LP) end)
end
function M.pullLevers()
    local h = hrp(); if not h then return end
    local n = firePromptsNear(h.Position, 60)
    if M._ui then M._ui.notify(n .. " prompt(s) fired nearby") end
end

function M.stop()
    M._raidOn, M._raidClearInit, M._bonesOn = false, false, false
    if M._core then M._core.cancelTask("events.bones") end
    if M._eliteOn or M._eliteQuestActive then
        finishElite(nil, false)
    elseif M._core then
        M._core.cancelTask("events.elite")
    end
    local combat = M._core and M._core.modules.combat
    if combat then combat.setAura(false) end
    setClearing(false)
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI

    local ev = raidsEvent()
    if ev then
        Core.track(ev.OnClientEvent:Connect(function(kind)
            if kind == "StartTimer" then M._inRaid = true; M._raidClearInit = false; Core.info("raid started")
            elseif kind == "Finished" then
                M._inRaid, M._raidClearInit = false, false
                local combat = M._core and M._core.modules.combat
                if combat then combat.setAura(false) end
                setClearing(false); Core.info("raid finished")
            end
        end))
    end

    local raidPage = UI.page("Raid")
    if raidPage then
        local raidGroup = UI.group(raidPage, "Sea2,Sea3")
        UI.section(raidGroup, "AUTO RAID")
        UI.dropdown(raidGroup, "Raid element", "Microchip element (your fruit to awaken)", M.elements, function(s) M.config.element = s end)
        UI.toggle(raidGroup, "Auto Raid", "Buy chip, start the raid, then clear all waves", false, function(s) M.setAutoRaid(s) end)
        UI.button(raidGroup, "Check raid status", "Query the raid NPC", function() local v = M.raidCheck(); if M._ui then M._ui.notify("Raid check: " .. tostring(v)) end end)
        local statFrame = UI.section(raidGroup, "Raid: idle")
        M._statusLbl = statFrame and statFrame:FindFirstChildWhichIsA("TextLabel")
        function M._status(t) if M._statusLbl then M._statusLbl.Text = t end end
    end

    local otherPage = UI.page("Farm Other")
    if otherPage then
        UI.section(otherPage, "ELITE HUNTER")
        M._eliteToggle = UI.toggle(otherPage, "Auto Elite Hunter", "Get quest & kill Elite; auto-stop tween & abandon quest when done/lost", false, function(s) M.setAutoElite(s) end)
        UI.button(otherPage, "Claim Elite Hunter", "Trigger the elite hunter reward/quest", function() M.eliteHunter() end)
        UI.button(otherPage, "Elite progress", "Show elite hunter progress (30 = Yama)", function() M.eliteProgress() end)

        UI.section(otherPage, "BONES & GACHA")
        UI.toggle(otherPage, "Auto Roll Bones", "Roll Death King gacha every 2.5s", false, function(s) M.setAutoBones(s) end)
        UI.button(otherPage, "Roll Bones Once", "Bones Buy (1, 1)", function() M.rollBonesOnce() end)
        UI.button(otherPage, "Check Bones", "Bones Check", function() M.checkBones() end)

        UI.section(otherPage, "PLAYER HUNTER")
        UI.button(otherPage, "Take Player Hunter Quest", "Request target from PlayerHunter NPC", function() M.playerHunter() end)
    end

    local page = UI.page("Sea Event")
    if page then
        UI.section(page, "SEA EVENTS")
        UI.button(page, "Teleport to event", "Go to the active sea event", function() M.teleportEvent() end)
        UI.button(page, "Pull nearby levers / prompts", "Fire ProximityPrompts within 60 studs", function() M.pullLevers() end)
        UI.button(page, "Server hop", "Rejoin the game (find another server)", function() M.serverHop() end)

        local endGroup = UI.group(page, "Sea2,Sea3")
        UI.section(endGroup, "LEVIATHAN")
        UI.button(endGroup, "Open Leviathan gate", "Open the leviathan gate (if active)", function() M.leviathanGate() end)
        UI.button(endGroup, "Check Leviathan info", "Query InfoLeviathan status", function() M.leviathanInfo() end)

        local doughGroup = UI.group(page, "Sea3")
        UI.section(doughGroup, "DOUGH KING / SWEET CHALICE")
        UI.button(doughGroup, "Craft Sweet Chalice", "SweetChaliceNpc remote", function() M.sweetChalice() end)
        UI.button(doughGroup, "Check Cake Prince kills", "CakeScientist Check", function() M.cakeKills() end)
    end

    Core.register("events", M)
    return M
end

return M
end)()

genv.__BF_EXTRAS = (function()
local RS = game:GetService("ReplicatedStorage")

local M = {}
local _commF
local function commF()
    if _commF and _commF.Parent then return _commF end
    local r = RS:FindFirstChild("Remotes")
    _commF = r and r:FindFirstChild("CommF_")
    return _commF
end
local function call(action, ...)
    local c = commF(); if not c then return end
    local args = table.pack(...)
    local ok, res = pcall(function() return c:InvokeServer(action, table.unpack(args, 1, args.n)) end)
    if M._core then M._core.info("Extras", action, "ok=" .. tostring(ok), tostring(res)) end
    return ok, res
end

local function farmBoss(name)
    local farm = M._core and M._core.modules.farm
    if not farm then return false end
    for _, list in ipairs({ farm.bosses3 or {}, farm.bosses2 or {}, farm.bosses or {} }) do
        for _, b in ipairs(list) do
            if b.name == name then farm.selectedBoss = b; farm.setBossFarm(true); return true end
        end
    end
    return false
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI
    local raidPage = UI.page("Raid")
    if raidPage then
        local rg = UI.group(raidPage, "Sea3")
        UI.section(rg, "RACE V4")
        UI.button(rg, "Check V4 progress", "Show your Race V4 progress", function()
            local ok, v = call("RaceV4Progress", "Check")
            UI.notify(ok and ("V4 progress: " .. tostring(v)) or "Race remote error")
        end)
        UI.button(rg, "V4 trial teleport", "Teleport to your Race V4 trial", function() call("RaceV4Progress", "Teleport") end)
        UI.button(rg, "Upgrade / Awaken race", "Buy the next race upgrade (V2/V3)", function()
            call("UpgradeRace", "Buy", 2); UI.notify("Race upgrade requested")
        end)
        UI.button(rg, "Reroll race", "Reroll your race (needs a reroll item)", function()
            call("RerollRace"); UI.notify("Race reroll requested")
        end)
    end

    local seaPage = UI.page("Sea Event")
    if seaPage then
        local sg = UI.group(seaPage, "Sea3")
        UI.section(sg, "SPECIAL BOSSES")
        UI.button(sg, "Spawn Cake Prince", "Summon the Cake Prince boss", function()
            local ok = call("CakePrinceSpawner", true)
            UI.notify(ok and "Cake Prince summoned" or "Cake Prince error")
        end)
        UI.toggle(sg, "Auto Cake Prince", "Summon Cake Prince then farm it", false, function(s)
            local tp = Core.modules.teleport
            if tp and tp.autoCancel then tp.autoCancel() end
            if s then call("CakePrinceSpawner", true); task.wait(0.5); if not farmBoss("Cake Prince") then UI.notify("Cake Prince not in boss list") end
            else local farm = Core.modules.farm; if farm then farm.setBossFarm(false) end end
        end)
        UI.button(sg, "Talk to Indra", "Trigger rip_indra (raid boss)", function()
            call("IndraTalk"); UI.notify("Indra triggered")
        end)
        UI.toggle(sg, "Auto Rip Indra", "Talk to Indra then farm rip_indra", false, function(s)
            local tp = Core.modules.teleport
            if tp and tp.autoCancel then tp.autoCancel() end
            if s then call("IndraTalk"); task.wait(0.5); if not farmBoss("rip_indra") then UI.notify("rip_indra not in boss list") end
            else local farm = Core.modules.farm; if farm then farm.setBossFarm(false) end end
        end)
    end

    Core.register("extras", M)
    return M
end

return M
end)()

genv.__BF_INFO = (function()
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

local M = {}
M.VERSION = "1.0.0"
M._start = os.clock()
M.sea = "Sea1"

local function dataVal(name)
    local ok, v = pcall(function() return LP.Data[name].Value end)
    return ok and v or nil
end

local function equipped(tip)
    for _, pool in ipairs({ LP.Character, LP:FindFirstChild("Backpack") }) do
        if pool then
            for _, t in ipairs(pool:GetChildren()) do
                if t:IsA("Tool") and t.ToolTip == tip then return t.Name end
            end
        end
    end
    return "-"
end

local function comma(n)
    if type(n) ~= "number" then return tostring(n) end
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function uptime()
    local s = math.floor(os.clock() - M._start)
    return ("%02d:%02d:%02d"):format(math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60)
end

local function executorName()
    local ok, name, ver = pcall(function() return identifyexecutor() end)
    if ok and name then return (ver and ver ~= "") and (tostring(name) .. " " .. tostring(ver)) or tostring(name) end
    local ok2, n2 = pcall(function() return getexecutorname() end)
    if ok2 and n2 then return tostring(n2) end
    return "Unknown"
end

function M.init(Core, UI)
    M._core, M._ui = Core, UI
    local page = UI.page("Home")
    local v = {}

    UI.section(page, "SCRIPT")
    local sg = UI.statGrid(page)
    v.sea = UI.stat(sg, "Sea")
    v.version = UI.stat(sg, "Version")
    v.executor = UI.stat(sg, "Executor")
    v.uptime = UI.stat(sg, "Uptime")

    UI.section(page, "PLAYER")
    local pg = UI.statGrid(page)
    v.level = UI.stat(pg, "Level")
    v.beli = UI.stat(pg, "Beli")
    v.frag = UI.stat(pg, "Fragments")
    v.race = UI.stat(pg, "Race")

    UI.section(page, "LOADOUT")
    local lg = UI.statGrid(page)
    v.fruit = UI.stat(lg, "Fruit")
    v.sword = UI.stat(lg, "Sword")
    v.gun = UI.stat(lg, "Gun")
    v.melee = UI.stat(lg, "Melee")

    UI.section(page, "ELITE HUNTER")
    local eg = UI.statGrid(page)
    v.eliteStatus = UI.stat(eg, "Status")
    v.eliteBoss = UI.stat(eg, "Active Boss")
    v.eliteKilled = UI.stat(eg, "Killed")

    v.version.Text = M.VERSION
    v.executor.Text = executorName()

    M._running = true
    local realmMod, _commF
    local lastSeaCheck, lastEliteProg = 0, -10
    local prev = {}
    local function setText(lbl, key, val)
        if prev[key] ~= val then prev[key] = val; lbl.Text = val end
    end
    local function eliteInfo()
        local ev = Core.modules.events
        if ev and ev.findElite then
            local model = ev.findElite()
            if model then return "SPAWNED", model.Name, true end
        else
            for _, name in ipairs({ "Diablo", "Deandre", "Urban" }) do
                if RS:FindFirstChild(name) then return "SPAWNED", name, true end
            end
        end
        return "Not Spawned", "-", false
    end
    local function eliteProgressText()
        if not (_commF and _commF.Parent) then
            local r = RS:FindFirstChild("Remotes")
            _commF = r and r:FindFirstChild("CommF_")
        end
        if not _commF then return "-" end
        local ok, res = pcall(function() return _commF:InvokeServer("EliteHunter", "Progress") end)
        if not ok or res == nil then return "-" end
        if type(res) == "number" then return tostring(res) .. " / 30" end
        local s = tostring(res)
        local n = s:match("(%d+)")
        return n and (n .. " / 30") or s
    end
    Core.schedule("info.poll", 1, function()
        if not M._running then Core.cancelTask("info.poll"); return end
        local now = os.clock()
        if now - lastSeaCheck >= 5 then
            lastSeaCheck = now
            if not realmMod then
                local okR, mod = pcall(function() return require(RS.Util.Realm) end)
                if okR then realmMod = mod end
            end
            if realmMod then
                local ok, sea = pcall(function() return realmMod.getCurrentSeaAsync() end)
                if ok and sea and sea ~= M.sea then M.sea = sea; UI.setSea(sea) end
            end
        end
        if UI.gui and UI.gui.Enabled and (not UI.root or UI.root.Visible) and page.Visible then
            setText(v.sea, "sea", M.sea)
            setText(v.uptime, "uptime", uptime())
            setText(v.level, "level", tostring(dataVal("Level") or "?"))
            setText(v.beli, "beli", comma(dataVal("Beli") or 0))
            setText(v.frag, "frag", comma(dataVal("Fragments") or 0))
            setText(v.race, "race", tostring(dataVal("Race") or "?"))
            setText(v.fruit, "fruit", tostring(dataVal("DevilFruit") or "None"))
            setText(v.sword, "sword", equipped("Sword"))
            setText(v.gun, "gun", equipped("Gun"))
            setText(v.melee, "melee", equipped("Melee"))

            local eState, eBoss, eOn = eliteInfo()
            setText(v.eliteStatus, "eliteStatus", eState)
            v.eliteStatus.TextColor3 = eOn and Color3.fromRGB(34, 197, 94) or Color3.fromRGB(182, 182, 194)
            setText(v.eliteBoss, "eliteBoss", eBoss)
            if now - lastEliteProg >= 10 then
                lastEliteProg = now
                setText(v.eliteKilled, "eliteKilled", eliteProgressText())
            end
        end
    end)

    Core.register("info", M)
    return M
end

function M.stop() M._running = false end

return M
end)()

local genv = (getgenv and getgenv()) or _G

if genv.BF then genv.BF.unload() end

local Core = genv.__BF_CORE or require(script.Parent.core)
genv.BF = Core

Core.configure({ verbose = false })
Core.info("core loaded")

local UI = genv.__BF_UI or require(script.Parent.ui)
Core.register("ui", UI)
UI.build(Core)
local TABS = {
    { "Home",       "Account, elite status and script info" },
    { "Farm",       "Unified auto farm, quests, boss, material, bones, stats" },
    { "Farm Other", "Elite hunter and special side farms" },
    { "Combat",     "Fast attack, kill aura and auto skills" },
    { "PvP",        "Player combat, aimbot and auto bounty" },
    { "Fruits",     "Grab, store, dealer, gacha and awakening" },
    { "Raid",       "Auto raid and Race V4 trials" },
    { "Sea Event",  "Sea events, leviathan and raid bosses" },
    { "ESP",        "Player, fruit and chest visuals" },
    { "Travel",     "Islands, bosses, sea travel and waypoints" },
    { "Items",      "Get special swords, legendary and item quests" },
    { "Shop",       "Swords, guns, styles, haki and accessories" },
    { "Settings",   "Mobility, haki, tween, config and logs" },
}
for _, t in ipairs(TABS) do UI.addTab(t[1], t[2], t[3]) end

local Teleport = genv.__BF_TELEPORT or require(script.Parent.teleport)
Teleport.init(Core, UI)
local Combat = genv.__BF_COMBAT or require(script.Parent.combat)
Combat.init(Core, UI)
local Farm = genv.__BF_FARM or require(script.Parent.farm)
Farm.init(Core, UI)
local Player = genv.__BF_PLAYER or require(script.Parent.player)
Player.init(Core, UI)
local Fruits = genv.__BF_FRUITS or require(script.Parent.fruits)
Fruits.init(Core, UI)
local Shop = genv.__BF_SHOP or require(script.Parent.shop)
Shop.init(Core, UI)
local Events = genv.__BF_EVENTS or require(script.Parent.events)
Events.init(Core, UI)
local Extras = genv.__BF_EXTRAS or require(script.Parent.extras)
Extras.init(Core, UI)
local Info = genv.__BF_INFO or require(script.Parent.info)
Info.init(Core, UI)

do
    local page = UI.page("Settings")
    UI.section(page, "CONFIG")
    local nameBox = UI.textbox(page, "Config name...", nil, { noSave = true })
    UI.button(page, "Save config", "Save current settings under this name", function()
        local n = (nameBox.Text ~= "" and nameBox.Text) or "default"
        UI.notify(Core.saveNamedConfig(n) and ("Saved: " .. n) or "Save failed (executor?)")
    end)
    local saved = Core.listConfigs()
    if #saved == 0 then saved = { "(type name above)" } end
    local dd = UI.dropdown(page, "Saved", "Existing configs (auto-loads last)", saved, function(_) end, { noSave = true })
    UI.button(page, "Load config", "Load name in box, else selected", function()
        local n = (nameBox.Text ~= "" and nameBox.Text) or dd.Get()
        UI.notify(Core.loadNamedConfig(n) and ("Loaded: " .. n) or "Not found: " .. tostring(n))
    end)

    UI.section(page, "LOGS")
    local out
    UI.button(page, "Refresh logs", "Reload the log buffer", function() out.Text = Core.dumpLogs() end)
    UI.button(page, "Clear logs", "Empty the log buffer", function() Core.logs = {}; out.Text = "" end)
    out = UI.output(page)
    out.Text = Core.dumpLogs()
end

if Core.loadLastConfig() then Core.info("last config restored") end
if UI.flushDefaults then UI.flushDefaults() end
Core._configReady = true

Core.info("all modules loaded")
return Core
