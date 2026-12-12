# TASK-266: Road ribbon build time on dense road nets (town battles load in ~200 s)

- **Status**: ready
- **Layers**: presentation (`FeatureRibbons`, `RoadRibbons`, `WaterSurfaces`, `Bridges`, `MapView.build`)
- **Depends on**: –
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; Implementation notes of TASK-202 (real roads), TASK-195a ("Open": the load-time breakdown)
- **Model**: opus (finding the hot spot in a ~750-line mesh builder and moving it to worker threads or chunks without changing the look)
- **Tags**: battle-look, perf-scale

## Goal

A battle over a town loads about as fast as a village battle. Today the Suwałki town contact battle takes ~200 s to "scene built", and ~150 s of that is the one-shot road / river ribbon build on the main thread.

## Measurement (2026-12-12, during TASK-195a)

Measured by stage with temporary prints in `tools/screenshot.sh` (RX 580, Windows Godot). `SCREENSHOT_SCENARIO=contact_battle SCREENSHOT_SCALE_PRESET=true` is the theatre cut at Suwałki town, the `suwalki_town` frame-suite group.

| Stage | Time |
|---|---|
| Total to "scene built" | ~196 s (`suwalki_battle`: ~51 s) |
| `MapView.build` | 168 s |
| **`FeatureRibbons.add_to`** (road / rail / river ribbons, `WaterSurfaces.build`, `Bridges.build`, all on the main thread) | **148 s** |
| Coarse terrain | 6.1 s |
| Water shaping | 4.1 s |
| Forest | 2.4 s |
| Tree lines | 1.5 s |
| Buildings setup | 0.6 s |
| Unit portraits | 8.2 s |
| Chunk prebuild | 9.2 s |

Which of the parts inside `add_to` dominates (road ribbons, the drape callable per point, water surfaces or bridges) is not measured yet.

## Acceptance criteria (testable)

- [ ] The time of `FeatureRibbons.add_to` is broken down per kind and per step: planning, drape and mesh building. The numbers for the town cut and the Suwalki battle are recorded in the notes.
- [ ] The town contact battle reaches "scene built" in <= 90 s, and `FeatureRibbons.add_to` takes <= 15 s there. The work moves to `WorkerThreadPool`, the hot spot gets cheaper, or the ribbons are built per chunk.
- [ ] The look is unchanged: before / after `at:` shots of a town street and a village road (`tools/side_by_side.sh`) show the same picture, and the existing ribbon tests pass.
- [ ] `suwalki_battle` load time does not get worse.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0. The run is recorded with `--record`.

## Player manual

None.

## Implementation notes

_Filled in by the agent when done._
