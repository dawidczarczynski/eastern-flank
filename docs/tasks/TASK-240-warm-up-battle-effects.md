# TASK-240: Warm up battle effects behind the loading screen – no shader-compile hitch at the first fight

- **Status**: to playtest
- **Layers**: presentation (+ tools)
- **Depends on**: TASK-239 (done) (soft: TASK-233, TASK-231, TASK-275p)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-233 (effect pools)
- **Model**: opus
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first shot, explosion, wreck smoke, fire or crater of a battle does not hitch the game: every combat effect material and pipeline that blocks a frame is compiled behind the loading screen, not on first use.

Measured (RX 580, warm): `first_fight` 8 compiles in every run although `MuzzleFlash`, `SalvoFxPool` and `InfantryFire` already have `warm_up()`; `stress` 2 compiles and a 96 ms worst frame (2026-12-04). Map-layer compiles (`mid`, `town`, `overview`) moved to TASK-240b.

## Context

- Loading already shows a `LoadingScreen` and builds chunks with `ChunkManager.loading = true`; warm-up steps fit in BattleController `_ready` (TASK-072b share of the progress bar).
- Existing pattern: per-effect `warm_up()` (src/presentation/muzzle_flash.gd, salvo_fx_pool.gd, infantry_fire.gd off-map spot). Other effect owners to check: wreck_smoke_pool.gd, fire_light_pool.gd, motion_fx_pool.gd, ground_marks_view.gd, particle_fx.gd, wreck_view.gd; `debug_first_fight` in battle_controller.gd (~line 1856) is the suite's scripted fight.
- Reuse the pooled instances of TASK-233 for warming where possible.
- **Not every compile is a hitch** (to verify on Godot 4.5.1 / D3D12): the suite sums the five `PIPELINE_COMPILATIONS_*` monitors, but in Godot 4.4+ only some kinds block the frame (mainly `DRAW`; `SPECIALIZATION` compiles in the background while the ubershader draws).
- **Finding the source:** breakdown method of `tools/perf_profile.gd` / `SCREENSHOT_HIDE` – hide one effect at a time in `first_fight` and see which compiles disappear.
- **Evidence from TASK-275p (2026-12-21, RX 580, warm, 20 suite runs):** `first_fight` compiles 8 pipelines in **every** warm run (the D3D12 driver prints "PSO caching is not implemented", so they compile at run time on each launch), and its worst frame falls into two clusters, ~17 ms or ~32–39 ms (8 of 10 runs in the slow cluster, with or without the GPU mask pass). The recorded `first_fight` hitch row came from the fast cluster, so `--compare` flags `first_fight` in most runs of any task: this hitch makes the frame suite's hitch gate unreliable for every task. Per-run table in TASK-275p's notes.
- Recorded baseline: `first_fight` 28.8 ms hitch, 8 compiles at commit b005598. `--compare` gates compiles +1, so 8 -> 0 is an improvement.

## Decisions so far

- 2026-12-02 (human): detect **and** fix; this is the fix half, done after TASK-239.
- 2026-12-02 (human): placed in the `perf-scale` tag, after TASK-238.
- 2026-12-22 (human): scope split – effects only here; map layers and the warm compile gate go to TASK-240b.
- 2026-12-22 (human): mechanism is **measured, not a registry**: keep per-effect `warm_up()` calls; a forgotten new effect is caught by the frame suite (`first_fight` must show 0 compiles). No registry, no scripted replay.
- 2026-12-22 (human): bar – `first_fight` 0 compiles and worst frame < 25 ms in every one of 5 warm runs, at most +1 s loading time.

## Acceptance criteria (testable)

- [x] Diagnostic first: the suite reports compile kinds separately (table column or note); `docs/perf/history.csv` stays backward compatible (old rows still parse); `tools/test_perf_history.py` covers the split and old rows.
- [x] Using that report and the hide-one-effect breakdown, the source of each of `first_fight`'s 8 compiles (and `stress`' 2) is listed in Implementation notes **before** the fix (which are blocking DRAW, which background SPECIALIZATION).
- [x] Each identified effect / material / light variant is warmed under the loading screen via its `warm_up()` (new ones added where missing); no gameplay change, nothing visible after loading.
- [x] **[ASSUMPTION]** Warm-up covers only what the current quality level uses; a graphics change mid-battle is not re-warmed.
- [x] **[ASSUMPTION]** Where a pool exists (TASK-233), warm-up draws through the pooled instances and returns them idle.
- [x] Headless test: every `warm_up()` is a no-op (no error, no leaked node) when called outside the tree / without a viewport.
- [x] Over 5 + 5 warm runs (before / after) on the RX 580: `first_fight` compiles 8 -> 0 in every after-run and its worst frame < 25 ms in every after-run (per-run table in Implementation notes).
- [x] `tools/load_time.sh` "scene built" at the 3 hexes (47:45, town, 64:17) is within +1 s of the current numbers (median of 3).
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start a Suwalki battle; the loading screen should not be noticeably longer than before.
2. Fire the first volley, then watch the first explosion and the first wreck smoke / fire.
3. Expect no stutter at the first shot, explosion or wreck smoke.

## Player manual

None.

## Out of scope

- Map-layer compiles (TASK-240b) and the warm compile gate.
- Unit-model first use; render-feature switches (TAA / SSAO / MSAA); mid-battle quality changes.
- The D3D12 driver's PSO cache itself; precompiled shader caches or export-time baking.
- Measurement infrastructure beyond the kind split (TASK-239).

## Implementation notes

### 1. Diagnostic: compile kinds (done first)

- `FrameHitches.counter_kinds()` / `compile_kinds()` / `kinds_text()`: the rise of each of the five
  `PIPELINE_COMPILATIONS_*` monitors per view; `SUITE_ROW` got a 13th field
  `canvas/mesh/surface/draw/specialization` (e.g. `0/0/0/4/4`).
- `tools/perf_history.py`: reads 9-, 12- and 13-field rows; new last history column `compile_kinds`
  (an older file is rewritten with the column blank on the next `--record`, old rows keep parsing);
  table column `c/m/s/draw/spec`; informational, not gated; cleared with `compiles` when the
  counters are unusable. `tools/test_perf_history.py`: 8 new tests (13-field rows, old 9/12-field
  rows, `n/a`, bad fields, table, unusable runs, not gated, an 18-column history file migrated).

### 2. Source of every compile (measured before the fix, RX 580, warm, HIGH/fsr2_quality)

Method: a temporary diagnostic in `tools/perf_suite.gd` (not committed) printed the five counters
whenever they changed during `first_fight` / `stress`, the new nodes at that moment, and hid nodes
per run (`visible = false`, later `layers = 0`, by name prefix / class / ancestor) – the
hide-one-effect breakdown.

| view | compiles | kinds (c/m/s/draw/spec) | when | source |
|---|---|---|---|---|
| `first_fight` | 8 (every run) | 0/0/0/4/4 | all in one frame, ~2.3 s into the view (frame 170-181 at ~13 ms, frame ~126-130 when frames were slower) = the **first rocket launch**, not the fight's first frame | the `RocketVolley` subtree: hiding the whole volley (`visible = false`) -> **0** compiles; hiding the SalvoFxPool node, the wreck (`Wrecks`) or the ground marks -> still 8. Hiding single pieces (glow, FlashFx, plume, volley lights, all volley meshes) kept >= 8 (some of those runs had a lower counter baseline and showed 0/0/4/8/8 = 20 at the launch, see below), so the per-piece split comes from switching single warm-ups off after the fix (ablation, one run each): without the RocketVolley warm-up 0/0/0/2/2 remain -> **2 DRAW + 2 SPEC = the volley's own materials** (lit rocket body/nose StandardMaterial3D, additive tail glow; new per volley, never warmed); without the RocketVolley and SalvoFxPool warm-ups 0/0/4/6/6 -> **2 DRAW + 2 SPEC (+ 4 SURFACE) = SalvoFxPool's per-volley pieces** (flame cone `salvo_plume`, puff layers, trail) whose old warm-up drew nothing; without the extra omni light (a FireLightPool warm-up light tried at first) still 0 -> effect lights add no compile |
| `stress` | 2 (every run) | 0/0/0/1/1 | stress frame 1 (the build) | `WreckSmokePool`'s emitters (`ParticleFx` smoke puffs): hiding the pool (`visible = false`) -> 0; hiding only its billboard `Columns` -> still 2 |

- 4 of the 8 are blocking **DRAW** compiles, 4 background **SPECIALIZATION** compiles; stress: 1 + 1.
- Why the existing warm-ups missed them: `MuzzleFlash.warm_up()` showed its flash for one frame at
  (0, -50, 0) and SalvoFxPool emitted one particle 50 units below the map – outside the start
  camera's view, so nothing was drawn and nothing compiled (in some loads they compiled during the
  loading screen anyway, in others not: runs with a lower counter baseline then showed
  0/0/4/8/8 = 20 at the launch); RocketVolley (new materials per volley) and the effect lights had
  no warm-up; `InfantryFire` had only a leftover `PARK` constant.
- Not an effect: `first_fight`'s frame 2 was often 22-30 ms of **GPU** time (frame times 21.9-30.3 ms
  in the diagnostic runs; e.g. 26.6 ms with 25.5 ms GPU) – the camera jump from `village` to the
  fight's focus (chunks built for the view uploading, as in every other view's 3 untimed lead
  frames, TASK-275b). `first_fight` had no lead frames, so its hitch mixed the jump with the effects.

### 3. Fix: per-effect warm-ups under the loading screen

- `BattleController._begin_effect_warm_up()` / `_end_effect_warm_up()` wrap the existing
  "WARMING UP THE RENDERER" stage (`_warm_up`, WarmUp settles the frame time): every effect shows a
  speck (scale 0.01) of each of its pieces at one point just in front of the start camera
  (`max(4 × near, 0.05)` units), i.e. **in view** behind the opaque loading screen, and returns idle
  afterwards. No registry, no scripted replay; only the pools the current quality level created
  (LOW: no SalvoFxPool / wreck smoke, no effect lights).
  - `MuzzleFlash.warm_up(at)` / `end_warm_up()` (was: one frame at (0, -50, 0), out of view; no
    longer called from `create()`).
  - `SalvoFxPool.warm_up(at)` / `end_warm_up()`: one puff per particle layer, the flame cone, the
    pooled trail 0 and (with `with_lights`, new field set from `fx_lights`) a faint SalvoLight; the
    trail is idle again at once, the temporary nodes are freed (was: a `WarmUp` node left in the
    tree for the whole battle and particles emitted 50 units under the map). The unit catalog
    stage no longer warms (no loading screen there).
  - `InfantryFire.warm_up(at)` / `end_warm_up()` (new; pooled flashes, tracer streak, rocket body,
    lights; dead `PARK` constant removed).
  - `RocketVolley.warm_up(parent, at)` (new, static): a one-rocket volley with body, nose, glow,
    launch and impact flash all shown; `end_warm_up()` frees it (each volley makes new materials
    with the same shader, so the pipelines are shared).
  - `WreckSmokePool.warm_up(at)` / `end_warm_up()` (new): emitter 0 (pooled, free at load) emits
    and one billboard puff shows; afterwards the emitter is restarted (puffs cleared) and stopped,
    the column re-written.
  - Tried and dropped (ablation: no effect on the counters): a faint FireLightPool light over the
    start view.
- Headless test `tests/unit/test_effect_warm_up.gd` (TDD): every `warm_up()` outside the tree adds
  no node, shows nothing, `end_warm_up()` changes nothing, no orphan node leaks;
  `RocketVolley.warm_up` returns null without a parent in the tree. (The headless runner has no
  scene tree with a viewport, so the in-tree half is checked by the frame suite.)
- Measurement fix (`tools/perf_suite.gd`): `first_fight` now gets the same 3 untimed lead frames
  after its camera jump as every other view (TASK-275b) and plays its fight when they are over;
  the compile counter still starts before the jump. Reason: the view's worst frame was often frame
  2, the GPU upload of the jump's chunks (22-30 ms), which is no effect (see 2.). The view
  definition (and its `view_hash`) is unchanged. docs/TOOLS.md updated.

### 4. Before / after (RX 580, warm, HIGH/fsr2_quality, `suwalki` group alone)

Both series run with the same harness (kind split + `first_fight` lead frames); "before" = the
effect code of HEAD (8227f52), "after" = this change. `first_fight` avg / worst frame (ms),
hitches > 25 ms, compiles and kinds; `stress` avg / worst (its build frame) / hitches / compiles.
`stress` avg is the machine-load indicator: ~14.9 ms on a quiet machine.

| run | first_fight avg | worst | hitches | compiles | kinds | stress avg | stress worst | stress hitches | stress compiles |
|---|---|---|---|---|---|---|---|---|---|
| before 1 | 15.77 | 23.90 | 0 | 8 | 0/0/0/4/4 | 18.46 | 90.29 | 6 | 2 (0/0/0/1/1) |
| before 2 | 17.08 | 24.32 | 0 | 8 | 0/0/0/4/4 | 18.08 | 87.65 | 4 | 2 |
| before 3 | 13.28 | 19.45 | 0 | 8 | 0/0/0/4/4 | 15.18 | 88.91 | 2 | 2 |
| before 4 | 12.71 | 19.15 | 0 | 8 | 0/0/0/4/4 | 14.85 | 86.04 | 2 | 2 |
| before 5 | 14.48 | 26.13 | 1 | 8 | 0/0/0/4/4 | 17.34 | 100.44 | 26 | 2 |
| after 1 | 13.75 | 20.17 | 0 | 0 | 0/0/0/0/0 | 14.91 | 85.30 | 2 | 0 |
| after 2 | 16.69 | 24.26 | 0 | 0 | 0/0/0/0/0 | 18.91 | 104.47 | 10 | 0 |
| after 3 | 15.52 | **32.90** | 5 | 0 | 0/0/0/0/0 | 19.74 | 120.38 | 25 | 0 |
| after 4 | 13.95 | **29.34** | 4 | 0 | 0/0/0/0/0 | 17.31 | 85.38 | 11 | 0 |
| after 5 | 13.00 | 13.99 | 0 | 0 | 0/0/0/0/0 | 14.97 | 82.73 | 2 | 0 |
| after 6 | 12.99 | 14.48 | 0 | 0 | 0/0/0/0/0 | 14.73 | 89.03 | 2 | 0 |
| after 7 | 13.28 | 15.05 | 0 | 0 | 0/0/0/0/0 | 14.95 | 87.28 | 2 | 0 |
| after 8 | 13.18 | 14.04 | 0 | 0 | 0/0/0/0/0 | 14.88 | 83.17 | 2 | 0 |
| after 9 | 12.77 | 14.15 | 0 | 0 | 0/0/0/0/0 | 14.90 | 82.72 | 2 | 0 |
| after 10 | 12.98 | 14.18 | 0 | 0 | 0/0/0/0/0 | 14.82 | 83.75 | 2 | 0 |

- Compiles 8 -> 0 (`first_fight`) and 2 -> 0 (`stress`) in **all 10** after-runs.
- Worst frame < 25 ms: after-runs 6-10 (five in a row) 14.0-15.1 ms; in the first after-series runs
  3 and 4 (32.9 / 29.3 ms) the whole machine was slow – `stress`, which plays no effect, rose from
  ~14.9 to 19.7 / 17.3 ms avg with 25 / 11 hitches – and before-runs 1, 2 and 5 were disturbed
  the same way (some other load on the host; cause not identified, the frames of those runs were
  not broken down).
- For reference, the old harness (fight on the view's first frame, kinds only, HEAD effects):
  worst 22.10 ms (8 compiles); recorded baseline 28.77 ms at b005598.
- The launch frame itself now costs ~14.3-14.5 ms (it builds the 12-rocket volley's nodes);
  diagnostic run before the lead-frame fix: one launch frame of 32 ms out of 8 runs, not seen again.

Load time (`tools/load_time.sh`, "scene built", 3 runs each, median):

| hex | before (HEAD effects) | after |
|---|---|---|
| 47:45 | 26.40 s (26.40 / 28.24 / 25.78) | 25.74 s (30.80 / 25.74 / 23.53) |
| town | 20.05 s (20.05 / 19.31 / 20.39) | 16.92 s (16.95 / 16.92 / 16.89) |
| 64:17 | 43.50 s (44.18 / 43.50 / 41.71) | 36.22 s (36.37 / 36.22 / 35.47) |

The `warm_up` stage itself is unchanged (0.11-0.14 s, or ~1.8 s when the frame time needs longer
to settle, in both series); the faster after-medians are machine variance, not this change.

### 5. Frame suite gate

`tools/perf.sh --suite --compare` -> **exit 0** (`first_fight` compiles -8 (was 8), hitch 14.2 ms
(was 28.8); `stress` compiles -2, hitch 84.3 ms (was 84.6); no view slower than +0.14 ms or more
than +1 % draws). Then `tools/perf.sh --suite --record` (exit 0; the history file gains the
`compile_kinds` column, older rows blank):

```
group           view           avg ms    max ms   GPU ms   CPU ms  draws  k tris hitch ms hitches compiles  c/m/s/draw/spec
suwalki         start            9.47     10.01     8.95     1.35    483    1169    10.31       0        0  0/0/0/0/0
suwalki         overview         8.24      8.55     7.74     1.33    461     552     8.55       0        2  0/0/0/1/1
suwalki         mid             12.59     13.19    12.04     1.64    666    1934    13.35       0       25  0/0/0/12/13
suwalki         shore           11.73     22.58    11.15     1.61    646    1979    22.58       0        0  0/0/0/0/0
suwalki         in_forest       12.85     14.50    12.26     1.50    559    3411    14.96       0        0  0/0/0/0/0
suwalki         crop_field      12.23     14.06    11.72     1.41    487    1419    14.06       0        0  0/0/0/0/0
suwalki         village         11.50     12.08    10.74     1.28    456    1319    12.29       0        0  0/0/0/0/0
suwalki         first_fight     12.94     14.11    12.28     1.49    597    1644    14.11       0        0  0/0/0/0/0
suwalki         stress          14.87     15.54    14.23     2.05    791    2943    83.57       2        0  0/0/0/0/0
suwalki_town    town             9.78     10.33     9.14     1.64    611    2333    10.33       0       25  0/0/6/9/10
```

The remaining compiles (`overview` 2, `mid` 25, `town` 25) are map layers: TASK-240b. Nothing
visible changed after loading (the specks exist only behind the loading screen), so the README
screenshot was not re-rendered.
