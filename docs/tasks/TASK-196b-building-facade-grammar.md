# TASK-196b: Building facade grammar and weathering

- **Status**: blocked
- **Layers**: presentation (`building_facade` shader grammar, style data)
- **Depends on**: TASK-196a (soft: TASK-195b)
- **Sections**: ADR 0043, ADR 0025, docs/GPU_SCATTER_PATTERNS.md; no GDD section
- **Model**: opus
- **Tags**: battle-look

## Goal

Walls get windows, doors, plinths and weathering laid out by rules in wall space, so houses read as houses, barns as barns and blocks as blocks.

## Acceptance criteria (testable)

- [ ] The grammar is procedural in the shader, in wall space from `wall_info` CUSTOM0 (wall id, azimuth, wall length m, floor count; uv = metres along wall x metres height); windows are shaded (dark glass, frame, sill), no geometry, no atlas.
- [ ] Style data (196a `.tres`) gains per type and era: window width, spacing, sill height, share of wall, door rule, plinth height; a GDScript twin of the layout (`BuildingFacadeLayout`) is unit-tested.
- [ ] Rows by floor count: a 3-floor wall of 12 m gives 3 window rows; floor height from style (house 2.8 m, apartments 3.0 m, data values).
- [ ] Windows are centred in bays: a 9 m wall with 1.2 m windows at 3 m spacing gives 3 windows with equal 1.5 m margins (twin test); a wall shorter than one bay has 0 windows.
- [ ] Door on the street-side wall only: exactly 1 door per house at floor 0, none on other walls; barns and silos have none by rule except a 3 m gate on barns' long wall.
- [ ] Barn gable walls are blank (0 windows); halls / industrial get strip windows (continuous band, height 1.2 m at 4 m, data values).
- [ ] Per-building params (style, era, seeds) come from 196a custom data; no per-building texture; the layout is identical in the shader and the twin for 100 random walls (tolerance 1 cm).
- [ ] Weathering by era: darker plinth (0-0.6 m, -25 % albedo), vertical stains under sills (length 0.5-1.5 m hashed), moss / dirt on old roofs (pre-war > 1960-89 > post-2000 strength), brighter new plaster (+10 % post-2000); strengths are data.
- [ ] LOD1 and far keep material only (no grammar); the grammar fades in with 196a's 60-120 m fade, no swimming (mip-aware window edges, no moire at 120 m, checked in screenshot).
- [ ] Budget: <= 0.6 ms more than 196a at suwalki_town/town and suwalki/village; total of 196a + 196b <= 1 ms over flat-shaded (RX 580, HIGH, 720p); draw calls +0; slowest LOD0 job <= 50 ms.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.
- [ ] Before/after screenshots via `tools/side_by_side.sh` (village 0.4 / 1.2 / 5, block estate 1.2) Read against docs/design/look_references.md: houses read as houses, no stretching on gables; `tools/readme_screenshot.sh` refreshed.

## Playtest (for the human)

1. Fly over villages and Suwałki: windows in rows, one door per house, blank barn gables, strip windows on halls, blocks look like blocks.
2. Zoom from far to ~100 m: facade detail fades in without swimming or moire.

## Player manual

None.

## Out of scope

- Interiors; landmark buildings (TASK-197); weather and seasons; window geometry.

## Assumptions

- The grammar affects only the `true` VisualScale preset, LOD0 only.

## Implementation notes

_Filled in by the agent when done._
