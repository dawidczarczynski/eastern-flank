# Eastern Flank – turn-based 3D strategy (Godot 4, GDScript)

Vision: docs/VISION.md · Game design: docs/GDD.md · Player manual: docs/MANUAL.md · Architecture: docs/ARCHITECTURE.md · Agent workflow: docs/AGENTIC_WORKFLOW.md · GPU scatter patterns (forest, buildings, roads, props): docs/GPU_SCATTER_PATTERNS.md · Tasks: docs/tasks/

## Commands

- `tools/check.sh [--full] [--force]` – lint + tests without the slow ones (tests/slow_tests.txt, tests of 8 s or more; the slow tests of test files belonging to changed `.gd` files still run), ~4 min; `--full` runs all. **Run it once before reporting that a task is done** – not after every edit (iterate with `tools/test.sh <filter>`); use `--full` when the task touches `src/ai/`, the operational AI / match runners, balance data or operational routes. A green run stamps the tree: rerunning on an unchanged tree returns at once (`--force` reruns). Every green run updates `tests/shard_weights.json` / `tests/slow_tests.txt` from the measured times – commit them with the task. Keep unit tests under ~2 s: a heavier test only runs with `--full`. A test that asserts a wall-clock budget (ms of a build, load or plan) goes into `tests/timing_tests.txt`: no check runs those, not even `--full`. `tools/test.sh --timing [filter]` runs them on demand, on an otherwise idle machine: when the human asks, or the matching ones when the task changes the speed of the code they measure.
- `tools/test.sh [--fast] [--verbose] [filter]` – headless tests only (`--fast` skips tests/slow_tests.txt; a filter always runs the matching tests) (e.g. `tools/test.sh test_commands`); prints only failures and the summary, full log in `.test.log`
- `tools/lint.sh [--fix|--all]` – gdformat + gdlint; checks only files changed since their last clean run (stamps in `.lint-cache`) in parallel, `--all` rechecks everything
- `tools/backlog.py [--fix]` – checks/fixes `blocked`/`ready` in docs/tasks/BACKLOG.md against dependencies (reads BACKLOG.md and docs/tasks/BACKLOG_DONE.md), and that each row's status equals its task file's Status line; run after any status change; `tools/backlog.py --archive` moves `done`/`merged` rows from BACKLOG.md (open tasks, ~50 KB incl. notes) to BACKLOG_DONE.md (archive, ~80 KB) – run it by hand now and then, `--fix` never moves rows
- `tools/doc.py gdd|architecture [heading]` – print one section of a big doc instead of the whole file (no heading = list headings with line numbers); `tools/backlog.py --ready` lists ready tasks. **docs/GDD.md (~120 KB), ARCHITECTURE.md, BACKLOG.md and BACKLOG_DONE.md must never be read whole.**
- `docs/CODEMAP.md` – generated one-line-per-file map of `src/` (class name + purpose): **Grep it** to find where something lives instead of exploring; kept current by `tools/check.sh`.
- `tools/screenshot.sh [out.png]` – render the battle scene to `.screenshots/battle.png` (~20 s; several states of one scene in one run: `SCREENSHOT_SHOTS`); Read it to check visual changes
- `tools/readme_screenshot.sh` – re-render `docs/images/gameplay.png`
- `tools/simulate.sh N [--seed=S] [--scenario=…]` – headless AI-vs-AI matches (balancing)
- Other tools (devtools hub, backlog view, run/run_windows, render_unit, teaser, import_map, unit_catalog) and all options: **docs/TOOLS.md** – read it before using one of them.

## Hard architecture rules

1. **`src/core/` and `src/ai/` are pure logic**: only `RefCounted`/`Resource`, no `Node`, scenes, `Input`, `get_tree()`, autoloads or `await`. This keeps everything testable headless.
2. **Game state is changed only by commands** (`src/core/commands/`, extending `Command`), executed through `GameSimulation.execute()`. The player, the AI and (later) network/replay all use the same path.
3. **The presentation layer (`src/presentation/`, `scenes/`) only reads state and reacts to events** from `GameSimulation.event_emitted`. No game rules in the view layer.
4. **Randomness only through `GameState.rng`** (seed stored in the state) – the simulation must be deterministic.
5. **Balance data lives in resources** (`data/**/*.tres`, classes in `src/core/data/`), not in constants in code.
6. Every new game rule = a test in `tests/unit/` (TDD: first a failing test).

## Conventions

- Static typing everywhere (`var x: int`, `:=`, return types). The `untyped_declaration` warning is enabled.
- Tab indentation. Files `snake_case.gd`, classes `PascalCase` via `class_name`. Private members prefixed with `_`.
- Events are a `Dictionary` with a `"type"` key (StringName, e.g. `&"unit_moved"`) – add new types to the table in docs/ARCHITECTURE.md.
- **Visual work follows the Claude Design mockups** in `docs/design/` (layout, shapes, colours, fonts, sizes): read the mockup for the component, reuse existing HUD parts from `src/presentation/ui/` (grep CODEMAP) instead of inventing a look, and compare your screenshot with the mockup before reporting; state any deviation and why. **A new element with no mockup and no similar component** (grep `docs/design/` and CODEMAP) is not improvised: run `/design-ui` first and implement only the variant the human picks; minor tweaks to an existing component need no new design.
- **Open assets first for realism** (ADR 0039): textures, vegetation and prop models come from downloaded CC0 / CC-BY assets (`assets/third_party/`, credited in `credits.json`) before anything is generated procedurally; unit models stay procedural.
- Everything in English: code, identifiers, comments, documentation, commit messages and UI text.
- Tests: file `tests/unit/test_*.gd`, `extends TestCase`, methods `test_*`, shared data in `tests/fixtures.gd`. A `MapView` build costs ~0.7–3 s: tests that only read one share it via `before_all`/`after_all` and `static var` (`Fixtures.map_view`, `Fixtures.reset_map_view`), see `tests/unit/test_map_view_backdrop.gd`.

## Performance budget

- **Target 60 FPS, minimum 45 FPS** on the target GPU (RX 580, 1920x1080, focused window) for HIGH, the default level and the look of the game (ADR 0056): average ≤ 16.6 ms is the target, ≤ 22.2 ms the hard limit, in every suite view and mood. The PERFORMANCE level (same look, fewer light effects; `GraphicsQuality._cut_for_performance`) holds 60 FPS. The minimum is no licence to add cost: a new effect, shader or scatter layer must pass the regression gate below, else optimise it or stop and ask the human.
- **One look, three levels**: HIGH, PERFORMANCE and LOW (WSL and software rendering only, its look is not maintained). Build new visuals for HIGH; PERFORMANCE gets them too unless they break its 60 FPS, then they get a cut there, never art of their own. `tools/perf.sh --suite` measures HIGH; a task that adds cost also runs it with `--quality=performance`.
- **Per-instance work goes to the GPU, not the CPU.** Anything that scales with map area or instance count (grass, crops, shrubs, other scatter: placement jitter, kind, height, tint, culling) is hash-placed in a shader around the camera (TASK-217 framework), not planned per instance in GDScript and uploaded as MultiMesh data. **Default: if it can be done on the GPU, it is** – placement, selection, jitter, tint, LOD / thinning and culling of any repeated visual (vegetation, props, road furniture, debris, crops). CPU planning on `WorkerThreadPool` is only for what the GPU cannot do (game-rule queries, geometry that needs mesh building, a few hand-placed objects from map data) and must stay cheap; a new CPU per-chunk plan needs that justification in its task file. **Before building any new GPU-placed layer read docs/GPU_SCATTER_PATTERNS.md** (technique choice, compute compaction, LOD hand-over that follows the view, ring and capacity traps). Measured: CPU grass planning was ~25 s of the ~45 s battle chunk prebuild. Keep a GDScript reference of the shader hash for tests. A new vegetation or scatter layer that needs a per-chunk CPU plan above ~20 ms needs a justification in its task file.
- **The frame suite is the gate, not a suggestion.** Any task that changes what the battle scene draws or how much (terrain, vegetation, scatter, water, roads, rail, buildings, shadows, effects, decals, unit models / groups, post-processing, quality levels) runs `tools/perf.sh --suite --compare` on the target GPU when it is done: exit 3 (a view > 0.5 ms avg, > 10 % draws, a new pipeline compile or a hitch regression against the last recorded row) means the task is not done – optimise, move the cost behind a quality level, or stop and ask the human. Then `--record` and commit `docs/perf/history.csv` with the task, so the next task compares against it; put the table rows in the task's Implementation notes. If the regression is not yours (an earlier commit was never recorded), measure the parent commit to show it and say so. HUD-only and pure-logic tasks skip it.
- **Loading is measured, not guessed.** Before optimising load time, time the stages (`ChunkManager.stats()` gives plan/build ms per layer). Behind a loading screen use `ChunkManager.loading = true` (all cores, one batch, high priority); in play keep the spared-cores batches.
- `FramePacing` caps a focused window at 60 FPS and a background one at 5 FPS (src/presentation/frame_pacing.gd) – keep it so an idle game stays quiet.

## Godot files (.tscn / .tres)

- They are text files – you may edit them, but carefully: don't invent `uid=`, keep `id`s consistent in `ext_resource`/`sub_resource`.
- Prefer building complex node trees in code, or ask the human to do it in the editor.
- Never edit `.godot/` (generated cache) or `*.import` files.

## Verification limits

The agent cannot see the game window. After changes to the visual layer, describe in the summary **exactly what the human should check in the game** (playtest steps). Don't claim something "looks good" if you haven't seen it.

## When a task is done

1. `tools/check.sh` passes.
2. Update the status in docs/tasks/BACKLOG.md **and** in the task file's `- **Status**:` line, and fill its "Implementation notes" section (`tools/backlog.py` fails when the two statuses differ); after any status change run `tools/backlog.py --fix` (status icons, and unblocked tasks move from `blocked` to `ready`).
3. If the task is player-facing, docs/MANUAL.md is updated (by `game-designer`).
4. Record architectural decisions as ADRs in docs/adr/.
5. If the task changes what the battle scene draws: `tools/perf.sh --suite --compare` exits 0, then `--record`; commit `docs/perf/history.csv` with the task (see "Performance budget").
6. If the change is visible in the battle scene (presentation, shaders, HUD, unit models, terrain, scenario), re-run `tools/readme_screenshot.sh`, Read `docs/images/gameplay.png` to check it still looks good, and commit the images with the change.
