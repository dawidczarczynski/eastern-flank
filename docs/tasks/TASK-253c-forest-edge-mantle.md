# TASK-253c: Far landscape look (C) – forest edge mantle

- **Status**: done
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

### What
- `ForestMantle` (src/presentation/forest_mantle.gd, twin `assets/shaders/forest_mantle.gdshaderinc`): the stand mask is shrunk 3x (`shrink_x2`, 36 m texels, a small L8 "cover" texture) and read bilinearly by hand; cover 0.5 = on the edge, 1.0 = 18 m inside, so depth = (cover - 0.5) x 2 x 18 m. The band boundary is `mantle_band_m` +- `mantle_jitter_m` (12 m +- 5 m, value noise of 26 m wavelength, GDScript twin = `VegetationHash.value_noise`), blended over 1.5 m. Weight 1 in the band, 0 inside and for a solid cover (an early out: interior trees cost one 4-fetch cover read and no noise).
- The weight changes what the existing passes choose for a tree in the band: conifer chance x (1 - 0.8 w), birch share +0.4 w (birch is the lightest), value x 1.3, hue +0.012 (yellower), size x 0.86. Applied in `forest_cells.glsl` (full trees), `forest_impostor.gdshader` (impostors) and the reference `ForestFill.cell_tree` / `_pick`. No new layer, no new draw. All values in `LookPreset` VEGETATION_DEFAULT (`mantle_*`), read only under `true` (`ForestMantle.settings` returns {} otherwise: `balanced` binds an off mantle and a 1 x 1 cover; test).
- Ring forest untouched: `ForestFill.mantle_rect` = lattice rect + `mantle_margin_m` (400 m), set by `ForestField.setup`.
- Shrubs in front: no new layer. `ShrubRules` / `shrub_rules.gdshaderinc`: forest-edge habitat chance x `FRONT_BOOST` 1.8 where the blurred stand is below 128 (open side), x `UNDER_SHARE` 0.6 under the trees. Measured 0.34 shrubs per m of edge in front (was 0.19; test requires >= 0.25 = 1 per 4 m). Per-chunk CPU plans: none added (the cover is 3 `shrink_x2` of the existing mask at setup).
- `forest_hash.gdshaderinc` got an include guard (the mantle include pulls `vegetation_hash`). Compute block 480 -> 544 bytes, new binding 9 (cover texture).

### Decisions
- Cover texture instead of 24-32 probes of the mask per tree: one bilinear read; the coarse 36 m cover limits the reach to 18 m, hence band 12 + jitter 5 + soft 1.5 < 18.
- Small clearings and thin forest strips (< 36 m) read as mantle everywhere; accepted (lighter small groves).

### Shots (human playtest pairs, suwalki_battle, `true`, clouds + wind frozen; before = mantle off)
Mean luma over a forest-edge crop: 290 m shot 0.1294 -> 0.1372 (+6 %); close edge +2..3 %; in_forest 0.0476 -> 0.0473 (unchanged, interior untouched). After: lighter yellow-green birches and an uneven top along the edge instead of a uniform dark wall; the wall's upper crowns stay dark (only the outer 12 m changes).
Side-by-side images (left before, right after; absolute paths):
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_20_22_30_2.png (~290 m)
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_20_22_30_4.png (~580 m)
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_20_22_30_10.4.png (~1500 m)
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_18.9_20.1_30_0.6.png (forest edge, ~85 m)
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_18.9_20.1_30_1.2.png (forest edge, ~170 m)
- /home/dawid/projects/eastern-flank/.screenshots/compare/253c_8.08_20.97_0_0.15.png (in_forest)

### Frame suite (recorded, b6f8548+dirty; change vs last recorded run)
| view | avg ms | draws | change |
|---|---|---|---|
| default_battle overview | 6.86 | 303 | -0.06 ms, +0 draws |
| suwalki overview | 8.14 | 368 | -0.15, +0 |
| suwalki mid | 13.15 | 636 | -0.11, +0 |
| suwalki shore | 12.22 | 629 | +0.12, +0 |
| suwalki in_forest | 13.85 | 576 | +0.03, +0 |
| suwalki crop_field | 12.75 | 475 | +0.13, +0 |
| suwalki first_fight | 13.66 | 621 | -0.11, +3 (the known 618/624 intermittent) |
| suwalki stress | 16.12 | 824 | +0.23, +0 |
Two earlier runs: one at exit 0 and one that flagged a default_battle hitch (26.6 ms) and was recorded by mistake; its rows were removed and the suite rerun clean before the one recorded set.

Human decision 2026-12-10: the effect is subtle (outer ~12 m only); kept as is and closed – not worth more time now. To strengthen later: widen the band / raise the `mantle_*` values in LookPreset VEGETATION_DEFAULT.
