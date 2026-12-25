# Changelog

## v0.10.7-beta1 - 2026-12-25
- Clicking a quest in the tracker inside a dungeon no longer throws a Lua error on WoW: Forever 1.60.2 (no quest data installed).

## v0.10.6-beta1 - 2026-12-21
- Full quest log: the tracker now stays on screen, keeps the quest you are guided to in view (with its objectives), and says how many quests did not fit.

## v0.10.5-beta1 - 2026-12-17
- Fixed: quests that word their objective differently (for example The Stagnant Oasis or The Stones That Bind Us) showed 'no data' on the arrow and had no map pins; they now guide you and show progress
- Fixed: quests where any mob of a group counts (for example Kodo Roundup) now mark every one of those mobs

## v0.10.4-beta1 - 2026-12-13
- Arrow: no more 'off course' alerts while on a flight path or running back as a ghost
- Arrow: flying over a quest area no longer uses up the arrival alert you get when you really get there

## v0.10.3-beta1 - 2026-12-03
- Fixed: the quest card no longer says "You are there" after you switch to a quest with no map data or clear the arrow.

## v0.10.2-beta1 - 2026-11-28
- Abandoning the quest the arrow is guiding to now clears the arrow and its guide card.

## v0.10.1-beta1 - 2026-11-27
- Arrow: a quest on another continent now says "Target is on another continent" and names the zone, instead of "Your position is unknown here".

## v0.10.0-beta1 - 2026-11-26
- New: works with MapWise. "Guide me" opens a MapWise route for the quest or point, and Rafeeq's arrow steps aside while MapWise guides. If MapWise cannot route (for example in combat), Rafeeq guides you itself.
- Rafeeq and MapWise no longer fight over the in-world diamond: while a MapWise route runs, Rafeeq leaves it alone.
- Fixed: quest pins stay in place when a map addon resizes the world map.
- Removed: the AzerothGPS hand-off. Guidance now goes through MapWise.

## v0.9.7-beta1 - 2026-11-26
- Fixed: Skyborne characters now get quest suggestions and pins for quests their race can take (they saw almost none).

## v0.9.6-beta1 - 2026-11-25
- Auto-repair no longer says 'not enough gold' when the grey items being sold would pay for it - it repairs as soon as the sales finish.

## v0.9.5-beta1 - 2026-11-24
- Macro maker: when your character macro list is full, Rafeeq now says so once and no longer claims all three macros were saved

## v0.9.4-beta1 - 2026-11-23
- Fixed: with an outdated QuestieDB, Rafeeq now tells you to update it instead of running with missing data

## v0.9.3-beta1 - 2026-11-22
- Fixed: the in-world diamond could vanish from the screen while its pin stayed on the map and minimap (the game moved its tracking to a quest, or the setting or the waypoint was reset) - Rafeeq now puts it back within a second

## v0.9.2-beta1 - 2026-11-22
- Fixed: after a /reload (or with an old AzerothGPS route), choosing a quest added Rafeeq's stop next to the old one and AzerothGPS's fastest order could send you to the old stop first - the old route is now always cleared first

## v0.9.1-beta1 - 2026-11-22
- Clicking a quest in the tracker now chooses it: its card, the arrow, the diamond and the AzerothGPS route all go to that quest; Shift-click only shows its card

## v0.9.0-beta1 - 2026-11-22
- The quest card is now its own window: drag it anywhere, resize it from the corner grip, close it with X (position and size are saved)
- Click a quest in the tracker to open its card; Shift-click starts the arrow and route, Ctrl-click collapses, right-click opens the quest log
- The options window title shows the Rafeeq version

## v0.8.1-beta1 - 2026-11-22
- Fixed: with AzerothGPS routing, Rafeeq's straight-line arrow and drift alert could contradict AzerothGPS's road directions when its arrow window was off - Rafeeq's arrow now steps aside whenever AzerothGPS has the route

## v0.8.0-beta1 - 2026-11-22
- New: road routes with AzerothGPS (optional) - every Rafeeq target becomes an AzerothGPS stop, so you get a route that follows the roads and its turn-by-turn arrow; Rafeeq's arrow steps aside and the step-by-step card moves under AzerothGPS's arrow (option: Road route via AzerothGPS)

## v0.7.0-beta1 - 2026-11-22
- New: quest marks on nameplates - skull with progress on mobs you must kill, a bag on mobs that drop what you need, ! and ? on quest givers and turn-ins
- New: optional glow on quest mobs - choose the style (soft, ring, pulse), colour and strength in /rf
- Rafeeq turns on enemy and friendly NPC nameplates and sets nameplate range to 41 yards (can be turned off)
- Options window now uses two columns

## v0.6.1-beta1 - 2026-11-22
- New: Blizzard's in-world diamond marker sits on the arrow's target and moves with it when you track another quest or reach a closer objective (option: In-world diamond marker - it turns on showInGameNavigation for you)
- Fixed: release notes containing a semicolon could not be uploaded to CurseForge (v0.6.0-beta1 was published on GitHub only)

## v0.6.0-beta1 - 2026-11-22
- New: Blizzard's in-world diamond marker now sits on the arrow's target and moves with it - track another quest, or reach a closer objective, and the diamond follows (option: In-world diamond marker; turns on showInGameNavigation for you)

## v0.5.0-beta1 - 2026-11-21
- New: step-by-step card under the arrow - Kill / Collect (and who drops it) / Use / Turn in, with a 3D model of the mob or the item icon and live progress, in English or Arabic
- New: inside the objective area the arrow stops steering and says you are there (and hints that targets may be inside a cave or building)
- Map and minimap pins are clearer: coloured rings per objective type, and overlapping pins merge into one with a count
- Arabic multi-line text now wraps in the right order

## v0.4.1-beta1 - 2026-11-21
- Fixed: the arrow could show a stale 'Turn left/right' hint when the quest has no location data or your position is unknown - it now says why there is no direction
- Fixed: quest pins only appeared on the exact zone map - they now show on any map that contains them (city, zone and continent maps)
- The arrow names the target's zone when it is not the zone you are in (e.g. 'Hidden Enemies - Durotar')

## v0.4.0-beta1 - 2026-11-21
- New: auto-run guidance - the arrow says which way to turn, alerts you on arrival and warns when you run off course (all optional)
- Fixed: arrival banner could stay on screen after the arrow cleared
- Fixed: re-targeting the same spot did not announce arrival again

## v0.3.0 - 2026-11-20
- Language is now your choice: first-run picker, options tabs and a quick switch on the tracker header
- Fixed: tracker could error after a level-up while showing the time-to-level line
- Grey items are sold one by one so no sale is dropped
- Optional guild-bank repairs
