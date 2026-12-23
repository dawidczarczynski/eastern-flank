"""Tests for tools/backlog.py (BACKLOG.md / BACKLOG_DONE.md). Run: python3 -m unittest discover -s tools -p 'test_backlog.py'"""
import contextlib
import io
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import backlog  # noqa: E402

HEADER = "| ID | Title | Status | Depends on |\n|---|---|---|---|\n"
OPEN = (
	"# Backlog\n\n" + HEADER + "| [TASK-001](TASK-001-a.md) | A | 🔵 done | – |\n"
	"| TASK-002 | B | 🔴 blocked | TASK-001 |\n"
	"| TASK-003 | C | 🟢 ready | TASK-009 |\n"
	"| TASK-004 | D | ⚪ merged into TASK-001 | – |\n"
	"| TASK-005 | E | 🟡 in progress | – |\n\nTag `x`: TASK-001\n"
)
DONE = "# Done\n\n" + HEADER + "| TASK-009 | Old | 🔵 done (superseded) | – |\n"


class BacklogTest(unittest.TestCase):
	def setUp(self) -> None:
		self.dir = Path(tempfile.mkdtemp())
		(self.dir / "BACKLOG.md").write_text(OPEN, encoding="utf-8")
		(self.dir / "TASK-001-a.md").write_text("# T\n\n- **Status**: done\n", encoding="utf-8")
		self.saved = (backlog.TASKS_DIR, backlog.BACKLOG, backlog.BACKLOG_DONE)
		backlog.TASKS_DIR, backlog.BACKLOG, backlog.BACKLOG_DONE = self.dir, self.dir / "BACKLOG.md", self.dir / "BACKLOG_DONE.md"

	def tearDown(self) -> None:
		backlog.TASKS_DIR, backlog.BACKLOG, backlog.BACKLOG_DONE = self.saved
		shutil.rmtree(self.dir)

	def statuses(self) -> dict:
		rows, _ = backlog.read_all()
		return {row["id"]: row["status"] for row in rows}

	def run_main(self, *args: str) -> int:
		sys.argv = ["backlog.py", *args]
		with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
			return backlog.main()

	def test_archive_moves_done_and_merged_and_is_idempotent(self) -> None:
		before = self.statuses()
		self.assertEqual(backlog.archive(), 2)
		self.assertEqual(backlog.archive(), 0)
		open_ids = [r["id"] for r in backlog.parse_rows(backlog.BACKLOG.read_text(encoding="utf-8"))]
		done_ids = [r["id"] for r in backlog.parse_rows(backlog.BACKLOG_DONE.read_text(encoding="utf-8"))]
		self.assertEqual(open_ids, ["TASK-002", "TASK-003", "TASK-005"])
		self.assertEqual(done_ids, ["TASK-001", "TASK-004"])
		self.assertEqual(self.statuses(), before)
		self.assertIn("Tag `x`", backlog.BACKLOG.read_text(encoding="utf-8"))
		self.assertTrue(backlog.BACKLOG_DONE.read_text(encoding="utf-8").startswith("# Backlog"))

	def test_archive_appends_to_existing_file(self) -> None:
		backlog.BACKLOG_DONE.write_text(DONE, encoding="utf-8")
		backlog.archive()
		done_ids = [r["id"] for r in backlog.parse_rows(backlog.BACKLOG_DONE.read_text(encoding="utf-8"))]
		self.assertEqual(done_ids, ["TASK-009", "TASK-001", "TASK-004"])

	def test_dependencies_resolve_against_archived_rows(self) -> None:
		backlog.BACKLOG_DONE.write_text(DONE, encoding="utf-8")
		self.assertEqual(self.run_main(), 1)  # TASK-002 is `blocked` though TASK-001 is done
		self.assertEqual(self.run_main("--fix"), 0)
		self.assertEqual(self.run_main(), 0)
		self.assertEqual(self.statuses()["TASK-002"], "ready")
		self.run_main("--archive")
		self.assertEqual(self.run_main(), 0)
		self.assertEqual(self.statuses()["TASK-002"], "ready")
		self.assertEqual(self.statuses()["TASK-003"], "ready")

	def test_fix_keeps_done_row_in_backlog(self) -> None:
		(self.dir / "BACKLOG.md").write_text(OPEN.replace("🟡 in progress", "🔵 done"), encoding="utf-8")
		self.run_main("--fix")
		self.assertIn("TASK-005", backlog.BACKLOG.read_text(encoding="utf-8"))

	def test_status_mismatch_reported_for_archived_rows(self) -> None:
		backlog.BACKLOG_DONE.write_text(DONE.replace("| TASK-009 |", "| [TASK-009](TASK-009-o.md) |"), encoding="utf-8")
		(self.dir / "TASK-009-o.md").write_text("# T\n\n- **Status**: merged\n", encoding="utf-8")
		self.assertEqual(self.run_main(), 1)
		self.run_main("--fix")
		self.assertIn("⚪ merged", backlog.BACKLOG_DONE.read_text(encoding="utf-8"))


if __name__ == "__main__":
	unittest.main()
