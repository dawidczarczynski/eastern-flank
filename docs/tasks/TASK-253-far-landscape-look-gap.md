# TASK-253: Far landscape look gap (300–1500 m camera) – tree lines, light, haze, specks

- **Status**: merged into TASK-253a, TASK-253b, TASK-253c
- **Layers**: presentation
- **Depends on**: –
- **Sections**: docs/design/look_references.md
- **Model**: –
- **Tags**: battle-look

Parent only. Children (each with its own frame suite gate and ms budget):
- [TASK-253a](TASK-253a-far-look-light-haze.md) – light + haze (`LookPreset` / environment), goes first, judged on screenshot numbers.
- [TASK-253b](TASK-253b-tree-lines-shrub-specks.md) – continuous tree lines / hedgerows and shrub specks.
- [TASK-253c](TASK-253c-forest-edge-mantle.md) – forest edge mantle.

## Goal (context)

The human compared the game with a reference shot of a modern RTS (2026-12-05): oblique camera a few hundred metres up over farmland with tree lines, villages and roads. Apart from the field textures (TASK-250), our render (`SCREENSHOT_SCENARIO=suwalki_battle SCREENSHOT_SCALE_PRESET=true`, `at:20;22;30;4` and `at:20;22;30;2`) differs in the following ways:

1. **Tree lines.** On balks we have sparse rows of single "lollipop" trees with gaps. The reference has dense, continuous tree lines and hedgerows with an uneven top and bushes under them, which frame each field.
2. **Dark specks.** Scattered small black dots at parcel edges and along tree rows (shrubs?) read as noise from afar.
3. **Light.** The picture is flat and low in contrast. The reference has a clear sunlit side and shadow side of tree lines, long soft shadows on the fields and a bright but not washed-out sky.
4. **Distance.** The far landscape turns into a grey-blue band. The reference keeps colour longer and fades smoothly into a light haze, with hills on the horizon.
5. **Forest edge.** One dark, uniform wall. The reference forest edge is irregular, with lighter species and shrubs in front.
