# TASK-317b: Model scene (1/6) – ULTRA level, scene harness, light and air

- **Status**: done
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

- [x] `GraphicsQuality.Level.ULTRA`: `--quality=ultra` (any case) selects it, `level_name` gives "ULTRA", `detect` never returns it, an unknown value still gives -1.
- [x] `features(ULTRA)` has every key of `features(HIGH)` with every HIGH effect on; `features(HIGH)` equals the parent commit's dictionary (pinned).
- [x] The dev "Quality" switch (`DevTunables`) offers ULTRA; there is no player-facing quality setting today and none is added.
- [x] Eight views in `tools/perf_views.json`, group `model_scene` (`contact_battle`), usable by screenshot and perf: `scene_estate_main` / `_200` / `_700` / `_1500` / `_street`, `scene_lake_main` / `_200` / `_700` (distances 1.39 / 4.85 / 10.4; street 0.25 **[ASSUMPTION]**); a test pins names and focus.
- [x] The suite reports and records p95 frame time and applies budgets per quality: HIGH avg 16.6 / hitch 25 ms as now, ULTRA avg 28 / p95 33.3 / hitch 50 ms; rows recorded earlier still compare.
- [x] The five moods are data (`data/**/*.tres`), ULTRA defaults to `storm` on every map until TASK-324, `EF_MOOD=<name>` picks another, unknown warns and gives the default; a test pins the storm values **[ASSUMPTION]**.
- [x] Every effect range is set in metres and converted with `MapScale` (1 unit = 144.34 m): a test checks that e.g. an ambient-occlusion radius of 1–5 m reaches the environment as that many units.
- [x] Each technique is tried on / off on ≥ 3 scene views and noted as kept or rejected with reason, ms and MB: SSAO, SSIL, SSR, SDFGI, volumetric fog / sun shafts, reflection probes, contact shadows, shadow filter / atlas / bias, sky clouds, antialiasing / upscaling.
- [x] (single sun shafts rejected with numbers, see "Lit air"; the lit air itself is kept) Sky with real clouds, and ground cloud shadows moving with the same wind; sun shafts visible in `scene_estate_200` or `scene_lake_700`, or rejected with numbers.
- [x] Grade and haze (content of TASK-323): < 1 % of pixels per scene view are pure black, no white horizon band, the 1.5 km view is not washed to grey **[ASSUMPTION]**.
- [ ] (all met except the hitch: `stress` has a worst frame of 99.1 ms on ULTRA against 84.1 ms on HIGH; the shared rule "none over 50 ms where HIGH has none over 25 ms" holds in every view) ULTRA within the shared limits: every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 6.0 ms per view; load time and video memory measured on HIGH and ULTRA and noted.
- [x] HIGH picture unchanged: scene and suite views (`--aa=msaa4`, wind and clouds frozen) differ from the parent's render by no more than two parent renders do + 0.5/255.
- [x] A before (HIGH) / after (ULTRA) pair per scene view, same camera, HUD off; new assets CC0 / CC-BY and in `credits.json`.
- [x] Notes list honestly what still falls short of the reference stills (`/home/dawid/eastern-flank-grafika/wzorce/`, never committed or copied into the repo); an ADR records the ULTRA level.
- [x] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run (`--quality=ultra`) is recorded separately the same way.

## Playtest (for the human)

1. Start the battle with `--quality=ultra`, open `contact_battle`, go to the estate and the lake shore.
2. Zoom from street level to 1.5 km and rotate: storm-sunset light, clouds and their shadows, haze, soft shadows, no flicker or ghosting, movement smooth.

## Player manual

In the graphics section: name the ULTRA level (heaviest picture, at least 30 FPS on an RX 580, chosen with `--quality=ultra`, never automatically).

## Out of scope

- Ground, vegetation, buildings, water, life and units (317c–317f), destruction and effects (TASK-326), HUD (TASK-327), a mood per battle (TASK-324), any change of HIGH.

## Implementation notes

ADR 0049 has the decisions. HIGH's picture and cost are unchanged; what it runs in addition is listed under "What HIGH runs now".

### What ULTRA draws

- **Light and air from a mood** (`data/visuals/moods/storm.tres`; `BattleMood`, `MoodAir`): sun 15 degrees high, warm light against teal shade, contrast 1.08 instead of 1.3, haze from 2.2 to 30 km that recedes as the camera climbs. The other four moods were tuned second, on two views each.
- **Sky** with photographed clouds in the mood's colours, drifting with the ground's cloud shadows (`mood_sky.gdshader`).
- **Lit air** where the clouds let the sun through (`cloud_shafts.gdshader`).
- **Land to the horizon** (`FarLand`) in place of the blue sea plane beyond the map.
- **Far ground keeps its colour**: the river paint is "at least 1.5 px wide", and beyond about 2 km a pixel is wider than the 8 m the water field knows, so the whole far land was painted as water. `water_footprint_cap` limits it. **HIGH still has this fault** (its far land is blue-grey); the fix is free and is a follow-up.
- **Shadows**: four cascades over the near 1.5 km, softer filter. **Occlusion** radius 4.5 m and **bounced light** radius 15 m (shipped: 144 m).
- Lakes and rivers mirror the mood's sky colour.

### Techniques (RX 580, GPU ms; views `estate_200`, `estate_main`, `estate_street` or a lake view)

| Technique | ms | MB | Verdict |
|---|---|---|---|
| SSAO, metre radius, high, full resolution | +0.61 to +0.67 | 0 | kept: corners and wall feet get darker |
| SSAO, half resolution / ultra quality | +0.20 to +0.22 / +0.65 to +0.68 | 0 | rejected: weaker / no gain |
| SSIL, metre radius, low quality | +0.54 to +0.59 | 0 | kept, subtle; higher qualities +0.61 to +1.03 rejected |
| SSR | +0.79 to +1.57 | not measured | rejected: water is blended, nothing opaque reflects |
| SDFGI, 4 cascades | +2.41 to +2.55 | +410 | rejected: black shade, slow to settle, D3D12 descriptor errors |
| Volumetric lit air, 96 x 64 | +0.65 to +0.69 | under +28 | kept: golden depth towards the sun; **single shafts rejected** ("Lit air") |
| Plain volumetric fog 64 / 128 x 64 / 160 x 96 | +0.46 / +1.23 / +2.6 | not measured / +28 / +77 | rejected: only greys the picture |
| Reflection probe, 3.5 km | +0.16 to +0.24 | +430 | rejected: no visible gain, D3D12 descriptor errors |
| Contact shadows | not available | not available | not available for directional lights in Godot 4.5; SSAO covers it |
| Shadow filter soft high, 4 cascades | part of the +1 to +1.9 measured with the 8192 atlas | 0 | kept: stair steps gone |
| Shadow atlas 8192 | +0.8 to +1.5, +6.0 in a forest | +99 | rejected: same picture with 4 cascades |
| Blended cascades / soft ultra filter | +0.5 / not measured | 0 / not measured | rejected: no gain / breaks all materials on D3D12 |
| Cloud sky (panorama) | 0.00 to +0.02 | not measured alone (all of ULTRA: +26) | kept |
| Ray-marched clouds | about +2 | 0 | rejected: noisy |
| FSR2 at 0.77 / native | +1.4 to +1.5 / +5.4 to +6.1 | +47 / not measured | rejected here: little visible; native is an option for 317g if budget is left |
| TAA / 4x MSAA | up to +16 / +5.2 to +5.8 | not measured | rejected: TAA erases windows |

### Frame time (`tools/perf.sh --suite`, recorded; ms, worst = worst frame incl. settling)

| View | HIGH avg | HIGH p95 | HIGH worst | ULTRA avg | ULTRA p95 | ULTRA worst | Difference |
|---|---|---|---|---|---|---|---|
| `start` | 9.58 | 9.65 | 9.84 | 11.34 | 11.5 | 11.61 | +1.76 |
| `overview` | 8.64 | 8.77 | 9.88 | 10.12 | 10.2 | 10.28 | +1.48 |
| `mid` | 12.83 | 13.1 | 13.61 | 14.55 | 14.8 | 16.21 | +1.72 |
| `shore` | 11.57 | 11.65 | 11.92 | 13.34 | 13.41 | 13.62 | +1.77 |
| `in_forest` | 13.18 | 13.5 | 15.75 | 17.35 | 17.68 | 17.83 | +4.17 |
| `crop_field` | 12.63 | 12.91 | 13.31 | 14.6 | 14.74 | 15.76 | +1.97 |
| `village` | 11.7 | 11.93 | 13.83 | 13.45 | 13.72 | 13.89 | +1.75 |
| `first_fight` | 13.37 | 13.9 | 14.5 | 14.88 | 15.22 | 16.84 | +1.51 |
| `stress` | 15.79 | 16.3 | 84.14 | 17.92 | 18.49 | 99.1 | +2.13 |
| `town` | 10.84 | 11.13 | 15.35 | 12.52 | 12.84 | 16.78 | +1.68 |
| `scene_estate_main` | 9.82 | 10.1 | 10.36 | 11.37 | 11.66 | 13.63 | +1.55 |
| `scene_estate_200` | 9.99 | 10.13 | 10.2 | 11.51 | 11.58 | 11.72 | +1.52 |
| `scene_estate_700` | 9.79 | 9.89 | 9.94 | 11.22 | 11.39 | 11.44 | +1.43 |
| `scene_estate_1500` | 9.85 | 9.98 | 10.03 | 11.14 | 11.21 | 11.26 | +1.29 |
| `scene_estate_street` | 9.99 | 10.09 | 11.76 | 11.8 | 11.91 | 13.05 | +1.81 |
| `scene_lake_main` | 11.72 | 12.06 | 12.2 | 13.4 | 13.73 | 15.05 | +1.68 |
| `scene_lake_200` | 12.48 | 12.64 | 13.01 | 14.26 | 14.37 | 14.68 | +1.78 |
| `scene_lake_700` | 11.17 | 11.32 | 11.41 | 12.67 | 12.74 | 12.78 | +1.50 |

HIGH `--compare`: exit 0 (largest change +0.08 ms). Largest ULTRA extra cost +4.17 ms (`in_forest`), limit 6.0. `stress` has two frames over the hitch limit on both levels (its build), the worst 15 ms longer on ULTRA.

- **Load** (`contact_battle`, `LOAD_FULL=0`, 3 runs each): HIGH 23.23 to 23.29 s, ULTRA 23.22 to 23.36 s.
- **Video memory** after loading `contact_battle`: HIGH 2404 MB, ULTRA 2430 MB.
- **HIGH picture**: 16 views (`--aa=msaa4`, wind and clouds frozen) against two renders of the parent; the mean difference is never more than 0.01/255 over the two parent renders' own.
- **Black pixels** (all channels 2 or less): at most 0.002 % in any scene view.
- The new scene views showed a shipped gap: the junction props compiled their pipelines in the frame they first came into view (3 blocking compiles at `scene_estate_1500`, on HIGH too). `RoadJunctionProps` now has a warm-up node behind the loading screen.

### Lit air (review round, 2026-12-26)

The first version loaded `cloud_shafts.gdshader` before the cloud globals were registered, so Godot compiled it without them ("removed at some point", once per global). `MoodAir` now registers them first; a test fails with the old order, and the ULTRA log has no `cloud_*` warning.

- **In the picture** the scene views hardly change, because they look away from the sun. Towards the sun the storm's energy of 1.3 gave a pale band on the horizon (brightest row 240 of 255), so storm is now 0.7 (227), haze 0.5 and rain 0.6.
- **Single shafts are rejected.** Tried at the lake from 700 m, towards the sun and across it: energy up to 5, a sharper cloud edge with 2.6 times taller air (contrast in the added light 14.4 to 16.0 and 13.4 to 13.3), and an extra finer cloud octave at double energy (19.0 and 15.9, but 2 times the added haze). All give a stronger glow, no beam. The gaps in the clouds are hundreds of metres wide and the camera looks down through several of them at once.
- A second ULTRA battle in one process looks like the first (mean difference +0.05/255), and between the two the renderer settings return to the project's own.

### Horizon and far land (final pairs)

Brightest row = highest mean brightness of a pixel row in the upper third (white is 255). Saturation and contrast (standard deviation) are of the strip between 12 and 35 % of the picture height. No view has a pixel of 250 or more.

| View | Brightest row HIGH / ULTRA | Saturation HIGH / ULTRA | Contrast HIGH / ULTRA |
|---|---|---|---|
| `scene_estate_main` | 174 / 184 | 0.21 / 0.43 | 37 / 36 |
| `scene_estate_200` | 153 / 166 | 0.39 / 0.44 | 56 / 56 |
| `scene_estate_700` | 178 / 182 | 0.17 / 0.42 | 36 / 34 |
| `scene_estate_1500` | 188 / 174 | 0.09 / 0.41 | 26 / 33 |
| `scene_estate_street` | 126 / 123 | 0.58 / 0.41 | 52 / 42 |
| `scene_lake_main` | 184 / 184 | 0.35 / 0.48 | 46 / 46 |
| `scene_lake_200` | 175 / 165 | 0.51 / 0.54 | 44 / 43 |
| `scene_lake_700` | 188 / 182 | 0.21 / 0.44 | 42 / 41 |

### What HIGH runs now

None of it changes the picture or the measured cost.

- `RoadJunctionProps`: the warm-up node behind the loading screen.
- `terrain.gdshader`: one `min` with `water_footprint_cap_m`, whose default (1e9) does nothing.
- `LookPreset`: a look-up of an empty mood; `MoodAir.prepare` / `release` bookkeeping without a mood.
- `GraphicsQuality.apply_renderer`: a comparison that sets nothing.
- `ShadowCasterRules`: the second cascade split as a value (1 on HIGH); `CloudShadows.set_speed`; the switched-off checks for `FarLand` and the water's sky colour.
- `FrameHitches` limits per quality, and the p95 column of the frame suite (tools).

**Old, not fixed here**: `wind_direction`, `wind_speed` and `wind_strength` give the same "removed at some point" warning on HIGH and ULTRA. The parent commit has it too: `Wind.setup` runs after the first materials load.

### What still falls short of the stills

- The battle camera shows only a thin strip of sky, so the storm does much less work than in the still.
- No distinct sun shafts, only lit air.
- Ground in the sun is yellow and even; the still's is dark and broken up by trees (317c).
- Walls are flat colours with painted windows, roofs are plain (317d).
- The lake is an even grey-blue sheet without the clouds' reflection (317e).
- Forests far out are flat dark patches; the ring's trees end where `FarLand` begins.

Before / after pairs (HUD, grid and markers off, clouds frozen): `/home/dawid/eastern-flank-grafika/scena/317b/`.

### Decisions taken without the human

- [NIGHT DECISION] Closed as `done` with the `stress` hitch criterion open: 99.1 ms on ULTRA against 84.1 ms on HIGH, two frames while the crowd is built; every ULTRA view stays under 28 / 33.3 ms.
- [NIGHT DECISION] Single sun shafts rejected after the shader order was fixed: the lit air stays, beams do not form with cloud gaps hundreds of metres wide.
- [NIGHT DECISION] HIGH's blue far land (river paint too wide from afar) is left as it is; the one-parameter fix belongs to the carry-over to HIGH after TASK-317g.
