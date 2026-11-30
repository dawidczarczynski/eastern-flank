# TASK-231: Temporal antialiasing / FSR2 instead of 4x MSAA, dynamic resolution as a safety net

- **Status**: blocked
- **Layers**: presentation (`GraphicsQuality`, project settings, foliage / vegetation shaders if motion vectors are needed)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 2); ADR 0023 (MSAA cost)
- **Model**: opus (motion vectors of shader-placed vegetation, ghosting judgement)
- **Tags**: battle-look, perf-scale

## Goal

The same picture at a much lower pixel cost: on 2026-11-30 the `mid` view spent ~7 ms on resolution-bound work (half resolution saved 7.0 ms) and 1.6 ms on 4x MSAA, which does not even smooth the alpha-scissor leaf cards.

## Acceptance criteria (testable)

- [ ] Candidates measured with `tools/perf.sh --suite` on the RX 580 and recorded: (a) MSAA 4x (today), (b) TAA at native resolution, (c) FSR2 quality (0.67), (d) FSR2 balanced (0.59), (e) MSAA 2x + FXAA. Table of ms per view in the notes.
- [ ] Screenshots of every candidate at `overview`, `mid`, `shore`, `in_forest` and a moving pan (`SCREENSHOT_SHOTS` with camera motion) in `.screenshots/aa/`; the human picks the variant (no default chosen by the agent).
- [ ] Ghosting check for anything moved in a vertex shader (wind on grass / trees / shrubs, hash placement following the camera, unit wheels / tracks): if TAA / FSR2 smears it, the shaders write the previous-frame position (or the effect is excluded) – what was done and why in the notes.
- [ ] Optional dynamic resolution (HIGH only, off by default until the human decides): the 3D scale drops in steps of 0.05 (floor 0.67) only while the 1 s average frame is above 16.6 ms and climbs back with hysteresis; pure step function tested in `tests/unit/`.
- [ ] HUD stays at native resolution; LOW unchanged.
- [ ] The chosen variant brings `mid` at least 3 ms down, or the task records why not.

## Playtest (for the human)

1. Compare the screenshot sets in `.screenshots/aa/` and pick one.
2. In the game (HIGH): pan and zoom over a forest edge and a field with grass in wind – look for smearing, trailing leaves, flicker of thin lines (roads, power lines, unit barrels).

## Player manual

Graphics options: name of the antialiasing / upscaling setting if one is exposed; otherwise none.

## Out of scope

- A graphics options menu beyond the existing quality preset.

## Implementation notes

_Filled in by the agent when done._
