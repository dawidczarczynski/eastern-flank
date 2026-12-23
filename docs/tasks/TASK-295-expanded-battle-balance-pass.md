# TASK-295: Balance pass of the default battle and Suwałki contact battle with vehicle-level units

- **Status**: blocked
- **Layers**: data
- **Depends on**: TASK-283, TASK-284, TASK-286, TASK-292
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Expansion, Balance plan), "Balance of the default battle"
- **Model**: sonnet
- **Topic**: Tactical rules
- **Tags**: units, tactical-rules

## Goal

Expanded battles are as even as today's company battles, and the per-side vs per-battle cap question is answered by measurement.

## Acceptance criteria (testable)

- [ ] `tools/simulate.sh 200` with the flag on, `poland,russia` + `russia,poland` (+ mirrors), default battle and `--scenario=contact_battle`, once with per-side and once with per-battle k; tables in Implementation notes.
- [ ] Target: Poland 40–60 % of decided matches over both runs, draws ≤ 15 % per run, 0 errors.
- [ ] This task decides per-side vs per-battle k (human 2026-12-22: "the simulation decides"), by the GDD criterion: only one variant in the band → it; both → per-side unless its mirrors' P0 share is > 10 points further from 50 % than per-battle's; neither → tuning ladder with each, then again; still neither → the closer to 50 %, reported to the human.
- [ ] The chosen `k_mode` is set in data; GDD "Expansion" records the decision and the losing variant's numbers; ADR 0046 open point closed.
- [ ] If a setup sets command points, the draw share with N scaled per platoon (no free orders) is reported; if fire support (TASK-297) has landed, it is on in the runs.
- [ ] Tuning by composition first (`default_force`, formation companies, TO&E counts as data), never by bending one unit's stats; GDD "Balance" updated with the measured rows.

## Playtest (for the human)

None – simulation; the human plays one Suwałki battle with the flag on and reports the feel.

## Player manual

Update the starting armies paragraph if `default_force` changes.

## Out of scope

- Operation-level balance (TASK-103b re-run only if contact results shift).

## Implementation notes

_Filled in by the agent when done._

### Input from TASK-287 (2026-12-23)

Played expanded battles, AI v AI, 200 fresh seeds each (10001-10200), wins Poland / Russia: default battle 100 / 0, `contact_battle` 100 / 0, Abrams v 2 T-72B3 100 / 0, 2 mech v 2 motor rifle 66 / 34, Abrams + Homar-K v 2 motor rifle + Uragan 100 / 0. The target is 40-60 %. The cause was not isolated (unit stats, hit table, ranges, cap factor or AI). Harness: `tools/calibrate_auto_resolve.sh --expanded` (docs/TOOLS.md).
