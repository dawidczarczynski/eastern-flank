# TASK-081c: Ambush reaction strike, Scoot and AI use of orders (core + ai)

- **Status**: done
- **Layers**: core, ai (+ data `.tres`); no presentation
- **Depends on**: TASK-081b
- **Sections**: GDD "Unit orders", GDD "Combat" (incl. "Per-element rolls"); ARCHITECTURE "Events"
- **Model**: opus (a strike triggered inside another command's move, rng order, AI changes)
- **Topic**: Tactical rules
- **Tags**: tactical-rules

## Goal

Infantry can wait in ambush for a free first strike, rocket artillery can relocate after firing, and the AI uses Dig in, Ambush and Scoot without upsetting balance.

## Acceptance criteria (testable)

- [x] Data: `data/orders/ambush.tres` (infantry, `attack_modifier` +1 for counters) and `scoot.tres` (MLRS, `move_budget` 2).
- [x] `AmbushCommand` (`order_ambush {unit_id}`): sets `ambush`, slot state and `moves_left = 0` as in 081a; rejects `already_ambushing`, `order_not_available` (tank, MLRS), common codes.
- [x] Counter bonus: an ambushing infantry counterattack uses attack +1 (attack 4 vs defence 2 → margin 3 instead of 2); the forecast shows it; non-ambushing units unchanged.
- [x] Reaction strike: after `unit_moved`, every enemy ambusher (ascending id) adjacent to the mover's **end hex** strikes once, no counter, normal roll (`hp` draws), `unit_attacked {reaction: true}`, then its `ambush` is cleared (`unit_order_cleared {reason: &"spent"}`); passing through an adjacent hex does not trigger; a dead mover ends the command (`unit_died`, `BattleRules.after_strike` as in a normal strike, may end the game; later ambushers do not fire).
- [x] Reaction strikes ignore the mover's command points and do not set the ambusher's `has_attacked`; an ambusher with no line of sight (never for adjacent hexes) or a friendly mover never triggers.
- [x] Ambush clears when the unit moves, at the owner's next turn start (`reason: &"turn_started"`), or when spent; a dug unit keeps `dug` while ambushing.
- [x] `ScootCommand` (`order_scoot {unit_id, target}`): valid only for an MLRS that fired this turn (`has_attacked` and `slot_order` empty or `blind_fire`); moves it by a path costing ≤ 2 movement points (forest costs 3 → out of reach), sets `scoot_used`, `moves_left = 0`, emits `unit_moved` and `unit_order_issued {order: &"scoot"}`; no extra command point or slot.
- [x] Scoot rejections: `not_fired`, `already_scooted`, `unreachable` (further than 2 points, occupied or own hex), `order_not_available` (not MLRS), common codes. Capturing an objective hex on arrival works as for a move.
- [x] Codec round trip for both commands; scripted match with an ambush reaction and a scoot replays to identical snapshots twice.
- [x] AI uses: infantry or tank on an objective hex it already holds, not attacked, not dug → Dig in; infantry already dug there with a free slot → Ambush; an MLRS that fired from a hex within an enemy's maximum range → Scoot to the reachable hex (≤ 2 points) farthest from the nearest enemy, ties lowest (y, x). It never uses Smoke or Blind fire. AI orders consume no rng.
- [x] Balance: `tools/simulate.sh 200` for `poland,russia`, `russia,poland`, `poland,poland`, `russia,russia` with the AI using orders: Poland 40–60 % of decided matches over the first two, draws ≤ 15 %, errors 0, numbers recorded in GDD "Balance of the default battle" together with the effect of Dig in (+2); if out of range, tune `defence_bonus` in `data/orders/dig_in.tres`, not code.
- [x] Regression fixture regenerated only if AI behaviour changes it; ARCHITECTURE events table: `reaction` flag of `unit_attacked`.

## Playtest (for the human)

none – core only; playtest via TASK-082. Optional: watch `tools/simulate.sh 5 --verbose` and confirm infantry dig in on objectives.

## Player manual

Add when TASK-082 exposes the orders: Ambush and Scoot rules as in GDD "Unit orders", plus a note that the opponent digs in and ambushes.

## Out of scope

HUD and visuals, Smoke / Blind fire AI use, Resupply, Camouflage, pass-through ambush triggers, fog of war.

## Implementation notes

**What changed.** Data `data/orders/ambush.tres` (infantry, `attack_modifier` +1) and `scoot.tres` (mlrs, new `OrderDefinition.move_budget` = 2). `AmbushCommand` (`order_ambush`), `ScootCommand` (`order_scoot`), `AmbushRules` (reaction strikes, `src/core/ambush_rules.gd`), `OrderRules.common_problem` (shared codes; `slot_problem` builds on it), `OrderRules.counter_modifier`, availability for both orders. `MoveUnitCommand.clear_on_move` / `after_arrival` are shared by Move and Scoot. `AttackCommand.strike` gets `reaction` (event flag on every `unit_attacked`) and adds the counter modifier on counters; `CombatForecast.counter_hit_on` (new field) carries it into the forecast. `EndTurnCommand` emits `unit_order_cleared {reason: turn_started}` for each ambush of the new current player (after `turn_started`). Codec: both commands. `AiPlayer`: `_scoot` after an MLRS attack, `_objective_orders` after all units acted. ARCHITECTURE events table (`reaction`, `unit_order_cleared` reasons, emitters), GDD "Unit orders" AI paragraph and "Balance of the default battle", MANUAL "Unit orders" (§7) and "The opponent" (§9).

**Rules as implemented.**
- Ambush: common codes, then `already_ambushing`, then `already_acted`; sets `ambush`, `has_attacked`, `slot_order = ambush`, `moves_left = 0`, activates (command point). A dug unit stays dug.
- Counter bonus: a counter by an ambushing unit uses attack +1 (also the counter of a Blind fire strike); the unit's own attacks and reaction strikes have no bonus.
- Reaction: after `unit_moved` (+ the mover's `unit_order_cleared` / `command_points_changed`), each living enemy ambusher adjacent to the end hex with line of sight, ascending id, strikes (`AttackCommand.strike`, `hp` draws, no counter, `unit_attacked {reaction: true}`, `after_strike`), then `unit_order_cleared {order: ambush, reason: spent}`. Stops when the mover dies or the game ends; the remaining ambushers keep their ambush. The capture of an objective follows only when the mover survived and the game goes on. No command point, ambusher's `has_attacked` / `activated` untouched.
- Scoot: common codes, `not_fired` (needs `has_attacked` and `slot_order` "" or `blind_fire`), `already_scooted`, `unreachable` (own hex, occupied, off map or path > 2 points). Events `unit_order_issued {target}` then `unit_moved`, then as a move (clears Dig in / Ambush, ambush reactions, capture). No activation call, so no command point; `slot_order` unchanged.
- AI: second pass over own units by id: on an objective hex of its goals that its side owns, not dug → Dig in if valid (so not after an attack); dug → Ambush if valid (infantry only, slot free). MLRS: after its attack, if some enemy is within its `max_hexes()` of the MLRS hex (distance only), Scoot to the budget-reachable hex with the largest distance to the nearest enemy, ties lowest (y, x), only if strictly farther than the current hex. No rng in any order decision (tested).

**Simulation** (seeds 1..200, 50 turns; P0 / P1 / draws / cuts). `tools/simulate.sh 200` with orders: poland,russia 199 / 1 / 0 / 0, russia,poland 193 / 7 / 0 / 0 → Poland 206/400 = **51.5 %**, draws 0, errors 0, rejected 0; poland,poland 197 / 3, russia,russia 196 / 4. Same AI without orders (scratch script with an `AiPlayer` subclass whose order methods are no-ops): 200 / 0, 193 / 7 (51.8 %), 192 / 8, 196 / 4. suwalki_battle has no objective hexes, so only Scoot acts there. contact_battle (has objectives): without → with orders poland,russia 137 / 63 → 113 / 87, russia,poland 112 / 88 → 53 / 147 (Poland 56.3 % → 65.0 %), poland,poland 134 / 66 → 125 / 75, russia,russia 142 / 58 → 47 / 153. Variants: Dig in +1 151 / 49 and 94 / 106 (64.3 %); without Ambush 146 / 54 and 61 / 139 (71.3 %). Full table in GDD "Balance of the default battle". AI turn time in simulate: 70–97 ms average (with load from parallel sessions).

- [NIGHT DECISION] A spent ambush's `unit_order_cleared {spent}` comes right after its reaction `unit_attacked`, before `unit_died` / `game_over` (review fix).
- [NIGHT DECISION] Scoot uses the order's own `move_budget` (2) whatever the unit's `moves_left` is (firing always sets it to 0, so a Scoot could never move otherwise); afterwards `moves_left` stays 0. Pinned by `test_scoot_budget_ignores_the_units_own_movement_left`.
- [NIGHT DECISION] The AI's second pass may spend a first activation (a command point) on Dig in for a unit that did not move or attack this turn, out of the points left over after all moves and attacks; with unlimited points nothing changes.
- [NIGHT DECISION] Reaction strikes come before the objective capture of the move; a mover destroyed by an ambush captures nothing.
- [NIGHT DECISION] A Scoot ending next to an enemy ambusher triggers the reaction (it emits `unit_moved` like a move; GDD calls Scoot "itself a move").
- [NIGHT DECISION] `already_ambushing` is checked before `already_acted` (otherwise it could never be returned, since an ambush also uses the slot and ends at the owner's turn start).
- [NIGHT DECISION] Scoot rejects in the order `not_fired`, `already_scooted`, `unreachable`, after the common codes; it does not call `GameState.activate` (the unit is already activated by its shot).
- [NIGHT DECISION] Forest costs 2 movement points in `data/terrain/forest.tres`, not 3 as the criterion says; the test checks plains + forest = 3 > 2 (out of reach) and a single forest hex (2) in reach. No terrain data changed.
- [NIGHT DECISION] The AI gives Dig in / Ambush in a second pass after all units moved and fired (orders only use leftover command points; no change to which units move or fire first). "Holds the hex" = the hex is one of the AI's objective goals and `objective_owners` is the unit's side (also right after capturing it this turn).
- [NIGHT DECISION] "Within an enemy's maximum range" = hex distance ≤ that enemy's `max_hexes()`, line of sight ignored; the AI does not scoot when no reachable hex is farther from the nearest enemy than its current one.
- [NIGHT DECISION] Dig in stays +2: the default battle (the criterion's scenario) is in the band (51.5 %); the contact battle is outside it with orders (65.0 %), but +1 does not fix it (64.3 %), so the number is not the lever. Recorded as an open question in the GDD.
- [NIGHT DECISION] Regression fixture `tests/fixtures/replays/suwalki_battle_12345.json` not regenerated: it stores commands, all still valid under the new rules (no ambush in it), and `test_replay` passes; the new `reaction` key does not enter snapshots.
- [NIGHT DECISION] MANUAL: added "Unit orders" in §7 (Dig in, Ambush, Scoot; the menu to give them comes later) and the opponent's order use in §9, ahead of TASK-082, as the coordinator asked.

**For presentation-engineer (TASK-082).** New events in AI turns: `unit_order_issued` (dig_in / ambush / scoot), `unit_order_cleared` (moved / turn_started / spent), and a `unit_attacked {reaction: true}` right after a `unit_moved` (the ambusher fires at the mover, no counter; it may be followed by `unit_died` / `game_over`). A Scoot's `unit_moved` follows its `unit_order_issued`. `CombatForecast.counter_hit_on` gives the counter's hit number with the Ambush bonus.

**Checks.** New tests `tests/unit/test_ambush_scoot.gd` (29) and `tests/unit/test_ai_orders.gd` (7); updated `test_dig_in.gd`, `test_smoke_blind_fire.gd` (class lists, Ambush now built) and `test_counterattack.gd` (`reaction` key). `tools/check.sh --full` (2026-12-23, machine shared with parallel sessions, load 7-11 on 4 cores): lint, code map and backlog pass; 4413 tests, 12 failed – all wall-clock budget tests in code this task does not touch (test_building_field x2, test_building_mask, test_building_mass, test_contact_map_theatre, test_operational_map_layers, test_real_scale_suwalki shrub masks, test_shrub_field, test_staff_map_journal_window, test_unit_model_contract, test_water_terrain x2); no functional failure. No timing test covers the AI.


[NIGHT DECISION] 2026-12-23 (orchestrator): closed as done. Open question for the human: the contact battle moves to 65 % Poland with the orders (56 % without); the default Suwałki battle stays at 51.5 %.

Human decision 2026-12-23: the contact battle's 65 % Poland win rate with orders (56 % without; default battle 51.5 %) is accepted as is – the contact scenario may be uneven.
