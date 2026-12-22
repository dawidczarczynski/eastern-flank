# TASK-300: Map border seam too visible close up on the east edge (11.3 % luminance, TASK-204 limit 10 %)

- **Status**: ready
- **Layers**: presentation (ring / margin ground shading at the playable border)
- **Depends on**: TASK-228
- **Sections**: TASK-228 Implementation notes (tool, views, measurements); TASK-204 notes (border criterion)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-228 ([NIGHT DECISION] 2026-12-22). `tools/border_seam.sh` measured Suwałki: the east view at distance 5 differs by 11.3 % in mean luminance across the border (worst 160 px window 37 %). South 5 (9.3 %) and corner 12 (9.7 %) are close to the limit.

## Acceptance criteria (testable)

- [ ] Find the cause by A/B on the east 5 view: which side is brighter and which layer differs (ground texture, macro tint, shadow, vegetation density across the border).
- [ ] `tools/border_seam.sh` passes every view (≤ 10 %), with south 5 and corner 12 not getting worse.
- [ ] Frame suite `--compare` exits 0 (or the cost is justified), then `--record`.

## Playtest (for the human)

Zoom close (distance ≈ 5) on the east edge of Suwałki and look along the border: no visible light/dark band where the playable map ends.

## Player manual

none

## Out of scope

- The measuring tool itself (TASK-228).

## Implementation notes

