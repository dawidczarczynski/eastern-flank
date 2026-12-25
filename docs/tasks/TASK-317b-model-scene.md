# TASK-317b: Model scene – one place of the battle brought to the target quality in every layer

- **Status**: idea
- **Layers**: presentation + tools
- **Depends on**: TASK-317a, including the human's pick of its look (soft: TASK-320, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals", "Ground marks (decals)"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

One place of about 1 km² looks as good as the whole game should. The human judges the picture as a whole; what works is then carried over to all maps in small tasks.

## Context

- Human, 2026-12-25: "it is not about the lighting but about the graphics as a whole". Asked for our own proposal, they accepted this one: a model scene instead of polishing the layers one by one over the whole map. Until now each layer was made and judged alone, so the whole does not fit together.
- Replaces the former scope of this task (a study of buildings and forest only); those parts stay below.
- References: `docs/design/look_references.md` "Cinematic references" (a, b, d for buildings; d, a for forest).
- Page: a new part of `/home/dawid/eastern-flank-grafika/index.html`, reusing the switches, views and measures of TASK-317a.

## Decisions so far (human, 2026-12-25)

- The scene: a village by a lake, a forest edge, fields, a road, a tank platoon and one hit.
- Everything in this table is in scope:

| Area | Now | Wanted |
|---|---|---|
| Ground and fields | orange, evenly spaced blotches | large irregular transitions, ruts, wet spots, soft field edges (base colours: TASK-317a) |
| Buildings | smooth blocks in strong colours | balconies, gutters, chimneys, plinths, worn roofs, muted and more varied colours, wall texture to at least 700 m, a few landmarks (church, silo) |
| Forest and shrubs | nearly black inside, glowing trunks, shrubs like scattered balls | undergrowth, light between the trees, crown colour variation, uneven top and edge, shrubs in clumps, more species |
| Units | good models that sink into the grass, no contact with the ground | track marks, flattened grass, dust, mud, stowage |
| Water | one flat blue | bank reflections, dark depth, wind ripples, shallows and reeds |
| Explosions and smoke | round puffs, too bright a flash | billowing smoke that stays, debris, thrown earth, fires, destroyed buildings |
| HUD | heavy panels, large minimap | lighter panels, markers that change with distance (clean picture and grid: TASK-320) |

- Trees: new procedural species and open-licence ready-made (glTF) models are shown side by side with frame, memory and load cost; the 2026-10-22 rejection is reopened for this only.
- Building variants to try: more colour variety, texture visible farther, wear and roof details. Forest variants: crown colours, uneven top, new trees.
- Afterwards each part goes to the whole map as its own task, measured with the frame suite.

## Open questions (for /refine-task)

1. Where is the scene: a real place on `suwalki_battle` or `contact_battle`, or an arena map?
2. This is far more than one session. Proposed split: buildings; forest and shrubs; water and shore; units on the ground; effects and destruction; HUD. In what order, and does the human judge after each or at the end?
3. Frame budget: the agreed +0.8 ms for all follow-ups will probably not cover this (`stress` is at ~15.8 of 16.6 ms). Which optimisations come first (TASK-313, 315, 318, 319), and may the scene itself go over 16.6 ms while it is a study?
4. Destroyed buildings and fires: look only, or do they wait for TASK-237 (destruction design)? Do fires and smoke block sight?
5. HUD: new layout through `/design-ui` first (deviation from the mock-ups)?
6. What is taken over from TASK-197 (landmarks), 252 (tall meadow), 261 and 264 (stowage, dust), 273 (building features), and which of those rows close?
7. Which downloaded assets (CC0 / CC-BY) are allowed for buildings: textures only, or models too?
8. How is "good enough" decided: the human's OK per area on the page, plus the readability and cost measures of TASK-317a?

## Acceptance criteria (testable)

To be written in /refine-task. Keep from the former spec: unit contrast ≥ 0.8 × present with ≥ 6 units at 0.2 / 0.7 / 1.5 km; suite cost per variant; the shipped look unchanged without a switch until the human picks; new assets CC0 / CC-BY and credited.

## Player manual

None for the scene itself; HUD changes later.

## Out of scope

- Light, grade and ground colours (TASK-317a), the grid and screen lines (TASK-320), new unit models (TASK-256a and later), the staff map.
- Rolling the result out to all maps.
- LOW quality (only for test runs on WSL).

## Implementation notes

_Idea only._
