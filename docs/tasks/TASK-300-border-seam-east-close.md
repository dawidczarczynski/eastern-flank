# TASK-300: Map border seam too visible close up on the east edge (11.3 % luminance, TASK-204 limit 10 %)

- **Status**: done
- **Layers**: presentation (ring / margin ground shading at the playable border)
- **Depends on**: TASK-228
- **Sections**: TASK-228 Implementation notes (tool, views, measurements); TASK-204 notes (border criterion)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-228 ([NIGHT DECISION] 2026-12-22). `tools/border_seam.sh` measured Suwałki: the east view at distance 5 differs by 11.3 % in mean luminance across the border (worst 160 px window 37 %). South 5 (9.3 %) and corner 12 (9.7 %) are close to the limit.

## Acceptance criteria (testable)

- [ ] Find the cause by A/B on the east 5 view: which side is brighter and which layer differs (ground texture, macro tint, shadow, vegetation density across the border).
- [ ] `tools/border_seam.sh` passes every view (≤ 10 %), with south 5 and corner 12 not getting worse.
- [ ] Frame suite `--compare` exits 0 (or the cost is justified), then `--record`.

## Playtest (for the human)

Zoom close (distance ≈ 5) on the east edge of Suwałki and look along the border: no visible light/dark band where the playable map ends.

## Player manual

none

## Out of scope

- The measuring tool itself (TASK-228).

## Implementation notes


### Result (2026-12-23): no renderer cause found; no look change made
Measured with `tools/border_seam.sh` (Suwalki, HIGH, RX 580, 1280x720), unchanged by this task because nothing in the render changed (the "after" column equals "before"):

| view | diff (before = after) | natural contrast (new diagnostic line) |
|---|---|---|
| east 5 | 11.3 % FAIL | 6.2 % |
| east 12 / 24 | 0.8 % / 0.8 % | 3.0 / 0.7 % |
| south 5 / 12 / 24 | 7.2 / 5.4 / 0.8 % | 3.8 / 3.3 / 1.1 % |
| corner 5 / 12 / 24 | 5.5 / 9.8 / 4.3 % | 4.5 / 4.8 / 2.5 % |

**A/B on east 5 (luma in -> out, diff)**, one layer at a time:
- baseline 0.426 -> 0.378, 11.3 %
- grass + crops + crop far band hidden: identical (11.3 %): not the cause.
- ForestShell / RingShell hidden: 11.4 %: not the cause.
- full trees, impostors, tree lines, area trees, shrubs hidden: 10.4 %; plus the shells, grass, crops, buildings: ground only, 9.1 % (at 52,27: 18 %). Trees darken both sides alike (in -0.042, out -0.047): no density / tone step.
- macro bake off (`TERRAIN_MACRO_OFF`): 11.3 %. Sun shadows off: 11.0 %. Satellite layer forced to full take-over at every distance (near tint 1, blend 0): 10.3 %.
- Colour data: the continued satellite raster (`TheatreMargin.colour`) has the same mean luminance as the layer inside the map (ratio 1.003) and 0.42 on both sides of the east and south borders, no step across the border (probed over 300 points per offset).
- Crops of the ground-only shot show the parcels, forest ground and grid lines running straight across the border; the strips differ because the outside strip lies on other parcels / a forest patch.
- Other east-5 viewpoints (same border, different focus): 0.8 %, 9.1 % (out brighter), 11.3 %, 11.7 %, 14.6 % (in brighter), 3.5 % (yaw -70), 16.0 % (yaw -110); south 7.1-9.8 %, 0.9 %; the sign changes with the position, so there is no systematic darker side.

Cause: the 10 % criterion at distance 5 measures landscape content (a bright field next to a dark forest patch, 32 px = ~100 m strips, 1000 px of border) as much as a seam. Every layer that could differ across the border (ground colour, macro, shadows, trees, shells, grass, crops) was shown to be the same on both sides. A band or tone correction at the border would only hide content, so none was added.

Changed (tools only): `tools/border_seam_main.gd` – the result line crashed ("String formatting error", a misplaced parenthesis from gdformat in `describe`) so the tool printed no numbers; fixed. New diagnostic line "natural contrast": the median diff when the border polyline is moved 64 / 128 px each way (not a gate).

East 5 still reads 11.3 % (limit 10 %); south 5, corner 12 not worse (7.2 / 9.8 %, corner 12 was 9.7 %). Perf suite not run: nothing the battle draws changed.

### Decisions
- [NIGHT DECISION] No look change: A/B shows no layer asymmetry; adding a tone fix or a blur band at the border would be a symptom fix.
- [NIGHT DECISION] The gate in `tools/border_seam.sh` stays at 10 % (the tool is TASK-228's); I only fixed its formatting crash and added the non-gating natural-contrast line. Suggested follow-up for the human: judge east 5 by eye, and if it reads as no seam, gate on the excess over natural contrast or average several focus points per edge.
- [NIGHT DECISION] No perf suite / README screenshot: no render change.

### Playtest
Zoom to distance ~5 on the east edge of Suwalki (z 17..27) and look along the border: the parcels and forest should continue across it. A light/dark change there is a field or forest boundary, not a band following the hex border.

[NIGHT DECISION] 2026-12-23 (orchestrator): to playtest – no renderer cause found; the human judges east 5 by eye. If it reads as no seam, the gate should become the excess over the natural contrast (or an average of several focus points per edge).

Playtest 2026-12-23 (human): no band visible at east 5 → the gate changed instead of the look. `tools/border_seam.sh` now passes a view when its strip step is ≤ 10 % **or** at most 6 % above the natural contrast (`BorderSeam.passes`, `MAX_EXCESS_OVER_NATURAL`); east 5 (11.3 % vs natural 6.2 %) passes. Tests in `tests/unit/test_border_seam.gd`.
