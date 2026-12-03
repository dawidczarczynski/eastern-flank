class_name PerfSuite
extends RefCounted
## The frame suite of the battle scene (TASK-230, tools/perf.sh --suite): times every view of one
## group of tools/perf_views.json in one process – the camera jumps from view to view (the map is
## loaded once) – and prints one `SUITE_ROW` line per view for tools/perf_history.py. Driven one
## frame at a time by tools/screenshot.gd (SCREENSHOT_SUITE=<group>), vsync off and uncapped.

const VIEWS_PATH := "res://tools/perf_views.json"
## Frames ignored after the camera jumped (LOD fades, shadow atlas, pipelines, grass appearing).
const SETTLE_FRAMES := 40
const SAMPLE_FRAMES := 150

## "" or why the group could not be read.
var error := ""

var _root: Window
var _battle: Node
var _group: Dictionary = {}
var _views: Array = []
var _index := -1  # the view being timed
var _frame := 0
var _last_usec := 0
var _samples: Array[int] = []
var _gpu_ms := 0.0
var _cpu_ms := 0.0
var _notes: Array[String] = []


func _init(root: Window, battle: Node, group_name: String) -> void:
	_root = root
	_battle = battle
	var parsed := parse(FileAccess.get_file_as_string(VIEWS_PATH), group_name)
	error = parsed["error"]
	if error != "":
		return
	_group = parsed["group"]
	_views = _group["views"]
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var closest := INF
	for view: Dictionary in _views:
		if view.has("focus"):
			closest = minf(closest, float(view["focus"][3]))
	if closest < CameraMath.MIN_DISTANCE:
		_battle.call("debug_min_camera_distance", closest)
	print("SUITE_INFO viewport %dx%d" % [root.size.x, root.size.y])


## The group `group_name` of the views file `text`: {"group": Dictionary, "error": String}.
## A view needs a `name` (no spaces); `focus` is four numbers; `stress` must be the last view.
static func parse(text: String, group_name: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not (data as Dictionary).get("groups") is Array:
		return {"group": {}, "error": 'the views file is not {"groups": [...]}'}
	for group: Variant in data["groups"]:
		if not group is Dictionary or String(group.get("name", "")) != group_name:
			continue
		var views: Variant = group.get("views")
		if not views is Array or (views as Array).is_empty():
			return {"group": {}, "error": "group '%s' has no views" % group_name}
		var seen := {}
		for i in (views as Array).size():
			var view: Variant = views[i]
			var view_name := String(view.get("name", "")) if view is Dictionary else ""
			if view_name == "" or view_name.contains(" ") or seen.has(view_name):
				return {"group": {}, "error": "view %d has no usable unique name" % i}
			seen[view_name] = true
			var focus: Variant = view.get("focus", [0, 0, 0, 1])
			if not focus is Array or (focus as Array).size() != 4 or float(focus[3]) <= 0.0:
				return {"group": {}, "error": "view '%s': focus needs 4 numbers" % view_name}
			if view.has("stress") and i != (views as Array).size() - 1:
				return {"group": {}, "error": "view '%s': stress must be the last view" % view_name}
		return {"group": group, "error": ""}
	return {"group": {}, "error": "no group '%s' in the views file" % group_name}


## The view `view_name` of the views file `text`, preferring a group whose scenario is `scenario`
## (SCREENSHOT_SHOTS view:/pan:, TASK-231); {} when there is none.
static func find_view(text: String, scenario: String, view_name: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not (data as Dictionary).get("groups") is Array:
		return {}
	var found := {}
	for group: Variant in data["groups"]:
		if not group is Dictionary or not group.get("views") is Array:
			continue
		for view: Variant in group["views"]:
			if not view is Dictionary or String(view.get("name", "")) != view_name:
				continue
			if String(group.get("scenario", "")) == scenario:
				return view
			if found.is_empty():
				found = view
	return found


## The first view with a `stress` entry in the views file `text` and its group:
## {"view": Dictionary, "group": String} or {} when there is none (SCREENSHOT_STRESS=1).
static func stress_view(text: String) -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not (data as Dictionary).get("groups") is Array:
		return {}
	for group: Variant in data["groups"]:
		if not group is Dictionary or not group.get("views") is Array:
			continue
		for view: Variant in group["views"]:
			if view is Dictionary and (view as Dictionary).has("stress"):
				return {"view": view, "group": String(group.get("name", ""))}
	return {}


## Builds the crowded battlefield of `view` (its focus and `stress` entry) in `battle` and returns
## the note that says what was built (SCREENSHOT_STRESS=1 and the suite's stress view).
static func build_stress(battle: Node, view: Dictionary) -> String:
	if view.has("focus"):
		var focus: Array = view["focus"]
		battle.call(
			"debug_focus_point",
			Vector2(float(focus[0]), float(focus[1])),
			deg_to_rad(float(focus[2])),
			float(focus[3])
		)
	var stress: Dictionary = view["stress"]
	var center: Array = stress["center"]
	var wrecks := int(stress["wrecks"])
	var wrecks_override := OS.get_environment("SCREENSHOT_STRESS_WRECKS")  # TASK-233 scaling runs
	if wrecks_override.is_valid_int():
		wrecks = wrecks_override.to_int()
	var built: Dictionary = battle.call(
		"debug_stress",
		Vector2(float(center[0]), float(center[1])),
		int(stress["units"]),
		wrecks,
		int(stress["craters"]),
		int(stress["burns"])
	)
	return (
		"stress built: %d models, %d wrecks, %d craters asked (%d decals live), %d burns"
		% [built["models"], built["wrecks"], stress["craters"], built["decals"], built["burns"]]
	)


## Advances the suite by one rendered frame; true once every view is timed and printed.
func step() -> bool:
	var now := Time.get_ticks_usec()
	if _index < 0 or _frame >= SETTLE_FRAMES + SAMPLE_FRAMES:
		if _index >= 0:
			_print_view(_views[_index])
		_index += 1
		_frame = 0
		if _index >= _views.size():
			return true
		_begin_view(_views[_index])
		_last_usec = Time.get_ticks_usec()
		return false
	_frame += 1
	if _frame > SETTLE_FRAMES:
		var rid := _root.get_viewport_rid()
		_samples.append(now - _last_usec)
		_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_last_usec = now
	return false


func _begin_view(view: Dictionary) -> void:
	_samples.clear()
	_gpu_ms = 0.0
	_cpu_ms = 0.0
	_notes.clear()
	if view.has("stress"):
		_notes.append(build_stress(_battle, view))
	elif view.has("focus"):
		var focus: Array = view["focus"]
		_battle.call(
			"debug_focus_point",
			Vector2(float(focus[0]), float(focus[1])),
			deg_to_rad(float(focus[2])),
			float(focus[3])
		)


func _print_view(view: Dictionary) -> void:
	var total := 0
	var worst := 0
	for sample in _samples:
		total += sample
		worst = maxi(worst, sample)
	var count := maxi(_samples.size(), 1)
	var avg := total / 1000.0 / count
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000
	print(
		(
			"SUITE_ROW %s %s %.2f %.2f %.2f %.2f %d %d"
			% [
				_group["name"],
				view["name"],
				avg,
				worst / 1000.0,
				_gpu_ms / count,
				_cpu_ms / count,
				draws,
				tris,
			]
		)
	)
	for note in _notes:
		print("SUITE_NOTE %s %s" % [view["name"], note])
