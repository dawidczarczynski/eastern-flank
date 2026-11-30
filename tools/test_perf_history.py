import tempfile
import unittest
from pathlib import Path

import perf_history

LOG = """D3D12 12_0 - Forward+ - Using Device #0: AMD - Radeon RX 580 Series
Graphics quality: HIGH (auto: Radeon RX 580 Series)
SUITE_INFO viewport 1920x1061
SUITE_ROW suwalki mid 23.03 33.93 22.46 3.80 1711 7651
SUITE_ROW suwalki stress 30.10 41.00 29.00 6.00 3200 9000
SUITE_NOTE stress stress built: 150 models, 40 wrecks, 500 craters asked (64 decals live), 70 burns
"""


class ParseTest(unittest.TestCase):
	def test_parse_log(self):
		run = perf_history.parse_log(LOG)
		self.assertEqual(run["device"], "AMD - Radeon RX 580 Series")
		self.assertEqual(run["quality"], "HIGH")
		self.assertEqual(run["viewport"], "1920x1061")
		self.assertEqual(len(run["rows"]), 2)
		self.assertEqual(run["rows"][0]["view"], "mid")
		self.assertEqual(run["rows"][0]["draws"], 1711)
		self.assertEqual(len(run["notes"]), 1)

	def test_a_broken_row_fails(self):
		with self.assertRaises(ValueError):
			perf_history.parse_log("SUITE_ROW suwalki mid 1.0")

	def test_no_rows(self):
		self.assertEqual(perf_history.parse_log("nothing here")["rows"], [])


class HistoryTest(unittest.TestCase):
	def setUp(self):
		self.dir = tempfile.TemporaryDirectory()
		self.path = Path(self.dir.name) / "perf" / "history.csv"

	def tearDown(self):
		self.dir.cleanup()

	def test_record_then_compare(self):
		run = perf_history.parse_log(LOG)
		perf_history.append_history(self.path, run, "abc1234", "2026-11-30")
		perf_history.append_history(self.path, run, "def5678", "2026-12-01")
		history = perf_history.history_rows(self.path)
		self.assertEqual(len(history), 4)
		self.assertEqual(history[0]["commit"], "abc1234")
		same = perf_history.compare(run, history)
		self.assertFalse(any(flagged for _row, _old, flagged, _text in same))
		self.assertIn("def5678", same[0][3])  # the last recorded row wins

	def test_slower_and_more_draws_are_flagged(self):
		run = perf_history.parse_log(LOG)
		perf_history.append_history(self.path, run, "abc1234", "2026-11-30")
		slower = perf_history.parse_log(LOG)
		slower["rows"][0]["avg_ms"] += 0.6
		slower["rows"][1]["draws"] = int(slower["rows"][1]["draws"] * 1.2)
		flags = [flagged for _r, _o, flagged, _t in perf_history.compare(slower, perf_history.history_rows(self.path))]
		self.assertEqual(flags, [True, True])

	def test_small_change_is_not_flagged(self):
		run = perf_history.parse_log(LOG)
		perf_history.append_history(self.path, run, "abc1234", "2026-11-30")
		near = perf_history.parse_log(LOG)
		near["rows"][0]["avg_ms"] += 0.4
		flags = [flagged for _r, _o, flagged, _t in perf_history.compare(near, perf_history.history_rows(self.path))]
		self.assertEqual(flags, [False, False])

	def test_another_viewport_has_no_baseline(self):
		run = perf_history.parse_log(LOG)
		perf_history.append_history(self.path, run, "abc1234", "2026-11-30")
		other = perf_history.parse_log(LOG.replace("1920x1061", "1920x1080"))
		for _row, old, flagged, _text in perf_history.compare(other, perf_history.history_rows(self.path)):
			self.assertIsNone(old)
			self.assertFalse(flagged)

	def test_missing_history_file(self):
		self.assertEqual(perf_history.history_rows(self.path), [])


VIEWS = """{"groups": [{"name": "suwalki", "scenario": "suwalki_battle", "scale_preset": "true",
	"views": [{"name": "mid", "focus": [28.0, 1.72, 180.0, 0.6]}, {"name": "stress", "focus": [1, 2, 3, 4]}]}]}"""


class ReportTest(unittest.TestCase):
	def setUp(self):
		self.dir = tempfile.TemporaryDirectory()
		self.base = Path(self.dir.name)
		(self.base / "views.json").write_text(VIEWS)
		self.history = self.base / "history.csv"

	def tearDown(self):
		self.dir.cleanup()

	def _main(self, logs, *extra):
		paths = []
		for i, text in enumerate(logs):
			path = self.base / ("log%d.txt" % i)
			path.write_text(text)
			paths.append(str(path))
		args = ["report", *paths, "--views", str(self.base / "views.json"), "--history", str(self.history)]
		return perf_history.main(args + list(extra) + ["--commit", "abc"])

	def test_a_full_run_is_recorded_with_view_hashes(self):
		self.assertEqual(self._main([LOG], "--record"), 0)
		rows = perf_history.history_rows(self.history)
		self.assertEqual(len(rows), 2)
		self.assertEqual(len(rows[0]["view_hash"]), 8)

	def test_a_missing_view_is_not_recorded(self):
		partial = "\n".join(line for line in LOG.splitlines() if "stress" not in line)
		self.assertEqual(self._main([partial], "--record"), 1)
		self.assertFalse(self.history.exists())

	def test_groups_from_other_viewports_are_rejected(self):
		head = LOG.split("SUITE_ROW suwalki stress")[0]
		other = LOG.replace("1920x1061", "1280x720").split("SUITE_ROW suwalki mid")[0]
		other += "SUITE_ROW suwalki stress 30.10 41.00 29.00 6.00 3200 9000\n"
		self.assertEqual(self._main([head, other]), 1)

	def test_a_changed_view_gets_another_hash(self):
		hashes = perf_history.view_hashes(VIEWS)
		moved = perf_history.view_hashes(VIEWS.replace("0.6]", "0.7]"))
		self.assertNotEqual(hashes[("suwalki", "mid")], moved[("suwalki", "mid")])
		self.assertEqual(hashes[("suwalki", "stress")], moved[("suwalki", "stress")])

	def test_compare_after_a_changed_view_has_no_baseline(self):
		self.assertEqual(self._main([LOG], "--record"), 0)
		(self.base / "views.json").write_text(VIEWS.replace("0.6]", "0.7]"))
		slower = LOG.replace("23.03 33.93", "30.00 33.93")
		self.assertEqual(self._main([slower], "--compare"), 0)  # not flagged: another camera


class ViewsFileTest(unittest.TestCase):
	def test_groups_text_lists_every_group(self):
		lines = perf_history.groups_text().splitlines()
		self.assertTrue(lines[0].startswith("default_battle|"))
		self.assertTrue(any(line.startswith("suwalki|suwalki_battle|true") for line in lines))


if __name__ == "__main__":
	unittest.main()
