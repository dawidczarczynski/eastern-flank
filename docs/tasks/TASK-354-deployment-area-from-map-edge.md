# TASK-354: The deployment area runs from the map edge to a front line

- **Status**: to playtest
- **Layers**: core (`DeploymentArea`, `Deployment`), presentation (`DeploymentAreaView`)
- **Depends on**: TASK-346f
- **Sections**: GDD "Placement and deployment"
- **Model**: opus
- **Topic**: Battle rules
- **Tags**: battle, deployment

## Goal

The player has real room to choose where to start: the area is big and begins at an edge of the map (human, 2027-01-01: the area was too small and lay in the middle of nowhere).

## Acceptance criteria

- [x] The area reaches the map edge behind the side's units, over the whole width of the map.
- [x] Its front line lies `deployment_margin_m` (300 m) before the foremost place of the setup, less where the enemy is near; two areas never come closer than units may stand.
- [x] Every place of the old area that lies on the map is still allowed, so recorded battles replay.
- [x] The border is unbroken where it runs through a forest.
- [x] Outline on the ground and on the minimap show the same area.

## Implementation notes

- `DeploymentArea.of_player` cuts the map rectangle with one front line per enemy side. The line is straight across the map (north-south or east-west) when the sides are far enough apart for the full 300 m, else perpendicular to the shortest way between them. Only the phase by hand uses it: the computer and the automatic places (`PlatoonFormation`) are unchanged, so balance is too.
- Share of the map (test output): Suwałki battle 38 % / 42 %, contact battle 24 % (attacker) / 56 % (defender, whose setup places lie round the objective in the middle).
- `Deployment.nearest_valid` looks at most 1500 m from the setup place, so a large area costs nothing when no place is free.
- `DeploymentAreaView` uses a 50 m grid (was 25 to 54 m by size): at 25 m the defender's area took 1.9 s to build, mostly ground heights.
- Found on the way: when the enemy has the first turn (Defend), the HUD took the deployment for the enemy's turn and hid the minimap and the buttons. `BattleHud` now waits for the end of the deployment.
- The area shows through trees and buildings (human, 2027-01-01: forests hid it): the shader draws without the depth test and hides only what lies behind ground more than `SEE_THROUGH_M` (40 m) above it.
- The frame suite has no deployment view, and nothing is drawn after the battle starts, so it was not run.
