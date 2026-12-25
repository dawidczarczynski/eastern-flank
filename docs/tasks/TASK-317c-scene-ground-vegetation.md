# TASK-317c: Model scene (2/6) – ground, streets and vegetation

- **Status**: blocked
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317b
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the estate, park and forest edge have lived-in ground and trees that look like trees of Suwałki.

## Context

Overview, shared decisions and limits: TASK-317b. All repeated things are GPU placed (read `docs/GPU_SCATTER_PATTERNS.md` first). Carries TASK-321 (colours) and TASK-322 (variant B) on ULTRA. Values: `tools/look_study.gd`.

## Acceptance criteria (testable)

- [ ] Ground variant B with darker, lower-contrast colours; on hand-marked regions of the scene views ground luminance < road < sunlit wall and ground ≤ 0.6 × sunlit wall **[ASSUMPTION]**.
- [ ] Near grass and lawns, with worn paths 0.5–1.5 m wide between entrances and pavements, placed by a deterministic rule **[ASSUMPTION]**.
- [ ] A 0.2–0.6 m dirt band along kerbs, cracked and patched asphalt, leaf litter under crowns (radius × 1.2); no puddles in the storm mood **[ASSUMPTION]**.
- [ ] ≥ 5 tree species that grow around Suwałki (e.g. Scots pine, Norway spruce, silver birch, black alder, aspen, oak, small-leaved lime) and ≥ 2 shrubs (e.g. hazel, willow); the mix is data and pinned by a test.
- [ ] Scanned / ready-made trees, shrubs and stones are used where better; a side-by-side with the present trees gives per species triangles, ms, video memory and load time (2026-10-22 glTF rejection lifted on ULTRA only).
- [ ] Crown colour varies per tree (value ±8 %, hue ±5°) from a position hash, with a GDScript twin and a determinism test **[ASSUMPTION]**.
- [ ] Forest edge: uneven top (height standard deviation ≥ 15 % of the mean), undergrowth in a 5–30 m band, shrubs in clumps of 3–9 **[ASSUMPTION]**.
- [ ] Light passes through leaves: a shaded crown is not black (mean luminance ≥ 0.06) and no trunk region is brighter than the sunlit crowns **[ASSUMPTION]**.
- [ ] Trees keep their form at 0.2 / 0.7 / 1.5 km: LOD / far stand-ins for every species, no visible jump in a 0.2 → 1.5 km zoom sequence.
- [ ] No new CPU per-chunk plan above 20 ms; no vegetation on buildings, carriageways or rail beds (test on the GDScript twin).
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 9.0 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [ ] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [ ] Before / after pairs for every scene view (same camera, ULTRA, HUD off); new assets CC0 / CC-BY and in `credits.json`.
- [ ] Notes list what still falls short of the reference stills (never committed).
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. `contact_battle` with `--quality=ultra`: walk the camera along the main street, through the park and along the forest edge.
2. Check for tiled ground, pop-in of trees, black forest interior, shrubs looking like balls.

## Player manual

none (look only, ULTRA).

## Out of scope

- Buildings (317d), water and reeds (317e), flattened grass and dust under units (317f), fields outside the scene (TASK-321 / 322), HIGH.

## Implementation notes

_Filled in by the agent when done._
