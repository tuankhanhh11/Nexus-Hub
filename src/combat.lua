-- Combat: auto-attack, kill aura, aimbot, bounty hunt.
-- Hits = RegisterAttack + RegisterHit, both need a server-validated hitId (see installCapture).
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
-- A fishing rod hijacks the RegisterAttack hook, so hits never land: unequip it before attacking.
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

-- Steal a valid hitId from the game's own RegisterHit call. A forged id is rejected on fresh
-- accounts, so we hook __namecall and read the real one the client sends.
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
    -- Fast spatial query first to avoid scanning the full workspace tree in normal combat.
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
