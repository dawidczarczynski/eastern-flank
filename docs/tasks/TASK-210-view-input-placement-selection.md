# TASK-210: Continuous tactical space (6/9): view – selection, placement and orders by clicking a point

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-208
- **Sections**: ADR 0029; ARCHITECTURE "Unit visuals"; docs/design/ mockups (battle HUD)
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

The player picks units, places them and gives orders by clicking any point of the ground.

## Acceptance criteria (testable)

- [ ] `BattleController` ray-casts the mouse to the terrain (`TerrainSurface`) and passes a snapped `Vector2` to commands; hover / click no longer go through `Hex.from_world`; clicking a unit marker still selects it (`UnitView.marker_hit`).
- [ ] Deployment (scenario start): the player places units freely inside the deployment area with spacing enforced (ghost model, red when invalid, reason shown); verified by a headless input test of the pure placement helper.
- [ ] A move order: hovering shows the planned track (smoothed polyline) and its cost, the click gives the order (human, 2026-12-28); right click / Esc deselects and so drops the plan; an unreachable point shows the reason.
- [ ] Units face their movement direction; the facing of a stopped unit is kept; unit models and markers stand on `TerrainSurface` height.
- [ ] No game rule in the view (rule 3); a test that the controller only issues commands.
- [ ] Mockup comparison for any changed HUD part (screenshot Read, deviations stated); if a new element has no mockup, `/design-ui` first.

## Deployment screen (decided by the human, 2026-12-28)

Variant A of `docs/design/hud_v3/battle_deployment.html` (spec: `docs/design/hud_v3/README.md` §10): units are picked on the map, no new panel. The enemy is hidden until START BATTLE.

## Playtest (for the human)

1. Start a battle, place a unit at a free spot; select a unit, hover and click a point 300 m away – the track bends around a lake; the unit slides along it and ends exactly at the clicked point.
2. Place two units almost on top of each other – the second is refused with a reason.

## Player manual

Controls table: selecting, placing, move orders (by `game-designer`, in TASK-213).

## Out of scope

- Reach and range overlays (TASK-211), terrain planners (TASK-212).

## Implementation notes

### What was built

- **Input by point.** `BattleController._pick` casts the ray to the drawn ground (`MapView.pick_point`), `BattleCursor` (`src/presentation/battle_cursor.gd`) snaps it with `TacticalSpace`. Order of the pick: unit marker, model box (`UnitView.model_hit`), footprint circle, bare ground; hover and click share it. Attack, move, scoot, smoke, blind fire and fire support get that point or unit. `HexBridge` stays only for drawing and numbers: tile highlights, range overlay, minimap dots, wreck and damage marks, shown movement points (211, 212).
- **Move preview.** `MovePreviewModel` (pure) turns the hovered point into track, cost or a reason; `MovePreview` draws it with the staff map's route ribbon and marks ("Armed line", amber target, "2.5 / 3 MP" chip; red cross and reason). `Movement.refusal` gives the reason codes. A click issues the order at once, as before.
- **Facing.** Views take the heading from `Unit.facing` and keep the last one; `MoveAnimation` runs at one speed along the whole polyline, vehicles pivot only at sharp bends.
- **Deployment phase (core).** `DeploymentArea`, `Deployment`, the commands `BeginDeployment`, `DeployUnit`, `ResetDeployment`, `EndDeployment`; `GameState.deploying`; margin `deployment_margin_m` = 300 in `data/battle/movement.tres`.
- **Deployment screen** (mockup variant A). `DeploymentScreen`, `DeploymentModel`, `DeploymentMarks`, `DeploymentAreaView`, `deployment_area.gdshader`; `BattleHud.set_deployment(view)`, `BattleMinimap.set_outline`, `CameraRig.left_is_tool`. It asks `Deployment.check` for the verdict and issues only the four commands.
- **Tools.** `tools/screenshot.gd` shots `deploy:<area|clear|too_close|blocked_ground|outside_area|start>`, `move:<unit>-<track|refusal code>`, `pair:<a>-<b>`.

### Decisions

- [DECISION] The area is the convex hull of the side's setup places plus 300 m, cut back from the enemy. The phase is opened by a recorded command, so replay version 3 stays. Deploying does not capture; reset is one command.
- [DECISION] The phase is on only through `BattleOptions.deployment_requested` (main menu, campaign session, contact debug). AI sides, simulations, fixtures, tools and plain screenshots do not have it. Where `BeginDeploymentCommand` does not validate (no area, possible in contact battles) the battle starts at turn 1 as before.
- [DECISION] Right click on ground or Esc deselects, which cancels the planned move. Right click on an own unit still opens the radial menu; drags stay with the camera. In deployment both put the picked unit back; with nothing picked Esc opens the menu.
- [DECISION] A click inside the selected unit's own footprint is a click on the unit, not a tiny move.
- [DECISION] No preview over units, in targeting, with an open menu, in fire support or in deployment. The tile hover is hidden while a move is planned.
- [DECISION] Drawn corners are rounded by at most 20 m; the unit drives the real corner. Vehicles pivot at bends over 0.6 rad. Moves shorter than a tile take 0.8 s.
- [DECISION] Enemy views are built concealed (no label, damage smoke or flattened grass) and hidden until the start; the minimap shows the own side only. A refusal caused by a hidden enemy reads BLOCKED GROUND without detail.
- [DECISION] With a unit selected, a hover no longer rebuilds the range overlay: its content does not depend on the cursor, and the rebuild cost about 8 ms per change of the hovered unit.

### Numbers

Hover, Suwalki battle, headless, 400 cursor points per camera distance (every one a new point): pick 0.2-0.3 ms on average (max 0.8), preview with HUD strips 0.9-1.2 ms (p95 2.5, max 3.6). At most once per frame, only when the snapped point or unit changed. Before the range overlay fix: p95 10.5 ms.

### Deviations from the mockup

- OBJECTIVES stays visible during the phase in a campaign; GRID, RESET VIEW and FIRE SUPPORT icons are hidden (keys G and Home work).
- The hex rings of units that are not picked, and the hex grid, stay until TASK-211 / 212.

### Review (2026-12-28)

- Fixed, with tests: a map click with the menu or the briefing open placed the unit in hand; a click on another own unit now takes that one; the enemy unit count was readable behind the campaign briefing; the drawn move line stayed when fire support was switched on (no test of the redraw itself). `Deployment.nearest_legal` was used by tests only and is removed.
- Added tests: pick order, hidden enemy and its reveal in `BattleController`, Esc / right click, end position and heading of `UnitView`.
- [DECISION] (human, 2026-12-28) Move orders stay as built: the track with its cost shows on hover and the first click gives the order, no confirmation.

### Left for later tasks

- TASK-211: reach, range and target highlights still per tile; the marker of an interrupted move; hex ring markers of units; order texts that give ranges in hexes.
- TASK-212: terrain strip and minimap hover by tile, wreck tiles (`WreckField.adopt`), the `HexBridge` calls of the minimap, damage history, scenario preview and unit popups.
- TASK-213: manual (selecting, placing, move orders, deployment phase).
- `tools/perf.sh --suite --compare` was not run by the implementing agent (the orchestrator runs it).
