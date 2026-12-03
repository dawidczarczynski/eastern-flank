# TASK-241: Near caster shadow cost – shrubs, map trees and impostors in fewer shadow cascades

- **Status**: blocked
- **Layers**: presentation (shadow casting of the GPU shrub layer, map trees, forest impostors; `GraphicsQuality` / `LookPreset` data)
- **Depends on**: TASK-234 (soft: TASK-236 – shrubs move onto the compacted scatter layer)
- **Sections**: ADR 0036 (decision 4); ADR 0030 (amended by TASK-234); docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (shadow pass per layer and cascade, look trade-offs the human judges)
- **Tags**: battle-look, perf-scale

## Goal

Finish what TASK-234 set out to do at `mid`: its far bake saved 0.78 ms of the 3.85 ms sun-shadow cost, short of the ≥ 1.5 ms target, because most of the cost was never far – it is near casters. Measured after TASK-234 (2026-12-03, RX 580, HIGH/fsr2_quality, `mid`): near GPU shrubs 1.23 ms (1.9 M shadow triangles), map trees 0.75 ms, forest impostors 0.60 ms, terrain 0.38 ms.

## Acceptance criteria (testable)

- [ ] Each heavy caster layer gets a shadow rule in data (`LookPreset` / `GraphicsQuality`, not code constants): its own shadow casting range and / or the cascades it casts into (e.g. shrubs only in the first split or within a few hundred metres, a cheaper shadow LOD / fewer shadow instances beyond), chosen by measurement per layer.
- [ ] Shrubs cast from a cheaper shadow geometry or a shorter range; on the GPU layer the shadow selection is done in the shader / compute pass (GPU-first rule), not per instance on the CPU.
- [ ] `tools/perf.sh --suite`: together with TASK-234, sun-shadow cost at `mid` ≥ 1.5 ms lower than the pre-TASK-234 baseline (3.85 ms), i.e. ≤ 2.35 ms; no view worse by > 0.3 ms; numbers before / after in the notes.
- [ ] Screenshots `mid`, `shore`, `in_forest` and a forest edge at ~300 m / 1 km before / after: near shrub and tree shadows read the same; any change beyond the near range is listed for the human.
- [ ] No GPU / LOW / presets without the far bake: unchanged.

## Playtest (for the human)

1. Suwałki, `true`: zoom from the closest level out over shrubs along a shore and a forest edge – shrub and tree shadows don't pop in or out, no visible ring where casting stops.

## Player manual

none

## Out of scope

- The far bake itself (TASK-234).
- Moving shrubs onto the compacted scatter layer (TASK-236).

## Implementation notes

_Filled in by the agent when done._
