-- Events: raid automation + sea events (Sea 2 / Sea 3).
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
function M.eliteHunter()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("EliteHunter") end)
    if M._core then M._core.info("EliteHunter", "ok=" .. tostring(ok), tostring(v)) end
    if M._ui then M._ui.notify(ok and "Elite Hunter claimed" or "Elite Hunter error") end
end
function M.eliteProgress()
    local c = commF(); if not c then return end
    local ok, v = pcall(function() return c:InvokeServer("EliteHunter", "Progress") end)
    if M._ui then M._ui.notify(ok and ("Elite progress: " .. tostring(v)) or "Elite Hunter error") end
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
    M._raidOn, M._raidClearInit = false, false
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

    local page = UI.page("Sea Event")
    if page then
        UI.section(page, "SEA EVENTS")
        UI.button(page, "Teleport to event", "Go to the active sea event", function() M.teleportEvent() end)
        UI.button(page, "Pull nearby levers / prompts", "Fire ProximityPrompts within 60 studs", function() M.pullLevers() end)
        UI.button(page, "Server hop", "Rejoin the game (find another server)", function() M.serverHop() end)

        local endGroup = UI.group(page, "Sea2,Sea3")
        UI.section(endGroup, "ELITE HUNTER")
        UI.button(endGroup, "Claim Elite Hunter", "Trigger the elite hunter reward/quest", function() M.eliteHunter() end)
        UI.button(endGroup, "Elite progress", "Show elite hunter progress", function() M.eliteProgress() end)

        UI.section(endGroup, "LEVIATHAN")
        UI.button(endGroup, "Open Leviathan gate", "Open the leviathan gate (if active)", function() M.leviathanGate() end)
    end

    Core.register("events", M)
    return M
end

return M
