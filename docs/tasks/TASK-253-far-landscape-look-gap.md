# TASK-253: Far landscape look gap (300–1500 m camera) – tree lines, light, haze, specks

- **Status**: idea
- **Layers**: presentation (tree rows / hedges of TASK-199b / TASK-215b, environment and sun in `LookPreset`, shrub scatter, aerial perspective)
- **Depends on**: TASK-199b, TASK-201a, TASK-201b (soft: TASK-250c)
- **Sections**: look targets per camera height docs/design/look_references.md (human references 2026-12-05); TASK-190, TASK-199b, TASK-201a/b, TASK-215b notes; code: `LookPreset`, tree features, `ShrubField`
- **Model**: opus
- **Tags**: battle-look

## Goal

The human compared the game with a reference shot of a modern RTS (2026-12-05): oblique camera a few hundred metres up over farmland with tree lines, villages and roads. Apart from the field textures (TASK-250), our render (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, `at:20;22;30;4` and `at:20;22;30;2`) differs in the following ways:

1. **Tree lines.** On balks we have sparse rows of single "lollipop" trees with gaps. The reference has dense, continuous tree lines and hedgerows with an uneven top and bushes under them, which frame each field.
2. **Dark specks.** Scattered small black dots at parcel edges and along tree rows (shrubs?) read as noise from afar.
3. **Light.** The picture is flat and low in contrast. The reference has a clear sunlit side and shadow side of tree lines, long soft shadows on the fields and a bright but not washed-out sky.
4. **Distance.** The far landscape turns into a grey-blue band. The reference keeps colour longer and fades smoothly into a light haze, with hills on the horizon.
5. **Forest edge.** One dark, uniform wall. The reference forest edge is irregular, with lighter species and shrubs in front.

## Direction (to refine)

Split into child tasks when refined:
- (a) hedgerows / continuous tree lines on balks;
- (b) shrub specks from afar (size / colour / LOD);
- (c) light and haze pass on `LookPreset` against the reference, with measured luminance and contrast targets;
- (d) forest edge mantle.

Each child task carries its own frame suite gate.

## Playtest (for the human)

1. Camera 300–1500 m over farmland next to the reference shot: fields framed by tree lines, sun and shade visible, smooth haze.
