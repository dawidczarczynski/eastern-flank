# TASK-281: Company -> vehicles / squads expansion, platoon data, losses back (hexes, behind a dev flag)

- **Status**: done
- **Layers**: core, data
- **Depends on**: TASK-254 (design accepted by the human)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (TO&E, cap rule, losses back), "Formations", "Battle hand-off and auto-resolve"; ADR 0046
- **Model**: opus
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

With the dev flag on, every company of a battle setup becomes its real vehicles and squads (scaled to the cap), grouped in platoons, and the battle reports company strengths back – the base of every other vehicle-level task.

## Acceptance criteria (testable)

- [ ] TO&E data per company type (`data/toe/*.tres`, class in `src/core/data/`): parts (unit, real count, pair-with), platoon size, command unit; values from the GDD TO&E table (mech / motor rifle 19, Abrams 14, T-72B3 10, batteries 6).
- [ ] `BattleSetup.unit_cap` (default 32; contact battles 60); dev flag (`DevTunables`) off by default – flag off = today's behaviour, existing tests and replays unchanged.
- [ ] Per-side `k = min(1, cap / Σ real)`, `n = max(1, round_half_up(real × k))`, pairs share one n, command unit only at k = 1 and full strength; over the cap → k −0.01 until it fits.
- [ ] Per-battle variant behind a data switch (`k_mode` `per_side` default / `per_battle`: one `k = min(1, cap / max(side totals))` for both sides) so TASK-295 can measure both.
- [ ] Worked results as tests: default battle Poland 31 (20 + 8 + 3), Russia 29 (24 + 3 + 2); `pl_mech_battalion` 59, `ru_motor_rifle_battalion` 58, `pl_tank_battalion` 60, `ru_tank_battalion` 56 at cap 60; per-battle: default battle 19 (12 + 5 + 2) v 29, `pl_mech` v `ru_motor_rifle` 59 v 48 (30 + 15 + 3).
- [ ] Below strength: `n_s = max(1, round_half_up(n × s / max_hp))`, all at full HP (Abrams n 8 at 5/10 → 4; mech 5 pairs at 5/10 → 3 pairs, at 1/10 → 1 pair).
- [ ] Platoons: `ceil(slots / size)`, even spread, earlier larger; ids `<ref>/p<n>` or `s<player>c<index>/p<n>`; every unit knows its platoon and company key; in `snapshot()` only when the flag is on.
- [ ] Until TASK-284 / 286 exist the IFV part is skipped (squads only) with a warning, never a crash.
- [ ] Deployment on hexes reuses today's deploy order (one unit per hex) – a map too small for the units fails with a clear setup error.
- [ ] Losses back: `strength_out = max(1, round_half_up(s_in × Σ w_i·hp_i/max_hp_i / Σ w_i))` over the units entered with, `w` = 2 squad, 1 IFV / APC (incl. command IFV), 1 any other unit; 0 if none live.
- [ ] Losses-back tests (all-weight-1): Abrams company 10 → 7 (5 full, 1 at 1/4, 2 dead); T-72B3 8 → 4 (1 full, 1 at 1/3, 1 dead).
- [ ] Losses-back tests (mech company s_in 10, 5 pairs, Σw 15): 4 squads full + 1 at 2/4, 2 Rosomak full + 1 at 1/2 + 2 dead → 8; all Rosomak dead → 7; all squads dead → 3; one Rosomak at 1/2 left → 1; none → 0.
- [ ] Zero-loss round trip returns exactly `s_in`: mech at k = 1 (Σw 28) 10 → 10, mech at s_in 5 (3 pairs) 5 → 5; one squad lost there → 4.
- [ ] `BattleResult` company strengths and `AutoResolve.resolve_from` use the losses-back strengths when the flag is on.
- [ ] Deterministic: no rng in the expansion; same setup → same unit ids and order (test).

## Playtest (for the human)

Turning the flag on: run the game with `--debug` (`tools/run_windows.sh --debug`), main menu → **DEVTOOLS** → switch **Vehicle-level units** on (lit). It holds for the session and applies to every battle built afterwards (scenario and operation contacts); a battle already built keeps its setting.

1. Turn the flag on, start the Suwałki battle: Poland 21 units on the map, Russia 17 (planned 31 v 29; the Rosomak / BTR-82A carriers are skipped until TASK-284 / 286 land, so only squads, tanks and launchers appear).
2. Play a few turns, leave the battle from an operation contact: the company strengths on the staff map match the survivors.

## Player manual

None while behind the flag (TASK-296 writes the manual entry: companies split into vehicles / squads and platoons, how losses return).

## Out of scope

- Combat per weapon (TASK-282), new unit stats (TASK-283), IFV units (TASK-284 … 286), footprints (TASK-291).

## Implementation notes

- **Dev flag**: `BattleSetup.vehicle_level` (off by default). New setups take it from the static `BattleSetup.vehicle_level_default` (core, false); core may not read `DevTunables` (presentation), so `DevTunables.vehicle_units()` / `set_vehicle_units(on)` wrap the core flag and the main menu's DEVTOOLS page (`--debug`) has a **Vehicle-level units** switch. Every test that flips the static resets it in `after_each`; `test_battle_setup.gd` has a guard test. The flag is recorded in every setup (`to_dict` writes `vehicle_level` / `unit_cap` only when on), so setups, campaign records and replays of company-level battles keep their exact JSON. Limitation: a `MatchRecord` (scenario name + seed) does not store the flag, so a scenario match recorded with the flag on only replays with the flag on.
- **Data**: `CompanyToe` + `ToePart` (`src/core/data/`), one `data/toe/<company unit id>.tres` per unit type (mech / motor rifle 9 squads paired with `rosomak` / `btr82a` + command carrier = 19, Abrams 14 / platoon 4, T-72B3 10 / 3, Homar-K, Uragan, K9, 2S19 6 / 3). `ExpansionRules` (`data/battle/expansion.tres`): `k_mode` `per_side` (default) / `per_battle`, `scenario_unit_cap` 32, `contact_unit_cap` 60, weights squad 2 / IFV 1 / other 1 (by `unit_class` `infantry` / `ifv`). `BattleSetup.unit_cap` defaults to 0 = "the rules' scenario cap", resolved only at expansion (`effective_unit_cap(rules)`), so a flag-off game never loads `expansion.tres`; `ContactRules._build_setup` and `Scenario.contact_battle_setup` set the contact cap only with the flag on (`ContactMap.build_with` carries it over). JSON: `unit_cap` only with the flag on and when > 0; `from_dict` rejects a `unit_cap` < 1.
- **Expansion**: `CompanyExpansion.plan(setup, rules)` (pure, no RNG) → `Plan` (`elements` in spawn order, `k` per player, `error`). Fit check of the −0.01 loop counts full-strength units (strength only lowers counts); k steps are `start − 0.01 × i` (no float drift); `round_half_up` = `floor(x + 0.5 + 1e-9)`, the strength scaling is integer-exact. Pairs: squad then its carrier, both in the same platoon; the command carrier is alone in the last platoon. Scenario company key `s<player>c<n>` with n = the company's place among that player's companies, **from 1** (spec left the base open).
- **IFVs skipped**: `CompanyExpansion.fieldable()` drops elements whose unit is not in the faction roster (Rosomak, BTR-82A until TASK-284 … 286) with one `push_warning` per type; k and the worked counts still include them (Suwałki with the flag: Poland 21 units on the map, Russia 17; contact battle 39 v 40). **Deviation from the GDD (until TASK-284 / 286):** losses back runs over the fielded units only, so a mechanised / motor-rifle company is weighed by its squads alone – e.g. the GDD example "mech company entering at s_in 5 with 3 pairs, one squad destroyed" gives 5 × 4 / 6 = 3.33 → **3** today instead of the GDD's 5 × 7 / 9 = 3.89 → **4**. TASK-284 and TASK-286 got an acceptance line to check this end to end with real IFV / APC data.
- **Deployment** (hexes, until TASK-291): companies keep today's deployment (`coord` from the setup builders / ContactMap); the first unit of a company stands on that tile, the others on the nearest free passable hex (ring by ring, then row, column), every company tile reserved for its own company. No room → `Scenario.from_setup` push_errors "no room on the map for the expanded units" and returns null.
- **Losses back**: `CompanyExpansion.strength_back(s_in, units)`; `BattleResult.company_strengths(setup, state)` (unit i + 1 with the flag off, losses back per `Unit.company_index` with it) is used by `BattleResult.from_battle` and `AutoResolve.resolve_from`.
- `Unit` gained `company_index`, `company_key`, `platoon`; `snapshot()` adds `company` / `platoon` only when set. No new commands or events.
- Tests: `tests/unit/test_company_expansion.gd` (16: data, worked results per side / per battle, cap loop, command unit, below strength, platoons, determinism), `tests/unit/test_losses_back.gd` (12: formula examples, zero-loss round trip, expanded Suwałki / contact start, JSON, too-small map, result / resolve_from).

[NIGHT DECISION] 2026-12-22: status done (the logic is complete; the vehicle-level flag is off by default and the DEVTOOLS switch is for a later playtest). check.sh: 4279 tests, 8 wall-clock budget failures in unrelated code (building_*, water_terrain, unit_model_contract, operational_*) under load from parallel sessions; the same set fails on other branches.
