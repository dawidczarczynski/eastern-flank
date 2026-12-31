# TASK-352: More complex battle missions: hold bridges, break out, cut off the enemy, take an area

- **Status**: idea
- **Layers**: core, ai, presentation
- **Depends on**: TASK-345d (soft: TASK-220, TASK-223f, TASK-292, TASK-348)
- **Sections**: GDD "Brigades" → "Skirmish"
- **Model**: opus (new victory rules, AI goals)
- **Topic**: Battle missions

## Goal

A battle is about more than holding two points: the ground and the enemy's position decide what has to be done.

## From the human, 2026-12-31

"In the end I want more complicated missions: keeping bridges, breaking out of an encirclement, cutting off the enemy, taking a given area (not a point)."

## Proposed split (to be confirmed in /refine-task)

1. **Take or hold an area**: a drawn region instead of a circle; the share of it each side controls decides. The other missions build on this, so it goes first.
2. **Hold the bridges**: keep one or more crossings until the end. Needs bridges and rivers to matter for movement (TASK-223f); blowing up a bridge depends on TASK-220.
3. **Break out**: the player starts surrounded and must bring a share of the brigade out through the edge or into a safe area.
4. **Cut off the enemy**: close the roads behind the enemy before it gets out; the mirror of 3, so the same rules serve both sides.

## Known today

- `VictoryCondition` knows: eliminate, take circles, hold circles, destroy a share (TASK-345d adds "hold more circles"). Nothing about areas, leaving the map or being cut off.
- The tactical AI goes for objective circles only. It would need goals such as "block this road", "keep moving out" or "spread over an area".
- Deployment gives each side one connected zone; a surrounded side needs one in the middle and its enemy a ring.

## Open questions (for /refine-task)

1. What is control of an area: nobody else in it, more units in it, or ground last passed through?
2. Break out: which share must get out, and do the units that left count as saved in a campaign?
3. Is a side that is cut off weaker (no ammunition, no orders), or is it only a mission goal?
4. Can bridges be destroyed, by whom, and is that a loss for the side that has to keep them?
5. Skirmish only, or also in the campaign, where the situation on the map would choose the mission?

## Out of scope

- Balance (separate task). Exact rules until refined with the human.

## Implementation notes

_Not started._
