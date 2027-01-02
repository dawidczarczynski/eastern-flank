#!/usr/bin/env python3
"""Reports, records and compares the frame suite of tools/perf.sh --suite (TASK-230, ADR 0036).

  perf_history.py groups                       print "name|scenario" per group
  perf_history.py report LOG... [--record] [--compare] [--mode warm|cold] [--commit X] [--history FILE]

LOG is the output of one `tools/screenshot.sh` suite run (SUITE_ROW / SUITE_INFO / SUITE_NOTE lines,
see tools/perf_suite.gd). `report` prints one table row per view; `--record` appends the rows to
docs/perf/history.csv (committed); `--compare` prints the change against the last recorded row of
the same view on the same device, viewport, quality, mode and view definition, flags a view that got
more than REGRESSION_MS slower or REGRESSION_DRAWS_PERCENT more draw calls (TASK-230), or that got
one more pipeline compile or a worse worst frame (`hitch_ms` over HITCH_MIN_MS and more than
HITCH_WORSE_PERCENT worse; TASK-239), and exits 3 if any is flagged. `--mode cold` (tools/perf.sh
--cold) marks a run whose pipelines were all compiled afresh; the default is `warm`, and an old
history row without a `mode` counts as warm. Per view the whole-view metrics are `hitch_ms` (worst
frame incl. the settle frames), `hitches` (frames over the threshold of perf_views.json) and
`compiles` (pipeline compilations since the view began; `n/a` / blank when the counters are
unusable: not exposed, or a cold run with zero compiles everywhere). A blank old value is never
gated against. `compile_kinds` (TASK-240) splits the compiles into the five monitors as
"canvas/mesh/surface/draw/specialization" (a 13th SUITE_ROW field; older 9- and 12-field rows and
older history files without the column read as blank): only DRAW compiles block a frame in Godot
4.4+, SPECIALIZATION ones compile in the background.

Blocking-compile gate (TASK-240b): in a warm run, `--compare` flags every view whose kinds show one
or more DRAW compiles (the kind that blocks a frame; the map layers and effects are warmed behind
the loading screen, so a warm run should have none) and exits 3. SPECIALIZATION, SURFACE, MESH and
CANVAS compiles are only reported: for a row with kinds the relative "one more compile" rule of
TASK-239 is replaced by this absolute one in warm runs. A row without kinds (an older log) keeps the
relative rule; `--mode cold` runs are never gated on DRAW compiles (everything compiles there).

Absolute budget (TASK-248): `budget_ms` at the top of perf_views.json (16.6 ms = 60 FPS) and an
optional per-view `budget_ms` override. Every `report` (a plain --suite run as well as --compare)
prints `OVER BUDGET group/view: avg X ms > budget Y ms` for each view whose avg exceeds its budget
and exits 3 – when the run's device and quality appear in the history (the device the suite is
recorded on). On another device, or with an empty history, the same lines are a warning only. A
file without a top-level `budget_ms` has no absolute check; a view's `budget_ms` is not part of its
view_hash.

Quality levels (TASK-317b): `qualities` of perf_views.json replaces `budget_ms` for one level (the
first part of the run's quality, "HIGH" of "HIGH/fsr2_quality") and may add `p95_ms`, a limit on
the frame time 95 % of the sampled frames stay under (a 14th SUITE_ROW field, history column
`p95_ms`; blank in older rows); both are checked and gated the same way. `target_ms` (ADR 0056) is a
wish: a view above it is listed, the exit code stays.

Names (TASK-344): HIGH is the look that was called ULTRA, its earlier rows are renamed in the
history; OLD_HIGH are the rows of the look removed then, never compared with.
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
	"hitch_ms",
	"hitches",
	"compiles",
	"mode",
	"compile_kinds",
	"p95_ms",
]
# A view whose camera or stress settings change gets a new view_hash, so it is never compared
# with numbers of another camera; a cold run is never compared with a warm one.
KEY = ("device", "viewport", "quality", "mode", "group", "view", "view_hash")
MODES = ("warm", "cold")
REGRESSION_MS = 0.5
REGRESSION_DRAWS_PERCENT = 10.0
HITCH_MIN_MS = 10.0
HITCH_WORSE_PERCENT = 20.0


def parse_log(text):
	"""{"device", "quality", "viewport", "rows": [dict], "notes": [str]} of one suite run's output."""
	run = {
		"device": "unknown",
		"quality": "unknown",
		"viewport": "unknown",
		"mode": None,
		"rows": [],
		"notes": [],
	}
	for line in text.splitlines():
		line = line.strip()
		if "Using Device" in line:
			run["device"] = line.split("Using Device", 1)[1].split(":", 1)[-1].strip()
		elif line.startswith("Graphics quality:"):
			run["quality"] = line.split(":", 1)[1].split()[0]
		elif line.startswith("SUITE_INFO viewport "):
			run["viewport"] = line.split()[-1]
		elif line.startswith("SUITE_INFO mode "):
			run["mode"] = line.split()[-1]
		elif line.startswith("SUITE_NOTE "):
			run["notes"].append(line[len("SUITE_NOTE "):])
		elif line.startswith("SUITE_ROW "):
			parts = line.split()
			if len(parts) not in (9, 12, 13, 14):
				raise ValueError("bad SUITE_ROW: " + line)
			new = {
				"hitch_ms": None,
				"hitches": None,
				"compiles": None,
				"compile_kinds": None,
				"p95_ms": None,
			}
			if len(parts) >= 12:
				new = {
					"hitch_ms": float(parts[9]),
					"hitches": int(parts[10]),
					"compiles": None if parts[11] == "n/a" else int(parts[11]),
					"compile_kinds": _kinds(parts[12]) if len(parts) >= 13 else None,
					"p95_ms": float(parts[13]) if len(parts) == 14 else None,
				}
			run["rows"].append(
				{
					**new,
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


KIND_NAMES = ("canvas", "mesh", "surface", "draw", "specialization")
# The kinds that block a frame (TASK-240b gate): only DRAW compiles in Godot 4.4+.
BLOCKING_KINDS = ("draw",)


def blocking_compiles(row):
	"""The blocking (DRAW) compiles of a row; None when the row has no compile kinds."""
	kinds = row.get("compile_kinds")
	if not kinds:
		return None
	values = [int(value) for value in str(kinds).split("/")]
	return sum(values[KIND_NAMES.index(kind)] for kind in BLOCKING_KINDS)


def _kinds(text):
	"""The "c/m/s/d/sp" field of a SUITE_ROW as that string; None for "n/a"; ValueError otherwise."""
	if text == "n/a":
		return None
	values = text.split("/")
	if len(values) != len(KIND_NAMES) or not all(value.isdigit() for value in values):
		raise ValueError("bad compile kinds: " + text)
	return "/".join(str(int(value)) for value in values)


def view_hashes(views_text):
	"""{(group, view): short hash of the view's definition} of a perf_views.json text."""
	hashes = {}
	data = json.loads(views_text)
	for group in data["groups"]:
		for view in group["views"]:
			# The map and the view itself; the group's other views do not belong to it, nor does the
			# view's budget (it judges the numbers, it does not change them). "scale_preset" stays
			# "true" (the only scale since TASK-268), so the hashes of the recorded rows still match.
			parts = {
				"scenario": group.get("scenario", ""),
				"scale_preset": "true",
				"view": {key: value for key, value in view.items() if key != "budget_ms"},
			}
			if group.get("terrain"):  # only then, so the hashes of the scenario groups stay
				parts["terrain"] = group["terrain"]
			if group.get("vehicles"):  # the expanded armies (TASK-294)
				parts["vehicles"] = True
			if data.get("near_layers"):  # the near terrain and full buildings (TASK-328)
				parts["near_layers"] = True
			definition = json.dumps(parts, sort_keys=True)
			hashes[(group["name"], view["name"])] = hashlib.sha1(definition.encode()).hexdigest()[:8]
	return hashes


def quality_settings(data, quality):
	"""The `qualities` entry of the level of `quality` ("HIGH/fsr2_quality" -> HIGH); {} without."""
	return data.get("qualities", {}).get(quality.split("/")[0], {})


def view_budgets(views_text, quality=""):
	"""{(group, view): budget ms} of a perf_views.json text: the budget of `quality` if it has its
	own, else the view's `budget_ms`, else the top-level one; {} when the file has no top-level
	`budget_ms` (no absolute check)."""
	data = json.loads(views_text)
	if data.get("budget_ms") is None:
		return {}
	own = quality_settings(data, quality).get("budget_ms")
	if own is not None:
		return {(g["name"], v["name"]): float(own) for g in data["groups"] for v in g["views"]}
	default = float(data["budget_ms"])
	return {
		(group["name"], view["name"]): float(view.get("budget_ms", default))
		for group in data["groups"]
		for view in group["views"]
	}


def over_budget(run, budgets):
	"""[(row, budget ms)] of the rows of `run` whose avg is strictly over their view's budget."""
	result = []
	for row in run["rows"]:
		budget = budgets.get((row["group"], row["view"]))
		if budget is not None and row["avg_ms"] > budget:
			result.append((row, budget))
	return result


def over_target(run, target):
	"""The rows of `run` whose avg is over `target` ms (None: no target)."""
	return [] if target is None else [row for row in run["rows"] if row["avg_ms"] > target]


def over_p95(run, limit):
	"""The rows of `run` whose p95 is over `limit` ms (None: no limit; a row without p95 passes)."""
	if limit is None:
		return []
	return [row for row in run["rows"] if row.get("p95_ms") is not None and row["p95_ms"] > limit]


def budget_gated(run, history):
	"""True when the run's device and quality appear in the history: the absolute budget is a gate
	there (the target the suite is recorded on), elsewhere only a warning."""
	return any(
		old.get("device") == run["device"] and old.get("quality") == run["quality"] for old in history
	)


def missing_views(run, hashes):
	"""The (group, view) pairs of the views file that have no row in `run`."""
	present = {(row["group"], row["view"]) for row in run["rows"]}
	return sorted(set(hashes) - present)


def history_rows(path):
	if not Path(path).exists():
		return []
	with open(path, newline="") as handle:
		return list(csv.DictReader(handle))


def _field(value):
	return "" if value is None else value


def append_history(path, run, commit, date):
	"""Appends the rows of `run`; an old file with fewer columns is rewritten with all of them."""
	path = Path(path)
	path.parent.mkdir(parents=True, exist_ok=True)
	old_rows = None
	if path.exists():
		with open(path, newline="") as handle:
			reader = csv.DictReader(handle)
			if reader.fieldnames != COLUMNS:
				old_rows = list(reader)
	if old_rows is not None:  # migration: a complete new file replaces the old one in one step
		tmp = path.with_name(path.name + ".tmp")
		with open(tmp, "w", newline="") as handle:
			writer = csv.DictWriter(handle, fieldnames=COLUMNS, restval="", lineterminator="\n")
			writer.writeheader()
			writer.writerows(old_rows)
		tmp.replace(path)
	new_file = not path.exists()
	with open(path, "a", newline="") as handle:
		writer = csv.DictWriter(handle, fieldnames=COLUMNS, restval="", lineterminator="\n")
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
					"mode": run.get("mode") or "warm",
					**{key: _field(value) for key, value in row.items()},
				}
			)


def _key_of(run, row):
	return (
		run["device"],
		run["viewport"],
		run["quality"],
		run.get("mode") or "warm",
		row["group"],
		row["view"],
		row.get("view_hash", ""),
	)


def _number(value):
	"""The float of a history field; None when it is blank or missing (never gated against)."""
	if value is None or str(value).strip() == "":
		return None
	return float(value)


def compare(run, history):
	"""[(row, previous row or None, flagged, text)] for every row of `run`. In a warm run a row with
	blocking (DRAW) compiles is flagged even without an earlier row (TASK-240b)."""
	previous = {}
	for old in history:  # the last row of a key wins
		previous[tuple((old.get(column) or "warm") if column == "mode" else old[column] for column in KEY)] = old
	warm = (run.get("mode") or "warm") == "warm"
	result = []
	for row in run["rows"]:
		blocking = blocking_compiles(row) if warm else None
		blocked = blocking is not None and blocking > 0
		blocked_text = ", BLOCKING compiles %d (DRAW)" % blocking if blocked else ""
		old = previous.get(_key_of(run, row))
		if old is None:
			text = "no earlier row for this device / viewport / quality / view definition"
			result.append((row, None, blocked, text + blocked_text))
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
		old_compiles = _number(old.get("compiles"))
		if row.get("compiles") is not None and old_compiles is not None:
			text += ", compiles %+d (was %d)" % (row["compiles"] - old_compiles, old_compiles)
			# A warm row with kinds is gated on its blocking compiles below, not on the total.
			if blocking is None:
				flagged = flagged or row["compiles"] - old_compiles >= 1
		flagged = flagged or blocked
		text += blocked_text
		old_hitch = _number(old.get("hitch_ms"))
		if row.get("hitch_ms") is not None and old_hitch is not None:
			text += ", hitch %.1f ms (was %.1f)" % (row["hitch_ms"], old_hitch)
			worse = row["hitch_ms"] > old_hitch * (1.0 + HITCH_WORSE_PERCENT / 100.0)
			flagged = flagged or (row["hitch_ms"] > HITCH_MIN_MS and worse)
		result.append((row, old, flagged, text))
	return result


def mark_unusable_compiles(run):
	"""Compiles are `n/a` for the whole run when the counters are unusable: a row without one, or a
	cold run in which no view compiled anything (implausible). Adds a note saying why."""
	rows = [row for row in run["rows"] if row.get("hitches") is not None]
	if not rows:
		return
	values = [row.get("compiles") for row in rows]
	if any(value is None for value in values):
		why = "the renderer does not expose the pipeline compile counters"
	elif run.get("mode") == "cold" and not any(values):
		why = "a cold run counted 0 compiles in every view, so the counters are not usable here"
	else:
		return
	for row in run["rows"]:
		row["compiles"] = None
		row["compile_kinds"] = None
	run["notes"].append("compiles: n/a (%s)" % why)


def format_table(run):
	lines = [
		"%s, viewport %s, quality %s, mode %s"
		% (run["device"], run["viewport"], run["quality"], run.get("mode") or "warm"),
		"%-15s %-19s %9s %9s %9s %8s %8s %6s %7s %8s %7s %8s  %s"
		% (
			"group",
			"view",
			"avg ms",
			"p95 ms",
			"max ms",
			"GPU ms",
			"CPU ms",
			"draws",
			"k tris",
			"hitch ms",
			"hitches",
			"compiles",
			"c/m/s/draw/spec",
		),
	]
	for row in run["rows"]:
		hitch = "%8.2f" % row["hitch_ms"] if row.get("hitch_ms") is not None else "%8s" % "n/a"
		hitches = "%7d" % row["hitches"] if row.get("hitches") is not None else "%7s" % "n/a"
		compiles = "%8d" % row["compiles"] if row.get("compiles") is not None else "%8s" % "n/a"
		kinds = row.get("compile_kinds") or "n/a"
		p95 = "%9.2f" % row["p95_ms"] if row.get("p95_ms") is not None else "%9s" % "n/a"
		lines.append(
			"%-15s %-19s %9.2f %s %9.2f %8.2f %8.2f %6d %7d %s %s %s  %s"
			% (
				row["group"],
				row["view"],
				row["avg_ms"],
				p95,
				row["max_ms"],
				row["gpu_ms"],
				row["cpu_ms"],
				row["draws"],
				row["k_tris"],
				hitch,
				hitches,
				compiles,
				kinds,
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
		"|".join(
			[group["name"], group.get("scenario", "")]
			+ ([group["terrain"]] if group.get("terrain") else [])
		)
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
	report.add_argument("--mode", choices=MODES, default=None)
	report.add_argument("--commit", default=None)
	report.add_argument("--history", default=str(HISTORY_PATH))
	report.add_argument("--views", default=str(VIEWS_PATH))
	args = parser.parse_args(argv)
	if args.command == "groups":
		print(groups_text())
		return 0
	run = {"device": None, "quality": None, "viewport": None, "mode": None, "rows": [], "notes": []}
	for log in args.logs:
		part = parse_log(Path(log).read_text(errors="replace"))
		part["mode"] = part["mode"] or args.mode or "warm"
		if args.mode and part["mode"] != args.mode:
			print("perf_history: a log ran in mode %s, not %s" % (part["mode"], args.mode), file=sys.stderr)
			return 1
		for key in ("device", "quality", "viewport", "mode"):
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
	mark_unusable_compiles(run)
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
			print("  %s%-15s %-19s %s" % ("REGRESSION " if flagged else "", row["group"], row["view"], text))
			if flagged:
				status = 3
		if all(old is None for _row, old, _flagged, _text in compared):
			print(
				"WARNING: no recorded run matches (device %s, viewport %s, quality %s, views): "
				"nothing was compared" % (run["device"], run["viewport"], run["quality"])
			)
	views_text = Path(args.views).read_text()
	over = over_budget(run, view_budgets(views_text, run["quality"]))
	p95_limit = quality_settings(json.loads(views_text), run["quality"]).get("p95_ms")
	slow = over_p95(run, p95_limit)
	if over or slow:
		gated = budget_gated(run, history_rows(args.history))
		if gated:
			print("\nAbsolute frame budget:")
			status = 3
		else:
			print(
				"\nWARNING over budget (not gated: no recorded run on device %s, quality %s):"
				% (run["device"], run["quality"])
			)
		for row, budget in over:
			print(
				"  %s%s/%s: avg %.2f ms > budget %.2f ms"
				% ("OVER BUDGET " if gated else "", row["group"], row["view"], row["avg_ms"], budget)
			)
		for row in slow:
			print(
				"  %s%s/%s: p95 %.2f ms > budget %.2f ms"
				% ("OVER BUDGET " if gated else "", row["group"], row["view"], row["p95_ms"], p95_limit)
			)
	target = quality_settings(json.loads(views_text), run["quality"]).get("target_ms")
	missed = over_target(run, target)
	if missed:
		print("\nAbove the target of %.1f ms (allowed up to the budget):" % target)
		for row in missed:
			print("  %s/%s: avg %.2f ms" % (row["group"], row["view"], row["avg_ms"]))
	if args.record:
		commit = args.commit or git_commit()
		append_history(args.history, run, commit, datetime.date.today().isoformat())
		print("\nRecorded %d rows (%s) in %s" % (len(run["rows"]), commit, args.history))
	return status


if __name__ == "__main__":
	sys.exit(main(sys.argv[1:]))
