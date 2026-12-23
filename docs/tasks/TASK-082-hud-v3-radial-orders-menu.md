# TASK-082: HUD v3 – radial orders menu (RMB on own unit)

- **Status**: done
- **Layers**: presentation (new `OrdersMenu` control + detail card, `BattleController` input routing, `CameraRig` RMB drag vs. click), `HudModel`/new pure `OrdersMenuModel`, localisation, tests, docs. Role: **presentation-engineer**.
- **Depends on**: **TASK-076**, **TASK-081c** (the last orders to offer; soft: TASK-080 targeting bar + toast, TASK-078 popup suppression, TASK-081 umbrella)
- **Tags**: tactical-rules
- **Model**: opus (input arbitration with camera drag, screen-space follow, targeting mode)
- **Topic**: Tactical rules

## Goal

Right-click (without dragging) on an own unit opens the six-segment radial orders menu from README section 04 ([hud-elementy.html](../design/hud_v3/hud-elementy.html), icons in [icons.svg](../design/hud_v3/icons.svg)); keys 1–6 trigger the slots; the detail card explains the hovered order.

## Design

- **Geometry** exactly as the README: 400×400 canvas, six trapezoids (inner vertex r 84, outer 160, 3 px gaps, points listed in the README), inner dashed hex r 75, tick ring r 168→172 every 5° (→178 every 30°), key numbers 1–6 at r 190, drop shadow. Pure `OrdersMenuGeometry` (segment polygons, label centres, hit test point → segment index) with unit tests. Drawn in `_draw`; icons from `icons.svg` converted to `Curve`/polyline drawing or imported as SVG textures (check Godot SVG import; stroke 24×24).
- **States**: normal / hover (fill+stroke faction colour, ink dark) / disabled / hover-disabled (reddish) with colours from the README; cursor not-allowed on disabled.
- **Follow**: menu centre = `camera.unproject_position(unit)` every frame (clamped inside the viewport); detail card 272 px at x + 206, flips left near the edge: tab `ROZKAZ` (faction colour, red when disabled) + `[n]`, title, description, `▸` effects, footer `KOSZT` / cost or `NIEDOSTĘPNE` + reason; with no hover: unit summary and "Wybierz rozkaz…".
- **Input**: RMB click (press-release without drag beyond a threshold) on an own unit opens it; RMB drag keeps rotating the camera; 1–6 and LMB on a segment trigger; Esc / LMB elsewhere closes; opening hides the hover card. Triggering Move enters the existing move selection; blind fire (and any targeted order) enters a targeting mode: hexes in range highlighted in `#e2c069` (fill .16, ring .6), LMB fires, RMB/Esc cancels, using TASK-080's targeting bar. The menu issues only commands from TASK-081 via `GameSimulation.execute()`; availability, cost, reason and texts come from a pure `OrdersMenuModel` (queried from the core's `validate()`), never from view rules.
- Existing RMB behaviour (deselect) is kept when the click is not on an own unit.

## Acceptance criteria (testable)

- [x] `OrdersMenuGeometry`: hit-test at each label centre returns its slot; points in the gaps, inside r < 84 or > 160 return none.
- [x] `OrdersMenuModel`: six slots per unit class in the README order, slot 3 depends on class, disabled slots carry the `validate()` reason, costs from data.
- [x] Input test: click vs. drag threshold; 1–6 keys; Esc closes; commands only through `GameSimulation.execute()`; enemy/AI-turn units don't open it.
- [x] Menu follows a moving camera (test with a fake projection); stays on screen.
- [x] Targeting mode: highlighted set equals the legal targets of the command; cancel leaves state unchanged.
- [x] Strings in en + pl; `tools/check.sh` passes; screenshot hook for the open menu; README screenshot unaffected unless visible.

## Playtest (for the human)

1. RMB-click an own unit: ring appears on it and follows the camera when you pan/rotate; RMB-drag still rotates without opening the menu.
2. Hover each segment: detail card updates; disabled ones show the reason in red; keys 1–6 work.
3. Use blind fire: range highlight, LMB fires, Esc cancels.

## Player manual

Orders menu, keys 1–6, targeting mode, each order (from TASK-081).

## Out of scope

Order rules (TASK-081), order visuals (smoke, camo, trenches).

## Implementation notes

Built 2026-12-23 (overnight queue, presentation-engineer).

**What was built**
- `src/presentation/orders_menu_model.gd` (`OrdersMenuModel`, pure): six slots per unit in the README order (1 Move, 2 Blind fire, 3 class order, 4 Resupply, 5 Dig in, 6 Camouflage); slot 3 = the first of Smoke / Ambush / Scoot the order data gives the unit's class, else the class's usual one shown disabled (self-propelled artillery: Scoot). Availability = `OrderRules.availability()` (the commands' `validate()` / `unit_problem()`), Move = `MoveUnitCommand.validate()`; a targeted order with no legal target is disabled (`no_targets`, Scoot `unreachable`). Reason / description / effect / cost texts from GDD "UI texts (for TASK-082)"; range, bonus, modifier and Scoot budget come from `data/orders/*.tres`. `targets()` = every candidate hex whose command validates (reach for Move / Scoot, the range disc for Blind fire / Smoke); `command()` builds the command of a slot.
- `src/presentation/orders_menu_controller.gd` (`OrdersMenuController`, Node): open / close, click and key routing (1–6, keypad 1–6, Esc), the targeting mode, follow (injected projection + viewport size, so tests use fakes). Every command goes through `GameSimulation.execute()`.
- `src/presentation/ui/order_icons.gd` (`OrderIcons`): the eight `icons.svg` paths, rasterised at runtime with `Image.load_svg_from_string` (2x, white, tinted by the ring's ink colour; no import step, no new asset).
- `RadialRing` (shared with the target ring): draws OrderIcons, a translated label may break lines with `|` (`OSTRZAŁ|NA OŚLEP`), optional clickable centre (`center_pressed`). `RingDetailCard`: effect rows without a value are plain `▸` sentences (with `args`, mixed case, wrapped, bullet on the first line); the footer value is no longer upper-cased (mockup: `1 amunicja · kończy akcję`, reason `Wymaga drogi lub miasta`). `MapView.show_order_targets()`: fill + ring in `#e2c069` (.16 / .6).
- `BattleController`: `_setup_orders_menu()`, click routing (orders menu → target ring → select / move / deselect), keys, Esc order, fire support / end turn reset it, target tag + path preview hidden while it is open or targeting; toast + "rejected" cue on a refused target, order cue on an accepted order. Screenshot hook `debug_enemy_in_blind_range`.
- `tools/screenshot.gd`: `SCREENSHOT_SHOTS=orders:<unit>[-<slot>]` (camera centred on the unit, menu open, slot hovered) and `order_target:<unit>[-<slot>]` (targeting mode; default slot 2 moves the nearest enemy into Blind fire range first), saved as `<out>_<state>_<argument>.png`.
- Strings en + pl in `assets/i18n/strings.csv`; docs/MANUAL.md (Unit orders, Screen → Orders menu / Unit ring / Unit card, Controls).
- Tests: `tests/unit/test_orders_menu_model.gd` (14), `tests/unit/test_orders_menu_controller.gd` (18), `tests/unit/test_order_icons.gd` (5), `test_camera_rig.gd` +1 (RMB click vs. drag threshold). The geometry criterion is covered by the existing `test_radial_ring_geometry.gd` (TASK-089b already built the README geometry as `RadialRingGeometry`).

**Decisions**
- [NIGHT DECISION] No separate `OrdersMenuGeometry`: `RadialRingGeometry` (TASK-089b) already is the pure README §04 geometry with the hit-test tests the criterion asks for (label centres, gaps, r < 84, r > 160); the orders menu reuses it, `RadialRing` and `RingDetailCard`.
- [NIGHT DECISION] RMB click vs. drag stays in `CameraRig` (it already emits `clicked` only for a press-release under `CameraMath.DRAG_THRESHOLD`); a new rig test pins the RMB case.
- [NIGHT DECISION] RMB on an own unit now opens the orders menu instead of the target ring's INFO-only ring (TASK-089b). The own unit's full card stays reachable: a click in the ring's centre (labelled UNIT, as the mockup's `JEDNOSTKA`) toggles the unit card in place of the summary. The target ring on enemies is unchanged.
- [NIGHT DECISION] Opening the menu selects the unit (its reach shows under the ring); Move closes the menu and leaves the unit selected, so the next LMB moves it (the existing move selection).
- [NIGHT DECISION] Targeting highlight = exactly the legal targets (every hex whose command validates), as the acceptance criterion says – for Blind fire the enemies in range, not the whole range disc of README "Interactions"; Smoke shows the whole 1–2 disc, Scoot the free hexes in reach. A LMB on another hex toasts the `validate()` reason and keeps the mode.
- [NIGHT DECISION] The target ring's band is wider than the attack ring's (0.76–0.98 of the hex instead of 0.86–0.98): at .6 alpha the thin pale-gold ring was invisible on sunlit fields at battle zoom (checked in the screenshot); colour and alphas are the README's.
- [NIGHT DECISION] Disabled slot clicked / key pressed: it is hovered (red card with the reason), no toast and no command.
- [NIGHT DECISION] Costs: OrderDefinition has no cost field, so the cost line is derived: ACTION OF THE TURN (+ `· 1 CP` when the side is command-limited and the order would spend a point – `per_order_points` or the unit not yet activated), MOVEMENT POINTS for Move, FREE AFTER FIRING for Scoot (GDD table); numbers in the `▸` lines come from the order data.
- [NIGHT DECISION] Resupply / Camouflage have no data or rules: always disabled with the GDD reasons ("Needs the ammunition rules …", "Needs fog of war …").
- [NIGHT DECISION] The detail card keeps the target ring's placement (x + 206, flips left at the edge); like the target ring it may overlap the minimap when the unit is in the right half.

**Deviations from the mockup** (screenshots `.screenshots/orders_orders_2.png`, `_orders_3-3.png`, `_orders_4-3.png`, `_order_target_2.png`)
- English labels are one or two lines (`BLIND|FIRE`, `SMOKE|SCREEN`, `CAMO-|FLAGE`); the Polish ones copy the mockup's breaks.
- Label size 11 px (the shared RadialRing of TASK-089b) instead of 10.5 px.
- Unit markers below the ring show through the hole and the semi-transparent disabled segments (as the mockup's map does).

**Review fixes (round 1)**: the RingDetailCard footer is upper case again for every card except the orders menu (its details set `footer_mixed_case`), so the target ring and staff map ring keep their casing (test in `test_order_icons.gd`); the Smoke / Scoot descriptions take their numbers from the data (`description_args`: Smoke range max, Scoot `move_budget`; strings en + pl with `%d`, test that a changed budget changes the text); new `tests/unit/test_battle_orders_arbitration.gd` (BattleController built from its script without the scene: Esc closes the menu / leaves targeting before the deselect, keys 1–6 reach the menu, ending the turn resets it). The fire-support toggle reset is not covered there: entering fire support needs the HUD (toast / targeting bar / action bar) and the MapView, which only the full scene builds (~seconds per test); the call is one line next to the target ring's close. Move reachability stays in `OrdersMenuModel.reason_code` via `MoveUnitCommand.validate()` per reachable hex: MoveUnitCommand only has a private `_reach()` and OrderRules has no move query, and changing core is out of the presentation scope.

**Test results**: `tools/check.sh` green (lint, 4544 tests, 0 failed, tool tests passed). HUD-only: no perf suite; the default README shot does not open the menu, so `docs/images/gameplay.png` was not refreshed.

**Playtest (human)**
1. Start a battle (`tools/run_windows.sh`). Right-click (no drag) your M1A2: the ring opens on it, keys 1–6 outside, UNIT in the centre, the tank selected; pan (WASD), rotate (Q/E or right-drag) and zoom – the ring stays on the tank and stays whole at the screen edge. A right-drag starting on the tank rotates the camera and does not open the menu.
2. Hover each segment: it fills blue, the card beside it shows ORDER [n], title, description, `▸` lines and COST. Hover Resupply / Camouflage: dark red segment, red tab, UNAVAILABLE + reason. Click the UNIT centre: the full unit card; click again: back to the summary.
3. Press 5 (Dig in): the menu closes, the order cue plays, the unit card / tags show it dug in; reopen: Dig in and Blind fire now say "Already acted this turn.", Move "No movement left.".
4. Another tank: press 3 (Smoke screen): the targeting bar `SMOKE SCREEN · … · Select a hex in range` and pale-gold hexes 1–2 around the tank; Esc (or right-click) cancels with nothing changed; press 3 again and left-click a gold hex – the order is given (smoke visuals are out of scope).
5. With an enemy 1–2 hexes from a tank or squad: 2 (Blind fire) marks only that enemy; left-click an empty hex → toast "No enemy in that hex.", the mode stays; left-click the enemy → the strike plays.
6. Infantry: 3 = Ambush (immediate). Homar-K: 3 = Scoot disabled ("Fire first."); attack with it, reopen: Scoot enabled, gold hexes within 2 MP, click one → it relocates.
7. Right-click an enemy: the target ring (ATTACK / INFO) as before; right-click the ground: deselect as before; 1 (Move) closes the menu and the next left-click moves the unit.
8. Switch to Polish: labels `OSTRZAŁ / NA OŚLEP`, `UZUPEŁ- / NIENIE`, `MASKO- / WANIE`, card tab `ROZKAZ`, `KOSZT`, `NIEDOSTĘPNE`.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
