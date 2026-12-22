# TASK-283: Single-unit stats in the unit data (element HP, shots, damage effect, footprint)

- **Status**: blocked
- **Layers**: data, core (`UnitDefinition` fields)
- **Depends on**: TASK-281
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats), "Stat derivation rules" → "Single-unit rules"
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Every existing unit carries its single-unit values next to its company values, so the expansion uses real numbers instead of placeholders.

## Acceptance criteria (testable)

- [ ] `UnitDefinition` gains `element_hp`, `element_shots`, `damaged_effect` (`&"shots_halved"` / `&"move_minus_1"`), `footprint_radius_m`; company fields unchanged.
- [ ] Values per the GDD table: Abrams 4 / 2 / shots / 6; T-72B3 3 / 2 / shots / 6; Homar-K 2 / 2 / shots / 7; Uragan 2 / 2 / shots / 6; K9 and 2S19 3 / 2 / shots / 7; both squads 4 / 2 / shots / 15.
- [ ] A data test checks every unit against the HP rule (`round_half_up(0.4 × max_hp)` equals `element_hp` for the company units) and that HP is 2–4.
- [ ] The expansion (TASK-281) uses `element_hp` as the unit's HP when the flag is on.
- [ ] Unit catalog (`docs/design/units/`) lengths behind the footprints confirmed or marked (?) where unknown.

## Playtest (for the human)

None – data; visible once TASK-282 uses it (forecast, damage states).

## Player manual

None while behind the flag (TASK-296: unit stat table per vehicle / squad).

## Out of scope

- IFV units (TASK-284 … 286).

## Implementation notes

_Filled in by the agent when done._
