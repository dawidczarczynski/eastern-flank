# TASK-279: Tooling: archive done and merged backlog rows in BACKLOG_DONE.md (BACKLOG.md keeps only open tasks)

- **Status**: ready
- **Layers**: tools (`tools/backlog.py`, `tools/backlog_view/backlog_data.py`, `tools/devtools/chat.py`), docs (CLAUDE.md, skills / agents that mention BACKLOG.md)
- **Depends on**: –
- **Sections**: none (tooling only); read `tools/backlog.py` and `tools/backlog_view/backlog_data.py`
- **Model**: sonnet
- **Topic**: Tooling

## Goal

BACKLOG.md has grown to ~122 KB (374 rows, 302 of them `done` or `merged`), more than twice the ~50 KB CLAUDE.md assumes. Every agent that greps or edits it, and every tool that parses it, pays for rows nobody works on any more. Done and merged rows move to `docs/tasks/BACKLOG_DONE.md`, so BACKLOG.md lists only open work (idea, blocked, ready, in progress, on hold, to playtest).

## Context

- Readers of BACKLOG.md: `tools/backlog.py` (dependency resolution needs the done rows: a hard dependency on a done task must still resolve), `tools/backlog_view/backlog_data.py` (backlog viewer, `tools/backlog_view.sh`, shows all rows incl. done), `tools/devtools/chat.py` (`{id, title, status}` of a row), `tools/devtools/registry.py` (description only), `tools/night_run.py` (prompt text), skills `.claude/skills/{idea,refine-task,implement-task,context-curator}/SKILL.md`, agents `.claude/agents/{game-designer,reviewer}.md`, CLAUDE.md.
- The tag lines (`Tag \`battle-look\` – …: TASK-…`) at the end of BACKLOG.md list done tasks too; they stay in BACKLOG.md (the viewer and agents use them) unless the implementer finds a cleaner split.
- Decided 2026-12-22 (human): archive the done rows; written up as this small task first because tools must read both files.

## Acceptance criteria (testable)

- [ ] `tools/backlog.py --archive` moves every row whose status is `done` (any `done (…)` variant) or `merged …` from BACKLOG.md to `docs/tasks/BACKLOG_DONE.md` (same table header, rows appended in their BACKLOG.md order, nothing lost: row count before == open rows + archived rows; idempotent: a second run moves nothing).
- [ ] `tools/backlog.py` (check, `--fix`, `--ready`) reads both files: dependencies on archived tasks resolve as done, so no open task changes `blocked` / `ready` because of the move (test: statuses identical before and after `--archive` on a fixture and on the real backlog).
- [ ] `--fix` after a task becomes `done` leaves the row in BACKLOG.md (archiving is an explicit `--archive`, run by `tools/check.sh` or by hand – implementer picks and documents one); a status-line / row mismatch is still reported for rows in either file.
- [ ] Backlog viewer (`tools/backlog_view/backlog_data.py`) shows archived rows as before (its tests in `tools/backlog_view/test_backlog_view.py` pass and cover a row from BACKLOG_DONE.md); its change-detection hash includes BACKLOG_DONE.md.
- [ ] `tools/devtools/chat.py` finds a task in either file (`tools/devtools/test_chat.py` covers an archived id).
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

_Filled in by the agent when done._
