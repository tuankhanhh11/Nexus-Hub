-- Player: ESP, mobility (NoClip / Walk on Water / Speed / Jump), Haki keep-on, Anti-AFK.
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

    -- Reuse shared character parts list from Core (eliminates duplicate Descendant listeners).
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

    -- RenderStepped runs after the game's own controller; only connected when speed or jump is active.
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
            -- Pause the platform while farming (including bone farm): Sea 3 submerged islands are underwater.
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
