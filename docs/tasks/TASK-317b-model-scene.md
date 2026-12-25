# TASK-317b: Model scene (1/6) – ULTRA level, scene harness, light and air

- **Status**: ready
- **Layers**: presentation + tools
- **Depends on**: TASK-317a (done) (soft: TASK-320, TASK-316)
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The battle gets an ULTRA quality level and one fixed place in Suwałki to polish to the maximum, starting with a storm-sunset light and air.

## The series (overview for TASK-317b … 317g)

| Part | Content | Hard dependency |
|---|---|---|
| 317b | ULTRA level, scene harness, light and air | 317a |
| 317c | Ground, streets, vegetation | 317b |
| 317d | Buildings | 317c |
| 317e | Lake shore, then **REVIEW 1** (landscape and buildings) | 317d |
| 317f | Life and units | 317e + the human's review 1 answers |
| 317g | Whole picture, moods, carry-over table, **REVIEW 2** | 317f |

### Shared decisions (human, 2026-12-25)

- "I want to start with the model scene, polished to the maximum; give it everything and squeeze everything out of Godot's capabilities."
- A new quality level **ULTRA** for the uncompromised picture; whatever fits 60 FPS on the RX 580 also goes to HIGH. "ULTRA on my card must run at more than 30 frames, that is the minimum of smoothness": ULTRA has a hard limit of 33.3 ms, HIGH keeps 60 FPS.
- Place: a real place on `contact_battle` (Suwałki town). Main scene: housing estate with blocks, towers, terraced houses, park, main street and forest edge around world (65, 6), good camera `at:65;6;30;4`. Second, small frame: the shore of the town lake with island and park around (61, 30.5), camera `at:61;30.5;20;3`.
- Ready-made assets wherever they are better (scanned trees, shrubs, stones, wall and roof textures, building details), CC0 / CC-BY only, credited. Building masses still come from the map data; vehicles stay our own models.
- Town without war: no destruction, fires, wrecks or smoke columns (TASK-326). HUD is a separate task (TASK-327); the scene is judged without HUD.
- Main mood: storm at sunset (look `storm`); the other moods are checked too, but tuned second.
- Ground: variant B, darker ground, lower contrast (TASK-317a).
- The human judges twice: after landscape and buildings (317e), and at the very end (317g).

### Shared limits

- ULTRA, RX 580, 1920x1080: every suite view and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms. The 33.3 ms limit is hard: the dearest technique is switched off.
- Other limits: a part whose optimisation fails twice records the numbers, gets a new optimisation task and moves on (human's standing rule).
- ULTRA budget, cumulative, as ULTRA avg − HIGH avg of the same view: 317b +6.0, 317c +9.0, 317d +10.5, 317e +11.5, 317f and 317g +12.0 ms (headroom today 28 − 15.8 at `stress`; HIGH avg `town` 10.9, `in_forest` 13.1) **[ASSUMPTION]**.
- HIGH stays unchanged in picture and cost through the whole series; carry-over to HIGH happens in follow-ups from the 317g table. The earlier +0.8 ms limit of 317a applies to those follow-ups (and TASK-321 to 325), not to ULTRA **[ASSUMPTION]**.
- Hitch: an ULTRA view has no frame over 50 ms where HIGH has none over 25 ms (25 ms cannot be the ULTRA threshold, its average may be 28) **[ASSUMPTION]**.
- Load and memory on `contact_battle`: measure HIGH first; the whole series adds ≤ 5 s load and keeps video memory ≤ 6.4 GB (80 % of the RX 580's 8 GB) **[ASSUMPTION]**.
- LOW is for WSL tests and is ignored.

### Review plan

Polish HTML page in `/home/dawid/eastern-flank-grafika/` (like the 317a `index.html`): before / after pairs from the same camera, sliders, OK / bad + note, copy button. Review 1 = `scena-1.html` (317b–e), review 2 = `scena-2.html` (317g).

### Relation to other tasks

The scene carries the results of TASK-321 to 325 on ULTRA first; those tasks then only carry them to HIGH on all maps. TASK-320 stays independent. No rows of TASK-197, 252, 261, 264 or 273 are closed by the series.

## Acceptance criteria (testable)

- [ ] `GraphicsQuality.Level.ULTRA`: `--quality=ultra` (any case) selects it, `level_name` gives "ULTRA", `detect` never returns it, an unknown value still gives -1.
- [ ] `features(ULTRA)` has every key of `features(HIGH)` with every HIGH effect on; `features(HIGH)` equals the parent commit's dictionary (pinned).
- [ ] The dev "Quality" switch (`DevTunables`) offers ULTRA; there is no player-facing quality setting today and none is added.
- [ ] Eight views in `tools/perf_views.json`, group `model_scene` (`contact_battle`), usable by screenshot and perf: `scene_estate_main` / `_200` / `_700` / `_1500` / `_street`, `scene_lake_main` / `_200` / `_700` (distances 1.39 / 4.85 / 10.4; street 0.25 **[ASSUMPTION]**); a test pins names and focus.
- [ ] The suite reports and records p95 frame time and applies budgets per quality: HIGH avg 16.6 / hitch 25 ms as now, ULTRA avg 28 / p95 33.3 / hitch 50 ms; rows recorded earlier still compare.
- [ ] The five moods are data (`data/**/*.tres`), ULTRA defaults to `storm` on every map until TASK-324, `EF_MOOD=<name>` picks another, unknown warns and gives the default; a test pins the storm values **[ASSUMPTION]**.
- [ ] Every effect range is set in metres and converted with `MapScale` (1 unit = 144.34 m): a test checks that e.g. an ambient-occlusion radius of 1–5 m reaches the environment as that many units.
- [ ] Each technique is tried on / off on ≥ 3 scene views and noted as kept or rejected with reason, ms and MB: SSAO, SSIL, SSR, SDFGI, volumetric fog / sun shafts, reflection probes, contact shadows, shadow filter / atlas / bias, sky clouds, antialiasing / upscaling.
- [ ] Sky with real clouds, and ground cloud shadows moving with the same wind; sun shafts visible in `scene_estate_200` or `scene_lake_700`, or rejected with numbers.
- [ ] Grade and haze (content of TASK-323): < 1 % of pixels per scene view are pure black, no white horizon band, the 1.5 km view is not washed to grey **[ASSUMPTION]**.
- [ ] ULTRA within the shared limits: every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 6.0 ms per view; load time and video memory measured on HIGH and ULTRA and noted.
- [ ] HIGH picture unchanged: scene and suite views (`--aa=msaa4`, wind and clouds frozen) differ from the parent's render by no more than two parent renders do + 0.5/255.
- [ ] A before (HIGH) / after (ULTRA) pair per scene view, same camera, HUD off; new assets CC0 / CC-BY and in `credits.json`.
- [ ] Notes list honestly what still falls short of the reference stills (`/home/dawid/eastern-flank-grafika/wzorce/`, never committed or copied into the repo); an ADR records the ULTRA level.
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run (`--quality=ultra`) is recorded separately the same way.

## Playtest (for the human)

1. Start the battle with `--quality=ultra`, open `contact_battle`, go to the estate and the lake shore.
2. Zoom from street level to 1.5 km and rotate: storm-sunset light, clouds and their shadows, haze, soft shadows, no flicker or ghosting, movement smooth.

## Player manual

In the graphics section: name the ULTRA level (heaviest picture, at least 30 FPS on an RX 580, chosen with `--quality=ultra`, never automatically).

## Out of scope

- Ground, vegetation, buildings, water, life and units (317c–317f), destruction and effects (TASK-326), HUD (TASK-327), a mood per battle (TASK-324), any change of HIGH.

## Implementation notes

_Filled in by the agent when done._
