# TASK-316: Windows and doors visible from farther away

- **Status**: ready
- **Layers**: presentation (building shaders, `BuildingMeshes`, `BuildingField`, `BuildingStyle`)
- **Depends on**: TASK-196b (soft: TASK-274f)
- **Sections**: ARCHITECTURE "Terrain rendering"; Implementation notes of TASK-196b ("Detail distance")
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Buildings read as houses, not bare blocks, at the distances the game is played at.

## Context

- Human, 2026-12-25: "improve the rendering of buildings too - windows and doors should be visible from a greater distance".
- Today the facade grammar (`building_facade.gdshaderinc`) shares the fade of the wall material: 100 -> 200 m (`BuildingStyle.FADE_START_M / FADE_END_M`). It is drawn at LOD0 only (to ~400 m, `BuildingLod.NEAR_M`); LOD1 meshes carry no facade data (CUSTOM1).
- The shader already falls back to the area average of the windows when a pixel nears the window size, so it can go farther without moire.

## Acceptance criteria (testable)

- [ ] The facade has its own fade distances, separate from the material detail; the material and relief fades keep their values (test).
- [ ] Windows, doors and gates are drawn at full strength over the whole LOD0 range (~400 m).
- [ ] LOD1 draws a simplified facade (windows, doors, no curtains / stains / shutters) and fades it out by ~1 km (**[ASSUMPTION]**, final value from the measurements). Beyond that the wall keeps the average tone: no jump in wall brightness at the end of the fade.
- [ ] No visible change of the window layout at the LOD0 -> LOD1 hand-over for buildings whose LOD1 walls match LOD0; simplified outlines are listed as a known limit.
- [ ] No moire or shimmer in still images at 200, 400, 700 and 1000 m; before / after pairs of a village and of a town attached.
- [ ] Load time of `contact_battle` and `suwalki_battle` grows by at most 0.3 s each; the added mesh memory is recorded.
- [ ] Layer budget: at most +0.3 ms at `town` and `village`, no extra draw calls.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Zoom out slowly from a village and from the town: windows and doors stay visible to several hundred metres and dissolve without a visible step.
2. Pan at a medium zoom: the walls do not shimmer.

## Player manual

None.

## Out of scope

- Wall and roof textures, colours and light (TASK-317).
- Shop fronts and signs (TASK-273), landmark buildings (TASK-197).

## Implementation notes

_To be filled in._
