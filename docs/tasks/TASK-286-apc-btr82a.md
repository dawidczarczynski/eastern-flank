# TASK-286: IFV unit: BTR-82A (data, catalog entry, procedural model)

- **Status**: blocked
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283 (soft: TASK-284 – class `ifv` first)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation)
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

The Russian motor rifle squads get their BTR-82A as a separate battle unit.

## Acceptance criteria (testable)

- [ ] Catalog entry `btr82a` (8×8, 15.4 t, 30 mm 2A72, no ATGM, 7.65 m, crew 3 + 7).
- [ ] `data/units/btr82a.tres`: class `ifv`, wheeled, element HP 2, move 4, attack 5, defense 2, 1500 / 3000 m, shots 2, `move_minus_1`, footprint 5 m; short name `BTR`.
- [ ] Russian motor rifle TO&E pairs each squad with a BTR-82A (+ command BTR at k = 1); expansion test: default battle Russia 24 motor rifle units = 12 squads + 12 BTR-82A.
- [ ] Procedural model `src/presentation/models/btr82a.gd` via `/model-unit`; contract test passes (≤ 8 draws, `wheels`).
- [ ] Losses back of an expanded motor-rifle company counts the APCs (end-to-end test with real APCs data matches the GDD worked examples, "Losses back"; until now TASK-281 counts only the fielded squads).

## Playtest (for the human)

1. Flag on, Suwałki battle: every Russian squad has a BTR-82A next to it; the model reads as a boat-shaped 8×8 with a small turret.

## Player manual

None while behind the flag (TASK-296: BTR-82A stats).

## Out of scope

- Mount / dismount.

## Implementation notes

_Filled in by the agent when done._
