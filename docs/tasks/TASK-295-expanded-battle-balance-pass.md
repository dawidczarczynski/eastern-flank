# TASK-295: Balance pass of the default battle and Suwałki contact battle with vehicle-level units

- **Status**: done
- **Layers**: data
- **Depends on**: TASK-283, TASK-284, TASK-286, TASK-292
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Expansion, Balance plan), "Balance of the default battle"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

Expanded battles are as even as today's company battles, and the per-side vs per-battle cap question is answered by measurement.

## Acceptance criteria (testable)

- [x] `tools/simulate.sh 200` with the flag on, `poland,russia` + `russia,poland` (+ mirrors), default battle and `--scenario=contact_battle`, once with per-side and once with per-battle k; tables in Implementation notes.
- [x] Target: Poland 40–60 % of decided matches over both runs, draws ≤ 15 % per run, 0 errors.
- [x] This task decides per-side vs per-battle k (human 2026-12-22: "the simulation decides"), by the GDD criterion: only one variant in the band → it; both → per-side unless its mirrors' P0 share is > 10 points further from 50 % than per-battle's; neither → tuning ladder with each, then again; still neither → the closer to 50 %, reported to the human.
- [x] The chosen `k_mode` is set in data; GDD "Expansion" records the decision and the losing variant's numbers; ADR 0046 open point closed.
- [x] If a setup sets command points, the draw share with N scaled per platoon (no free orders) is reported; if fire support (TASK-297) has landed, it is on in the runs.
- [x] Tuning by composition first (`default_force`, formation companies, TO&E counts as data), never by bending one unit's stats; GDD "Balance" updated with the measured rows.

## Playtest (for the human)

None – simulation; the human plays one Suwałki battle with the flag on and reports the feel.

## Player manual

Update the starting armies paragraph if `default_force` changes.

## Out of scope

- Operation-level balance (TASK-103b re-run only if contact results shift).

## Implementation notes

Done 2027-01-02. Measured with the vehicle-level flag on, fire support on (2 missions per side), seeds 1..200.

**Result: per-side k.** Both variants land in the 40–60 % band, and the player-0 share of their mirrors differs by less than 2 points, so the GDD criterion picks per-side. Full tables (both variants, both side assignments, mirrors, turns): GDD "Expansion: TO&E, platoons and the cap".

| Poland's share of decided matches | Default battle | `contact_battle` |
|---|---|---|
| **Per-side (shipped)** | 206/400 = **51.5 %** | 211/400 = **52.8 %** |
| Per-battle (other compositions) | 226/400 = 56.5 % | 205/400 = 51.3 % |

Draws 0, errors 0, rejected AI commands 0 in all 16 runs.

**Compositions** (unit stats, TO&E counts and caps unchanged):
- `russia.tres` / `belarus.tres` `default_force`: 4 motor rifle + 1 T-72B3 + Uragan → **1 motor rifle + 3 T-72B3 + Uragan**.
- `ru_motor_rifle_battalion`: 3 motor rifle + 3 T-72B3 + Uragan → **2 motor rifle + 4 T-72B3 + Uragan** (strength 60 → 58).
- Poland unchanged.

**Two AI bugs and a rule gap made every earlier vehicle-level number invalid** (also those from TASK-287 below):
- The AI compared a vehicle's hit points with the company's `max_hp`, so undamaged IFVs counted as worn and hid. It uses `element_hp` now.
- Two worn sides hid from each other until the turn limit. A side falls back only while somebody fit can carry on.
- One vehicle driving into an objective circle took it from a whole platoon standing there.

**[NIGHT DECISION] Objective circles in vehicle-level battles**: a side takes a circle only when no living enemy is in it, checked when a move ends there and at the end of that side's turn. This is a rule change beyond "composition only"; without it contact battles ended in draws. Company-level battles keep the old rule. GDD and MANUAL updated.

**[NIGHT DECISION] Belarus** gets the same default force as Russia (it mirrored it before).

**Command points**: no shipped setup sets them, so the draw share with a scaled N was not measured (not applicable).

**Operation level** (`tools/simulate.sh 40 --mode=operation`, auto-resolved battles): seeds 1..40: NATO 16 / Russia 21 / 3 draws, so NATO **43.2 %** of the decided operations (41.7 % with the former formations), 0 errors. Inside the 40–60 % band, small sample. Auto-resolve is recalibrated next (TASK-287); re-measure then.

**Open – the 50 % hides a strong side bias**:
- `contact_battle`: the defender wins 94–100 % of the matches, nearly always by holding its circles until turn 12.
- Default battle: player 0, who moves first, wins 74–89 %.
- Probe over 16 seeds: an attacking Poland gets a vehicle into a circle in 14 of 16 battles but never clears it; an attacking Russia gets in only 3 of 16, even with 20–30 vehicles left against 5–8.

Proposed follow-up: an AI attack that commits when it has the numbers, and a look at the 12-turn limit. Compositions cannot fix this.

**Tools**: `tools/simulate.sh --k-mode=per_side|per_battle --fire-support=N`.

**Tests**: rule examples that used the old forces moved to the new ones; the replay fixture was recorded again. `test_contact_battle_is_played_by_the_rules_and_for_the_objective` uses seed 8 instead of 3: in company-level battles (removed by TASK-296) the new forces reach the circle in fewer seeds (Poland 2 of 12, before 9 of 12).

### Input from TASK-287 (2026-12-23)

Played expanded battles, AI v AI, 200 fresh seeds each (10001-10200), wins Poland / Russia: default battle 100 / 0, `contact_battle` 100 / 0, Abrams v 2 T-72B3 100 / 0, 2 mech v 2 motor rifle 66 / 34, Abrams + Homar-K v 2 motor rifle + Uragan 100 / 0. The target is 40-60 %. The cause was not isolated (unit stats, hit table, ranges, cap factor or AI). Harness: `tools/calibrate_auto_resolve.sh --expanded` (docs/TOOLS.md).
