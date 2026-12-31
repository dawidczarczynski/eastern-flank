# TASK-346d: HUD v4 (4/8): battle time line, unit ribbon, minimap and enemy turn

- **Status**: done
- **Layers**: presentation
- **Depends on**: TASK-346a, TASK-346b, TASK-210
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Time line", "Ribbon", "Enemy turn", "Minimap"); docs/design/hud_v4/hud_and_map.html
- **Model**: opus
- **Topic**: HUD v4

## Goal

The battle is commanded from one ribbon and one time line, and the picture stays free of panels.

## Context

The battle switches to the new frame at once, without a developer switch (decided by the human 2026-12-30): this task removes the turn bar, unit card, terrain card, READY bar and the old `BattleMinimap` with its zoom strip. Parts whose new look comes with 346e and 346f (orders ring, move and fire drawing, deployment marks, pause menu, result) keep their look, fitted around the new frame. TASK-327 asked for a lighter battle HUD: this task covers its panels, markers by distance stay there.

## Acceptance criteria (testable)

- [x] Ribbon: own units with drawing, name and strength dots; the selected one grows and shows weapons, move and range; units that have acted are dimmed; a click selects and centres the unit. With 60 units they are grouped by platoon and the ribbon still fits 1280 px.
- [x] End turn is always at the right end; it says how many units can still act.
- [x] NATO is blue and Russia red also when the player leads Russia; own rectangle, enemy diamond (screenshot from the Russian side).
- [x] Time line: turn and turn limit, the goals as dots with owner, coming events in amber.
- [x] Minimap 272 x 184 px from the real land cover, water, roads and buildings of the map, framed on units and goals; `M` or the corner button shows the whole map 528 px wide; a click on a unit selects it, a click on the ground moves the camera; no zoom strip.
- [x] Enemy turn: red tone at the edges, events written on the map and in at most two lines at the bottom left; hidden enemy units are never revealed by the ribbon, the log or the minimap (test).
- [x] The ribbon and minimap are redrawn only when their data changes.
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Play three turns on `suwalki_battle` (the new HUD is the only one, decided by the human 2026-12-30).
2. Find a chosen unit from the ribbon and from the minimap.
3. Watch an enemy turn: you can say afterwards what was hit.

## Player manual

Battle screen, minimap, keys (`M`).

## Out of scope

- Orders and fire on the map (346e). Tactical fog rules (TASK-007).

## Implementation notes

Playtested by the human 2026-12-31; frame suite measured the same day.

**Parts** (`src/presentation/battle_hud/`). Pure models with tests: `BattleKnowledge` (the one filter for hidden enemies, used by ribbon, log and minimap), `BattleNames`, `BattleRibbonModel` (a slot per unit up to 10 units, above that per platoon), `BattleTimeLineModel`, `BattleTurnLog`, `BattleFactsText`, `BattleMinimapFrame`. Views: `BattleHud`, `BattleRibbon` (extends `HudRibbon`), `BattleMinimap`, `BattleMinimapBake` (roads and houses, baked once on a worker; the land cover is coloured on the GPU), `BattleTurnNotes` (arcs, rings and words on the map). `BattleController` only passes state, selection and events. The ribbon and the minimap compare their data and redraw only on a change (tests count the redraws).

**Removed** with their tests: `minimap_strip`, `zoom_scale`, `tick_ruler`, `ready_blocks`, `terrain_panel`, `operation_label`, `screen_decor` (+ shader), `unit_strip_model`.

**Fixed on the way**: when the AI moves first, the HUD was refreshed from a state ahead of the picture, so a loss was seen in the ribbon before it was played. `_refresh_hud` now waits for the events, and the goal dots keep their owner until the enemy's turn is over.

| Old place | New place |
|---|---|
| Turn bar: sides, turn, limit | Time line (flags and the enemy unit count are gone) |
| READY blocks | "n of m can act" beside End turn |
| C2 points | "Commands left" beside End turn |
| END TURN, Enter | Right end of the ribbon, Enter |
| Hamburger | Menu, top left (same `BattleMenu`, Esc) |
| RESET VIEW | Start view, top left (Home) |
| SAVE MATCH | Save, top left (F5) |
| OBJECTIVES | Goals, top left, campaign only (O) |
| FIRE SUPPORT | Button at the top left with counter and reason (F) |
| RESET PLACES | Same row, during deployment |
| START BATTLE | The End turn button during deployment |
| DESELECT | No button: Esc or right click |
| Unit card | The grown slot of the ribbon |
| Unit and terrain strips under the cursor | One line of facts over the ribbon; the path cost stays in the tag at the cursor |
| Operation name | Tooltip of Menu, loading screen |
| Mission line | Under the time line, click opens the briefing |
| Minimap zoom strip | Gone; the wheel over the minimap zooms, `N` arrow turns north, Start view goes back |
| Minimap collapse | `M` or the corner button: units / whole map |
| Turn banner | "Russia moves" / "Your turn" under the time line |
| Toast, targeting bar | Under the time line |
| Result, report to staff | Unchanged (346f) |

**Deviations from the mock-up**
- Coming events are only those the rules know: the last turn and own smoke clearing. There are no reinforcements or dusk in battle data.
- The log says "hits: n, strength x of y": the rules count hits, not lost vehicles. The unit data has no ammunition, so the ribbon shows none.
- No "Continue" after the enemy turn: the two-line summary stays until the player's first move or shot.
- A click on an enemy on the minimap centres the camera and selects nothing (an enemy cannot be selected).
- Above 24 units the minimap marks are drawn at 65 % size.
- Old look kept: unit tags and rings on the map (TASK-327), targeting bar and orders ring (346e), briefing and result (346f).

**Screenshots** in `.screenshots/346d_*`: 1280x720 (`1280_*`), 1440x900 in Polish (`1440_pl_*`), 1920x1080 as Russia (`russia_*`), 1920x1080 at 150 % in Polish (`150_pl_*`), 60 units at 1280 (`60units_*`).

**Known flaws**
- With 60 units the minimap marks of one side lie over each other; a click takes the nearest.
- A platoon slot keeps the platoon's vehicle drawing when a squad member is chosen.
- The screenshot tool stages the enemy turn over a selected unit, so its reach is still drawn there; in play it is cleared.

**Fixed 2026-12-31**: the words of a note on the map were cut when the unit stood at the left edge of the screen; `BattleTurnNotes.place_words` keeps them whole (tests). The screenshot tool's new full-screen window applies to pictures only, not to frame measurements: it changed the measured viewport (1080 instead of 1061 lines) and nothing was compared.

**Frame suite** (`tools/perf.sh --suite --quality=ultra --compare --record`, RX 580, 1920x1061): exit 0, no view more than +0.17 ms, draws -1 to -13 %, no new compile, no hitch regression.

| View | avg ms (before) | draws (change) | hitch ms (before) |
|---|---|---|---|
| start | 15.10 (14.94) | 633 (-72) | 15.6 (15.3) |
| overview | 12.11 (12.01) | 491 (-74) | 12.5 (13.2) |
| mid | 17.82 (17.65) | 889 (-72) | 19.8 (20.0) |
| shore | 15.75 (15.62) | 834 (-79) | 16.2 (16.7) |
| in_forest | 22.72 (22.59) | 808 (-78) | 24.9 (24.9) |
| crop_field | 16.60 (16.53) | 623 (-72) | 19.2 (20.9) |
| village | 15.52 (15.43) | 655 (-69) | 17.9 (16.0) |
| first_fight | 17.42 (17.42) | 747 (-69) | 18.1 (25.0) |
| stress | 20.35 (20.41) | 1024 (-55) | 84.9 (99.0) |
| town | 17.18 (17.14) | 970 (-13) | 29.0 (29.0) |
| scene_estate_main | 15.37 (15.39) | 740 (-6) | 18.1 (18.0) |
| scene_estate_200 | 15.69 (15.64) | 751 (-13) | 18.3 (17.9) |
| scene_estate_700 | 15.34 (15.24) | 779 (-12) | 15.6 (16.1) |
| scene_estate_1500 | 15.32 (15.22) | 753 (-15) | 15.6 (15.6) |
| scene_estate_street | 16.16 (16.04) | 777 (-19) | 16.6 (16.5) |
| scene_lake_main | 20.58 (20.59) | 994 (-6) | 22.1 (23.4) |
| scene_lake_200 | 20.96 (20.91) | 965 (-13) | 22.7 (21.7) |
| scene_lake_700 | 19.49 (19.39) | 976 (-12) | 20.7 (19.9) |

**Checks**: `tools/check.sh` ran twice, each time with one wall-clock test red out of about 5350, a different one each time (`test_plan_jobs_of_the_densest_tile_stay_within_50_ms`, then `test_a_camera_jump_shows_the_crops_within_the_range_in_the_first_frame`). Both passed when run alone; `test_the_shrub_masks_build_once_and_fast` failed once in two such runs. All three are timing tests of layers this task does not touch.
