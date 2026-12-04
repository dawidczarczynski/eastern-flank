# TASK-136: Company drawn as a group of 3–4 real-size models

- **Status**: ready
- **Layers**: presentation (`UnitView`, `UnitModels`, wreck handling; core untouched)
- **Depends on**: TASK-111, TASK-134 (soft: TASK-135, TASK-232 – fewer draws per model before the model count grows; TASK-208 – continuous positions)
- **Tags**: units, battle-look
- **Sections**: GDD "Open questions" (Realistic scale – How a company is drawn), "Vision decisions"; ADR 0021
- **Model**: opus (placement on the exact surface, event timing between systems)

## Goal

Below ~3 units camera distance a company is drawn as 3–4 real-size vehicles or squads spread around its hex centre; the number of models follows its strength, destroyed ones leave wrecks. Mechanics (HP = strength, one unit per hex) do not change.

## Acceptance criteria (testable)

- [ ] Model count from HP fraction: HP 10 of 10 → 4 models (3 for 3-vehicle classes), HP 5 → 2, HP 1 → 1; never 0 while the unit lives (pure function, tested for every HP 1–10).
- [ ] Offsets: deterministic slots 50–80 m (0.35–0.55 units) from the unit's anchor point (the hex centre today, `Unit.position` after TASK-208 – keep the slot function independent of `Hex`), inside the unit's area (the hex today, its footprint radius after TASK-208), ≥ 40 m apart; the same unit always gets the same slots (no RNG draw).
- [ ] The group is drawn only when camera distance < `CameraMath.GROUP_DRAW_DISTANCE` (3.0, TASK-111); above it one model (or none) plus the marker.
- [ ] Each model's base touches the drawn terrain surface (± 0.1 m) on the Suwałki map, sampled at 20 hexes; none sunk or floating.
- [ ] Follow-up from TASK-134 (ADR 0025): the touch-the-surface check uses the drawn near surface (`TerrainNear.drawn_height_at`) wherever near chunks are built; `MapView.mesh_height_at` (36 m lattice) can be off by 0.2 m on average and a few metres on steep slopes. Grid lines and overlays at the group distance have the same gap – record in the notes whether they were fixed.
- [ ] A damage event removing strength turns the last model(s) into wrecks (smoke, no pop); a kill leaves wrecks for all; no state read except via events / `GameState`.
- [ ] Movement, attacks, muzzle flash and selection use the group's lead model as origin/target; hex-based picking unchanged.
- [ ] Frame time at distance 1.2 and 3 on Suwałki with 4 groups visible ≤ the ADR 0021 numbers + 1 ms.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Zoom into a company: 3–4 vehicles standing in the hex; damage it and watch models turn into wrecks.
2. Zoom out past ~3 units: the group collapses to the marker without flicker.

## Player manual

§ Units / Screen: a company shows as a group of vehicles or squads when zoomed in; the number of vehicles follows its strength; one tag per company.

## Out of scope

- Platoon as tactical unit (Option B, GDD open question); effects rescale (TASK-137).

## Implementation notes

_Filled in by the agent when done._
