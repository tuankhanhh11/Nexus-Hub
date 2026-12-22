-- Entry point: wires Core + modules, builds the UI, restores the last saved config.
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
