# ADR 0058: The operational map is a living land seen from the air, through a perspective camera

- **Status**: accepted (2026-12-29, decided by the human) and implemented (TASK-349)
- **Date**: 2026-12-29
- **Task**: TASK-349. Changes the ground and the camera of ADR 0018 / TASK-125 and the coloured countries of ADR 0057.

## Context

The human found the operational map unreadable and unattractive: the land was coloured blue and red by side, so the blue and red symbols melted into it, place names crowded it, and it looked "like an ordinary navigation map" that does not invite hours of campaign play. Recoloured flat grounds were tried as proposals and all rejected. A prototype of a real landscape in the evening was accepted, with the symbols kept as they were, and tilted further.

## Decision

1. **The ground is a landscape**: woods with crowns, field strips, towns with streets and lamps, lakes that mirror the sky, clouds and their shadows, evening light in the west and dusk in the east. Outlines come from the real layers of the map; what fills them (streets, houses, strips) is made up in the shader.
2. **Sides are told by symbols and borders, not by the colour of the land.** The political tint stays as a layer the player switches on (P); it is off at the start. Countries closed to the player lie a little darker.
3. **Perspective camera**: 34 degrees field of view, 52 degrees tilt at the start, 58 at most, relief exaggerated 42 times. Fully zoomed out the land fills the width of the window.
4. **No switch.** Every player gets it, with the old HUD as well as with HUD v4.
5. **Fewer names**: small places have none in the distance, and a name keeps clear of more important ones.

## Consequences

- Things at the top of the screen are smaller than at the bottom; anything that turns screen points into ground must go through `StaffMapCameraMath` or `StaffMapProjector`, never through one scale for the whole screen.
- The noise of the shader comes from one small random texture, and woods, towns and water are only worked out where they are.
- The neon glow of the old look (`glow_enabled`) is off: the lamps and the water would glow with it.
- A map without graphic layers still gets the old hex look.

## Rejected

- **Recoloured flat maps** (paper, grey, green, night): still a navigation map.
- **Orthographic camera with a stronger tilt**: no depth, the land reads as a slanted picture.
- **Solid white-edged symbols**: the human prefers the present ones.
