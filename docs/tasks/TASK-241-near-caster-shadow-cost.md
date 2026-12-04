# TASK-241: Near caster shadow cost – shrubs, map trees and impostors in fewer shadow cascades

- **Status**: ready
- **Layers**: presentation (shadow casting of the GPU shrub layer, map trees, forest impostors; `GraphicsQuality` / `LookPreset` data)
- **Depends on**: TASK-234 (soft: TASK-236 – shrubs move onto the compacted scatter layer)
- **Sections**: ADR 0036 (decision 4); ADR 0030 (amended by TASK-234); docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (shadow pass per layer and cascade, look trade-offs the human judges)
- **Tags**: battle-look, perf-scale

## Goal

Finish what TASK-234 set out to do at `mid`: its far bake saved 0.78 ms of the 3.85 ms sun-shadow cost, short of the ≥ 1.5 ms target, because most of the cost was never far – it is near casters. Measured after TASK-234 (2026-12-03, RX 580, HIGH/fsr2_quality, `mid`): near GPU shrubs 1.23 ms (1.9 M shadow triangles), map trees 0.75 ms, forest impostors 0.60 ms, terrain 0.38 ms.

Second target view (added 2026-12-04, TASK-248 split): `in_forest` runs at 17.3 ms avg – over the 16.6 ms budget – and its biggest single cost is **forest impostor shadows: 2.50 ms and 5.7 M of the view's 6.3 M triangles** (`tools/perf.sh` breakdown at the view's focus, faa6e7d; also: whole forest field 7.29 ms, full trees 3.25 ms of which their shadows 1.07 ms, all sun shadows 5.42 ms). Inside a forest the ground is in canopy shade anyway, so distant impostors casting into the near cascades buy almost nothing.

## Acceptance criteria (testable)

- [ ] Each heavy caster layer gets a shadow rule in data (`LookPreset` / `GraphicsQuality`, not code constants): its own shadow casting range and / or the cascades it casts into (e.g. shrubs only in the first split or within a few hundred metres, a cheaper shadow LOD / fewer shadow instances beyond), chosen by measurement per layer.
- [ ] Shrubs cast from a cheaper shadow geometry or a shorter range; on the GPU layer the shadow selection is done in the shader / compute pass (GPU-first rule), not per instance on the CPU.
- [ ] `tools/perf.sh --suite`: together with TASK-234, sun-shadow cost at `mid` ≥ 1.5 ms lower than the pre-TASK-234 baseline (3.85 ms), i.e. ≤ 2.35 ms; no view worse by > 0.3 ms; numbers before / after in the notes.
- [ ] `in_forest`: forest impostor shadows ≤ 0.8 ms (from 2.50 ms) in the `tools/perf.sh` breakdown at the view's focus, and the view's suite avg ≤ 16.0 ms if the impostor and full-tree shadow work reaches it (else the remainder is TASK-248's). Options to measure: impostors cast only beyond the full-tree range / only into one cascade, the baked far shadow (TASK-234 `FarSunShadow`) taking them over closer, a single quad / cross shadow proxy chosen in the compute pass.
- [ ] Full-tree shadows (1.07 ms at `in_forest`): a cheaper caster (crown proxy) or shorter range measured; taken if it does not change the near shadow look.
- [ ] Screenshots `mid`, `shore`, `in_forest` and a forest edge at ~300 m / 1 km before / after: near shrub and tree shadows read the same; any change beyond the near range is listed for the human.
- [ ] No GPU / LOW / presets without the far bake: unchanged.

- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Suwałki, `true`: zoom from the closest level out over shrubs along a shore and a forest edge – shrub and tree shadows don't pop in or out, no visible ring where casting stops.
2. Fly down into a big forest (the `in_forest` view: world x 8, z 21) and look across it towards the sun and away from it: the forest floor and the distant crowns keep their shade, no light gaps or banding where the impostor shadows end.

## Player manual

none

## Out of scope

- The far bake itself (TASK-234).
- Moving shrubs onto the compacted scatter layer (TASK-236).

## Implementation notes

_Filled in by the agent when done._
