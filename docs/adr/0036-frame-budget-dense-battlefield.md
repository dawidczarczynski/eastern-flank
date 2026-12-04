# ADR 0036: Frame budget for a dense battlefield – measure first, near full / far baked, fixed-cost destruction

- **Status**: proposed (decisions 2, 4, 5 and 7 are confirmed or changed by their tasks' measurements and the human's playtest)
- **Date**: 2026-11-30
- **Task**: TASK-230 … TASK-238 (analysis asked for by the human)

## Context

Coming: towns and buildings (TASK-193 … 198), roads and road furniture (TASK-202, 218), railways (TASK-219), more units and company groups of 3–4 models (TASK-136), and terrain destruction. The battle must keep 60 FPS on the RX 580 (HIGH, 1920×1080) without losing look.

Measured 2026-11-30 (`tools/perf.sh`, RX 580, D3D12 Forward+, HIGH, 1920×1080, 200 frames):

| View | Frame avg / max | GPU | Draws | Triangles |
|---|---|---|---|---|
| Default battle overview | 10.88 / 12.78 ms | 10.38 ms | 1334 | 0.35 M |
| Suwałki `true`, `28.0,1.72,180,0.6` (forest + lake) | **23.03 / 33.93 ms** | 22.46 ms | 1711 | 7.65 M |

Breakdown of the Suwałki view (rows overlap): half resolution −7.0 ms; sun shadows −4.2 ms (3.1 M triangles in the shadow pass); terrain −3.5 ms; forest field −2.2 ms; map trees −1.7 ms; MSAA 4x −1.6 ms; forest shell −1.1 ms; tree shadows −1.1 ms; SSIL −0.9 ms; SSAO / glow −0.55 ms each; units −0.15 ms GPU but **728 of 1711 draws** (620 in the shadow pass); render CPU 3.8 ms. Earlier close views over shores ran 16–22 ms (TASK-223k, TASK-224), dominated by vertex-derived shrubs and reeds.

What does not scale today:

- Units are trees of `MeshInstance3D`: tens of draws per model per pass. Company groups × more units = thousands of draws.
- Destruction is per object: one `Decal` per crater (`GroundMarksView`), burns as `MAX_BURNS = 128` circles in three vegetation layers; each wreck owns particles and a light.
- Shadows reach 14 km in four cascades: every new caster (buildings, rail gear) is drawn up to four more times.
- Vertex-derived scatter costs `cells × sum(model vertices)`; the trap that hit the forest (GPU_SCATTER_PATTERNS §2) waits for fences, furniture and rubble.
- The terrain runs its full material on every pixel at any distance.

## Decision

1. **Measure before and after, always on the same views** (TASK-230): `tools/perf.sh --suite` with fixed named views, a stress battle (≈150 units in groups, 40 wrecks, 500 craters) and a committed history (`docs/perf/history.csv`). A visual or performance task records its suite delta.
2. **Pixel cost: temporal AA / FSR2 replaces 4x MSAA** if it passes the ghosting check on shader-moved geometry (TASK-231); dynamic resolution only as an opt-in safety net. The human picks the variant from screenshots. *Outcome (2026-12-03): FSR2 quality (0.67) is the HIGH default – `mid` 22.9 -> 19.3 ms on the RX 580; TAA alone cost +2.6 ms (motion-vector pass over the vegetation), MSAA 2x + FXAA saved nothing. Dynamic resolution stays opt-in (`--dynres`).*
3. **Units cost few draws** (TASK-232, TASK-233): static parts merged per material at prototype build, one shadow proxy per model, `UnitRenderRules.max_draws` ≤ 8; effects of wrecks and motion come from pools with a cap on live lights.
4. **Near: real shadows; far: baked sun visibility** (TASK-234): the sun is fixed per battle, so relief, forest and buildings beyond ~1.5 km are shadowed by a once-baked texture; real cascades only near. Amends ADR 0030 (its option B becomes the far shadow).
5. **Near: full material; far: baked result** (TASK-235): the terrain beyond ~500 m reads a per-chunk macro texture baked from the same shader code. Later far roads, rails and roofs can be drawn into it instead of as geometry.
6. **Repeated heavy objects use one shared compute-compacted layer** (TASK-236), with frustum rejection and polyline placement; vertex-derived only for items of a handful of triangles. *Outcome (TASK-236): `CompactedScatterLayer` + `scatter_compute.gdshaderinc` (frustum rejection with the sphere swept along the sun's light by its shadow's length), blocks described as data (`Std430Block`), polyline slots (`ScatterPolyline`, sample type in a test fixture). The full forest trees, the near shrub meshes and – beyond the vertex rule – the shrub impostors (4 vertices, but ~560 000 built cells running the whole shrub rule per vertex) moved onto it; the grass core and the lake reed / reed impostor bands (4–12 vertices a cell) stay vertex-derived; the far grass band moved onto it later (TASK-244: 2 m tufts over a wide ring, as vertex-derived +1.4 ms, compacted free). Measured numbers in TASK-236's notes.*
7. **Destruction is a texture, not objects** (TASK-238; rules in TASK-237): one world RGBA damage field stamped on the GPU per event and read by terrain, near-height cache, vegetation, forest and later buildings. Rules-relevant damage lives in `GameState` through commands / events; look-only damage is rebuilt from events. *Outcome (TASK-238): `DamageField` (RGBA8, 4 m texels, R scorch / G crater depth / B vegetation / A reserved), one compute dispatch per stamp (`damage_stamp.glsl`) with a lazy GDScript reference for CPU queries; spatial shaders read global uniforms (`damage_field.gdshaderinc`), compute passes a block + texture binding; damage applied after the far macro read (no re-bake); vegetation burns / goes per item by its cell hash; tracks stay decals; marks derived at emission (`DamageHistory`), so a replay rebuilds the same picture. Stress: none 16.1 / 500 craters 15.6 / 5 000 craters 15.0 ms.*

Order: 230 → (231 ‖ 232 → 233 ‖ 234 ‖ 235 ‖ 236) → 238; 237 any time. 232 before TASK-136; 234 / 235 / 236 before TASK-195, 218a, 219c, 198.

## Consequences

- (+) Target after 231, 234, 235: the Suwałki `mid` view from 23 ms to ~13–14 ms, leaving ~2.5–3.5 ms for towns, rail, more units and destruction. **These are estimates** from the breakdown above; each task confirms its own share.
- (+) Destruction and future scatter cost a constant per frame, not per item.
- (−) Two new bakes (sun visibility, terrain macro) add load time and VRAM, and a hand-over band each that must not show.
- (−) Temporal AA may need previous-frame positions in every vertex-animated shader.
- (−) The unit model pipeline changes for all models at once (contract test guards it).
- (+) Hitch metrics (TASK-239): an average hides a first-use shader or pipeline compile that costs one frame tens of milliseconds. The frame suite therefore also reports per view, over every frame incl. the 40 settle frames, the worst frame (`hitch_ms`), the frames over 25 ms (`hitches`) and the rise of the summed `PIPELINE_COMPILATIONS_*` monitors (`compiles`); `--compare` fails on one more compile or a `hitch_ms` over 10 ms and more than 20 % worse. The new view `first_fight` (one volley and a wreck through the real event paths) is the first to show an effect, directly before `stress`. `--cold` (pipeline cache off, throw-away user dir) shows every compile; the GPU driver's own shader cache cannot be cleared portably, so even a cold run may compile less than a first install does. TASK-240 (warm-up) is validated by these numbers; an absolute "zero compiles in play" gate is its job, not this one's.
