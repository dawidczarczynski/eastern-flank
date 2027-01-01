# TASK-343: PERFORMANCE quality level: the full look with less in it

- **Status**: done
- **Layers**: presentation
- **Depends on**: – (soft: TASK-342, TASK-334, TASK-328)
- **Sections**: ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

A player with a weaker card gets the same picture with fewer details, and 60 FPS on the RX 580.

## Context

ADR 0056. The level is ULTRA's feature set with switches off or lowered. Costs from TASK-317g (four scene views, ms): sun shafts 0.6 to 0.7, occlusion at door size 0.2 to 0.4, bounced light 0 to 0.2, four shadow cascades -0.7 to +1.0, facades and balconies 1.3 to 2.2, cars and small things 0.5 to 1.7, town green 0.2 to 1.3. The dearest view, `in_forest`, needs about 5.5 ms less, and these switches were not measured there.

Lead from TASK-319 (withdrawn): on the old HIGH, reading the extra vertex attribute CUSTOM1 of the far buildings (LOD1) cost about 0.3 ms at `town` (11.12 against 10.79 ms), more than the window shading itself. ULTRA's facades use the same attribute; not measured there.

## Decisions so far

- Same colours, light, water and buildings as the full look; no art or materials of its own.
- 60 FPS (16.6 ms on average) in every suite view on the RX 580.
- Old HIGH stays until TASK-344.

## Decisions (2027-01-01, human: "zrób 343 i 344"; the details by the agent)

1. Only light effects go: occlusion and bounced light, two of four near shadow cascades, sun shafts. Every tree, house, reed and range stays.
2. The resolution stays at 0.67: 0.59 saved only 0.9 to 1.5 ms and blurs everything.
3. Auto picks it by the card's type, on graphics built into the processor (TASK-344).
4. No weaker card at hand: measured on the RX 580 only.

## Acceptance criteria (testable)

- [x] PERFORMANCE has the switches of the full look and differs only in the four light effects (test).
- [x] `--quality=performance`, the settings page and the dev switches offer it; it is stored.
- [x] Average of every suite view at most 16.6 ms on the RX 580; recorded in `docs/perf/history.csv`.

## Playtest (for the human)

1. Settings, Graphics: Performance. Start a battle: the same place and colours; the distance is less hazy, shadows close to the camera are a little coarser.

## Player manual

docs/MANUAL.md: the new level in the Graphics entry.

## Out of scope

- Removing old HIGH, renaming ULTRA (TASK-344).
- LOW.

## Implementation notes

Costs measured with the new rows `lighter: …` of `tools/perf_profile.gd` (forest / shore / lake, ms saved):

| Switch | in_forest | mid | lake 200 m |
|---|---|---|---|
| occlusion and bounced light together | 3.45 | 3.56 | 3.39 |
| occlusion alone / bounced light alone | 0.53 / 0.41 | | |
| two shadow cascades | 2.48 | 0.24 | 0.78 |
| sun shafts | 0.61 | 0.65 | 0.62 |
| resolution 0.59 (not used) | 0.88 | 1.50 | 1.40 |
| shadow atlas 2048 (not used) | 1.58 | 0.27 | 0.45 |
| softer shadow filter (not used) | -0.60 | -0.63 | -0.17 |

Suite, storm mood: all 22 views under 16.6 ms, the dearest `stress` 15.53, `scene_lake_main` 15.46, `scene_lake_700` 15.08, `in_forest` 13.45 (full look 19.83), `mid` 12.32, `town` 12.10. No compiles in play; the only hitch is the known first frame of `stress`.

With the shafts back every view would still fit (about 16.1 ms at worst), but with too little room for the rain mood.
