#!/usr/bin/env python3
"""Reports, records and compares the frame suite of tools/perf.sh --suite (TASK-230, ADR 0036).

  perf_history.py groups                       print "name|scenario|scale_preset" per group
  perf_history.py report LOG... [--record] [--compare] [--commit X] [--history FILE]

LOG is the output of one `tools/screenshot.sh` suite run (SUITE_ROW / SUITE_INFO / SUITE_NOTE lines,
see tools/perf_suite.gd). `report` prints one table row per view; `--record` appends the rows to
docs/perf/history.csv (committed); `--compare` prints the change against the last recorded row of
the same view on the same device, viewport and quality, flags a view that got more than
REGRESSION_MS slower or REGRESSION_DRAWS_PERCENT more draw calls, and exits 3 if any is flagged.
"""

import argparse
import csv
import datetime
import hashlib
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VIEWS_PATH = ROOT / "tools" / "perf_views.json"
HISTORY_PATH = ROOT / "docs" / "perf" / "history.csv"
COLUMNS = [
	"date",
	"commit",
	"device",
	"viewport",
	"quality",
	"group",
	"view",
	"view_hash",
	"avg_ms",
	"max_ms",
	"gpu_ms",
	"cpu_ms",
	"draws",
	"k_tris",
]
# A view whose camera or stress settings change gets a new view_hash, so it is never compared
# with numbers of another camera.
KEY = ("device", "viewport", "quality", "group", "view", "view_hash")
REGRESSION_MS = 0.5
REGRESSION_DRAWS_PERCENT = 10.0


def parse_log(text):
	"""{"device", "quality", "viewport", "rows": [dict], "notes": [str]} of one suite run's output."""
	run = {"device": "unknown", "quality": "unknown", "viewport": "unknown", "rows": [], "notes": []}
	for line in text.splitlines():
		line = line.strip()
		if "Using Device" in line:
			run["device"] = line.split("Using Device", 1)[1].split(":", 1)[-1].strip()
		elif line.startswith("Graphics quality:"):
			run["quality"] = line.split(":", 1)[1].split()[0]
		elif line.startswith("SUITE_INFO viewport "):
			run["viewport"] = line.split()[-1]
		elif line.startswith("SUITE_NOTE "):
			run["notes"].append(line[len("SUITE_NOTE "):])
		elif line.startswith("SUITE_ROW "):
			parts = line.split()
			if len(parts) != 9:
				raise ValueError("bad SUITE_ROW: " + line)
			run["rows"].append(
				{
					"group": parts[1],
					"view": parts[2],
					"avg_ms": float(parts[3]),
					"max_ms": float(parts[4]),
					"gpu_ms": float(parts[5]),
					"cpu_ms": float(parts[6]),
					"draws": int(parts[7]),
					"k_tris": int(parts[8]),
				}
			)
	return run


def view_hashes(views_text):
	"""{(group, view): short hash of the view's definition} of a perf_views.json text."""
	hashes = {}
	for group in json.loads(views_text)["groups"]:
		for view in group["views"]:
			# The map, preset and the view itself; the group's other views do not belong to it.
			definition = json.dumps(
				{
					"scenario": group.get("scenario", ""),
					"scale_preset": group.get("scale_preset", ""),
					"view": view,
				},
				sort_keys=True,
			)
			hashes[(group["name"], view["name"])] = hashlib.sha1(definition.encode()).hexdigest()[:8]
	return hashes


def missing_views(run, hashes):
	"""The (group, view) pairs of the views file that have no row in `run`."""
	present = {(row["group"], row["view"]) for row in run["rows"]}
	return sorted(set(hashes) - present)


def history_rows(path):
	if not Path(path).exists():
		return []
	with open(path, newline="") as handle:
		return list(csv.DictReader(handle))


def append_history(path, run, commit, date):
	path = Path(path)
	path.parent.mkdir(parents=True, exist_ok=True)
	new_file = not path.exists()
	with open(path, "a", newline="") as handle:
		writer = csv.DictWriter(handle, fieldnames=COLUMNS, lineterminator="\n")
		if new_file:
			writer.writeheader()
		for row in run["rows"]:
			writer.writerow(
				{
					"date": date,
					"commit": commit,
					"device": run["device"],
					"viewport": run["viewport"],
					"quality": run["quality"],
					**row,
				}
			)


def _key_of(run, row):
	return (
		run["device"],
		run["viewport"],
		run["quality"],
		row["group"],
		row["view"],
		row.get("view_hash", ""),
	)


def compare(run, history):
	"""[(row, previous row or None, flagged, text)] for every row of `run`."""
	previous = {}
	for old in history:  # the last row of a key wins
		previous[tuple(old[column] for column in KEY)] = old
	result = []
	for row in run["rows"]:
		old = previous.get(_key_of(run, row))
		if old is None:
			result.append((row, None, False, "no earlier row for this device / viewport / quality / view definition"))
			continue
		delta_ms = row["avg_ms"] - float(old["avg_ms"])
		old_draws = int(old["draws"])
		draws_percent = (row["draws"] - old_draws) * 100.0 / old_draws if old_draws else 0.0
		flagged = delta_ms > REGRESSION_MS or draws_percent > REGRESSION_DRAWS_PERCENT
		text = "%+.2f ms (was %.2f, %s), draws %+d (%+.0f %%)" % (
			delta_ms,
			float(old["avg_ms"]),
			old["commit"],
			row["draws"] - old_draws,
			draws_percent,
		)
		result.append((row, old, flagged, text))
	return result


def format_table(run):
	lines = [
		"%s, viewport %s, quality %s" % (run["device"], run["viewport"], run["quality"]),
		"%-15s %-10s %9s %9s %8s %8s %6s %7s"
		% ("group", "view", "avg ms", "max ms", "GPU ms", "CPU ms", "draws", "k tris"),
	]
	for row in run["rows"]:
		lines.append(
			"%-15s %-10s %9.2f %9.2f %8.2f %8.2f %6d %7d"
			% (
				row["group"],
				row["view"],
				row["avg_ms"],
				row["max_ms"],
				row["gpu_ms"],
				row["cpu_ms"],
				row["draws"],
				row["k_tris"],
			)
		)
	for note in run["notes"]:
		lines.append("  " + note)
	return "\n".join(lines)


def git_commit():
	def run(*args):
		return subprocess.run(
			["git", *args], cwd=ROOT, capture_output=True, text=True, check=False
		).stdout.strip()

	short = run("rev-parse", "--short", "HEAD") or "unknown"
	dirty = run("status", "--porcelain", "--untracked-files=no")
	return short + ("+dirty" if dirty else "")


def groups_text():
	data = json.loads(VIEWS_PATH.read_text())
	return "\n".join(
		"%s|%s|%s" % (group["name"], group.get("scenario", ""), group.get("scale_preset", ""))
		for group in data["groups"]
	)


def main(argv):
	parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
	sub = parser.add_subparsers(dest="command", required=True)
	sub.add_parser("groups")
	report = sub.add_parser("report")
	report.add_argument("logs", nargs="+")
	report.add_argument("--record", action="store_true")
	report.add_argument("--compare", action="store_true")
	report.add_argument("--commit", default=None)
	report.add_argument("--history", default=str(HISTORY_PATH))
	report.add_argument("--views", default=str(VIEWS_PATH))
	args = parser.parse_args(argv)
	if args.command == "groups":
		print(groups_text())
		return 0
	run = {"device": None, "quality": None, "viewport": None, "rows": [], "notes": []}
	for log in args.logs:
		part = parse_log(Path(log).read_text(errors="replace"))
		for key in ("device", "quality", "viewport"):
			if run[key] is None:
				run[key] = part[key]
			elif run[key] != part[key]:
				print(
					"perf_history: the groups ran with another %s (%s / %s); not comparable"
					% (key, run[key], part[key]),
					file=sys.stderr,
				)
				return 1
		run["rows"] += part["rows"]
		run["notes"] += part["notes"]
	hashes = view_hashes(Path(args.views).read_text())
	for row in run["rows"]:
		row["view_hash"] = hashes.get((row["group"], row["view"]), "")
	missing = missing_views(run, hashes)
	print(format_table(run))
	if missing:
		print(
			"perf_history: no row for %s (a group failed part-way?) – nothing recorded"
			% ", ".join("%s/%s" % pair for pair in missing),
			file=sys.stderr,
		)
		return 1
	status = 0
	if args.compare:
		print("\nChange against the last recorded run:")
		compared = compare(run, history_rows(args.history))
		for row, _old, flagged, text in compared:
			print("  %s%-15s %-10s %s" % ("REGRESSION " if flagged else "", row["group"], row["view"], text))
			if flagged:
				status = 3
		if all(old is None for _row, old, _flagged, _text in compared):
			print(
				"WARNING: no recorded run matches (device %s, viewport %s, quality %s, views): "
				"nothing was compared" % (run["device"], run["viewport"], run["quality"])
			)
	if args.record:
		commit = args.commit or git_commit()
		append_history(args.history, run, commit, datetime.date.today().isoformat())
		print("\nRecorded %d rows (%s) in %s" % (len(run["rows"]), commit, args.history))
	return status


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
