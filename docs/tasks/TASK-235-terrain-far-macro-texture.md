# TASK-235: Terrain far macro texture – the full ground material near the camera, a baked result of it beyond

- **Status**: blocked
- **Layers**: presentation (`TerrainGround`, `TerrainChunks`, `assets/shaders/terrain.gdshader`, a GPU baker)
- **Depends on**: TASK-230
- **Sections**: ADR 0036 (decision 5); ADR 0023 §3 (terrain sampling); ADR 0031 (satellite colour); TASK-200 (crops in the terrain shader)
- **Model**: opus (bake of the shader result, hand-over band, chunk streaming)
- **Tags**: battle-look, perf-scale

## Goal

The ground keeps its full close-up material while the distant ground costs one or two texture reads: on 2026-11-30 terrain cost 3.5 ms at the `mid` view, most of it for pixels hundreds of metres to kilometres away where the layer blending, anti-tiling and crop rows are below a pixel. Roads, rails, roofs and destruction marks far away can go into the same texture later instead of their own geometry.

## Acceptance criteria (testable)

- [ ] Per terrain chunk a macro texture (albedo + packed normal / roughness, resolution data-driven, start 2 m real per texel) is baked on the GPU by running the same terrain material code (shared `.gdshaderinc`, not a copy), at load for the chunks in range and on the worker / render thread when chunks stream in; a chunk without its bake yet uses the full shader (never a hole).
- [ ] Beyond a band (data, start 400–600 m from the camera, per-pixel phase so no line shows) the terrain shader reads only the macro texture; inside it the full material as today.
- [ ] Bake time per chunk and memory of all baked chunks in range recorded; total VRAM growth ≤ 128 MB on Suwałki.
- [ ] `tools/perf.sh --suite`: terrain row before / after at `overview`, `mid`, `shore`; target ≥ 1 ms saved at `mid`.
- [ ] Screenshots before / after at `overview` and `mid`: no visible change (mean luminance difference per 64 px tile < 2 %, a tested compare in the screenshot tool or a script).
- [ ] Hex grid / overlays, water banks, crop rows near the camera unchanged; LOW unchanged.

## Playtest (for the human)

1. Suwałki, `true`: pan and zoom slowly from close to wide over fields, roads and forest edges – no band or seam where the ground changes, no blurry ground near the camera.

## Player manual

none

## Out of scope

- Drawing roads / railways / buildings into the macro texture (their own tasks may use it; note the hook).

## Implementation notes

_Filled in by the agent when done._
