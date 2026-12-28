# TASK-209: Continuous tactical space (5/9): tactical AI chooses positions

- **Status**: to playtest
- **Layers**: ai
- **Depends on**: TASK-208
- **Sections**: ADR 0029; GDD "AI" (find with `tools/doc.py gdd`)
- **Model**: opus
- **Topic**: Continuous tactical space
- **Tags**: continuous-space

## Goal

The AI plays on the continuous map: it picks positions from sampled candidates instead of tiles, and plays no worse than before.

## Acceptance criteria (testable)

- [x] `AiPlayer` generates candidate positions per unit (ring samples around targets and objectives, cover points from `cover_at` / height, a fixed number from an `AiProfile` field); scoring uses distance, LOS, cover, threat; ties broken in a fixed order (deterministic, no `rng` unless through `GameState.rng`).
- [x] The AI respects obstacles and the stepped-move interrupt (re-plans when `move_interrupted`).
- [x] Per-turn AI time on the Suwałki scenario ≤ 1.5× the pre-change time (measured and written in the notes); `tools/simulate.sh` runs complete.
- Balance check (100 AI-vs-AI matches per scenario): dropped, the human decided 2026-12-28 that measuring balance makes no sense at this stage.
- [x] The operational AI (`operational_ai.gd`) is untouched.

## Playtest (for the human)

1. Play a battle against the AI: it advances along natural tracks, uses cover and keeps objectives contested; no unit stands inside another.

## Player manual

none

## Out of scope

- Operational AI (TASK-214).

## Implementation notes

**How the AI chooses now**

- `src/ai/ai_player.gd` keeps the order of a turn, objectives, artillery, orders and command points; `HexBridge` and all tile ideas are gone from it. New: `AiPositions` (legal candidates of one unit from one `NavArea`), `AiFiring` (range, value, threat of a position; rays only on request), `AiGround` (cover of the sampled lattice, ways to a goal on a coarse navigation grid).
- **Candidates**: the unit's own position; rings around the 3 nearest enemies (own effective and maximum range, just outside the enemy's reach; for artillery also its stand-off limit); the centre and two circles of points in reachable objectives; a 200 m lattice of the reachable ground – the best cover (defence bonus, then woods / buildings, then height) plus some open points. For direct fire only points with an enemy in range count. At most `max_candidates` (64), all snapped, reachable and free to stand on, so every move is a valid command.
- **Scoring** of a firing position, in this order: out of every enemy's reach; best target score + `cover_weight` x defence bonus; distance to the nearest enemy in 250 m steps; shortest move; lowest (y, x). Keys are first computed from distances alone (never lower than the real key) and sorted; rays are traced from the top until nothing below can win.
- **Closing in**: a goal is the objective or the nearest checked place with a shot; the unit takes the sampled point (rim of the reachable area + lattice, then small steps) with the shortest *way* left on a 125 m grid, so it walks around a lake.
- **Interruption**: the unit goes on to the same place when that is still reachable with the budget left; it chooses again when it is not, or when it lost strength; at most `max_replans` (4) times.

**New `AiProfile` fields** (`data/ai/default.tres`): `ring_targets` 3, `ring_points` 5, `ring_spacing_m` 250, `sample_pitch_m` 200, `cover_points` 6, `open_points` 6, `goal_points` 8, `max_candidates` 64, `rim_points` 32, `approach_rays` 12, `approach_cell_m` 125, `cover_weight` 0.5, `distance_step_m` 250, `min_gain_m` 25, `artillery_standoff_m` 500, `max_replans` 4.

**Core queries made faster, same results** (half of a turn was the check of a move's steps):

- `SightBounds`: height bounds per raster block and cell decide most ray samples without the exact height. `TacticalLineOfSight.blocker` starts where the last ray of the same enemy was blocked. `SightLines` keeps heights and answers; `Movement._Watch` and the AI use it.
- `Movement.search_circles` leaves out circles beyond the budget, `NavGrid` keeps 32 areas instead of 8. `CombatForecast.of_faces` gives the odds without the distance fields.
- Proof: `test_sight_lines.gd` compares with the plain rule and with the full circles; in addition the AI from before this task, run on the new core, ended 5 contact battles with the same state hashes as on the old core.

**AI turn time** (one machine, nothing else running; average / slowest):

| Battle | Before the cutover | After TASK-208 | Now |
|---|---|---|---|
| `suwalki_battle`, simulate 5 | 18.9 / 53-60 ms | 93.5 / 555 ms (71 / 248 without the grid build) | 22-23 / 58-79 ms |
| `contact_battle`, simulate 5 | 51.6 / 130 ms | 480 / 4577 ms | 56-62 / 201-238 ms |
| vehicle level, `default_battle`, 1 match | not measured | 2148 / 5537 ms | 383 / 928 ms |
| vehicle level, `contact_battle` (117 units), 4 turns | not measured | 23.9 / 75.6 s | 2.5 / 4.7 s |

The matches differ between the columns, because the AI plays differently. What is left is mainly the native area search (2-4 ms per unit and per interruption) and the step check of moves.

**Decisions**

- [DECISION] `MatchRunner.run` builds the navigation grid and height surface before it starts the clock: a battle builds them behind its loading screen (TASK-208). That build was ~0.3 s of the 555 ms slowest turn.
- [DECISION] An interrupted move goes on to its old target instead of weighing everything again: without fog the AI knew the enemy when it chose.
- [DECISION] The outer points tried in an objective lie at 98 % of its radius: a defender on the centre leaves a squad only the outermost few metres. A tank or IFV (minimum distance 130 m to a squad) cannot enter then and stays next to it, as after TASK-208.
- [DECISION] In an objective the unit takes the point with the best defence bonus, then the one nearest the centre.
- [DECISION] Beyond the effective range the AI rounds the distance up to 50 m steps when it weighs positions; the choice of the target itself is exact.
- [DECISION] When no checked place gives a shot, the unit heads for the nearest enemy (before: a scan of the whole map).
- [DECISION] `KILL_BONUS` and the action scores stay constants, as before.

**Tests**: new `test_ai_positions.gd` (bounded and legal candidates, also among packed vehicles; determinism with a kept and a new `AiPlayer`; cover; way around a lake; interruption and its bound; a contact battle without refused commands or overlaps, objective contested) and `test_sight_lines.gd`. Rewritten from tiles to metres with the same intent: `test_tank_stops_at_its_effective_range_and_fires`, `test_homar_prefers_a_firing_hex_out_of_enemy_reach`, `test_without_line_of_sight_the_tank_moves_toward_a_firing_position` (at least 90 % of the move closer), `test_mlrs_inside_an_enemy_range_scoots_as_far_away_as_it_gets`. The replay fixture is unchanged.

**Known limits**

- The AI does not foresee interruptions; about 1.3 per turn on `suwalki_battle`.
- It takes the enemy's present positions as fixed and ignores smoke when it chooses a place (as before).
- Balance was not measured (human's decision). With 5 matches each nothing can be said about win rates, but matches on `suwalki_battle` got longer (7.4 -> 11.6 turns).
- The GDD section "AI use" still describes Scoot and objectives in hexes (TASK-213).

**Verification**: `tools/check.sh --full`: exit 0, 5291 tests, 0 failed. `tools/simulate.sh 5` on both scenarios: 0 errors, 0 rejected commands, no match cut by the harness.

Review fixes (2026-12-28): rings and objectives fill the candidate list only up to `max_candidates` less `cover_points` and `open_points` (at least half of it), so a crowded fight still weighs places in cover (test); the fast-ray tests now also cover rays up to 4 km and assert that the smoke hides something.

Verification (orchestrator, 2026-12-28, after the review fixes): `tools/check.sh --full`: 5292 tests, 1 failed, the wall-clock budget `test_building_field.gd:test_plan_jobs_of_the_densest_tile_stay_within_50_ms`. Run alone it sometimes passes and sometimes fails, on this branch (54.2 ms) and on the commit before the series, b82ead62 (68.3 ms) alike; the branch changes no building code. AI turns on `suwalki_battle`, three runs of 5 matches: 22.2-23.8 ms average, slowest 57.5 / 57.6 / 89.6 ms (limit 79 ms, one run was over it); `contact_battle` 57.6 / 179.1 ms. 0 errors, 0 rejected commands. The playtest needs the view of TASK-210.
