# TASK-311: Map edge – the far distance past the map edge blurs / fades out, so no cut-off is visible

- **Status**: idea
- **Layers**: presentation (`RingSurface`, water past the edge, sky / fog / post-processing), shaders
- **Depends on**: TASK-226b (done), TASK-227 (done)
- **Sections**: ADR 0035 (continuous map edge); ARCHITECTURE "The `true` ring"; TASK-227 and TASK-226b Implementation notes
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Looking out over the map edge, the far landscape and water dissolve smoothly into the distance; the player never sees where the ring, a river or a lake is cut off.

## Context

The human's review of TASK-226b (2026-12-24): "może dodać jakieś rozmycie za krańcem mapy w oddali, żeby nie było widać ucięć?" (maybe add some blur past the map edge in the distance, so the cut-offs are not visible?).

What exists: TASK-226b continues rivers and lakes over the ring (14 units past the playable rect). TASK-227 keeps the camera over land and fades the outward views at zoom 24 / 46 into the haze. Visible cut-offs probably remain at the ring's outer end (water surfaces, banks or the ring mesh ending) in some views.

**Checked on ULTRA 2026-12-28** (`suwalki_battle`, storm; ULTRA becomes HIGH, ADR 0056): `FarLand` (TASK-317b) gives land to the horizon and haze, so the world no longer ends in a blue band. Two cut-offs are left from high up: the field pattern stops along a straight line and plain green begins (`at:1;16;90;24`, `at:49;16;270;24`), and a lake ends in a straight, angled edge (`at:49;16;270;24`, top centre). In rain the far land is 1.19 times brighter at the seam (TASK-317g). Not checked: the other edges, the corners, HIGH.

## Decisions so far (2026-12-24)

- From the human's review: past the map edge, the far distance should be blurred / faded so no cut-off shows.

## Open questions (for /refine-task)

1. Which views show a cut-off today? Screenshot the four edges and the corners at zoom 5 / 24 / 46, looking outwards and along the edge, and list where the water, banks or the ring end visibly.
2. Technique: stronger distance fog / haze past the playable rect (cheap), a depth-based blur (DoF-like) of the far distance (post-processing cost), or fading the ring's water and terrain into a far colour before their outer end?
3. Should the blur also apply inside the map at the far distance (a general aerial-perspective change), or only past the edge?
4. Frame budget at the edge views (≤ 0.3 ms?), and behind which quality level does a blur pass sit?
5. Does the minimap or the operational map need the same treatment? (Probably not.)

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None (visual only).

## Out of scope

- More real data past the ring (a wider ring).

## Implementation notes

_Idea only._
