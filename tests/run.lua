-- tests/run.lua - plays Rafeeq like a user inside the emulator and reports problems.
-- Run through tests/run.py (uses Lua 5.1 via lupa). Env:
--   QDB_PATH   path to a QuestieDB checkout (optional; without it data features are tested "off")
--   ADDON_PATH path to the Rafeeq addon folder (default ./Rafeeq)

local QDB_PATH = os.getenv("QDB_PATH")
local ADDON = os.getenv("ADDON_PATH") or "Rafeeq"
local results, current = {}, nil

---------------------------------------------------------------------------
-- 1) QuestieDB (its own emulator installs stubs; ours replaces them afterwards)
---------------------------------------------------------------------------
local qdbLoaded = type(LibQuestieDB) == "table" and QDB_PRELOADED == true

local W = dofile("tests/wow.lua")

---------------------------------------------------------------------------
-- 2) Load addon files from the TOC, watching for leaked globals
---------------------------------------------------------------------------
local ALLOWED_GLOBALS = {
    RafeeqDB = true, RafeeqCharDB = true, SLASH_RAFEEQ1 = true, SLASH_RAFEEQ2 = true,
    RafeeqTracker = true, RafeeqArrow = true, RafeeqSuggest = true, RafeeqOptions = true, RafeeqMacros = true, RafeeqLanguagePicker = true, RafeeqNavBanner = true, RafeeqGuide = true,
}
local before = {}
for k in pairs(_G) do before[k] = true end

local ns = {}
local tocFiles = {}
for line in io.lines(ADDON .. "/Rafeeq.toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:match("^#") then tocFiles[#tocFiles + 1] = (line:gsub("\\", "/")) end
end
for _, f in ipairs(tocFiles) do
    local chunk, err = loadfile(ADDON .. "/" .. f)
    if not chunk then
        W.errors[#W.errors + 1] = { msg = "load " .. f .. ": " .. err, trace = "" }
    else
        W.safe(chunk, "Rafeeq", ns)
    end
end

---------------------------------------------------------------------------
-- harness
---------------------------------------------------------------------------
local function check(cond, msg)
    if not cond then current.fails[#current.fails + 1] = msg end
end

local function scenario(name, fn)
    current = { name = name, fails = {} }
    local errBefore = #W.errors
    local ok, err = pcall(fn)
    if not ok then current.fails[#current.fails + 1] = "test crashed: " .. tostring(err) end
    for i = errBefore + 1, #W.errors do
        current.fails[#current.fails + 1] = "Lua error: " .. W.errors[i].msg
    end
    results[#results + 1] = current
end

local function textOf(root) return table.concat(W.textsOf(root), " | ") end
local function chatHas(pat) for _, l in ipairs(W.chat) do if l:find(pat) then return true end end return false end
local function setLog(list) W.log = list W.fire("QUEST_LOG_UPDATE") W.advance(0.5) end

---------------------------------------------------------------------------
-- 3) Scenarios: a play session
---------------------------------------------------------------------------
scenario("login", function()
    -- an upgrading player: an older Rafeeq saved the AzerothGPS hand-off as on
    RafeeqDB = { gpsBridge = true }
    W.fire("ADDON_LOADED", "Rafeeq")
    W.fire("PLAYER_LOGIN")
    W.fire("PLAYER_ENTERING_WORLD")
    W.advance(1)
    check(RafeeqTracker and RafeeqTracker:IsShown(), "tracker not shown after login")
    check(type(RafeeqDB) == "table", "saved variables missing")
    check(RafeeqDB.gpsBridge == false, "AzerothGPS hand-off still on after upgrading (MapWise guides now)")
    check(RafeeqDB.language == nil, "language should not be pre-chosen on first login")
    check(RafeeqLanguagePicker and RafeeqLanguagePicker:IsShown(), "first-run language picker not shown")
    -- pick Arabic in the picker
    for _, f in ipairs(W.frames) do
        if f._parent == RafeeqLanguagePicker and f._kind == "Button" then
            for _, c in ipairs(W.frames) do
                if c._parent == f and c._kind == "FontString" and c._font and c._font:find("RafeeqArabic") then f:Click() end
            end
        end
    end
    check(RafeeqDB.language == "ar", "picker did not set Arabic")
    check(not RafeeqLanguagePicker:IsShown(), "picker did not close")
    if qdbLoaded then check(ns.Data.ready, "QuestieDB present but data layer not ready")
    else check(chatHas("QuestieDB not found") or not ns.Data.ready, "no warning when QuestieDB missing") end
end)

scenario("leaked globals", function()
    for k in pairs(_G) do
        if not before[k] and not ALLOWED_GLOBALS[k] then check(false, "unexpected global: " .. tostring(k)) end
    end
end)

scenario("empty quest log", function()
    setLog({})
    check(textOf(RafeeqTracker) ~= "", "tracker shows nothing for empty log")
end)

scenario("accept quests -> tracker", function()
    W.rewardXP = { [7] = 250, [33] = 300 }
    setLog({
        { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = { { text = "Kobold Vermin slain: 4/10", finished = false } } },
        { questID = 33, title = "Wolves Across the Border", level = 2, objectives = { { text = "Tough Wolf Meat: 2/8", finished = false } } },
    })
    local t = textOf(RafeeqTracker)
    check(t:find("Kobold Camp Cleanup"), "quest title missing from tracker")
    check(t:find("250 xp"), "per-quest XP missing")
    check(t:find("4/10"), "objective progress missing")
end)

scenario("tracker clicks (collapse, shift = arrow)", function()
    local row
    for _, f in ipairs(W.frames) do if f.questID == 7 and f._kind == "Button" then row = f end end
    check(row, "quest row button not found")
    if not row then return end
    W.ctrl = true row:Click("LeftButton")
    check(RafeeqCharDB.collapsed[7], "ctrl-click did not collapse the quest")
    row:Click("LeftButton") W.ctrl = false
    row:Click("LeftButton")
    if qdbLoaded then
        local t = ns.Nav:Target()
        check(t and t.questID == 7, "click did not choose the quest (arrow)")
    end
end)

scenario("arrow follows player", function()
    if not qdbLoaded then return end
    ns.Nav:SetQuest(7)
    W.advance(2.5)
    check(RafeeqArrow and RafeeqArrow:IsShown(), "arrow frame not visible")
    local dist = textOf(RafeeqArrow)
    check(dist:find("yd"), "arrow distance missing: " .. dist)
    W.facing = math.pi W.advance(0.2)
    W.px, W.py = 0.505, 0.376 W.advance(2.5)
    W.instance = true W.advance(0.5) W.instance = false -- no position inside instances
end)

scenario("auto-run guidance: turn hints, arrival, drift", function()
    W.map, W.px, W.py, W.facing, W.speed = 1429, 0.48, 0.42, 0, 0
    local function hintText()
        for _, f in ipairs(W.frames) do
            if f._parent == RafeeqArrow and f._kind == "FontString" and f._shown then
                for _, k in ipairs({ "NAV_AHEAD", "NAV_LEFT", "NAV_RIGHT", "NAV_BEHIND" }) do
                    if f._text == ns.L(k) then return k end
                end
            end
        end
    end
    ns.Nav:SetPoint(1429, 48, 30, "north")   W.advance(0.2)
    check(hintText() == "NAV_AHEAD", "north target while facing north should be 'ahead', got " .. tostring(hintText()))
    ns.Nav:SetPoint(1429, 40, 42, "west")    W.advance(0.2)
    check(hintText() == "NAV_LEFT", "west target while facing north should be 'turn left', got " .. tostring(hintText()))
    ns.Nav:SetPoint(1429, 56, 42, "east")    W.advance(0.2)
    check(hintText() == "NAV_RIGHT", "east target should be 'turn right', got " .. tostring(hintText()))
    ns.Nav:SetPoint(1429, 48, 55, "south")   W.advance(0.2)
    check(hintText() == "NAV_BEHIND", "south target should be 'behind', got " .. tostring(hintText()))
    -- drift: running west while the target is north
    ns.Nav:SetPoint(1429, 48, 30, "north")
    W.sounds = {} W.facing = math.pi / 2 W.speed = 7
    W.advance(3)
    check(#W.sounds >= 1 and W.sounds[1] == 846, "no drift alert while running off course")
    check(RafeeqNavBanner:IsShown(), "drift banner not shown")
    -- arrival: once only
    W.sounds = {} W.facing = 0 W.py = 0.31 W.advance(0.5) W.advance(2)
    local arrivals = 0
    for _, id in ipairs(W.sounds) do if id == 8960 then arrivals = arrivals + 1 end end
    check(arrivals == 1, "arrival alert should fire exactly once, fired " .. arrivals)
    -- options off -> silence
    RafeeqDB.arrivalAlert, RafeeqDB.driftAlert = false, false
    ns.Nav:SetPoint(1429, 48, 20, "far north") W.sounds = {} W.facing = math.pi / 2 W.advance(3)
    check(#W.sounds == 0, "alerts played while disabled")
    RafeeqDB.arrivalAlert, RafeeqDB.driftAlert = true, true
    W.speed, W.facing, W.px, W.py = 0, 0, 0.48, 0.42
    ns.Nav:Clear()
end)

scenario("arrow: walk onto the point, banner expires, same spot again", function()
    W.map, W.px, W.py, W.facing, W.speed = 1429, 0.48, 0.42, 0, 7
    local function arrivals()
        local n = 0
        for _, id in ipairs(W.sounds) do if id == 8960 then n = n + 1 end end
        return n
    end
    -- run north to a flag; arrive (~25 yd) and keep running straight onto it
    W.sounds = {}
    ns.Nav:SetPoint(1429, 48, 35, "flag") W.advance(0.2)
    W.py = 0.36 W.advance(0.2)
    check(arrivals() == 1, "no arrival alert at the flag")
    check(RafeeqNavBanner:IsShown(), "arrival banner not shown")
    W.py = 0.35 W.advance(0.2)
    check(not RafeeqArrow:IsShown(), "arrow did not clear on reaching the point")
    W.advance(5)
    check(not RafeeqNavBanner:IsShown(), "arrival banner stuck on screen after the arrow cleared")
    -- the player sets the same flag again from further away: must announce again
    W.py = 0.42 W.sounds = {}
    ns.Nav:SetPoint(1429, 48, 35, "flag") W.advance(0.2)
    W.py = 0.36 W.advance(0.2)
    check(arrivals() == 1, "re-targeting the same spot did not announce arrival again")
    ns.Nav:Clear() W.advance(4)
    W.speed, W.px, W.py = 0, 0.48, 0.42
end)

scenario("arrow never shows a stale turn hint (no data / no position)", function()
    if not qdbLoaded then return end
    local function arrowTexts() return textOf(RafeeqArrow) end
    W.map, W.px, W.py, W.facing = 1429, 0.48, 0.42, 0
    -- give the arrow a real direction first, so a stale hint would exist
    ns.Nav:SetPoint(1429, 56, 42, "east") W.advance(0.2)
    check(arrowTexts():find(ns.L("NAV_RIGHT"), 1, true), "setup: expected a turn hint")
    -- 96873 'A Pain in the Neck': QuestieDB has no drop data for its item
    W.log[#W.log + 1] = { questID = 96873, title = "A Pain in the Neck", level = 8,
        objectives = { { text = "Luminous Residue: 0/3", finished = false } } }
    ns.Nav:SetQuest(96873) W.advance(2.5)
    local t = arrowTexts()
    for _, k in ipairs({ "NAV_AHEAD", "NAV_LEFT", "NAV_RIGHT", "NAV_BEHIND" }) do
        check(not t:find(ns.L(k), 1, true), "turn hint shown without a location: " .. k)
    end
    check(t:find(ns.L("NAV_NO_DATA"), 1, true), "no-data message missing: " .. t)
    check(t:find("Durotar", 1, true), "quest zone missing from label: " .. t)
    -- a quest with data, then lose position (instance): hint must go away, target kept
    ns.Nav:SetQuest(7) W.advance(2.5)
    W.instance = true W.advance(2.5)
    t = arrowTexts()
    for _, k in ipairs({ "NAV_AHEAD", "NAV_LEFT", "NAV_RIGHT", "NAV_BEHIND" }) do
        check(not t:find(ns.L(k), 1, true), "turn hint shown with unknown position: " .. k)
    end
    W.instance = false W.advance(2.5)
    check(arrowTexts():find("yd"), "arrow did not recover after leaving the instance")
    table.remove(W.log) ns.Nav:Clear()
end)

scenario("suggestions: nearby + available + skip", function()
    if not qdbLoaded then return end
    W.done[783] = true
    W.px, W.py = 0.48, 0.42
    W.fire("QUEST_TURNED_IN", 783)
    W.advance(3.5)
    local s = RafeeqSuggest and textOf(RafeeqSuggest) or ""
    check(s ~= "", "suggestion panel empty")
    -- press Skip on the first available quest
    local skipBtn
    for _, f in ipairs(W.frames) do
        if f._kind == "Button" and f._parent and f._parent.questID and not f._parent.isActive
            and f._parent._shown and f == f._parent.skip then skipBtn = f break end
    end
    if skipBtn then
        local id = skipBtn._parent.questID
        skipBtn:Click()
        check(RafeeqCharDB.skipped[id], "skip did not record quest")
    end
end)

scenario("world map + minimap pins", function()
    WorldMapFrame:Show()
    W.advance(0.3)
    if qdbLoaded then
        local pins = 0
        for _, f in ipairs(W.frames) do if f._parent == WorldMapFrame.ScrollContainer.Child and f._shown then pins = pins + 1 end end
        check(pins > 0, "no pins on world map")
    end
    WorldMapFrame:Hide()
    W.cvars.rotateMinimap = "1" W.advance(0.3) W.cvars.rotateMinimap = "0"
end)

scenario("pins show on any map that contains the target", function()
    if not qdbLoaded then return end
    local child = WorldMapFrame.ScrollContainer.Child
    local function shownPins()
        local n = 0
        for _, f in ipairs(W.frames) do if f._parent == child and f._shown and f.data then n = n + 1 end end
        return n
    end
    ns.Pins:Refresh()
    W.viewMap = 1415 WorldMapFrame:Show() W.advance(0.3)
    check(shownPins() > 0, "no pins on the continent map for Elwynn objectives")
    WorldMapFrame:Hide()
    W.viewMap = 99999 WorldMapFrame:Show() W.advance(0.3)
    check(shownPins() == 0, "pins drawn on a map that does not contain them: " .. shownPins())
    WorldMapFrame:Hide()
    W.viewMap = nil
    -- arrow names the target zone when it is not your current zone
    W.map = 1411 ns.Nav:SetQuest(7) W.advance(2.5)
    local label = textOf(RafeeqArrow)
    check(label:find("Elwynn Forest", 1, true), "arrow label does not name the target zone: " .. label)
    W.map = 1429 W.advance(2.5)
    label = textOf(RafeeqArrow)
    check(not label:find(" - Elwynn Forest", 1, true), "zone suffix shown while already in that zone: " .. label)
    ns.Nav:Clear()
end)

scenario("guide card: what to do, in-area state, turn-in", function()
    if not qdbLoaded then return end
    W.map, W.px, W.py, W.facing = 1429, 0.48, 0.42, 0
    W.log[#W.log + 1] = { questID = 33, title = "Wolves Across the Border", level = 2,
        objectives = { { text = "Tough Wolf Meat: 2/8", finished = false } } }
    local function cardText() return RafeeqGuide and RafeeqGuide:IsShown() and textOf(RafeeqGuide) or "" end
    SlashCmdList.RAFEEQ("en")
    -- loot quest: collect + dropped by + live progress
    ns.Nav:SetQuest(33) W.advance(1)
    local t = cardText()
    check(t:find("Collect:", 1, true), "card missing 'Collect:' step: " .. t)
    check(t:find("Tough Wolf Meat", 1, true) and t:find("2/8", 1, true), "card missing item and progress: " .. t)
    check(t:find("Dropped by:", 1, true), "card missing who drops it: " .. t)
    -- kill quest
    ns.Nav:SetQuest(7) W.advance(1)
    t = cardText()
    check(t:find("Kill:", 1, true) and t:find("4/10", 1, true), "card missing kill step/progress: " .. t)
    -- walk into the objective area: arrow stops steering, card says you are there
    local p = ns.Data:Nearest(ns.Nav:QuestPoints(7))
    W.px, W.py = p.x / 100 + 0.002, p.y / 100
    W.advance(2.5)
    t = cardText()
    check(t:find("You are there", 1, true), "card has no in-area line: " .. t)
    local arrow = textOf(RafeeqArrow)
    check(arrow:find(ns.L("NAV_IN_AREA"), 1, true), "arrow does not say you are in the area: " .. arrow)
    for _, k in ipairs({ "NAV_LEFT", "NAV_RIGHT", "NAV_BEHIND" }) do
        check(not arrow:find(ns.L(k), 1, true), "arrow still steering inside the area: " .. k)
    end
    -- Arabic: verb lines and the long area line are shaped and wrapped line by line
    SlashCmdList.RAFEEQ("ar") W.advance(1)
    t = cardText()
    check(t:find(ns.Shaper.Shape("اقتل:"), 1, true), "Arabic kill verb missing: " .. t)
    local areaFs
    for _, f in ipairs(W.frames) do
        if f._parent == RafeeqGuide and f._kind == "FontString" and f._shown and f._text:find("\n") then areaFs = f end
    end
    check(areaFs, "long Arabic area line was not split into lines")
    if areaFs then
        local first = areaFs._text:match("^[^\n]+")
        check(first == ns.Shaper.Shape(first and "" or "") or first:find(ns.Shaper.Shape("أنت في المكان"), 1, true),
            "first Arabic line is not the start of the sentence: " .. tostring(first))
    end
    -- completed quest: turn in to the NPC
    W.log[1].complete = true W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    t = cardText()
    check(t:find(ns.Shaper.Shape("سلّم المهمة لـ:"), 1, true), "turn-in step missing: " .. t)
    W.log[1].complete = false
    table.remove(W.log)
    SlashCmdList.RAFEEQ("en") ns.Nav:Clear() W.advance(0.6)
    check(RafeeqGuide:IsShown(), "card closed with the arrow - it is its own window now")
    ns.Guide:Close() W.advance(0.6)
    check(not RafeeqGuide:IsShown(), "card still visible after closing it")
    SlashCmdList.RAFEEQ("ar")
end)

scenario("pins: overlapping pins merge into one with a count", function()
    local items = {
        { kind = "loot", sx = 100, sy = 100, text = "A" }, { kind = "loot", sx = 105, sy = 103, text = "A" },
        { kind = "kill", sx = 110, sy = 101, text = "B" }, { kind = "loot", sx = 300, sy = 300, text = "C" },
        { kind = "available", sx = 101, sy = 101, text = "D" },
    }
    local out = ns.Pins.Cluster(items, 22)
    check(#out == 3, "expected 3 clusters (near group, far pin, separate available), got " .. #out)
    local big
    for _, d in ipairs(out) do if d.count == 3 then big = d end end
    check(big and #big.texts == 2, "merged pin should count 3 and list 2 distinct quests")
    if not qdbLoaded then return end
    -- on the real map: far fewer pins than raw points, and counts shown
    ns.Pins:Refresh()
    W.viewMap = 1415 WorldMapFrame:Show() W.advance(0.3)
    local shown, counted = 0, 0
    local child = WorldMapFrame.ScrollContainer.Child
    for _, f in ipairs(W.frames) do
        if f._parent == child and f._shown and f.data then
            shown = shown + 1
            if (f.data.count or 1) > 1 then counted = counted + 1 end
        end
    end
    check(shown > 0 and counted > 0, ("continent map: %d pins, %d merged"):format(shown, counted))
    WorldMapFrame:Hide() W.viewMap = nil
end)

scenario("in-world diamond follows the arrow target", function()
    if not qdbLoaded then return end
    W.map, W.px, W.py = 1429, 0.48, 0.42
    RafeeqDB.worldMarker = true
    ns.Nav:ApplyWorldMarkerSetting()
    check(W.cvars.showInGameNavigation == "1", "showInGameNavigation CVar not enabled")
    local function wp() return W.waypoint and ("%d:%.3f:%.3f"):format(W.waypoint.uiMapID, W.waypoint.position.x, W.waypoint.position.y) end
    ns.Nav:SetQuest(7) W.advance(0.3)
    local t = ns.Nav:Target()
    check(W.waypoint and W.waypoint.uiMapID == t.map
        and math.abs(W.waypoint.position.x - t.x / 100) < 1e-6 and math.abs(W.waypoint.position.y - t.y / 100) < 1e-6,
        "diamond not on the arrow target")
    check(W.superTrackedWaypoint == true, "waypoint not super-tracked (no diamond)")
    -- the game takes the super-track away (quest accepted/clicked in Blizzard's tracker): the diamond only
    -- stays on the map and minimap. Rafeeq must take it back so it shows in the world again.
    C_SuperTrack.SetSuperTrackedQuestID(33)
    W.advance(1.5)
    check(W.superTrackedWaypoint == true, "diamond lost from the screen after the game super-tracked a quest")
    -- the CVar turned off by something else (another addon, a settings reset)
    W.cvars.showInGameNavigation = "0" W.advance(1.5)
    check(W.cvars.showInGameNavigation == "1", "showInGameNavigation left off while the diamond option is on")
    -- another addon removed the game waypoint
    C_Map.ClearUserWaypoint() W.advance(1.5)
    check(W.waypoint ~= nil and W.superTrackedWaypoint == true, "diamond not put back after the waypoint was removed")
    local first = wp()
    -- switch the tracked quest -> the diamond moves
    ns.Nav:SetQuest(33) W.advance(0.3)
    check(wp() and wp() ~= first, "diamond did not move when tracking another quest")
    -- walk somewhere else: nearest objective changes -> diamond follows (within the 2 s recompute)
    local before = wp()
    W.px, W.py = 0.30, 0.70 W.advance(2.6)
    local t2 = ns.Nav:Target()
    check(W.waypoint and math.abs(W.waypoint.position.x - t2.x / 100) < 1e-6, "diamond not updated to the new nearest target")
    -- clearing the arrow removes our diamond
    ns.Nav:Clear()
    check(W.waypoint == nil, "diamond left behind after clearing the arrow")
    -- option off: no diamond at all
    RafeeqDB.worldMarker = false ns.Nav:ApplyWorldMarkerSetting()
    ns.Nav:SetQuest(7) W.advance(0.3)
    check(W.waypoint == nil, "diamond placed while the option is off")
    ns.Nav:Clear() RafeeqDB.worldMarker = true
    W.px, W.py = 0.48, 0.42
end)

scenario("nameplate marks: quest mobs, drop sources, glow options", function()
    check(W.cvars.nameplateShowEnemies == "1" and W.cvars.nameplateShowFriendlyNPCs == "1"
        and W.cvars.nameplateMaxDistance == "41", "nameplate CVars not applied at login")
    if not qdbLoaded then return end
    W.inInstance = false
    W.log = {
        { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = { { text = "Kobold Vermin slain: 4/10", finished = false } } },
        { questID = 33, title = "Wolves Across the Border", level = 2, objectives = { { text = "Tough Wolf Meat: 2/8", finished = false } } },
    }
    W.fire("QUEST_LOG_UPDATE")
    local wolfDrop
    for _, o in ipairs(ns.Data:QuestObjectives(33)) do
        if o.kind == "loot" and o.sources and o.sources[1] then wolfDrop = ns.Data:NpcName(o.sources[1]) end
    end
    local function overlay(unit)
        local p = W.plates[unit] and W.plates[unit].frame
        if not p then return nil end
        for _, f in ipairs(W.frames) do
            if f._parent == p and f._shown and f.icon then return f end
        end
    end
    W.plates.nameplate1 = { name = "Kobold Vermin" }
    W.plates.nameplate2 = { name = wolfDrop or "?" }
    W.plates.nameplate3 = { name = "Stormwind City Guard" }
    for i = 1, 3 do W.fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    W.advance(1.1)
    local o1, o2, o3 = overlay("nameplate1"), overlay("nameplate2"), overlay("nameplate3")
    check(o1 and o1.icon._tex:find("RaidTargetingIcon_8"), "kill target has no skull mark")
    check(o1 and o1.text._text == "4/10", "kill mark without progress: " .. tostring(o1 and o1.text._text))
    check(wolfDrop and o2 and o2.icon._tex:find("Bag"), "drop source (" .. tostring(wolfDrop) .. ") has no loot mark")
    check(o3 == nil, "unrelated NPC got a mark")
    check(o1 and o1.glow._shown, "no glow on the quest mob")
    -- combat: names turn secret; existing marks stay, new plates are skipped, nothing errors
    W.combat = true
    W.plates.nameplate1.secret = true
    W.plates.nameplate4 = { name = "Kobold Vermin", secret = true }
    W.fire("NAME_PLATE_UNIT_ADDED", "nameplate4")
    W.advance(1.1)
    check(overlay("nameplate1"), "mark lost when the name became secret in combat")
    check(overlay("nameplate4") == nil, "marked a plate whose name is secret")
    W.combat = false W.plates.nameplate1.secret = false W.plates.nameplate4 = nil
    -- objective finished -> mark goes away
    W.log[1].objectives[1] = { text = "Kobold Vermin slain: 10/10", finished = true }
    W.fire("QUEST_LOG_UPDATE") W.advance(1.1)
    check(overlay("nameplate1") == nil, "mark stayed after the objective was finished")
    -- nameplate removed -> overlay released
    W.plates.nameplate2 = nil W.fire("NAME_PLATE_UNIT_REMOVED", "nameplate2") W.advance(0.6)
    -- instances: everything hidden
    W.log[1].objectives[1] = { text = "Kobold Vermin slain: 4/10", finished = false }
    W.fire("QUEST_LOG_UPDATE") W.advance(1.1)
    check(overlay("nameplate1"), "mark not restored")
    W.inInstance = true W.advance(1.1)
    check(overlay("nameplate1") == nil, "marks shown inside an instance")
    W.inInstance = false W.advance(1.1)
    -- glow options from the options window
    SlashCmdList.RAFEEQ("")
    local btns = RafeeqOptions.glowBtns
    btns[1]:Click() check(RafeeqDB.plateGlowStyle == "ring", "style button did not cycle")
    btns[2]:Click() check(RafeeqDB.plateGlowColor == "red", "colour button did not cycle")
    btns[3]:Click() check(RafeeqDB.plateGlowStrength == 0.85, "strength button did not cycle: " .. tostring(RafeeqDB.plateGlowStrength))
    btns[1]:Click() check(RafeeqDB.plateGlowStyle == "pulse", "style did not reach pulse")
    W.advance(1.1)
    local a1 = overlay("nameplate1") and overlay("nameplate1").glow._alpha
    W.advance(0.3)
    local a2 = overlay("nameplate1") and overlay("nameplate1").glow._alpha
    check(a1 and a2 and a1 ~= a2, "pulse glow does not animate")
    RafeeqDB.plateMarks = false ns:Refresh() W.advance(0.6)
    check(overlay("nameplate1") == nil, "marks shown with the option off")
    RafeeqDB.plateMarks = true RafeeqDB.plateGlowStyle = "soft" RafeeqDB.plateGlowColor = "gold" RafeeqDB.plateGlowStrength = 0.7
    SlashCmdList.RAFEEQ("")
    W.plates = {}
    W.advance(0.6)
end)

scenario("AzerothGPS installed: Rafeeq no longer hands guidance to it", function()
    -- Humaid retired the AzerothGPS hand-off in 0.10.0: MapWise guides instead. With AzerothGPS
    -- installed, Rafeeq must not call it, and its own arrow stays.
    if not qdbLoaded then return end
    W.map, W.px, W.py = 1429, 0.48, 0.42
    local calls = {}
    AzerothGPS = { version = 21 }
    SlashCmdList.AZEROTHGPS = function(msg) calls[#calls + 1] = "agps " .. msg end
    SLASH_AZEROTHGPSWAY1 = "/way"
    SlashCmdList.AZEROTHGPSWAY = function(msg) calls[#calls + 1] = "way " .. msg end
    AzerothGPSArrow = CreateFrame("Frame", "AzerothGPSArrow") AzerothGPSArrow:Show()
    ns.Nav:SetQuest(7) W.advance(2.6)
    check(#calls == 0, "Rafeeq still sends routes to AzerothGPS: " .. tostring(calls[1]))
    check(RafeeqArrow._alpha == 1, "Rafeeq arrow hidden next to AzerothGPS")
    ns.Nav:Clear()
    check(#calls == 0, "Rafeeq cleared AzerothGPS's route: " .. tostring(calls[1]))
    -- no AzerothGPS checkbox in the options any more
    if RafeeqOptions then
        check(not textOf(RafeeqOptions):find("AzerothGPS", 1, true), "AzerothGPS option still shown")
    end
    AzerothGPS, SlashCmdList.AZEROTHGPS, SLASH_AZEROTHGPSWAY1, SlashCmdList.AZEROTHGPSWAY = nil, nil, nil, nil
    AzerothGPSArrow:Hide() AzerothGPSArrow = nil
end)

-- Fake MapWise 3.0.11, modelled on its code (MapWiseAPI = its namespace, no documented API):
--  * RoutePlanner:World(map, x, y, name) takes x/y in 0-1 and returns nil outside that range
--  * RouteUI:RouteTo(goal, true) / QuestRouting:Start(id, mode) plan in the background; navigation
--    starts a moment later. QuestRouting refuses in combat; RouteTo refuses in combat only when
--    the player set combatOpen = false
--  * while it navigates, RouteWorldNavigation places the game's user waypoint and super-tracks it;
--    if anyone else changes that waypoint it "takes over": its marker goes off for that route
--  * on release it puts back the waypoint that was there before
local function installMapWise(version)
    local mw = { calls = {}, takeovers = 0 }
    local A = { version = version or "3.0.11", db = { combatOpen = nil }, UI = { frame = CreateFrame("Frame") },
        ModernUI = { ready = true } }
    local nav = { active = false, paused = false, stopped = false, arrived = false }
    local planned, saved, mine
    local function release()
        if mine and W.waypoint == mine then W.waypoint = saved end
        mine, saved = nil, nil
    end
    function nav.State(self) return self end
    function nav.Stop(self)
        mw.calls[#mw.calls + 1] = "nav stop"
        self.active, self.stopped = false, true
        release()
    end
    A.RouteNavigation = nav
    A.RoutePlanner = { World = function(_, zone, x, y, name)
        mw.calls[#mw.calls + 1] = ("world %s %.3f %.3f %s"):format(tostring(zone), x, y, tostring(name))
        if not x or x < 0 or x > 1 or not y or y < 0 or y > 1 then return nil end
        return { zone = tostring(zone), mx = x, my = y, n = name }
    end }
    A.RouteUI = { RouteTo = function(_, goal, fromPlayer)
        mw.calls[#mw.calls + 1] = "routeto " .. tostring(goal and goal.n)
        if A.db.combatOpen == false and W.combat then return false end
        planned = { at = W.time + 1, map = tonumber(goal.zone), x = goal.mx, y = goal.my }
        return true
    end }
    A.QuestRouting = {
        Start = function(_, id, mode)
            mw.calls[#mw.calls + 1] = "quest " .. tostring(id) .. " " .. tostring(mode)
            if W.combat then return false end
            planned = { at = W.time + 1, map = W.map, x = 0.5, y = 0.5 }
            return true
        end,
        Stop = function()
            mw.calls[#mw.calls + 1] = "quest stop"
            nav.active, nav.stopped = false, true
            release()
        end,
    }
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function()
        if planned and W.time >= planned.at then
            saved = W.waypoint
            mine = UiMapPoint.CreateFromCoordinates(planned.map, planned.x, planned.y)
            W.waypoint = mine C_SuperTrack.SetSuperTrackedUserWaypoint(true)
            nav.active, nav.stopped, nav.paused, planned = true, false, false, nil
        elseif nav.active and mine and W.waypoint ~= mine then
            mw.takeovers = mw.takeovers + 1   -- someone else moved the waypoint: marker off
            mine = nil
        end
    end)
    mw.A, mw.nav, mw.driver = A, nav, driver
    function mw.playerRoute()   -- the player plans a route inside MapWise itself
        planned = { at = W.time + 1, map = W.map, x = 0.9, y = 0.1 }
    end
    function mw.finish() nav.arrived = true nav.active = false release() end
    function mw.remove() _G.MapWiseAPI = nil driver:SetScript("OnUpdate", nil) end
    _G.MapWiseAPI = A
    return mw
end

scenario("MapWise bridge: guide me goes to MapWise, one owner for the waypoint", function()
    if not qdbLoaded then return end
    ns.Nav:Clear()
    W.map, W.px, W.py, W.waypoint = 1429, 0.48, 0.42, nil
    -- without MapWise nothing changes
    ns.Nav:SetQuest(7) W.advance(0.3)
    check(RafeeqArrow._alpha ~= 0, "Rafeeq arrow hidden without MapWise")
    check(W.waypoint ~= nil, "Rafeeq diamond not placed without MapWise")
    ns.Nav:Clear()
    local mw = installMapWise()
    -- quest target: MapWise routes the quest itself, Rafeeq's arrow and waypoint step aside
    ns.Nav:SetQuest(7) W.advance(0.2)
    check(mw.calls[1] == "quest 7 auto", "quest not handed to MapWise: " .. tostring(mw.calls[1]))
    check(RafeeqArrow._alpha == 0, "Rafeeq arrow visible while MapWise plans the route")
    W.advance(1.2)
    check(mw.nav.active, "fake MapWise did not start navigating")
    check(RafeeqArrow._alpha == 0, "Rafeeq arrow visible while MapWise guides")
    local mine = W.waypoint
    W.px = W.px + 0.05 W.advance(5)    -- Rafeeq recomputes its nearest objective every 2 s
    check(mw.takeovers == 0, "Rafeeq moved the waypoint while MapWise navigated (MapWise marker turned off)")
    check(W.waypoint == mine, "MapWise's waypoint was replaced")
    check(W.superTrackedWaypoint == true, "super-track left MapWise's waypoint")
    -- clearing Rafeeq's target ends the route Rafeeq started
    ns.Nav:Clear() W.advance(0.2)
    check(mw.calls[#mw.calls] == "quest stop", "MapWise route not stopped with Rafeeq's arrow: " .. tostring(mw.calls[#mw.calls]))
    -- a point target: x/y go to MapWise in 0-1
    mw.calls = {}
    ns.Nav:SetPoint(1429, 40, 60, "Camp") W.advance(0.2)
    check(mw.calls[1] == "world 1429 0.400 0.600 Camp", "point not handed to MapWise in 0-1: " .. tostring(mw.calls[1]))
    check(mw.calls[2] == "routeto Camp", "RouteTo not called: " .. tostring(mw.calls[2]))
    W.advance(1.2)
    ns.Nav:Clear() W.advance(0.2)
    check(mw.calls[#mw.calls] == "nav stop", "MapWise point route not stopped: " .. tostring(mw.calls[#mw.calls]))
    -- in combat with MapWise's "no routing in combat": Rafeeq guides by itself, no errors
    mw.calls = {} mw.A.db.combatOpen = false W.waypoint = nil
    W.enterCombat()
    ns.Nav:SetQuest(7) W.advance(0.3)
    check(mw.calls[1] == "quest 7 auto", "quest not offered to MapWise in combat")
    check(RafeeqArrow._alpha == 1, "Rafeeq arrow hidden although MapWise refused the route")
    check(W.waypoint ~= nil, "no diamond although MapWise refused the route")
    W.leaveCombat() ns.Nav:Clear() mw.A.db.combatOpen = nil
    -- MapWise accepted but never navigates (no path found): Rafeeq takes over after a few seconds
    mw.calls = {}
    local realStart = mw.A.QuestRouting.Start
    mw.A.QuestRouting.Start = function(_, id, mode) mw.calls[#mw.calls + 1] = "quest " .. id return true end
    ns.Nav:SetQuest(7) W.advance(10)
    check(RafeeqArrow._alpha == 1, "Rafeeq arrow stays hidden when MapWise never starts navigating")
    check(W.waypoint ~= nil, "Rafeeq diamond not placed when MapWise never navigates")
    ns.Nav:Clear() mw.A.QuestRouting.Start = realStart
    -- option off: no calls, but a route the player made in MapWise still owns the waypoint
    RafeeqDB.mapwiseBridge = false
    mw.calls = {} mw.takeovers = 0
    ns.Nav:SetQuest(7) W.advance(0.3)
    check(#mw.calls == 0, "MapWise called with the bridge off: " .. tostring(mw.calls[1]))
    check(RafeeqArrow._alpha == 1, "Rafeeq arrow hidden with the bridge off")
    mw.playerRoute() W.advance(1.2)
    W.px = W.px - 0.05 W.advance(5)
    check(mw.takeovers == 0, "Rafeeq fought the player's own MapWise route for the waypoint")
    -- the player's MapWise route ends: Rafeeq's diamond comes back
    mw.finish() W.waypoint = nil W.advance(2.2)
    check(W.waypoint ~= nil and W.superTrackedWaypoint == true, "Rafeeq diamond did not come back after MapWise finished")
    ns.Nav:Clear() RafeeqDB.mapwiseBridge = true
    -- a MapWise version we do not know: left alone
    mw.remove()
    local mw4 = installMapWise("4.0.0")
    ns.Nav:SetQuest(7) W.advance(0.3)
    check(#mw4.calls == 0, "unknown MapWise version was driven: " .. tostring(mw4.calls[1]))
    ns.Nav:Clear() mw4.remove()
    -- a MapWise that throws: no Lua error reaches the player, Rafeeq guides by itself
    local mwx = installMapWise()
    mwx.A.QuestRouting.Start = function() error("MapWise internal error") end
    mwx.A.RouteNavigation.State = function() error("MapWise internal error") end
    ns.Nav:SetQuest(7) W.advance(1)
    check(RafeeqArrow._alpha == 1, "Rafeeq arrow hidden after MapWise errors")
    ns.Nav:Clear() mwx.remove()
    W.waypoint = nil
end)

scenario("MapWise resizes the map canvas: Rafeeq pins follow", function()
    if not qdbLoaded then return end
    local child = WorldMapFrame.ScrollContainer.Child
    local w0, h0 = child._w, child._h
    W.viewMap = 1429 WorldMapFrame:Show() W.advance(0.3)
    -- every single (unmerged) pin must sit at its map percent of the CURRENT canvas width
    local function misplaced()
        local n, bad = 0, nil
        for _, f in ipairs(W.frames) do
            local d, pt = f.data, f._points[#f._points]
            if f._parent == child and f._shown and d and d.count == 1 and pt then
                n = n + 1
                local want = ((d.px or d.x) / 100) * child._w
                if math.abs(pt[4] - want) > 1 then bad = ("pin at x=%.0f, should be %.0f"):format(pt[4], want) end
            end
        end
        return n, bad
    end
    local n, bad = misplaced()
    check(n > 0, "no single Rafeeq pin on the world map")
    check(not bad, "pin misplaced before resize: " .. tostring(bad))
    child:SetSize(w0 * 2, h0 * 2)   -- MapWise "WoW map - movable" sets its own canvas size
    n, bad = misplaced()
    check(not bad, "after MapWise doubled the canvas: " .. tostring(bad))
    child:SetSize(w0, h0)
    WorldMapFrame:Hide() W.viewMap = nil
end)

scenario("quest card window: click a quest, move, resize, close", function()
    if not qdbLoaded then return end
    ns.Guide:Close() ns.Nav:Clear() W.advance(0.6)
    W.log = {
        { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = { { text = "Kobold Vermin slain: 4/10", finished = false } } },
        { questID = 33, title = "Wolves Across the Border", level = 2, objectives = { { text = "Tough Wolf Meat: 2/8", finished = false } } },
    }
    W.fire("QUEST_LOG_UPDATE") W.advance(0.6)
    local function row(id)
        for _, f in ipairs(W.frames) do if f.questID == id and f._kind == "Button" and f._shown then return f end end
    end
    -- shift-click: only the card, the route stays as it is
    W.shift = true row(33):Click("LeftButton") W.shift = false W.advance(0.6)
    check(RafeeqGuide:IsShown() and textOf(RafeeqGuide):find("Wolves Across the Border", 1, true), "shift-click did not open the quest's card")
    check(ns.Nav:Target() == nil, "shift-click should not change the route")
    -- plain click: choose the quest -> card + arrow
    row(7):Click("LeftButton") W.advance(0.6)
    check(ns.Nav:Target() and ns.Nav:Target().questID == 7, "click did not choose the quest for the route")
    local t = textOf(RafeeqGuide)
    check(t:find("Kobold Camp Cleanup", 1, true) and not t:find("Wolves Across", 1, true), "card did not switch quests")
    -- drag: position is saved
    RafeeqGuide._dragTo = { 300, -150 }
    RafeeqGuide:GetScript("OnDragStart")(RafeeqGuide)
    RafeeqGuide:GetScript("OnDragStop")(RafeeqGuide)
    check(RafeeqDB.cardPoint and RafeeqDB.cardPoint[3] == 300 and RafeeqDB.cardPoint[4] == -150, "card position not saved")
    -- corner grip: drag down = bigger
    local grip = RafeeqGuide.grip
    W.cursor = { 500, 500 } grip:GetScript("OnMouseDown")(grip)
    W.cursor = { 500, 380 } grip:GetScript("OnUpdate")(grip, 0.1)
    grip:GetScript("OnMouseUp")(grip)
    check((RafeeqDB.cardScale or 1) > 1.2 and RafeeqGuide._scale == RafeeqDB.cardScale, "grip did not enlarge the card: " .. tostring(RafeeqDB.cardScale))
    W.cursor = { 500, 500 } grip:GetScript("OnMouseDown")(grip)
    W.cursor = { 500, 2000 } grip:GetScript("OnUpdate")(grip, 0.1)
    grip:GetScript("OnMouseUp")(grip)
    check(RafeeqDB.cardScale == 0.6, "card scale not clamped at 0.6: " .. tostring(RafeeqDB.cardScale))
    -- X closes it and it stays closed until you ask again
    RafeeqGuide.close:Click() W.advance(1.1)
    check(not RafeeqGuide:IsShown(), "X did not close the card")
    -- choosing a quest opens its card again
    row(33):Click("LeftButton") W.advance(0.6)
    check(RafeeqGuide:IsShown() and textOf(RafeeqGuide):find("Wolves Across the Border", 1, true), "arrow did not reopen the card")
    -- a quest that leaves the log closes its card
    table.remove(W.log, 2) W.fire("QUEST_LOG_UPDATE") ns.Nav:Clear() W.advance(1.1)
    check(not RafeeqGuide:IsShown(), "card stayed for a quest no longer in the log")
    RafeeqDB.cardScale = 1 ns.Guide:Close()
end)

scenario("quest complete -> ready + turn-in arrow", function()
    W.log[1].complete = true
    W.log[1].objectives[1].finished = true
    W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    check(textOf(RafeeqTracker) ~= "", "tracker broke on completion")
end)

scenario("nameplate marks: turn-in NPC, quest givers, language switch", function()
    if not qdbLoaded then return end
    W.inInstance = false
    local function overlay(unit)
        local p = W.plates[unit] and W.plates[unit].frame
        if not p then return nil end
        for _, f in ipairs(W.frames) do
            if f._parent == p and f._shown and f.icon then return f end
        end
    end
    -- quest 7 is complete in the log: its finisher gets the turn-in mark, with no stale progress
    local finisher = ns.Data:FinisherName(7)
    check(finisher, "quest 7 has no finisher in QuestieDB")
    local giverName, giverQuest
    for _, q in ipairs(ns.Data:AvailableOnMap(W.map, W.level)) do
        local n = q.point and q.point.npc and ns.Data:NpcName(q.point.npc)
        if n and n ~= finisher then giverName, giverQuest = n, q.id break end
    end
    W.plates = {
        nameplate1 = { name = finisher or "?" },
        nameplate2 = { name = giverName or "?" },
        nameplate3 = { name = "Kobold Vermin" },
    }
    W.fire("QUEST_LOG_UPDATE")
    for i = 1, 3 do W.fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
    W.advance(1.1)
    local o1, o2, o3 = overlay("nameplate1"), overlay("nameplate2"), overlay("nameplate3")
    check(o1 and o1.icon._tex:find("ActiveQuestIcon"), "turn-in NPC (" .. tostring(finisher) .. ") has no turn-in mark")
    check(o1 and (o1.text._text or "") == "", "turn-in mark shows progress text: " .. tostring(o1 and o1.text._text))
    check(o3 == nil, "mob of a completed quest still marked")
    if giverName then
        check(o2 and o2.icon._tex:find("AvailableQuestIcon"), "quest giver (" .. giverName .. ") has no '!' mark")
        -- skipping the quest takes the mark away
        RafeeqCharDB.skipped = RafeeqCharDB.skipped or {}
        RafeeqCharDB.skipped[giverQuest] = true
        W.fire("QUEST_LOG_UPDATE") W.advance(1.1)
        local still = false
        for _, q in ipairs(ns.Data:AvailableOnMap(W.map, W.level)) do
            if q.point and q.point.npc and ns.Data:NpcName(q.point.npc) == giverName then still = true end
        end
        if not still then check(overlay("nameplate2") == nil, "giver still marked after skipping its quest") end
        RafeeqCharDB.skipped[giverQuest] = nil
        -- option off: no giver marks
        RafeeqDB.showAvailable = false W.fire("QUEST_LOG_UPDATE") W.advance(1.1)
        check(overlay("nameplate2") == nil, "giver marked with 'show available quests' off")
        RafeeqDB.showAvailable = true
    end
    -- language switch with plates up keeps the marks and does not error
    SlashCmdList.RAFEEQ("en") W.advance(1.1)
    check(overlay("nameplate1"), "turn-in mark lost after switching to English")
    SlashCmdList.RAFEEQ("ar") W.advance(1.1)
    check(overlay("nameplate1"), "turn-in mark lost after switching to Arabic")
    W.plates = {}
    for i = 1, 3 do W.fire("NAME_PLATE_UNIT_REMOVED", "nameplate" .. i) end
    W.advance(0.6)
end)

scenario("automation: gossip / accept / turn-in rules", function()
    W.gossip = { active = { { questID = 7, isComplete = true } }, available = { { questID = 60, isTrivial = false } } }
    W.fire("GOSSIP_SHOW")
    check(W.gossipPicked and W.gossipPicked[1] == "active", "did not pick completed quest in gossip")
    W.gossip = { active = {}, available = { { questID = 60, isTrivial = true }, { questID = 61, isTrivial = false } } }
    W.gossipPicked = nil W.fire("GOSSIP_SHOW")
    check(W.gossipPicked and W.gossipPicked[2] == 61, "trivial quest not skipped")
    W.shift = true W.gossipPicked = nil W.fire("GOSSIP_SHOW") W.shift = false
    check(W.gossipPicked == nil, "shift did not pause automation")
    W.fire("QUEST_DETAIL") check(#W.accepted > 0, "quest not auto-accepted")
    W.questChoices = 3 W.turnedIn = {} W.fire("QUEST_COMPLETE")
    check(#W.turnedIn == 0, "auto-picked a reward when a choice was required")
    W.questChoices = 1 W.questMoney = 500 W.fire("QUEST_COMPLETE")
    check(#W.turnedIn == 0, "turned in a quest that costs gold")
    W.questMoney = 0 W.fire("QUEST_COMPLETE")
    check(#W.turnedIn == 1, "did not turn in a simple quest")
end)

scenario("merchant: sell greys + repair", function()
    W.bags = { [0] = { [1] = { quality = 0, hyperlink = "item:grey1", price = 12, stackCount = 3 },
        [2] = { quality = 4, hyperlink = "item:epic", price = 9000 },
        [3] = { quality = 0, hyperlink = "item:grey2", price = 5 },
        [4] = { quality = 0, hyperlink = "item:quest", price = 0 } } }
    W.repairCost = 700
    MerchantFrame._shown = true
    W.fire("MERCHANT_SHOW") W.advance(2)
    check(#W.sold == 2, "expected 2 greys sold, got " .. #W.sold)
    for _, l in ipairs(W.sold) do check(l ~= "item:epic", "SOLD AN EPIC ITEM") end
    check(W.repaired == "self", "did not repair")
    -- not enough gold
    W.repairCost, W.money, W.repaired = 50000, 100, nil
    W.fire("MERCHANT_SHOW") W.advance(1)
    check(W.repaired == nil, "repair attempted without gold")
    -- vendor closed mid-sale must stop selling
    W.money = 10000
    W.bags = { [0] = { [1] = { quality = 0, hyperlink = "item:g3", price = 1 }, [2] = { quality = 0, hyperlink = "item:g4", price = 1 } } }
    W.sold = {}
    W.fire("MERCHANT_SHOW") MerchantFrame._shown = false W.advance(1)
    check(#W.sold <= 1, "kept selling after vendor closed")
end)

scenario("level up: trainer reminder + ETA", function()
    W.time = W.time + 300
    W.xp = 600 W.fire("PLAYER_XP_UPDATE") W.advance(0.5)
    W.level = 6 W.xp = 20 W.fire("PLAYER_LEVEL_UP", 6) W.fire("PLAYER_XP_UPDATE") W.advance(0.5)
    check(chatHas("trainer"), "no trainer reminder at even level")
    local secs = ns.QoL:TimeToLevel()
    check(secs and secs > 0, "no time-to-level estimate")
end)

scenario("rank updater respects combat", function()
    W.spells["Heroic Strike"] = { id = 78, best = 284, cd = 0 }
    W.actions = { [1] = 78 }
    W.enterCombat()
    W.fire("LEARNED_SPELL_IN_TAB") W.advance(1)
    check(W.actions[1] == 78, "changed action bar during combat")
    W.leaveCombat() W.advance(0.2)
    check(W.actions[1] == 284, "did not upgrade rank after combat")
end)

scenario("macro maker", function()
    W.spells["Victory Rush"] = { id = 34428, cd = 0 }
    W.spells["Thunder Clap"] = { id = 6343, cd = 4000 }
    W.spells["Bloodrage"] = { id = 2687, cd = 60000 }
    W.spells["Charge"] = { id = 100, cd = 15000 }
    ns.Macros:BuildAll()
    check(W.macros.RF_ST and W.macros.RF_ST:find("Victory Rush"), "RF_ST missing spells")
    check(W.macros.RF_CD and W.macros.RF_CD:find("Bloodrage"), "RF_CD missing long cooldown")
    check(W.macros.RF_CD and not W.macros.RF_CD:find("Thunder Clap"), "RF_CD has a <7s cooldown spell")
    for n, b in pairs(W.macros) do check(#b <= 255, n .. " longer than 255") end
    W.enterCombat() ns.Macros:BuildAll() W.leaveCombat()
    check(chatHas("combat"), "no combat warning for macros")
    ns.Macros:Toggle() ns.Macros:Toggle()
end)

scenario("options: every checkbox + language", function()
    SlashCmdList.RAFEEQ("")
    for _, f in ipairs(W.frames) do
        if f._kind == "CheckButton" and f._shown then
            f._checked = not f._checked f:Click() f._checked = not f._checked f:Click()
        end
    end
    SlashCmdList.RAFEEQ("en") W.advance(0.3)
    SlashCmdList.RAFEEQ("ar") W.advance(0.3)
    SlashCmdList.RAFEEQ("")
end)

scenario("language: header toggle + option tabs", function()
    local btn = RafeeqTracker and select(1, (function()
        for _, f in ipairs(W.frames) do if f._parent and f._parent._parent == RafeeqTracker and f._kind == "Button" and f.text then return f end end
    end)())
    check(btn, "language button on tracker header not found")
    if btn then
        btn:Click() check(RafeeqDB.language == "en", "header toggle did not switch to English")
        btn:Click() check(RafeeqDB.language == "ar", "header toggle did not switch back to Arabic")
    end
    SlashCmdList.RAFEEQ("")
    local tabs = 0
    for _, f in ipairs(W.frames) do
        if f.lang and f._parent == RafeeqOptions then
            tabs = tabs + 1 f:Click() check(RafeeqDB.language == f.lang, "tab did not switch to " .. f.lang)
        end
    end
    check(tabs == 2, "expected 2 language tabs, found " .. tabs)
    SlashCmdList.RAFEEQ("lang") SlashCmdList.RAFEEQ("ar")
    SlashCmdList.RAFEEQ("")
end)

scenario("slash commands", function()
    for _, c in ipairs({ "help", "toggle", "toggle", "reset", "scale 1.2", "scale 9", "scale x", "arrow",
        "unskip", "macro", "macro", "ar", "en", "ar", "" }) do
        SlashCmdList.RAFEEQ(c) W.advance(0.2)
    end
    check(RafeeqDB.scale == 1.2, "scale command failed")
end)

scenario("long session stress", function()
    for i = 1, 60 do
        W.px = 0.40 + (i % 10) / 100
        W.facing = (i * 0.3) % (2 * math.pi)
        if i % 7 == 0 then W.fire("QUEST_LOG_UPDATE") end
        if i % 13 == 0 then WorldMapFrame:Show() elseif i % 13 == 1 then WorldMapFrame:Hide() end
        W.advance(0.5)
    end
end)

scenario("macro maker: mage with a nearly full macro list", function()
    -- A mage who already keeps 17 of the 18 character macros presses "make macros".
    local savedClass, savedMacros, savedSpells = W.class, W.macros, W.spells
    W.class = "MAGE"
    W.spells = { ["Fire Blast"] = { id = 2136, cd = 8000 }, ["Frostbolt"] = { id = 116, cd = 0 },
        ["Frost Nova"] = { id = 122, cd = 25000 }, ["Arcane Explosion"] = { id = 1449, cd = 0 } }
    W.macros = {}
    for i = 1, 17 do W.macros["Mine" .. i] = "/say " .. i end
    W.chat = {}
    ns.Macros:BuildAll()
    local made, full, done = 0, 0, 0
    for _, n in ipairs({ "RF_ST", "RF_AOE", "RF_CD" }) do if W.macros[n] then made = made + 1 end end
    for _, l in ipairs(W.chat) do
        if l:find("slots are full") then full = full + 1 end
        if l:find("Macros saved") then done = done + 1 end
    end
    check(made == 1, "expected exactly one macro made in the last free slot, got " .. made)
    check(full == 1, "'slots are full' should be said once, said " .. full .. " times")
    check(done == 0, "said all three macros were saved while two did not fit")
    check(W.macros.RF_ST == nil or W.macros.RF_ST:find("Frostbolt"), "mage RF_ST has no Frostbolt")
    for i = 1, 17 do check(W.macros["Mine" .. i] == "/say " .. i, "a player macro was changed") end
    -- With room again, all three are made and the player is told so.
    W.macros = {} W.chat = {}
    ns.Macros:BuildAll()
    check(W.macros.RF_ST and W.macros.RF_AOE and W.macros.RF_CD, "free slots but macros not made")
    check(chatHas("Macros saved"), "no 'saved' message after a full save")
    W.class, W.macros, W.spells = savedClass, savedMacros, savedSpells
end)

scenario("old QuestieDB (contract too low) is refused with a warning", function()
    -- A player runs Rafeeq with an older QuestieDB. Its RequireContract does not raise: it
    -- returns false plus a message (QuestieDB docs/api.md "Contract version").
    local saved = { lib = _G.LibQuestieDB, q = _G.QuestDB, n = _G.NpcDB, ready = ns.Data.ready }
    _G.LibQuestieDB = { contractVersion = 3, minSupportedContract = 1,
        RequireContract = function(v) if v <= 3 then return true end
            return false, "QuestieDB contract mismatch" end }
    _G.QuestDB, _G.NpcDB = {}, {}
    ns.Data.ready = false
    local chatBefore = #W.chat
    W.safe(function() ns.Data:Init() end, "Rafeeq")
    check(not ns.Data.ready, "data layer marked ready on a QuestieDB with contract 3 (needs 4)")
    local warned = false
    for i = chatBefore + 1, #W.chat do if W.chat[i]:find("too old") then warned = true end end
    check(warned, "no 'QuestieDB is too old' warning for an outdated QuestieDB")
    _G.LibQuestieDB, _G.QuestDB, _G.NpcDB = saved.lib, saved.q, saved.n
    ns.Data.ready = false
    if saved.ready then
        ns.Data:Init()
        check(ns.Data.ready, "data layer did not recover with the real QuestieDB")
    end
end)

scenario("merchant: low-gold player, greys pay for the repair; empty bags stay quiet", function()
    -- a broke player with greys worth more than the repair bill
    W.bags = { [0] = { [1] = { quality = 0, hyperlink = "item:rag", price = 150, stackCount = 2 },
        [2] = { quality = 0, hyperlink = "item:bone", price = 200 } } }
    W.money, W.repairCost, W.repaired, W.sold, W.chat = 100, 450, nil, {}, {}
    MerchantFrame._shown = true
    W.fire("MERCHANT_SHOW") W.advance(2)
    check(#W.sold == 2, "expected 2 greys sold, got " .. #W.sold)
    check(W.repaired == "self", "did not repair although the greys paid for it (money " .. W.money .. ")")
    check(not chatHas("Not enough gold"), "said 'not enough gold' while greys were still being sold")
    -- the vendor closes before the sales cover the bill: no repair, no error
    W.bags = { [0] = { [1] = { quality = 0, hyperlink = "item:r1", price = 300 }, [2] = { quality = 0, hyperlink = "item:r2", price = 300 } } }
    W.money, W.repairCost, W.repaired, W.sold = 0, 500, nil, {}
    W.fire("MERCHANT_SHOW") MerchantFrame._shown = false W.advance(2)
    check(W.repaired == nil, "repaired after the vendor closed")
    -- empty bags (all slots nil) and nothing to repair: no messages at all
    MerchantFrame._shown = true
    W.bags = { [0] = {}, [1] = {} }
    W.repairCost, W.chat = 0, {}
    W.fire("MERCHANT_SHOW") W.advance(1)
    check(#W.chat == 0, "printed something with empty bags: " .. tostring(W.chat[1]))
    MerchantFrame._shown = false
end)

scenario("other races: Horde orc and Skyborne get the quests their race can take", function()
    -- An orc and a Horde Skyborne (Forever race 96, requiredRaces bit 33) look at Durotar.
    -- QuestieDB masks for Skyborne exceed 32 bits (docs/api.md "Avoid 32-bit bit operations").
    if not qdbLoaded then return end
    local saved = { race = W.race, raceId = W.raceId, faction = W.faction, map = W.map, level = W.level }
    local function hasBit(mask, b) return mask and mask ~= 0 and math.floor(mask / b) % 2 == 1 end
    local function listFor(race, raceId, map)
        W.race, W.raceId, W.faction = race, raceId, "Horde"
        ns.Data:Init()
        local ids = {}
        for _, q in ipairs(ns.Data:AvailableOnMap(map, W.level)) do ids[q.id] = true end
        return ids
    end
    W.level = 5
    local orc = listFor("Orc", 2, 1411)
    local sky = listFor("Skyborne", 96, 1411)
    local orcN, skyN, missing = 0, 0, {}
    for id in pairs(orc) do
        orcN = orcN + 1
        local races = QuestDB.Get(id, "requiredRaces")
        if hasBit(races, 8589934592) and not sky[id] then missing[#missing + 1] = id end
    end
    for id in pairs(sky) do
        skyN = skyN + 1
        local races = QuestDB.Get(id, "requiredRaces")
        check(not races or races == 0 or hasBit(races, 8589934592),
            "Skyborne offered quest " .. id .. " that excludes Skyborne (races " .. tostring(races) .. ")")
    end
    check(orcN > 0, "no quests offered to an orc in Durotar")
    check(skyN > 0, "no quests offered to a Horde Skyborne in Durotar")
    check(#missing == 0, ("Skyborne missed %d Horde quests open to Skyborne, e.g. %s"):format(#missing, tostring(missing[1])))
    -- an orc in Elwynn never gets Alliance-only quests
    for id in pairs(listFor("Orc", 2, 1429)) do
        local races = QuestDB.Get(id, "requiredRaces")
        check(not races or races == 0 or hasBit(races, 2), "orc offered Alliance-only quest " .. id)
    end
    W.race, W.raceId, W.faction, W.map, W.level = saved.race, saved.raceId, saved.faction, saved.map, saved.level
    ns.Data:Init()
    check(ns.Data.ready, "data layer did not come back for the human warrior")
end)

scenario("dungeon run + far-away quest: the arrow names the real reason", function()
    -- A human in Elwynn tracks a Teldrassil quest (other continent), then walks into a dungeon.
    if not qdbLoaded then return end
    local saved = { map = W.map, px = W.px, py = W.py, log = W.log }
    local function arrowTexts() return textOf(RafeeqArrow) end
    local qid
    for _, id in ipairs({ 456, 457, 458, 459, 3116, 916 }) do
        for _, o in ipairs(ns.Data:QuestObjectives(id)) do
            for _, p in ipairs(o.points or {}) do if p.map == 1438 then qid = id end end
        end
        if qid then break end
    end
    check(qid, "setup: no Teldrassil quest with spawn points in QuestieDB")
    if not qid then return end
    W.map, W.px, W.py = 1429, 0.48, 0.42
    W.log = { { questID = qid, title = "Teldrassil quest", level = 3, objectives = {} } }
    W.fire("QUEST_LOG_UPDATE")
    ns.Nav:SetQuest(qid) W.advance(2.5)
    local t = arrowTexts()
    check(t:find(ns.L("NAV_OTHER_CONTINENT"), 1, true), "other-continent target not explained: " .. t)
    check(not t:find(ns.L("NAV_NO_POSITION"), 1, true), "said 'position unknown' while standing in Elwynn: " .. t)
    check(t:find("Teldrassil", 1, true), "target zone missing from the label: " .. t)
    -- into a dungeon: own map, no map position, nameplates locked
    ns.Nav:SetQuest(7) W.log[2] = { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = {} }
    W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    check(arrowTexts():find("yd"), "setup: Elwynn quest has no distance")
    W.inInstance, W.instance, W.map = true, true, 291
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(2.5)
    t = arrowTexts()
    check(t:find(ns.L("NAV_NO_POSITION"), 1, true), "no 'position unknown' inside the dungeon: " .. t)
    -- fight, finish the quest in combat, leave combat, walk out
    W.enterCombat()
    W.log[2].complete = true W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    W.leaveCombat() W.advance(0.5)
    W.inInstance, W.instance, W.map = false, false, 1429
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(2.5)
    t = arrowTexts()
    check(t:find("yd") and t:find(">", 1, true), "no turn-in direction after leaving the dungeon: " .. t)
    ns.Nav:Clear()
    W.map, W.px, W.py, W.log = saved.map, saved.px, saved.py, saved.log
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
end)

scenario("abandon the tracked quest: arrow, card and pins let go of it", function()
    -- A player follows the arrow to a quest, opens its card, then abandons it from the quest log.
    if not qdbLoaded then return end
    local saved = { map = W.map, px = W.px, py = W.py, log = W.log }
    W.map, W.px, W.py = 1429, 0.48, 0.42
    W.log = {
        { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = { { text = "Kobold Vermin slain: 1/10", finished = false } } },
        { questID = 33, title = "Wolves Across the Border", level = 2, objectives = { { text = "Tough Wolf Meat: 0/8", finished = false } } },
    }
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
    ns.Nav:SetQuest(7) W.advance(2.5)
    check(RafeeqArrow:IsShown() and textOf(RafeeqArrow):find("yd"), "setup: arrow not guiding to quest 7")
    check(RafeeqGuide and RafeeqGuide:IsShown(), "setup: guide card not shown for the tracked quest")
    -- abandon: the client removes it from the log, then fires QUEST_REMOVED + QUEST_LOG_UPDATE
    table.remove(W.log, 1)
    W.fire("QUEST_REMOVED", 7) W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    local t = ns.Nav:Target()
    check(not (t and t.mode == "quest" and t.questID == 7), "arrow still guides to the abandoned quest")
    check(not (RafeeqGuide:IsShown() and textOf(RafeeqGuide):find("Kobold Camp Cleanup", 1, true)),
        "guide card still shows the abandoned quest")
    check(not textOf(RafeeqTracker):find("Kobold Camp Cleanup", 1, true), "tracker still lists the abandoned quest")
    -- a quest that is still in the log keeps working
    ns.Nav:SetQuest(33) W.advance(2.5)
    check(RafeeqArrow:IsShown(), "arrow gone for a quest still in the log")
    ns.Nav:Clear()
    W.map, W.px, W.py, W.log = saved.map, saved.px, saved.py, saved.log
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
end)

scenario("standing in a quest area, then a dungeon or a no-data quest: the card stops saying 'you are there'", function()
    -- A player reaches quest 7's kill area (card: "You are there"), then zones into a dungeon,
    -- and later switches the arrow to a quest QuestieDB has no points for.
    if not qdbLoaded then return end
    local saved = { map = W.map, px = W.px, py = W.py, log = W.log }
    local function cardText() return RafeeqGuide and RafeeqGuide:IsShown() and textOf(RafeeqGuide) or "" end
    SlashCmdList.RAFEEQ("en")
    W.map, W.px, W.py = 1429, 0.48, 0.42
    W.log = { { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = { { text = "Kobold Vermin slain: 4/10", finished = false } } } }
    W.fire("QUEST_LOG_UPDATE")
    ns.Nav:SetQuest(7) W.advance(1)
    local p = ns.Data:Nearest(ns.Nav:QuestPoints(7))
    W.px, W.py = p.x / 100 + 0.002, p.y / 100
    W.advance(2.5)
    check(cardText():find("You are there", 1, true), "setup: card has no in-area line")
    -- into a dungeon: no map position any more
    W.inInstance, W.instance, W.map = true, true, 291
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(2.5)
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
    check(textOf(RafeeqArrow):find(ns.L("NAV_NO_POSITION"), 1, true), "setup: arrow does not say position unknown")
    check(ns.Nav:Distance() == nil, "arrow still reports a distance inside the dungeon: " .. tostring(ns.Nav:Distance()))
    check(not cardText():find("You are there", 1, true), "card still says 'You are there' inside the dungeon")
    -- back out, then switch the arrow to a quest with no spawn data
    W.inInstance, W.instance, W.map = false, false, 1429
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(2.5)
    check(cardText():find("You are there", 1, true), "in-area line did not come back outside")
    W.log[2] = { questID = 999999, title = "Unknown Forever quest", level = 2, objectives = {} }
    W.fire("QUEST_LOG_UPDATE")
    ns.Nav:SetQuest(999999) W.advance(0.05)
    W.fire("QUEST_LOG_UPDATE") W.advance(2.5)
    check(ns.Nav:Distance() == nil, "no-data quest inherited the old distance: " .. tostring(ns.Nav:Distance()))
    check(not cardText():find("You are there", 1, true), "card says 'You are there' for a quest with no data")
    -- Clear really forgets the distance
    ns.Nav:SetQuest(7) W.advance(2.5)
    ns.Nav:Clear()
    check(ns.Nav:Distance() == nil, "Nav:Clear kept the last distance")
    ns.Guide:Close()
    W.map, W.px, W.py, W.log = saved.map, saved.px, saved.py, saved.log
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
    SlashCmdList.RAFEEQ("ar")
end)

scenario("old-style quest greeting, escort confirm, auto-accept quests, unfinished turn-in", function()
    local db = RafeeqDB
    local wasAccept, wasTurnIn = db.autoAccept, db.autoTurnIn
    -- greeting: one unfinished and one finished quest to hand in, plus offers
    W.greeting = { active = { { title = "Not yet", isComplete = false }, { title = "Done", isComplete = true } },
        available = { { questID = 70, isTrivial = true }, { questID = 71, isTrivial = false } } }
    W.greetingPicked = nil W.fire("QUEST_GREETING")
    check(W.greetingPicked and W.greetingPicked[1] == "active" and W.greetingPicked[2] == 2,
        "greeting: did not pick the finished quest to hand in")
    W.greeting.active = { { title = "Not yet", isComplete = false } }
    W.greetingPicked = nil W.fire("QUEST_GREETING")
    check(W.greetingPicked and W.greetingPicked[1] == "available" and W.greetingPicked[2] == 2,
        "greeting: did not skip the grey quest and take the next offer")
    W.shift = true W.greetingPicked = nil W.fire("QUEST_GREETING") W.shift = false
    check(W.greetingPicked == nil, "greeting: shift did not pause automation")
    db.autoAccept, db.autoTurnIn = false, false
    W.greeting.active = { { title = "Done", isComplete = true } }
    W.greetingPicked = nil W.fire("QUEST_GREETING")
    check(W.greetingPicked == nil, "greeting: acted with auto accept and auto turn-in off")
    db.autoAccept, db.autoTurnIn = wasAccept, wasTurnIn
    -- escort started by a party member: confirm popup
    local n = #W.accepted
    W.fire("QUEST_ACCEPT_CONFIRM", "Escortbuddy", "Help me home")
    check(W.accepted[n + 1] == "confirm", "escort confirm not accepted")
    -- quests the server auto-accepts only need acknowledging, not AcceptQuest
    W.autoAcceptQuest = true n = #W.accepted W.fire("QUEST_DETAIL")
    check(W.accepted[n + 1] == "auto" and #W.accepted == n + 1, "auto-accept quest not acknowledged once")
    W.autoAcceptQuest = false
    -- progress window for a quest that is not done yet: never press Complete
    W.completable = false W.completeClicked = nil W.fire("QUEST_PROGRESS")
    check(not W.completeClicked, "pressed Complete on an unfinished quest")
    W.completable = true W.fire("QUEST_PROGRESS")
    check(W.completeClicked, "did not press Complete on a finished quest")
    W.greeting = nil
end)

scenario("flight path and ghost run: no drift nagging, arrival kept for when you can act", function()
    -- A player takes a flight path whose route bends away from the quest, and later dies and runs
    -- back to the corpse as a ghost. Neither time can they steer toward the quest, so the drift
    -- alert must stay quiet; flying over (or ghost-walking through) the quest area must not use up
    -- the one arrival alert they get when they really get there.
    W.map, W.px, W.py, W.facing, W.speed = 1429, 0.48, 0.42, math.pi / 2, 0
    local function count(id)
        local n = 0
        for _, s in ipairs(W.sounds) do if s == id then n = n + 1 end end
        return n
    end
    ns.Nav:SetPoint(1429, 48, 30, "north") W.advance(0.2)
    -- on the gryphon, flying west for a whole minute with the target to the north
    W.sounds = {} W.taxi, W.speed = true, 30
    W.advance(60)
    check(count(846) == 0, "drift alert played " .. count(846) .. " times during a flight path")
    check(not RafeeqNavBanner:IsShown(), "drift banner shown during a flight path")
    -- the route passes over the flag (within arrival range), then lands just short of it
    W.py, W.facing = 0.305, 0 W.advance(0.5)
    check(count(8960) == 0, "arrival alert fired while flying over the point on a flight path")
    W.py = 0.33 W.advance(0.5)
    W.taxi, W.speed = false, 0 W.advance(0.5)
    W.speed = 7 W.py = 0.31 W.advance(0.5)
    check(count(8960) == 1, "no arrival alert when the player really reached the point after landing")
    W.advance(4)
    -- quest target, then die and run west to the corpse as a ghost
    ns.Nav:SetPoint(1429, 48, 20, "far north") W.advance(0.2)
    W.sounds = {} W.dead = true W.advance(1) W.dead, W.ghost = false, true
    W.facing, W.speed = math.pi / 2, 7
    W.advance(20)
    check(count(846) == 0, "drift alert played while running back as a ghost")
    W.ghost = false W.fire("PLAYER_UNGHOST") W.fire("PLAYER_ALIVE")
    -- alive again and running the wrong way: the alert is back
    W.advance(3)
    check(count(846) >= 1, "drift alert did not come back after resurrecting")
    W.speed, W.facing, W.px, W.py, W.taxi, W.dead, W.ghost = 0, 0, 0.48, 0.42, false, false, false
    ns.Nav:Clear() W.advance(4)
end)

scenario("quests whose log text is not the mob's name: arrow, pins, card and marks still work", function()
    -- Some quests word their objective their own way ("Servants of Razelikh Freed", "Test the Dried
    -- Seeds") or count any mob of a group ("Kodos Tamed"). The name never appears in the log line, and
    -- Rafeeq used to treat the objective as not needed: "no data" on the arrow, no pins, no progress.
    if not qdbLoaded then return end
    local saved = { log = W.log, plates = W.plates }
    SlashCmdList.RAFEEQ("en")
    local function play(id, title, lines)
        W.log = { { questID = id, title = title, level = W.level, objectives = lines } }
        W.fire("QUEST_LOG_UPDATE")
        ns.Nav:SetQuest(id) W.advance(1)
    end
    local function pinsFor(id)
        ns.Pins:MarkDirty()
        local n = 0
        for _, d in ipairs(ns.Pins:Collect()) do if d.questID == id then n = n + 1 end end
        return n
    end
    local function marked(name)
        W.plates = { nameplate1 = { name = name } }
        W.fire("NAME_PLATE_UNIT_ADDED", "nameplate1") W.advance(1.2)
        for _, f in ipairs(W.frames) do
            if f._shown and f.glow and f._parent == W.plates.nameplate1.frame then return f end
        end
    end
    -- object objective with its own wording
    play(877, "The Stagnant Oasis", { { text = "Test the Dried Seeds: 0/1", finished = false } })
    check(#ns.Nav:QuestPoints(877) > 0, "877: no points for a known objective")
    check(not ns.Nav:Target().noData, "877: arrow says there is no data")
    check(pinsFor(877) > 0, "877: no map pins")
    -- four objectives in their own wording: the finished ones drop out, the others stay
    local all = { { text = "Servants of Razelikh Freed: 0/1", finished = false }, { text = "Servants of Grol Freed: 0/1", finished = false },
        { text = "Servants of Allistarj Freed: 0/1", finished = false }, { text = "Servants of Sevine Freed: 0/1", finished = false } }
    play(2681, "The Stones That Bind Us", all)
    local full = #ns.Nav:QuestPoints(2681)
    check(full > 0, "2681: no points for known mobs")
    all[1] = { text = "Servants of Razelikh Freed: 1/1", finished = true }
    play(2681, "The Stones That Bind Us", all)
    local less = #ns.Nav:QuestPoints(2681)
    check(less > 0 and less < full, "2681: a finished objective still guides (" .. less .. "/" .. full .. ")")
    check(textOf(RafeeqGuide):find("1/1", 1, true), "2681: card shows no progress")
    check(not marked("Servant of Razelikh"), "2681: finished mob still marked")
    local m = marked("Servant of Grol")
    check(m and m.text:GetText() == "0/1", "2681: needed mob not marked with its progress")
    -- any mob of a group counts; the log line names none of them
    local group = QuestDB.Get(5561, "objectives")[5][1][1]
    play(5561, "Kodo Roundup", { { text = "Kodos Tamed: 2/5", finished = false } })
    check(#ns.Nav:QuestPoints(5561) > 0, "5561: no points for a group objective")
    check(textOf(RafeeqGuide):find("2/5", 1, true), "5561: card shows no progress")
    for _, npc in ipairs(group) do
        check(marked(ns.Data:NpcName(npc)), "5561: not marked: " .. tostring(ns.Data:NpcName(npc)))
    end
    -- an ordinary quest is unchanged: only the unfinished objective guides
    play(7, "Kobold Camp Cleanup", { { text = "Kobold Vermin slain: 4/10", finished = false } })
    check(#ns.Nav:QuestPoints(7) > 0, "7: ordinary quest lost its points")
    ns.Nav:Clear() ns.Guide:Close()
    W.fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
    W.log, W.plates = saved.log, saved.plates
    W.fire("QUEST_LOG_UPDATE") W.advance(1)
    SlashCmdList.RAFEEQ("ar")
end)

scenario("full quest log (25/25, three objectives each): tracker stays usable", function()
    -- A quester at the cap: 25 quests, most with several objectives. The tracker must keep the
    -- count right, stay on screen, and keep the quest you are working on visible.
    local saved = W.log
    SlashCmdList.RAFEEQ("en")
    local log = {}
    for i = 1, 25 do
        log[i] = { questID = 9000 + i, title = ("Full Log Quest %02d"):format(i), level = W.level, objectives = {
            { text = ("Alpha %d: 0/5"):format(i), finished = false },
            { text = ("Beta %d: 1/5"):format(i), finished = false },
            { text = ("Gamma %d: 2/5"):format(i), finished = false } } }
    end
    log[25].questID, log[25].title = 7, "Kobold Camp Cleanup"
    setLog(log)
    local t = textOf(RafeeqTracker)
    check(t:find("25/25", 1, true), "count is not 25/25")
    check(t:find("Full Log Quest 01", 1, true), "first quest missing")
    local h = RafeeqTracker:GetHeight() * (RafeeqTracker:GetScale() or 1)
    check(h <= 768, ("tracker is %d px tall: runs off a 768 px screen"):format(h))
    if qdbLoaded then
        ns.Nav:SetQuest(7) W.advance(1)
        t = textOf(RafeeqTracker)
        check(t:find("Kobold Camp Cleanup", 1, true), "the quest you are guided to is cut from the tracker")
        check(t:find("Kobold Vermin slain", 1, true) or t:find("Alpha 25", 1, true), "the guided quest lost its objectives")
        h = RafeeqTracker:GetHeight() * (RafeeqTracker:GetScale() or 1)
        check(h <= 768, ("with a guided quest the tracker is %d px tall"):format(h))
    end
    check(t:find("more quests", 1, true), "quests left out without saying so")
    -- a short log is unchanged: every objective shown
    setLog({ log[1], log[2] })
    t = textOf(RafeeqTracker)
    check(t:find("Gamma 2: 2/5", 1, true) and not t:find("more quests", 1, true), "a short log lost objectives")
    if qdbLoaded then ns.Nav:Clear() end
    setLog(saved)
    SlashCmdList.RAFEEQ("ar")
end)

scenario("Forever 1.60.2 in a dungeon: super-track setters are restricted, nothing breaks", function()
    -- 1.60.2 restricts C_SuperTrack setters on maps without unit positions (instances). A player with the
    -- arrow and the in-world diamond on walks into a dungeon, waits, clicks quests in the tracker (with and
    -- without quest data), then walks out: no Lua error, and the diamond comes back outside.
    local saved = { map = W.map, px = W.px, py = W.py, log = W.log, ready = ns.Data and ns.Data.ready }
    W.forever1602 = true
    W.map, W.px, W.py = 1429, 0.48, 0.42
    W.log = { { questID = 7, title = "Kobold Camp Cleanup", level = 2, objectives = {} } }
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
    if qdbLoaded then ns.Nav:SetQuest(7) W.advance(2.5) end
    W.inInstance, W.instance, W.map = true, true, 291
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(5)
    local row
    for _, f in ipairs(W.frames) do if f.questID == 7 and f._kind == "Button" and f:IsShown() then row = f end end
    check(row, "quest row button not found")
    if row then
        row:Click("LeftButton")
        if ns.Data then ns.Data.ready = false end -- the no-data path hands the quest to the game's super-track
        row:Click("LeftButton")
        if ns.Data then ns.Data.ready = saved.ready end
    end
    W.inInstance, W.instance, W.map = false, false, 1429
    W.fire("PLAYER_ENTERING_WORLD") W.fire("ZONE_CHANGED_NEW_AREA") W.advance(3)
    if qdbLoaded and ns.db.worldMarker then
        check(W.waypoint ~= nil and W.superTrackedWaypoint == true, "diamond did not come back after leaving the dungeon")
    end
    W.forever1602 = nil
    if ns.Nav then ns.Nav:Clear() end
    W.map, W.px, W.py, W.log = saved.map, saved.px, saved.py, saved.log
    W.fire("QUEST_LOG_UPDATE") W.advance(0.5)
end)

scenario("leaked globals (end of session)", function()
    for k in pairs(_G) do
        if not before[k] and not ALLOWED_GLOBALS[k] then check(false, "unexpected global: " .. tostring(k)) end
    end
end)

---------------------------------------------------------------------------
-- 4) Report
---------------------------------------------------------------------------
local failed = 0
print(("Rafeeq emulator run - QuestieDB: %s"):format(qdbLoaded and "loaded" or "not loaded"))
for _, r in ipairs(results) do
    if #r.fails == 0 then
        print("  PASS  " .. r.name)
    else
        failed = failed + 1
        print("  FAIL  " .. r.name)
        local seen = {}
        for _, f in ipairs(r.fails) do
            if not seen[f] then seen[f] = true print("        - " .. f) end
        end
    end
end
print(("%d/%d scenarios passed"):format(#results - failed, #results))
RESULT_FAILED = failed
