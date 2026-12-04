#!/usr/bin/env python3
"""Writes tests/shard_weights.json (ms per test file, balances the parallel shards of tools/test.sh) and
tests/slow_tests.txt (tests of 8 s or more, skipped by `tools/test.sh --fast`) from TEST_TIMES logs.

Usage: TEST_TIMES=1 tools/test.sh --verbose >/dev/null; tools/shard_weights.py   (reads .test.log by default)
       tools/shard_weights.py log1 log2 ...   (several logs, e.g. one per shard)
       tools/shard_weights.py --update [log ...]   (merge instead of rewrite; tools/check.sh runs it after every
           green run, so the files never go stale: new and much changed files get their weight, new tests of
           8 s or more join slow_tests.txt, listed ones measured under 4 s leave it, entries of deleted
           files / tests go; tests the log does not
           contain - the slow ones a --fast run skips - keep their entries)
"""
import json
import os
import re
import sys
from collections import defaultdict

SLOW_MS = 8000  # tests at least this slow are skipped by `tools/test.sh --fast` / `tools/check.sh`
WEIGHTS = "tests/shard_weights.json"
SLOW = "tests/slow_tests.txt"
TEST_DIRS = ["tests/unit", "tests/integration"]
# --update leaves a measured weight alone unless it is off by more than this share and this many ms
# (timing noise would otherwise rewrite the file on every run).
DRIFT_SHARE = 0.5
DRIFT_MS = 1000
# --update takes a listed slow test off the list once it measures under this (half the limit, so a
# test near the limit doesn't flip between the lists).
FAST_AGAIN_MS = SLOW_MS // 2
TIME_RE = re.compile(r"\s+TIME (\d+) ((test_\w+\.gd):(\w+))")


def parse(lines, slow_listed=frozenset()):
    """(all, fast, slow, seen) from TIME lines: ms per file with every test, ms per file without the
    slow ones (listed or measured), the labels of tests of SLOW_MS or more, label -> ms measured."""
    weights = defaultdict(int)
    fast_weights = defaultdict(int)
    slow = set()
    seen = {}
    for line in lines:
        m = TIME_RE.match(line)
        if not m:
            continue
        ms, label, file, method = int(m.group(1)), m.group(2), m.group(3), m.group(4)
        seen[label] = ms
        weights[file] += ms
        fast_weights[file] += 0  # every measured file gets a fast column, even an all-slow one
        if method != "before_all" and (ms >= SLOW_MS or label in slow_listed):
            if ms >= SLOW_MS:
                slow.add(label)
        else:
            fast_weights[file] += ms
    return dict(weights), dict(fast_weights), slow, seen


def _drifted(old, new):
    return abs(new - old) > max(DRIFT_MS, old * DRIFT_SHARE)


def merge(old_weights, old_slow, measured, test_exists, file_exists):
    """The new (weights, slow list) and a list of change notes. `measured` is parse()'s result,
    test_exists(label) / file_exists(file) tell which old entries still name real tests."""
    weights_all, weights_fast, new_slow, seen = measured
    notes = []
    slow = {label for label in old_slow if test_exists(label)}
    for label in sorted(old_slow - slow):
        notes.append(f"slow list: dropped {label} (no such test)")
    for label in sorted(new_slow - slow):
        notes.append(f"slow list: added {label}")
    slow |= new_slow
    for label in sorted(slow):
        if seen.get(label, SLOW_MS) < FAST_AGAIN_MS:
            slow.discard(label)
            notes.append(f"slow list: removed {label} ({seen[label]} ms)")
            # Its time belongs in the fast column again.
            file = label.split(":", 1)[0]
            weights_fast[file] = weights_fast.get(file, 0) + seen[label]
    weights = {f: list(pair) for f, pair in old_weights.items() if file_exists(f)}
    for f in sorted(set(old_weights) - set(weights)):
        notes.append(f"weights: dropped {f} (no such file)")
    for f, measured_all in weights_all.items():
        fast = weights_fast.get(f, measured_all)
        old = weights.get(f)
        # Slow tests of the file this log did not run keep their old share of the full weight.
        unrun = any(label.startswith(f + ":") and label not in seen for label in slow)
        full = measured_all
        if unrun and old is not None:
            full += max(old[0] - old[1], 0)
        if old is None:
            notes.append(f"weights: added {f} ({full} / {fast} ms)")
        elif _drifted(old[1], fast) or _drifted(old[0], full):
            notes.append(f"weights: {f} {old[0]} / {old[1]} -> {full} / {fast} ms")
        else:
            continue
        weights[f] = [full, fast]
    return weights, slow, notes


def _test_exists(label):
    file, method = label.split(":", 1)
    for d in TEST_DIRS:
        path = os.path.join(d, file)
        if os.path.exists(path):
            with open(path, errors="replace") as f:
                return re.search(rf"^func {re.escape(method)}\(", f.read(), re.M) is not None
    return False


def _file_exists(file):
    return any(os.path.exists(os.path.join(d, file)) for d in TEST_DIRS)


def _write(weights, slow):
    with open(WEIGHTS, "w") as f:
        json.dump({k: weights[k] for k in sorted(weights)}, f, indent=0)
        f.write("\n")
    with open(SLOW, "w") as f:
        f.write("".join(label + "\n" for label in sorted(slow)))


def main(argv):
    update = "--update" in argv
    paths = [a for a in argv if a != "--update"] or [".test.log"]
    lines = []
    for path in paths:
        with open(path, errors="replace") as f:
            lines.extend(f)
    if not update:
        weights_all, weights_fast, slow, _ = parse(lines)
        if not weights_all:
            sys.exit("no TIME lines found - run the tests with TEST_TIMES=1")
        _write({k: [v, weights_fast[k]] for k, v in weights_all.items()}, slow)
        print(f"{len(slow)} slow tests (>= {SLOW_MS // 1000} s) -> {SLOW}")
        print(f"{len(weights_all)} files, {sum(weights_all.values()) / 1000:.0f} s total -> {WEIGHTS}")
        return
    with open(WEIGHTS) as f:
        old_weights = json.load(f)
    with open(SLOW) as f:
        old_slow = {line.strip() for line in f if line.strip()}
    measured = parse(lines, frozenset(old_slow))
    if not measured[0]:
        print("shard weights: no TIME lines, nothing to update")
        return
    weights, slow, notes = merge(old_weights, old_slow, measured, _test_exists, _file_exists)
    if not notes:
        return
    _write(weights, slow)
    added = sum(1 for n in notes if n.startswith("slow list: added"))
    print(f"shard weights: {len(notes)} change(s) written to {WEIGHTS} / {SLOW} - commit them with the task")
    if added:
        print(f"   {added} new test(s) of {SLOW_MS // 1000} s or more now run only with --full (make them lighter):")
    for note in notes:
        if note.startswith("slow list: "):
            print("   " + note)


if __name__ == "__main__":
    main(sys.argv[1:])
