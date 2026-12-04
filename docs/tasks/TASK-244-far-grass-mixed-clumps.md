# TASK-244: Far grass looks like stripes – the far band shows the same mix of clump kinds as the near grass

- **Status**: ready
- **Layers**: presentation (`GpuGrassField`, `grass_rules.gdshaderinc` / `GrassRules`, far-band and impostor grass meshes / shaders)
- **Depends on**: TASK-217b (soft: TASK-224 – still `to playtest`; its near / far bands are in the code)
- **Sections**: ADR 0033 (GPU-placed vegetation layers); TASK-224 notes (near / far grass bands, `grass_keep_share`, `grass_impostor_drawn`); docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Human playtest (2026-12-04, screenshot of a meadow at a medium distance, `true` preset): beyond the near grass the meadow shows only thin elongated strokes – single long clumps lying across the view – which looks odd. Close up it is fine, because the other clump kinds load in there too. The far grass (far band on the coarser `grass_far_cell_m` grid with wider clumps, and / or the grass impostor) apparently draws one elongated clump shape only, so its look jumps from a mixed meadow near to stripes further away.

## Acceptance criteria (testable)

- [ ] Find and record which layer draws the strokes in the human's view (near band, far band or impostor) and why only that shape shows (screenshots with each layer toggled, the distance bands from `grass_keep_share` / `grass_impostor_drawn`).
- [ ] The far grass uses the same kind mix as the near grass (`grass_pick_kind` shares per habitat), or far versions of every kind, so a meadow reads the same in kind and density from close to the far end of the grass; no single elongated shape dominates at a grazing view angle.
- [ ] A pure test of the kind selection used by the far band: over a fixture of cells its kind shares equal the near band's within a tolerance (the shader and the GDScript reference keep the same hash).
- [ ] Screenshots (frozen clouds) of the human's view and of a slow zoom over a meadow, before / after: no stripes; near grass unchanged.
- [ ] `tools/perf.sh --suite --compare`: no regression beyond 0.3 ms at `mid` / `shore` (the far band must stay cheap).

## Playtest (for the human)

1. Suwałki `true`: the meadow view from the playtest at medium distance – grass reads as mixed tufts, not lines.
2. Zoom slowly from close to far over a meadow – the grass keeps its character through the near / far hand-over.

## Player manual

none

## Implementation notes

_Filled in by the agent when done._
