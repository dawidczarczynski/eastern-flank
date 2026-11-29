# TASK-223i: Water look: reflections of the banks, colour per water type, flow speed from the current

- **Status**: blocked
- **Layers**: presentation (`water_surface.gdshader`, `WaterSurfaces`, environment)
- **Depends on**: TASK-223e
- **Sections**: ADR 0034 decision 4; CLAUDE.md performance budget
- **Model**: sonnet
- **Tags**: battle-look

## Goal

Lakes and rivers look like water in a Masurian-Suwałki landscape, not a pale sheet: dark reflections of the forest along the shores, believable colour, water that visibly flows.

## Acceptance criteria (testable)

- [ ] Bank reflections: near a shore the sky reflection is replaced by the dark reflected tree line – SSR on HIGH if it holds 60 FPS, else a cheap fake (reflection darkened by canopy height / forest + belt mask within ~1.5x the tree height of the shore); LOW keeps the sky-only look.
- [ ] Colour per water type from data (`WaterBankSettings` or a new water look `.tres`): lowland rivers olive / tea-brown, lakes dark blue-green, ponds green; rivers also use the scene depth for shallow vs deep where the bed is resolved.
- [ ] Flow: ripple speed and direction per vertex from `Reach.current` (already solved, Manning) and the reach tangent – faster in narrows, calm in wide / flat reaches; lakes drift with the wind only.
- [ ] Ripple detail fades with distance (no shimmer / banding at the default camera).
- [ ] 60 FPS on HIGH kept (`SCREENSHOT_MEASURE_FRAMES`, numbers in the notes); screenshots `lake_shore_close` and `lake31_inlet` (focus in TASK-223e findings) Read and compared before / after.

## Playtest (for the human)

1. Battle on Suwałki, zoom to a forest lake shore: the trees show as a dark band in the water at the shore.
2. Zoom to a stream: it is darker / browner than the lakes and its surface moves downstream.

## Player manual

None.

## Out of scope

- Shape of the water (223j), shore vegetation (223k).

## Implementation notes

_Filled in by the agent when done._
