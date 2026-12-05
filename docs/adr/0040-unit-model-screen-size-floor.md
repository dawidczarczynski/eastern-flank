# ADR 0040: Unit models get a screen-size floor at distance

- **Status**: accepted
- **Date**: 2026-12-05
- **Amends**: the `true` scale preset (TASK-110, TASK-138): unit models are 1:1 only while they are big enough on screen

## Context

The battle plays at real scale: 1 world unit = 144.34 m, a hex is 250 m and an M1A2 is ~10 m (`UnitModels.model_scale`). Measured at 1280×720, the tank's model is ~95 px long at camera distance 0.6, ~30 px at 2, 8–10 px at 5 and 2–3 px in the battle overview. From the middle zoom outward the models were practically invisible and only the HUD markers showed the units. The human asked for a fix on 2026-12-05.

## Decision

The human picked option 1 of three. The other two were a faction-coloured silhouette or dot under the marker, and leaving it as it was.

- **Pixel floor.** `ModelSizeFloor` scales the model pivot every frame so that the model's longest horizontal side never projects below `MIN_PIXELS` (24 px).
- **Cap.** The growth is capped at `MAX_BOOST` (8×). In the overview a tank is then ~80 m, about a third of a hex.
- **Close up.** Models stay exactly 1:1 while they already project above the floor.
- **Where it applies.** `UnitView` applies it before it places the marker, so the marker still clears the larger model. `WreckView` applies the same rule to the hulk.
- **Same approach as genre games.** Steel Division and WARNO solve the same problem the same way.

## Consequences

- **Scale relative to the scenery.** From the middle zoom outward a vehicle is larger than real relative to trees and hexes. The human judged this acceptable ("wygląda ok").
- **Crowded hexes.** With TASK-254 (each vehicle or squad is its own unit) several models share a hex. At 8× they may crowd it, so revisit `MAX_BOOST` (4–5×) there.
- **Infantry in forest.** Infantry inside a forest stays hidden by the real-height trees. The floor does not help there.
- **Effects.** Effects attached to model nodes (muzzle points, launch points) follow the enlarged model. Real-size effects with their own pixel floors are TASK-137.
- **Wreck processing.** `WreckView` now processes every frame, not only while it burns.
- **Frame cost.** Within noise. The frame suite with the floor on and off differs by ≤ 0.3 ms per view.
