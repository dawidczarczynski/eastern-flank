#!/usr/bin/env python3
"""Keeps the `blocked` / `ready` statuses in docs/tasks/BACKLOG.md consistent with the dependencies.

A specified task is `blocked` while any of its hard dependencies is not `done`, and `ready` once all of
them are. Hard dependencies are the task IDs in the "Depends on" column before the first `soft`, `(`
or `;` (e.g. `**TASK-044**, TASK-042 (soft: TASK-050)` → TASK-044, TASK-042).

Every status cell in BACKLOG.md starts with a coloured icon (STATUS_ICONS); --fix adds or corrects it,
so a status can be written as plain text.

A task file's `- **Status**:` line and its BACKLOG.md row must agree: a mismatch is an error, and --fix
makes both the further-along status (idea < blocked < ready < in progress < on hold < to playtest < done < merged).
`on hold` = started or specified, paused on purpose (not urgent, waiting for the human); never switched to ready / blocked.

Done and merged rows live in docs/tasks/BACKLOG_DONE.md (same table header), so BACKLOG.md lists only open work.
Every command reads both files (a dependency on an archived task resolves as done); --fix never moves a row,
only --archive does (run by hand, e.g. after a batch of tasks became done).

Usage: tools/backlog.py          – report inconsistencies, exit 1 if there are any (run by tools/check.sh)
       tools/backlog.py --fix    – rewrite the statuses in BACKLOG.md and the task files' Status lines
       tools/backlog.py --archive – move the `done` / `merged` rows from BACKLOG.md to BACKLOG_DONE.md (idempotent)
       tools/backlog.py --ready  – list the `ready` tasks in priority order (ID, file, title) instead of reading BACKLOG.md
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

TASKS_DIR = Path(__file__).resolve().parent.parent / "docs" / "tasks"
BACKLOG = TASKS_DIR / "BACKLOG.md"
BACKLOG_DONE = TASKS_DIR / "BACKLOG_DONE.md"
TABLE_HEADER = ("| ID | Title | Status | Depends on |", "|---|---|---|---|")
TASK_ID = re.compile(r"TASK-\d+[a-z]?")
LINK = re.compile(r"\[(TASK-\d+[a-z]?)\]\(([^)]+)\)")
STATUS_LINE = re.compile(r"^(- \*\*Status\*\*: )(ready|blocked)\b", re.MULTILINE)
ANY_STATUS_LINE = re.compile(r"^- \*\*Status\*\*: (.+?)\s*$", re.MULTILINE)
SWITCHABLE = ("ready", "blocked")
# Matched as a prefix of the status text, e.g. "done (superseded by …)" gets the `done` icon.
STATUS_ICONS = {
	"idea": "💡",
	"blocked": "🔴",
	"ready": "🟢",
	"in progress": "🟡",
	"on hold": "⏸️",
	"to playtest": "🟣",
	"done": "🔵",
	"merged": "⚪",
}


def strip_icon(cell: str) -> str:
	for icon in STATUS_ICONS.values():
		if cell.startswith(icon):
			return cell[len(icon) :].strip()
	return cell


def with_icon(status: str) -> str:
	for name, icon in STATUS_ICONS.items():
		if status.startswith(name):
			return f"{icon} {status}"
	return status


def status_key(text: str) -> str | None:
	"""The STATUS_ICONS name a status text starts with ("done (superseded)" -> "done"), or None."""
	for name in sorted(STATUS_ICONS, key=len, reverse=True):
		if text.startswith(name):
			return name
	return None


def hard_dependencies(cell: str) -> list[str]:
	head = re.split(r"soft|\(|;", cell, maxsplit=1)[0]
	return TASK_ID.findall(head)


def parse_rows(text: str, path: Path | None = None) -> list[dict]:
	rows = []
	for index, line in enumerate(text.splitlines()):
		cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
		if len(cells) != 4 or not TASK_ID.match(cells[0].lstrip("[")):
			continue
		link = LINK.match(cells[0])
		rows.append(
			{
				"line": index,
				"path": path or BACKLOG,
				"id": link.group(1) if link else cells[0],
				"file": link.group(2) if link else None,
				"cell": cells[2],
				"status": strip_icon(cells[2]),
				"deps": hard_dependencies(cells[3]),
			}
		)
	return rows


def expected_statuses(rows: list[dict]) -> tuple[dict[str, str], list[str]]:
	done = {row["id"] for row in rows if row["status"].startswith("done")}
	known = {row["id"] for row in rows}
	expected: dict[str, str] = {}
	errors: list[str] = []
	for row in rows:
		status = row["status"].split(" ")[0]
		if status not in SWITCHABLE:
			continue
		unknown = [dep for dep in row["deps"] if dep not in known]
		if unknown:
			errors.append(f"{row['id']}: unknown dependencies {', '.join(unknown)}")
		pending = [dep for dep in row["deps"] if dep not in done]
		expected[row["id"]] = "blocked" if pending else "ready"
	return expected, errors


def print_ready(text: str) -> None:
	for index, line in enumerate(text.splitlines()):
		cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
		if len(cells) == 4 and TASK_ID.match(cells[0].lstrip("[")) and strip_icon(cells[2]) == "ready":
			link = LINK.match(cells[0])
			print(f"{link.group(1) if link else cells[0]}\t{link.group(2) if link else '-'}\t{cells[1]}")


def is_archivable(status: str) -> bool:
	return status_key(status) in ("done", "merged")


def archive() -> int:
	"""Moves the done / merged rows of BACKLOG.md to the end of BACKLOG_DONE.md; returns how many moved."""
	lines = BACKLOG.read_text(encoding="utf-8").splitlines(keepends=True)
	moved_lines = {row["line"] for row in parse_rows("".join(lines)) if is_archivable(row["status"])}
	if not moved_lines:
		return 0
	moved = [lines[i] for i in sorted(moved_lines)]
	BACKLOG.write_text("".join(line for i, line in enumerate(lines) if i not in moved_lines), encoding="utf-8")
	if BACKLOG_DONE.exists():
		done = BACKLOG_DONE.read_text(encoding="utf-8")
		done += "" if done.endswith("\n") else "\n"
	else:
		done = "# Backlog – done and merged tasks\n\nArchive of the rows moved out of BACKLOG.md by `tools/backlog.py --archive`; same columns, in their old priority order.\n\n" + "\n".join(TABLE_HEADER) + "\n"
	BACKLOG_DONE.write_text(done + "".join(line if line.endswith("\n") else line + "\n" for line in moved), encoding="utf-8")
	return len(moved)


def read_all() -> tuple[list[dict], dict[Path, list[str]]]:
	"""All rows of BACKLOG.md and BACKLOG_DONE.md (archive first) and the lines of each file."""
	rows: list[dict] = []
	file_lines: dict[Path, list[str]] = {}
	for path in (BACKLOG_DONE, BACKLOG):
		if path.exists():
			text = path.read_text(encoding="utf-8")
			file_lines[path] = text.splitlines(keepends=True)
			rows += parse_rows(text, path)
	return rows, file_lines


def main() -> int:
	fix = "--fix" in sys.argv[1:]
	if "--archive" in sys.argv[1:]:
		print(f"archived {archive()} rows to {BACKLOG_DONE.name}")
		return 0
	if "--ready" in sys.argv[1:]:
		print_ready(BACKLOG.read_text(encoding="utf-8"))
		return 0
	rows, file_lines = read_all()
	expected, errors = expected_statuses(rows)
	problems: list[str] = []
	changed: set[Path] = set()
	for row in rows:
		lines = file_lines[row["path"]]
		want = expected.get(row["id"])
		status = row["status"]
		if want is None and row["file"] and (TASKS_DIR / row["file"]).exists():
			found = ANY_STATUS_LINE.search((TASKS_DIR / row["file"]).read_text(encoding="utf-8"))
			file_key = status_key(found.group(1)) if found else None
			row_key = status_key(status)
			if file_key and row_key and file_key != row_key and file_key not in SWITCHABLE:
				order = list(STATUS_ICONS)
				problems.append(f"{row['id']}: {row['file']} says '{found.group(1)}', {row['path'].name} says '{status}'")
				if order.index(file_key) > order.index(row_key):
					status = found.group(1)  # the file is further along: the row follows
				elif fix:  # the row is further along: the file follows
					path = TASKS_DIR / row["file"]
					path.write_text(
						ANY_STATUS_LINE.sub(lambda m: m.group(0).replace(found.group(1), status), path.read_text(encoding="utf-8"), count=1),
						encoding="utf-8",
					)
		if want is not None and status.split(" ")[0] != want:
			problems.append(f"{row['id']}: {row['path'].name} says '{status}', expected '{want}'")
			status = want + status[len(status.split(" ")[0]) :]
		cell = with_icon(status)
		if cell == status:
			errors.append(f"{row['id']}: unknown status '{status}' (known: {', '.join(STATUS_ICONS)})")
		elif cell != row["cell"]:
			if status == row["status"]:
				problems.append(f"{row['id']}: {row['path'].name} status '{row['cell']}' needs the icon '{cell}'")
			lines[row["line"]] = lines[row["line"]].replace(f"| {row['cell']} |", f"| {cell} |", 1)
			changed.add(row["path"])
		if want is not None and row["file"]:
			path = TASKS_DIR / row["file"]
			task_text = path.read_text(encoding="utf-8")
			match = STATUS_LINE.search(task_text)
			if match and match.group(2) != want:
				problems.append(f"{row['id']}: {row['file']} says '{match.group(2)}', expected '{want}'")
				if fix:
					path.write_text(STATUS_LINE.sub(rf"\g<1>{want}", task_text, count=1), encoding="utf-8")
	for error in errors:
		print(f"ERROR {error}", file=sys.stderr)
	if fix and problems:
		for path in changed:
			path.write_text("".join(file_lines[path]), encoding="utf-8")
		for problem in problems:
			print(f"fixed {problem}")
		return 1 if errors else 0
	for problem in problems:
		print(f"ERROR {problem} (run tools/backlog.py --fix)", file=sys.stderr)
	return 1 if problems or errors else 0


if __name__ == "__main__":
	sys.exit(main())
