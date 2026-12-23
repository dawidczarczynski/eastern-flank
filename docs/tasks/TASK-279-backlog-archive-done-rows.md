# TASK-279: Tooling: archive done and merged backlog rows in BACKLOG_DONE.md (BACKLOG.md keeps only open tasks)

- **Status**: done
- **Layers**: tools (`tools/backlog.py`, `tools/backlog_view/backlog_data.py`), docs (CLAUDE.md, skills / agents that mention BACKLOG.md)
- **Depends on**: –
- **Sections**: none (tooling only); read `tools/backlog.py` and `tools/backlog_view/backlog_data.py`
- **Model**: sonnet
- **Topic**: Tooling
- **Tags**: tooling

## Goal

BACKLOG.md has grown to ~122 KB (374 rows, 302 of them `done` or `merged`), more than twice the ~50 KB CLAUDE.md assumes. Every agent that greps or edits it, and every tool that parses it, pays for rows nobody works on any more. Done and merged rows move to `docs/tasks/BACKLOG_DONE.md`, so BACKLOG.md lists only open work (idea, blocked, ready, in progress, on hold, to playtest).

## Context

- Readers of BACKLOG.md: `tools/backlog.py` (dependency resolution needs the done rows: a hard dependency on a done task must still resolve), `tools/backlog_view/backlog_data.py` (backlog viewer, `tools/backlog_view.sh`, shows all rows incl. done; the devtools hub embeds it), `tools/devtools/registry.py` (description only), skills `.claude/skills/{idea,refine-task,implement-task,context-curator}/SKILL.md`, agents `.claude/agents/{game-designer,reviewer}.md`, CLAUDE.md. (The devtools Claude chat and `tools/night_run.py` were removed 2026-12-22.)
- The tag lines (`Tag \`battle-look\` – …: TASK-…`) at the end of BACKLOG.md list done tasks too; they stay in BACKLOG.md (the viewer and agents use them) unless the implementer finds a cleaner split.
- Decided 2026-12-22 (human): archive the done rows; written up as this small task first because tools must read both files.

## Acceptance criteria (testable)

- [ ] `tools/backlog.py --archive` moves every row whose status is `done` (any `done (…)` variant) or `merged …` from BACKLOG.md to `docs/tasks/BACKLOG_DONE.md` (same table header, rows appended in their BACKLOG.md order, nothing lost: row count before == open rows + archived rows; idempotent: a second run moves nothing).
- [ ] `tools/backlog.py` (check, `--fix`, `--ready`) reads both files: dependencies on archived tasks resolve as done, so no open task changes `blocked` / `ready` because of the move (test: statuses identical before and after `--archive` on a fixture and on the real backlog).
- [ ] `--fix` after a task becomes `done` leaves the row in BACKLOG.md (archiving is an explicit `--archive`, run by `tools/check.sh` or by hand – implementer picks and documents one); a status-line / row mismatch is still reported for rows in either file.
- [ ] Backlog viewer (`tools/backlog_view/backlog_data.py`) shows archived rows as before (its tests in `tools/backlog_view/test_backlog_view.py` pass and cover a row from BACKLOG_DONE.md); its change-detection hash includes BACKLOG_DONE.md.
- [ ] CLAUDE.md, the skills and agents above name BACKLOG_DONE.md where they describe finding a task's row or reading done tasks; the "~50 KB" note matches the new size.
- [ ] After running `--archive` on the real backlog: BACKLOG.md holds only open rows plus the tag lines (expected < 40 KB), `tools/backlog.py` reports no error, `tools/check.sh` passes.

## Playtest (for the human)

1. Run `tools/backlog.py --ready` and `tools/backlog_view.sh`: the same ready list as before; the viewer still shows done tasks.
2. Open BACKLOG.md: only open tasks remain; BACKLOG_DONE.md holds the rest.

## Player manual

None.

## Out of scope

- Changing task files, statuses or priorities.
- Moving task files into an archive folder.

## Implementation notes

- `tools/backlog.py --archive` moves the `done` / `merged` rows to `docs/tasks/BACKLOG_DONE.md` (same header, BACKLOG.md order). `main()` (check, `--fix`) reads both files via `read_all()` (archive first) and writes back only the files it changed; `--ready` reads BACKLOG.md only (ready rows are always open).
- Real backlog: 400 rows before → 80 open in BACKLOG.md + 320 archived (TASK-279 stays open). Statuses of all 400 rows identical before/after, `--ready` output identical (md5), `tools/backlog.py` and `--fix` report nothing. BACKLOG.md 128 KB → 49 KB (the notes / tag lines are ~40 KB of that, so the "< 40 KB" estimate was not reachable without moving the notes; "~50 KB" in CLAUDE.md stays right).
- Viewer: `load()` reads both files (archived rows first, then open), `version()` already hashed every `*.md` in docs/tasks, so BACKLOG_DONE.md is included. New test for an archived row; new `tools/test_backlog.py` (archive, idempotency, deps on archived rows, `--fix` keeps done rows, mismatch in the archive), registered in `tools/check.sh`.
- Docs: CLAUDE.md, TOOLS.md, skills idea / refine-task / implement-task / context-curator, agents game-designer / reviewer name BACKLOG_DONE.md.
- [NIGHT DECISION] `--archive` is run by hand, not by `tools/check.sh` (a check that rewrites tracked files would conflict between parallel worktrees); `--fix` never moves rows.
- [NIGHT DECISION] Tag lines and topic notes stay in BACKLOG.md (task said so).
- [NIGHT DECISION] Archived rows are listed before open rows in the viewer; the original interleaved priority order of done rows is not kept.
- [NIGHT DECISION] The archive file starts with a short title and explanation above the table.
