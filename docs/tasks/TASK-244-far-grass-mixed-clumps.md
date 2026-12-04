# TASK-244: Far grass looks like stripes – the far band shows the same mix of clump kinds as the near grass

- **Status**: done
- **Layers**: presentation (`GpuGrassField`, `grass_rules.gdshaderinc` / `GrassRules`, far-band and impostor grass meshes / shaders)
- **Depends on**: TASK-217b (soft: TASK-224 – still `to playtest`; its near / far bands are in the code)
- **Sections**: ADR 0033 (GPU-placed vegetation layers); TASK-224 notes (near / far grass bands, `grass_keep_share`, `grass_impostor_drawn`); docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Human playtest (2026-12-04, screenshot of a meadow at a medium distance, `true` preset): beyond the near grass the meadow shows only thin elongated strokes – single long clumps lying across the view – which looks odd. Close up it is fine, because the other clump kinds load in there too. The far grass (far band on the coarser `grass_far_cell_m` grid with wider clumps, and / or the grass impostor) apparently draws one elongated clump shape only, so its look jumps from a mixed meadow near to stripes further away.

## Acceptance criteria (testable)

- [ ] Find and record which layer draws the strokes in the human's view (near band, far band or impostor) and why only that shape shows (screenshots with each layer toggled, the distance bands from `grass_keep_share` / `grass_impostor_drawn`).
- [ ] The far grass uses the same kind mix as the near grass (`grass_pick_kind` shares per habitat), or far versions of every kind, so a meadow reads the same in kind and density from close to the far end of the grass; no single elongated shape dominates at a grazing view angle.
- [ ] A pure test of the kind selection used by the far band: over a fixture of cells its kind shares equal the near band's within a tolerance (the shader and the GDScript reference keep the same hash).
- [ ] Screenshots (frozen clouds) of the human's view and of a slow zoom over a meadow, before / after: no stripes; near grass unchanged.
- [ ] `tools/perf.sh --suite --compare`: no regression beyond 0.3 ms at `mid` / `shore` (the far band must stay cheap).

## Playtest (for the human)

1. Suwałki `true`: the meadow view from the playtest at medium distance – grass reads as mixed tufts, not lines.
2. Zoom slowly from close to far over a meadow – the grass keeps its character through the near / far hand-over.

## Player manual

none

## Implementation notes

- **Which layer, why**: the far band (`GpuGrassField` far materials, `grass_gpu.gdshader` with `far_band`). Its kind mix was already the near band's (same `grass_at` / `grass_pick_kind` hash, only the grid differed). The strokes came from the card: a far clump was ONE card `grass_far_size_k` (4) x as wide as a near one on a 4 m grid, so the blade texture was stretched into one long stroke and seen at a grazing angle it read as combs across the meadow 40-120 m out. Tiling the blade texture across the wide card and turning it to the camera (first try) was not enough.
- **Final design**: the far band is ordinary tufts again – cell `grass_far_cell_m` 2.0, `grass_far_size_k` 1.5, `FAR_CARDS` 2 crossed cards (the tiling and the camera-facing yaw are gone) – and, to pay for 8x the cells, **compute-compacted** (`CompactedScatterLayer`, GPU_SCATTER_PATTERNS section 3): `grass_far_cells.glsl` runs one thread per far cell of the square window around the camera (`window_around(camera, far reach, 2 m)`, ~14 400 threads at the 120 m cap), evaluates `grass_at` once (the shared `grass_rules.gdshaderinc`; its uniforms are now guarded `#ifndef SCATTER_COMPUTE`), applies `grass_keep_share(.., far = true)` against the cell's fade roll with the band's current reach (`GpuGrassField.set_view_distance` -> `grass_reach` in the block, so the reach follows the view), the damage field (removed / burnt, as before), the drawn ground (`shrub_drawn_ground`) and the camera frustum (`scatter_sphere_in_view`, no sun sweep: grass casts no shadow), and appends the tuft to the list of its card kind (0 grass, 1 reeds, 2 lily pad where the map has lakes). Per instance: basis = yaw x (scale x size_k x reed width, scale x kind height, same), origin on the ground, custom = (tint, dry, kind + 8 if charred, wind phase). `grass_compacted.gdshader` (`world_vertex_coords`) draws them: wind and colour (`grass_colour`, satellite tint, kind, dry, burnt) per vertex from the custom data; card, colour and fragment are the new shared include `grass_card.gdshaderinc` (also used by `grass_gpu.gdshader`).
- **Buffers / capacity / refresh**: block `GpuGrassField.compute_block()` = `ShrubField.RULES_FIELDS` up to the damage field + `GRASS_FIELDS` (`Std430Block`; the GLSL text is tested), packed from the first far material (so the near-height window and the reach stay live) + damage values; textures habitat / forest_edge / parcels / heights / shore_map / near_heights / damage (as the shrub pass). Three lists of `list_capacity(disk_cells(far max + 1 cell, cell), 1.0)` (~12 200 each, 64 B an instance, 2.3 MB in all): a list holds at most one tuft per cell of the disk, so it cannot overflow. Draw count from async counts (`CompactedScatterLayer`). `RealScaleVegetation._update_compacted` runs the pass with the shrubs' (camera moved / turned, else every 15 frames); the layer is switched with the far ring's hysteresis (`set_far_active`). `gpu_grass_far` quality still switches the whole far band off.
- **No GPU** (headless, Compatibility): `CompactedScatterLayer.available()` is false, the far band stays the vertex-derived chunk layer (`grass_gpu.gdshader`, same grid, same rules; slower, as the +1.4 ms experiment). `far_chunk_layer()` is null when compacted. **The reed impostors and the lake reed band are untouched**: they keep the old coarse grid through new preset keys `reed_impostor_cell_m` / `reed_impostor_size_k` (4 / 4) and one camera-facing card.
- **GDScript reference**: `GpuGrassField.far_tuft(cell, camera, reach, damage)` (list, origin, width, height, yaw, custom) = the shader's selection without the frustum (`GrassRules.fade_at` is the fade roll).
- **Tests**: `test_gpu_grass_field.gd` (block text, texture bindings, shader compiles, packed values, keep-share expression text shared by the shader, `far_tuft` over a window: none inside the core's fade or beyond the reach, tufts out to the end, tuft preset: size_k <= 2, cell <= 2.5, 2 cards, reed impostors keep 4 / 4, both shaders include the card include); `test_grass_rules.gd::test_the_far_band_kind_mix_equals_the_near_bands` (2 m grid vs 0.8 m grid, within 5 points) stays.
- **Screenshots** (frozen clouds, Suwalki `true`, `.screenshots/t244/`): `compute_at_28.6_1.5_180_0.3.png` etc. (balk and meadow east of the lake) read like `expB_*` (the human-approved look: small star-like tufts, no lines); `compute_at_28.6_1.5_150_0.15.png` the near / far hand-over (tufts, no strokes); `zoomc_zoom_1..4.png` a slow zoom 0.7 -> 0.12 with no visible seam between the bands.
- **Perf** (`tools/perf.sh --suite`, RX 580, 1920x1061, avg / GPU ms): before this change mid 14.25 / 13.66, shore 13.84 / 13.30, in_forest 17.81 / 17.14; vertex-derived 2 m tufts (experiment) +1.4 ms at mid / shore; now mid 14.13 / 13.52, shore 13.89 / 13.28, in_forest 17.94 / 17.28 (within +-0.15 ms of before). `--compare` against the recorded history is misleading (stale baseline).
- Lessons (GPU_SCATTER_PATTERNS section 10): a wide single card reads as a stroke at a grazing angle; Godot does not re-import a `.glsl` when an include changes; GLSL reserves `patch`.
- **Review follow-ups**: `test_far_tufts_follow_the_damage_field` (removed / burnt far tufts through the reference); `far_tuft` documents that it stands tufts on the lattice, not the drawn ground (a border tuft may differ from the shader). A change of the far reach alone (view pitch) reaches the compute pass with the next dispatch: at once when the camera moved, otherwise within `COMPACTED_REFRESH_FRAMES` (15) frames.
