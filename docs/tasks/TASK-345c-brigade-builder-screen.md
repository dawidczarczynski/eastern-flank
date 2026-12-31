# TASK-345c: Brigade builder (3/6): builder screen, drag and drop

- **Status**: in progress
- **Layers**: presentation
- **Depends on**: TASK-345a, TASK-345b, TASK-346a, TASK-346b
- **Sections**: docs/design/hud_v4/README.md; docs/design/hud_v4/brigade-builder.html; docs/design/proposals/brigade-saved-list.html (variant A); GDD "Brigades (brigade builder, planned – TASK-345a to 345f)"; ARCHITECTURE "Localization"
- **Model**: sonnet
- **Topic**: Two-layer game

## Goal

The player builds a brigade by dragging units into slots, sees what it costs and saves it.

## Context

Part of the brigade builder: 345a (rules) → 345b (saved templates, ready-made brigades) → **345c (screen)** → 345d (Skirmish) and 345e (Campaign) → 345f. The design was accepted by the human on 2026-12-28 (version 8): available units on the left by category, the brigade with its slots in the middle, drawing and values of the unit under the cursor on the right, points line on top.

## Acceptance criteria (testable)

- [ ] Dragging a unit from the list into a free slot adds it; onto a taken slot replaces; from slot to slot swaps; out of the slots or back to the list removes; a drop on the wrong row goes to the first free slot of the unit's own row.
- [ ] Without dragging: a click on a unit adds it, ✕ on a slot removes it; keys Enter (add), Delete (remove), Ctrl+Z (undo, at least 30 steps).
- [ ] While dragging, the fitting slots are lit, other rows are dimmed and the points line shows the cost; a drop that breaks a rule is refused with the reason ("20 points too many", "More than 60 units").
- [ ] A unit that no longer fits is dimmed in the list with its price in red.
- [ ] The right side shows drawing, attack, armour, speed, range, and units and points per slot, from the unit data.
- [ ] "Start from" loads a ready-made brigade; Clear empties the slots; both can be undone.
- [ ] Save asks for a name only the first time; a taken name asks before replacing; the player's saved brigades can be loaded and deleted. A template broken by an update opens with its problems shown and can not fight until fixed.
- [ ] Rules come only from `Brigade` (345a); a test drives the pure view model through every action above.
- [ ] The Support row is not shown until one of its units exists (TASK-347a to 347c).
- [ ] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [ ] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

## Playtest (for the human)

1. Build a brigade of your own in under a minute without reading the manual.
2. Try to put in too much: the reason is clear.
3. Save it, leave, come back and load it.

## Player manual

New chapter: building and saving a brigade.

## Out of scope

- Rules and prices (345a, 345b). Where the screen is opened from in Skirmish (345d) and Campaign (345e).

## Decisions

- 2026-12-28 (human): drag and drop with slots; units on the left by category, slots in the middle; technical drawings instead of 3D renders; small controls; the game logo beside Back.
- 2026-12-28 **[ASSUMPTION]**: until 345d the screen is reachable from the main menu, without "Fight".
- 2026-12-31 (needed by 345d): the screen takes a point limit (250 or 350, default 350) and a faction from its caller, and goes back to that caller with the chosen brigade.
- 2026-12-31 **[ASSUMPTION, chosen by the agent in the autonomous run, the human has not seen it]**: the player's saved brigades are behind a button "Open" between Clear and Save: a list standing on the ribbon, right-aligned, 330 px wide (`docs/design/proposals/brigade-saved-list.html`, variant A). A row: name, units, points; a click loads it (can be undone), ✕ asks in the row "Delete X?" with Delete / Keep; a broken one shows its first problem in red instead of the units; only brigades of the shown faction; files that can not be read are listed dimmed as "Can not be read". A taken name asks in the same place: "You already have a brigade called X." Replace it / Cancel. The problems of the brigade on the screen stand in red under the slots, and Fight is dimmed until they are gone. Reason: a line of buttons under "Start from" (variant B) wraps after four or five brigades and has no room for points, problems and delete.

## Implementation notes

_Not started._
