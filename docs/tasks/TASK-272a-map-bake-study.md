# TASK-272a: Map bake at import (1/3) – study, ADR and measurement: semantic data + baked meshes, lean runtime

- **Status**: idea
- **Layers**: tooling (importer), core (data formats), presentation (loading)
- **Depends on**: – (soft: TASK-266, TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; ADR 0043; Implementation notes of TASK-195a, TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

A battle loads by reading finished data, not by computing geometry: everything derivable from the map is baked by the importer, and the game runtime stays as lean as possible.

## Context

- Today the importer writes semantic data into the tactical layer chunks (footprints, tags, ids of buildings; roads; water), and every battle load computes the heavy geometry again: on the Suwałki town cut `MapView.build` 168 s, of which `FeatureRibbons.add_to` (road / river / rail ribbons, water, bridges) 148 s; chunk prebuild 9.2 s (building LOD1 plans ~0.6 ms a building, ground fit). Vilnius terrain viewer drape did not finish after 8 min (TASK-266 notes).
- TASK-266 / TASK-270 make the runtime build faster; they stay (soft dependencies): the bake of a whole campaign area must also take minutes, not hours.
- Siblings: TASK-272b (ribbons + drape), TASK-272c (buildings + ground + style). TASK-273 (building features from photos) builds on the baked style.

## Decisions so far

- 2026-12-16, human: bake everything that can be baked; runtime "as lean as possible".
- 2026-12-16, human: a disk cache filled on first load is rejected – the first battle would still load slowly. The data ships with the game for the whole campaign area.
- 2026-12-16: two formats produced in one import pass: (1) semantic data for `src/core/` / `src/ai/` (footprints, road graph, water, terrain, building attributes incl. `shop` / `amenity`), (2) baked meshes for the presentation (ribbons, drape, flattened ground, building masses LOD1 / LOD0, masks, style picks in vertex data). Raw OSM stays outside the game (only the extract and its date are recorded).
- 2026-12-16: runtime keeps only what cannot be stored: GPU camera-local scatter, LOD choice and culling, dynamic things (units, effects, destruction, weather, time of day).
- 2026-12-16: split into study + ADR (this task), then 272b ribbons, then 272c buildings.

## Open questions (for /refine-task)

1. Measurement: bake time and data size of the whole campaign area (Suwałki theatre) with today's generators, per layer; which layers dominate.
2. File format and granularity of the baked meshes: per tactical layer chunk, per LOD; compression; load path (streamed with `ChunkManager` or loaded behind the loading screen).
3. Generator version: one global number or one per layer; what the game does on a mismatch (dev: compute live with a warning; release: refuse?).
4. Stale-bake guard: a `tools/check.sh` test that fails when a generator changed without a rebake – how is "changed" detected (version bump discipline vs. hash of the generator sources)?
5. Incremental, parallel rebake: what invalidates a chunk (its map data, neighbour chunks for ribbons / drape, the generator version, `.tres` style data).
6. Tuning loop: dev preview that re-bakes only around the camera with the same code; how fast must it be.
7. Where the baked data lives in the repo (`data/maps/…`), git size / LFS (data size is not a constraint, but clone time?).
8. Which current runtime builders become bake-only code, and whether the presentation code may run in the importer (Godot headless tool) or must move to a shared layer.
9. Interaction with the far bakes that already run at load (far sun shadow TASK-234, terrain far macro TASK-235): bake them too?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None (load time only).

## Out of scope

- A runtime cache on first load (rejected).
- The bake implementation itself (TASK-272b, TASK-272c).

## Implementation notes

_Idea only._
