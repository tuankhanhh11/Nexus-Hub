-- Teleport: CFrame-tween fly, island/boss lists per sea, waypoints, auto sea travel.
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
    -- Skip recreating tween if already flying to virtually the same point
    if M._tween and M._tweenTarget and (M._tweenTarget - pos).Magnitude < 4 then
        return M._tween
    end
    local speed = math.max(M.config.speed, 1)
    local t = math.clamp(dist / speed, 0.05, 90)
    if M._tweenConn then pcall(function() M._tweenConn:Disconnect() end); M._tweenConn = nil end
    if M._tween then pcall(function() M._tween:Cancel() end); M._tween = nil end
    ensureFlyBV(hrp)
    M._tweenTarget = pos
    -- Preserve horizontal facing direction cleanly while moving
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

    -- Shared character part cache from Core (no duplicate Descendant listeners) + lazy Stepped noclip during tween.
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
