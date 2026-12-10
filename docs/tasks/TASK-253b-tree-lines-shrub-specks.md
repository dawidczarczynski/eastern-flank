# TASK-253b: Far landscape look (B) – continuous tree lines / hedgerows and shrub specks

- **Status**: to playtest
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

ADR 0041 (docs/adr/0041-gpu-tree-lines.md); GPU_SCATTER_PATTERNS.md section 3, items 10–12.

**What**
- `TreeLines` (src/presentation/tree_lines.gd, twin `assets/shaders/tree_lines.gdshaderinc`): once per map on the `true` preset the hedge balks (`ParcelMap.hedge_lines`, kept to BALK pixels), the OSM tree rows (`TreeFeatureSet.rows`) and the roadside lines (`TreeFeatures.roadside_lines`, the 80 m pieces TreeFeatures planted before) are cut into the runs where a tree may stand (`TreeFeatures.stands_at`, the old placement rules) and into pieces of at most 64 slots, packed into two float textures (vertices; pieces + per-piece bounds). Every tree is a pure function of (seed, slot, piece): slot spacing per kind (hedge 4 m, row 5.5 m, road 7 m; `LookPreset` `tree_line_*`), jitter half a slot along (max gap 1.5 x spacing), across within the kind's width, species birch / oak / alder by kind, size 0.4–1.0 of the species height, an uneven top (value noise of 35 m wavelength, +-30 %) and +-10 % own jitter, yaw, the forest's tint parts.
- Full trees: `tree_line_cells.glsl` is a source of the forest's full-tree `CompactedScatterLayer` (new `add_source`: extra pipelines in the same compute list appending to the same lists) – same models, materials, shadows and hand-over band, no extra draw; lists grow by `TreeLineField.capacities`.
- Impostors: the same shader with `impostor_pass` set feeds TreeLineField's own compacted list of quads (`tree_line_impostor.gdshader`), from the full-tree band to `tree_line_far_m` (4 km), in view, with piece-level culling by bounds.
- Bushes: the line runs are painted as HEDGE habitat in `VegetationMasks` (`extra_hedges`), so `ShrubField` grows its hedge shrubs (~1 per 2 m) under every line.
- Specks: `SpeckLook` (twin `speck_look.gdshaderinc`) on shrub impostors (both paths) and line impostors: albedo x0.7 at the base to x1.15 at the top (ratio 1.64), luminance floor 0.06 (black turns dark green), size floor 0.0026 rad (~2.6 px at 720p with the 40 deg camera) with thinning that keeps the covered length (lines) or area (shrubs).
- `balanced` / `current`: no `TreeLines`, no line node; `FoliageChunks.gpu_tree_lines` (true only) switches off the CPU hedge-balk trees (`ScatterPlanner.plan_hedges(real_hedges)`) and TreeFeatures' rows / roadside lines (`plan(rows)`); procedural strip-parcel hedges stay on the CPU.

**Decisions**
- CPU work is map data only: `TreeLines.build` on the worker threads, ~2.2 s on suwalki_battle (1660 hedge lines, 3.3 km of OSM rows, the roads; ~1500 pieces); it was 17 s single-threaded at 2 m sampling, now sampled every slot spacing. Justification: it replaces the per-chunk CPU plans of these trees; the battle scene builds in 39.6 s vs 40.3 s before (screenshot timing).
- A first impostor version derived each tree in the vertex shader (one quad instance per slot, ~96 k): +1.5 ms everywhere, ~1.2 ms of it even with every quad culled at once (tiny instances, every pass). Compacting in compute made every view faster than before.
- The impostor node is bounded from setup on so its pipelines compile during loading (otherwise 2 compiles in `overview`).

**Shots** (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, at 20;22;30 distances 2 / 4 / 5.5 / 10.4 ≈ 290 / 580 / 800 / 1500 m, .screenshots/t253b/y_*.png vs .screenshots/t253a/d_*.png): fields along the dirt road and balks are now framed by continuous rows with uneven tops (dense double alley along the road at 290 m; continuous dark-green lines along parcel edges at 800 m and 1500 m, where before there were short sparse rows). look_stats: terrain luma -0.01, near saturation +0.01 – no global shift. Far shrub specks are fewer black dots; a few dark single bushes remain at 290 m (near meshes, not impostors).

**Frame suite** (RX 580, 1920x1061, HIGH/fsr2_quality, warm; `--compare --record` exit 0 against the 474afc8 rows, recorded in docs/perf/history.csv): mid -0.59 ms / -21 draws, shore -0.54, in_forest -0.48, stress -0.25, first_fight -0.22 ms; no view over 16.6 ms.

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles
default_battle  overview         6.92      7.38     6.28     1.02    303     165     7.38       0        0
suwalki         overview         8.29      8.71     7.68     1.27    368     414     8.72       0        0
suwalki         mid             13.26     13.89    12.54     1.66    636    2293    36.28       2       45
suwalki         shore           12.10     12.46    11.42     1.65    629    2359    23.32       0        0
suwalki         in_forest       13.82     14.44    13.02     1.51    576    4269    33.90       2        0
suwalki         crop_field      12.62     13.31    11.95     1.53    475    1773    30.15       2        0
suwalki         first_fight     13.77     16.41    13.04     1.64    618    2368    16.41       0        8
suwalki         stress          15.89     16.46    15.08     2.06    824    3667    99.14       2        2
```

**first_fight hitch (intermittent)**: some runs (5 of ~9 with this task) had one frame of 36–37.5 ms in `first_fight` (624 draws in those runs vs 618 in the clean ones), the others 16.4–17.9 ms. The parent commit 96ed263 measured 16.8 ms in its one run. Switching either part of the lines off (near source / far impostors, temporary toggles, removed) gave 17.9 / 18.0 ms, and the full task then also ran clean (16.75, 17.0, 16.4 ms) – so the hitch is not tied to one line part. The extra draws point at an effect of the played fight whose first frame lands in the sample window in some runs (first-use cost of battle effects in play: TASK-240). Watch for a stutter when the first shot of a battle burns a target.
