# TASK-285: IFV unit: BMP-3 (data, catalog entry, procedural model; later TO&E variant)

- **Status**: blocked
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283 (soft: TASK-284 – class `ifv` first)
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation)
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

Russia gets a tracked IFV with an ATGM, available as a TO&E variant of the motor rifle company (BMP-3 companies).

## Acceptance criteria (testable)

- [ ] Catalog entry `bmp3` (tracked, 18.7 t, 500 hp, 100 mm 2A70 with Arkan ATGM + 30 mm 2A72, 7.1 m, crew 3 + 7).
- [ ] `data/units/bmp3.tres`: class `ifv`, tracked, element HP 2, move 5 (26.7 hp/t), attack 6 (+1 vehicle ATGM), defense 2, 1500 / 3000 m, shots 2, `move_minus_1`, footprint 5 m.
- [ ] A second Russian TO&E (`ru_motor_rifle` BMP variant) selectable per formation; the default stays BTR-82A (decided by the human 2026-12-22: BTR-82A now, BMP-3 as this later, separate variant).
- [ ] Procedural model `src/presentation/models/bmp3.gd` via `/model-unit`; contract test passes (≤ 8 draws).

## Playtest (for the human)

1. Flag on, a formation using the BMP variant: the BMP-3 reads as a low tracked hull with a turret carrying a short 100 mm and a 30 mm barrel, Russian camouflage.

## Player manual

None while behind the flag (TASK-296: BMP-3 stats).

## Out of scope

- Modelling the 5.5 km ATGM reach as a second weapon profile.

## Implementation notes

_Filled in by the agent when done._
