# TASK-351: Win back the frame time of the field structure on ULTRA

- **Status**: done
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

- [x] `crop_field`, `village`, `first_fight` and `stress` on ULTRA are at most 0.5 ms above the same build with `fs_factor` returning 1, two runs each in turns.
- [x] Before / after pairs from 700 m, 1.5 km and 3.5 km on hex 38:34 show the same fields.

## Implementation notes

**Done 2027-01-01.**

- The cost was neither the noise nor the soil tones. The structure needs the direction of the rows, and the shader compiler kept the sine and cosine from the start of the parcel until the structure used them, two more registers held through the whole ground shader. On the RX 580 that passes a step after which the GPU runs fewer pixels at once: +1.2 ms at `crop_field`, +0.5 ms even in views with no crops near.
- Found by halving the shader at `crop_field` (average ms): structure off 16.43, whole structure 17.83, whole structure with a constant row direction 16.45, any use of both row coordinates 17.6, of one of them 16.5 to 16.7.
- Fix: `rows_direction` in `terrain_material.gdshaderinc` computes the direction again from the angle code, written so that the compiler does not reuse the earlier values. Simplifying it brings the cost back; a test in `test_field_structure.gd` guards the call.
- One change in the picture: in a headland the uneven passes now run along the field's rows, not along the edge. Keeping the turn needs one more register and costs the 1.2 ms again. The pairs differ in 0.3 to 0.6 % of the pixels.
- Tried and dropped: the soil zones as a texture (no gain), applying the structure last in the shader (no gain).

Group `suwalki` on ULTRA, two runs each in turns, average ms:

| View | TASK-328 baseline (one run) | Structure off | After | Left |
|---|---|---|---|---|
| crop_field | 17.79 | 16.37 / 16.62 | 16.67 / 16.71 | +0.2 |
| village | 16.79 | 15.73 / 15.78 | 15.99 / 16.05 | +0.3 |
| first_fight | 18.14 | 17.05 / 16.68 | 17.21 / 17.13 | +0.3 |
| stress | 22.44 | 20.25 / 20.38 | 20.54 / 20.90 | +0.4 |

`tools/perf.sh --suite --quality=ultra --compare` exits 0: all 22 views are 0.2 to 1.3 ms faster. `stress` is under ADR 0056's 22.2 ms for the first time with the near layers on.
