-- Fruits: devil-fruit finder/teleport + gacha rolls.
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
    -- Event-driven tracking avoids GetChildren() + table churn every 0.5s.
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
        -- Prune destroyed entries in-place instead of allocating a new table on every call.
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
