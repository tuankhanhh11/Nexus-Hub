-- Shop: per-sea dealers, auto-buy legendary swords (Rengoku/Oroshi/Shizu).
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
