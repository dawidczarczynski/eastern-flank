# gdlint: disable=max-file-lines
extends SceneTree
## Renders the battle scene in a window, saves the viewport as PNG and quits.
## Run via tools/screenshot.sh. Manually:
##   godot --path . --resolution 1280x720 --script res://tools/screenshot.gd -- /abs/out.png
## Exit codes: 0 saved, 1 blank image / render or save failure, 2 invalid arguments.

const ScreenshotOptions := preload("res://tools/screenshot_options.gd")
const ScreenshotImage := preload("res://tools/screenshot_image.gd")
const BorderSeam := preload("res://tools/border_seam.gd")
const PerfProfile := preload("res://tools/perf_profile.gd")
const TerrainMacroDebug := preload("res://tools/terrain_macro_debug.gd")
const LookStudy := preload("res://tools/look_study.gd")
const BrigadeShots := preload("res://tools/screenshot_brigade.gd")
const SCENE_PATH := "res://scenes/battle/battle.tscn"
const ARENA_SCENE_PATH := "res://scenes/battle/arena.tscn"
const TERRAIN_VIEW_SCENE_PATH := "res://scenes/battle/terrain_view.tscn"
const BUILDING_SHEET_SCENE_PATH := "res://scenes/battle/building_sheet.tscn"
const MENU_SCENE_PATH := "res://scenes/ui/main_menu.tscn"
const HUD_PARTS_SCENE_PATH := "res://scenes/ui/hud_parts.tscn"
const STAFF_MAP_SCENE_PATH := "res://scenes/operational/staff_map.tscn"
const USAGE := "Usage: tools/screenshot.sh [out.png] [--frames=N]"
## SCREENSHOT_STREAM=1 (TASK-275m): the map view keeps processing from the first frame on, its
## chunks streaming as in play (no wait, unlike SCREENSHOT_ROAD_RING; TASK-275n: and nothing built
## at once before the shot or the frame probe).
## SCREENSHOT_ROAD_RING=1 (TASK-275b, tools/load_time.sh): after the load the map view streams as in
## play until the road ribbon layer's view ring is complete (its `Road ribbons: view ring done`
## line), at most this long (ms; a value above 1, e.g. SCREENSHOT_ROAD_RING=600000, is the cap
## instead – TASK-275i: Vilnius needs more than the default); then the shot is taken as usual.
const ROAD_RING_MAX_MS := 180000
const MENU_SETTLE_FRAMES := 40
const DEFAULT_RESOLUTION := "1280x720"  # SCREENSHOT_RESOLUTION (tools/screenshot.sh) overrides it
const OWN_TURN_MAX_MS := 300000
const GALLERY_SETTLE_FRAMES := 4
## view:/pan: shots (TASK-231): frames after the camera jumped to a suite view (chunks, LOD fades,
## temporal AA history), and frames of camera motion before a pan is captured mid-move.
const VIEW_SETTLE_FRAMES := 90
const PAN_FRAMES := 40
## Pan speed: share of the camera distance per frame, across the view (screen right).
const PAN_STEP := 0.012

## SCREENSHOT_PLATOON: whether its units are placed, and the frames their dust gets.
const PLATOON_DUST_FRAMES := 90
const FIRST_TURN_TAIL_MS := 3000
var _platoon_placed := false
var _output := ""
var _frames_left := 0
var _staff_waits := 0  # frames before the staff map's state is set (window size)
var _battle: Node
var _catalog_spec := ""  # SCREENSHOT_CATALOG, applied once the scene is ready
var _is_battle := true  # false for the menu, catalog and staff map scenes (SCREENSHOT_SCENE)
var _is_staff_map := false
var _first_frame := true
## SCREENSHOT_LOADING_STAGE: when its stage was first seen running (msec, -1: not yet) and whether
## the loading screen was saved.
var _loading_seen := -1
var _loading_grabbed := false
## Engine time (ms since start) when the scripts were compiled (_initialize) and the scene was
## built, for the "Timing:" line printed with the screenshot.
var _script_ms := 0
var _built_ms := 0
var _played_until := 0  # msec
## SCREENSHOT_ROAD_RING (ROAD_RING_MAX_MS): until this tick the map view streams.
var _road_ring_until := 0
var _road_ring_cap := ROAD_RING_MAX_MS
var _finished := false  # capture started or run failed – quit() only takes effect after this frame
## Frame-time probe (SCREENSHOT_MEASURE_FRAMES): frames still to time after the warm-up, and the
## frame durations measured so far (microseconds between _process calls).
var _measure_left := 0
var _measure_last_usec := 0
var _measure_samples: Array[int] = []
## Viewport render time (RenderingServer measure_render_time) summed over the timed frames, ms.
var _measure_gpu_ms := 0.0
var _measure_cpu_ms := 0.0
## Frames timed in total (SCREENSHOT_PAN sweeps the camera over them).
var _measure_total := 0
## Frame cost breakdown (SCREENSHOT_PROFILE=1, tools/perf.sh), run after the frame-time probe.
var _profile: PerfProfile
## Frame suite (SCREENSHOT_SUITE=<group>, tools/perf.sh --suite), run after the profile.
var _suite: PerfSuite
var _hud_ribbon: HudRibbonProbe


func _initialize() -> void:
	_script_ms = Time.get_ticks_msec()
	var options := ScreenshotOptions.parse(OS.get_cmdline_user_args())
	if options["error"] != "":
		_fail("invalid arguments (%s). %s" % [options["error"], USAGE], 2)
		return
	_output = String(options["output"]).simplify_path()
	if _output == "" or not _output.is_absolute_path():
		_fail(
			"the output path must be absolute (tools/screenshot.sh resolves it): '%s'" % _output, 2
		)
		return
	_frames_left = options["frames"]
	_measure_left = ScreenshotOptions.parse_measure_frames(
		OS.get_environment("SCREENSHOT_MEASURE_FRAMES")
	)
	_measure_total = _measure_left
	if _measure_left > 0 or OS.get_environment("SCREENSHOT_SUITE") != "":
		# Uncapped frames, otherwise the probe only measures the vsync interval.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	# No simulated input: stray events from the real mouse/keyboard must not change the scene.
	root.gui_disable_input = true
	root.set_disable_input(true)
	# Colour look study (TASK-071): likewise before the battle is built.
	var look_preset := OS.get_environment("SCREENSHOT_LOOK")
	if look_preset != "":
		LookPreset.apply(StringName(look_preset))
	LookStudy.apply_from_environment()
	var scene_name := OS.get_environment("SCREENSHOT_SCENE")
	var scene_path := SCENE_PATH
	match scene_name:
		"menu":
			scene_path = MENU_SCENE_PATH
		"catalog":  # the Units page of the main menu
			scene_path = MENU_SCENE_PATH
		"hud_parts":
			scene_path = HUD_PARTS_SCENE_PATH
		"staff_map":
			scene_path = STAFF_MAP_SCENE_PATH
		"", "battle":
			pass
		"arena":
			scene_path = ARENA_SCENE_PATH
		"terrain_view":
			scene_path = TERRAIN_VIEW_SCENE_PATH
		"buildings":
			scene_path = BUILDING_SHEET_SCENE_PATH
		_:
			_fail(
				(
					"unknown SCREENSHOT_SCENE '%s' (see the header of tools/screenshot.gd)"
					% scene_name
				),
				2
			)
			return
	_is_battle = (
		scene_path == SCENE_PATH
		or scene_path == ARENA_SCENE_PATH
		or scene_path == TERRAIN_VIEW_SCENE_PATH
	)
	_is_staff_map = scene_path == STAFF_MAP_SCENE_PATH
	# The load timeline (TASK-275a) starts here, as SceneLoader starts it in the game.
	LoadTimeline.start().begin(LoadTimeline.SCENE_LOAD)
	var scene: PackedScene = load(scene_path)
	if scene == null:
		_fail("could not load %s" % scene_path, 1)
		return
	var locale := OS.get_environment("SCREENSHOT_LOCALE")
	_battle = scene.instantiate()
	if OS.get_environment("SCREENSHOT_NEAR") == "1" and &"debug_near_layers" in _battle:
		_battle.set(&"debug_near_layers", true)
	if locale != "":
		TranslationServer.set_locale(locale)  # a skirmish is built with its names translated
	var battle_problem := _apply_skirmish()
	if battle_problem == "":
		battle_problem = _apply_battle_start()
	if battle_problem != "":
		_fail(battle_problem, 2)
		return
	var menu_page := OS.get_environment("SCREENSHOT_MENU_PAGE")
	if menu_page == "devtools":
		_battle.set("debug", true)  # the devtools page exists only in a debug run
	if OS.get_environment("SCREENSHOT_SAVES") != "" and &"save_dir" in _battle:
		_battle.set(&"save_dir", OS.get_environment("SCREENSHOT_SAVES"))
	if _is_staff_map:
		_battle.set(&"locale_fixed", OS.get_environment("SCREENSHOT_LOCALE"))
	MenuIntro.played = true  # its moments are asked for with start:<seconds>
	root.add_child(_battle)
	var hud_size := OS.get_environment("SCREENSHOT_HUD_SIZE")
	if hud_size != "":
		HudSize.choose(hud_size.to_int())
	if locale != "":
		TranslationServer.set_locale(locale)
	if not _is_battle:
		_catalog_spec = OS.get_environment("SCREENSHOT_CATALOG") if not _is_battle else ""
		return  # menu and catalog keep processing (the catalog's camera and tweens need it)
	# The scene is set up in _ready; stop its processing so that polled input (Input singleton,
	# mouse position) can't move the camera or add a hover highlight. Rendering continues.
	_battle.process_mode = Node.PROCESS_MODE_DISABLED


## The staff map's window, HUD size and language, and a few frames for its layout, before its state
## is set (then its processing stops).
func _staff_window_ready() -> bool:
	if _staff_waits == 0:
		if DisplayServer.screen_get_size() == _expected_size():
			root.mode = Window.MODE_FULLSCREEN  # as below; the layout then needs its frames
		if OS.get_environment("SCREENSHOT_HUD_SIZE") != "":
			HudSize.choose(OS.get_environment("SCREENSHOT_HUD_SIZE").to_int())  # as the locale
		var staff_locale := OS.get_environment("SCREENSHOT_LOCALE")
		if staff_locale != "":
			TranslationServer.set_locale(staff_locale)  # again: _ready applied the saved one
			(_battle as StaffMap).refresh_texts()
	_staff_waits += 1
	return _staff_waits >= 4


## These scenes show a loading screen for a frame before building.
func _is_ready() -> bool:
	if not bool(_battle.get("is_built")):
		_capture_loading()
		return false
	return not (_first_frame and _is_battle and _plays_first_turn())


## SCREENSHOT_PLAYER=1: Poland's AI moves first, so its turn is played out before the pictures,
## and the ribbon has slid back.
func _plays_first_turn() -> bool:
	if OS.get_environment("SCREENSHOT_PLAYER") != "1":
		return false
	if bool(_battle.call("_is_playing_events")):
		_battle.call("skip_moves")
		_played_until = Time.get_ticks_msec() + FIRST_TURN_TAIL_MS
	var playing := Time.get_ticks_msec() < _played_until
	_battle.process_mode = Node.PROCESS_MODE_INHERIT if playing else Node.PROCESS_MODE_DISABLED
	return playing


func _process(_delta: float) -> bool:
	if _finished:
		return false
	if (_is_battle or _is_staff_map) and not _is_ready():
		return false
	if _first_frame:
		_built_ms = Time.get_ticks_msec()
	if _first_frame and _is_staff_map and _staff_window_ready():
		_first_frame = false
		_apply_staff_map_state(OS.get_environment("SCREENSHOT_STAFF_MAP"))
	if _first_frame and not _is_battle and not _is_staff_map:
		_first_frame = false
		if DisplayServer.screen_get_size() == _expected_size():
			root.mode = Window.MODE_FULLSCREEN  # a title bar would cut a window of the screen's size
		var locale := OS.get_environment("SCREENSHOT_LOCALE")
		if locale != "" and _battle.has_method("refresh_texts"):
			TranslationServer.set_locale(locale)  # again: _ready applied the saved language
			_battle.call("refresh_texts")
		if OS.get_environment("SCREENSHOT_HUD_SIZE") != "":
			HudSize.choose(OS.get_environment("SCREENSHOT_HUD_SIZE").to_int())  # as the locale
		var menu_page := OS.get_environment("SCREENSHOT_MENU_PAGE")
		if OS.get_environment("SCREENSHOT_SCENE") == "catalog":
			menu_page = "units"
		if menu_page != "" and _battle.has_method("show_page"):
			_battle.call("show_page", menu_page)
			_finish_page_map()
		if menu_page == "units":
			_apply_catalog_state(_catalog_spec, _battle.call("page_of", menu_page) as Node)
	if _first_frame and _is_battle:
		_first_frame = false
		LookStudy.add_mist(_battle)
		# Not in a frame measurement: its rows are compared with earlier ones of the same viewport.
		if DisplayServer.screen_get_size() == _expected_size() and not _is_perf_run():
			root.mode = Window.MODE_FULLSCREEN  # a title bar would cut a window of the screen's size
		if OS.get_environment("SCREENSHOT_HUD_SIZE") != "":
			HudSize.choose(OS.get_environment("SCREENSHOT_HUD_SIZE").to_int())
		if OS.get_environment("SCREENSHOT_STREAM") != "":
			# TASK-275m: the map view streams as in play from the first frame on (with LOAD_FULL=0
			# and SCREENSHOT_MEASURE_FRAMES: the frame cost while the rest of the rings fill in).
			(_battle.get("_map_view") as Node).process_mode = Node.PROCESS_MODE_ALWAYS
		if OS.get_environment("SCREENSHOT_ROAD_RING") != "":
			_road_ring_cap = OS.get_environment("SCREENSHOT_ROAD_RING").to_int()
			_road_ring_cap = _road_ring_cap if _road_ring_cap > 1 else ROAD_RING_MAX_MS
			_road_ring_until = Time.get_ticks_msec() + _road_ring_cap
			(_battle.get("_map_view") as Node).process_mode = Node.PROCESS_MODE_ALWAYS
		TerrainMacroDebug.start(_battle)
		if OS.get_environment("SCREENSHOT_FREEZE_CLOUDS") != "":
			# Strict before / after compares: the cloud shadows stop where they are.
			CloudShadows.set_speed(0.0)
		if OS.get_environment("SCREENSHOT_FREEZE_WIND") != "":
			# TASK-242: no sway either (vegetation stands still for tile compares).
			RenderingServer.global_shader_parameter_set(&"wind_strength", 0.0)
		var wreck_unit := OS.get_environment("SCREENSHOT_WRECK")
		if wreck_unit.is_valid_int():  # early, so the smoke has the other frames to rise
			_battle.call("debug_wreck_demo", wreck_unit.to_int())
		for spec in OS.get_environment("SCREENSHOT_ARENA").split(",", false):
			var parts := spec.split(":")  # <owner>:<unit type id>:<col>:<row>
			if parts.size() == 4 and _battle.has_method("debug_place"):
				_battle.call(
					"debug_place", parts[0].to_int(), parts[1], parts[2].to_int(), parts[3].to_int()
				)
		for spec in OS.get_environment("SCREENSHOT_HURT").split(",", false):
			var hurt := spec.split(":")  # <unit id>:<hp> (TASK-293, hp 0 = dies)
			if hurt.size() == 2 and hurt[0].is_valid_int() and hurt[1].is_valid_int():
				_battle.call("debug_hurt", hurt[0].to_int(), hurt[1].to_int())
		var salvo := OS.get_environment("SCREENSHOT_SALVO").split(",")
		if salvo.size() == 2 and salvo[0].is_valid_int() and salvo[1].is_valid_int():
			_battle.call("debug_salvo", salvo[0].to_int(), salvo[1].to_int())
		elif OS.get_environment("SCREENSHOT_SALVO") != "":
			printerr("ERROR: invalid SCREENSHOT_SALVO (expected <attacker id>,<target id>)")
		var move := OS.get_environment("SCREENSHOT_MOVE").split(",")
		if (
			move.size() == 3
			and move[0].is_valid_int()
			and move[1].is_valid_int()
			and move[2].is_valid_int()
		):
			_battle.call("debug_move", move[0].to_int(), move[1].to_int(), move[2].to_int())
		elif OS.get_environment("SCREENSHOT_MOVE") != "":
			printerr("ERROR: invalid SCREENSHOT_MOVE (expected <unit id>,<direction 0-5>,<tiles>)")
	if _road_ring_until == 0 or _road_ring_done():
		_frames_left -= 1
	if _frames_left == 3 and _is_battle:
		# Decals need a few frames in the renderer's cluster before they show.
		_place_platoon()
		var marks_unit := OS.get_environment("SCREENSHOT_MARKS")
		if marks_unit.is_valid_int():
			_battle.call("debug_marks_demo", marks_unit.to_int())
	if _frames_left == 1 and _is_battle:
		_apply_debug_selection()
	if _frames_left <= 0:
		if _measure_left > 0:
			_measure_frame()
			return false
		if _is_battle and OS.get_environment("SCREENSHOT_PROFILE") != "":
			if _profile == null:
				_profile = PerfProfile.new(root, _battle, OS.get_environment("SCREENSHOT_PROFILE"))
			if not _profile.step():
				return false
		if _is_battle and not (_suite_done() and _hud_ribbon_done()):
			return false
		_finished = true
		_capture()
	return false


func _suite_done() -> bool:
	return OS.get_environment("SCREENSHOT_SUITE") == "" or _suite_step()


func _hud_ribbon_done() -> bool:
	if OS.get_environment("SCREENSHOT_HUD_RIBBON") == "":
		return true
	if _hud_ribbon == null:
		_hud_ribbon = HudRibbonProbe.new(root)
	return _hud_ribbon.step()


## One frame of the frame suite; true once every view is timed (false while it runs or failed).
func _suite_step() -> bool:
	if _suite == null:
		_hide_screen_layers()  # also while it is timed: what that layer costs
		_suite = PerfSuite.new(root, _battle, OS.get_environment("SCREENSHOT_SUITE"))
		if _suite.error != "":
			_fail("SCREENSHOT_SUITE: %s" % _suite.error, 2)
			return false
	Engine.max_fps = 0  # FramePacing caps a focused window at 60 FPS
	return _suite.step()


## Times one frame (the wall time since the previous _process call); prints the summary after the
## last one: "Frame time: avg X ms, max Y ms over N frames".
func _measure_frame() -> void:
	# The battle's FramePacing caps a focused window at 60 FPS (and an unfocused one at 5) from its
	# _ready and on focus changes; keep the probe uncapped or it only measures the cap.
	Engine.max_fps = 0
	_pan_step()
	var now := Time.get_ticks_usec()
	if _measure_last_usec == 0:
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	if _measure_last_usec > 0:
		_measure_samples.append(now - _measure_last_usec)
		var rid := root.get_viewport_rid()
		_measure_gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(rid)
		_measure_cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(rid)
		_measure_left -= 1
	_measure_last_usec = now
	if _measure_left > 0:
		return
	var total := 0
	var worst := 0
	var over_25 := 0
	var over_33 := 0
	for sample in _measure_samples:
		total += sample
		worst = maxi(worst, sample)
		over_25 += 1 if sample > 25000 else 0
		over_33 += 1 if sample > 33333 else 0
	print(
		(
			"Frame time: avg %.2f ms, max %.2f ms over %d frames"
			% [total / 1000.0 / _measure_samples.size(), worst / 1000.0, _measure_samples.size()]
		)
	)
	print(
		(
			"Render: %d draws, %d k tris, GPU %.2f ms, render CPU %.2f ms (avg)"
			% [
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
				_measure_gpu_ms / _measure_samples.size(),
				_measure_cpu_ms / _measure_samples.size(),
			]
		)
	)
	print("Frame spikes: %d over 25 ms, %d over 33 ms" % [over_25, over_33])


## SCREENSHOT_PAN=<yaw>;<distance> (with SCREENSHOT_MEASURE_FRAMES): the timed frames sweep the
## camera west to east across the map (BattleController.debug_pan), chunks streaming as in play.
func _pan_step() -> void:
	if _is_staff_map and OS.get_environment("SCREENSHOT_PAN") == "map":
		var swept := float(_measure_total - _measure_left) / maxi(_measure_total, 1)
		(_battle as StaffMap).debug_sweep(swept)
		return
	var spec := OS.get_environment("SCREENSHOT_PAN").split(";")
	if spec.size() != 2 or not _is_battle:
		return
	var done := _measure_total - _measure_left
	_battle.call(
		"debug_pan",
		done / float(maxi(_measure_total, 1)),
		deg_to_rad(spec[0].to_float()),
		spec[1].to_float()
	)


## SCREENSHOT_PLAYER=1 leads the other side (Russia); SCREENSHOT_VEHICLES=1 starts the battle at
## vehicle level (about 60 units, with SCREENSHOT_SCENARIO=contact_battle).
## SCREENSHOT_LOADING_STAGE=<stage>[:<ms>] (TASK-276) saves the loading screen instead of the
## built scene, <ms> (default 0) after that load timeline stage began running (e.g. chunk_prebuild:
## 3000 in the terrain viewer, whose loading screen shows the live load log), and quits.
func _capture_loading() -> void:
	var spec := OS.get_environment("SCREENSHOT_LOADING_STAGE").split(":")
	var timeline := LoadTimeline.active
	if spec[0] == "" or _loading_grabbed or timeline == null or not timeline.is_open(spec[0]):
		return
	var now := Time.get_ticks_msec()
	if _loading_seen < 0:
		_loading_seen = now
	if spec.size() > 1 and now - _loading_seen < spec[1].to_int():
		return
	_loading_grabbed = true
	var panel := _battle.find_child("LoadLogPanel", true, false)
	if panel != null:
		panel.call("refresh")  # the scene does not process in a screenshot run
	if await _grab_and_save(_output):
		quit(0)


func _capture() -> void:
	# The FPS readout is a dev aid; keep it out of screenshots (it shows zeros without a frame
	# loop).
	var fps := _battle.find_child("FpsCounter", true, false) as Control
	if fps != null:
		fps.visible = false
	# Before the first frame too: the anti-aliasing would keep a trace of what is hidden later.
	_hide_screen_layers()
	var shots := OS.get_environment("SCREENSHOT_SHOTS").strip_edges()
	if shots == "":
		if await _grab_and_save(_output):
			quit(0)
		return
	# Gallery: one process, one PNG per state (<output without .png>_<state>.png). The states
	# accumulate in the listed order, so put replacing ones (banner, targeting) last.
	var base := _output.get_basename()
	var staff_shots := 0
	for shot in shots.split(","):
		var parts := shot.strip_edges().split(":")
		var state := parts[0]
		var argument := parts[1] if parts.size() > 1 else ""
		var suffix := state
		if state == "view" or state == "pan":
			if not await _apply_view_shot(state, argument):
				return
			suffix = "%s_%s" % [state, argument]
		elif state in ["at", "salvo", "brigade"]:
			var applies := {
				"at": _apply_at_shot, "salvo": _apply_salvo_shot, "brigade": _show_brigade
			}
			if not await (applies[state] as Callable).call(argument):
				return
			suffix = "%s_%s" % [state, argument.replace(";", "_")]
		elif state == "page":  # <menu page>[;<HUD size>], see SCREENSHOT_MENU_PAGE
			await _show_menu_page(argument)
			suffix = "%s_%s" % [state, argument.replace(";", "_")]
		elif state == "staff":  # tokens of SCREENSHOT_STAFF_MAP joined by "+", on top of the state
			staff_shots += 1
			_apply_staff_map_state(shot.strip_edges().trim_prefix("staff:").replace("+", ","))
			for _i in GALLERY_SETTLE_FRAMES:
				await process_frame
			suffix = "staff_%d" % staff_shots
		elif state == "moment" or state == "start":
			await _show_menu_moment(state, argument.to_float())
			suffix = "%s_%s" % [state, argument]
		elif state == "seq" or state == "zoom":
			var capture := _sequence_shot if state == "seq" else _zoom_shot
			if not await capture.call(argument, base):
				return
			continue
		elif not _apply_gallery_state(state, argument):
			_fail("unknown SCREENSHOT_SHOTS state '%s' (see the header)" % state, 2)
			return
		else:
			if (
				state
				in [
					"fire",
					"order",
					"deploy",
					"move",
					"pair",
					"point",
					"result",
					"report",
					"platoon",
					"box"
				]
			):
				suffix = "%s_%s" % [state, argument.replace(";", "_")]  # several menus per run
			for _i in GALLERY_SETTLE_FRAMES:
				await process_frame
			if state == "deploy" and argument == "start" and _battle.get(&"skirmish") != null:
				await _play_to_own_turn()
		if not await _grab_and_save("%s_%s.png" % [base, suffix]):
			return
	quit(0)


## After "deploy:start" of a skirmish: plays the events until the player may act (when the enemy
## attacks it moves first), at most OWN_TURN_MAX_MS, and prints how long it took.
func _play_to_own_turn() -> void:
	var started := Time.get_ticks_msec()
	_battle.process_mode = Node.PROCESS_MODE_ALWAYS
	while not _battle.call(&"_input_allowed") and Time.get_ticks_msec() - started < OWN_TURN_MAX_MS:
		_battle.call(&"skip_moves")
		await process_frame
	for _i in GALLERY_SETTLE_FRAMES:
		await process_frame
	_battle.process_mode = Node.PROCESS_MODE_DISABLED
	print("Skirmish: the player's turn after %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))


## SCREENSHOT_SHOTS=moment:<seconds> with SCREENSHOT_SCENE=menu: the moving map as it is that long
## after the menu opened; start:<seconds>: the start of the game at that second.
func _show_menu_moment(state: String, seconds: float) -> void:
	var living := (_battle.get("_backdrop") as MenuBackdrop).living
	living.set_process(false)
	living.show_moment(seconds)
	_end_menu_start()
	var intro: MenuIntro = null
	if state == "start":
		intro = MenuIntro.new(_battle.get("_menu") as Control, _battle.get("_logo") as Control)
		_battle.add_child(intro)
		intro.set_process(false)
		intro.show_moment(seconds)
	for _i in GALLERY_SETTLE_FRAMES:
		await process_frame


## Takes away the start sequence of the shot before.
func _end_menu_start() -> void:
	for child in _battle.get_children():
		if child is MenuIntro:
			(child as MenuIntro).finish()


## SCREENSHOT_SKIRMISH_SAVED=<n>: that many saved brigades on the Skirmish page, the ready-made ones
## of both sides in turn under made-up names.
func _save_sample_brigades(count: int, dir: String) -> void:
	var names: Array[String] = ["Iron Bridge", "Old Guard", "River Line", "Night Watch", "Amber"]
	var ready := ReadyBrigades.shipped().brigades
	for i in count:
		var template := BrigadeTemplate.create(
			"%s %d" % [names[i % names.size()], i + 1], ready[i % ready.size()].brigade()
		)
		BrigadeStore.save(template, dir)


## SCREENSHOT_SHOTS=page:<name>[;<HUD size>[;<own|enemy>]],... with SCREENSHOT_SCENE=menu: pages of
## the main menu in one run; "home" is the menu without a page; own / enemy = the Skirmish page with
## the choice of that brigade open.
func _show_menu_page(argument: String) -> void:
	_end_menu_start()
	var parts := argument.split(";")
	HudSize.choose(parts[1].to_int() if parts.size() > 1 else HudSize.DEFAULT)
	if _battle.has_method("close_builder"):
		_battle.call("close_builder")  # a brigade shot before may have left it open
	_battle.call("show_page", "" if parts[0] == "home" else parts[0])
	if parts.size() > 2 and parts[0] == "skirmish":
		(_battle.call("page_of", "skirmish") as Node).call("open_picker", parts[2] == "enemy")
	_finish_page_map()
	for _i in MENU_SETTLE_FRAMES:
		await process_frame


## The Skirmish page reads its map on a worker: a picture waits for it.
func _finish_page_map() -> void:
	if String(_battle.call("page")) == "skirmish":
		(_battle.call("page_of", "skirmish") as Node).call("finish_map")


## SCREENSHOT_SHOTS=brigade:<state>[;<HUD size>],... with SCREENSHOT_SCENE=menu: states of the
## brigade builder (tools/screenshot_brigade.gd: empty, filled, drag, replace, out, over, russia,
## open, delete, ask, taken, broken, fight).
func _show_brigade(argument: String) -> bool:
	_end_menu_start()
	var parts := argument.split(";")
	if parts.size() > 1:
		HudSize.choose(parts[1].to_int())
	if _is_battle or not BrigadeShots.apply(_battle, parts[0]):
		_fail("unknown brigade state '%s' (see tools/screenshot_brigade.gd)" % parts[0], 2)
		return false
	for _i in MENU_SETTLE_FRAMES:
		await process_frame
	return true


func _apply_gallery_state(state: String, argument: String) -> bool:
	if not _is_battle:
		return false
	match state:
		"hover":
			_battle.call("debug_hover_unit", argument.to_int())
		"select":
			_battle.call("debug_select_and_hover", argument.to_int())
		"hex":  # hex:<col>-<row> or hex:rail – the terrain strip of a hovered tile (TASK-299)
			_battle.call("debug_hover_hex", argument)
		"toast", "targeting", "banner", "pause", "leave", "settings":
			_battle.call("debug_notice", state)
		"minimap_big":  # M: the whole map (TASK-346d); again = the corner map
			(_battle.get("_hud") as BattleHud).minimap().toggle_big()
		"enemy":  # the enemy's turn with two shots told (TASK-346d)
			_battle.call("debug_enemy_turn")
		"fire", "order":
			return _apply_orders_state(state, argument)
		"platoon":  # <unit>[;move;<m east>;<m south> | ;fire;<enemy> | ;pick | ;done] (TASK-361)
			_battle.call("debug_platoon", argument.split(";"))
		"box":  # <x>;<y>;<x>;<y>[;held | ;<m east>;<m south>] on the screen (TASK-290)
			_battle.call("debug_box", argument.split(";"))
		"deploy":  # the deployment phase (TASK-210); in a skirmish the briefing is closed first
			if _battle.get(&"skirmish") != null:
				(_battle.get(&"_briefing") as BattleBriefing).close()
			_battle.call("debug_deployment", argument)
		"move":  # <unit>-<track or a refusal code of MovePreviewModel>
			var parts := argument.split("-")
			_battle.call("debug_hover_move", parts[0].to_int(), StringName(parts[-1]))
		"point":  # <unit>;<x>;<z> – the unit selected, a world point under the cursor (TASK-346e)
			var spot := argument.split(";")
			if spot.size() != 3:
				return false
			_battle.call(
				"debug_hover_point",
				spot[0].to_int(),
				Vector2(spot[1].to_float(), spot[2].to_float())
			)
		"pair":  # <unit>-<own unit put beside it and clicked>
			var ids := argument.split("-")
			_battle.call("debug_click_pair", ids[0].to_int(), ids[-1].to_int())
		"stop":  # the mark of an interrupted move of a unit (TASK-211)
			_battle.call("debug_stop_mark", argument.to_int())
		"result":
			_battle.call("debug_result", argument if argument != "" else "victory")
		"briefing":
			_battle.call("debug_campaign", "")
		"report":
			_battle.call("debug_campaign", argument if argument != "" else "victory")
		_:
			return false
	return true


## at:<x>;<z>;<yaw degrees>;<distance> (TASK-234 shadow pairs): like SCREENSHOT_FOCUS for one shot
## of the gallery (any distance), then the view settles. False (run failed) on a malformed argument.
func _apply_at_shot(argument: String) -> bool:
	var focus := ScreenshotOptions.parse_focus(argument.replace(";", ","))
	if focus["error"] != "":
		_fail("SCREENSHOT_SHOTS at:%s (expected at:<x>;<z>;<yaw>;<distance>)" % argument, 2)
		return false
	var distance := float(focus["distance"])
	if distance < CameraMath.MIN_DISTANCE:
		_battle.call("debug_min_camera_distance", distance)
	_battle.call(
		"debug_focus_point", focus["target"], deg_to_rad(float(focus["yaw_degrees"])), distance
	)
	for _i in VIEW_SETTLE_FRAMES:
		await process_frame
	return true


## seq:<x>;<z>;<yaw degrees>;<distance>;<frames>;<step m> (TASK-317g): settles there like at:, then
## moves the camera sideways by the step every frame (0: a still camera) and keeps every frame; they
## are saved afterwards, so that saving does not stretch the time between them.
func _sequence_shot(argument: String, base: String) -> bool:
	var parts := argument.split(";")
	if parts.size() != 6 or parts[4].to_int() < 1:
		_fail("SCREENSHOT_SHOTS seq:%s needs 6 values" % argument, 2)
		return false
	if not await _apply_at_shot(";".join(parts.slice(0, 4))):
		return false
	var target := Vector2(parts[0].to_float(), parts[1].to_float())
	var yaw := deg_to_rad(parts[2].to_float())
	var right := root.get_camera_3d().global_basis.x
	var step := Vector2(right.x, right.z).normalized() * MapScale.to_units(parts[5].to_float())
	var images: Array[Image] = []
	for _i in parts[4].to_int():
		target += step
		_battle.call("debug_focus_point", target, yaw, parts[3].to_float())
		_hide_screen_layers()
		await RenderingServer.frame_post_draw
		images.append(root.get_texture().get_image())
	DirAccess.make_dir_recursive_absolute(base.get_base_dir())
	for k in images.size():
		images[k].save_png("%s_seq_%s_%s_%s_%02d.png" % [base, parts[0], parts[3], parts[5], k])
	print("Sequence saved: %d frames of %s" % [images.size(), argument])
	return true


## salvo:<attacker id>-<target id>-<frames>[;<x>;<z>;<yaw degrees>;<distance>] (TASK-302): moves the
## camera like at: (when given), then plays that attack view-only (debug_salvo) and captures it that
## many frames later – the short effects of an infantry attack. False on a malformed argument.
func _apply_salvo_shot(argument: String) -> bool:
	var parts := argument.split(";")
	var numbers := parts[0].split("-")
	if numbers.size() != 3 or (parts.size() != 1 and parts.size() != 5):
		_fail("SCREENSHOT_SHOTS salvo:%s (see the header)" % argument, 2)
		return false
	if parts.size() == 5 and not await _apply_at_shot(";".join(parts.slice(1))):
		return false
	_battle.call("debug_salvo", numbers[0].to_int(), numbers[1].to_int())
	for _i in maxi(numbers[2].to_int(), 1):
		await process_frame
	return true


## zoom:<x>;<z>;<yaw degrees>;<from distance>;<to distance>;<frames>;<captures> (TASK-245): jumps
## to the first distance and lets it settle, then zooms to the second over `frames` frames
## (geometric steps, as a held zoom key, the chunks streaming as in play) and captures `captures`
## frames mid-move, the last one on arrival, as <out>_zoom_<k>.png (k = 1..captures). False (run
## failed) on a malformed argument.
func _zoom_shot(argument: String, base: String) -> bool:
	var parts := argument.split(";")
	if parts.size() != 7:
		_fail("SCREENSHOT_SHOTS zoom:%s (expected 7 values, see the header)" % argument, 2)
		return false
	var target := Vector2(parts[0].to_float(), parts[1].to_float())
	var yaw := deg_to_rad(parts[2].to_float())
	var from := parts[3].to_float()
	var to := parts[4].to_float()
	var frames := maxi(parts[5].to_int(), 1)
	var captures := clampi(parts[6].to_int(), 1, frames)
	if from <= 0.0 or to <= 0.0:
		_fail("SCREENSHOT_SHOTS zoom:%s (distances must be > 0)" % argument, 2)
		return false
	_battle.call("debug_min_camera_distance", minf(minf(from, to), CameraMath.MIN_DISTANCE))
	_battle.call("debug_focus_point", target, yaw, from)
	for _i in VIEW_SETTLE_FRAMES:
		await process_frame
	# As the zoom key moves the camera: chunks stream within their frame budget as in play
	# (debug_focus_point would build every chunk at once).
	var taken := 0
	for frame in range(1, frames + 1):
		var t := float(frame) / frames
		_battle.call("debug_move_camera", target, yaw, from * pow(to / from, t))
		if frame * captures >= (taken + 1) * frames:
			taken += 1
			if not await _grab_and_save("%s_zoom_%d.png" % [base, taken]):
				return false
		else:
			await process_frame
	return true


## view:<name> / pan:<name> (TASK-231 AA comparison): jumps to that view of tools/perf_views.json
## and lets it settle; pan (views with a focus) then moves the camera sideways for PAN_FRAMES
## frames, so the capture is taken mid-move (temporal AA ghosting). False (run failed) otherwise.
func _apply_view_shot(state: String, view_name: String) -> bool:
	var view := PerfSuite.find_view(
		FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH),
		OS.get_environment("SCREENSHOT_SCENARIO"),
		view_name
	)
	if view.is_empty():
		_fail("SCREENSHOT_SHOTS %s: no view '%s' in tools/perf_views.json" % [state, view_name], 2)
		return false
	var focus: Array = view.get("focus", [])
	var target := Vector2.ZERO
	var yaw := 0.0
	var distance := 0.0
	if focus.size() == 4:
		target = Vector2(float(focus[0]), float(focus[1]))
		yaw = deg_to_rad(float(focus[2]))
		distance = float(focus[3])
		if distance < CameraMath.MIN_DISTANCE:
			_battle.call("debug_min_camera_distance", distance)
		_battle.call("debug_focus_point", target, yaw, distance)
	for _i in VIEW_SETTLE_FRAMES:
		await process_frame
	if state == "view":
		return true
	if focus.size() != 4:
		_fail("SCREENSHOT_SHOTS pan: view '%s' has no focus to pan from" % view_name, 2)
		return false
	var camera := root.get_camera_3d()
	for _i in PAN_FRAMES:
		var right := Vector3.RIGHT
		if camera != null:
			right = camera.global_basis.x
		var step := Vector2(right.x, right.z).normalized() * distance * PAN_STEP
		target += step
		_battle.call("debug_focus_point", target, yaw, distance)
		await process_frame
	return true


## The orders of a unit (TASK-346e, <out>_<state>_<argument>.png). fire:<own>-<enemy>: the unit aims
## at that enemy where it stands (SCREENSHOT_PUT places both). order:<unit>;<order>[;<enemy>] or
## order:<unit>;<order>;<dx>;<dz>: the unit takes up the order (smoke, blind_fire, scoot,
## fire_support with unit 0), aimed at the enemy or at the point that many metres east and south of
## the unit.
func _apply_orders_state(state: String, argument: String) -> bool:
	var parts := argument.split("-" if state == "fire" else ";")
	if parts.size() < 2 or not parts[0].is_valid_int():
		printerr("ERROR: SCREENSHOT_SHOTS %s:%s (see tools/screenshot.gd)" % [state, argument])
		return false
	var action := BattleOrdersModel.FIRE if state == "fire" else StringName(parts[1])
	var target := -1
	var offset: Variant = null
	if state == "fire":
		target = parts[1].to_int()
	elif parts.size() == 3:
		target = parts[2].to_int()
	elif parts.size() == 4:
		offset = Vector2(parts[2].to_float(), parts[3].to_float())
	_battle.call("debug_order", parts[0].to_int(), action, target, offset)
	return true


## Waits for the current frame to be drawn, then validates and saves it. Fails the run on error.
func _grab_and_save(path: String) -> bool:
	_hide_debug_layers()
	_hide_screen_layers()
	_print_picks()
	if OS.get_environment("SCREENSHOT_HIDE") != "":
		await process_frame
	# Wait until the current frame has really been drawn, otherwise the texture may be stale.
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("could not read the viewport texture", 1)
		return false
	var expected := _expected_size()
	if image.get_size() != expected:
		if _is_perf_run():
			# The desktop may be smaller than the window asked for: the timings are still valid.
			print("NOTE: the window is %s, not %s" % [image.get_size(), expected])
		else:
			_fail("screenshot is %s, expected %s" % [image.get_size(), expected], 1)
			return false
	if ScreenshotImage.is_blank(image):
		_fail("blank screenshot", 1)
		return false
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var error := image.save_png(path)
	if error != OK:
		_fail("could not save '%s' (%s)" % [path, error_string(error)], 1)
		return false
	if OS.get_environment("SCREENSHOT_BORDER") == "1":
		_write_border(path, image.get_size())
	print("Screenshot saved: ", path)
	print(
		(
			"Timing: engine + scripts %.1f s, scene built %.1f s, saved %.1f s; video memory %d MB"
			% [
				_script_ms / 1000.0,
				_built_ms / 1000.0,
				Time.get_ticks_msec() / 1000.0,
				Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
			]
		)
	)
	return true


## A timing run (frame probe, breakdown or suite): the PNG is a by-product.
## SCREENSHOT_BORDER=1 (TASK-228): next to every PNG writes `<name>.border.json`, the outer hex
## edges
## of the map projected with the render camera (image pixels, chained into loops, "o" = the unit
## pixel direction of the outside); `tools/border_seam.sh --measure <png>` compares the luminance of
## 32 px strips on both sides of it.
func _write_border(path: String, image_size: Vector2i) -> void:
	var camera := root.get_camera_3d()
	var map: Object = _battle.get("_map_view")
	var sim: Object = _battle.get("_sim")
	if camera == null or map == null or sim == null:
		printerr("SCREENSHOT_BORDER: no camera, map view or simulation")
		return
	var size := float(map.get("hex_size"))
	var coords: Array[Vector2i] = []
	coords.assign(sim.get("state").grid.coords())
	var scale := Vector2(image_size) / Vector2(root.get_visible_rect().size)
	var loops := BorderSeam.project_loops(
		BorderSeam.boundary_loops(coords, size),
		camera,
		func(x: float, z: float) -> float: return float(map.call("visible_ground_height", x, z)),
		scale
	)
	var out: Array = []
	for loop: Array in loops:
		var edges: Array = []
		for e: Variant in loop:
			if e == null:
				edges.append(null)
			else:
				(
					edges
					. append(
						{
							"a": [(e["a"] as Vector2).x, (e["a"] as Vector2).y],
							"b": [(e["b"] as Vector2).x, (e["b"] as Vector2).y],
							"o": [(e["o"] as Vector2).x, (e["o"] as Vector2).y],
						}
					)
				)
		out.append(edges)
	var json_path := path.get_basename() + ".border.json"
	var file := FileAccess.open(json_path, FileAccess.WRITE)
	if file == null:
		printerr("SCREENSHOT_BORDER: could not write ", json_path)
		return
	file.store_string(JSON.stringify({"size": [image_size.x, image_size.y], "loops": out}))
	print("Border saved: ", json_path)


## SCREENSHOT_PICK=<px>;<py>,... (TASK-245): prints the world point (x, z) under those pixels of the
## capture (the ray against the drawn ground), to turn a spot in a screenshot into an at: shot.
func _print_picks() -> void:
	var camera := root.get_camera_3d()
	if camera == null:
		return
	var scale := Vector2(root.get_visible_rect().size) / Vector2(_expected_size())
	for spec in OS.get_environment("SCREENSHOT_PICK").split(",", false):
		var xy := spec.split(";")
		var pixel := Vector2(xy[0].to_float(), xy[1].to_float()) * scale
		var origin := camera.project_ray_origin(pixel)
		var ray := camera.project_ray_normal(pixel)
		if ray.y >= 0.0:
			continue
		var hit := origin + ray * (-origin.y / ray.y)
		var map: Object = _battle.get("_map_view")
		if map != null:
			# March along the ray to the drawn ground (steps of 2 units, then halving).
			var t := 0.0
			var step := 2.0
			for _i in 400:
				var p := origin + ray * (t + step)
				if p.y < float(map.call("visible_ground_height", p.x, p.z)):
					if step < 1.0e-3:
						break
					step *= 0.5
				else:
					t += step
			hit = origin + ray * t
		print(
			(
				"SCREENSHOT_PICK %s -> world %.2f;%.2f (%.0f m from the camera)"
				% [spec, hit.x, hit.z, origin.distance_to(hit) * MapScale.metres_per_unit]
			)
		)


## SCREENSHOT_PLATOON (header): the view-only units of a study picture.
## When some of them drive, the picture waits for their dust.
func _place_platoon() -> void:
	var drives := false
	if _platoon_placed:
		return
	_platoon_placed = true
	for spec in OS.get_environment("SCREENSHOT_PLATOON").split(",", false):
		var type_id := StringName(spec.get_slice(":", 0))
		var v := spec.get_slice(":", 1).split_floats(";")
		if v.size() < 3:
			printerr("ERROR: invalid SCREENSHOT_PLATOON entry '%s'" % spec)
			continue
		v.resize(5)
		_battle.call("debug_unit", type_id, Vector2(v[0], v[1]), deg_to_rad(v[2]), v[3], v[4])
		drives = drives or v[4] > 0.0
	if drives:
		_frames_left = PLATOON_DUST_FRAMES


## SCREENSHOT_HIDE=<prefix>,... (TASK-245): hides every 3D node of the battle whose name starts with
## one of the prefixes before a capture (which layer draws a stray polygon: ForestImpostors_,
## ForestShell, ForestFull_, ShrubsNear_, ShrubImpostors_, TreeImpostors, ...).
func _hide_debug_layers() -> void:
	var prefixes := OS.get_environment("SCREENSHOT_HIDE").split(",", false)
	if prefixes.is_empty():
		return
	var hidden: Array[String] = []
	for node: Node in root.find_children("*", "Node3D", true, false):
		for prefix in prefixes:
			if String(node.name).begins_with(prefix.strip_edges()):
				(node as Node3D).visible = false
				if hidden.size() < 12:
					hidden.append(String(node.name))
				break
	print("SCREENSHOT_HIDE: hid %s" % [hidden])


## SCREENSHOT_CLEAN=<hud|panels|decor|units|markers>,... (TASK-317a): takes the whole HUD, its
## panels, the units or their markers out of the capture and of a suite run (what they cost).
func _hide_screen_layers() -> void:
	if not _is_battle:
		return
	for layer in OS.get_environment("SCREENSHOT_CLEAN").split(",", false):
		match layer:
			"hud":
				(_battle.get("_hud_root") as Control).visible = false
			"panels":
				for panel: Node in (_battle.get("_hud_root") as Control).get_children():
					if panel is Control:
						(panel as Control).visible = false
			"decor":  # kept for the recorded rows; the battle has none since TASK-346d
				pass
			"units":
				for view: Node in _battle.find_children("*", "UnitView", true, false):
					(view as Node3D).visible = false
			"markers":
				for view: Node in _battle.find_children("*", "UnitView", true, false):
					(view as UnitView).hide_markers()
			_:
				printerr("ERROR: unknown SCREENSHOT_CLEAN layer '%s'" % layer)


func _is_perf_run() -> bool:
	return (
		OS.get_environment("SCREENSHOT_MEASURE_FRAMES") != ""
		or OS.get_environment("SCREENSHOT_PROFILE") != ""
		or OS.get_environment("SCREENSHOT_SUITE") != ""
		or OS.get_environment("SCREENSHOT_HUD_RIBBON") != ""
	)


func _expected_size() -> Vector2i:
	var spec := OS.get_environment("SCREENSHOT_RESOLUTION")
	var parts := (spec if spec != "" else DEFAULT_RESOLUTION).split("x")
	return Vector2i(parts[0].to_int(), parts[1].to_int()) if parts.size() == 2 else Vector2i.ZERO


func _fail(message: String, exit_code: int) -> void:
	_finished = true
	printerr("ERROR: ", message)
	quit(exit_code)


## Debug aid: SCREENSHOT_CAMERA=<unit id>,<yaw degrees>,<distance> points the camera at a unit's
## tile (e.g. the README shot, tools/readme_screenshot.sh); unset = the default overview camera.
## SCREENSHOT_FOCUS=<x>,<z>,<yaw degrees>,<distance> points the camera at a world point instead
## (ignored when SCREENSHOT_CAMERA is set).
## SCREENSHOT_HUD_RIBBON=1 times the HUD v4 ribbon with and without blur over the battle view
## (HudRibbonProbe) and prints HUD_RIBBON lines; the picture then shows the blurred ribbon.
## SCREENSHOT_SUITE=<group of tools/perf_views.json> times that group's views in one run and
## prints SUITE_ROW lines (tools/perf.sh --suite; the map and scenario come from
## SCREENSHOT_SCENARIO, set by perf.sh).
## SCREENSHOT_STRESS=1 builds the frame suite's crowded battlefield (the stress view of
## tools/perf_views.json: camera and StressBattle) before the capture; it is planned on the
## Suwalki map: SCREENSHOT_SCENARIO=suwalki_battle.
## SCREENSHOT_MEASURE_FRAMES=<N> times N frames after the warm-up (vsync off) and prints
## "Frame time: avg X ms, max Y ms over N frames" before the capture.
## SCREENSHOT_PUT=<unit id>:<x>;<z>,... (TASK-346e) stands units at world points (SCREENSHOT_PICK
## finds them) before the first shot: a debug-only change of the state, to set up a duel.
## SCREENSHOT_FOV=<degrees> narrows the camera's field of view (a tele close-up of effects that are
## tiny at the closest camera distance, e.g. salvo backblast; the default is the game's fov).
## SCREENSHOT_PITCH_OFFSET=<radians> adds a camera tilt offset (needs SCREENSHOT_CAMERA).
## SCREENSHOT_MIN_DISTANCE=<world units, 0.05-7> lets SCREENSHOT_CAMERA / SCREENSHOT_FOCUS go
## closer than the game's zoom limit (CameraMath.MIN_DISTANCE, 25 m = 0.173 since TASK-267;
## only values below it have an effect),
## e.g. SCREENSHOT_MIN_DISTANCE=0.1 SCREENSHOT_CAMERA=2,-40,0.1.
## SCREENSHOT_LOOK=<current|muted_summer|early_autumn|overcast> is applied in _initialize.
## SCREENSHOT_MARKS=<unit id> draws demo ground decals (tracks, craters, scorch) around that
## unit's tile (TASK-058), without animation.
## SCREENSHOT_PLATOON=<unit type>:<x>;<z>;<yaw degrees>[;<trail metres>[;<speed m/s>]],...
## (TASK-317f) stands view-only units at world points (SCREENSHOT_PICK finds them), with their
## tracks behind them and, with a speed, the dust of driving; types from the battle's rosters.
## SCREENSHOT_WRECK=<unit id> destroys that unit's view on the first frame (TASK-065: burnt hulk,
## turret askew, smoke; use --frames=200 or more to see the column).
## SCREENSHOT_HURT=<unit id>:<hp>,... (TASK-293) shows those units with the vehicle-level damage
## look, view-only: a squad shows soldiers per HP (the fallen lie on the ground), a vehicle at or
## below half its element HP smokes lightly; hp 0 = the unit dies (vehicle: wreck, squad: lies
## down). Needs the units to exist, so use it with SCREENSHOT_ARENA.
## SCREENSHOT_SCENE=arena SCREENSHOT_ARENA=<owner>:<unit type id>:<col>:<row>,... places units on
## the dev arena (unit ids 1, 2, ... in that order), e.g. SCREENSHOT_SCENE=arena
## SCREENSHOT_ARENA=0:k9_thunder:3:5,1:2s19_msta_s:9:5 SCREENSHOT_SALVO=1,2.
## SCREENSHOT_SALVO=<attacker id>,<target id> plays that rocket launcher's volley at the target
## view-only from the first frame (TASK-074: aim, ripple salvo, HP steps; no command, no state
## change); --frames=N picks the moment (≈ N / 60 s in, the aim takes 2-3 s before the first
## launch), e.g. SCREENSHOT_SALVO=4,9 SCREENSHOT_FOCUS=... tools/screenshot.sh --frames=200.
## SCREENSHOT_MOVE=<unit id>,<direction 0-5>,<steps of 250 m> plays a view-only move of it from the
## first frame (TASK-064 dust and exhaust, tracks; no command, no state change); --frames=N picks
## the moment (≈ N / 60 s in), e.g. SCREENSHOT_MOVE=2,0,3 tools/screenshot.sh --frames=120.
## SCREENSHOT_HOVER_UNIT=<unit id> hovers that unit (with a unit selected: the hit chance or
## why it cannot be hit).
## SCREENSHOT_NOTICE=<toast|targeting|banner|loading> shows that HUD notice (TASK-080).
## SCREENSHOT_LOADING_STAGE=<stage>[:<ms>] (TASK-276) saves the loading screen <ms> after that load
## timeline stage began instead of the built scene (the terrain viewer: its live load log).
## SCREENSHOT_SHOTS=<state>[:<unit id>],... captures several HUD states in one run (one PNG each,
## <out>_<state>.png): hover:<id>, select:<id>, hex:<col>-<row> / hex:rail (hovered tile: the
## line of facts; rail = a station or other railway hex), toast, targeting, banner (who moves),
## enemy (the enemy's turn, two shots told), minimap_big (the whole map; again = the corner map),
## result:<victory|defeat|draw> (the result screen of a single battle with made-up losses),
## briefing and report:<victory|defeat|draw> (TASK-094c campaign battle: the commander's briefing on
## a demo mission, the mission line, the result screen with Back to the map),
## pause / settings / leave (the pause panel, its settings page, its leave question; put them after
## the other states, they stay open),
## fire:<unit>-<enemy> (aimed at, with the forecast or why not), order:<unit>;<order>[;<enemy>] or
## order:<unit>;<order>;<metres east>;<metres south> (smoke, blind_fire, scoot; fire_support with
## unit 0; TASK-346e, see _apply_orders_state), point:<unit>;<x>;<z> (its move to that world point),
## move:<unit>-track (the planned move with the biggest detour) / move:<unit>-<refusal> (the nearest
## point refused as water, too_close, out_of_reach, ...; TASK-210), pair:<unit>-<other> (own unit
## <other> put beside <unit> and its model clicked), deploy:<area|clear|partial|moved|placed|
## vehicle|too_close|blocked_ground|outside_area|start> (the deployment phase, on in a run that
## lists such a shot: partial = half the platoons placed, the next in hand; placed = all placed),
## platoon:<unit>[;move;<metres east>;<metres south> | ;fire;<enemy> | ;pick | ;done] (the unit's
## platoon takes the orders and points there, or this unit alone; done = nobody can act any more;
## TASK-361), box:<x>;<y>;<x>;<y>[;held | ;<metres east>;<metres south>] (Shift + left drag between
## two screen points, held = still drawn, else the units taken point there; TASK-290),
## stop:<unit> (the mark of an interrupted move, TASK-211) – e.g.
## SCREENSHOT_SHOTS=hover:2,select:2,toast,banner tools/screenshot.sh .screenshots/hud.png
## Camera states (TASK-231, <out>_view_<name>.png / <out>_pan_<name>.png): view:<name> jumps to that
## view of tools/perf_views.json (group of SCREENSHOT_SCENARIO first) and lets it settle; pan:<name>
## does the same, then pans sideways and captures mid-move (temporal AA ghosting). E.g. with
## EF_AA=taa SCREENSHOT_SCENARIO=suwalki_battle
## SCREENSHOT_SHOTS=view:overview,view:mid,view:shore,view:in_forest,pan:mid.
## zoom:<x>;<z>;<yaw>;<from>;<to>;<frames>;<captures> (TASK-245, <out>_zoom_<k>.png) zooms
## from one camera distance to another over that many frames and captures mid-move (_zoom_shot).
## seq:<x>;<z>;<yaw>;<distance>;<frames>;<step m> (TASK-317g,
## <out>_seq_<x>_<distance>_<step>_<k>.png) keeps every frame of a slow sideways camera move
## (step 0: a still camera), to look for flicker.
## salvo:<attacker id>-<target id>-<frames>[;<x>;<z>;<yaw>;<distance>] (TASK-302) plays an attack
## (like SCREENSHOT_SALVO, also an infantry squad's) and captures it that many frames later.
## SCREENSHOT_HIDE=<name prefix>,... hides those 3D nodes before every capture (which layer draws
## what, e.g. ForestShell, ForestImpostors_, ForestFull_, Trees, ShrubsNear_, ShrubImpostors_).
## at:<x>;<z>;<yaw degrees>;<distance> (TASK-234, <out>_at_<x>_<z>_<yaw>_<distance>.png) points the
## camera as SCREENSHOT_FOCUS does, for one shot, and lets it settle (before / after pairs of any
## camera in one run). FAR_SHADOW_VERIFY=1 prints the baked far sun shadow's GPU check against its
## GDScript reference; FAR_SHADOW_NEAR_M=<m> cuts the real cascades to that range (the baked
## shadow then shows close up, to compare its darkness with the real one).
## SCREENSHOT_SCENARIO=<one of Scenario.NAMES or SIMULATION_NAMES> starts that scenario (like the
## game's `--scenario=` user argument), e.g. the real-terrain battle:
## SCREENSHOT_SCENARIO=suwalki_battle tools/screenshot.sh .screenshots/suwalki.png
## SCREENSHOT_SCENE=buildings renders the building sample sheet (TASK-194b: 12 labelled masses on a
## ground plate, one fixed camera; SCREENSHOT_SHEET_CLOSE=<0-11> a close-up of one of them).
## SCREENSHOT_SCENE=terrain_view SCREENSHOT_TERRAIN=<col>:<row> renders the devtools terrain
## viewer at that operational hex (`town`: the contact battle cut at Suwalki town, TASK-275a);
## SCREENSHOT_SCENE=staff_map SCREENSHOT_TERRAIN=1 its picker. Every battle-scene run prints the
## `Load timeline:` line (LOAD_TIMELINE_BLOCK=1 adds the per-stage table; tools/load_time.sh).
## SCREENSHOT_SCENE=menu SCREENSHOT_MENU_PAGE=<page> opens that menu page (continue, campaign,
## skirmish, units, settings, devtools: a debug menu); SCREENSHOT_HUD_SIZE=<100|125|150> draws the
## HUD v4 parts larger;
## SCREENSHOT_SAVES=<folder> reads the campaign saves there instead of the player's.
## SCREENSHOT_SCENE=<battle|menu|catalog|staff_map> renders another scene (default battle);
## SCREENSHOT_LOCALE=<pl|en> switches the language first.
## SCREENSHOT_CATALOG=<unit id>[:<animation>[+<animation>...][:<yaw>,<pitch>,<distance>]] picks
## the catalog unit, plays the animations to their end (finish_pose; "fire" is left running, so
## --frames=N decides which moment of the salvo is captured) and sets the orbit camera (degrees),
## e.g. SCREENSHOT_SCENE=catalog SCREENSHOT_CATALOG=homar_k:deploy+raise+traverse
## tools/screenshot.sh.
## SCREENSHOT_STAFF_MAP=<token>,... sets up the staff map (TASK-093a): zoom:<factor> (clamped to
## the map's limits; "min"/"max" allowed), focus:<col>:<row> (centre on that hex), grid (G),
## hover:<col>:<row> (the line about the hex), pitch:<degrees> (camera tilt, 0 = flat; default 35,
## TASK-125), side:<player> (view as player 0 / 1, TASK-092b), select:<formation id> (its slot of
## the ribbon), hovercounter:<formation id> (counter hover), route:<col>:<row> (route preview of the
## selected formation to that hex, TASK-092c), posture:<1-3> (posture of the selected formation,
## TASK-092d) and order:<formation id>:<col>:<row>:<1-3> (gives that formation an order in that
## posture; view as the side to play), ring:<col>:<row>[:<slot 1-6>] (the orders beside the
## selected formation on that hex, optionally with a slot hovered; needs select:),
## info (the facts of the select: formation), pick:<1-3> (key 1-3: arms that posture),
## nohud (hides the whole HUD, the map and counters stay: the main menu backdrop),
## occupy:<player>:<col>:<row>[:<radius>] (that player holds the hexes within the radius of the
## hex, default 0: the terrain control layer, TASK-152),
## cover (the air defence cover overlay), suppress:<installation id>[:<rounds>] (silences a site),
## country:<id> (the country card, TASK-114), options (the map options window),
## window:<menu|exit|unsaved|report|levels|border|enemymove|none> (one window of the HUD v4 map,
## TASK-346j; none closes it), hoverinst:<installation id> (the card of an installation),
## objectives[:<row>] (the objectives window, that row selected, TASK-177),
## journal[:<strikes|battles|moves|politics|all>[:<row>]] (the journal with that filter, that line
## clicked, TASK-148b),
## politics (the --debug panel),
## strike:<means>[:<target id>[:fire[:chip]]] (the Strikes tab with that weapon; with a target the
## words beside it, with fire the strike is made and its report shown, with chip its short line),
## strikehover:<target id> (after strike:…, the cursor over that target),
## escalate:<steps> (raises the escalation level by NATO, TASK-115; stops at the cap, TASK-140),
## collapse:<player> (cuts its strength to a third in the state, so that side is collapsing,
## TASK-140), nuclear:<player> (that player's nuclear attack: the end notice, TASK-140),
## ended:<winner -1|0|1>[:aside] (the last turn is over: the end of the campaign with the score, or
## the line that brings it back, TASK-346k),
## turn:<player> (hands the turn to that player in the state, a still-image shortcut),
## support[:russia][:ghost] (the support window of the Politics tab; with ghost a package request
## and its ghost counters, TASK-121),
## decisions[:<key 1-7>[:<country id>[:ask]]] (the Politics tab, that decision chosen, its country
## chosen, with ask the second question of a dangerous one),
## endturn (after the orders:
## ends the move, skips the slide, TASK-092e),
## contact:<attacker id>:<defender id> (moves the attacker next to the defender and starts the
## battle, TASK-094a: the screen "battle begins"; repeat for a queue), aside (after contact:…, the
## battle put aside to look at the map),
## contactmap:<col>:<row>:<col>:<row> (the debug contact-map panel with that attacker / defender
## hex pair picked and its cut outlined, TASK-094b), result (after contact:… – resolves the
## first battle as a demo win of the attacker and shows its result, TASK-094c),
## e.g. SCREENSHOT_SCENE=staff_map SCREENSHOT_STAFF_MAP=pitch:0,zoom:max,focus:30:20,grid.
## SCREENSHOT_SELECT_UNIT=<unit id> selects that unit (reach wash) and hovers a
## tile two columns right of it (path dots). Runs once the scene's _ready has finished.
func _apply_debug_selection() -> void:
	# SCREENSHOT_STREAM (TASK-275n fix): the probe times the frames while the rings fill in, so
	# nothing is built at once here (finish_chunks blocked ~80 s at Vilnius before the probe began).
	if OS.get_environment("SCREENSHOT_STREAM") == "":
		_battle.call("debug_build_grass")
	var min_distance := ScreenshotOptions.parse_min_distance(
		OS.get_environment("SCREENSHOT_MIN_DISTANCE")
	)
	if min_distance < 0.0:
		printerr("ERROR: invalid SCREENSHOT_MIN_DISTANCE (expected world units, 0.05-7)")
	elif min_distance > 0.0:
		_battle.call("debug_min_camera_distance", min_distance)
	var camera := ScreenshotOptions.parse_camera(OS.get_environment("SCREENSHOT_CAMERA"))
	if camera["error"] == "":
		_battle.call(
			"debug_focus_camera",
			camera["unit_id"],
			deg_to_rad(camera["yaw_degrees"]),
			camera["distance"],
			OS.get_environment("SCREENSHOT_PITCH_OFFSET").to_float()
		)
	elif camera["error"] != "none":
		printerr("ERROR: invalid SCREENSHOT_CAMERA (expected <unit id>,<yaw degrees>,<distance>)")
	else:
		var focus := ScreenshotOptions.parse_focus(OS.get_environment("SCREENSHOT_FOCUS"))
		if focus["error"] == "":
			_battle.call(
				"debug_focus_point",
				focus["target"],
				deg_to_rad(focus["yaw_degrees"]),
				focus["distance"]
			)
		elif focus["error"] != "none":
			printerr("ERROR: invalid SCREENSHOT_FOCUS (expected <x>,<z>,<yaw degrees>,<distance>)")
	for spec in OS.get_environment("SCREENSHOT_PUT").split(",", false):
		var put := spec.replace(":", ";").split(";")
		if put.size() == 3:
			_battle.call(
				"debug_put", put[0].to_int(), Vector2(put[1].to_float(), put[2].to_float())
			)
		else:
			printerr("ERROR: invalid SCREENSHOT_PUT '%s' (expected <unit id>:<x>;<z>)" % spec)
	var fov := OS.get_environment("SCREENSHOT_FOV")
	if fov.is_valid_float() and get_root().get_camera_3d() != null:
		get_root().get_camera_3d().fov = clampf(fov.to_float(), 5.0, 120.0)
	var notice := OS.get_environment("SCREENSHOT_NOTICE")
	if notice != "":
		_battle.call("debug_notice", notice)
	var select_id := OS.get_environment("SCREENSHOT_SELECT_UNIT")
	if select_id.is_valid_int():
		_battle.call("debug_select_and_hover", select_id.to_int())
	var hover_id := OS.get_environment("SCREENSHOT_HOVER_UNIT")
	if hover_id.is_valid_int():
		_battle.call("debug_hover_unit", hover_id.to_int())
	if OS.get_environment("SCREENSHOT_STRESS") == "1":
		var stress := PerfSuite.stress_view(FileAccess.get_file_as_string(PerfSuite.VIEWS_PATH))
		if stress.is_empty():
			printerr("ERROR: SCREENSHOT_STRESS: no view with a stress entry in the views file")
		else:
			print(PerfSuite.build_stress(_battle, stress["view"]))


## SCREENSHOT_SKIRMISH=<mission>[:<place>[:<side>[:<limit>[:<own ready id>[:<enemy ready id>]]]]]
## (TASK-345d; empty parts keep the defaults): on the menu scene the Skirmish page shows these
## choices (page:skirmish); on the battle scene the skirmish starts as the page's "Fight" starts
## it, with a fixed seed. The player's settings and brigades are neither read nor written.
## "" or the problem.
func _apply_skirmish() -> String:
	var spec := OS.get_environment("SCREENSHOT_SKIRMISH")
	if spec == "":
		return ""
	var settings_path := "user://screenshot_skirmish.cfg"
	var brigades := "user://screenshot_skirmish_brigades"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(settings_path))
	for saved in BrigadeStore.list_all(brigades):
		BrigadeStore.delete(saved["path"])
	_save_sample_brigades(OS.get_environment("SCREENSHOT_SKIRMISH_SAVED").to_int(), brigades)
	var parts := spec.split(":")
	parts.resize(6)
	var model := SkirmishModel.new(settings_path, brigades)
	model.choose_side(StringName(parts[2]))
	model.choose_place(StringName(parts[1]))
	model.choose_mission(StringName(parts[0]))
	model.choose_limit(parts[3].to_int())
	if parts[4] != "":
		# A ready-made brigade of the other limit is put there as a saved one (over the limit).
		model.own_ready = StringName(parts[4])
		if model.own_index() < 0:
			var other := ReadyBrigades.shipped().find(model.own_ready).brigade()
			var saved := BrigadeStore.save(
				BrigadeTemplate.create("My heavy brigade of the north", other), brigades
			)
			model.choose_saved(saved["path"])
	model.choose_enemy(StringName(parts[5]))
	if &"settings_path" in _battle:  # the menu: its page reads the file made here
		model.save()
		_battle.set(&"settings_path", settings_path)
		_battle.set(&"brigade_dir", brigades)
		return ""
	var run := model.build_run(12345)
	if run == null or not run.queue():
		return "SCREENSHOT_SKIRMISH '%s' cannot fight: %s" % [spec, model.reason()]
	return ""


## SCREENSHOT_SCENARIO / SCREENSHOT_CONTACT: what the battle scene starts; "" or the problem.
func _apply_battle_start() -> String:
	var scenario := OS.get_environment("SCREENSHOT_SCENARIO")
	if scenario != "":
		var known := Scenario.NAMES + Scenario.SIMULATION_NAMES
		if not _is_battle or scenario not in known:
			return "unknown SCREENSHOT_SCENARIO '%s' (%s)" % [scenario, ", ".join(known)]
		_battle.set("scenario_name", scenario)
	var terrain := OS.get_environment("SCREENSHOT_TERRAIN")
	if terrain != "" and _is_staff_map:
		_battle.set("terrain_viewer", true)  # the bare map of the terrain viewer's picker
	elif terrain == "town" and _battle is TerrainViewController:
		_battle.set("setup", _town_terrain_setup())
	elif terrain != "" and _battle is TerrainViewController:
		var parts := terrain.split(":")
		if parts.size() != 2:
			return "invalid SCREENSHOT_TERRAIN '%s' (<col>:<row>)" % terrain
		var hex := MapTiles.offset_to_axial(parts[0].to_int(), parts[1].to_int())
		_battle.set("setup", TerrainViewSetup.build(StaffMap.DEFAULT_MAP, hex))
	elif _is_battle and PerfSuite.has_vehicles(OS.get_environment("SCREENSHOT_SUITE")):
		_battle.set("setup", StressBattle.expanded_setup(1))
	var contact := OS.get_environment("SCREENSHOT_CONTACT")
	if contact != "":
		var setup := _contact_setup(contact) if _is_battle else null
		if setup == null:
			return "invalid SCREENSHOT_CONTACT '%s' (<col>:<row>:<col>:<row>)" % contact
		_battle.set("setup", setup)
	if _is_battle:  # the side the human leads (TASK-346d); vehicle level = about 60 units
		_battle.set("human_player", OS.get_environment("SCREENSHOT_PLAYER").to_int())
	if OS.get_environment("SCREENSHOT_VEHICLES") == "1":
		BattleSetup.vehicle_level_default = true
	if _is_battle and "deploy:" in OS.get_environment("SCREENSHOT_SHOTS"):
		_battle.set("deployment", true)
	return ""


## SCREENSHOT_TERRAIN=town (terrain viewer, TASK-275a): the cut of the default contact battle at
## Suwalki town (the frame suite's `suwalki_town` group) as the viewer draws it: no companies, no
## objectives.
func _town_terrain_setup() -> BattleSetup:
	var setup := Scenario.contact_battle_setup(TerrainViewSetup.SEED)
	setup.companies.clear()
	setup.objectives = BattleObjectives.new()
	setup.operation_name = "Terrain Suwalki town"
	return setup


## SCREENSHOT_CONTACT=<col>:<row>:<col>:<row> (battle scene, TASK-094b): the contact battle of
## that attacker / defender hex pair of the suwalki_gap start, as the staff map's debug "Open
## battle map" starts it; null when the hexes are invalid or the cut fails.
func _contact_setup(spec: String) -> BattleSetup:
	var parts := spec.split(":")
	if parts.size() != 4:
		return null
	var state := Operation.build(&"suwalki_gap", 1)
	var preview := StaffMapContactPreview.new(state, ImportedMap.find(state.map_id))
	var picked := preview.pick_pair(
		MapTiles.offset_to_axial(parts[0].to_int(), parts[1].to_int()),
		MapTiles.offset_to_axial(parts[2].to_int(), parts[3].to_int())
	)
	print("Contact map: ", " | ".join(preview.lines()))
	return preview.setup if picked else null


## Token occupy: gives the hexes within `radius` of (col, row) to a player in the state.
func _occupy(map: StaffMap, parts: PackedStringArray) -> void:
	if parts.size() < 4:
		printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token occupy")
		return
	var state := map.simulation().state
	var centre := MapTiles.offset_to_axial(parts[2].to_int(), parts[3].to_int())
	var radius := parts[4].to_int() if parts.size() > 4 else 0
	for hex: Vector2i in state.hex_initial.keys():
		if Hex.distance(centre, hex) <= radius:
			state.hex_holders[hex] = parts[1].to_int()
	map.terrain_control().refresh(state, map.viewer_player)
	map.objectives_layer().refresh(state, map.viewer_player)


## One window of the staff map; "none" closes what is open.
func _open_staff_window(map: StaffMap, which: String) -> void:
	map.close_docked_windows()
	map.cancel_exit()
	map.border_prompt().take()
	match which:
		"menu":
			map.toggle_menu()
		"exit", "unsaved":
			map.exit_confirm().present(which == "unsaved", root.get_visible_rect().size)
		"report":
			map.toggle_report()
		"levels":
			map.toggle_ladder()
		"enemymove":
			map.move_notice().show_move(tr("%s moves") % tr("Russia"), HudColors.RUSSIA, true)
		"border":
			var formation := map.simulation().state.get_formation(&"pl_tank_2")
			var text := tr("Enters %s: escalation +%d") % [tr("Russia"), 1]
			map.border_prompt().ask(
				formation.id, formation.coord, &"march", [{"text": text, "chip": "+1"}]
			)


## Staff map scene: tokens of SCREENSHOT_STAFF_MAP; processing stops afterwards so that the real
## mouse can't pan the camera or move the hover card.
func _apply_staff_map_state(spec: String) -> void:
	var map: StaffMap = _battle
	map.view().highlight(StaffMapView.NO_HEX)
	var zoom_spec := "min"
	var centre := map.view().world_bounds().get_center() / StaffMapView.UNIT
	var hover := Vector2i(-1, -1)
	var show_hover := false
	var select_id := &""
	var hover_counter := &""
	var show_info := false
	var pick_number := 0
	var route_hex := Vector2i(-1, -1)
	var show_route := false
	var route_posture := 0
	var orders: Array = []
	var ring: Array = []
	var end_turn_after := false
	var joins: Array = []
	var contacts: Array = []
	var contact_map: Array = []
	var show_result := false
	var put_aside := false
	var no_hud := false
	var journal: Array = []
	for token in spec.split(",", false):
		var parts := token.strip_edges().split(":")
		match parts[0]:
			"zoom":
				zoom_spec = parts[1] if parts.size() > 1 else ""
			"focus", "hover":
				if parts.size() != 3 or not parts[1].is_valid_int() or not parts[2].is_valid_int():
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				var axial := MapTiles.offset_to_axial(parts[1].to_int(), parts[2].to_int())
				if parts[0] == "focus":
					var w := Hex.to_world(axial, 1.0)
					centre = Vector2(w.x, w.z)
				else:
					hover = axial
					show_hover = true
			"route":
				if parts.size() != 3 or not parts[1].is_valid_int() or not parts[2].is_valid_int():
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				route_hex = MapTiles.offset_to_axial(parts[1].to_int(), parts[2].to_int())
				show_route = true
			"posture":
				route_posture = parts[1].to_int() if parts.size() > 1 else 0
			"order":
				if parts.size() != 5:
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				orders.append(parts)
			"ring":
				if parts.size() < 3:
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				ring = parts
			"endturn":
				end_turn_after = true
			"join":  # join:<country id>:<side> – the country turns belligerent (TASK-118)
				if parts.size() != 3:
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				joins.append(parts)
			"contact":
				if parts.size() != 3:
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				contacts.append(parts)
			"result":
				show_result = true
			"aside":  # the waiting battle of contact:… put aside
				put_aside = true
			"ended":  # ended:<winner>[:aside] – the scored end of the campaign
				var over := map.simulation().state
				over.turn = over.definition.round_limit + 1
				var winner := parts[1].to_int() if parts.size() > 1 else 0
				for event in OperationVictory.end(over, winner, &"round_limit", -1):
					map.simulation().event_emitted.emit(event)
				if parts.has("aside"):
					map.escalation_hud().put_aside()
			"contactmap":
				if parts.size() != 5:
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				contact_map = parts
			"grid":
				map.view().set_grid_visible(true)
			"cover":  # the air defence cover overlay (key C, TASK-098b)
				map.toggle_air_defence_cover()
				map.air_defence_cover().settle()
			"integrity":  # integrity:<installation id>:<0-100> – a damaged or destroyed installation
				map.simulation().state.get_installation(StringName(parts[1])).integrity = int(
					parts[2]
				)
				map.installations().refresh()
			"suppress":  # suppress:<installation id>[:<rounds>] – a silenced air-defence site
				var site := map.simulation().state.get_installation(StringName(parts[1]))
				site.suppressed_rounds = int(parts[2]) if parts.size() > 2 else 2
				map.installations().refresh()
				map.air_defence_cover().set_zones(StaffMapAirDefence.zones(map.simulation().state))
			"country":
				map.open_country_card(StringName(parts[1]) if parts.size() > 1 else &"")
			"politics":
				map.politics_hud().toggle_panel()
			"options":  # the map options window
				map.toggle_options()
			"window":  # window:<menu|exit|unsaved|report|levels|border|enemymove|none> (TASK-346j)
				_open_staff_window(map, parts[1] if parts.size() > 1 else "none")
			"hoverinst":  # hoverinst:<installation id> – its card, as if the cursor were on it
				map.debug_hover_installation(StringName(parts[1]))
			"objectives":  # objectives[:<row>] – the objectives window, a row selected (TASK-177)
				map.open_objectives()
				if parts.size() > 1:
					map.objectives_window().select_row(parts[1].to_int())
			"journal":  # journal[:<filter>[:<row>]] – the journal, a line clicked, TASK-148b
				journal = parts
			"escalate":
				var steps := parts[1].to_int() if parts.size() > 1 else 1
				for event in EscalationRules.raise(
					map.simulation().state, 0, &"sanctuary_breach", steps
				):
					map.simulation().event_emitted.emit(event)
			"support":
				# support[:tab] opens the Support tab; support:ghost requests NATO's package (the
				# ghost counters on the map); support:russia / support:russia:ghost for the other
				# side (TASK-121).
				var side := 1 if parts.size() > 1 and parts[1] == "russia" else 0
				var sim := map.simulation()
				if parts.has("ghost"):
					sim.state.current_player = side
					sim.state.escalation_level = maxi(sim.state.escalation_level, 2)
					var package := &"allied_reinforcements" if side == 0 else &"nk_troops"
					sim.execute(RequestSupportCommand.new(package))
				else:
					map.open_decisions()
					map.decisions_hud().pick(StaffMapSupportModel.DECISION)
			"nuclear":
				var user := parts[1].to_int() if parts.size() > 1 else 1
				for event in EscalationRules.nuclear_use(map.simulation().state, user):
					map.simulation().event_emitted.emit(event)
				if parts.size() > 2:  # nuclear:<player>:<seconds> freezes the end notice's fade at that time
					map.escalation_hud().end_notice().seek(parts[2].to_float())
					map.escalation_hud().end_notice().set_process(false)
			"turn":
				map.simulation().state.current_player = parts[1].to_int() if parts.size() > 1 else 1
			"collapse":
				var who := parts[1].to_int() if parts.size() > 1 else 1
				var state := map.simulation().state
				state.fielded_strength[who] = CollapseRules.present_strength(state, who) * 3
			"strike":  # strike:<means>[:<target id>[:fire]] – strike mode, TASK-097b
				var strike := map.strike_hud()
				strike.close()  # an earlier shot of the same run may have left it open
				map.toggle_strike_mode()
				strike.pick_means(StringName(parts[1]) if parts.size() > 1 else &"jassm_er")
				map.air_defence_cover().settle()  # no frames run: finish the cover's fade
				if parts.size() > 2:
					strike.click(StringName(parts[2]))
					if parts.size() > 3 and parts[3] == "fire":
						strike.confirm()
						var trail := strike.trail()  # no frames run: arcs done, effects playing
						trail.clock += trail.seconds_to_last_impact() + 0.3
						strike.layer().layout()
						strike.tick(30.0)  # the result report card appears after the impact
						strike.tick(0.2)
						if parts.size() > 4 and parts[4] == "chip":
							strike.tick(10.0)  # the collapsed chip instead of the card
			"strikehover":  # strikehover:<target id> – the cursor over it, a weapon chosen
				map.strike_hud().set_hover(StringName(parts[1]))
			"decisions":  # decisions[:<key>[:<country id>[:ask]]]
				map.open_decisions()
				map.air_defence_cover().settle()  # gone with the strike mode of an earlier shot
				var politics := map.decisions_hud()
				if parts.size() > 1:
					politics.handle_key((KEY_0 + parts[1].to_int()) as Key)
				if parts.size() > 2 and parts[2] != "":
					politics.pick_choice(politics.chosen(), StringName(parts[2]))
				if parts.size() > 3 and parts[3] == "ask":
					politics.confirm()
			"side":
				map.set_viewer(parts[1].to_int() if parts.size() > 1 else 0)
			"select":
				select_id = StringName(parts[1]) if parts.size() > 1 else &""
			"hovercounter":
				hover_counter = StringName(parts[1]) if parts.size() > 1 else &""
			"info":
				show_info = true
			"pick":
				pick_number = parts[1].to_int() if parts.size() > 1 else 1
			"nohud":
				no_hud = true
			"occupy":
				_occupy(map, parts)
			"pitch":
				if parts.size() != 2 or not parts[1].is_valid_float():
					printerr("ERROR: invalid SCREENSHOT_STAFF_MAP token '%s'" % token)
					continue
				map.debug_pitch(parts[1].to_float())
			"tint":  # tint – the political tint of the countries (key P)
				map.politics_hud().toggle_tint()
			_:
				printerr("ERROR: unknown SCREENSHOT_STAFF_MAP token '%s'" % token)
	var limits := map.zoom_limits()  # after the pitch: the minimum zoom depends on it
	var zoom := (
		limits.x
		if zoom_spec == "min"
		else (limits.y if zoom_spec == "max" else zoom_spec.to_float())
	)
	map.debug_focus(centre, zoom)
	if show_hover:
		map.debug_hover(hover)
	for order in orders:
		map.select_formation(StringName(order[1]))
		map.issue_order(
			MapTiles.offset_to_axial(order[2].to_int(), order[3].to_int()),
			StaffMapRoute.posture_for_key(order[4].to_int())
		)
	for join in joins:
		var state := map.simulation().state
		for event in CountryRules.set_stance(
			state, StringName(join[1]), &"belligerent", join[2].to_int(), &"screenshot", -1
		):
			map.simulation().event_emitted.emit(event)
	for contact in contacts:
		_start_contact(map, StringName(contact[1]), StringName(contact[2]))
	if show_result:
		map.debug_result_notice()
	if put_aside:
		map.contacts().put_aside()
	if end_turn_after:  # the orders run, the slide is skipped, the mover's report is shown
		var mover := map.simulation().state.current_player
		map.end_turn()
		map.skip_slide()
		map.set_viewer(mover)
	if not journal.is_empty():
		map.open_journal()
		var chip := {
			"strikes": &"strike", "battles": &"battle", "moves": &"move", "politics": &"politics"
		}
		map.journal_window().set_filter(chip.get(journal[1] if journal.size() > 1 else "", &""))
		if journal.size() > 2:
			map.journal_window().click_row(journal[2].to_int())
	if select_id != &"" or not orders.is_empty():
		map.select_formation(select_id)
	if route_posture > 0:
		map.set_posture_number(route_posture)
	if show_route:
		map.route_preview().set_hex(route_hex)
		map.route_preview().rebuild()
		map.view().highlight(route_hex)
	if not ring.is_empty():
		var ring_hex := MapTiles.offset_to_axial(ring[1].to_int(), ring[2].to_int())
		map.right_click_at(map.hex_screen_position(ring_hex))
		if ring.size() > 3:
			map.order_ring().ring().hovered = ring[3].to_int() - 1
			map.order_ring().ring().slot_hovered.emit(ring[3].to_int() - 1)
		map.view().highlight(ring_hex)
	if not contact_map.is_empty():
		var debug := map.contact_debug()
		debug.toggle(Vector2(16, 130))
		debug.pick_pair(
			MapTiles.offset_to_axial(contact_map[1].to_int(), contact_map[2].to_int()),
			MapTiles.offset_to_axial(contact_map[3].to_int(), contact_map[4].to_int())
		)
		print("Contact map: ", " | ".join(debug.preview().lines()))
	if hover_counter != &"" and map.counters() != null:
		map.counters().set_hovered(hover_counter)
	if show_info and select_id != &"":
		map.open_info(select_id)
	if pick_number > 0:
		map.pick_posture_number(pick_number)
	if no_hud:  # the counters, front and map stay
		(map.get("_hud") as CanvasLayer).visible = false
	map.debug_sync()
	map.process_mode = Node.PROCESS_MODE_DISABLED


## Moves `attacker_id` next to `defender_id` and lets ContactRules start the battle like the end
## of a turn would (the events reach the map as real ones).
func _start_contact(map: StaffMap, attacker_id: StringName, defender_id: StringName) -> void:
	var state := map.simulation().state
	var attacker := state.get_formation(attacker_id)
	var defender := state.get_formation(defender_id)
	if attacker == null or defender == null:
		printerr("ERROR: unknown formation in contact:%s:%s" % [attacker_id, defender_id])
		return
	for neighbor in Hex.neighbors(defender.coord):
		if state.formation_at(neighbor) == null:
			attacker.coord = neighbor
			break
	var events: Array[Dictionary] = [
		{
			"type": &"formation_halted",
			"formation_id": attacker.id,
			"at": attacker.coord,
			"reason": &"contact",
		}
	]
	ContactRules.start_battles(state, events)
	for event in events:
		map.simulation().event_emitted.emit(event)


## Units page of the menu: "<unit id>[:<animations joined by +>[:<yaw>,<pitch>,<distance>]]".
func _apply_catalog_state(spec: String, units_page: Node) -> void:
	if spec.strip_edges() == "":
		return
	var parts := spec.split(":")
	var definition: UnitDefinition
	for candidate in CatalogUnits.definitions():
		if String(candidate.id) == parts[0]:
			definition = candidate
	if definition == null:
		printerr("ERROR: unknown unit '%s' in SCREENSHOT_CATALOG" % parts[0])
		return
	units_page.call("select_unit", definition)
	var stage: CatalogStage = units_page.call("stage")
	if parts.size() > 1 and parts[1] != "":
		for animation in parts[1].split("+"):
			stage.play(StringName(animation))
			if animation != "fire":
				stage.finish_pose()
	if parts.size() > 2:
		var orbit := parts[2].split(",")
		if orbit.size() == 3:
			units_page.call(
				"set_orbit",
				deg_to_rad(orbit[0].to_float()),
				deg_to_rad(orbit[1].to_float()),
				orbit[2].to_float()
			)


## SCREENSHOT_ROAD_RING: whether the road ribbon view ring is complete (or the wait timed out); then
## the map view stops processing again.
func _road_ring_done() -> bool:
	var map: MapView = _battle.get("_map_view")
	var field := map.road_ribbons()
	var done := field == null or float(field.stats()["ring_done_ms"]) >= 0.0
	if not done and Time.get_ticks_msec() < _road_ring_until:
		return false
	if not done:
		print("Road ribbons: view ring NOT done after %d ms" % _road_ring_cap)
	_road_ring_until = 0
	map.process_mode = Node.PROCESS_MODE_DISABLED
	return true
