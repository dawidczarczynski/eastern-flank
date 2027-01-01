import contextlib
import io
import os
import subprocess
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


def log12(mid=(23.03, 33.93, 5.0, 2, 1), stress=(30.10, 41.00, 8.0, 3, 4)):
	"""A 12-field suite log: (avg, max, hitch_ms, hitches, compiles) for mid and stress."""
	return LOG.replace(
		"SUITE_ROW suwalki mid 23.03 33.93 22.46 3.80 1711 7651",
		"SUITE_ROW suwalki mid %.2f %.2f 22.46 3.80 1711 7651 %.2f %d %s"
		% (mid[0], mid[1], mid[2], mid[3], mid[4]),
	).replace(
		"SUITE_ROW suwalki stress 30.10 41.00 29.00 6.00 3200 9000",
		"SUITE_ROW suwalki stress %.2f %.2f 29.00 6.00 3200 9000 %.2f %d %s"
		% (stress[0], stress[1], stress[2], stress[3], stress[4]),
	)


def log13(kinds_mid="0/0/0/6/2", kinds_stress="0/1/0/0/1"):
	"""A 13-field suite log (TASK-240): log12 plus the compile kinds c/m/s/draw/spec."""
	lines = []
	for line in log12(mid=(23.03, 33.93, 5.0, 2, 8), stress=(30.10, 41.00, 8.0, 3, 2)).splitlines():
		if line.startswith("SUITE_ROW suwalki mid"):
			line += " " + kinds_mid
		elif line.startswith("SUITE_ROW suwalki stress"):
			line += " " + kinds_stress
		lines.append(line)
	return "\n".join(lines) + "\n"


class CompileKindsTest(unittest.TestCase):
	def test_a_13_field_row_has_the_kinds(self):
		rows = perf_history.parse_log(log13())["rows"]
		self.assertEqual(rows[0]["compiles"], 8)
		self.assertEqual(rows[0]["compile_kinds"], "0/0/0/6/2")
		self.assertEqual(rows[1]["compile_kinds"], "0/1/0/0/1")

	def test_old_rows_have_no_kinds(self):
		self.assertIsNone(perf_history.parse_log(LOG)["rows"][0]["compile_kinds"])
		self.assertIsNone(perf_history.parse_log(log12())["rows"][0]["compile_kinds"])

	def test_n_a_kinds(self):
		self.assertIsNone(perf_history.parse_log(log13(kinds_mid="n/a"))["rows"][0]["compile_kinds"])

	def test_bad_kinds_fail(self):
		for bad in ("1/2/3", "a/0/0/0/0", "1/2/3/4/5/6", "-1/0/0/0/0"):
			with self.assertRaises(ValueError, msg=bad):
				perf_history.parse_log(log13(kinds_mid=bad))

	def test_the_table_shows_the_kinds(self):
		table = perf_history.format_table(perf_history.parse_log(log13()))
		self.assertIn("c/m/s/draw/spec", table)
		self.assertIn("0/0/0/6/2", table)
		self.assertIn("n/a", perf_history.format_table(perf_history.parse_log(log12())))

	def test_unusable_compiles_clear_the_kinds(self):
		run = perf_history.parse_log(log13(kinds_mid="0/0/0/0/0", kinds_stress="0/0/0/0/0"))
		for row in run["rows"]:
			row["compiles"] = 0
		run["mode"] = "cold"
		perf_history.mark_unusable_compiles(run)
		self.assertTrue(all(row["compile_kinds"] is None for row in run["rows"]))

	def test_non_blocking_kinds_are_not_gated(self):
		with tempfile.TemporaryDirectory() as tmp:
			path = Path(tmp) / "history.csv"
			perf_history.append_history(path, perf_history.parse_log(log13()), "old", "2026-12-01")
			new = perf_history.parse_log(log13(kinds_mid="0/0/0/0/8"))
			flags = [f for _r, _o, f, _t in perf_history.compare(new, perf_history.history_rows(path))]
			self.assertEqual(flags, [False, False])


class BlockingCompileGateTest(unittest.TestCase):
	"""TASK-240b: a warm run with a blocking (DRAW) compile in any view fails --compare."""

	def setUp(self):
		self.dir = tempfile.TemporaryDirectory()
		self.path = Path(self.dir.name) / "history.csv"

	def tearDown(self):
		self.dir.cleanup()

	def _compare(self, new_log, old_log=None, mode=None):
		if old_log is not None:
			perf_history.append_history(self.path, perf_history.parse_log(old_log), "old", "2026-12-01")
		new = perf_history.parse_log(new_log)
		new["mode"] = mode
		return perf_history.compare(new, perf_history.history_rows(self.path))

	def test_blocking_compiles_of_a_row(self):
		rows = perf_history.parse_log(log13(kinds_mid="0/0/6/9/10"))["rows"]
		self.assertEqual(perf_history.blocking_compiles(rows[0]), 9)
		self.assertEqual(perf_history.blocking_compiles(rows[1]), 0)
		self.assertIsNone(perf_history.blocking_compiles(perf_history.parse_log(log12())["rows"][0]))

	def test_a_draw_compile_is_flagged_against_an_equal_old_row(self):
		same = log13(kinds_mid="0/0/0/1/1", kinds_stress="0/0/0/0/0")
		result = self._compare(same, old_log=same)
		self.assertEqual([flagged for _r, _o, flagged, _t in result], [True, False])
		self.assertIn("BLOCKING compiles 1 (DRAW)", result[0][3])

	def test_a_draw_compile_is_flagged_without_an_earlier_row(self):
		result = self._compare(log13(kinds_mid="0/0/0/2/0", kinds_stress="0/0/0/0/0"))
		self.assertIsNone(result[0][1])
		self.assertEqual([flagged for _r, _o, flagged, _t in result], [True, False])

	def test_only_specialization_compiles_pass_and_are_reported(self):
		old = log13(kinds_mid="0/0/0/0/0", kinds_stress="0/0/0/0/0").replace(" 8 0/0/0/0/0", " 0 0/0/0/0/0")
		new = log13(kinds_mid="0/0/0/0/8", kinds_stress="0/0/3/0/0")
		result = self._compare(new, old_log=old)
		self.assertEqual([flagged for _r, _o, flagged, _t in result], [False, False])
		self.assertIn("compiles +8", result[0][3])

	def test_a_cold_run_is_not_gated_on_draw_compiles(self):
		result = self._compare(log13(kinds_mid="0/0/0/40/40", kinds_stress="0/0/0/5/5"), mode="cold")
		self.assertEqual([flagged for _r, _o, flagged, _t in result], [False, False])

	def test_an_old_row_without_kinds_keeps_the_relative_rule(self):
		self.assertEqual(
			[f for _r, _o, f, _t in self._compare(log12(mid=(23.03, 33.93, 5.0, 2, 2)), old_log=log12())],
			[True, False],
		)
		self.assertEqual([f for _r, _o, f, _t in self._compare(log12())], [False, False])

	def test_old_history_rows_without_kinds_still_compare(self):
		self.path.write_text(OLD_HEADER + "\n" + OLD_ROW % "" + "\n")
		result = self._compare(log13(kinds_mid="0/0/0/0/2", kinds_stress="0/0/0/0/0"))
		self.assertIsNotNone(result[0][1])
		self.assertFalse(result[0][2])


class WholeViewRowTest(unittest.TestCase):
	def test_a_12_field_row_is_read(self):
		run = perf_history.parse_log(log12())
		row = run["rows"][0]
		self.assertEqual((row["hitch_ms"], row["hitches"], row["compiles"]), (5.0, 2, 1))

	def test_an_old_9_field_row_has_blank_new_values(self):
		row = perf_history.parse_log(LOG)["rows"][0]
		self.assertEqual((row["hitch_ms"], row["hitches"], row["compiles"]), (None, None, None))

	def test_na_compiles(self):
		row = perf_history.parse_log(log12(mid=(1, 1, 5.0, 2, "n/a")))["rows"][0]
		self.assertIsNone(row["compiles"])

	def test_10_and_11_fields_and_bad_numbers_fail(self):
		base = "SUITE_ROW suwalki mid 1.0 2.0 3.0 4.0 5 6"
		for extra in (" 7.0", " 7.0 1", " 7.0 x 1", " 7.0 1 y"):
			with self.assertRaises(ValueError, msg=extra):
				perf_history.parse_log(base + extra)

	def test_the_mode_line(self):
		self.assertEqual(perf_history.parse_log("SUITE_INFO mode cold")["mode"], "cold")
		self.assertIsNone(perf_history.parse_log(LOG)["mode"])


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


OLD_HEADER = ",".join(perf_history.COLUMNS[:14])
OLD_ROW = "2026-11-30,7b6bf9a,AMD - Radeon RX 580 Series,1920x1061,HIGH,suwalki,mid,%s,23.00,33.00,22.00,3.00,1711,7651"


class GateTest(unittest.TestCase):
	def setUp(self):
		self.dir = tempfile.TemporaryDirectory()
		self.path = Path(self.dir.name) / "history.csv"

	def tearDown(self):
		self.dir.cleanup()

	def _flags(self, old_log, new_log, old_mode=None, new_mode=None):
		old = perf_history.parse_log(old_log)
		old["mode"] = old_mode
		perf_history.append_history(self.path, old, "old", "2026-12-01")
		new = perf_history.parse_log(new_log)
		new["mode"] = new_mode
		history = perf_history.history_rows(self.path)
		return [flagged for _r, _o, flagged, _t in perf_history.compare(new, history)]

	def test_compiles_rise_is_flagged(self):
		self.assertEqual(self._flags(log12(mid=(23, 33, 5, 0, 1)), log12(mid=(23, 33, 5, 0, 2)))[0], True)

	def test_equal_or_fewer_compiles_are_fine(self):
		self.assertFalse(self._flags(log12(mid=(23, 33, 5, 0, 1)), log12(mid=(23, 33, 5, 0, 1)))[0])
		self.assertFalse(self._flags(log12(mid=(23, 33, 5, 0, 3)), log12(mid=(23, 33, 5, 0, 0)))[0])

	def test_hitch_rule(self):
		for old, new, expected in ((9, 12, True), (6, 9, False), (35, 40, False), (70, 100, True)):
			flags = self._flags(log12(mid=(23, 33, old, 0, 0)), log12(mid=(23, 33, new, 0, 0)))
			self.assertEqual(flags[0], expected, "%s -> %s" % (old, new))
			self.path.unlink()

	def test_an_identical_view_is_not_flagged(self):
		flags = self._flags(log12(), log12())
		self.assertEqual(flags, [False, False])

	def test_a_blank_old_value_is_never_gated(self):
		flags = self._flags(LOG, log12(mid=(23.03, 33.93, 90.0, 9, 50)))
		self.assertEqual(flags, [False, False])

	def test_no_compiles_gate_when_n_a(self):
		flags = self._flags(log12(mid=(23, 33, 5, 0, 1)), log12(mid=(23, 33, 5, 0, "n/a")))
		self.assertFalse(flags[0])

	def test_another_mode_is_never_matched(self):
		new = log12(mid=(23, 33, 500, 9, 9))
		for old_mode, new_mode in (("warm", "cold"), ("cold", "warm")):
			if self.path.exists():
				self.path.unlink()
			history_log = log12(mid=(23, 33, 5, 0, 0))
			old = perf_history.parse_log(history_log)
			old["mode"] = old_mode
			perf_history.append_history(self.path, old, "old", "2026-12-01")
			cmp = perf_history.parse_log(new)
			cmp["mode"] = new_mode
			for _row, matched, flagged, _text in perf_history.compare(cmp, perf_history.history_rows(self.path)):
				self.assertIsNone(matched)
				self.assertFalse(flagged)

	def test_an_old_row_without_mode_matches_warm_only(self):
		run = perf_history.parse_log(LOG)
		run["rows"][0]["view_hash"] = "abcd1234"
		run["rows"][1]["view_hash"] = "abcd1235"
		self.path.write_text(OLD_HEADER + "\n" + OLD_ROW % "abcd1234" + "\n")
		history = perf_history.history_rows(self.path)
		matched = [old for _r, old, _f, _t in perf_history.compare(run, history)]
		self.assertIsNotNone(matched[0])
		run["mode"] = "cold"
		matched = [old for _r, old, _f, _t in perf_history.compare(run, history)]
		self.assertIsNone(matched[0])

	def test_migration_of_an_old_file(self):
		rows = "\n".join(OLD_ROW % ("h%d" % i) for i in range(6))
		self.path.write_text(OLD_HEADER + "\n" + rows + "\n")
		run = perf_history.parse_log(log12())
		run["mode"] = "cold"
		for row in run["rows"]:
			row["view_hash"] = "new"
		perf_history.append_history(self.path, run, "abc", "2026-12-03")
		self.assertEqual(self.path.read_text().splitlines()[0], ",".join(perf_history.COLUMNS))
		history = perf_history.history_rows(self.path)
		self.assertEqual(len(history), 8)
		self.assertEqual(history[0]["hitch_ms"], "")
		self.assertEqual(history[0]["mode"], "")
		self.assertEqual(history[6]["mode"], "cold")
		self.assertEqual(history[6]["compiles"], "1")

	def test_columns_end_with_the_new_ones(self):
		self.assertEqual(
			perf_history.COLUMNS[-6:], ["hitch_ms", "hitches", "compiles", "mode", "compile_kinds", "p95_ms"]
		)
		self.assertEqual(len(perf_history.COLUMNS), 20)

	def test_a_file_without_compile_kinds_still_reads_and_migrates(self):
		header18 = ",".join(perf_history.COLUMNS[:18])
		row18 = OLD_ROW % "h0" + ",5.0,0,8,warm"
		self.path.write_text(header18 + "\n" + row18 + "\n")
		history = perf_history.history_rows(self.path)
		self.assertEqual(history[0]["compiles"], "8")
		self.assertIsNone(history[0].get("compile_kinds"))
		run = perf_history.parse_log(log13())
		for row in run["rows"]:
			row["view_hash"] = "new"
		perf_history.append_history(self.path, run, "abc", "2026-12-22")
		history = perf_history.history_rows(self.path)
		self.assertEqual(len(history), 3)
		self.assertEqual(history[0]["compile_kinds"], "")
		self.assertEqual(history[0]["compiles"], "8")
		self.assertEqual(history[1]["compile_kinds"], "0/0/0/6/2")


class UnusableCompilesTest(unittest.TestCase):
	def test_a_cold_run_with_zero_compiles_everywhere_is_na(self):
		run = perf_history.parse_log(log12(mid=(1, 1, 5, 0, 0), stress=(1, 1, 5, 0, 0)))
		run["mode"] = "cold"
		perf_history.mark_unusable_compiles(run)
		self.assertTrue(all(row["compiles"] is None for row in run["rows"]))
		self.assertIn("n/a", run["notes"][-1])
		self.assertIn("n/a", perf_history.format_table(run))

	def test_a_warm_run_with_zero_compiles_is_real(self):
		run = perf_history.parse_log(log12(mid=(1, 1, 5, 0, 0), stress=(1, 1, 5, 0, 0)))
		perf_history.mark_unusable_compiles(run)
		self.assertEqual(run["rows"][0]["compiles"], 0)

	def test_one_na_makes_the_run_na(self):
		run = perf_history.parse_log(log12(mid=(1, 1, 5, 0, "n/a")))
		perf_history.mark_unusable_compiles(run)
		self.assertTrue(all(row["compiles"] is None for row in run["rows"]))

	def test_the_table_has_the_new_columns_and_the_mode(self):
		run = perf_history.parse_log(log12())
		run["mode"] = "cold"
		table = perf_history.format_table(run)
		for text in ("hitch ms", "hitches", "compiles", "mode cold"):
			self.assertIn(text, table)


VIEWS = """{"groups": [{"name": "suwalki", "scenario": "suwalki_battle",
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


class ModeReportTest(ReportTest):
	def test_a_run_mixing_modes_is_not_recorded(self):
		head = LOG.split("SUITE_ROW suwalki stress")[0] + "SUITE_INFO mode warm\n"
		tail = "SUITE_ROW suwalki stress 30.10 41.00 29.00 6.00 3200 9000\nSUITE_INFO mode cold\n"
		self.assertEqual(self._main([head, tail], "--record"), 1)
		self.assertFalse(self.history.exists())

	def test_the_mode_flag_is_recorded_on_every_row(self):
		self.assertEqual(self._main([LOG], "--record", "--mode", "cold"), 0)
		self.assertEqual({row["mode"] for row in perf_history.history_rows(self.history)}, {"cold"})

	def test_the_default_mode_is_warm(self):
		self.assertEqual(self._main([LOG], "--record"), 0)
		self.assertEqual({row["mode"] for row in perf_history.history_rows(self.history)}, {"warm"})

	def test_compare_gate_exits_3_on_a_compile_rise(self):
		self.assertEqual(self._main([log12()], "--record"), 0)
		self.assertEqual(self._main([log12(mid=(23.03, 33.93, 5.0, 2, 2))], "--compare"), 3)
		self.assertEqual(self._main([log12()], "--compare"), 0)

	def test_compare_exits_3_on_a_warm_blocking_compile_only(self):
		clean = log13(kinds_mid="0/0/0/0/8", kinds_stress="0/0/0/0/2")
		self.assertEqual(self._main([clean], "--record"), 0)
		self.assertEqual(self._main([clean], "--compare"), 0)
		blocked = log13(kinds_mid="0/0/0/1/7", kinds_stress="0/0/0/0/2")
		self.assertEqual(self._main([blocked], "--compare"), 3)
		self.assertEqual(self._main([blocked]), 0)  # the gate belongs to --compare
		self.assertEqual(self._main([blocked], "--compare", "--mode", "cold"), 0)


BUDGET_VIEWS = """{"budget_ms": 16.6, "groups": [{"name": "suwalki", "scenario": "suwalki_battle",
	"views": [{"name": "mid", "focus": [28.0, 1.72, 180.0, 0.6]},
	{"name": "stress", "focus": [1, 2, 3, 4], "budget_ms": 40.0}]}]}"""
# mid at 23.03 ms is over the 16.6 ms budget, stress at 30.10 ms is under its own 40 ms.
FAST_LOG = LOG.replace("23.03 33.93", "15.00 16.00")
OTHER_DEVICE_LOG = LOG.replace("AMD - Radeon RX 580 Series", "NVIDIA GeForce RTX 4090")


class NearLayersTest(unittest.TestCase):
	"""tools/perf.sh never records or compares a run with the near layers forced off (TASK-328)."""

	def test_record_and_compare_are_refused(self):
		script = Path(__file__).with_name("perf.sh")
		for option in ("--record", "--compare"):
			run = subprocess.run(
				["bash", str(script), "--suite", option],
				env={**os.environ, "SCREENSHOT_NEAR": "0"},
				capture_output=True,
				text=True,
				timeout=20,
			)
			self.assertEqual(run.returncode, 2, run.stderr)
			self.assertIn("SCREENSHOT_NEAR", run.stderr)


class BudgetTest(unittest.TestCase):
	def test_top_level_budget_and_per_view_override(self):
		budgets = perf_history.view_budgets(BUDGET_VIEWS)
		self.assertEqual(budgets[("suwalki", "mid")], 16.6)
		self.assertEqual(budgets[("suwalki", "stress")], 40.0)

	def test_no_budget_in_the_file_means_no_check(self):
		self.assertEqual(perf_history.view_budgets(VIEWS), {})

	def test_the_budget_override_does_not_change_the_view_hash(self):
		plain = perf_history.view_hashes(BUDGET_VIEWS.replace(', "budget_ms": 40.0', ""))
		self.assertEqual(perf_history.view_hashes(BUDGET_VIEWS), plain)

	def test_over_budget_rows(self):
		run = perf_history.parse_log(LOG)
		over = perf_history.over_budget(run, perf_history.view_budgets(BUDGET_VIEWS))
		self.assertEqual([(row["view"], budget) for row, budget in over], [("mid", 16.6)])

	def test_a_view_exactly_at_its_budget_passes(self):
		run = perf_history.parse_log(LOG.replace("23.03 33.93", "16.60 33.93"))
		self.assertEqual(perf_history.over_budget(run, perf_history.view_budgets(BUDGET_VIEWS)), [])

	def test_the_gate_applies_to_the_recorded_device_and_quality(self):
		history = [{"device": "AMD - Radeon RX 580 Series", "quality": "HIGH"}]
		self.assertTrue(perf_history.budget_gated(perf_history.parse_log(LOG), history))
		self.assertFalse(perf_history.budget_gated(perf_history.parse_log(OTHER_DEVICE_LOG), history))
		low = perf_history.parse_log(LOG.replace("Graphics quality: HIGH", "Graphics quality: LOW"))
		self.assertFalse(perf_history.budget_gated(low, history))
		self.assertFalse(perf_history.budget_gated(perf_history.parse_log(LOG), []))


class BudgetReportTest(unittest.TestCase):
	setUp = ReportTest.setUp
	tearDown = ReportTest.tearDown
	_main = ReportTest._main

	def _use_budget_views(self, text=BUDGET_VIEWS):
		(self.base / "views.json").write_text(text)

	def _record_baseline(self):
		# The same numbers recorded without the 16.6 ms budget: no relative regression, only the budget.
		self._use_budget_views(BUDGET_VIEWS.replace('"budget_ms": 16.6, ', ""))
		self.assertEqual(self._main([LOG], "--record"), 0)
		self._use_budget_views()

	def _output(self, logs, *extra):
		out = io.StringIO()
		with contextlib.redirect_stdout(out):
			status = self._main(logs, *extra)
		return status, out.getvalue()

	def test_compare_exits_3_over_budget_and_names_the_view(self):
		self._record_baseline()
		status, out = self._output([LOG], "--compare")
		self.assertEqual(status, 3)
		self.assertIn("OVER BUDGET suwalki/mid: avg 23.03 ms > budget 16.60 ms", out)
		self.assertNotIn("suwalki/stress: avg", out)

	def test_a_plain_suite_run_exits_3_over_budget(self):
		self._record_baseline()
		status, out = self._output([LOG])
		self.assertEqual(status, 3)
		self.assertIn("OVER BUDGET suwalki/mid", out)

	def test_under_budget_exits_0(self):
		self._record_baseline()
		self.assertEqual(self._output([FAST_LOG], "--compare")[0], 0)
		self.assertEqual(self._output([FAST_LOG])[0], 0)

	def test_another_device_only_warns(self):
		self._record_baseline()
		status, out = self._output([OTHER_DEVICE_LOG], "--compare")
		self.assertEqual(status, 0)
		self.assertIn("WARNING over budget (not gated", out)
		self.assertIn("suwalki/mid: avg 23.03 ms > budget 16.60 ms", out)

	def test_an_empty_history_only_warns(self):
		self._use_budget_views()
		status, out = self._output([LOG])
		self.assertEqual(status, 0)
		self.assertIn("WARNING over budget (not gated", out)

	def test_an_over_budget_run_is_still_recorded(self):
		self._record_baseline()
		self.assertEqual(self._main([LOG], "--record"), 3)
		self.assertEqual(len(perf_history.history_rows(self.history)), 4)


def log14(p95_mid="20.00", p95_stress="35.00", quality="FULL/fsr2_quality"):
	"""A 14-field suite log (TASK-317b): log13 plus p95."""
	text = log13(kinds_mid="0/0/0/0/0", kinds_stress="0/0/0/0/0")
	lines = []
	for line in text.splitlines():
		if line.startswith("SUITE_ROW suwalki mid"):
			line += " " + p95_mid
		elif line.startswith("SUITE_ROW suwalki stress"):
			line += " " + p95_stress
		lines.append(line)
	return "\n".join(lines).replace("quality: HIGH", "quality: " + quality) + "\n"


QUALITY_VIEWS = BUDGET_VIEWS.replace(
	'"budget_ms": 16.6, ', '"budget_ms": 16.6, "qualities": {"FULL": {"budget_ms": 31, "p95_ms": 33.3}}, ', 1
)


class QualityLevelTest(unittest.TestCase):
	setUp = ReportTest.setUp
	tearDown = ReportTest.tearDown
	_main = ReportTest._main
	_output = BudgetReportTest._output

	def test_p95_is_read_and_shown(self):
		run = perf_history.parse_log(log14())
		self.assertEqual([row["p95_ms"] for row in run["rows"]], [20.0, 35.0])
		self.assertIn("p95 ms", perf_history.format_table(run))
		self.assertIsNone(perf_history.parse_log(log13())["rows"][0]["p95_ms"])

	def test_a_level_has_its_own_budget(self):
		full = perf_history.view_budgets(QUALITY_VIEWS, "FULL/fsr2_quality")
		self.assertEqual(full, {("suwalki", "mid"): 31.0, ("suwalki", "stress"): 31.0})
		self.assertEqual(perf_history.view_budgets(QUALITY_VIEWS, "HIGH/fsr2_quality")[("suwalki", "mid")], 16.6)

	def test_over_p95_exits_3_once_recorded(self):
		(self.base / "views.json").write_text(QUALITY_VIEWS)
		self.assertEqual(self._output([log14()], "--record")[0], 0)
		status, out = self._output([log14()], "--compare")
		self.assertEqual(status, 3)
		self.assertIn("OVER BUDGET suwalki/stress: p95 35.00 ms > budget 33.30 ms", out)
		self.assertNotIn("suwalki/mid:", out)

	def test_a_missed_target_is_only_reported(self):
		(self.base / "views.json").write_text(QUALITY_VIEWS.replace('"p95_ms": 33.3', '"target_ms": 1'))
		self.assertEqual(self._output([log14()], "--record")[0], 0)
		status, out = self._output([log14()], "--compare")
		self.assertEqual(status, 0)
		self.assertIn("Above the target of 1.0 ms", out)
		self.assertIn("  suwalki/mid: avg", out)

	def test_a_level_without_a_p95_limit_passes(self):
		run = perf_history.parse_log(log14(quality="HIGH"))
		self.assertEqual(perf_history.over_p95(run, None), [])

	def test_an_old_history_row_without_p95_still_compares(self):
		path = self.base / "old.csv"
		perf_history.append_history(path, perf_history.parse_log(log13()), "old", "2026-12-01")
		new = perf_history.parse_log(log14(quality="HIGH"))
		compared = perf_history.compare(new, perf_history.history_rows(path))
		self.assertTrue(all(old is not None for _row, old, _flagged, _text in compared))


class ViewsFileTest(unittest.TestCase):
	def test_groups_text_lists_every_group(self):
		lines = perf_history.groups_text().splitlines()
		self.assertEqual(lines[0], "suwalki|suwalki_battle")
		self.assertIn("suwalki_town|contact_battle", lines)
		self.assertIn("rural_hex||38:34", lines)

	def test_the_terrain_hex_belongs_to_the_view_hash(self):
		text = '{"groups": [{"name": "g", %s "views": [{"name": "v"}]}]}'
		hashes = [
			perf_history.view_hashes(text % part)[("g", "v")]
			for part in ("", '"terrain": "38:34",', '"terrain": "1:2",')
		]
		self.assertEqual(len(set(hashes)), 3)

	def test_the_near_layers_belong_to_every_view_hash(self):
		text = '{%s "groups": [{"name": "g", "views": [{"name": "v"}]}]}'
		without = perf_history.view_hashes(text % "")
		self.assertNotEqual(perf_history.view_hashes(text % '"near_layers": true,'), without)
		self.assertEqual(perf_history.view_hashes(text % '"near_layers": false,'), without)

	def test_the_views_file_has_a_budget_of_16_6_ms(self):
		budgets = perf_history.view_budgets(perf_history.VIEWS_PATH.read_text())
		self.assertEqual(budgets[("suwalki", "in_forest")], 16.6)

	def test_the_limits_of_adr_0056(self):
		text = perf_history.VIEWS_PATH.read_text()
		view = ("model_scene", "scene_lake_200")
		self.assertEqual(perf_history.view_budgets(text, "HIGH/fsr2_quality")[view], 22.2)
		self.assertEqual(perf_history.view_budgets(text, "PERFORMANCE/fsr2_quality")[view], 16.6)
		data = perf_history.json.loads(text)
		self.assertEqual(perf_history.quality_settings(data, "HIGH/x")["target_ms"], 16.6)


if __name__ == "__main__":
	unittest.main()
