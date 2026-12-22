-- Info: status tab (executor, sea, player, logs).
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
