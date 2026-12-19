class_name LoadTimeline
extends RefCounted
## Where the load of a battle scene goes (TASK-275a): nested stages with their start, duration,
## thread kind (main / worker) and class (blocks the loading screen / could run after the first
## frame), ended by a named marker ("scene built" = the loading screen is released). One permanent
## log line per load (`line()`), plus a readable per-stage block (`block()`).
## Main-lane stages are wall time on the main thread and nest without overlap, so the main
## children of a stage sum to at most the stage; worker-lane stages are thread time (e.g. the
## summed chunk plans of all workers) and overlap anything – they are shown, never summed into
## the main time. Only the main thread records (worker spans are measured on the worker and
## recorded after the join).
## `active` is the load being recorded; the static helpers are no-ops without one, so build code
## can mark its stages unconditionally (a call costs a few microseconds).

enum Lane { MAIN, WORKER }
enum Gate { BLOCKING, DEFERRABLE }

const MARKER := "scene built"
## The stage SceneLoader (or a tool) opens before the scene loads; the scene's _ready ends it.
const SCENE_LOAD := "scene_load"

## The load being recorded (null: the static helpers do nothing).
static var active: LoadTimeline = null

var title := ""
## Name of the marker that ended the load ("" while it runs).
var marker := ""
var _clock: Callable
var _origin := 0
var _total := -1
## {name, parent, depth, start, end (-1 open), lane, gate}; start / end in usec since the origin.
var _stages: Array[Dictionary] = []
var _open: Array[int] = []
## Stage index (-1: top level) -> the indices of its children, in order.
var _kids: Dictionary = {}
## Deferred stages recorded after the marker (record_after): {name, start, end} in usec since the
## origin; never part of line(), block() or the sums.
var _after: Array[Dictionary] = []


## `clock` () -> int: microsecond ticks (default Time.get_ticks_usec); the origin is now.
func _init(load_title := "", clock := Callable()) -> void:
	title = load_title
	_clock = clock if clock.is_valid() else Time.get_ticks_usec
	_origin = _now()


## A new timeline that becomes `active` (replacing any earlier one).
static func start(load_title := "", clock := Callable()) -> LoadTimeline:
	active = LoadTimeline.new(load_title, clock)
	return active


## `begin` on the active timeline (if any).
static func stage(stage_name: String, gate := Gate.BLOCKING) -> void:
	if active != null:
		active.begin(stage_name, gate)


## `end` on the active timeline (if any).
static func done(stage_name: String) -> void:
	if active != null:
		active.end(stage_name)


## `record` on the active timeline (if any); `from` / `to` are Time.get_ticks_usec ticks.
static func span(
	stage_name: String, from: int, to: int, lane := Lane.MAIN, gate := Gate.BLOCKING
) -> void:
	if active != null:
		active.record(stage_name, from, to, lane, gate)


## Opens a stage inside the innermost open one.
func begin(stage_name: String, gate := Gate.BLOCKING) -> void:
	var parent: int = _open[-1] if not _open.is_empty() else -1
	_add(stage_name, _now() - _origin, -1, Lane.MAIN, gate, parent)
	_open.append(_stages.size() - 1)


## Closes the innermost open stage named `stage_name` (and any still open inside it); a warning
## and nothing else when none is open.
func end(stage_name: String) -> void:
	for k in range(_open.size() - 1, -1, -1):
		if _stages[_open[k]]["name"] != stage_name:
			continue
		var now := _now() - _origin
		while _open.size() > k:
			_stages[_open.pop_back()]["end"] = now
		return
	push_warning("LoadTimeline: no open stage '%s'" % stage_name)


## A finished stage measured elsewhere (`from` / `to` in the clock's ticks), a child of the
## innermost open stage: a worker span, or main-thread laps a system timed itself. A summed
## stage (time spread over many frames) starts where its first piece did and lasts the sum.
## Returns its index (a parent for `record_in`).
func record(
	stage_name: String, from: int, to: int, lane := Lane.MAIN, gate := Gate.BLOCKING
) -> int:
	var parent: int = _open[-1] if not _open.is_empty() else -1
	return record_in(parent, stage_name, from, to, lane, gate)


## `record` as a child of stage `parent` (an index from `record`, -1: top level).
func record_in(
	parent: int, stage_name: String, from: int, to: int, lane := Lane.MAIN, gate := Gate.BLOCKING
) -> int:
	_add(stage_name, from - _origin, maxi(to, from) - _origin, lane, gate, parent)
	return _stages.size() - 1


## A deferred stage that ran after the marker (TASK-275m: the terrain macro wait after the loading
## screen), `from` / `to` in the clock's ticks; shown by deferred_line() only.
func record_after(stage_name: String, from: int, to: int) -> void:
	_after.append({"name": stage_name, "start": from - _origin, "end": maxi(to, from) - _origin})


## The deferred stages after the marker: "Load deferred: <title>; after <marker> <s>;
## <stage>@<start ms>+<duration ms>/d ..." (start from the origin, as in line()).
func deferred_line() -> String:
	var parts: PackedStringArray = []
	for s in _after:
		var start: int = s["start"]
		var end: int = s["end"]
		parts.append("%s@%d+%d/d" % [s["name"], start / 1000, (end - start) / 1000])
	return (
		"Load deferred: %s; after %s %.2f s; %s"
		% [title, marker if marker != "" else "running", total_ms() / 1000.0, " ".join(parts)]
	)


## True while a stage of that name is open.
func is_open(stage_name: String) -> bool:
	for index in _open:
		if _stages[index]["name"] == stage_name:
			return true
	return false


## Ends the load at `marker_name`: every open stage closes now; no longer `active`.
func finish(marker_name := MARKER) -> void:
	var now := _now() - _origin
	while not _open.is_empty():
		_stages[_open.pop_back()]["end"] = now
	_total = now
	marker = marker_name
	if active == self:
		active = null


## Milliseconds from the origin to the marker (or to now while the load runs).
func total_ms() -> float:
	return (_total if _total >= 0 else _now() - _origin) / 1000.0


## Copies of the stages in the order they began: name, parent (index, -1 = top), depth,
## start_ms, duration_ms (an open stage: so far), lane, gate, open (still running).
func stages() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in _stages:
		(
			out
			. append(
				{
					"name": s["name"],
					"parent": s["parent"],
					"depth": s["depth"],
					"start_ms": s["start"] / 1000.0,
					"duration_ms": _duration(s) / 1000.0,
					"lane": s["lane"],
					"gate": s["gate"],
					"open": int(s["end"]) < 0,
				}
			)
		)
	return out


## Indices of the direct children of stage `parent` (-1: the top-level stages).
func children(parent := -1) -> PackedInt32Array:
	return PackedInt32Array(_kids.get(parent, []))


## Milliseconds of stage `parent` (-1: the whole load) covered by its main-lane children.
func attributed_ms(parent := -1) -> float:
	var sum := 0
	for i in children(parent):
		if _stages[i]["lane"] == Lane.MAIN:
			sum += _duration(_stages[i])
	return sum / 1000.0


## Milliseconds of stage `parent` (-1: the whole load) no main-lane child accounts for.
func unattributed_ms(parent := -1) -> float:
	var whole := total_ms() if parent < 0 else _duration(_stages[parent]) / 1000.0
	return maxf(0.0, whole - attributed_ms(parent))


## Milliseconds of main-lane time spent in stages of class `gate`, counted at the outermost
## stage that has that class (nested stages of the same class are not counted twice).
func gate_ms(gate: Gate) -> float:
	var sum := 0
	for i in _stages.size():
		var s := _stages[i]
		if s["lane"] != Lane.MAIN or s["gate"] != gate:
			continue
		var p: int = s["parent"]
		var nested := false
		while p >= 0:
			if _stages[p]["gate"] == gate:
				nested = true
				break
			p = _stages[p]["parent"]
		if not nested:
			sum += _duration(s)
	return sum / 1000.0


## The permanent log line: "Load timeline: <title>; <marker> <s>; attributed <pct>; deferrable
## <s>; <stage>@<start ms>+<duration ms>[/w][/d]{<children>} ...". /w = worker lane, /d = could
## run after the first frame.
func line() -> String:
	var total := total_ms()
	var share := 100.0 * attributed_ms() / total if total > 0.0 else 100.0
	var parts: PackedStringArray = []
	for i in children():
		parts.append(_compact(i))
	return (
		"Load timeline: %s; %s %.2f s; attributed %.1f %%; deferrable %.2f s; %s"
		% [
			title,
			marker if marker != "" else "running",
			total / 1000.0,
			share,
			gate_ms(Gate.DEFERRABLE) / 1000.0,
			" ".join(parts),
		]
	)


## A readable table: one row per stage (indented by depth) with start, duration, share of the
## whole load, lane and class, and an "(other)" row under every stage with children for the
## time none of them accounts for.
func block() -> String:
	var rows: PackedStringArray = ["  %-40s %9s %9s %6s  %s" % ["stage", "start s", "ms", "%", ""]]
	_block_rows(-1, rows)
	var rest := unattributed_ms()
	rows.append("  %-40s %9s %9.0f %5.1f%%" % ["(unattributed)", "", rest, _share(rest)])
	return "\n".join(rows)


func _block_rows(parent: int, rows: PackedStringArray) -> void:
	for i in children(parent):
		var s := _stages[i]
		var ms := _duration(s) / 1000.0
		var flags := (
			("worker" if s["lane"] == Lane.WORKER else "main")
			+ (", deferrable" if s["gate"] == Gate.DEFERRABLE else "")
		)
		rows.append(
			(
				"  %-40s %9.2f %9.0f %5.1f%%  %s"
				% [
					"  ".repeat(s["depth"]) + str(s["name"]),
					s["start"] / 1000000.0,
					ms,
					_share(ms),
					flags
				]
			)
		)
		if children(i).is_empty():
			continue
		_block_rows(i, rows)
		var rest := unattributed_ms(i)
		if rest >= 0.5:
			rows.append(
				(
					"  %-40s %9s %9.0f %5.1f%%"
					% ["  ".repeat(s["depth"] + 1) + "(other)", "", rest, _share(rest)]
				)
			)


func _compact(index: int) -> String:
	var s := _stages[index]
	var text := "%s@%d+%d" % [s["name"], s["start"] / 1000, _duration(s) / 1000]
	if s["lane"] == Lane.WORKER:
		text += "/w"
	if s["gate"] == Gate.DEFERRABLE:
		text += "/d"
	var kids := children(index)
	if kids.is_empty():
		return text
	var parts: PackedStringArray = []
	for k in kids:
		parts.append(_compact(k))
	return text + "{" + ",".join(parts) + "}"


func _share(ms: float) -> float:
	var total := total_ms()
	return 100.0 * ms / total if total > 0.0 else 0.0


func _add(stage_name: String, start: int, end: int, lane: Lane, gate: Gate, parent: int) -> void:
	var depth: int = _stages[parent]["depth"] + 1 if parent >= 0 else 0
	(_kids.get_or_add(parent, []) as Array).append(_stages.size())
	(
		_stages
		. append(
			{
				"name": stage_name,
				"parent": parent,
				"depth": depth,
				"start": start,
				"end": end,
				"lane": lane,
				"gate": gate,
			}
		)
	)


func _duration(s: Dictionary) -> int:
	var end: int = s["end"] if s["end"] >= 0 else _now() - _origin
	return end - int(s["start"])


func _now() -> int:
	return int(_clock.call())
