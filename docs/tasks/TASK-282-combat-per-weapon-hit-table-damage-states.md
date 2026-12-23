# TASK-282: Combat per weapon: shots, hit-chance table, damage states

- **Status**: done
- **Layers**: core, data, ai (forecast)
- **Depends on**: TASK-283
- **Sections**: GDD "Stat derivation rules" → "Single-unit rules", "Combat" → "Per-element rolls", "Units" → "Vehicle-level battle units" (Damage states, Worked matchups)
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

With the flag on, a vehicle or squad fires its weapon's shots with a hit chance from the margin, loses 1 HP per hit and gets weaker when damaged – so single units fight like today's companies on average.

## Acceptance criteria (testable)

- [x] Hit table as data (margins ≤ 0 … ≥ 5: 19 / 20 / 40 / 55 / 75 / 85 %); `hit_on = round_half_up(p × range factor)`; one `randi_range(1, 100)` per shot, hit if ≤ `hit_on`.
- [x] Shots = the unit's `element_shots` (2), 1 when damaged for tanks / MLRS / SP guns / squads; IFVs keep 2 and get move −1 (min 1).
- [x] Damaged at `hp ≤ max_hp / 2` (4 HP → ≤ 2; 2 and 3 HP → 1); lasts the battle.
- [x] Determinism: attacker draws exactly `shots` times (also after the target died), counter draws the defender's current shots after the hit; replay test.
- [x] Forecast matches the GDD worked matchups ± 0.01: Abrams → T-72B3 1.10, destroy 0, counter 0.68; T-72B3 → Abrams 0.80 / 1.01; squad → T-72B3 0.38 / 1.08; Abrams → squad 1.50 / 0.27; Homar-K → Uragan 1.70, destroy 0.7225, counter 0.26; T-72B3 → Rosomak destroy 0.5625.
- [x] Margin shifts work as today: Dig in +2 defence, Blind fire −1, Ambush +1, tile bonus.
- [x] Fire support with the flag on (interim until the area salvo of TASK-297): the aimed unit only takes 2 shots at attack 4 on the hit table (shots per unit in `data/battle/conditions.tres`); v T-72B3 expected 0.38 hits, v MLRS 1.10.
- [x] Flag off: company rolls unchanged (existing tests green).

## Playtest (for the human)

1. Flag on, Suwałki battle: hover a T-72B3 with an Abrams selected – the forecast shows about 1.1 expected hits, 0 % destroy.
2. Hit a tank twice: after the second hit (HP ≤ half) it fires one shot (forecast drops).

## Player manual

None while behind the flag (TASK-296: hit chance, shots, damage states).

## Out of scope

- The unit values themselves (TASK-283); the HUD forecast layout.

## Implementation notes

**What changed.**
- `GameState.vehicle_level` (static per match, not in the snapshot; set by `Scenario.from_setup` together with `per_order_points` when `BattleSetup.vehicle_level`). Every new rule branches on it; with it off every code path computes exactly what it did before.
- Data: `HitTable` (`src/core/data/hit_table.gd`, `data/battle/hit_table.tres`, `chances` = percent by margin, `chance(margin)` clamps to the table, `problem()`); `BattleConditionsRules.fire_support_unit_shots` = 2 in `data/battle/conditions.tres`.
- `VehicleCombat` (`src/core/vehicle_combat.gd`, pure): `DIE` 100, `is_damaged` / `is_damaged_at` (`hp * 2 <= element_hp`), `shots_at(definition, hp)`, `move_points(state, unit)`, raw `margin`, integer `hit_on(chance, span, over)`.
- `AttackCommand`: new `defence(state, defender)` (the shared defence sum, also used by `compute_damage` and `FireSupportCommand.hit_on`), `shots_at(state, striker, hp)` (hp, or element shots), `die(state, striker)` (max_hp, or 100); `hit_on_at` / `roll_hits` / `strike` use them. `unit_attacked` gets `target_damaged` only with the flag on.
- `CombatForecast`: `shots`, `die` and the counter mixture (defender's shots at the HP left after each outcome) go through the same helpers, so the forecast and the AI score (unchanged form) follow the new rules. Blind fire, Ambush reactions and counters all go through `AttackCommand.strike`, so they follow too.
- `FireSupportCommand`: `shots(state)`, `die(state)`, `expected_hits(state, target)`; with the flag on 2 d100 shots on the hit table at attack 4 (margin = 4 − defence incl. tile, position bonus and Dig in, no range factor).
- `EndTurnCommand`: moves reset to `VehicleCombat.move_points` (= `move_points` with the flag off).
- ARCHITECTURE event table: `unit_attacked.shots` meaning, new `target_damaged`, `fire_support_used.hits`.

**Rules as implemented.**
- Margin = attack + modifier − (defense + position bonus + tile defense bonus + Dig in); Blind fire −1, Ambush +1 on counters (no `max(1, …)` floor – margin ≤ 0 reads the 19 % column).
- Hit table: margin ≤ 0 / 1 / 2 / 3 / 4 / ≥ 5 → 19 / 20 / 40 / 55 / 75 / 85 %. `hit_on = round_half_up(p × range factor)` in integers: `floor((2p(2·span − over) + 2·span) / (4·span))`, span = max − effective hexes, over = max(0, distance − effective) (e.g. 55 % at factor 0.75 → 41, at 0.5 → 28).
- Each shot: `state.rng.randi_range(1, 100) <= hit_on` hits; 1 HP per hit. The attacker always draws its full `shots` (also after the target died); a counter draws the defender's shots at its HP after the hit.
- Shots = `element_shots` (2); damaged (`hp ≤ element_hp / 2`, lasts the battle) with `shots_halved` → ceil(2 / 2) = 1; with `move_minus_1` (IFVs) 2 shots and move − 1 (min 1) from the next turn start.
- Forecast (tests ± 0.01): Abrams → T-72B3 1.10 / destroy 0 / counter 0.68; T-72B3 → Abrams 0.80 / 1.01; squad → T-72B3 0.38 / 1.08; Abrams → squad 1.50 / 0.27; Homar-K → Uragan 1.70 / 0.7225 / 0.26; T-72B3 → IFV (Rosomak values) 1.50 / 0.5625 / 0.175. Fire support v T-72B3 0.38, v MLRS 1.10.

**Tests.** `tests/unit/test_vehicle_combat.gd` (18): hit table data, hit_on with range factor, damaged threshold, shots, IFV move −1, exact draws (target dead, counter at the HP left, 29 seeds), `target_damaged`, a flagged Suwałki AI battle replayed through `MatchRecord` / `Replay` to the same snapshot, the six worked matchups, margin shifts, fire support, flag off. Flag off: all existing combat / forecast / fire support / replay tests are unchanged and green (the Suwałki replay fixture is not regenerated).

- [NIGHT DECISION] The combat flag lives on `GameState` (`vehicle_level`), set from the setup like `per_order_points`, so core rules never read `BattleSetup`; a hand-built state has it off.
- [NIGHT DECISION] The hit table is its own resource (`data/battle/hit_table.tres`) rather than fields of `expansion.tres` or `conditions.tres`: a flag-off game never loads it, and TASK-297 / TASK-295 can tune it alone.
- [NIGHT DECISION] The damage state is derived from `hp` and `element_hp` (no stored flag): HP never rises in battle, so "lasts the battle" holds without new state or snapshot keys.
- [NIGHT DECISION] The IFV move −1 applies from the owner's next turn start (`EndTurnCommand`), not to the movement left in the current turn (a damaged IFV has normally already fired or is in the enemy's turn).
- [NIGHT DECISION] `target_damaged` is only added with the flag on, so company-level events (and tests that compare whole event dictionaries) stay exactly as before; it is true also for a destroyed target (HP 0).
- [NIGHT DECISION] The AI's unit ordering (`AiPlayer._action_score`, company `compute_damage`) is untouched: targets are chosen by `CombatForecast`, which follows the new rules; a vehicle-level AI is TASK-292.
- [NIGHT DECISION] No balance simulation: the task asks for none and the rules are behind the dev flag; TASK-295 measures.
- [NIGHT DECISION] No MANUAL.md change: the rules are only active behind the vehicle-level dev flag (task: "None while behind the flag", TASK-296).
- [NIGHT DECISION] No Rosomak data exists yet (TASK-284); the T-72B3 → Rosomak matchup is tested with a test definition carrying the GDD's Rosomak values (HP 2, A5, D2, 1500 / 3000 m, `move_minus_1`).

**Review round.**
- `tests/unit/test_vehicle_combat_resolution.gd` (7): the forecast's `shots` / `die` / `hit_on` / `counter_hit_on` are exactly what the strike and the counter draw with (rng replay over 24 seeds: full and damaged Abrams, ambushing squad, range falloff; exact 1-shot case); Ambush reaction strikes fire element shots (2, or 1 when damaged) on a d100 and carry `target_damaged`; `fire_support_used` carries `target_damaged` with the flag on; flag-off events have neither key; damaged IFV start move.
- `fire_support_used` gets `target_damaged` only with the flag on (ARCHITECTURE row updated).
- `Scenario.from_setup` with the flag sets every unit's `moves_left` to `VehicleCombat.move_points` after the spawn (`Unit._init` uses the definition's move). Defensive today: expanded units always spawn at full element HP, so nobody starts damaged.
- [NIGHT DECISION] The AI's action scoring (`AiPlayer._action_score`, `src/ai/ai_player.gd` around line 156: `compute_damage` capped at the target's HP) still uses the company-level formula on purpose: it only orders which unit acts first; target choice goes through `CombatForecast` and follows the new rules. A vehicle-level AI is TASK-292.

**Checks.** `tools/check.sh --full` (2026-12-23, machine shared with parallel sessions): lint, code map and backlog pass; 4483 tests, 0 failed.
Review round: `tools/test.sh` test_vehicle_combat (25), test_replay, test_ambush_scoot, test_fire_support and lint pass.
