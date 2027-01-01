# TASK-362: Units move at their real speed in the battle

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-210
- **Sections**: GDD "Unit feel"
- **Model**: opus
- **Topic**: Battle presentation
- **Tags**: battle, units, animation

## Goal

Human, 2027-01-01: units crossed 250 m in 0.8 s (about 1,100 km/h). They move at a realistic speed; the player can speed time up, skip, and give orders to other units meanwhile. The enemy's moves play at the same speed, without the limit of 8 s.

## Acceptance criteria

- [x] Vehicles drive at 40 km/h and infantry walks at 6 km/h, with real ramps; never faster than that at ×1.
- [x] Moves of different units run side by side; what one unit does keeps its order (a shot ordered after a move waits for the arrival).
- [x] While own units only drive, other units take orders; a shot, the end of a turn and the enemy's turn still hold the player up.
- [x] T switches ×1, ×4 and ×16 (stored in the settings), Space brings all moving units to their destination; both also work in the enemy's turn.
- [x] The enemy's moves have the chosen speed; only shots keep the limits of 8 and 15 s.
- [x] Steps, wheels, tracks in the ground and dust fit the real speed.

## Playtest (for the human)

1. Start a battle and move a tank about 500 m: it pulls away slowly, drives at about 40 km/h (about 50 s) and brakes.
2. While it drives, select another unit and move it: both drive at the same time.
3. Order the first tank to fire while it still drives: it fires after it has arrived.
4. Press T twice: ×4 and ×16. Press Space: all stand at their destinations.
5. End the turn: the enemy's units drive side by side at the same speed; T and Space work.
6. Look at infantry and at a truck close up: steps, wheels and tyre marks fit the speed.

## Player manual

Controls table, "How a turn goes", "While animations are playing".

## Out of scope

- The button for the speed on the screen: TASK-363 (waits for the human's choice of a variant).

## Implementation notes

- `MoveAnimation`: `VEHICLE_KMH`, `WALK_KMH`; `run_time` / `run_progress` put the ramps on top of the cruise time, so that no run exceeds cruise speed.
- `EventQueue.pop_ready(running)` decides what may start (ARCHITECTURE, "View-only annotations"); at most 16 units move at once.
- `BattleController`: `_are_orders_blocked()` (input, marks on the ground) and `_is_state_ahead()` (numbers in the HUD) replace most uses of `_is_playing_events()`.
- The marks of tracks follow the unit itself (`UnitView.move_path_time`) instead of a second tween.
- Space: TASK-361 plans Space for "Leave". While a unit is moving, Space skips; otherwise it is free for "Leave".
- Measured in the arena on the RX 580: tank and Rosomak 40.2 km/h, infantry 6.0 km/h, all three at the same time; a shot ordered meanwhile waited; the skip left every unit exactly at its destination.
- Frame suite HIGH, `--compare` exit 0: at most +0.49 ms (town 16.28 ms), no compiles, e.g. start 13.78, mid 16.96, in_forest 19.71, stress 20.73 ms. The +27 draws of the battle views (0 in the terrain viewer) fit the zoom row of TASK-360, which was not recorded; this task draws nothing new in these views. The suite's units stand still, so many moving units are not measured.
