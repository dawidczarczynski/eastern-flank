# TASK-317: Battle graphics quality – study and look target

- **Status**: idea
- **Layers**: presentation (terrain and building materials, vegetation, `LookPreset`, `ColorGrade`, environment); the study itself changes nothing in the shipped look
- **Depends on**: – (soft: TASK-274f, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The battle scene looks convincing from every zoom. The study finds what spoils the picture, lets the human pick a look from rendered variants and ends in a list of small follow-up tasks.

## Context

- Human, 2026-12-25: the graphics are not convincing, "textures and colours"; "from afar the textures are very repetitive, which spoils the whole effect, up close they look better".
- Earlier passes to build on, not to repeat: anti-tiling (TASK-055), ground variants per layer (TASK-250c, whose goal already was "no longer repeat visibly"), palette from reference photos (TASK-250a), far ground baked per chunk beyond ~500 m (TASK-235), light and haze (TASK-253a), tree lines and forest edge (TASK-253b, TASK-253c), wall and roof materials (TASK-196a), colour grade (TASK-051, TASK-201b).
- Seen in `.screenshots/compare/274f_village_z5.png` and `274f_village_z1.2.png` (2026-12-25): evenly spaced blotches across whole fields, strong orange fields and walls, plain walls and roofs in one flat colour, horizontal lines over the whole picture (the HUD's `ScreenDecor` draws scanlines).

## Decisions so far (human, 2026-12-25)

- In scope: all four areas – repetition from afar, colours and light, buildings, forest and trees.
- Study first (images of the present state, list of faults, variants to choose from), then separate small tasks.
- Look target: **cinematic** – realistic textures with stronger contrast and a clear mood of light.
- Placement: right after the town series, TASK-316 and the HTML review, before new map layers.

## Open questions (for /refine-task)

1. "Cinematic" against the earlier "muted natural palette" (TASK-250a, TASK-253a): does it replace it, and does GDD "Visual direction" need a change?
2. Which reference images define "cinematic" here (film, photo or game stills)? Time of day and weather: one mood for all battles or one per scenario?
3. Which views are judged? Proposal: fixed views at about 0.2, 0.7, 1.5 and 5 km of a village, the town, fields and a forest.
4. Where does the visible repetition come from: the second anti-tiling sample, the variant scale, the far bake, or the crop and parcel patterns? To be measured by switching each off.
5. How is repetition measured, so that it can be tested (for example autocorrelation of a rendered field)?
6. Buildings: more variety in the textures, or in the colours per house, and how far should wall and roof textures reach (now 200 m)?
7. Forest: more tree shapes, more colour variation, or a different canopy from afar?
8. Do the HUD's vignette and scanlines stay over the 3D picture?
9. How dark may shadows be before units become hard to read?
10. How many ms per frame may the follow-up tasks spend together, given that every view must hold 60 FPS on the RX 580?
11. Which follow-up tasks come out, and in what order?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

Probably none.

## Out of scope

- Windows and doors from afar (TASK-316), unit models (TASK-256a and later), the staff map, new map layers.
- LOW quality: it is only for test runs on WSL.

## Implementation notes

_Idea only._
