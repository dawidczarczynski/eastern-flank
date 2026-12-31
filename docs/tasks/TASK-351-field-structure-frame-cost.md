# TASK-351: Win back the frame time of the field structure on ULTRA

- **Status**: idea
- **Layers**: presentation (ground shaders)
- **Depends on**: TASK-350
- **Sections**: ADR 0056 (frame limits); ARCHITECTURE "Terrain rendering"
- **Model**: opus
- **Topic**: Performance
- **Tags**: battle-look

## Goal

The structure inside the fields (`fs_factor`, TASK-350) costs at most 0.5 ms a frame on ULTRA, with the picture the human accepted.

## Context

- Accepted by the human on 2026-12-31 as it is: +0.5 to +1.1 ms in 6 of the 9 `suwalki` views against master. ULTRA becomes the default level with a hard limit of 22.2 ms (ADR 0056); `stress` is at about 21 ms.
- `fs_factor` returning 1 brings the views back to master. The rows' passes and the spots are nearly free, the soil zones (`fs_soil` and its tones) carry the cost, also where they are switched off by their values: it is the shape of the compiled shader, not the arithmetic.
- Tried without gain (TASK-350): noise from a table texture, one call instead of two, soil tones in a texture, `fs_on` compiled in, both values packed into one register.
- Not tried: the soil zones baked into a world-space texture; the structure drawn only by the far macro bake and a cheaper near version.
- Single runs vary by 0.2 to 0.3 ms, and `start` / `overview` sometimes by 1.7 ms: measure variants in turns.

## Acceptance criteria (testable)

- [ ] `crop_field`, `village`, `first_fight` and `stress` on ULTRA are at most 0.5 ms above the same build with `fs_factor` returning 1, two runs each in turns.
- [ ] Before / after pairs from 700 m, 1.5 km and 3.5 km on hex 38:34 show the same fields.

## Implementation notes

_None yet._
