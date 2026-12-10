# TASK-253c: Far landscape look (C) – forest edge mantle

- **Status**: ready
- **Layers**: presentation (forest edge scatter, shaders)
- **Depends on**: TASK-190, TASK-199b (done) (soft: TASK-253a, TASK-253b)
- **Sections**: docs/design/look_references.md sections 3–5 (forest crown variety); docs/GPU_SCATTER_PATTERNS.md (read first); TASK-190 (forest as one dark canopy), TASK-225 (off-map forest budget); parent TASK-253
- **Model**: sonnet
- **Tags**: battle-look

## Goal

The forest edge is irregular, with lighter species and shrubs in front, instead of one dark uniform wall. GPU-placed; `true` preset only.

## Acceptance criteria (testable)

- [ ] Edge band (outer 12 m of a forest polygon **[ASSUMPTION]**) has an irregular depth: the band boundary varies by >= +-4 m along the edge (noise in the shader, reference function in GDScript, test with 5 fixed inputs).
- [ ] Mantle uses lighter species: mean albedo luminance of edge trees is >= 1.2x the canopy interior (values in `LookPreset` / data, not in code).
- [ ] Shrubs in front of the edge via the GPU shrub layer, density >= 1 per 4 m of edge **[ASSUMPTION]**; no per-instance CPU plan (per-chunk CPU plan > ~20 ms needs justification in notes).
- [ ] Off-map forest (TASK-225 ring) is unchanged or costs <= +0.0 ms there; the mantle is limited to the playable map plus the near margin.
- [ ] `balanced` preset draws exactly as before (test).
- [ ] Budget: <= +0.3 ms at suite views `in_forest` and `mid`; draw calls <= +4 at each; absolute 16.6 ms gate holds at overview, mid, shore, in_forest, crop_field, first_fight, stress.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`; camera 300–1500 m over farmland facing a forest edge; compare with the reference shot.
2. Expect: ragged forest edge, lighter trees and shrubs in front, no single dark wall.
3. Check the `in_forest` view still looks right from inside.

## Player manual

none

## Out of scope

- Light and haze (TASK-253a), tree lines and shrub specks (TASK-253b).
- Villages / buildings (TASK-193+), roads (TASK-202), tall meadow (TASK-252), near grass, off-map forest budget itself (TASK-225).

## Implementation notes

_Filled in by the agent when done._
