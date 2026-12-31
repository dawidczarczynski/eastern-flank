# TASK-346e: HUD v4 (5/8): move and fire orders drawn on the map

- **Status**: done
- **Layers**: presentation
- **Depends on**: TASK-346d, TASK-211
- **Sections**: ADR 0057; docs/design/hud_v4/README.md ("Battle, move", "Battle, fire"); docs/design/hud_v4/hud_and_map.html (Orders, Fire)
- **Model**: opus
- **Topic**: HUD v4

## Goal

The player sees the result of an order at the target before giving it.

## Context

TASK-210 and TASK-211 build the function (free positions, smooth reach, ranges); this task gives them the accepted look. The frame of the battle HUD (ribbon, time line, minimap, enemy turn) is the only one since TASK-346d, which removed the old bars without a developer switch (decided by the human 2026-12-30); what is left of the old look here are the orders ring, the target ring and tag, the targeting bar and the tag of the planned move.

**Decided by the human 2026-12-31**
- The arc has five orders: 1 Move, 2 Fire, 3 the class order (smoke / ambush / scoot), 4 Dig in, 5 Blind fire (the mock-up's Resupply has no rules yet). Resupply and Camouflage are not shown until they have rules.
- A left click on an enemy aims: it opens the fire view with the forecast. The Fire button, Enter or a second click on the same target fires; Esc, Back or a right click returns. A single click never fires.

## Acceptance criteria (testable)

- [x] Orders stand in an arc beside the selected unit, keys 1 to 5; an order that is not possible is dimmed and says why.
- [x] Move: reach area, track to the pointed place, parts seen by a known enemy in red; at the cursor the cost in metres, the ground and "seen by"; an unreachable place shows its reason.
- [x] Fire: area the unit sees, range rings every 1 km, hit chance as a ring around the target with the forecast beside it, the place where a forest blocks the line.
- [x] All numbers come from the same core functions the commands use (test: forecast shown = forecast of the core for the same state).
- [x] Nothing on the map covers the selected unit or the target; labels do not overlap each other.
- [x] The old widgets for orders and fire (orders ring, target ring and tag, targeting bar, tag of the planned move) and their tests are removed.
- [x] Screenshots at 1280x720, 1440x900 and 1920x1080, and at HUD size 150 % at 1920x1080, read next to the mock-up; no overlap or cut text; deviations stated.
- [x] Every new text goes through `tr()` with English and Polish rows in `assets/i18n/strings.csv`.
- [ ] (exit 3 for a hitch the parent commit has too, see Implementation notes) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Order a move around a lake and past an enemy: the red part of the track is where the enemy sees you.
2. Fire at a unit behind a forest: the blocked place is shown.
3. Play one battle to the end without the manual.

## Player manual

Orders, move and fire display, keys.

## Out of scope

- Rules of orders and fire.

## Implementation notes

Playtested by the human 2026-12-31.

**Parts** (all in `src/presentation/`): `battle_orders_controller.gd` (the order in use, its target, clicks and keys; asks the scene through callables), `battle_hud/battle_orders_model.gd` (five slots with reasons, targets, commands, one line of facts per order), `battle_hud/battle_fire_model.gd` (cards of a shot and of a smoke screen), `battle_hud/battle_hud_places.gd` (placement: no overlap, nothing over the unit or the target), `battle_hud/track_exposure.gd` (which points of the track enemies see, on a worker thread), `battle_hud/battle_order_arc.gd`, `battle_fire_card.gd`, `battle_order_marks.gd` (views), `ui/hud_order_arc.gd` (the arc shared with the staff map), `ui/placement_tag.gd` (what the deployment phase kept of the target tag), `debug_places.gd`. `MapOverlays` still draws the ground: it now has circles in the side's colour, blue bands, thinner lines and labels at the effective and maximum range.

**Core**: one read-only function, `SightLines.first_block(from, to)` = where and by what (forest, buildings, ground, smoke) a ray is blocked; tested to agree with `has_line_of_sight`. "Seen" on a track is `SightLines.trace(enemy, point)`, the ray `Movement` asks after each 25 m step; the preview asks it every 15 m or less. No rule, balance value, rng use or command changed.

**Old place -> new place**

| Before | Now |
| --- | --- |
| Right click on an own unit: ring of six orders | Arc of five beside the selected unit, keys 1-5 |
| Detail card of the ring | Line over the ribbon while an order is pointed at; the reason stands under a dimmed order |
| Left click on an enemy fires | Left click aims; second click, Enter or the Fire button fires |
| Right click on an enemy: ring ATTACK / INFO | Click on the enemy: forecast; INFO: line over the ribbon while it is pointed at |
| Tag at the cursor over a target | Hit chance at the enemy, all of them while Fire waits; the card when aimed at |
| Bar "BLIND FIRE / CONFIRM / CANCEL" | One line under the time line; card with button and Back |
| Blind fire, smoke, fire support: one click | Aim, then a second click / Enter / button; Scoot stays one click, it is a move |
| Move cost "1.4 / 3 MP" on a panel | "310 m of 1250 m" with the ground and who sees the place |
| Red cross with "STOPPED: ..." | The same words in the look of the turn notes, 5 s |
| Range circles whenever a unit is selected | While Fire is in use or pointed at (nothing selected: the hovered unit, as before) |

**Removed**: `target_ring_controller`, `target_ring_model`, `orders_menu_controller`, `orders_menu_model`, `move_preview`, `unit_popup_model`, `portrait_renderer`, `ui/targeting_bar`, `ui/target_tag`, `ui/unit_popup`, the forecast texts of `HudModel`, `REJECT_TOASTS`, the `portrait_msaa` quality switch, 77 unused rows of `strings.csv` and the tests of these parts. `RadialRing`, `RingDetailCard`, `RadialRingGeometry` stay: the staff map's order ring uses them.

**Deviations from the mock-up**: slot 5 is Blind fire and there is no Resupply (decision above); the arc carries a reason line; the shot's dashed arc does not move; a place beyond this turn says so instead of counting turns; the old unit tags and unit circles stay until TASK-327; the target is not marked on the minimap; valid targets keep their circles in the move view; the effective and maximum range have labels; a "Destroyed" row appears when that chance is 0.5 % or more; the card stands up-left of the target only when that place is free. The arc hides while an order waits for its target. Red on a track means that a known enemy sees the place (the criterion of this task). It is not the whole interrupt rule: a move can also stop because it comes into an enemy's range, and an enemy that already saw the start does not stop it.

**Screenshots rendered**: 1280x720, 1440x900 (Polish), 1920x1080, and 1920x1080 at HUD size 150 %.

**Known flaws**: with the unit off the screen there is no arc (the keys work; the ribbon brings the camera). In the arena the player now sees the ribbon for both sides (`BattleKnowledge.viewer` follows the side on turn). The blocked mark follows the rule's land cover: where the cover says forest but few trees are drawn (e.g. 220-300 m along the Abrams ray at the farm in `suwalki_battle`), "Blocked by forest" stands on what looks like open ground. The seen area can reach up to 144 m past that mark, because the rule never lets cover near either end block.

**Frame suite** (`tools/perf.sh --suite --quality=ultra --compare --record`, RX 580, 1920x1061, 2026-12-31): **exit 3**, for one single-frame hitch in `first_fight` (22.2 ms, was 18.1). Averages the same or lower in every view (0 to -0.63 ms), draws 0 to -2 %, no compile. Every other view passes. The hitch is not from this task: `first_fight` alone, measured in turns on the parent commit and on this one, gave 19.6, 18.4, 29.5, 28.3 ms on the parent (one more run left out: 633 ms with 2 compiles) and 26.4, 29.0, 23.5, 18.2, 19.4 ms here. The recorded 18.1 was a lucky run. Three earlier suite runs also ended with exit 3, only for hitches, in different views each time; the computer was in use during the first two.

| View | avg ms (before) | draws (change) | hitch ms (before) |
|---|---|---|---|
| start | 14.87 (15.10) | 633 (+0) | 15.15 (15.6) |
| overview | 11.85 (12.11) | 491 (+0) | 12.29 (12.5) |
| mid | 17.56 (17.82) | 889 (+0) | 19.60 (19.8) |
| shore | 15.48 (15.75) | 834 (+0) | 16.16 (16.2) |
| in_forest | 22.09 (22.72) | 808 (+0) | 24.98 (24.9) |
| crop_field | 16.34 (16.60) | 623 (+0) | 19.27 (19.2) |
| village | 15.26 (15.52) | 655 (+0) | 17.65 (17.9) |
| first_fight | 17.30 (17.42) | 735 (-12) | 22.16 (18.1) |
| stress | 20.35 (20.35) | 1010 (-14) | 86.14 (84.9) |
| town | 16.90 (17.18) | 970 (+0) | 28.92 (29.0) |
| scene_estate_main | 15.16 (15.37) | 740 (+0) | 16.52 (18.1) |
| scene_estate_200 | 15.52 (15.69) | 751 (+0) | 15.82 (18.3) |
| scene_estate_700 | 15.10 (15.34) | 779 (+0) | 15.52 (15.6) |
| scene_estate_1500 | 15.10 (15.32) | 753 (+0) | 15.59 (15.6) |
| scene_estate_street | 15.87 (16.16) | 777 (+0) | 16.36 (16.6) |
| scene_lake_main | 20.37 (20.58) | 994 (+0) | 23.07 (22.1) |
| scene_lake_200 | 20.74 (20.96) | 965 (+0) | 21.47 (22.7) |
| scene_lake_700 | 19.29 (19.49) | 976 (+0) | 19.57 (20.7) |

**Checks**: `tools/check.sh` on this work plus the first part of 346h: green, 5333 tests, 0 failed. The runs before the commit were not: 5332 tests, 1 failed, `test_building_mask.gd:test_window_updates_stay_within_1_ms_a_frame`, a time budget in code this task does not touch; alone on a quiet machine the file passes. An earlier run failed 4 tests, all time budgets in untouched code.
