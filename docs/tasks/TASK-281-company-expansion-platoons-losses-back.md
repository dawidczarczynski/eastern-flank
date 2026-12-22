# TASK-281: Company -> vehicles / squads expansion, platoon data, losses back (hexes, behind a dev flag)

- **Status**: blocked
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
- [ ] Worked results as tests: default battle Poland 31 (20 + 8 + 3), Russia 29 (24 + 3 + 2); `pl_mech_battalion` 59, `ru_motor_rifle_battalion` 58, `pl_tank_battalion` 60, `ru_tank_battalion` 56 at cap 60.
- [ ] Below strength: `n_s = max(1, round_half_up(n × s / max_hp))`, all at full HP (Abrams n 8 at 5/10 → 4; mech 5 pairs at 5/10 → 3 pairs, at 1/10 → 1 pair).
- [ ] Platoons: `ceil(slots / size)`, even spread, earlier larger; ids `<ref>/p<n>` or `s<player>c<index>/p<n>`; every unit knows its platoon and company key; in `snapshot()` only when the flag is on.
- [ ] Until TASK-284 / 286 exist the IFV part is skipped (squads only) with a warning, never a crash.
- [ ] Deployment on hexes reuses today's deploy order (one unit per hex) – a map too small for the units fails with a clear setup error.
- [ ] Losses back: `strength_out = max(1, round_half_up(s_in × Σ hp_i / max_hp_i / n_in))`, 0 if none live; tests: Abrams company 10 → 7 (5 full, 1 at 1/4, 2 dead), T-72B3 8 → 4, zero losses → `s_in`.
- [ ] `BattleResult` company strengths and `AutoResolve.resolve_from` use the losses-back strengths when the flag is on.
- [ ] Deterministic: no rng in the expansion; same setup → same unit ids and order (test).

## Playtest (for the human)

1. Turn the dev flag on, start the Suwałki battle: Poland about 31 units, Russia about 29 (squads only until the IFV tasks land).
2. Play a few turns, leave the battle from an operation contact: the company strengths on the staff map match the survivors.

## Player manual

None while behind the flag (TASK-296 writes the manual entry: companies split into vehicles / squads and platoons, how losses return).

## Out of scope

- Combat per weapon (TASK-282), new unit stats (TASK-283), IFV units (TASK-284 … 286), footprints (TASK-291).

## Implementation notes

_Filled in by the agent when done._
