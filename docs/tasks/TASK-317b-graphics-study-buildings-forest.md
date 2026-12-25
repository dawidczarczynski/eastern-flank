# TASK-317b: Battle graphics study (2/2) – buildings and forest

- **Status**: blocked
- **Layers**: presentation + tools (study switches, renders); the shipped look does not change
- **Depends on**: TASK-317a, including the human's pick of its look (soft: TASK-274f, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The human picks how buildings and forest should look from variants rendered in the look chosen after TASK-317a.

## Context

- References: `docs/design/look_references.md` "Cinematic references" – a, b and d for buildings, d and a for forest. Fires, smoke and destruction are out of scope.
- Reuse the study switches, the 16 views, the page `/home/dawid/eastern-flank-grafika/index.html` and the measures of TASK-317a; "present" means the shipped look.
- Trees: the human chose to "also check ready-made models"; the 2026-10-22 rejection of glTF trees is reopened for this study only.
- All follow-ups of 317a and 317b together may cost at most **+0.8 ms** per frame (RX 580, HIGH, limit 16.6 ms).
- Build on: TASK-196a, 196b, 253b, 253c, 316. Code: `building_body.gdshaderinc`, `look_preset.gd`; grep `docs/CODEMAP.md` for buildings and trees; read `docs/GPU_SCATTER_PATTERNS.md` before touching forest layers.

## Acceptance criteria (testable)

- [ ] With no switch set the look is unchanged: each perf view differs from the parent commit's render by no more than two parent renders differ from each other + 0.5/255 (mean per channel). **[ASSUMPTION]**
- [ ] The TASK-317a page gains a buildings section (village and town views) and a forest section (forest views), at 0.2 / 0.7 / 1.5 / 5 km, rendered in the picked look, with before/after sliders and OK / bad + note.
- [ ] Buildings: more colour variety (less orange), texture visible beyond 200 m (at least 700 m) and wear / roof details each appear in ≥ 1 variant and have their own before/after pair.
- [ ] Forest: crown colour variation and an uneven canopy top each appear in ≥ 1 variant and have their own before/after pair.
- [ ] New trees: ≥ 1 new procedural species and ≥ 1 open-licence ready-made (glTF) model set are shown side by side on the same views, each with frame ms, video memory (MB) and load time (s) against the present trees.
- [ ] New assets are CC0 or CC-BY only and listed in `credits.json` if committed; tree models may be rough candidates, not production integration. **[ASSUMPTION]**
- [ ] Readability: each building and forest variant is shown with ≥ 6 units at 0.2, 0.7 and 1.5 km; unit-to-surroundings luminance contrast is ≥ 0.8 × present, and the human gives OK / bad. **[ASSUMPTION]**
- [ ] Cost: `tools/perf.sh --suite` (no `--record`) per variant; the page gives ms and delta for `start`, `overview`, `mid`, `village`, `town`, `in_forest`, `crop_field`, `stress`, and flags any view over +0.8 ms or 16.6 ms as needing optimisation.
- [ ] The page ends with proposed follow-up tasks for buildings and forest (one change each, estimated ms); with those picked from 317a they sum to ≤ 0.8 or name the optimisation needed first; no backlog rows here – `game-designer` writes them after the human picks. **[ASSUMPTION]**
- [ ] `tools/perf.sh --suite --compare` with no switch set exits 0, or the parent commit fails the same view the same day; nothing is recorded unless the shipped shaders changed (then `--record` and commit `docs/perf/history.csv`).

## Playtest (for the human)

1. Open `/home/dawid/eastern-flank-grafika/index.html`.
2. Mark OK / bad per building item, forest item and tree set.
3. Copy the notes and paste them back.

## Player manual

none

## Out of scope

- Light, colour and ground (TASK-317a), windows and doors from afar (TASK-316), unit models, the staff map, new map layers.
- Fires, smoke and destruction; production integration of any variant or tree model.
- LOW quality (only for test runs on WSL).

## Implementation notes

_Filled in by the agent when done._
