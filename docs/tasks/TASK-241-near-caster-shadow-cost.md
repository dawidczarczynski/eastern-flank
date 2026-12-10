# TASK-241: Near caster shadow cost – shrubs, map trees and impostors in fewer shadow cascades

- **Status**: done
- **Layers**: presentation (shadow casting of the GPU shrub layer, map trees, forest impostors; `GraphicsQuality` / `LookPreset` data)
- **Depends on**: TASK-234 (soft: TASK-236 – shrubs move onto the compacted scatter layer)
- **Sections**: ADR 0036 (decision 4); ADR 0030 (amended by TASK-234); docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (shadow pass per layer and cascade, look trade-offs the human judges)
- **Tags**: battle-look, perf-scale

## Goal

Finish what TASK-234 set out to do at `mid`: its far bake saved 0.78 ms of the 3.85 ms sun-shadow cost, short of the ≥ 1.5 ms target, because most of the cost was never far – it is near casters. Measured after TASK-234 (2026-12-03, RX 580, HIGH/fsr2_quality, `mid`): near GPU shrubs 1.23 ms (1.9 M shadow triangles), map trees 0.75 ms, forest impostors 0.60 ms, terrain 0.38 ms.

Second target view (added 2026-12-04, TASK-248 split): `in_forest` runs at 17.3 ms avg – over the 16.6 ms budget – and its biggest single cost is **forest impostor shadows: 2.50 ms and 5.7 M of the view's 6.3 M triangles** (`tools/perf.sh` breakdown at the view's focus, faa6e7d; also: whole forest field 7.29 ms, full trees 3.25 ms of which their shadows 1.07 ms, all sun shadows 5.42 ms). Inside a forest the ground is in canopy shade anyway, so distant impostors casting into the near cascades buy almost nothing.

## Acceptance criteria (testable)

- [x] Each heavy caster layer gets a shadow rule in data (`LookPreset` / `GraphicsQuality`, not code constants): its own shadow casting range and / or the cascades it casts into (e.g. shrubs only in the first split or within a few hundred metres, a cheaper shadow LOD / fewer shadow instances beyond), chosen by measurement per layer.
- [ ] Shrubs cast from a cheaper shadow geometry or a shorter range; on the GPU layer the shadow selection is done in the shader / compute pass (GPU-first rule), not per instance on the CPU.
- [x] `tools/perf.sh --suite`: together with TASK-234, sun-shadow cost at `mid` ≥ 1.5 ms lower than the pre-TASK-234 baseline (3.85 ms), i.e. ≤ 2.35 ms; no view worse by > 0.3 ms; numbers before / after in the notes.
- [ ] `in_forest`: forest impostor shadows ≤ 0.8 ms (from 2.50 ms) in the `tools/perf.sh` breakdown at the view's focus, and the view's suite avg ≤ 16.0 ms if the impostor and full-tree shadow work reaches it (else the remainder is TASK-248's). Options to measure: impostors cast only beyond the full-tree range / only into one cascade, the baked far shadow (TASK-234 `FarSunShadow`) taking them over closer, a single quad / cross shadow proxy chosen in the compute pass.
- [x] Full-tree shadows (1.07 ms at `in_forest`): a cheaper caster (crown proxy) or shorter range measured; taken if it does not change the near shadow look.
- [x] Screenshots `mid`, `shore`, `in_forest` and a forest edge at ~300 m / 1 km before / after: near shrub and tree shadows read the same; any change beyond the near range is listed for the human.
- [x] No GPU / LOW / presets without the far bake: unchanged.

- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Suwałki, `true`: zoom from the closest level out over shrubs along a shore and a forest edge – shrub and tree shadows don't pop in or out, no visible ring where casting stops.
2. Fly down into a big forest (the `in_forest` view: world x 8, z 21) and look across it towards the sun and away from it: the forest floor and the distant crowns keep their shade, no light gaps or banding where the impostor shadows end.

## Player manual

none

## Out of scope

- The far bake itself (TASK-234).
- Moving shrubs onto the compacted scatter layer (TASK-236).

## Implementation notes

**Acceptance criteria outcome**

- Rule per layer in data: met – `GraphicsQuality` `shadow_casters`, GPU-side; all reaches unlimited today (every lossy reach measured did not pay), so only the lossless cascade relevance and height bounds act.
- Shrubs cheaper geometry / shorter range: **not met** – shrubs only drop out of cascades they can't reach; a shorter range was measured and did not pay at `mid` (TASK-236 had already cut their cost).
- `mid` sun shadows ≤ 2.35 ms: met (already 1.96 ms at start, 2.16–2.23 ms after; +0.2 ms suite avg, inside the gate).
- `in_forest` impostor shadows ≤ 0.8 ms: **not met** – 2.87 → ~1.5 ms; floor 0.56 ms with every impostor collapsed (vertex calls), the rest is first-cascade fill. Remainder needs compute-compacted forest impostors (TASK-248 or a follow-up). View avg ≤ 16.0 ms: met (15.68–15.92 ms).
- Full-tree cheaper caster: measured (cast through impostor cards beyond 150 m), rejected – frame 0.3 ms slower.
- Screenshots: met, no change beyond the near range (lossless rule). LOW / no far bake: unchanged. Frame suite gate: met.

**What exists**

- `ShadowCasterRules` (`src/presentation/shadow_caster_rules.gd`) + `assets/shaders/shadow_caster.gdshaderinc` (ADR 0030 amendment TASK-241): in the sun's shadow pass (orthographic projection, view not the main camera's) a caster collapses before any further vertex work (a) in a cascade its shadow cannot reach – a pixel reads the first cascade when its view depth is below the split; the reach per unit of caster height, nearer and farther separately, is computed every frame from the camera's back axis and the sun direction (top, crown radius h/2, shadow tip on flat ground) times the layer's height bound; the cascade a pass renders is told by its orthographic width against a threshold between the two cascades' widths, modelled on Godot's light sphere around each frustum slice (`cascade_of`, `slice_radius`) – and (b) beyond its layer's reach per cascade (per-item band of 10 % at the item's LOD phase). GPU only, a few globals per frame (`MapView._follow_viewport_camera` -> `update_view`); no per-instance CPU work.
- Data: `GraphicsQuality` `shadow_casters` – per layer (`shrubs`, `full_trees`, `forest_impostors`, `map_trees`) `Vector3(first-cascade reach m, later-cascade reach m, height bound m)`. All reaches are unlimited: every lossy reach measured did not pay (below), so today only the lossless cascade relevance acts.
- Layers: `shrub_compacted`, `forest_tree`, `foliage` / `foliage_solid` (map trees, shared `foliage_body.gdshaderinc` path), `tree_impostor` (map tree impostors), `forest_impostor` each `#define SHADOW_CASTER_LAYER <global>`. The forest impostors also skip colour, basis and slope lookups in the shadow pass, and their shadow fragment tests one atlas view's coverage (`impostor_coverage`) instead of blending two.
- On only with the far bake: `BattleController._finish_far_shadow` calls `ShadowCasterRules.apply` when the bake bound; `MapView.build` registers the globals off. LOW, other presets, no RenderingDevice: unchanged (globals off, shaders take the old path).
- Tools: `SHADOW_CASTER_RULES_OFF=1` (before / after), `SHADOW_CASTER_DEBUG=<layer>:<first m>:<later m>;...` (measure a reach), both forwarded by `tools/screenshot.sh`; docs: TOOLS, ARCHITECTURE (graphics quality), GPU_SCATTER_PATTERNS §7, ADR 0030 amendment.
- Tests: `tests/unit/test_shadow_caster_rules.gd` – rules in the quality data for every layer and level, height bounds cover the tallest shrub / tree / impostor picture, shaders name their layer and call the rule, shader and reference share the expressions, the cascade threshold lies between the two cascades' widths (fov / aspect / near grid), a known slice radius, reach per height for camera / sun directions, the reference's cascade and reach decisions incl. the per-item band, rules off.

**Shadow breakdown** (`tools/perf.sh --only=shadow`, RX 580, 1920 x 1061, HIGH/fsr2_quality; "saves" ms, before -> after):

| view | all sun shadows | forest impostor shadows | full tree shadows | map tree shadows | frame (baseline row) |
| --- | --- | --- | --- | --- | --- |
| mid | 1.96 -> 2.16 | 0.59 -> 0.55 | 0.10 -> 0.11 | 0.79 -> 0.65 | 13.96 -> 14.06 |
| in_forest | 6.08 -> 4.72 | **2.87 -> 1.52** | 1.53 -> 1.49 | 0.79 -> 0.70 | 16.63 -> 15.48 |
| shore | 2.59 -> n/a | – | 0.12 | 0.64 | 13.62 (before) |

`mid`: the sun-shadow target (≤ 2.35 ms, from 3.85 before TASK-234) was already met when this task started – TASK-236 moved the near shrubs onto the compacted layer (near shrub shadows 1.23 -> 0.02 ms); after this task 2.16–2.23 ms in three runs (noise ±0.2 ms; the rules change nothing measurable there). The shore "after" breakdown row was not re-run (the before run's later rows were invalid – a 200 ms window glitch); the suite covers shore.

**Not reached: `in_forest` impostor shadows ≤ 0.8 ms (now ~1.5 ms).** Experiments (`SHADOW_CASTER_DEBUG`, in_forest, impostor row): all impostors skipped by the rule 0.76 ms; only the second cascade 0.83; only the first 2.35; first + second up to 600 m 2.41; every impostor collapsed at the very top of `vertex()` in the shadow pass still 0.56 ms – the vertex-derived layer's per-cell invocations (4 vertices x every cell of every chunk in the cascade boxes) are the floor, no rule can remove them; the rest is the fill of alpha-tested cards in the sharp first cascade (impostors 250–400 m, which shade the visible forest floor). Full trees beyond 150 m casting through their impostor cards (a per-tree hand-over, built and measured, then removed): full tree shadows 1.49 -> 1.18 but impostor shadows 1.52 -> 1.96, frame +0.32 ms – rejected. A shorter full-tree shadow range alone would drop near forest shadows, so not taken. What would cut the rest: compute compaction of the forest impostors (the TASK-236 machinery: only the drawn cards are submitted, in the shadow pass too) – TASK-248's territory.

**Frame suite** (`tools/perf.sh --suite --compare`, two runs after, exit 3 then 0 – the first run's `first_fight` hitch 28.9 ms vs 19.1 was a one-frame spike, 16.5 ms in the second run; avg ms, last recorded row -> after):

| view | before | after (run 1 / run 2) | draws | k tris |
| --- | --- | --- | --- | --- |
| default_battle overview | 6.67 | 6.66 / 6.81 | 303 | 165 |
| suwalki overview | 8.28 | 8.34 / 8.33 | 370 | 408 |
| suwalki mid | 13.89 | 14.10 / 14.09 | 642 | 3002 |
| suwalki shore | 13.27 | 13.39 / 13.33 | 630 | 3048 |
| suwalki in_forest | 16.63 | **15.70 / 15.68** | 576 | 6103 |
| suwalki crop_field | 12.69 | 12.73 / 12.61 | 458 | 1815 |
| suwalki first_fight | 14.72 | 13.98 / 13.96 | 613 -> 599 | 2690 |
| suwalki stress | 16.35 | 16.09 / 16.10 | 791 -> 797 | 3924 |

Recorded run (`--suite --compare --record`, exit 0, 737ef74+dirty): default 6.72, overview 8.34, mid 14.07, shore 13.46, in_forest 15.92, crop_field 12.70, first_fight 13.98, stress 16.03 ms; draws / triangles as above. `in_forest` ≤ 16.0 ms reached in all three runs (15.68–15.92). Triangle counts do not change: a collapsed caster is still submitted. `mid` +0.2 ms in both runs (within the gate; the breakdown shows no shadow cost behind it – the extra branches in the foliage / impostor shaders, or noise).

**Screenshots** (Suwałki `true`, 1280 x 720, clouds frozen; `.screenshots/t241_before/` = `SHADOW_CASTER_RULES_OFF=1`, `.screenshots/t241_after/`; `tools/tile_compare.sh`): `view_mid` max tile 2.5 %, mean 0.08 %; `view_shore` 5.1 % / 0.63 % (the known reed-wind noise floor, ~4.3 %); `view_in_forest` 5.5 % / 0.38 % (a swaying birch branch next to the camera); forest edge ~300 m (`at:28;1.72;180;2`) ok, 0.4 % max; forest edge ~1 km (`at:28;1.72;180;7`) ok, 0.2 % max. Diff images read by hand: only wind motion, no shadow region changed. **No visual change beyond the near range** (the rules are lossless; no lossy reach is active).

`tools/check.sh`: 3815 tests, 0 failed (shard weights / slow list updated). README shot refreshed (`tools/readme_screenshot.sh`; default battle, no visible change).
