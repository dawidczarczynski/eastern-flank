# TASK-284: IFV unit: KTO Rosomak (data, catalog entry, procedural model)

- **Status**: blocked
- **Layers**: data, presentation (model), docs (unit catalog)
- **Depends on**: TASK-283
- **Sections**: GDD "Units" → "Vehicle-level battle units" (Single-unit stats, TO&E), "Stat derivation rules" → "Single-unit rules" (IFV derivation), "Factions and units"
- **Model**: sonnet
- **Topic**: Units
- **Tags**: units

## Goal

The Polish mechanised squads get their Rosomak as a separate battle unit.

## Acceptance criteria (testable)

- [ ] Catalog entry `docs/design/units/units/rosomak/unit.json` (8×8, ≈ 22 t (?), 30 mm Mk44 in Hitfist-30P, no ATGM, 7.7 m, crew 3 + 8) via `tools/unit_catalog.sh`.
- [ ] `data/units/rosomak.tres`: class `ifv`, wheeled, element HP 2, move 4, attack 5, defense 2, 1500 / 3000 m direct, shots 2, damaged `move_minus_1`, footprint 5 m; company `max_hp` = 2 (never a company type).
- [ ] New class `ifv` with a translated class label (`CLASS_IFV`, pl "BWP") and short name `ROSOM`.
- [ ] Polish mechanised TO&E pairs each squad with a Rosomak (+ command Rosomak at k = 1); expansion test: default battle Poland 20 mech units = 10 squads + 10 Rosomak.
- [ ] Procedural model `src/presentation/models/rosomak.gd` built by `/model-unit`; contract test passes (≤ 8 draws, `wheels` mechanism, turret aim like `turret_traverse`).
- [ ] Losses back of an expanded mechanised company counts the IFVs (end-to-end test with real IFVs data matches the GDD worked examples, "Losses back"; until now TASK-281 counts only the fielded squads).

## Playtest (for the human)

1. Flag on, Suwałki battle: every Polish squad has a Rosomak next to it; the model reads as an 8×8 with a small turret, in Polish camouflage.
2. Hover it: card header "IFV", name "KTO Rosomak".

## Player manual

None while behind the flag (TASK-296: IFVs as units, Rosomak stats).

## Out of scope

- Mount / dismount; the ZSSW-30 variant with Spike.

## Implementation notes

_Filled in by the agent when done._
