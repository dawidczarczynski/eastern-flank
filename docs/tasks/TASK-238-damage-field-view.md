# TASK-238: Damage field – one world texture of destruction that ground, vegetation and buildings read, at a cost independent of how much is destroyed

- **Status**: blocked
- **Layers**: presentation (new `DamageField`, `GroundMarksView`, `BurntGround`, terrain / near terrain / vegetation / forest compute shaders, `NearHeightCache`)
- **Depends on**: TASK-230 (soft: TASK-237 – the first version uses today's events; TASK-236 for rubble)
- **Sections**: ADR 0036 (decision 7); docs/GPU_SCATTER_PATTERNS.md §6–7; TASK-058 (ground decals), TASK-065 (burnt ground)
- **Model**: opus (GPU stamping, all world shaders, save / replay rebuild)
- **Tags**: battle-look, perf-scale

## Goal

Artillery may crater a whole field and burn a forest without the frame getting slower: today a crater is one `Decal` node and a burnt area one of `MAX_BURNS = 128` circles copied into three vegetation layers – both run out in a long battle.

## Acceptance criteria (testable)

- [ ] `DamageField`: one RGBA texture over the map + margin (start 4 m real per texel; Suwałki ~11 MB), channels R scorch, G crater depth, B vegetation destroyed / burnt, A rubble / building damage. Stamps (shape, radius, strength, kind) are drawn on the GPU (compute or a stamp pass) – cost per event, never per frame; pure stamp function with a GDScript reference tested on a fixture.
- [ ] Craters and scorch from existing events (`GroundMarks` kinds) go into it instead of `Decal` nodes; track / tyre marks may stay decals (short-lived, bounded) – decide and record.
- [ ] Terrain shader: scorch tint and crater normal from the texture; the near terrain mesh displaces vertices by the crater depth where its resolution allows, and `NearHeightCache` includes it so plants and vehicles stand in the crater (rules heights unchanged).
- [ ] Grass, shrubs, reeds, forest (impostors + compute full trees) read channel B: burnt tint / felled / removed per item by a per-item threshold (no hard circle edge); `MAX_BURNS` arrays removed.
- [ ] Rebuild: the field is re-stamped from the battle's event history on load / replay; same picture (golden test on the reference).
- [ ] Stress view (TASK-230) with 500 craters and 30 burns: frame within 0.3 ms of the same view with none; 5 000 stamps cost the same frame as 500 (measured).
- [ ] No GPU (headless): the reference still answers queries (tests), the view draws without damage.

## Playtest (for the human)

1. Arena: fire many barrages into one field and a forest edge – craters accumulate with depth, grass and shrubs gone or burnt in them, burnt trees at the edge; the frame counter stays steady.
2. Save, reload: the same craters and burns.

## Player manual

"Battlefield damage" note (look only until TASK-237's core task lands).

## Out of scope

- Rules effects of damage (TASK-237 follow-ups); building ruins (after TASK-195; channel A reserved).

## Implementation notes

_Filled in by the agent when done._
