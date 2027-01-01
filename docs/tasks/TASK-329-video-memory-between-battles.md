# TASK-329: Video memory does not grow from battle to battle

- **Status**: done
- **Layers**: presentation
- **Depends on**: –
- **Sections**: ARCHITECTURE "Graphics quality", "Chunked world"
- **Model**: opus
- **Topic**: Visual realism

## Goal

A long campaign session keeps its video memory: a battle gives back what it took.

## Context

Measured in TASK-317c (2026-12-26): several battles in one process add 228 MB of video memory with the second battle and 138 MB with the third. The commit before that task grows by the same amount, so the cause is older.

## Decisions (2027-01-01, autonomous run)

- It kept growing: about 270 MB of textures with every battle, no levelling off.
- Limit: no growth. The first battle fills the caches (shared textures, unit models), every later one gives back all it took.

## Acceptance criteria (testable)

- [x] `tools/memory_loop.sh` plays a battle several times in one process; the video memory after leaving does not grow from the first battle to the fourth, nor do RAM (± 10 MB) and orphan nodes.
- [x] `MEMORY_DETAIL=1` lists no object that outlived its battle.
- [x] A freed `MapView` leaves none of its parts behind (`tests/unit/test_map_view_release.gd`); `ChunkManager.release()` lets go of layers whose callables hold them (`test_chunk_manager.gd`).
- [x] The picture does not change: no drawing code is touched.

## Player manual

none

## Out of scope

- Memory of a single battle.

## Implementation notes

Done 2027-01-01. Measured with `tools/memory_loop.sh` (Suwałki, full look, 1280x720, RX 580), memory after leaving:

| | battle 1 | battle 2 | battle 3 | battle 4 |
|---|---|---|---|---|
| video before | 1544 MB | 1769 MB | 2058 MB | 2348 MB |
| RAM before | 944 MB | 1054 MB | 1163 MB | 1272 MB |
| video after | 1318 MB | 1318 MB | 1382 MB | 1318 MB |
| RAM after | 659 MB | 659 MB | 660 MB | 660 MB |

The third battle shows one 64 MB block more, with the same textures and buffers: memory the driver side had reserved and gave back after the fourth.

Checks: `tools/check.sh` ran 5539 tests; two wall-clock tests of untouched code (`test_building_field`, `test_operational_map_layers`) failed while another job ran and passed alone.

What kept the memory:

- The compute buffers of the plant fields: nothing freed them when the view went (`RealScaleVegetation.clear_fields`).
- Reference rings: `ChunkLayer` callables wrapped in lambdas (`NearHeightCache`) → `ChunkLayer.release`, `ChunkManager.release`; grass bands and their layers; `TerrainNear` ↔ `BuildingGround` (`MapView._drop_near`); `TownPaving` ↔ `TownCyclePaths` (now a weak reference).
- The shared water field of the last map stayed in statics (`WaterField.forget`).
- A battle left while the far ground texture still baked: the waiting coroutine in `BattleController` held it.
- Five labels per battle that were never added to a tree (`HudRowButton.state` of menu rows).

A lambda that uses `self` or a captured `RefCounted` holds it; a plain method callable does not. So a lambda stored in an object it captures is a leak.
