# TASK-254: Battle unit = one vehicle or squad (design study)

- **Status**: to playtest
- **Layers**: design (GDD, ADR, follow-up tasks); later core / ai / presentation
- **Depends on**: – (soft: TASK-208 continuous positions, TASK-209 tactical AI positions, TASK-210 view selection)
- **Sections**: GDD "Units" (incl. "Vehicle-level battle units"), "Stat derivation rules", "Combat" + "Per-element rolls", "Unit orders", "Formations", "Battle hand-off and auto-resolve", "Open questions" (Realistic scale)
- **Model**: opus (game-designer)
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules, battle-look

## Goal

Each vehicle and each squad is its own battle unit; a company of the operational layer expands into them when a battle starts (reverses the 2026-11-10 Option A, replaces TASK-136). This study turns the decisions below into numbers, rules and a task split; it changes no code.

## Decisions (human, interview 2026-12-05)

1. **Expansion**: real TO&E, capped at ~40-60 units per side; the cap scales every company of a side the same way.
2. **IFVs**: each squad has its IFV / APC as a separate battle unit (Rosomak for Poland, BMP-3 / BTR-82A for Russia, per real TO&E); own unit data, catalog entry, procedural model. Mount / dismount is a later task.
3. **HP**: small HP plus damage states (tank 3, IFV 2, launcher 2, squad 3 as starting points); per-element rolls kept but shots = weapons, not HP; a damaged vehicle loses move or firepower; stats re-derived and re-balanced.
4. **Losses back**: company strength = max_hp x surviving share of its units (a damaged unit counts partly), rounded half up; destroyed if none survive.
5. **Orders**: drag-box / shift-click multi-select; move to a point keeping the relative layout; attack a target with all that can. Platoon hotkeys, saved Ctrl groups, follow-the-leader: **not chosen** (later).
6. **Command cap**: one point = one order to a platoon or a single unit; platoons exist as data from the expansion; an order to a multi-selection costs one point per platoon touched **[ASSUMPTION]**.
7. **Auto-resolve** stays company-level, recalibrated against played vehicle battles; TASK-095 reads only strengths (contract unchanged).
8. **AI**: <= 2 s per AI turn headless on a typical PC; plan per platoon, then per unit.
9. **Scenarios** (default battle, Suwalki) use the same expansion rule; default battle ~25-35 units per side.
10. **Rollout**: expansion and stats in core start now on hexes behind a flag / dev tunable; selection UI, footprints / placement and AI wait for TASK-208 / 209 / 210.

Designer assumptions **[ASSUMPTION]**: a unit never stands in a tree trunk, water or building (navigation / placement, TASK-206 / 208, TASK-195); deployment uses formation offsets per platoon; a destroyed vehicle leaves a wreck where it stood (TASK-065), a destroyed squad leaves casualty figures and no wreck; "one unit per hex" is replaced by footprint radii (TASK-208); turn limits unchanged unless the simulation says otherwise.

## Acceptance criteria (a checkable written output each; one line per item)

- [ ] **GDD updated**: "Units" (stat table per single unit + the "Vehicle-level battle units" section made final), "Stat derivation rules" (new HP / hit-chance / damage-state tables, calibration points restated), "Combat" + "Per-element rolls" (shots = weapons), "Unit orders" (command points per platoon), "Formations" (expansion link), "Battle hand-off and auto-resolve" (recalibration), "Open questions" (Realistic scale bullets closed), "Visual direction" unit-scale line.
- [ ] **TO&E table** per company type (Mechanised / Motor Rifle company, tank company Abrams / T-72B3, MLRS battery Homar-K / Uragan, SP battery K9 / 2S19): real count of tanks / IFVs / squads / launchers, platoon split (platoon ids), source note. Starting hypothesis: mech company 10 IFVs + 9 squads (9 pairs + 1 command IFV), tank company 14 Abrams / 10 T-72B3, battery 6.
- [ ] **Cap rule**: per side `k = min(1, cap / sum of real counts)`, units per company part = `max(1, round_half_up(real x k))`; squad and IFV stay paired (1 IFV per squad, command IFV only at k = 1); cap 60 for operation / contact battles, 32 for the default battle (`unit_cap` is setup data). Worked results for: default battle Poland and Russia (25-35 each), a 7-company battalion (<= 60), a company entering at strength 5 of 10 (units = `max(1, round_half_up(n x s / max_hp))`, all at full HP).
- [ ] **Stat table** for every single unit (M1A2, T-72B3, Homar-K, Uragan, K9, 2S19, Rosomak, BMP-3 / BTR-82A, Polish and Russian squad): HP, move, attack, defense, range, shots per weapon, damage-state effect, footprint radius (m). Each value comes from a written rule on the existing calibration points (HP small integers 2-4; move / attack / defense / range keep today's bands unless a rule says why not).
- [ ] **Hit-chance and damage rule** replaces "die with max_hp faces": per shot `p = f(attack - (defense + bonus))` as a table for margins <= 0 ... >= 5, 1 HP per hit; calibrated so expected damage as a share of the target's strength equals today's company-level value (+-10 %) for the 4 plains matchups of the GDD matchup table (Abrams / T-72B3 / squad / MLRS). Determinism: rng draws per attack = shots, fixed order.
- [ ] **Damage states**: per class, threshold (e.g. HP <= half) and effect (move -1, min 1 / shots halved, round up); crippled and destroyed vehicle behaviour; squad HP lost = casualties.
- [ ] **Worked matchups**: >= 6 examples (platoon vs platoon, tank vs IFV, squad vs tank, launcher vs column) with expected damage, 10-90 % range, destroy chance, expected counter.
- [ ] **Losses-back formula**: `strength_out = max(1, round_half_up(s_in x sum(hp_i / max_hp_i) / n_in))` while any unit lives, 0 if none; worked example (Abrams company, strength 10, 8 units: 5 full, 1 at 1/3, 2 dead -> 7); round-trip with zero losses returns `s_in`.
- [ ] **Command points**: rule text (one point per platoon touched; units without a platoon count as one; later orders to an already activated platoon are free **[ASSUMPTION]**), interaction with TASK-091 / 099a, and reject code; example with a 3-platoon selection and 2 points left.
- [ ] **Auto-resolve recalibration target**: for the default battle, Suwalki contact battle and 3 mixed company pairs, 200 seeds each: mean company strength loss of auto-resolve vs expanded played battles (AI vs AI) within +-10 % relative and winner share within +-5 points; the tunables to change (`data/battle/auto_resolve.tres`) named.
- [ ] **AI budget**: <= 2 s per AI turn headless at 60 units per side, measured by a named test / `tools/simulate.sh` run; planning order platoon goal -> unit slot; budget share per stage.
- [ ] **Placement rule**: unit centre + footprint radius clear of tree trunks, water, buildings (obstacle sources named: TASK-199b / 221 / 223e / 195), deployment slots per platoon (offsets in m, line / wedge / column per class), behaviour when no slot is free.
- [ ] **Performance budget**: <= 16.7 ms avg at the named suite views (`tools/perf_views.json`: Suwalki 46 / 24 / 7 / 1.0 and the default battle) with the expanded armies on the RX 580, <= 1 draw call per unit per the TASK-232 rule, measured on the TASK-230 stress battle.
- [ ] **Balance plan**: `tools/simulate.sh 200` both side assignments, Poland share of decided 40-60 %, draws <= 15 %, per-side vs per-battle `k` decided by the simulation (open point if mirror fairness suffers).
- [ ] **ADR 0040** "Tactical unit = vehicle / squad" (context, decision, consequences, superseded decisions: 2026-10-30 company unit, Option A / B, TASK-136).
- [ ] **Follow-up tasks** (TASK-255 onward) created with title, layers, hard dependencies, model; the proposed split is below.
- [ ] (Only for the follow-up that changes what the battle scene draws – keep this line there, not here) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Proposed follow-up split (to be confirmed by the study)

| ID | Title | Layers | Hard depends on | Model |
|---|---|---|---|---|
| 255 | Company -> units expansion, platoon data, losses back (hexes, behind a flag / dev tunable) | core | – | opus |
| 256 | Combat per weapon: shots, hit-chance table, damage states | core, data | 255 | opus |
| 257 | Re-derived unit stats (vehicle / squad `.tres`, rules in GDD) | data | 256 | sonnet |
| 258a / b / c | IFV units: Rosomak, BMP-3, BTR-82A (data, catalog, model) | data, presentation | 257 | sonnet |
| 259 | Auto-resolve recalibration against played expanded battles | core, data | 256, 257 | opus |
| 260 | Command points per platoon | core | 255 | sonnet |
| 261 | Group commands: move keeping layout, attack with all that can | core | 255, 208 | opus |
| 262 | Box / shift multi-select in the view | presentation | 261, 210 | sonnet |
| 263 | Footprints, placement and deployment offsets per platoon | core | 208 (soft 195) | opus |
| 264 | Tactical AI per platoon, then per unit (<= 2 s) | ai | 209, 255, 257 | opus |
| 265 | Wrecks and squad casualties | presentation | 255, soft 065 | sonnet |
| 266 | Expanded-army stress and frame suite gate | presentation, perf | 230, 255, 263 | sonnet |
| 267 | Balance pass of default battle and Suwalki (simulation) | data | 257-259, 264 | sonnet |
| 268 | Switch the expansion on by default, remove the flag | core | 267 | sonnet |

## Playtest (for the human)

None - design study; the follow-up tasks carry the playtests.

## Player manual

None until the follow-up tasks land (then: units, platoons, damage states, multi-select, command points per platoon).

## Out of scope

- Implementation; the real-size effects (TASK-137) and the `true` default (TASK-138) go ahead independently.
- Mount / dismount, platoon-group hotkeys, saved Ctrl groups, follow-the-leader (listed as later tasks).

## Implementation notes

Design study written 2026-12-22 (no code). Where each criterion lives:

- **GDD**: "Units" → "Vehicle-level battle units" (single-unit stat table, TO&E table, cap rule + worked results, damage states, worked matchups, losses back, placement, AI / frame / balance targets); "Stat derivation rules" → new "Single-unit rules" (HP table, shots, hit-chance table with how it was set, calibration table, IFV derivation, footprint rule, fire support); "Combat" (pointer) + "Per-element rolls" (shots = weapons); "Unit orders" → new "Command points per platoon"; "Formations" (expansion bullet); "Battle hand-off and auto-resolve" (recalibration target, tunables); "Visual direction" unit-scale line; "Open questions" → Realistic scale bullet closed, 8 open points listed.
- **ADR**: [0046](../adr/0046-tactical-unit-vehicle-or-squad.md) (0040–0045 were taken; the criterion's "ADR 0040" is this one), status *accepted* since the human's review 2026-12-22.
- **Follow-ups**: TASK-281 … TASK-296 (IDs 255–268 of the proposed split were already used), plus TASK-297 (area fire support, after the human's review). Mapping: 255 → 281, 256 → 282, 257 → 283 (stats before combat: combat tests need the element HP), 258a/b/c → 284 / 285 / 286, 259 → 287, 260 → 288, 261 → 289, 262 → 290, 263 → 291, 264 → 292, 265 → 293, 266 → 294, 267 → 295, 268 → 296. TASK-281 depends on this study being accepted.
- **Key numbers**: HP squad 4, Abrams 4, T-72B3 / K9 / 2S19 3, MLRS / IFVs 2; 2 shots each; hit chance by margin ≤ 0 … ≥ 5: 19 / 20 / 40 / 55 / 75 / 85 %. The four calibration matchups within ± 2 % of today, all twelve plains cells within ± 10 % except squad → MLRS on the edge (+10 % vs the table, +10.4 % vs the capped roll). Margin 1 is 20 % (an earlier draft had 21 %, which put squad → squad at +5 %; 20 % is exact). Default battle per-side k: Poland 31, Russia 29; contact battalions 59 / 58 / 60 / 56 at cap 60.
- **Measured criteria not measured here** (no runs in a design study): auto-resolve 200-seed comparison → TASK-287; AI ≤ 2 s → TASK-292; frame budget → TASK-294 (the brief's view "Suwalki 46 / 24 / 7 / 1.0" and the default battle map no longer exist – the current `tools/perf_views.json` views are named instead; unit draws ≤ 1.15 per unit since TASK-232 already measured ≈ 1.1, not ≤ 1); balance → TASK-295. Targets and methods are written, no numbers invented.
- **Designer findings for the human**: per-side k erases Russia's mass in the default battle (8 Abrams v 3 T-72B3); squad HP 4 instead of 3 (calibration); squads and IFVs counted equally in losses back; Uragan battery 6 or 4; BTR-82A now with BMP-3 as a variant; fire support 1 shot; markers for 120 units; the command-point details are assumptions. All in GDD "Open questions" → Realistic scale; answered below.

**Human decisions 2026-12-22** (applied to the GDD, ADR 0046 and the follow-ups):

1. Per-side vs per-battle k: **the simulation decides** – both variants stay in the GDD (per-battle as a data switch built in TASK-281), TASK-295 picks one by the written criterion (band, then mirror drift, then the tuning ladder).
2. Squad HP: **4** (rule, open question removed).
3. Losses back: **squad weighs 2, its IFV / APC 1, every other unit 1** – `strength_out = max(1, round_half_up(s_in × Σ w_i·hp_i/max_hp_i / Σ w_i))`; new worked examples in GDD "Losses back" (mechanised company 10 → 8 / 7 / 3 / 1 / 0, zero losses → s_in); TASK-281 criteria updated.
4. Uragan battery: **6 launchers**.
5. Russian carrier: **BTR-82A now** for `ru_motor_rifle`, **BMP-3 later** as a separate TO&E variant (TASK-285).
6. Fire support: **an area effect, a big salvo** – GDD "Single-unit rules" → "Area fire support" (tube r 100 m / MLRS r 150 m, 2 shots per unit inside at attack 4, friendly units hit too **[ASSUMPTION]**, aim scatter open); new task **TASK-297** (deps TASK-282, TASK-208); TASK-282 fires the salvo's shots at the aimed unit only until then.
7. Markers when zoomed out: **decided later** – TASK-290 asks the human.
8. Command points: per-platoon scaling and the all-or-nothing group order stay, **no free orders** (every order to a platoon costs a point, also a second one in the same turn); GDD "Command points per platoon", ADR 0046, TASK-288 / 289 updated.
