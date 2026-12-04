"""Tests of tools/shard_weights.py's merge (--update, run by tools/check.sh after every green run)."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import shard_weights as sw  # noqa: E402


def _log(*rows):
    return [f"  TIME {ms} {label}\n" for ms, label in rows]


def _merge(old_weights, old_slow, lines, tests=None, files=None):
    measured = sw.parse(lines, frozenset(old_slow))
    return sw.merge(
        old_weights,
        set(old_slow),
        measured,
        (lambda label: True) if tests is None else (lambda label: label in tests),
        (lambda f: True) if files is None else (lambda f: f in files),
    )


class ShardWeightsTest(unittest.TestCase):
    def test_full_rewrite_parse_splits_the_slow_tests_off(self):
        weights, fast, slow, _ = sw.parse(
            _log((50, "test_a.gd:before_all"), (9000, "test_a.gd:test_big"), (20, "test_a.gd:test_small"))
        )
        self.assertEqual(weights, {"test_a.gd": 9070})
        self.assertEqual(fast, {"test_a.gd": 70})
        self.assertEqual(slow, {"test_a.gd:test_big"})

    def test_a_slow_before_all_is_not_a_slow_test(self):
        _, fast, slow, _ = sw.parse(_log((12000, "test_a.gd:before_all")))
        self.assertEqual(slow, set())
        self.assertEqual(fast, {"test_a.gd": 12000})

    def test_new_file_and_new_slow_test_are_added(self):
        weights, slow, notes = _merge(
            {}, set(), _log((9000, "test_a.gd:test_big"), (30, "test_a.gd:test_small"))
        )
        self.assertEqual(weights, {"test_a.gd": [9030, 30]})
        self.assertEqual(slow, {"test_a.gd:test_big"})
        self.assertIn("slow list: added test_a.gd:test_big", notes)

    def test_noise_leaves_the_files_alone(self):
        weights, slow, notes = _merge({"test_a.gd": [1000, 1000]}, set(), _log((1400, "test_a.gd:test_x")))
        self.assertEqual(notes, [])
        self.assertEqual(weights, {"test_a.gd": [1000, 1000]})

    def test_a_large_drift_is_written(self):
        weights, _, notes = _merge({"test_a.gd": [1000, 1000]}, set(), _log((5000, "test_a.gd:test_x")))
        self.assertEqual(weights, {"test_a.gd": [5000, 5000]})
        self.assertEqual(len(notes), 1)

    def test_a_fast_run_keeps_the_unrun_slow_tests_share_and_entry(self):
        # test_big (listed, skipped by --fast) keeps its 20 s in the full column.
        old = {"test_a.gd": [20100, 100]}
        weights, slow, notes = _merge(
            old, {"test_a.gd:test_big"}, _log((4000, "test_a.gd:test_small"))
        )
        self.assertEqual(weights, {"test_a.gd": [24000, 4000]})
        self.assertEqual(slow, {"test_a.gd:test_big"})

    def test_a_listed_slow_test_under_the_limit_stays_out_of_the_fast_column(self):
        weights, slow, _ = _merge({}, {"test_a.gd:test_big"}, _log((7000, "test_a.gd:test_big")))
        self.assertEqual(weights, {"test_a.gd": [7000, 0]})
        self.assertEqual(slow, {"test_a.gd:test_big"})

    def test_a_listed_slow_test_that_got_fast_leaves_the_list(self):
        weights, slow, notes = _merge(
            {"test_a.gd": [60000, 100]},
            {"test_a.gd:test_big"},
            _log((100, "test_a.gd:test_small"), (2000, "test_a.gd:test_big")),
        )
        self.assertEqual(slow, set())
        self.assertEqual(weights, {"test_a.gd": [2100, 2100]})
        self.assertIn("slow list: removed test_a.gd:test_big (2000 ms)", notes)

    def test_a_listed_slow_test_between_half_and_the_limit_stays(self):
        _, slow, _ = _merge({}, {"test_a.gd:test_big"}, _log((5000, "test_a.gd:test_big")))
        self.assertEqual(slow, {"test_a.gd:test_big"})

    def test_deleted_files_and_tests_are_dropped(self):
        weights, slow, notes = _merge(
            {"test_gone.gd": [10, 10], "test_a.gd": [10, 10]},
            {"test_a.gd:test_renamed"},
            [],
            tests=set(),
            files={"test_a.gd"},
        )
        self.assertEqual(weights, {"test_a.gd": [10, 10]})
        self.assertEqual(slow, set())
        self.assertEqual(len(notes), 2)


if __name__ == "__main__":
    unittest.main()
