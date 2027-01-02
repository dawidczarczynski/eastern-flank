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

## Frames drawn after a view's camera is set and before it is timed (not for `stress`, whose build
## counts from its first frame): uploads of the chunks built at once for the view land in them
## (TASK-275b; the compile counter still covers them). `first_fight` plays its fight after them
## (TASK-240), so its first timed frame shows the first effects, not the camera jump.
const LEAD_FRAMES := 3

## "" or why the group could not be read.
var error := ""

var _root: Window
var _battle: Node
var _group: Dictionary = {}
var _views: Array = []
var _lead := 0
var _fight_pending := false  # the first_fight view plays its fight when its lead frames are over
var _index := -1  # the view being timed
var _frame := 0
var _last_usec := 0
var _hitches: FrameHitches
var _gpu_ms := 0.0
var _cpu_ms := 0.0
var _notes: Array[String] = []


func _init(root: Window, battle: Node, group_name: String) -> void:
	_root = root
	_battle = battle
	var parsed := parse(
		FileAccess.get_file_as_string(VIEWS_PATH), group_name, String(battle.get("quality_name"))
	)
	error = parsed["error"]
	if error != "":
		return
	# As in play (TASK-328); SCREENSHOT_NEAR=0 measures without them.
	if parsed["near_layers"] and OS.get_environment("SCREENSHOT_NEAR") != "0":
		if &"debug_near_layers" in battle:
			battle.set(&"debug_near_layers", true)
	_hitches = FrameHitches.new(float(parsed["hitch_ms"]), SETTLE_FRAMES, SAMPLE_FRAMES)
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
	print(
		"SUITE_INFO mode %s" % ("cold" if OS.get_environment("SCREENSHOT_COLD") == "1" else "warm")
	)


## The group `group_name` of the views file `text`: {"group": Dictionary, "error": String,
## "hitch_ms": float}. A view needs a `name` (no spaces); `focus` is four numbers; `stress` must
## be the last view; `first_fight` needs a focus and may only be followed by the `stress` view.
## `near_layers` (a good group only): whether the near terrain and the full buildings are on.
## The file's top-level `hitch_ms` (frames over it count as hitches) must be positive.
## `qualities` may give the quality level `level_name` its own hitch_ms.
static func parse(text: String, group_name: String, level_name := "") -> Dictionary:
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not (data as Dictionary).get("groups") is Array:
		return {"group": {}, "error": 'the views file is not {"groups": [...]}', "hitch_ms": 0.0}
	var hitch_ms := float((data as Dictionary).get("hitch_ms", 0.0))
	var levels: Dictionary = (data as Dictionary).get("qualities", {})
	hitch_ms = float((levels.get(level_name, {}) as Dictionary).get("hitch_ms", hitch_ms))
	if hitch_ms <= 0.0:
		return {"group": {}, "error": "the views file needs a positive hitch_ms", "hitch_ms": 0.0}
	for group: Variant in data["groups"]:
		if not group is Dictionary or String(group.get("name", "")) != group_name:
			continue
		var views: Variant = group.get("views")
		if not views is Array or (views as Array).is_empty():
			return {"group": {}, "error": "group '%s' has no views" % group_name, "hitch_ms": 0.0}
		var seen := {}
		for i in (views as Array).size():
			var view: Variant = views[i]
			var view_name := String(view.get("name", "")) if view is Dictionary else ""
			if view_name == "" or view_name.contains(" ") or seen.has(view_name):
				return {
					"group": {}, "error": "view %d has no usable unique name" % i, "hitch_ms": 0.0
				}
			seen[view_name] = true
			var focus: Variant = view.get("focus", [0, 0, 0, 1])
			if not focus is Array or (focus as Array).size() != 4 or float(focus[3]) <= 0.0:
				return {
					"group": {},
					"error": "view '%s': focus needs 4 numbers" % view_name,
					"hitch_ms": 0.0
				}
			if view.has("stress") and i != (views as Array).size() - 1:
				return {
					"group": {},
					"error": "view '%s': stress must be the last view" % view_name,
					"hitch_ms": 0.0
				}
			if view.has("first_fight"):
				var error := _first_fight_error(views, i)
				if error != "":
					return {
						"group": {}, "error": "view '%s': %s" % [view_name, error], "hitch_ms": 0.0
					}
		return {
			"group": group,
			"error": "",
			"hitch_ms": hitch_ms,
			"near_layers": bool((data as Dictionary).get("near_layers", false)),
		}
	return {"group": {}, "error": "no group '%s' in the views file" % group_name, "hitch_ms": 0.0}


## Why the `first_fight` view at `index` is misplaced ("" when it is fine): it needs a focus, and
## only the stress view (the group's last) may follow it, so no effect was shown before it.
static func _first_fight_error(views: Array, index: int) -> String:
	if not (views[index] as Dictionary).has("focus"):
		return "first_fight needs a focus"
	var last := views.size() - 1
	if index == last:
		return ""
	if index == last - 1 and (views[last] as Dictionary).has("stress"):
		return ""
	return "first_fight must come directly before the stress view or be the last view"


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


## Whether the group `group_name` of the shipped views file is fought by the expanded armies
## (`vehicles`, TASK-294; StressBattle.expanded_setup).
static func has_vehicles(group_name: String) -> bool:
	if group_name == "":
		return false
	var group: Dictionary = parse(FileAccess.get_file_as_string(VIEWS_PATH), group_name)["group"]
	return bool(group.get("vehicles", false))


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
	# SCREENSHOT_STRESS_CENTER=<x>;<z> moves the crowd (e.g. onto a crop parcel for a look shot).
	var center_override := OS.get_environment("SCREENSHOT_STRESS_CENTER").split(";")
	if center_override.size() == 2:
		center = [center_override[0].to_float(), center_override[1].to_float()]
	var wrecks := int(stress["wrecks"])
	var wrecks_override := OS.get_environment("SCREENSHOT_STRESS_WRECKS")  # TASK-233 scaling runs
	if wrecks_override.is_valid_int():
		wrecks = wrecks_override.to_int()
	# TASK-238 damage scaling runs: SCREENSHOT_STRESS_CRATERS / _BURNS override the view's counts.
	var craters := int(stress["craters"])
	var craters_override := OS.get_environment("SCREENSHOT_STRESS_CRATERS")
	if craters_override.is_valid_int():
		craters = craters_override.to_int()
	var burns := int(stress["burns"])
	var burns_override := OS.get_environment("SCREENSHOT_STRESS_BURNS")
	if burns_override.is_valid_int():
		burns = burns_override.to_int()
	var built: Dictionary = battle.call(
		"debug_stress",
		Vector2(float(center[0]), float(center[1])),
		int(stress["units"]),
		wrecks,
		craters,
		burns
	)
	var note := (
		"stress built: %d models, %d wrecks, %d craters asked (%d decals live), %d burns"
		% [built["models"], built["wrecks"], craters, built["decals"], built["burns"]]
	)
	if built["layout_ms"] > 0.0:
		note += ", symbols laid out in %.2f ms" % built["layout_ms"]
	return note


## Advances the suite by one rendered frame; true once every view is timed and printed. Every
## frame of a view (settle + sampled) goes to FrameHitches; the compile counter is read before the
## view's content is built, so a stress build, a focus jump's chunks or the first effects count.
func step() -> bool:
	var now := Time.get_ticks_usec()
	if _lead > 0:
		# TASK-275b: the chunks built at once for this view (finish_chunks: the screenshot tool's
		# for the start view, a focus jump's) are uploaded to the GPU in the next frames (the road
		# ribbons' meshes are made on workers): those frames belong to no view.
		_lead -= 1
		if _lead == 0 and _fight_pending:
			_fight_pending = false
			_notes.append(String(_battle.call("debug_first_fight")))
		_last_usec = Time.get_ticks_usec()
		return false
	if _index < 0 or _frame >= SETTLE_FRAMES + SAMPLE_FRAMES:
		if _index >= 0:
			_print_view(_views[_index])
		_index += 1
		_frame = 0
		if _index >= _views.size():
			return true
		_begin_view(_views[_index])
		var view: Dictionary = _views[_index]
		# A stress build is meant to count from its first frame.
		if not view.has("stress"):
			_lead = LEAD_FRAMES
		_last_usec = Time.get_ticks_usec()
		return false
	_frame += 1
	_hitches.add_frame(now - _last_usec)
	if _frame > SETTLE_FRAMES:
		var rid := _root.get_viewport_rid()
		_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_last_usec = now
	return false


func _begin_view(view: Dictionary) -> void:
	_hitches.begin(FrameHitches.counter_sum(), FrameHitches.counter_kinds())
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
		_fight_pending = view.has("first_fight")


func _print_view(view: Dictionary) -> void:
	var compiles := _hitches.finish(FrameHitches.counter_sum(), FrameHitches.counter_kinds())
	var count := maxi(_hitches.sample_count(), 1)
	var draws := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000
	print(
		(
			"SUITE_ROW %s %s %.2f %.2f %.2f %.2f %d %d %.2f %d %d %s %.2f"
			% [
				_group["name"],
				view["name"],
				_hitches.avg_ms(),
				_hitches.max_ms(),
				_gpu_ms / count,
				_cpu_ms / count,
				draws,
				tris,
				_hitches.hitch_ms(),
				_hitches.hitches(),
				compiles,
				_hitches.kinds_text(),
				_hitches.p95_ms(),
			]
		)
	)
	if view.has("stress"):
		var rid := _root.get_viewport_rid()
		var counts: Array[int] = []
		for pass_type: RenderingServer.ViewportRenderInfoType in [
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE,
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW,
			RenderingServer.VIEWPORT_RENDER_INFO_TYPE_CANVAS
		]:
			counts.append(
				RenderingServer.viewport_get_render_info(
					rid, pass_type, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME
				)
			)
		_notes.append("draws: %d in the picture, %d in shadows, %d of the HUD" % counts)
	for note in _notes:
		print("SUITE_NOTE %s %s" % [view["name"], note])
