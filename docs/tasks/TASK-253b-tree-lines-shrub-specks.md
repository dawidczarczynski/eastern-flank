# TASK-253b: Far landscape look (B) – continuous tree lines / hedgerows and shrub specks

- **Status**: ready
- **Layers**: presentation (`tree_features.gd`, `tree_feature_set.gd`, `shrub_field.gd`, shaders)
- **Depends on**: TASK-199b, TASK-215b, TASK-217a (all done) (soft: TASK-253a)
- **Sections**: docs/design/look_references.md sections 3–5; docs/GPU_SCATTER_PATTERNS.md (read first); TASK-199b, TASK-215b, TASK-217a notes; parent TASK-253
- **Model**: opus
- **Tags**: battle-look

## Goal

Fields are framed by dense, continuous tree lines and hedgerows with an uneven top and bushes underneath; from 300 m+ the dark specks along balks read as soft volumes with a sunlit top and shadowed underside, not black dots. Tree lines and shrub specks live on the same balks, so they are done together. `true` preset only.

## Acceptance criteria (testable)

- [ ] Rows follow real OSM tree lines (TASK-199b `TreeFeatureSet`) and hedge balks (TASK-215b): coverage along a line has no gap longer than 1.5 x the crown spacing (test on a fixture line).
- [ ] Placement, kind, height jitter (uneven top: height varies >= +-25 % along a row), tint and LOD are hash-placed on the GPU (TASK-217 framework); no per-instance CPU plan; any per-chunk CPU plan > ~20 ms is justified in Implementation notes.
- [ ] A GDScript reference of the shader hash exists; test: reference output equals expected values for 5 fixed inputs and is deterministic for the same seed.
- [ ] Bushes under rows come from the GPU shrub layer (`ShrubField`): a row has shrubs at the base with density >= 1 per 3 m of line within the near ring **[ASSUMPTION – tune after look]**.
- [ ] Specks: at 300 m+ no shrub / row element renders flat black: min albedo luminance >= 0.06 and the underside / top ratio set in data (sunlit top lighter than underside by >= 1.5x) **[ASSUMPTION]**.
- [ ] Specks: size floor at distance so that no instance is < 2 px at 1500 m (LOD thins or merges instead of shrinking to dots); test on the LOD function.
- [ ] `balanced` preset draws exactly as before (test: no tree-line / shrub rows built, same draw count).
- [ ] Budget: <= +0.5 ms at suite view `mid`; draw calls <= +6 at `mid`; absolute 16.6 ms gate holds at overview, mid, shore, in_forest, crop_field, first_fight, stress.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. `SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`; camera over farmland at 300, 800 and 1500 m; compare with the reference shot (look_references.md section 3).
2. Expect: continuous tree lines framing the fields, uneven tops, bushes underneath; no black dots at parcel edges, soft volumes with light top and darker underside instead.
3. Check the `balanced` preset looks unchanged.

## Player manual

none

## Out of scope

- Light and haze (TASK-253a), forest edge (TASK-253c).
- Villages / buildings (TASK-193+), roads (TASK-202), tall meadow (TASK-252), near grass.

## Implementation notes

_Filled in by the agent when done._
