-- Extras: Sea 3 misc (Race V4, Cake Prince, Rip Indra).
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
