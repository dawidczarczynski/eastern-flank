# ADR 0045: Load-time masks on the GPU are bit-exact ports of the GDScript rule

- **Status**: accepted
- **Date**: 2026-12-19
- **Task**: TASK-275g (vegetation mask jobs during the map build)

## Context

The vegetation mask jobs `RealScaleVegetation.prepare` starts behind the loading screen (base shrub / habitat masks, forest mask, forest shell, lake shores) used 19–53 s of worker CPU per hex on the 4-core target and held the pool the map build's own threaded stages need. Most of it was the ribbon segment rule: for every road and river segment, every texel of its box tested against the distance to the segment (`VegetationMasks._paint_segment`, `HexForestMaskSource._segment`) – 147 000 segments at Suwalki 47:45, 325 000 at Vilnius – plus the forest mask's per-segment "near forest" filter (18 bilinear cover reads each). The masks feed GDScript references (shrub, tree and grass rules, tests), so the output had to stay byte-identical.

## Decision

- **Port the rule, not a rasteriser.** `MaskSegmentPainter` (`assets/shaders/mask_segments.glsl` + `mask_resolve.glsl`) runs the same per-texel rule in a compute pass: one workgroup per segment walks the segment's box (computed on the GPU in the reference's float32 operations). Coverage rules of a triangle rasteriser never enter.
- **Bit-exact by construction**, not by tolerance:
  - texel centres are the reference's own float32 values (made on the CPU, one per column / row);
  - every float32 operation is the reference's, in its order, `precise` (no fused multiply-add); float32 add / sub / mul are correctly rounded on Vulkan / D3D12;
  - the reference's double division of two float32 values, rounded to float32 for `ab * t`, is an integer long division rounded to nearest even (double rounding of a quotient is innocuous: 53 >= 2 x 24 + 2);
  - the double reach limits are compared exactly: `d < T` for float32 `d` equals `d < f64_up(T)` (the smallest float32 >= T, made from the double's bits in integers);
  - the forest filter (`CoverLook.has_forest_weight`, the exact "weight > 0" of `kind_weight`) uses hardware doubles for `(x - origin) * inverse_cell` and its clamp / floor – checked bit-identical on the RX 580 (1 M random add / mul / div) and on the three reference hexes;
  - painting is order-independent (keep-off wins, else the larger code, flags kept), so codes combine with `atomicMax` and a resolve pass merges them with the base bytes.
- **One local RenderingDevice for the session, on one GPU thread.** A local device is bound to the thread that made it, so `MaskSegmentPainter.available()` (main thread, in `prepare`) loads the SPIR-V and starts a GPU thread that makes the device, both shaders and the three pipelines once (paint without / with the forest filter, resolve) and then serves the jobs' passes from a queue; a job posts its segments and waits for the readback. The thread stops when the scene tree's root leaves (process end): `_stopping` is set under the mutex before the quit is queued, so no request is queued after it, and every request still queued is answered empty (its job paints on the CPU). A job's wait for its readback has no timeout: the thread answers every request – a result, empty after a device error (which also retires the device: later passes run on the CPU) or empty on shutdown – so the only way to wait forever is a driver hang inside `submit` / `sync`, which a timeout could not recover either (the device cannot be abandoned from another thread); the wait happens behind the loading screen. Making and freeing a device per pass during the load was measured first: it went with one-frame hitches much later in play (frame suite, TASK-275g notes), so no device is made or freed during a load. A resource load on a worker waits for the busy main thread (measured: 10 s), hence the SPIR-V on the main thread.
- **The GDScript path stays** as the headless / Compatibility / failure fallback (`paint_cpu`, the same rule) and the test reference. A failed GPU pass warns with its cause (device error, the buffer that could not be allocated and its size, a stopped thread) and paints on the CPU (no silent fallback); a painter whose GPU thread was never started (no RenderingDevice) paints on the CPU without a warning, which is how the headless tests run the batched path against the references. Frozen copies of the pre-275g files (`tests/reference/*_275g.gd`) are the byte-equality reference of `tests/unit/test_mask_segment_painter.gd`; its GPU test runs where a RenderingDevice exists and says it is skipped otherwise. `MASK_GPU_VERIFY=1` compares every pass with the CPU rule in a real load.
- **What stays on the CPU** (measured per job in TASK-275g): the riparian belt along real water (double math per texel with noise per segment; a port is possible with the same technique but was not needed for the bar), the forest cover lattice (`CoverLook.forest_value` with edge noise; now skipped exactly where no forest cell is near), the forest shell (mesh arrays from `forest_k`) and the lake shores (`ShoreField`: distance fields over the water terrain).

## Consequences

- A new load-time mask whose cost is a per-texel GDScript rule can reuse `MaskSegmentPainter` or its technique; the rule must be re-derived op by op from the GDScript (Godot's Vector2 is float32, GDScript floats are doubles) and checked on the GPU against a frozen reference.
- A GPU without 64-bit float support cannot create the shader (it holds the forest filter) and both passes fall back to the CPU (correct bytes, old cost).
- Draw-time cost is unchanged (the masks are the same textures).
