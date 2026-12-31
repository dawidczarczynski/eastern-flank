# TASK-345c: Brigade builder (3/6): builder screen, drag and drop

- **Status**: to playtest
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

- [x] Dragging a unit from the list into a free slot adds it; onto a taken slot replaces; from slot to slot swaps; out of the slots or back to the list removes; a drop on the wrong row goes to the first free slot of the unit's own row.
- [x] Without dragging: a click on a unit adds it, ✕ on a slot removes it; keys Enter (add), Delete (remove), Ctrl+Z (undo, at least 30 steps).
- [x] While dragging, the fitting slots are lit, other rows are dimmed and the points line shows the cost; a drop that breaks a rule is refused with the reason ("20 points too many", "More than 60 units").
- [x] A unit that no longer fits is dimmed in the list with its price in red.
- [x] The right side shows drawing, attack, armour, speed, range, and units and points per slot, from the unit data.
- [x] "Start from" loads a ready-made brigade; Clear empties the slots; both can be undone.
- [x] Save asks for a name only the first time; a taken name asks before replacing; the player's saved brigades can be loaded and deleted. A template broken by an update opens with its problems shown and can not fight until fixed.
- [x] Rules come only from `Brigade` (345a); a test drives the pure view model through every action above.
- [x] The Support row is not shown until one of its units exists (TASK-347a to 347c).
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.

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

Built 2026-12-31 in the worktree; status "to playtest" until the human has played it.

- `src/presentation/brigade_builder/`: `BrigadeBuilderModel` (pure: brigade, name, 50 undo steps, what a drop would do, saving through `BrigadeStore`), `BrigadeBuilderScreen` and its parts (slot, unit row, points line, unit panel, saved panel, drawing, words with the Polish plural forms).
- Entry: main menu "Brigades" (`MenuBrigadesPage`): Poland or Russia with `MenuSideCard` (it now takes its captioned lines) and the side's drawings on the ribbon, then the builder over the menu without "Fight".
- For 345d: `BrigadeBuilderScreen.new(faction, budget = -1, store_dir)`, `can_fight = true`, signals `back_requested` and `brigade_chosen(brigade, name)`.
- Screenshots: `SCREENSHOT_SCENE=menu SCREENSHOT_SHOTS=brigade:<state>` (`tools/screenshot_brigade.gd`). `SCREENSHOT_HUD_SIZE` now also works for menu pages.
- Values: attack, armour, speed and range (maximum) are those of the unit with the detachment's id, so a mechanised platoon shows its carrier, as the mock-up does.

Deviations from the mock-up:

- Background: the menu's theatre picture, darkened, instead of the blurred battle picture (not a game asset); the ribbon is not blurred.
- A unit dragged from a slot onto another row goes to the first free slot of its row (acceptance criterion; the mock-up removes it), and let go on a gap between slots it stays (the mock-up removes it). Only outside the rows of slots does it remove.
- A change that takes nothing further over a limit is allowed, so a brigade broken by an update can be fixed by replacing.
- The first Save always asks for the name, filled in with what the name field holds. The name field is 160 px (mock-up 200) so the four "Start from" choices fit in one line in Polish, and takes 40 characters (mock-up 20).
- "Fight" is dimmed only for problems; with an empty brigade it says why.
- "Start from" has the four ready-made brigades of the side (mock-up: sample names). No Support row.
- The saved list takes no keyboard focus by itself; a question focuses the answer that loses nothing.
- The whole screen needs about 1200 x 700 px at the chosen HUD size: 150 % on a 1280x720 window does not fit.


Tests: `test_brigade_builder_model.gd` and `test_brigade_builder_screen.gd`, 31 tests, 0 failed. Real mouse and key events were also pushed once through a headless viewport (click, drag from the list and from a slot, drag out, ✕, Ctrl+Z, Tab, Enter, Esc). `tools/check.sh` (2026-12-31, load average about 7): 5441 tests, 6 failed, all wall-clock budgets in code this task does not touch. Rerun alone: two still fail, `test_building_field` 10 km jump (2065 ms, budget 2 s) and `test_real_scale_suwalki` shrub masks (3328 ms); the other files pass.

**After the review** (all found by reading, each with a test): one name may be used once per side (`BrigadeStore.name_taken` takes the faction), because "Replace it" could destroy a brigade of the other side that the list does not show; a question closes when the brigade or its name changes, before it could replace a brigade it had not asked about; undo keeps the name a brigade was saved under; undo, Delete, Clear and a window resize end a drag; Esc in the name field only leaves the field. New: **Back asks before an unsaved brigade is lost** ("This brigade is not saved." Leave without saving / Stay), in the place of the other questions; not in the mock-up.

Final `tools/check.sh` after the fixes and the merge with master (load average about 8): 5447 tests, 3 failed, all wall-clock budgets (`test_building_field` twice, `test_staff_map_journal_window` once); rerun alone: `test_building_field` 30 / 0, `test_staff_map_journal_window` 10 / 0.
