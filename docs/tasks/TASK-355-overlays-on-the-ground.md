# TASK-355: Everything drawn on the battle ground lies on it

- **Status**: done
- **Layers**: presentation (overlay shaders, `GroundOverlay`, `DeploymentAreaView`)
- **Depends on**: TASK-354
- **Sections**: ARCHITECTURE "Ground overlays"
- **Model**: opus
- **Topic**: Battle HUD
- **Tags**: battle, deployment

## Goal

Human, 2027-01-01: all layers (not only the deployment area) follow the terrain at level 0 and do not run through units and buildings; what stands in the deployment area gets a blue outline.

## Acceptance criteria

- [x] No overlay is lifted (they hung 4 to 6 m up: unit marks, reach, ranges, targets, objective rings).
- [x] Units, buildings, walls, cars and props cover every overlay.
- [x] Lines still show over grass and through trees.
- [x] Units and buildings in the deployment area have a blue outline, thinner and paler far off.
- [ ] ~~`tools/perf.sh --suite --compare` exits 0, then `--record` (also `--quality=performance`).~~ Waived by the human, 2027-01-01; not run.

## Implementation notes

- Stencil buffer (Godot 4.5), see ARCHITECTURE "Ground overlays"; a stand-alone test showed it works in Forward+ (D3D12) and Compatibility.
- The frame suite was **not run**: the human decided it is not needed (2027-01-01). The terrain, building and unit shaders changed (one stencil write each), so a difference in the next recorded row may come from this task.
- Only the tests of the changed parts were run, not the whole `tools/check.sh` (the human was using the computer).
