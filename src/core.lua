-- Core: config, in-memory logs, and lifecycle (connections/threads/modules) cleaned up on unload.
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

-- Keyed scheduler: guarantees at most one loop per key, catches errors, and prevents catch-up bursts.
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

-- Shared character BasePart cache (replaces duplicate CharacterAdded/Descendant listeners across modules).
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

-- Shared event-driven Enemies cache (avoids repeated GetChildren/FindFirstChild/lower() in hot loops).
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
    -- Two-pass deterministic load: restore all value settings (Pass 1) before toggles/actions (Pass 2).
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
