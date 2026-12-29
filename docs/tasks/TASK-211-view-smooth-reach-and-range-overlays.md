# TASK-211: Continuous tactical space (7/9): view – smooth reach area, range circles, movement animation

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-208, TASK-210
- **Sections**: ADR 0029; docs/design/ mockups (battle HUD, range overlay)
- **Model**: sonnet
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

Every unit's reach and range is drawn as a smooth shape on the ground, and units move along their tracks.

## Acceptance criteria (testable)

- [ ] Reach: the `reachable_area` boundary drawn as a soft ground decal (`OverlayGeometry`), bent by terrain and obstacles; `RangeOverlayModel` and `RangeText` switch from tile sets to metres and polygons (pure model tests).
- [ ] Weapon range: a circle (or arc by facing, if the unit type has a firing arc) with LOS-blocked parts dimmed; targets in range highlighted.
- [ ] Movement: `unit_moved.path` plays as a constant-speed slide along the smoothed polyline with the model turning along it; `move_interrupted` stops it at `stopped_at` with a short marker.
- [ ] Tile-shaped hover / selection decals are gone from the battle (the grid toggle G draws nothing in battle after TASK-213, see there).
- [ ] 60 FPS budget kept: reach polygons are rebuilt only when the selection or budget changes (measured; numbers in the notes).
- [ ] Screenshots Read next to the mockup (selected unit, reach, range, an interrupted move); deviations stated.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Select a unit: a smooth reach area, bent by forest and water, and a range circle; hover an enemy – the forecast shows the metre distance.
2. Order a move past an enemy: the unit stops when it spots the enemy.

## Player manual

Reach and range display (by `game-designer`, in TASK-213).

## Out of scope

- Terrain look code (TASK-212).

## Implementation notes

**What is drawn** (`MapOverlays`, a `GroundSheet` per layer: one MultiMesh grid laid on a height texture of the lattice by its shader)
- Reach: `Movement.reachable` as a mask of navigation cells, smoothed in the shader (`ReachField`; mipmaps from afar), blue fill and ice outline of HUD v4, lakes and other units left open. The tile outline and the dim over the rest of the map are gone.
- Range (`RangeOverlayModel`, metres): effective, paler maximum, dashed minimum of artillery, rings every kilometre (at most 5) with labels. No unit type has a firing arc, so there are only circles. Direct fire: `RangeSight`, 192 directions of real `SightLines` rays, seen ground lighter and blocked ground dimmed.
- Targets: circles round the units (red attack, amber order); Blind fire and Smoke show the band they may be aimed in, Scoot its reach; the cursor's circle is at the exact point, red when the command would refuse it.
- `UnitMark`: footprint circle with a facing wedge, one draw instead of two (ring and fill).
- `move_interrupted`: red cross and the reason for 5 s or until the next events play. Only for the player's units.
- Texts: metres / km everywhere in the battle HUD; terrain strip tab TERRAIN, minimap strip `POS x·y` (km from the west and north edges).

**Decisions**
- Sight rays run on a worker thread: ~350 ms for a tank on Suwalki, which in slices would have cost 3 ms of every frame for 2 s. The worker asks `TacticalMap.sight_copy()`, because `SightBounds` learn while they answer and the rules and the AI use the original. The shading appears a moment after the circles; the last 8 shapes are kept.
- Orders use `OrdersMenuModel.targeting()` instead of candidate tiles; whether Move / Scoot / Smoke are possible is asked with 16 directions of real `validate()` calls.

**Timings** (Suwalki, main thread): reach 0.3-3.5 ms, range 0.1-0.2 ms, both only when the selection, budget or positions change; loading +67 ms (height texture, sight copy).

**Deviations from HUD v4**: fills and lines are hidden by trees, so inside a forest the reach shows only in gaps. Hit chance ring, forecast, "seen by" and red track parts are TASK-346e.

**Checks**: `tools/check.sh --full` 5353 tests; only wall-clock budgets failed (other ones in each run: building_field, shrub masks, building_mask, journal window), all passed when run alone. Frame suite (ULTRA): averages -0.33 to +0.19 ms against TASK-212, draws lower. `--compare` exits 3 on the worst single frame of `first_fight` (25-30 ms, was 18.9). It is not this task's: in five alternating runs each, the parent commit reached 29.0 and 30.5 ms (frame 2, GPU time) and this one at most 22.1 ms, with equal averages. The human was using the computer (browser open) during all runs. The recorded `first_fight` row therefore has a high hitch value (25.0 ms).

**Left for TASK-213**: `HexBridge` (wrecks, debug hooks, tests), the terrain strip's tile (terrain rules are per tile), hex wording in the rest of MANUAL.
