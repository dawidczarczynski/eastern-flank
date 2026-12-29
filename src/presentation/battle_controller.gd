# gdlint: disable=max-file-lines,max-public-methods
class_name BattleController
extends Node3D
## Battle scene: connects the simulation (GameSimulation) with the 3D view and player input.
## Rule: this script only translates input into commands and events into animations – no game rules.

const MAP_SEED := 12345
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
## Debug (view-only) events seed their marks this far past the simulation's event index.
const DEBUG_MARK_SEED_OFFSET := 1 << 20
## Time the vehicle takes to turn towards its target before a volley (seconds at speed 1): a
## fixed launcher always turns; a turntable launcher with a limited traverse (Uragan) turns first
## when the target is outside its range (by zero when it isn't, same duration).
const AIM_DURATION := 0.5
## Launcher and deploy step durations (seconds at speed 1, each way), shared with the unit catalog.
const LAUNCHER_RAISE_DURATION := VolleyPlayback.LAUNCHER_RAISE_DURATION
const LAUNCHER_TRAVERSE_DURATION := VolleyPlayback.LAUNCHER_TRAVERSE_DURATION
const DEPLOY_DURATION := VolleyPlayback.DEPLOY_DURATION
const TURRET_AIM_DURATION := VolleyPlayback.TURRET_AIM_DURATION

## Main-thread time per loading frame spent on building chunks (TASK-072b): the loading screen's
## hatch keeps moving while the world around the start camera is built.
const PREBUILD_CHUNK_BUDGET_USEC := 50000
## Drawn frames the loading screen waits for the far sun shadow bake (TASK-234) before the battle
## goes on without it (the bake takes one; a threaded renderer may need a few).
const FAR_SHADOW_FRAMES := 30
## Gap above the terrain / unit strip slot in the bottom bar (the strips share one fixed height).
const SLOT_PADDING_TOP := 9
## The unit strip's tab ("JEDNOSTKA · WŁASNA") is wider than its title column: reserve that, so the
## bar's centre zone does not shift when the strip replaces the terrain strip.
const SLOT_WIDTH_SLACK := 12
const WARM_UP_MAX_MS := 4000
## A model this far (world units) behind the ground under the cursor is still picked: the ray leaves
## the ground hit under its wheels or its far side.
const _MODEL_BEHIND_GROUND := 0.1
## How far in front of the start camera the effects show their warm-up specks (world units).
const EFFECT_WARM_UP_DISTANCE := 0.05
## Loading bar checkpoints (share of the bar; the scene load takes LoadingScreen.SCENE_LOAD_SHARE).
const LOAD_AFTER_HUD := 0.11
const LOAD_AFTER_MAP := 0.2
const LOAD_AFTER_CHUNKS := 0.88
## The most frames the loading screen waits for the terrain macro bakes (TASK-235).
const TERRAIN_MACRO_FRAMES := 240
## The terrain macro wait's class in the load timeline (TASK-275m): it runs after the loading screen
## (a far chunk not baked yet draws the full material meanwhile), unless LOAD_FULL.
const TERRAIN_MACRO_GATE := LoadTimeline.Gate.DEFERRABLE
## Frames the deferred terrain macro is watched for its first settle (~60 s at 60 FPS).
const TERRAIN_MACRO_WATCH_FRAMES := 3600
## LOAD_FULL=1 (tools/screenshot.sh, perf.sh, readme_screenshot.sh default; TASK-275m): the
## loading screen builds every chunk layer's whole ring and waits for the terrain macro bakes, as
## before the start rules, so tool shots and timings stay deterministic. Off (the game,
## tools/load_time.sh): only the start view, the rest streams in after the first frame.
const LOAD_FULL_ENV := "LOAD_FULL"
## Command.validate() reasons a click can hit -> toast (translation key).
const REJECT_TOASTS := {
	"unreachable": "CANNOT REACH THAT POINT",
	"blocked_destination": "CANNOT REACH THAT POINT",
	"out_of_range": "TARGET OUT OF RANGE",
	"no_line_of_sight": "NO LINE OF SIGHT",
	"too_close": "TARGET TOO CLOSE",
	"already_attacked": "ALREADY ATTACKED THIS TURN",
	"not_an_enemy": "NOT AN ENEMY",
	"no_command_points": "NO COMMAND POINTS LEFT THIS TURN",
	"no_fire_support": "NO FIRE SUPPORT LEFT",
	"fire_support_used_this_turn": "FIRE SUPPORT ALREADY USED THIS TURN",
	"target_not_visible": "TARGET NOT VISIBLE",
	"not_your_turn": "NOT YOUR TURN",
}

## Radius of a target's circle in footprint radii: just outside the unit's own mark.
const TARGET_CIRCLE := 1.25
## Radius (metres) of the aim circle of a fire-support call.
const FIRE_SUPPORT_AIM_M := 125.0
## Reason of `move_interrupted` -> text of the stop mark (translation key), and how long it stays.
const STOP_TEXTS := {
	&"sight": "STOPPED: ENEMY IN SIGHT",
	&"range": "STOPPED: IN ENEMY RANGE",
}
const STOP_MARK_MS := 5000

## Active graphics quality switches (GraphicsQuality.features); views read them before use.
var quality: Dictionary = {}
## Name of the quality level the battle runs on ("HIGH", "ULTRA", ...; tools/perf_suite.gd).
var quality_name := "HIGH"
## True once _ready has built the whole scene (it waits one frame so the loading screen shows).
var is_built := false
## Scenario to start (Scenario.NAMES); "" = the `--scenario=` user argument, else the default
## battle (BattleOptions). The screenshot tool sets it before adding the scene to the tree.
var scenario_name := ""
## The setup the battle was started from (Session.battle in a campaign, TASK-094c, or
## BattleOptions.pending_setup, TASK-094b), else null.
var setup: BattleSetup = null
## The player the human commands (0; in a campaign battle the side chosen on the staff map).
var human_player := 0
## True in a campaign battle (Session): briefing, mission line, Report to staff.
var campaign := false
## debug_focus_point also switches the near terrain and the full buildings (LOD0) by the camera's
## distance, as play does (SCREENSHOT_NEAR=1, TASK-317d). Off: the stills and the frame suite keep
## what the start camera had, as every recorded row did.
var debug_near_layers := false
## Open the battle with the deployment phase of the human's side (asked for by
## BattleOptions.deployment_requested; the screenshot tool sets it for `deploy:` shots). Cleared
## when the setup leaves no area for it.
var deployment := false
## The baked far sun shadow of the battle (TASK-234), bound once the map is built.
var _far_shadow := FarSunShadow.new()
var _deployment := DeploymentScreen.new()
## deployment_ended was played: the first turn starts with the drained queue.
var _phase_over := false
var _briefing: BattleBriefing
var _menu: BattleMenu  # hamburger: Save, Leave battle / Exit to main menu
var _sim: GameSimulation
var _salvo_fx_pool: SalvoFxPool  # TASK-075; null on LOW (no particles)
var _warm_volley: RocketVolley  # TASK-240: the warm-up speck of a salvo while the screen loads
var _muzzle_flash: MuzzleFlash  # TASK-048; one for every tank shot of the battle
var _infantry_fire: InfantryFire  # TASK-188b; tracers and the anti-tank rocket of infantry attacks
var _audio: AudioDirector  # TASK-123: sound at the same playback moments as the animations
var _ai := AiPlayer.new()
var _unit_views: Dictionary = {}  # unit id -> UnitView
var _selected_unit_id := -1
var _hovered_unit_id := -1
var _hud_root: Control
var _portraits: PortraitRenderer
var _target_ring := TargetRingController.new()  # TASK-089b: target tag, crosshair, target ring
var _orders := OrdersMenuController.new()  # TASK-082: radial orders menu on own units
var _hud: BattleHud
var _terrain_panel: TerrainPanel
var _unit_strip: StaffMapUnitStrip  # a unit in the terrain strip's slot (as on the staff map)
var _fire_support_mode := false  # TASK-099b: waiting for a click on a visible enemy company
## Metre point (Vector2) on the ground under the cursor, null off the map; _hovered_unit_id is the
## unit under it.
var _hover_point: Variant = null
var _hover_dirty := false  # the mouse moved since the last pick: _process picks once per frame
var _mouse := Vector2.ZERO
var _move_preview := MovePreview.new()
var _overlays := MapOverlays.new()  # TASK-211: reach, ranges, targets and the aim point
var _sight_map: TacticalMap  # what the range overlay's worker thread asks (sight_copy)
var _stop_mark := MovePreview.new()  # where and why the last move was interrupted
var _stop_shown_until := 0  # Time.get_ticks_msec() when that mark goes
## The move preview's model for the selected unit and the hovered point, {} without one.
var _preview_model: Dictionary = {}
var _last_camera_transform := Transform3D()
# Event playback: the simulation runs ahead synchronously, the view replays its events one by one.
var _event_queue := EventQueue.new()
var _playback_scheduled := false  # _start_burst() is deferred to the end of the frame
var _playing := false  # an event animation is running
var _burst_speed := 1.0  # fixed from _start_burst() until the queue drains
var _event_speed := 1.0  # speed of the event playing now (EventQueue.playback_speed)

var _debug_condition := false  # screenshot hook: vehicle-level look on a company-level state
var _wrecks := WreckField.new()  # burnt-out hulks of destroyed vehicles (TASK-065)
var _objective_markers := ObjectiveMarkers.new()  # TASK-088 placeholder hex markers
var _debug_units := 0  # view-only units of debug_unit
var _marks := GroundMarksView.new()  # ground decals (TASK-058), fed while animations play
var _event_serial := 0  # played events so far: the view-local seed of the marks
## Events the simulation emitted so far: the seed of their damage marks (DamageHistory, TASK-238),
## the same index a replay of the match gives them.
var _sim_event_index := 0
## Set by _prebuild_chunks (a coroutine started without await) when the chunks are built.
var _prebuild_done := false

@onready var _map_view: MapView = $MapView
@onready var _units_root: Node3D = $Units
@onready var _camera_rig: CameraRig = $CameraRig


func _ready() -> void:
	Engine.max_fps = FramePacing.max_fps(true)
	_setup_graphics_quality()
	if setup == null and Session.in_battle():
		setup = Session.battle
		human_player = Session.human_player
		campaign = true
	if setup == null:
		setup = BattleOptions.take_pending_setup()
	# A simulation scenario (contact_battle) only when set by a tool (the frame suite's town view).
	if setup == null and scenario_name not in Scenario.NAMES + Scenario.SIMULATION_NAMES:
		scenario_name = BattleOptions.chosen(OS.get_cmdline_user_args())
	deployment = BattleOptions.take_deployment_request() or deployment
	var timeline := _start_timeline()
	LoadTimeline.stage("initial_state")
	var state := _initial_state()
	LoadTimeline.done("initial_state")
	if state == null:
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
		return
	timeline.title = state.operation_name
	# The battle's map gives the real-world scale (144.34 m / unit for Suwalki and generated maps)
	# before anything is sized from it (TASK-138).
	MapScale.apply_map_id(setup.map_id if setup != null else &"")
	# TASK-226b: the water terrain (over the map's ring at HIGH) is shaped on a worker from here on,
	# while the loading screen, the HUD and the cover are made; MapView.build takes it over.
	LoadTimeline.stage("water_start")
	_map_view.start_water(state.map.grid())
	LoadTimeline.done("water_start")
	# The loading screen must actually be presented before the heavy build below blocks the loop:
	# process_frame fires before the first draw, so wait for a frame to finish drawing.
	LoadTimeline.stage("loading_screen")
	var loading := LoadingScreen.new()
	loading.set_operation(state.operation_name)
	loading.set_task(BattleBriefing.loading_task(setup, state, human_player))
	loading.set_status("BUILDING THE BATTLEFIELD")
	$HUD.add_child(loading)
	_loading_screen_shown(loading)
	loading.set_progress(LoadingScreen.SCENE_LOAD_SHARE)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	LoadTimeline.done("loading_screen")
	LoadTimeline.stage("simulation_and_hud")
	_sim = GameSimulation.new(state)
	deployment = deployment and _begin_deployment_command().validate(state) == ""
	_sim.event_emitted.connect(_on_event)
	_sim.command_rejected.connect(_on_command_rejected)
	_audio = AudioDirector.create(self, _camera_rig, state.map.grid(), _map_view.hex_size)

	_build_hud_root()
	_build_bottom_left_stack()
	loading.set_progress(LOAD_AFTER_HUD)
	loading.set_status("BUILDING THE TERRAIN")
	await _next_frame()
	LoadTimeline.done("simulation_and_hud")
	_load_cover(state)
	var model_ids: Dictionary = {}
	for unit: Unit in state.units.values():
		model_ids[unit.definition.id] = true
	UnitModels.request_scripts(model_ids.keys())
	var map_started := Time.get_ticks_msec()
	LoadTimeline.stage("map_build")
	# A frame is drawn after every map stage (TASK-277): the window and the loading screen do not
	# freeze for the whole build.
	# The world is hidden behind the opaque loading screen meanwhile: draw no 3D in those frames.
	var viewport := get_viewport()
	var had_3d := viewport.disable_3d
	viewport.disable_3d = true
	_map_view.build_pause = RenderingServer.frame_post_draw
	var on_stage := _show_build_stage.bind(loading)
	_map_view.build_stage.connect(on_stage)
	await _map_view.build(state.map.grid())
	_map_view.build_stage.disconnect(on_stage)
	_map_view.build_pause = Signal()
	viewport.disable_3d = had_3d
	LoadTimeline.done("map_build")
	print(
		"Map build: %d ms; ribbons %s" % [Time.get_ticks_msec() - map_started, FeatureRibbons.stats]
	)
	LoadTimeline.stage("far_shadow")
	var buildings := _map_view.buildings()
	LoadTimeline.stage("roofs")
	var roofs: Dictionary = (
		_map_view.far_shadow_roofs(float(quality.get("far_shadow_texel_m", 4.0)))
		if buildings and quality.get("far_shadow", false)
		else {}
	)
	LoadTimeline.done("roofs")
	LoadTimeline.stage("bake_start")
	var far_shadow := _far_shadow.start_for(
		_map_view.terrain().lattice, _map_view.vegetation().forest, quality, roofs
	)
	LoadTimeline.done("bake_start")
	if DevTunables.water_errors:
		WaterErrorOverlay.create(self, $HUD, _map_view.surface())
	loading.set_progress(LOAD_AFTER_MAP)
	await _next_frame()
	if far_shadow:
		loading.set_status(MapBuildStatus.FAR_SHADOW)
		LoadTimeline.stage("bake_wait")
		await _finish_far_shadow()
		LoadTimeline.done("bake_wait")
	LoadTimeline.done("far_shadow")
	LoadTimeline.stage("scene_setup")
	_objective_markers.name = "ObjectiveMarkers"
	add_child(_objective_markers)
	_objective_markers.build(state, _map_view.hex_size, _map_view.mesh_height_at, _hud_root)
	_marks.name = "GroundMarks"
	_marks.setup(quality.get("decals_max", 0))
	_marks.damage_source = _map_view.damage
	_marks.real_tracks = quality.get("scene_look", false)
	add_child(_marks)
	_map_view.chunks().register(_marks.chunk_layer(_map_view.terrain().lattice.rect()))
	_wrecks.name = "Wrecks"
	_wrecks.quality = quality
	_units_root.add_child(_wrecks)
	_camera_rig.set_bounds(_map_bounds())
	_setup_minimap(state)
	_salvo_fx_pool = SalvoFxPool.create(self, quality, _map_bounds(), _camera_rig)
	_muzzle_flash = MuzzleFlash.create(self, quality)
	_infantry_fire = InfantryFire.create(self, quality, _salvo_fx_pool)
	_camera_rig.set_ground_query(_map_view.camera_ground_height)
	var center := _map_view.center()
	_camera_rig.set_view(Vector2(center.x, center.z), 0.0, CameraRig.START_DISTANCE)
	_camera_rig.remember_start_view()
	_map_view.set_camera_distance(_camera_rig.distance())
	_camera_rig.clicked.connect(_on_camera_clicked)
	add_child(_deployment)
	(
		_deployment
		. setup(
			_sim,
			human_player,
			_hud,
			_camera_rig,
			_unit_views,
			_place_of,
			_pick,
			_input_allowed,
			_close_menu,
		)
	)
	add_child(_move_preview)
	_move_preview.setup(_hud_root, _place_of)
	_stop_mark.name = "StopMark"
	add_child(_stop_mark)
	_stop_mark.setup(_hud_root, _place_of)
	_overlays.units_per_metre = _flat_place_of(Vector2.RIGHT).x
	add_child(_overlays)
	LoadTimeline.stage("overlays")
	_overlays.setup(_map_view.terrain().lattice)
	_sight_map = state.map.sight_copy()
	LoadTimeline.done("overlays")
	_overlays.add_labels(_hud_root)
	# The chunks plan on worker threads: start them first, so the unit views (main thread only) are
	# built while the workers plan.
	LoadTimeline.done("scene_setup")
	# The chunk prebuild runs beside the unit views; its own stage starts and ends in the coroutine.
	LoadTimeline.stage("chunk_prebuild")
	_prebuild_done = false
	_prebuild_chunks.call(loading)  # a coroutine: runs on in the background, sets _prebuild_done
	loading.set_status("DEPLOYING UNITS")
	state.map.nav()  # built here, behind the loading screen, not by the first selected unit
	LoadTimeline.stage("unit_views")
	for unit: Unit in state.units.values():
		_create_unit_view(unit)
	await _next_frame()
	_prerender_portraits(state)
	await _next_frame()
	LoadTimeline.done("unit_views")
	loading.set_status("PLACING FORESTS FIELDS AND BUILDINGS")
	while not _prebuild_done:
		await _next_frame()
	LoadTimeline.done("chunk_prebuild")
	var full := load_full()
	if not defers_terrain_macro(full):
		LoadTimeline.stage("terrain_macro", TERRAIN_MACRO_GATE)
		await _finish_terrain_macro()
		LoadTimeline.done("terrain_macro")
	loading.set_progress(LOAD_AFTER_CHUNKS)
	loading.set_status("WARMING UP THE RENDERER")
	LoadTimeline.stage("warm_up")
	await _warm_up_map_poses()
	_begin_effect_warm_up()
	await _warm_up(loading)
	_end_effect_warm_up()
	# The map layers' warm-up nodes go before the loading screen (TASK-240b): nothing is left.
	_map_view.end_warm_up()
	LoadTimeline.done("warm_up")
	_conceal_enemy()
	if deployment:  # already behind the briefing: the turn bar must not count the enemy's units
		_hud.set_deployment(DeploymentModel.hud_view(state, human_player, -1))
	_refresh_hud()
	_refresh_selection_ui()
	loading.finish()
	_finish_timeline(timeline)
	if defers_terrain_macro(full):
		_finish_terrain_macro_after(timeline)  # a coroutine: runs on after the loading screen
	is_built = true
	_update_zoom_indicator()
	if campaign:
		_briefing.present(setup, human_player, _battle_name()["lines"])
		_place_briefing()
	else:
		_start_play()


## The loading screen is up, before the build starts: the battle adds nothing to it (the terrain
## viewer adds its live load log, TASK-276).
func _loading_screen_shown(_loading: LoadingScreen) -> void:
	pass


## The briefing is closed (or there was none): the deployment phase when the battle has one, else
## the first turn; the AI moves first when it is its turn.
func _start_play() -> void:
	if deployment and not _sim.state.deployment_used:
		_sim.execute(_begin_deployment_command())
		return
	if _sim.state.is_deploying():
		return  # the briefing was opened again
	if not _sim.state.is_over() and _sim.state.current_player != human_player:
		_run_ai_turns()
	_refresh_hud()


func _begin_deployment_command() -> BeginDeploymentCommand:
	return BeginDeploymentCommand.new([human_player] as Array[int])


## Whether the player may not know of units of `owner_id` yet: the enemy's before START BATTLE.
func _hides(owner_id: int) -> bool:
	return deployment and owner_id != human_player


## The enemy's models, drawn so far behind the loading screen (warm renderer), go out of sight.
func _conceal_enemy() -> void:
	for view: UnitView in _unit_views.values():
		view.visible = not view.concealed


## START BATTLE: the enemy appears and all units press down the grass where they stand.
func _on_deployment_ended() -> void:
	deployment = false
	_phase_over = true
	_deployment.finish()
	for id: int in _unit_views:
		var view: UnitView = _unit_views[id]
		view.reveal()
		_flatten_under(view, _sim.state.get_unit(id).definition)
	_refresh_hud()


## A unit was put elsewhere before the battle: it stands there at once.
func _on_unit_deployed(event: Dictionary) -> void:
	var view: UnitView = _unit_views.get(event["unit_id"])
	if view != null:
		view.set_place(_place_of(event["to"]), BattleCursor.yaw_of(event["facing"]))


func _place_briefing() -> void:
	_briefing.reset_size()
	var screen := get_viewport().get_visible_rect().size
	_briefing.position = ((screen - _briefing.size) / 2.0).floor()


## The load timeline of this scene (TASK-275a): continues the one SceneLoader / a tool started
## when the scene load is still open in it (that stage ends here), else starts a new one now.
func _start_timeline() -> LoadTimeline:
	var timeline := LoadTimeline.active
	if timeline != null and timeline.is_open(LoadTimeline.SCENE_LOAD):
		timeline.end(LoadTimeline.SCENE_LOAD)
		return timeline
	return LoadTimeline.start()


## The loading screen is gone ("scene built"): the timeline ends and prints its line (and with
## LOAD_TIMELINE_BLOCK=1 the per-stage table).
func _finish_timeline(timeline: LoadTimeline) -> void:
	timeline.finish()
	print(timeline.line())
	if OS.get_environment("LOAD_TIMELINE_BLOCK") == "1":
		print(timeline.block())


## The land cover, colour, theatre margin, parcels and tree features of the battle (MapView
## reads them in build), each a stage of the load timeline.
func _load_cover(state: GameState) -> void:
	_map_view.join_ring()  # its worker reads the theatre layer until then (TASK-303)
	LoadTimeline.stage("cover")
	LoadTimeline.stage("land_cover")
	_map_view.land_cover = BattleCover.for_battle(setup, scenario_name, MAP_SEED, state.map.grid())
	RiverWidths.apply(state.map.grid(), _map_view.land_cover)
	LoadTimeline.done("land_cover")
	LoadTimeline.stage("theatre")
	_map_view.theatre = BattleCover.theatre_for_battle(setup, scenario_name, MAP_SEED)
	LoadTimeline.done("theatre")
	LoadTimeline.stage("parcels")
	_map_view.real_parcels = BattleCover.parcels_for_battle(setup, scenario_name, MAP_SEED)
	LoadTimeline.done("parcels")
	LoadTimeline.stage("tree_features")
	_map_view.tree_features = BattleCover.tree_features_for_battle(setup, scenario_name, MAP_SEED)
	LoadTimeline.done("tree_features")
	# Last (TASK-275e): the colour's pixels are read from the tactical layer on a worker while the
	# map build shapes the water; nothing else reads the layer until MapView.build joins it.
	LoadTimeline.stage("colour")
	_map_view.roads_job = RoadCourses.start(state.map.grid(), _map_view.threads)
	_map_view.satellite_job = BattleCover.colour_job(
		setup,
		scenario_name,
		MAP_SEED,
		state.map.grid(),
		_map_view.threads,
		MapView.ring_water_on(_map_view.quality)
	)
	LoadTimeline.done("colour")
	LoadTimeline.done("cover")


## The battle to play: Scenario.from_setup of `setup` when set (scenario_name is then ""), else
## the scenario.
func _initial_state() -> GameState:
	if setup != null:
		scenario_name = ""
		return Scenario.from_setup(setup)
	return Scenario.build(scenario_name, MAP_SEED, FactionRegistry.DEFAULT_IDS)


## Binds the baked far sun shadow (TASK-234) started after the map build – once the render thread
## finished it, waiting at most FAR_SHADOW_FRAMES drawn frames – and, when it baked, cuts the real
## cascades to the near range; the canopy shell (drawn beyond the impostors, past that range) no
## longer casts – the baked map carries its shadow. FAR_SHADOW_NEAR_M=<metres> overrides the range
## (a debug check of the baked shadow's darkness against the real one close up).
func _finish_far_shadow() -> void:
	var frames := 0
	while not _far_shadow.is_done() and frames < FAR_SHADOW_FRAMES:
		await _next_frame()
		frames += 1
	if not _far_shadow.is_done():
		push_warning("Far sun shadow: no bake after %d frames, the far cascades stay" % frames)
	var sun := $Sun as DirectionalLight3D
	var near_m := float(quality["shadow_near_distance_true_m"])
	var override := OS.get_environment("FAR_SHADOW_NEAR_M")
	if override.is_valid_float():
		near_m = override.to_float()
	var near := MapScale.to_units(near_m)
	var baked := _far_shadow.bind(sun, near, float(quality["shadow_near_fade_start_true"]))
	GraphicsQuality.apply_sun(sun, quality, baked)
	if baked and OS.get_environment(ShadowCasterRules.OFF_ENV) != "1":
		# The near casters' cascades follow the cut cascades (TASK-241).
		ShadowCasterRules.apply(sun, quality)
	var shell := _map_view.find_child(ForestShell.NODE, true, false) as GeometryInstance3D
	if baked and shell != null:
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Whether this load builds everything behind the loading screen (LOAD_FULL_ENV = "1").
static func load_full() -> bool:
	return OS.get_environment(LOAD_FULL_ENV) == "1"


## Whether the terrain macro wait runs after the loading screen (TASK-275m): always, unless
## `full` (LOAD_FULL).
static func defers_terrain_macro(full: bool) -> bool:
	return not full


## The terrain macro after the loading screen (TASK-275m): it bakes with its play settings
## (PLAY_PAIRS, only while the camera target stands still), not held in its loading mode while the
## player plays; when it first settles (at most TERRAIN_MACRO_WATCH_FRAMES frames are watched) the
## time is recorded in `timeline` as a deferred stage after its marker and printed as its
## "Load deferred:" line, plus the macro's "Terrain macro:" numbers.
func _finish_terrain_macro_after(timeline: LoadTimeline) -> void:
	var macro := _map_view.terrain_macro()
	if macro == null:
		return
	macro.end_loading()
	var from := Time.get_ticks_usec()
	var frames := 0
	while not macro.is_settled() and frames < TERRAIN_MACRO_WATCH_FRAMES:
		await _next_frame()
		frames += 1
		if not is_inside_tree():
			return  # the scene was left while it baked
	timeline.record_after("terrain_macro", from, Time.get_ticks_usec())
	print(timeline.deferred_line())
	print(
		(
			"Terrain macro: %s after the loading screen, %d frames; %s"
			% ["settled" if macro.is_settled() else "NOT settled", frames, macro.stats()]
		)
	)


## Lets the far macro texture of the ground (TASK-235) bake the chunks around the start camera
## behind the loading screen (LOAD_PAIRS a frame, at most TERRAIN_MACRO_FRAMES frames), then drops
## the extra bake viewports and prints its numbers. A chunk not baked by then runs the full
## material until its bake lands.
func _finish_terrain_macro() -> void:
	var macro := _map_view.terrain_macro()
	if macro == null:
		return
	macro.hold_loading = true
	var started := Time.get_ticks_msec()
	var frames := 0
	while not macro.is_settled() and frames < TERRAIN_MACRO_FRAMES:
		await _next_frame()
		frames += 1
	macro.end_loading()
	print(
		(
			"Terrain macro: %d ms, %d frames; %s"
			% [Time.get_ticks_msec() - started, frames, macro.stats()]
		)
	)


## The build is split into stages with a drawn frame between them, so the loading screen's
## hatch keeps moving (a single blocking build would freeze it).
func _next_frame() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw


## The loading screen's status line and bar for a MapView build stage (MapBuildStatus).
func _show_build_stage(stage: StringName, loading: LoadingScreen) -> void:
	var status := MapBuildStatus.status_of(stage)
	if status == "":
		return
	loading.set_status(status)
	loading.set_progress(MapBuildStatus.progress_of(stage, LOAD_AFTER_HUD, LOAD_AFTER_MAP))


## Builds the world around the start camera (terrain, trees, buildings, roads, ... – the chunks the
## rings ask for, TASK-072b) behind the loading screen: planned on worker threads, built within a
## generous budget per frame, so the first seconds of the battle are not spent building it. Each
## layer follows its start rule (TASK-275m, ChunkRings.start_reach_m: a limited layer only the
## start view, the rest streams in after the first frame), unless LOAD_FULL.
func _prebuild_chunks(loading: LoadingScreen) -> void:
	_map_view.set_camera_target(_camera_rig.target())
	var chunks := _map_view.chunks()
	var budget := chunks.budget_usec
	chunks.budget_usec = PREBUILD_CHUNK_BUDGET_USEC
	chunks.limit_start = not load_full()
	_map_view.set_start_view(get_viewport().get_camera_3d())
	chunks.loading = true
	var started := Time.get_ticks_msec()
	var first_usec := Time.get_ticks_usec()
	var process_usec := 0  # main thread inside ChunkManager.process
	var frames := 0
	var wait_usec := 0  # main thread waiting for drawn frames (the workers plan meanwhile)
	var most := 1  # the most jobs seen waiting: the scan may add more, so the total grows
	while not chunks.is_settled():
		var step := Time.get_ticks_usec()
		chunks.process()
		process_usec += Time.get_ticks_usec() - step
		most = maxi(most, chunks.remaining())
		var done := 1.0 - float(chunks.remaining()) / most
		loading.set_progress(lerpf(LOAD_AFTER_MAP, LOAD_AFTER_CHUNKS, done))
		var waited := Time.get_ticks_usec()
		await _next_frame()
		wait_usec += Time.get_ticks_usec() - waited
		frames += 1
		if not is_inside_tree():
			return  # the scene was left mid-load (this coroutine runs un-awaited)
	chunks.loading = false
	chunks.budget_usec = budget
	print("Chunk prebuild: %d ms; per layer %s" % [Time.get_ticks_msec() - started, chunks.stats()])
	_record_prebuild(chunks.stats(), first_usec, process_usec, [frames, wait_usec])
	_prebuild_done = true


## The chunk prebuild in the load timeline (TASK-275a), under the open "chunk_prebuild" stage:
## the main thread's summed ChunkManager.process time with each layer's main-thread prepare and
## build inside it, the drawn frames it waited for (`frames` = [count, usec]: loading screen
## frames while the workers plan; other coroutines of the scene run in them too) and each
## layer's summed worker plan time.
func _record_prebuild(stats: Dictionary, from: int, process_usec: int, frames: Array) -> void:
	var timeline := LoadTimeline.active
	if timeline == null:
		return
	var main := timeline.record("chunk_process (main)", from, from + process_usec)
	for id: StringName in stats:
		var layer: Dictionary = stats[id]
		for key: String in ["prepare_ms", "build_ms"]:
			var usec := int(float(layer.get(key, 0.0)) * 1000.0)
			if usec >= 1000:
				timeline.record_in(main, "%s %s" % [key.trim_suffix("_ms"), id], from, from + usec)
	for id: StringName in stats:
		var plan := int(float(stats[id]["plan_ms"]) * 1000.0)
		if plan >= 1000:
			timeline.record("plan %s" % id, from, from + plan, LoadTimeline.Lane.WORKER)
	var wait := int(frames[1])
	timeline.record("frame waits (%d frames)" % frames[0], from, from + wait)


## The first frames of the finished scene are slow (shader pipelines, texture uploads). They are
## rendered under the loading screen: wait until the frame time settles (WarmUp), or give up
## after a while.
func _warm_up(loading: LoadingScreen) -> void:
	var warm_up := WarmUp.new()
	var deadline := Time.get_ticks_msec() + WARM_UP_MAX_MS
	while not warm_up.is_settled() and Time.get_ticks_msec() < deadline:
		await _next_frame()
		warm_up.add_frame(get_process_delta_time())
		var elapsed := float(Time.get_ticks_msec() - deadline + WARM_UP_MAX_MS) / WARM_UP_MAX_MS
		loading.set_progress(lerpf(LOAD_AFTER_CHUNKS, 1.0, minf(elapsed, 1.0) * 0.9))
	# The camera-centred layers (full trees, shrubs, grass) are built by the frames above.
	print("Camera chunk layers: %s" % _map_view.vegetation().chunks.stats())


## The start camera visits MapWarmUp's poses under the loading screen (TASK-240b): the map layers
## a closer or a farther look draws compile their pipelines now, not at the player's first look at
## a forest, lake or shore. The map view does not process meanwhile, and the camera returns to the
## start view; the line printed says whether the chunk state is unchanged.
func _warm_up_map_poses() -> void:
	var warm := MapWarmUp.new()
	var managers: Array[ChunkManager] = [_map_view.chunks(), _map_view.vegetation().chunks]
	var before := MapWarmUp.chunk_state(managers)
	var started := Time.get_ticks_msec()
	if not warm.begin(_camera_rig, _map_view):
		return
	# The pose frames run at the focused cap even in a background window (FramePacing's 5 FPS would
	# make them ~2.8 s instead of ~0.23 s); the cap of the window's state comes back afterwards.
	Engine.max_fps = FramePacing.max_fps(true)
	await _next_frame()
	while warm.step():
		await _next_frame()
	warm.end()
	Engine.max_fps = FramePacing.max_fps(get_window().has_focus())
	print(
		(
			"Map warm-up: %d poses, %d frames, %d ms; chunks unchanged: %s"
			% [
				MapWarmUp.poses(0.0).size(),
				warm.frames_drawn,
				Time.get_ticks_msec() - started,
				MapWarmUp.chunk_state(managers) == before,
			]
		)
	)


## Every combat effect and ground overlay shows a speck of each of its pieces in front of the start
## camera while the loading screen covers the view (TASK-240): their materials and pipelines compile
## behind the loading screen, not as a hitch at the first shot, salvo or wreck smoke. Only what the
## current quality level uses exists here (a pool missing on LOW is skipped).
## _end_effect_warm_up() returns them idle.
func _begin_effect_warm_up() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var at := (
		camera.global_position
		- camera.global_basis.z * maxf(camera.near * 4.0, EFFECT_WARM_UP_DISTANCE)
	)
	if _muzzle_flash != null:
		_muzzle_flash.warm_up(at)
	if _salvo_fx_pool != null:
		_salvo_fx_pool.warm_up(at)
	if _infantry_fire != null:
		_infantry_fire.warm_up(at)
	_warm_volley = RocketVolley.warm_up(self, at)
	if _wrecks.smoke_pool() != null:
		_wrecks.smoke_pool().warm_up(at)
	_overlays.warm_up(_camera_rig.target() / _overlays.units_per_metre)


func _end_effect_warm_up() -> void:
	_overlays.end_warm_up()
	if _muzzle_flash != null:
		_muzzle_flash.end_warm_up()
	if _salvo_fx_pool != null:
		_salvo_fx_pool.end_warm_up()
	if _infantry_fire != null:
		_infantry_fire.end_warm_up()
	if _warm_volley != null:
		_warm_volley.end_warm_up()
		_warm_volley = null
	if _wrecks.smoke_pool() != null:
		_wrecks.smoke_pool().end_warm_up()


## Throttles the frame rate while the window is in the background; frees the baked far shadow.
func _notification(what: int) -> void:
	FramePacing.apply_notification(what)
	if what == NOTIFICATION_PREDELETE:
		_far_shadow.free_all()
		MoodAir.release(self)


## Picks LOW/HIGH/ULTRA (`--quality=` user argument, else the menu's settings, else detected from
## renderer and adapter) and applies the environment, sun and viewport switches this scene owns.
func _setup_graphics_quality() -> void:
	var args := OS.get_cmdline_user_args()
	var override := DevTunables.quality_override()
	var adapter := RenderingServer.get_video_adapter_name()
	var level: GraphicsQuality.Level
	var source := "auto: %s" % adapter
	if override >= 0:
		level = override as GraphicsQuality.Level
	else:
		level = GraphicsQuality.pick(args, RenderingServer.get_current_rendering_method(), adapter)
	if override >= 0 or GraphicsQuality.parse_override(args) >= 0:
		source = "override"
	elif GraphicsQuality.player_choice >= 0:
		source = "settings"
	var aa := GraphicsQuality.parse_aa(args, OS.get_environment(GraphicsQuality.AA_ENV))
	quality = GraphicsQuality.features(
		level,
		aa if aa != &"" else GraphicsQuality.AA_DEFAULT,
		GraphicsQuality.parse_dynres(args, OS.get_environment(GraphicsQuality.DYNRES_ENV))
	)
	# The first word is the quality key of docs/perf/history.csv (tools/perf_history.py): plain
	# HIGH rows were recorded with 4x MSAA, so any other AA mode (the FSR2 default too) or dynamic
	# resolution gets its own key and is never compared with them.
	quality_name = GraphicsQuality.level_name(level)
	var key := quality_name
	if quality["aa"] != GraphicsQuality.AA_HISTORY_BASE and level != GraphicsQuality.Level.LOW:
		key += "/" + String(quality["aa"])
	if quality["dynamic_resolution"]:
		key += "+dynres"
	print("Graphics quality: %s (%s)" % [key, source])
	var mood: BattleMood = null
	if quality.get("mood", false):
		mood = BattleMood.load_named(OS.get_environment(BattleMood.ENV))
		print("Battle mood: %s" % mood.resource_path.get_file().get_basename())
	var scene: SceneLook = SceneLook.shipped() if quality.get("scene_look", false) else null
	MoodAir.prepare(mood, self, scene)  # before anything reads the look (sun, clouds, grade)
	var world_env := $WorldEnvironment as WorldEnvironment
	# Own copy: the resource is shared and cached, runtime switches must not leak into it.
	world_env.environment = world_env.environment.duplicate() as Environment
	GraphicsQuality.apply_environment(world_env.environment, quality)
	GraphicsQuality.apply_sun($Sun as DirectionalLight3D, quality)
	LookPreset.apply_to_sun($Sun as DirectionalLight3D, world_env.environment)
	GraphicsQuality.apply_viewport(get_viewport(), quality)
	MoodAir.attach(self, mood, world_env.environment, quality)
	if quality["dynamic_resolution"]:
		var driver := DynamicResolutionDriver.new()
		driver.name = "DynamicResolution"
		add_child(driver)
		driver.setup(get_viewport(), quality["render_scale"])
	_map_view.quality = quality


## The minimap (TASK-280): terrain from the map's land cover, clicks move the camera.
func _setup_minimap(state: GameState) -> void:
	var minimap := _hud.minimap()
	minimap.setup_map(
		state.map.grid(),
		_map_view.land_cover,
		_camera_rig.bounds(),
		_map_view.hex_size,
		human_player
	)
	minimap.navigate.connect(
		func(world: Vector2, live: bool) -> void:
			if live:
				_camera_rig.set_target(world)
			else:
				_camera_rig.ease_to(world)
	)
	minimap.north_pressed.connect(func() -> void: _camera_rig.ease_to(_camera_rig.target(), 0.0))
	minimap.reset_pressed.connect(func() -> void: _camera_rig.reset_view())
	minimap.zoom_notch.connect(func(notches: float) -> void: _camera_rig.zoom_step(notches))
	_update_minimap_units()


func _update_minimap_units() -> void:
	if _hud != null:
		var selected := _deployment.picked_id() if deployment else _selected_unit_id
		_hud.minimap().set_units(_sim.state, selected, human_player if deployment else -1)


func _update_zoom_indicator() -> void:
	var viewport := get_viewport().get_visible_rect().size
	_hud.minimap().set_camera(
		_camera_rig.target(),
		_camera_rig.yaw(),
		_camera_rig.distance(),
		_camera_rig.pitch(),
		_camera_rig.fov_degrees(),
		_camera_rig.look_height(),
		viewport.x / maxf(viewport.y, 1.0)
	)
	var mpu := MapScale.metres_per_unit
	_hud.set_zoom(
		_camera_rig.distance() * mpu,
		_camera_rig.height_above_target() * mpu,
		DevTunables.camera_min_distance() * mpu,
		DevTunables.camera_max_distance() * mpu
	)


## The ground and the unit under the cursor are picked here, once per frame at most: when the mouse
## moved, or the camera moved under a still cursor (keys, wheel). Not during a camera drag.
func _process(_delta: float) -> void:
	if not is_built:
		return
	_refresh_hover()
	_update_target_tag()
	_update_zoom_indicator()
	_map_view.set_camera_distance(_camera_rig.distance())
	_map_view.set_camera_target(_camera_rig.target())
	_layout_markers()
	_move_preview.follow(get_viewport().get_camera_3d(), _camera_rig.distance())
	if _stop_mark.is_shown() and Time.get_ticks_msec() >= _stop_shown_until:
		_stop_mark.clear()
	_stop_mark.follow(get_viewport().get_camera_3d(), _camera_rig.distance())


func _refresh_hover() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _camera_rig.is_dragging():
		return
	if camera.global_transform != _last_camera_transform:
		_last_camera_transform = camera.global_transform
		_mouse = get_viewport().get_mouse_position()
		_hover_dirty = true
	if not _hover_dirty:
		return
	_hover_dirty = false
	var pick := _pick(_mouse)
	_set_hover(pick["point"], pick["unit"])
	_deployment.hover(pick["point"], _mouse)
	if _preview_model.is_empty() and _shows_move_preview(_sim.state.get_unit(_selected_unit_id)):
		_refresh_move_preview()  # a closed menu gives the cursor back


func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse = motion.position
		_hover_dirty = true
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not is_built:
		return
	if key.keycode == KEY_F5:  # saving only reads the history, so it works at any time
		_save_match()
		return
	# View settings (minimap), like the camera keys; then the deployment screen's own keys.
	if _view_key(key) or _deployment_key(key):
		return
	if _campaign_key(key.keycode) or _menu_key(key) or _deployment.is_active():
		return
	if (
		not _input_allowed()
		or _orders.handle_key(key.keycode)
		or _target_ring.handle_key(key.keycode)
	):
		return
	if key.keycode == KEY_ENTER:
		_end_human_turn()
	elif key.keycode == KEY_ESCAPE:
		if not cancel_fire_support():
			_select(-1)
	elif key.keycode == KEY_F and not (key.ctrl_pressed or key.alt_pressed or key.meta_pressed):
		toggle_fire_support()


## Tab, Esc and Enter of the deployment phase; true when it used the key.
func _deployment_key(key: InputEventKey) -> bool:
	if not (_deployment.is_active() and _input_allowed() and _deployment.handle_key(key.keycode)):
		return false
	get_viewport().set_input_as_handled()
	_update_minimap_units()
	return true


## M folds the minimap; true when the key was it.
func _view_key(key: InputEventKey) -> bool:
	var plain := not (key.ctrl_pressed or key.alt_pressed or key.meta_pressed)
	if not plain or (is_inside_tree() and get_viewport().gui_get_focus_owner() is LineEdit):
		return false
	if key.keycode != KEY_M:
		return false
	_hud.minimap().toggle_collapsed()
	return true


## Esc closes the menu (or its question), then deselects; with nothing left to close it opens the
## menu (like the staff map), also after the game is over.
func _menu_key(key: InputEventKey) -> bool:
	if key.keycode != KEY_ESCAPE or _menu == null:
		return false
	if _menu.close_topmost():
		return true
	if _orders.is_open() or _orders.is_targeting():
		return false  # Esc closes the orders menu / its targeting mode first
	if _selected_unit_id >= 0:
		return false
	if _target_ring.handle_key(key.keycode):
		return true
	_menu.toggle()
	return true


## Leave confirmed in the menu. A campaign battle that is not over is finished by auto-resolve from
## the state reached and the staff map comes back with the result (Session.leave_battle); a
## finished one reports like the end screen's button; any other battle returns to the main menu.
func _leave_battle() -> void:
	if campaign:
		if _is_playing_events():
			return
		var done := (
			Session.finish_battle(_sim) if _sim.state.is_over() else Session.leave_battle(_sim)
		)
		if done:
			Session.change_scene(get_tree(), Session.STAFF_MAP_SCENE)
		return
	get_tree().change_scene_to_file(MENU_SCENE)


## Keys of a campaign battle: Enter / Esc / Space close the briefing (every other key waits for
## it), Enter on the end screen reports to the staff. True when the key was used.
func _campaign_key(keycode: Key) -> bool:
	if _briefing != null and _briefing.visible:
		if keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_SPACE]:
			_briefing.close()
		return true
	if campaign and _sim.state.is_over() and keycode in [KEY_ENTER, KEY_KP_ENTER]:
		report_to_staff()
		return true
	if keycode == KEY_O:
		return show_briefing()
	return false


## The campaign battle's name for the human ({lines, line}, TASK-168): computed from the pending
## contact battle of the running operation, as the cut setup has no operational hex.
func _battle_name() -> Dictionary:
	var state: OperationalState = null
	if Session.simulation != null:
		state = Session.simulation.state
	return BattleNameText.pending(state, human_player)


## O / the OBJECTIVES button / a click on the mission line: the briefing again, to check the
## objectives at any time of a campaign battle. False when there is none or the player cannot act.
func show_briefing() -> bool:
	if not campaign or _briefing == null or _briefing.visible or not _input_allowed():
		return false
	if _menu != null and _menu.is_open():
		return false
	_briefing.present(setup, human_player, _battle_name()["lines"])
	_place_briefing()
	return true


## The end screen's Report to staff (campaign battle, game over): the result goes into the
## operation (Session.finish_battle -> ResolveBattleCommand) and the staff map comes back.
func report_to_staff() -> bool:
	if not campaign or _is_playing_events() or not Session.finish_battle(_sim):
		return false
	Session.change_scene(get_tree(), Session.STAFF_MAP_SCENE)
	return true


## Screenshot debug hook (tools/screenshot.gd): selects a unit and hovers a point two tiles east.
func debug_select_and_hover(unit_id: int) -> void:
	_select(unit_id)
	var unit := _sim.state.get_unit(unit_id)
	if unit != null:
		_debug_hover(unit.position + Vector2(2.0 * TacticalSpace.TILE_PITCH_M, 0.0))
	var started := Time.get_ticks_usec()
	_overlays.finish_sight()
	var sight_ms := (Time.get_ticks_usec() - started) / 1000.0
	print(
		(
			"Overlays: reach %.2f ms, range %.2f ms, sight rays %.1f ms (on a worker in play)"
			% [_overlays.reach_ms, _overlays.range_ms, sight_ms]
		)
	)
	_update_target_tag()  # _process is disabled in the screenshot tool


## Screenshot debug hook (tools/screenshot.gd `order_target:<unit>-<slot>-<metres>`): hovers the
## point `metres` south of the unit.
func debug_hover_south(unit_id: int, metres: float) -> void:
	var unit := _sim.state.get_unit(unit_id)
	if unit != null:
		_debug_hover(unit.position + Vector2(0.0, metres))


## Hovers metre point `p` without a mouse (_process is off in the screenshot tool).
func _debug_hover(p: Vector2, unit: Unit = null) -> void:
	_set_hover(p if _sim.state.map.in_bounds(p) else null, unit)
	_move_preview.follow(get_viewport().get_camera_3d(), _camera_rig.distance())


## Screenshot debug hook (tools/screenshot.gd `move:` shots, TASK-210): selects the unit and hovers
## a point of a move: "track" = a reachable one whose track bends most round an obstacle, else the
## nearest one refused for that reason (MovePreviewModel.TEXTS).
func debug_hover_move(unit_id: int, kind: StringName) -> void:
	var state := _sim.state
	var unit := state.get_unit(unit_id)
	if unit == null:
		push_error("debug_hover_move: no unit %d" % unit_id)
		return
	_select(unit_id)
	var best: Variant = null
	var best_bend := 1.05
	for ring in range(2, 40):
		for i in 24:
			var p := TacticalSpace.snap(
				unit.position + Vector2.from_angle(TAU * i / 24.0) * ring * 50.0
			)
			var model := MovePreviewModel.build(state, unit, p)
			if kind != &"track" and model["reason"] == kind:
				_debug_hover(p)
				return
			if kind == &"track" and model["ok"]:
				var length := 0.0
				var path: PackedVector2Array = model["path"]
				for k in range(1, path.size()):
					length += path[k - 1].distance_to(path[k])
				var bend := length / unit.position.distance_to(p)
				if bend > best_bend and length > 300.0:
					best_bend = bend
					best = p
	if best == null:
		push_error("debug_hover_move: no '%s' point round unit %d" % [kind, unit_id])
		return
	_debug_hover(best)


## Screenshot hook (tools/screenshot.gd `stop:` shots, TASK-211): the mark of an interrupted move of
## the player's unit, 100 m beside it (the state is untouched).
func debug_stop_mark(unit_id: int) -> void:
	var unit := _sim.state.get_unit(unit_id)
	if unit == null:
		push_error("debug_stop_mark: no unit %d" % unit_id)
		return
	var at := unit.position + Vector2(100.0, 0.0)
	_show_stop({"unit_id": unit_id, "at": at, "reason": &"sight"})
	_stop_mark.follow(get_viewport().get_camera_3d(), _camera_rig.distance())


## Screenshot hook (tools/screenshot.gd `deploy:` shots): the deployment phase in state `kind`
## (DeploymentScreen.debug_show), "start" = START BATTLE pressed.
func debug_deployment(kind: String) -> void:
	if not _deployment.is_active():
		push_error("debug_deployment: the battle has no deployment phase")
		return
	if kind == "start":
		_deployment.process_mode = Node.PROCESS_MODE_ALWAYS  # the area's fade, the scene is paused
		_deployment.start()
		return
	_deployment.debug_show(kind)
	_update_minimap_units()


## Screenshot debug hook (tools/screenshot.gd `pair:` shots, TASK-210): puts own unit `other_id` as
## close to `unit_id` as the rules allow and clicks `other_id`'s model through the real click path.
func debug_click_pair(unit_id: int, other_id: int) -> void:
	var state := _sim.state
	var other := state.get_unit(other_id)
	other.position = TargetRingController.debug_free_point(state, unit_id, other_id)
	var view: UnitView = _unit_views[other_id]
	view.position = _unit_place(other)
	view.refresh_label()
	(_unit_views[unit_id] as UnitView).refresh_label()
	var camera := get_viewport().get_camera_3d()
	var at := camera.unproject_position(view.position + Vector3.UP * view.model_box().size.y * 0.5)
	_on_camera_clicked(at, MOUSE_BUTTON_LEFT)
	print("Clicked unit %d, selected %d" % [other_id, _selected_unit_id])
	var pick := _pick(at)
	_set_hover(pick["point"], pick["unit"])


## Screenshot debug hook (tools/screenshot.gd): hovers the unit, the mouse on it.
func debug_hover_unit(unit_id: int) -> void:
	var on_unit: Variant = _target_ring.screen_position(unit_id)
	get_viewport().warp_mouse(on_unit if on_unit != null else get_viewport().size * 0.4)
	var unit := _sim.state.get_unit(unit_id)
	if unit != null:
		_debug_hover(unit.position, unit)
	_update_target_tag()


## Screenshot debug hook (tools/screenshot.gd `hex:` shots): hovers a tile for the terrain strip,
## "<col>-<row>" (offset) or "rail" (a station hex of the railway, else any rail hex, TASK-299).
func debug_hover_hex(spec: String) -> void:
	var grid := _sim.state.map.grid()
	var coord: Variant = null
	if spec == "rail":
		for point in grid.rail_points():
			var c := Hex.from_world(
				Vector3(point.position.x, 0.0, point.position.y) / MapScale.metres_per_unit,
				Hex.SIZE
			)
			if point.kind == RailPoint.Kind.STATION and grid.has_tile(c):
				coord = c
				break
		if coord == null:
			for c: Vector2i in grid.coords():
				if grid.rail_links(c) != 0:
					coord = c
					break
	else:
		var parts := spec.split("-")
		if parts.size() == 2:
			coord = MapTiles.offset_to_axial(parts[0].to_int(), parts[1].to_int())
	if coord != null:
		_debug_hover(TacticalSpace.snap(_sim.state.map.hex_centre(coord)))


## Screenshot hook (tag/ring shots), debug only: puts `target_id` next to `attacker_id` directly.
func debug_place_next_to(attacker_id: int, target_id: int) -> void:
	var target := _sim.state.get_unit(target_id)
	target.position = TargetRingController.debug_target_point(_sim.state, attacker_id, target_id)
	var view: UnitView = _unit_views[target_id]
	view.position = _unit_place(target)
	view.refresh_label()


## Screenshot hook (order_target shot, TASK-082), debug only: when the unit has no Blind fire
## target, moves the nearest enemy onto free ground in the order's range.
func debug_enemy_in_blind_range(unit_id: int) -> void:
	var state := _sim.state
	var unit := state.get_unit(unit_id)
	if unit == null or not OrdersMenuModel.enemies(state, unit_id).is_empty():
		return
	var nearest: Unit = null
	for other: Unit in state.units.values():
		if other.is_alive() and other.owner_id != unit.owner_id:
			if (
				nearest == null
				or (
					other.position.distance_to(unit.position)
					< nearest.position.distance_to(unit.position)
				)
			):
				nearest = other
	if nearest == null:
		return
	var reach := OrderRules.definition(OrderRules.BLIND_FIRE).range_m_for(
		unit.definition.unit_class
	)
	for i in 16:
		var p := TacticalSpace.snap(
			unit.position + Vector2.from_angle(TAU * i / 16.0) * (reach.x + reach.y) * 0.5
		)
		if Movement.stand_problem(state, nearest, p) == "":
			nearest.position = p
			var view: UnitView = _unit_views[nearest.id]
			view.position = _unit_place(nearest)
			view.refresh_label()
			return


## Screenshot debug hook (tools/screenshot.gd): points the camera at a unit's tile.
func debug_focus_camera(
	unit_id: int, yaw: float, distance: float, pitch_offset: float = 0.0
) -> void:
	var unit := _sim.state.get_unit(unit_id)
	if unit == null:
		push_error("debug_focus_camera: no unit %d" % unit_id)
		return
	var focus := _unit_place(unit)
	_camera_rig.set_pitch_offset(pitch_offset)
	debug_focus_point(Vector2(focus.x, focus.z), yaw, distance)


## Screenshot debug hook (tools/screenshot.gd, SCREENSHOT_MIN_DISTANCE, TASK-110 study): lets the
## debug camera go closer than the player's zoom limit.
func debug_min_camera_distance(distance: float) -> void:
	_camera_rig.set_min_distance_override(distance)


## Screenshot debug hook (tools/screenshot.gd, SCREENSHOT_FOCUS): points the camera at a world
## point (XZ), e.g. the middle of a forest for the frame-time probe.
func debug_focus_point(target: Vector2, yaw: float, distance: float) -> void:
	_camera_rig.set_view(target, yaw, distance)
	_update_zoom_indicator()
	if debug_near_layers:
		_map_view.set_camera_distance(_camera_rig.distance())
	# _process is disabled in the screenshot tool. Every view, not only _unit_views: the crowd of
	# debug_stress would keep the size floor (ModelSizeFloor) of the camera it was built under.
	for view: UnitView in find_children("*", "UnitView", true, false):
		view.refresh_label()
	_layout_markers()
	debug_build_grass()


## Debug hook (tools/terrain_macro_debug.gd): the far macro texture of the ground, null when off.
func debug_terrain_macro() -> TerrainMacro:
	return _map_view.terrain_macro()


## Screenshot debug hook (tools/screenshot.gd, SCREENSHOT_PAN, TASK-235): the camera at `progress`
## (0..1) of a west-to-east sweep across the middle of the map, with the chunks streaming as in
## play (the map view processes although the screenshot tool stops the battle's processing).
func debug_pan(progress: float, yaw: float, distance: float) -> void:
	var rect := _camera_rig.bounds()
	var target := Vector2(lerpf(rect.position.x, rect.end.x, progress), rect.get_center().y)
	debug_move_camera(target, yaw, distance)


## Screenshot debug hook (tools/screenshot.gd zoom: shots, the pan probe): moves the camera as play
## does – the map view processes and its chunks stream within their frame budget (no
## finish_chunks, unlike debug_focus_point).
func debug_move_camera(target: Vector2, yaw: float, distance: float) -> void:
	_camera_rig.set_view(target, yaw, distance)
	_update_zoom_indicator()
	_map_view.process_mode = Node.PROCESS_MODE_ALWAYS
	_map_view.set_camera_distance(_camera_rig.distance())
	_map_view.set_camera_target(_camera_rig.target())


## Debug aid (tools/screenshot.gd, SCREENSHOT_NOTICE): shows one HUD notice so it can be
## photographed: "toast", "targeting", "banner" or "loading".
func debug_notice(kind: String) -> void:
	match kind:
		"toast":
			_hud.show_toast(REJECT_TOASTS["out_of_range"])
		"targeting":
			_hud.show_targeting("Blind fire", "TANK #2", "Select an enemy in range")
		"banner":
			_hud.on_turn_started(_sim.state, _sim.state.turn + 1, 1)
		"loading":
			var loading := LoadingScreen.new()
			loading.set_operation(_sim.state.operation_name)
			loading.set_status("BUILDING THE BATTLEFIELD")
			loading.set_task(BattleBriefing.loading_task(setup, _sim.state, human_player))
			loading.set_progress(0.6)
			$HUD.add_child(loading)
		_:
			push_error("debug_notice: unknown kind '%s'" % kind)


## Screenshot tool (SCREENSHOT_SHOTS=result:<kind>): the result banner of a battle that ended
## as `kind` (DebugResult, a throwaway state; the simulation is not touched).
func debug_result(kind: String) -> void:
	var ended := DebugResult.ended_state(scenario_name, MAP_SEED, kind, setup)
	if ended != null:
		_hud.refresh(ended)


## Screenshot tool (SCREENSHOT_SHOTS=briefing / report:<kind>): the campaign battle's briefing
## and, with `kind`, its end screen (the report banner with Report to staff), on a demo mission
## for the human (attack the scenario's first objective hex, else the map centre; 12 turns).
func debug_campaign(kind: String) -> void:
	var demo := BattleSetup.new()
	demo.operation_name = _sim.state.operation_name
	var objective := (
		_sim.state.objectives.points[0]
		if not _sim.state.objectives.points.is_empty()
		else _sim.state.map.bounds_m.get_center()
	)
	demo.attacker = human_player
	demo.objectives = ContactMap.objectives(
		human_player, objective, 12, _sim.state.objectives.radius_m
	)
	for player in _sim.state.player_count:
		var mission := BattleSetup.Mission.new()
		mission.task = &"attack" if player == human_player else &"defend"
		mission.intent_key = ContactRules.INTENT_MOVE
		mission.intent_args = [6, 1]
		mission.formation_name = "1st Armoured Battalion"
		demo.missions.append(mission)
	campaign = true
	_hud.set_campaign(BattleBriefing.reminder(demo, human_player))
	if kind == "":
		_briefing.present(demo, human_player)
		_place_briefing()
		return
	_briefing.close()
	debug_result(kind)


## Screenshot tool: _process is disabled, so build the chunks around the camera now.
func debug_build_grass() -> void:
	_map_view.finish_chunks(_camera_rig.target())


## Writes the command history (+ seed) to MatchSaver.LAST_MATCH_PATH and prints where it went.
func _save_match() -> void:
	if setup != null:
		print("Match not saved: a battle from a setup has no scenario to replay")
		return
	var record := MatchRecord.from_simulation(_sim, MAP_SEED, scenario_name)
	if MatchSaver.save(record) == OK:
		var path := ProjectSettings.globalize_path(MatchSaver.LAST_MATCH_PATH)
		print("Match saved (%d commands): %s" % [record.commands.size(), path])


## A click that never became a camera drag: the orders menu first (TASK-082: RMB on an own unit
## opens it, its targeting mode takes the clicks), then the unit ring (RMB on an enemy opens it,
## any click closes it), then LMB selects/moves/attacks and RMB on the ground deselects, which also
## drops the planned move (TASK-210; Esc does the same).
func _on_camera_clicked(screen_position: Vector2, button: MouseButton) -> void:
	if _close_menu():
		return
	if not _input_allowed():
		return
	var pick := _pick(screen_position)
	var point: Variant = pick["point"]
	var clicked: Unit = pick["unit"]
	if _deployment.is_active():
		_deployment.handle_click(button, clicked)
		_update_minimap_units()
		return
	if _fire_support_mode:
		if button == MOUSE_BUTTON_RIGHT:
			cancel_fire_support()
		else:
			fire_support_click(clicked)
		return
	if _orders.handle_click(button, point, clicked):
		_target_ring.close()
		return
	if _target_ring.handle_click(button, clicked, _selected_unit_id):
		return
	if button == MOUSE_BUTTON_RIGHT:
		_select(-1)
	else:
		_on_map_clicked(point, clicked)


## A click on the map closes the menu, like the staff map; true when one was open.
func _close_menu() -> bool:
	return _menu != null and _menu.close()


## Clicks and keys are dropped (not buffered) while animations play or it isn't the human's turn.
func _input_allowed() -> bool:
	if _is_playing_events():
		return false
	if _briefing != null and _briefing.visible:
		return false
	if _menu != null and _menu.is_open():
		return false
	if _sim.state.is_deploying():
		return _sim.state.deploying_player() == human_player
	return not _sim.state.is_over() and _sim.state.current_player == human_player


func _map_bounds() -> Rect2:
	var centers: Array[Vector3] = []
	for c in _sim.state.map.grid().coords():
		centers.append(Hex.to_world(c, _map_view.hex_size))
	return CameraMath.map_bounds(centers, _map_view.hex_size)


## World point on the ground where `unit` stands.
func _unit_place(unit: Unit) -> Vector3:
	return _place_of(unit.position)


## World point of metre position `p`, at height 0.
func _flat_place_of(p: Vector2) -> Vector3:
	return BattleCursor.world_of(_sim.state, p, _map_view.hex_size)


## World point on the ground of metre position `p`.
func _place_of(p: Vector2) -> Vector3:
	return _map_view.ground_point(_flat_place_of(p))


func _create_unit_view(unit: Unit) -> void:
	var view := UnitView.new()
	_units_root.add_child(view)
	view.quality = quality
	view.light_pool = _wrecks.light_pool()
	view.motion_pool = _wrecks.motion_pool()
	if _sim.state.vehicle_level or _debug_condition:
		view.condition = UnitCondition.new(_wrecks.smoke_pool())
	view.concealed = _hides(unit.owner_id)
	view.terrain_at = _terrain_at
	view.footprint_radius = _sim.state.radius_of(unit) * _overlays.units_per_metre
	_ground_view(view)
	view.setup(
		unit, _sim.state.faction_of(unit.owner_id), _unit_place(unit), _hud_root, _marker_ground()
	)
	view.set_facing_yaw(BattleCursor.yaw_of(unit.facing))
	_unit_views[unit.id] = view
	if not deployment:  # else at the start: the units may still move, and flat grass tells of an enemy
		_flatten_under(view, unit.definition)


## What clears the parked cars for `view` (ULTRA; null: there are none).
func _clearance(view: UnitView) -> CarClearance:
	var cars := _map_view.cars()
	return CarClearance.new(cars, SceneGround.life(), view) if cars != null else null


## The ground the selection marker lies on: ULTRA's units stand on the drawn one, so it does too.
func _marker_ground() -> Callable:
	if quality.get("scene_look", false):
		return _map_view.unit_ground_height
	return _map_view.mesh_height_at


## ULTRA (TASK-317f): the unit stands on the ground the player sees.
func _ground_view(view: UnitView) -> void:
	if quality.get("scene_look", false):
		view.footing = _map_view.unit_ground_height


## ULTRA: grass and crops lie flat under a vehicle at rest, and no civilian car stands there.
func _flatten_under(view: UnitView, definition: UnitDefinition) -> void:
	var clearance := _clearance(view)
	if clearance != null:
		clearance.update()
	var width := GroundMarks.track_width(definition.unit_class, definition.mobility)
	var field := _map_view.damage()
	if width > 0.0 and field != null and field.lanes:
		TrackLanes.rest(field, view.position, view.facing_yaw(), width)


## Terrain type under (x, z); plains off the map (the dust colour under a vehicle).
func _terrain_at(x: float, z: float) -> int:
	var p := Vector2(x, z) / _overlays.units_per_metre
	var map := _sim.state.map
	return int(map.terrain_at(p)) if map.in_bounds(p) else Terrain.Type.PLAINS


## Overlap layout of the unit markers (TASK-111): a marker that would overlap one closer to the
## camera moves up by its height (UnitLabel.overlap_shifts).
func _layout_markers() -> void:
	var views: Array[UnitView] = []
	var rects: Array[Rect2] = []
	var depths: Array[float] = []
	for view: UnitView in _unit_views.values():
		var rect := view.marker_rect()
		if rect.has_area():
			views.append(view)
			rects.append(rect)
			depths.append(view.distance_to_camera())
	var shifts := UnitLabel.overlap_shifts(rects, depths)
	for i in views.size():
		views[i].set_marker_shift(shifts[i])


## The living unit whose marker is under `screen_position` (the closest to the camera when markers
## overlap), or null.
func _marker_unit_at(screen_position: Vector2) -> Unit:
	var best: UnitView = null
	for view: UnitView in _unit_views.values():
		if view.marker_hit(screen_position):
			if best == null or view.distance_to_camera() < best.distance_to_camera():
				best = view
	return _sim.state.get_unit(best.unit_id) if best != null else null


## What the cursor at `screen_position` is on: {"point": the metre point on the drawn ground (null
## off the map), "unit": the unit there or null}. A unit counts by its marker (the closest to the
## camera), else its model (the first along the ray), else its footprint on the ground.
func _pick(screen_position: Vector2) -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var hit: Variant = _map_view.pick_point(origin, direction)
	var point: Variant = BattleCursor.point_at(_sim.state, hit, _map_view.hex_size)
	return {"point": point, "unit": _unit_under(screen_position, origin, direction, hit, point)}


## The unit of _pick: `hit` = where the ray meets the ground (null: nowhere), `point` = in metres.
func _unit_under(
	screen_position: Vector2, origin: Vector3, direction: Vector3, hit: Variant, point: Variant
) -> Unit:
	var unit := _marker_unit_at(screen_position)
	if unit == null:
		var ground := INF if hit == null else origin.distance_to(hit)
		unit = _model_unit_at(origin, direction, ground)
	if unit == null and point != null:
		unit = BattleCursor.footprint_unit(_sim.state, point, human_player if deployment else -1)
	return unit


## The living unit whose drawn model the ray meets first; null when there is none. A model far
## behind the ground hit (`ground`, along the ray) is over the next hill.
func _model_unit_at(origin: Vector3, direction: Vector3, ground: float) -> Unit:
	var best := -1
	var best_distance := ground + _MODEL_BEHIND_GROUND
	for id: int in _unit_views:
		var distance := (_unit_views[id] as UnitView).model_hit(origin, direction)
		if distance < best_distance:
			best = id
			best_distance = distance
	return _sim.state.get_unit(best)


## Tracks the hovered point and unit; the move preview is computed only when one of them changes.
func _set_hover(point: Variant, unit: Unit) -> void:
	var id := unit.id if unit != null and _unit_views.has(unit.id) else -1
	var moved: bool = typeof(point) != typeof(_hover_point) or point != _hover_point
	if not moved and id == _hovered_unit_id:
		return
	_hover_point = point
	_refresh_hovered_unit(id)
	_refresh_move_preview()
	_refresh_aim()


## The tile of the hovered point (terrain strip), null off the map.
func _hover_tile() -> Variant:
	return null if _hover_point == null else _sim.state.map.hex_at(_hover_point)


## The planned move of the selected unit to the hovered point (MovePreviewModel: the track with its
## cost, or the reason), and what follows the hover: the tile, the minimap, the bottom strips.
func _refresh_move_preview() -> void:
	var unit := _sim.state.get_unit(_selected_unit_id)
	var colour := UiPalette.AMBER
	_preview_model = {}
	if unit != null:
		colour = UiPalette.faction_color(_sim.state, unit.owner_id)
	if _shows_move_preview(unit):
		_preview_model = MovePreviewModel.build(_sim.state, unit, _hover_point)
	if _preview_model.is_empty():
		_move_preview.clear()
	else:
		_move_preview.show_model(_preview_model, colour)
	var tile: Variant = _hover_tile()
	if _hud != null:
		var world: Variant = null
		if _hover_point != null:
			world = _hover_point * _overlays.units_per_metre
		_hud.minimap().set_hover_point(world)
	_sync_unit_strip()
	if tile == null:
		_terrain_panel.clear()
		return
	var cost: float = _preview_model["cost"] if _preview_model.get("ok", false) else -1.0
	var left := unit.move_points_left() if unit != null else 0.0
	_terrain_panel.show_tile(
		TerrainPanelModel.build(_sim.state.map.grid(), tile, cost, left), colour
	)


## Whether the cursor plans a move of the selected `unit`: an own one, over bare ground, with
## nothing else waiting for the click.
func _shows_move_preview(unit: Unit) -> bool:
	return (
		unit != null
		and _hover_point != null
		and _hovered_unit_id < 0
		and unit.is_alive()
		and unit.owner_id == human_player
		and _input_allowed()
		and not _deployment.is_active()
		and not _orders.is_targeting()
		and not _orders.is_open()
		and not _fire_support_mode
	)


## A left click at metre point `point` (null off the map) on unit `clicked` (null: bare ground):
## selects an own unit, attacks an enemy with the selected one, else sends that one to the point.
func _on_map_clicked(point: Variant, clicked: Unit) -> void:
	if clicked != null and clicked.owner_id == human_player:
		if clicked.id != _selected_unit_id:
			_audio.play_ui(&"select_unit")
		_select(clicked.id)
	elif clicked != null and _selected_unit_id != -1:
		if _sim.execute(AttackCommand.new(_selected_unit_id, clicked.id)):
			_audio.play_ui(&"attack_order")
	elif clicked == null and point != null and _selected_unit_id != -1:
		if _sim.execute(MoveUnitCommand.new(_selected_unit_id, point)):
			_audio.play_ui(&"move_order")
	# The selection UI is refreshed when the resulting events have been played (_on_queue_drained).


## The Fire support button / key F (TASK-099b): enters the target mode (red markers on the visible
## enemy companies, targeting bar) or leaves it; a reason toast when no mission can be called.
func toggle_fire_support() -> void:
	if _fire_support_mode:
		cancel_fire_support()
		return
	if not _input_allowed() or _deployment.is_active():
		return
	var problem := FireSupportModel.problem(_sim.state, human_player)
	if problem != "":
		_hud.show_toast(problem)
		_audio.play_ui(&"rejected")
		return
	_fire_support_mode = true
	_refresh_move_preview()  # the next click calls fire, not the drawn move
	_target_ring.close()
	_orders.reset()
	_overlays.show_targets(
		_target_circles(
			FireSupportModel.targets(_sim.state, human_player), MapOverlays.Style.ATTACK
		)
	)
	_refresh_aim()
	_hud.show_targeting(
		"FIRE SUPPORT",
		"%s %s" % [tr("FIRE SUPPORT"), FireSupportModel.counter_text(_sim.state, human_player)],
		"Select a visible enemy company"
	)
	_hud.action_bar().set_active(BattleHud.ACTION_FIRE_SUPPORT, true)


## Esc / right click in the target mode: back to the normal state without a command. True when the
## mode was on.
func cancel_fire_support() -> bool:
	if not _fire_support_mode:
		return false
	_fire_support_mode = false
	_refresh_aim()
	_hud.hide_targeting()
	_hud.action_bar().set_active(BattleHud.ACTION_FIRE_SUPPORT, false)
	_refresh_selection_ui()  # restores the selected unit's own attack markers
	return true


## A click on `clicked` in the target mode: an enemy company gets the mission (the command decides
## about visibility and limits; a rejection shows its toast), anything else is ignored.
## True when a command was sent.
func fire_support_click(clicked: Unit) -> bool:
	var command := FireSupportModel.click_command(human_player, clicked)
	if not _fire_support_mode or command == null:
		return false
	var sent := _sim.execute(command)
	cancel_fire_support()
	if sent:
		_audio.play_ui(&"attack_order")
	return true


## Runs the end of the human turn and every AI turn synchronously; their events are queued in
## _on_event and replayed afterwards as one burst.
func _end_human_turn() -> void:
	cancel_fire_support()
	_target_ring.close()
	_orders.reset()
	_sim.execute(EndTurnCommand.new())
	_run_ai_turns()


func _run_ai_turns() -> void:
	while not _sim.state.is_over() and _sim.state.current_player != human_player:
		_ai.take_turn(_sim)


func _select(unit_id: int) -> void:
	if _unit_views.has(_selected_unit_id):
		(_unit_views[_selected_unit_id] as UnitView).set_selected(false)
	_selected_unit_id = unit_id
	if _unit_views.has(unit_id):
		(_unit_views[unit_id] as UnitView).set_selected(true)
	_refresh_selection_ui()


## Everything that depends on the selected unit: move highlights, the info panel and the path
## preview (it hides itself without a valid target, e.g. after a move, turn end or game over).
func _refresh_selection_ui() -> void:
	_update_minimap_units()
	_refresh_unit_markers()
	_refresh_move_preview()
	_refresh_highlights()


## Marks unit `id` under the cursor (brighter marker fill), -1 = none.
func _refresh_hovered_unit(id: int) -> void:
	if id == _hovered_unit_id:
		return
	if _unit_views.has(_hovered_unit_id):
		(_unit_views[_hovered_unit_id] as UnitView).set_hovered(false)
	_hovered_unit_id = id
	if _unit_views.has(id):
		(_unit_views[id] as UnitView).set_hovered(true)
	if _sim.state.get_unit(_selected_unit_id) == null:
		_refresh_range_overlay()  # a selected unit's range stays whatever is under the cursor


## The unit strip takes the terrain strip's slot like the formation strip does on the staff map:
## the unit under the cursor, else (cursor off the map) the selected unit; bare ground
## shows its terrain.
func _sync_unit_strip() -> void:
	if _unit_strip == null:
		return
	var unit: Unit = null
	if _hovered_unit_id >= 0:
		unit = _sim.state.get_unit(_hovered_unit_id)
	elif _hover_point == null:
		unit = _sim.state.get_unit(_selected_unit_id)
	if unit == null or not unit.is_alive():
		_unit_strip.hide()
		_terrain_panel.visible = true
		return
	_unit_strip.show_unit(UnitStripModel.build(_sim.state, unit, human_player))
	_terrain_panel.visible = false


## Shows the range circles of the selected unit, or – with nothing selected – of the hovered unit
## (own or enemy): RangeOverlayModel, and for direct fire the ground it cannot see (RangeSight).
func _refresh_range_overlay() -> void:
	var state := _sim.state
	var unit := state.get_unit(_selected_unit_id)
	if unit == null:
		unit = state.get_unit(_hovered_unit_id)
	if (
		unit == null
		or not unit.is_alive()
		or not RangeOverlayModel.shown(unit.definition)
		or _is_playing_events()
		or state.is_over()
	):
		_overlays.clear_range()
		return
	_overlays.show_range(
		unit.position,
		RangeOverlayModel.build(unit.definition),
		SightLines.new(_sight_map, state.smoke_zones(), state.ignore_line_of_sight),
		state.smoke_zones(),
		state.map.bounds_m
	)


## "Done" dimming applies to units that have nothing left to do on their owner's turn.
func _refresh_unit_markers() -> void:
	var state := _sim.state
	for id: int in _unit_views:
		var unit := state.get_unit(id)
		var done := (
			unit != null
			and unit.is_alive()
			and unit.owner_id == state.current_player
			and UnitStatus.is_done(state, unit)
		)
		(_unit_views[id] as UnitView).set_done(done)


## The selected unit's reach, attack targets and range. A targeted order shows its own marks.
func _refresh_highlights() -> void:
	var unit := _sim.state.get_unit(_selected_unit_id)
	if unit == null or not unit.is_alive():
		_overlays.clear_reach()
		_overlays.clear_targets()
	else:
		var budget := unit.move_budget_left
		_overlays.show_reach(Movement.reachable(_sim.state, unit, budget) if budget > 0 else null)
		# valid_targets is empty on the AI's turn and after game over: no extra guards are needed.
		var targets := AttackCommand.valid_targets(_sim.state, unit.id)
		_overlays.show_targets(_target_circles(targets, MapOverlays.Style.ATTACK))
	_refresh_range_overlay()


## The circles marking units `ids` as targets, a little outside their own marks.
func _target_circles(ids: Array[int], style: MapOverlays.Style) -> Array[Dictionary]:
	var circles: Array[Dictionary] = []
	for id in ids:
		var unit := _sim.state.get_unit(id)
		var radius := _sim.state.radius_of(unit) * TARGET_CIRCLE
		circles.append({"at": unit.position, "radius_m": radius, "style": style})
	return circles


## The circle at the exact point the waiting order (targeting mode, fire support) would be aimed at:
## the hovered unit, else the point under the cursor.
func _refresh_aim() -> void:
	var state := _sim.state
	var unit := state.get_unit(_hovered_unit_id)
	var waiting := _fire_support_mode or _orders.is_targeting()
	if not waiting or (unit == null and _hover_point == null):
		_overlays.clear_aim()
		return
	var at: Vector2 = unit.position if unit != null else _hover_point
	if _fire_support_mode:
		var ok := unit != null and FireSupportModel.targets(state, human_player).has(unit.id)
		_overlays.show_aim(at, FIRE_SUPPORT_AIM_M, ok)
		return
	var radius: float = _orders.targeting_plan()["aim_radius_m"]
	_overlays.show_aim(at, radius, _orders.accepts(at, unit))


## Full-rect themed root under the HUD layer; HUD elements live below it and ignore the mouse.
func _build_hud_root() -> void:
	_hud_root = Control.new()
	_hud_root.name = "Root"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_root.theme = HudTheme.build()
	$HUD.add_child(_hud_root)
	_hud_root.add_child(ScreenDecor.new())  # above the 3D view, below every HUD panel
	_hud = BattleHud.new()
	_hud_root.add_child(_hud)
	_hud.setup(human_player)
	_hud.set_fire_support_start(_sim.state.fire_support_left[human_player])
	_hud.end_turn_pressed.connect(_on_end_turn_pressed)
	_hud.action_pressed.connect(_on_action_pressed)
	for id in _hud.action_bar().ids():
		_audio.hook_button(_hud.action_bar().button(id))
	_audio.hook_button(_hud.end_button())
	if campaign:
		_hud.set_campaign(BattleBriefing.reminder(setup, human_player), _battle_name()["line"])
		_hud.report_pressed.connect(report_to_staff)
		_hud.mission_pressed.connect(show_briefing)
		_audio.hook_button(_hud.report_button())
	_hud_root.add_child(FpsCounter.new())
	_briefing = BattleBriefing.new()
	_briefing.closed.connect(_start_play)
	_hud_root.add_child(_briefing)
	_menu = BattleMenu.new(campaign, setup == null)
	_menu.save_pressed.connect(_save_match)
	_menu.leave_confirmed.connect(_leave_battle)
	_hud_root.add_child(_menu)


## The left zone of the bottom bar: the operation label and the terrain strip (the unit hover
## card is positioned next to the cursor, drawn above everything else in the HUD).
func _build_bottom_left_stack() -> void:
	var operation := OperationLabel.new()
	operation.set_operation(_sim.state.operation_name)
	_hud.action_bar().add_left(operation)
	_hud.action_bar().add_left_divider()
	_terrain_panel = TerrainPanel.new()
	_unit_strip = StaffMapUnitStrip.new()
	# One slot for both strips so the bar keeps its width whichever one is shown.
	var slot := MarginContainer.new()
	slot.name = "TerrainSlot"
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_theme_constant_override(&"margin_top", SLOT_PADDING_TOP)
	slot.custom_minimum_size.x = maxf(
		_terrain_panel.get_combined_minimum_size().x,
		StaffMapUnitStrip.SLOT_WIDTH + SLOT_WIDTH_SLACK
	)
	_terrain_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_unit_strip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	slot.add_child(_terrain_panel)
	slot.add_child(_unit_strip)
	_hud.action_bar().add_left(slot)
	slot.size_flags_vertical = Control.SIZE_FILL  # top-aligned: the tab row sits at a fixed y
	_portraits = PortraitRenderer.new()
	add_child(_portraits)
	_portraits.setup(quality)
	_target_ring.setup(_sim, human_player, _hud_root, _unit_views, _portrait_of, _input_allowed)
	add_child(_target_ring)
	_target_ring.attack_ordered.connect(_audio.play_ui.bind(&"attack_order"))
	_setup_orders_menu()


## The radial orders menu (TASK-082) on own units: it projects through the target ring's unit
## views; its targeting mode drives the map highlight and the targeting bar.
func _setup_orders_menu() -> void:
	_orders.setup(
		_sim,
		human_player,
		_hud_root,
		_target_ring.screen_position,
		func() -> Vector2: return get_viewport().get_visible_rect().size,
		_input_allowed,
		_portrait_of
	)
	add_child(_orders)
	_orders.opened.connect(_on_orders_opened)
	_orders.move_requested.connect(_on_orders_move)
	_orders.targeting_changed.connect(_on_orders_targeting)
	_orders.order_issued.connect(_on_order_issued)
	_orders.rejected.connect(_on_orders_rejected)


func _on_orders_opened(unit_id: int) -> void:
	if unit_id != _selected_unit_id:
		_audio.play_ui(&"select_unit")
		_select(unit_id)
	_refresh_move_preview()  # no planned move under an open menu


## Move from the menu: the unit is selected, so its reach and the path preview take the next LMB.
func _on_orders_move(unit_id: int) -> void:
	_select(unit_id)


## The orders targeting mode: where the order may be aimed instead of the reach, the targeting bar
## (its keycaps say LMB / RMB · ESC); leaving it restores the selection's highlights.
func _on_orders_targeting(plan: Dictionary, title: String, unit_text: String, hint: String) -> void:
	if plan.is_empty():
		_hud.hide_targeting()
		_refresh_selection_ui()
		_refresh_aim()
		return
	_overlays.clear()
	_refresh_move_preview()
	_overlays.show_reach(plan["area"])
	var enemies: Array[int] = plan["enemies"]
	_overlays.show_targets(_target_circles(enemies, MapOverlays.Style.ORDER), plan["band"])
	_refresh_aim()
	_hud.show_targeting(title, unit_text, hint)


func _on_order_issued(order: StringName) -> void:
	var cue := &"move_order" if order == OrderRules.SCOOT else &"attack_order"
	_audio.play_ui(cue)


func _on_orders_rejected(reason: String) -> void:
	_audio.play_ui(&"rejected")
	if reason != "":
		_hud.show_toast(reason)


## The target tag over a valid target of the selected unit (TASK-089b), hidden during a camera
## drag, event playback and after game over. The unit card has no hover version: it shows only
## through the unit ring's INFO.
func _update_target_tag() -> void:
	var state := _sim.state
	var unit: Unit = null
	var hidden := (
		state.is_over()
		or _camera_rig.is_dragging()
		or _is_playing_events()
		or _orders.is_open()
		or _orders.is_targeting()
	)
	if not hidden:
		unit = state.get_unit(_hovered_unit_id)
	var mouse := get_viewport().get_mouse_position()
	_target_ring.update_tag(_selected_unit_id, unit, hidden, mouse)


## The unit's portrait once rendered, else null.
func _portrait_of(state: GameState, unit: Unit) -> Texture2D:
	var id := unit.definition.id
	var texture := _portraits.portrait(id, unit.owner_id, state.faction_of(unit.owner_id))
	return texture if _portraits.is_ready(id, unit.owner_id) else null


## Queues the portraits of every (unit definition, owner) pair of the scenario, so the first
## hover has no hitch.
func _prerender_portraits(state: GameState) -> void:
	for unit: Unit in state.units.values():
		_portraits.portrait(unit.definition.id, unit.owner_id, state.faction_of(unit.owner_id))


## Events are only queued here; playback starts deferred, so everything emitted in this frame
## (e.g. a whole AI turn) is queued before the burst speed is computed.
func _on_event(event: Dictionary) -> void:
	if event["type"] == &"game_over":
		_save_match()  # the winning command is already in the history
	# The damage marks (craters, scorch, burnt ground) come from the state right after the command,
	# as a replay derives them (DamageHistory), and are stamped when the event plays.
	var marked := DamageHistory.attach(event, _sim_event_index, _sim.state, _map_view.hex_size)
	_sim_event_index += 1
	var queued := _annotate(event)
	if marked.has(DamageHistory.MARKS_KEY):
		queued = queued.duplicate()
		queued[DamageHistory.MARKS_KEY] = marked[DamageHistory.MARKS_KEY]
	_event_queue.push(queued)
	_hud.set_end_enabled(false)  # the queue is non-empty from now on
	if not _playing and not _playback_scheduled:
		_playback_scheduled = true
		_start_burst.call_deferred()


## Volleys and direct fire play longer than a plain hit: the queue learns the duration from the
## annotation (the simulation's event is copied, not modified).
func _annotate(event: Dictionary) -> Dictionary:
	if event["type"] == &"unit_attacked" and _fires_volley(event["attacker_id"]):
		var shooter: UnitView = _unit_views.get(event["attacker_id"])
		var launcher := shooter != null and shooter.has_launcher()
		var limited := launcher and shooter.launcher_limited()
		var deploy := shooter != null and shooter.has_deployables()
		var plan := _salvo_plan(event, shooter)
		var annotated := EventQueue.with_view_duration(
			event,
			_volley_event_duration(
				launcher, limited, deploy, plan["count"], plan["interval"], plan["flight"]
			)
		)
		annotated[EventQueue.VIEW_FX_KEY] = EventQueue.FX_ROCKET_VOLLEY
		return annotated
	if event["type"] == &"unit_attacked":
		var infantry := _annotate_infantry(event)
		if not infantry.is_empty():
			return infantry
		var gunner: UnitView = _unit_views.get(event["attacker_id"])
		if gunner != null and gunner.has_turret() and _fires_barrage(event["attacker_id"]):
			var plan := _barrage_plan(event)
			var barrage := EventQueue.with_view_duration(
				event, _barrage_event_duration(gunner.turret_limited(), plan)
			)
			barrage[EventQueue.VIEW_FX_KEY] = EventQueue.FX_BARRAGE
			return barrage
		if gunner != null and gunner.has_turret():
			var direct := EventQueue.with_view_duration(
				event, _direct_fire_duration(gunner.turret_limited())
			)
			direct[EventQueue.VIEW_FX_KEY] = EventQueue.FX_DIRECT_FIRE
			return direct
	return event


## An infantry squad's attack as rifle fire with tracers, plus one anti-tank rocket against a
## vehicle when the squad has a launcher gunner (TASK-188b); `{}` for any other attacker.
func _annotate_infantry(event: Dictionary) -> Dictionary:
	var attacker := _sim.state.get_unit(event["attacker_id"])
	var target := _sim.state.get_unit(event["target_id"])
	var shooter: UnitView = _unit_views.get(event["attacker_id"])
	if attacker == null or target == null or shooter == null:
		return {}
	if attacker.definition.unit_class != &"infantry":
		return {}
	var squad := shooter.squad_muzzles()
	if squad.is_empty():
		return {}
	var rocket := target.definition.unit_class != &"infantry" and shooter.at_slot() >= 0
	var distance := _event_distance(event)
	var rifles: Array[Vector3] = []
	rifles.resize(squad.size() - (1 if rocket else 0))
	rifles.fill(Vector3.ZERO)
	var shots := TracerPlan.rifle_shots(
		rifles, Vector3(distance, 0.0, 0.0), DevTunables.get_int(DevTunables.TRACER_INTERVAL)
	)
	var annotated := EventQueue.with_view_duration(
		event, TracerPlan.duration(shots, distance if rocket else -1.0)
	)
	annotated[EventQueue.VIEW_FX_KEY] = (
		EventQueue.FX_INFANTRY_AT if rocket else EventQueue.FX_INFANTRY_FIRE
	)
	return annotated


func _fires_volley(attacker_id: int) -> bool:
	var attacker := _sim.state.get_unit(attacker_id)
	return attacker != null and UnitModels.fires_volley(attacker.definition)


func _fires_barrage(attacker_id: int) -> bool:
	var attacker := _sim.state.get_unit(attacker_id)
	return attacker != null and UnitModels.fires_barrage(attacker.definition)


## World distance between the places the attacker and the target of `event` stand on.
func _event_distance(event: Dictionary) -> float:
	var from := _unit_place(_sim.state.get_unit(event["attacker_id"]))
	var to := _unit_place(_sim.state.get_unit(event["target_id"]))
	return VolleyPlayback.horizontal_distance(from, to)


## A barrage event's shells when it is emitted (VolleyPlayback.barrage_plan).
func _barrage_plan(event: Dictionary) -> Dictionary:
	return VolleyPlayback.barrage_plan(_event_distance(event))


## A volley event's salvo when it is emitted (VolleyPlayback.salvo_plan): the shooter's tubes, the
## distance between the tiles the attacker and the target stand on when the event plays.
func _salvo_plan(event: Dictionary, shooter: UnitView) -> Dictionary:
	var attacker := _sim.state.get_unit(event["attacker_id"])
	var distance := _event_distance(event)
	var mouths := shooter.launch_points().size() if shooter != null else 0
	return VolleyPlayback.salvo_plan(attacker.definition.id, mouths, distance)


## Aim + salvo (SalvoTiming.salvo_duration) + stow. A turntable `launcher` raises and traverses
## before the salvo and stows after it; a `limited` one always has the body turn first (zero angle
## when not needed), so the duration doesn't depend on the view state when the event is annotated.
static func _volley_event_duration(
	launcher: bool, limited: bool, deploy: bool, count: int, interval: float, flight: float
) -> float:
	var salvo := SalvoTiming.salvo_duration(count, interval, flight)
	if launcher:
		var duration := 2.0 * (LAUNCHER_RAISE_DURATION + LAUNCHER_TRAVERSE_DURATION) + salvo
		if deploy:
			duration += 2.0 * DEPLOY_DURATION
		return duration + AIM_DURATION if limited else duration
	return AIM_DURATION + salvo


## Turret aim + barrage (SalvoTiming.salvo_duration) + turret back; a limited traverse always has
## the body turn first (see _volley_event_duration for why).
static func _barrage_event_duration(limited: bool, plan: Dictionary) -> float:
	var duration := 2.0 * TURRET_AIM_DURATION + VolleyPlayback.plan_duration(plan)
	return duration + AIM_DURATION if limited else duration


## Turret aim + hit + turret back; a limited traverse always has the body turn first (see
## _volley_event_duration for why the duration doesn't depend on the view state).
static func _direct_fire_duration(limited: bool) -> float:
	var duration := 2.0 * TURRET_AIM_DURATION + EventQueue.ATTACK_DURATION
	return duration + AIM_DURATION if limited else duration


func _is_playing_events() -> bool:
	return _playing or _playback_scheduled or not _event_queue.is_empty()


func _start_burst() -> void:
	_playback_scheduled = false
	_playing = true
	_burst_speed = _event_queue.begin_burst()
	# Highlights and the path preview describe the state before the burst – hide them meanwhile.
	_overlays.clear()
	_move_preview.clear()
	_stop_mark.clear()
	_play_next_event()


## Plays queued events until one of them starts an animation; that animation's `finished`
## calls this again. Instant events are handled in the loop (no recursion).
func _play_next_event() -> void:
	while not _event_queue.is_empty():
		var event := _event_queue.pop()
		_event_speed = EventQueue.playback_speed(event, _burst_speed)
		var tween := _play_event(event)
		if tween != null:
			tween.set_speed_scale(_event_speed)
			# Marks the animation did not stamp (no view, no impact callback) land at its end.
			tween.finished.connect(_stamp_event.bind(event, false), CONNECT_ONE_SHOT)
			tween.finished.connect(_play_next_event, CONNECT_ONE_SHOT)
			return
		_stamp_event(event, false)
	_playing = false
	_burst_speed = 1.0
	_event_speed = 1.0
	_on_queue_drained()


## Starts the animation of one event and returns its tween, or null for instant events.
## Uses only event fields (the simulation state may already be further ahead).
## A direct attack: the volley, the direct-fire or the plain hit playback (null without a view).
func _play_attack(event: Dictionary) -> Tween:
	var target: UnitView = _unit_views.get(event["target_id"])
	var shooter: UnitView = _unit_views.get(event["attacker_id"])
	if (
		target != null
		and shooter != null
		and event.get(EventQueue.VIEW_FX_KEY) == EventQueue.FX_ROCKET_VOLLEY
	):
		return _play_volley(shooter, target, event["target_hp"], event)
	if (
		target != null
		and shooter != null
		and event.get(EventQueue.VIEW_FX_KEY) == EventQueue.FX_BARRAGE
	):
		return _play_barrage(shooter, target, event["target_hp"], event)
	if (
		target != null
		and shooter != null
		and event.get(EventQueue.VIEW_FX_KEY) == EventQueue.FX_DIRECT_FIRE
	):
		return _play_direct_fire(shooter, target, event["target_hp"], event)
	if (
		target != null
		and shooter != null
		and (
			event.get(EventQueue.VIEW_FX_KEY)
			in [EventQueue.FX_INFANTRY_FIRE, EventQueue.FX_INFANTRY_AT]
		)
	):
		var squad_fire := _play_infantry_fire(shooter, target, event["target_hp"], event)
		if squad_fire != null:
			return squad_fire
	if target != null:
		_add_impact_marks(event, target, shooter)
		_audio.play_attack(_definition_of(event), shooter, target, event["damage"])
		return target.play_hit(event["target_hp"])
	return null


func _play_event(event: Dictionary) -> Tween:
	_event_serial += 1
	match event["type"]:
		&"unit_moved":
			var view: UnitView = _unit_views.get(event["unit_id"])
			var move: Tween = null
			if view != null:
				var points := _move_points(event)
				_play_track_marks(event["unit_id"], points, view.facing_yaw())
				var clearance := _clearance(view)
				view.on_step = Callable()
				if clearance != null:
					# (a lambda keeps the clearance alive, a method Callable would not)
					view.on_step = func() -> void: clearance.update()
				move = view.move_along(points, _map_view.unit_ground_height)
				if move != null:
					_audio.follow_move(move, _sim.state.get_unit(event["unit_id"]), view)
					if quality.get("scene_look", false):
						var definition := _sim.state.get_unit(event["unit_id"]).definition
						move.finished.connect(
							_flatten_under.bind(view, definition), CONNECT_ONE_SHOT
						)
					# A unit that ends its move on a wreck hides the wreck.
					var radius_m := _sim.state.radius_of(_sim.state.get_unit(event["unit_id"]))
					move.finished.connect(
						_wrecks.on_unit_moved.bind(event["stopped_at"], radius_m), CONNECT_ONE_SHOT
					)
			return move
		&"move_interrupted":
			_show_stop(event)
		&"unit_attacked":
			return _play_attack(event)
		&"fire_support_used":
			return _play_fire_support(event)
		&"unit_died":
			return _on_unit_died(event)
		&"turn_ended":
			if event["player"] == human_player:
				_select(-1)
		&"turn_started":
			_wrecks.on_turn_started()
			_hud.on_turn_started(_sim.state, event["turn"], event["player"])
		&"deployment_started":
			_deployment.begin(_flat_place_of)
		&"unit_deployed":
			_on_unit_deployed(event)
		&"deployment_ended":
			_on_deployment_ended()
		&"objective_captured":
			_objective_markers.on_captured(_sim.state, event)
		&"game_over":
			_select(-1)
	return null


## The mark where the player's unit stopped short, with the reason in words, for STOP_MARK_MS.
func _show_stop(event: Dictionary) -> void:
	var unit := _sim.state.get_unit(event["unit_id"])
	if unit == null or unit.owner_id != human_player:
		return
	_stop_mark.show_stop(event["at"], STOP_TEXTS.get(event["reason"], "STOPPED: ENEMY IN SIGHT"))
	_stop_shown_until = Time.get_ticks_msec() + STOP_MARK_MS


## A fire-support volley (TASK-099b): craters and scorch round the target tile, the impact sound
## and the usual hit feedback on the company (its HP steps down); a kill follows as `unit_died`.
func _play_fire_support(event: Dictionary) -> Tween:
	var target: UnitView = _unit_views.get(event["target_id"])
	if target == null or not is_instance_valid(target):
		return null
	_stamp_event(event)
	_audio.play_impact(event["hits"], false, true, target.global_position)
	return target.play_hit(event["target_hp"])


## Turn the launcher towards the target, fire the salvo from its tubes (the target's HP steps down
## as the rockets land), stow. One tween lasts the whole event (_volley_event_duration). A limited
## traverse turns the vehicle first (it stays turned afterwards).
func _play_volley(shooter: UnitView, target: UnitView, target_hp: int, event: Dictionary) -> Tween:
	var aim_point := target.global_position
	var tween := create_tween()
	var pose := VolleyPlayback.append_aim_at(tween, shooter, aim_point, AIM_DURATION)
	var context := VolleyPlayback.terrain_context(shooter.global_position, aim_point, _terrain_at)
	# View-local scatter, the same for a replayed event; never GameState.rng.
	var rng := VolleyPlayback.scatter_rng(_event_serial, event["attacker_id"])
	var radius := SalvoTiming.landing_radius() * _map_view.hex_size
	var ground := _map_view.mesh_height_at
	var volley := VolleyPlayback.append_salvo(
		tween, self, shooter, aim_point, rng, radius, context, ground
	)
	var fx := SalvoFxPool.effects(_salvo_fx_pool, quality)
	volley.effects = _audio.salvo_effects(fx, _definition_of(event), event["damage"])
	VolleyPlayback.connect_hp_steps(
		volley, target, target_hp, _event_speed, _add_impact_marks.bind(event, target, shooter)
	)
	if shooter.has_launcher():
		VolleyPlayback.append_stow(tween, shooter, pose.x, pose.y)
	return tween


## A self-propelled gun fires a barrage: [limited: the hull turns], the turret traverses and the
## barrel lifts by the distance to the target, a few shells leave one after another (the gun
## recoils at each) and the target's HP steps down as they land, turret and gun return to the
## front. One tween lasts the whole event (_barrage_event_duration).
func _play_barrage(shooter: UnitView, target: UnitView, target_hp: int, event: Dictionary) -> Tween:
	var aim_point := target.global_position
	var aim := shooter.turret_aim_towards(aim_point)
	var distance := VolleyPlayback.horizontal_distance(shooter.global_position, aim_point)
	var hexes := distance / (_map_view.hex_size * sqrt(3.0))
	var elevation := shooter.clamp_gun_elevation(VolleyPlayback.barrage_elevation(hexes))
	var pose := Vector2(aim.y, elevation)
	var tween := create_tween()
	if shooter.turret_limited():
		VolleyPlayback.tween_body_turn(tween, shooter, aim.x, AIM_DURATION)
	VolleyPlayback.tween_turret(tween, shooter, Vector2.ZERO, pose, TURRET_AIM_DURATION)
	var context := VolleyPlayback.terrain_context(shooter.global_position, aim_point, _terrain_at)
	var rng := VolleyPlayback.scatter_rng(_event_serial, event["attacker_id"])
	var radius := SalvoTiming.landing_radius() * _map_view.hex_size
	var volley := VolleyPlayback.append_barrage(
		tween,
		self,
		shooter,
		aim_point,
		rng,
		radius,
		_muzzle_flash,
		context,
		_map_view.mesh_height_at
	)
	var fx := SalvoFxPool.barrage_effects(_salvo_fx_pool, quality)
	volley.effects = _audio.salvo_effects(fx, _definition_of(event), event["damage"])
	VolleyPlayback.connect_hp_steps(
		volley, target, target_hp, _event_speed, _add_impact_marks.bind(event, target, shooter)
	)
	VolleyPlayback.tween_turret(tween, shooter, pose, Vector2.ZERO, TURRET_AIM_DURATION)
	return tween


## A turreted vehicle fires: [limited: the hull turns], the turret traverses and the gun elevates
## to the target, the hit lands, turret and gun return to the front. One tween lasts the whole
## event (_direct_fire_duration).
func _play_direct_fire(
	shooter: UnitView, target: UnitView, target_hp: int, event: Dictionary
) -> Tween:
	var aim_point := target.global_position
	var aim := shooter.turret_aim_towards(aim_point)
	var elevation := shooter.gun_elevation_towards(aim_point + Vector3(0.0, 0.15, 0.0))
	var pose := Vector2(aim.y, elevation)
	var tween := create_tween()
	if shooter.turret_limited():
		VolleyPlayback.tween_body_turn(tween, shooter, aim.x, AIM_DURATION)
	VolleyPlayback.tween_turret(tween, shooter, Vector2.ZERO, pose, TURRET_AIM_DURATION)
	tween.tween_callback(_play_direct_hit.bind(target, target_hp, event, shooter))
	VolleyPlayback.append_shot(tween, shooter, _muzzle_flash, EventQueue.ATTACK_DURATION)
	VolleyPlayback.tween_turret(tween, shooter, pose, Vector2.ZERO, TURRET_AIM_DURATION)
	return tween


## A squad fires: every soldier's rounds (every Nth a tracer) and, against a vehicle, the launcher
## gunner's rocket; the target reacts like to a tank shell when the first round / the rocket lands.
## Null when the squad model has no soldiers to fire from.
func _play_infantry_fire(
	shooter: UnitView, target: UnitView, target_hp: int, event: Dictionary
) -> Tween:
	var rocket: bool = event.get(EventQueue.VIEW_FX_KEY) == EventQueue.FX_INFANTRY_AT
	var aim := target.global_position + Vector3.UP * EffectSizes.units(InfantryFire.AIM_HEIGHT_M)
	var shots := TracerPlan.rifle_shots(
		shooter.squad_muzzles(shooter.at_slot() if rocket else -1),
		aim,
		DevTunables.get_int(DevTunables.TRACER_INTERVAL)
	)
	if shots.is_empty():
		return null
	var plan := InfantryFire.rocket_plan(shooter.at_muzzle_point(), aim) if rocket else {}
	var tween := create_tween()
	_infantry_fire.append_to(
		tween, shots, plan, _play_direct_hit.bind(target, target_hp, event, shooter)
	)
	return tween


func _play_direct_hit(
	target: UnitView, target_hp: int, event: Dictionary, shooter: UnitView
) -> void:
	if not is_instance_valid(target):
		return
	_add_impact_marks(event, target, shooter)
	_audio.play_attack(_definition_of(event), shooter, target, event["damage"])
	var hit := target.play_hit(target_hp)
	if hit != null:
		hit.set_speed_scale(_event_speed)


## The definition of the attacker of an attack event.
func _definition_of(event: Dictionary) -> UnitDefinition:
	return _sim.state.get_unit(event["attacker_id"]).definition


## World points of a `unit_moved` event's path, its corners kept (EventQueue.track_points).
func _move_points(event: Dictionary) -> PackedVector3Array:
	var points := PackedVector3Array()
	for p in EventQueue.track_points(event["path"]):
		points.append(_place_of(p))
	return points


## The black burnt ground of a wreck (debug views without an event): the mark, and no grass,
## flowers or foliage growing on it.
func _burn_ground(serial: int, position: Vector3, animate: bool) -> void:
	_add_marks([GroundMarks.wreck_burnt(serial, position)], animate, animate)
	_clear_wreck_ground(position)


## The planted foliage gives way around a wreck (the GPU vegetation reads the damage field's
## burnt ground instead).
func _clear_wreck_ground(position: Vector3) -> void:
	var center := Vector2(position.x, position.z)
	_map_view.burn_ground(center, GroundMarks.wreck_burnt_radius())


## Stamps the damage marks an event brought (derived when it was emitted: DamageHistory.attach),
## once: later calls for the same event (more impacts, the end of its playback) do nothing.
func _stamp_event(event: Dictionary, animate := true) -> void:
	_add_marks(DamageHistory.take(event), animate)


## Adds marks (craters, scorch and burnt ground go into the damage field, tracks are decals) and,
## with `settle_units`, lets the units standing where the ground sank settle into the craters.
func _add_marks(marks: Array[Dictionary], animate := true, settle_units := true) -> void:
	if marks.is_empty():
		return
	_marks.add_marks(marks, animate)
	var field := _map_view.damage()
	if field == null or not settle_units:
		return
	for view: UnitView in _unit_views.values():
		if not is_instance_valid(view):
			continue
		for mark in marks:
			var center: Vector3 = mark["center"]
			var reach: float = (
				float(mark["width"]) * DamageStamp.reach_share(DamageStamp.Kind.CRATER)
			)
			if Vector2(view.position.x - center.x, view.position.z - center.z).length() < reach:
				view.settle(_map_view.unit_ground_height)
				break


func _on_unit_died(event: Dictionary) -> Tween:
	var unit_id: int = event["unit_id"]
	if unit_id == _selected_unit_id:
		_select(-1)
	var view: UnitView = _unit_views.get(unit_id)
	if view == null:
		return null
	_audio.play_impact(1, true, false, view.global_position)
	# Forget the view right away: it frees itself at the end of the death tween.
	_unit_views.erase(unit_id)
	var unit := _sim.state.get_unit(unit_id)
	var is_wreck := unit != null and WreckPlan.leaves_wreck(unit.definition)
	_stamp_event(event)
	if is_wreck:
		_clear_wreck_ground(view.global_position)
	if is_wreck:
		# A vehicle burns black and stays where it stood as a wreck (a dead unit never moves again).
		return view.play_death(_wrecks.adopt.bind(unit.position, _sim.state.radius_of(unit)))
	return view.play_death()


## Track or tyre marks along a move, drawn as the unit drives: every segment's mark exists from
## the start and is revealed along its length up to just behind the unit (GroundMarks.
## reveal_fractions), on the same time profile as UnitView.move_along. Everything is revealed
## when the tween ends. Infantry (and anything that is not a tank or rocket truck) leaves none.
func _play_track_marks(unit_id: int, points: PackedVector3Array, start_yaw: float) -> void:
	var unit := _sim.state.get_unit(unit_id)
	if unit == null or not _marks.is_active():
		return
	var segments := GroundMarks.track_segments(
		points, unit.definition.unit_class, unit.definition.mobility
	)
	if segments.is_empty():
		return
	var decals := _marks.add_growing_tracks(segments)
	var move := HeavyMove.plan(points, start_yaw)
	var field := _map_view.damage()
	if field != null and field.lanes:
		move["lanes"] = TrackLanes.new(field, segments)
	var duration: float = move["duration"]
	var tween := create_tween()
	tween.set_speed_scale(_burst_speed)
	tween.tween_method(_reveal_tracks.bind(points, segments, decals, move), 0.0, duration, duration)
	tween.tween_callback(_reveal_tracks.bind(duration, points, segments, decals, move))


func _reveal_tracks(
	elapsed: float,
	points: PackedVector3Array,
	segments: Array[Dictionary],
	decals: Array[Decal],
	move: Dictionary
) -> void:
	var fractions := GroundMarks.reveal_fractions(
		points, HeavyMove.pose(move, elapsed)["path_time"], _marks.track_rear()
	)
	if move.has("lanes"):
		(move["lanes"] as TrackLanes).advance(fractions)
	for i in segments.size():
		_marks.set_reveal(decals[i], fractions[segments[i]["segment"]])


## Craters and a scorch patch at the target of indirect (rocket) fire, when the hit plays.
## (The marks were derived when the event was emitted: DamageHistory.marks_for.)
func _add_impact_marks(event: Dictionary, _target: UnitView, _shooter: UnitView) -> void:
	_stamp_event(event)


## Screenshot hook (SCREENSHOT_SALVO): plays a volley view-only (VolleyPlayback.show_attack, no
## command, no state change); its tween runs although the tool disables the scene's processing.
func debug_salvo(attacker_id: int, target_id: int) -> void:
	var target := _sim.state.get_unit(target_id)
	var fires := _fires_volley(attacker_id) or _fires_barrage(attacker_id)
	var attacker := _sim.state.get_unit(attacker_id)
	fires = fires or (attacker != null and attacker.definition.unit_class == &"infantry")
	if target == null or not fires or not _unit_views.has(target_id):
		push_error("debug_salvo: %d cannot fire a volley at %d" % [attacker_id, target_id])
		return
	var event := VolleyPlayback.show_attack(attacker_id, target_id, target.hp)
	var queued := _annotate(event).duplicate()
	# View-only: seeded past the simulation's events, which keep their own indices.
	queued[DamageHistory.MARKS_KEY] = DamageHistory.marks_for(
		event, _sim_event_index + DEBUG_MARK_SEED_OFFSET, _sim.state, _map_view.hex_size
	)
	var tween := _play_event(queued)
	if tween != null:
		tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)


## Screenshot hook (SCREENSHOT_HURT, TASK-293): shows unit `unit_id` at `hp` with the vehicle-level
## look (squad figures, damaged smoke), view-only: the simulation is untouched. hp 0 = the unit
## dies through the real death path (a vehicle leaves its wreck, a squad lies down).
func debug_hurt(unit_id: int, hp: int) -> void:
	var view: UnitView = _unit_views.get(unit_id)
	var unit := _sim.state.get_unit(unit_id)
	if view == null or unit == null:
		push_error("debug_hurt: no unit %d" % unit_id)
		return
	if view.condition == null:  # rebuild the view with the vehicle-level look
		_debug_condition = true
		view.queue_free()
		_create_unit_view(unit)
		view = _unit_views[unit_id]
	view.process_mode = Node.PROCESS_MODE_ALWAYS  # the screenshot tool pauses the scene
	if hp > 0:
		view.set_shown_hp(hp, unit.definition.element_hp)
		_wrecks.settle()
		return
	if WreckPlan.leaves_wreck(unit.definition):
		debug_wreck_demo(unit_id)
		return
	_unit_views.erase(unit_id)
	var tween := view.play_death()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)


## Frame-suite hook (view "first_fight", TASK-239): the first effects of a fight through the real
## event paths – a volley or barrage of one capable unit at the nearest enemy vehicle
## (debug_salvo), then that vehicle's wreck (debug_wreck_demo); view-only, the state is untouched.
## Returns the note that says what was played.
func debug_first_fight() -> String:
	var pair := StressBattle.first_fight_pair(_sim.state)
	if pair.x < 0 or not _unit_views.has(pair.x) or not _unit_views.has(pair.y):
		return "first_fight: no volley-capable unit with an enemy vehicle to shoot at"
	debug_salvo(pair.x, pair.y)
	debug_wreck_demo(pair.y)
	return "first_fight played: unit %d fires at %d, which burns out" % [pair.x, pair.y]


## Screenshot hook: a view-only move of `unit_id`, `steps` x 250 m, 60 degrees x `direction`
## counter-clockwise from east.
func debug_move(unit_id: int, direction: int, steps: int) -> void:
	var from := _sim.state.get_unit(unit_id).position
	var along := Vector2.from_angle(-PI / 3.0 * direction)
	var to := TacticalSpace.snap(from + along * steps * TacticalSpace.TILE_PITCH_M)
	var path := PackedVector2Array([from, to])
	_unit_views[unit_id].process_mode = Node.PROCESS_MODE_ALWAYS  # the scene is paused
	var event := {
		"type": &"unit_moved",
		"unit_id": unit_id,
		"from": from,
		"to": to,
		"path": path,
		"stopped_at": to,
	}
	_play_event(event).set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)


## Screenshot debug hook (tools/screenshot.gd, SCREENSHOT_MARKS): GroundMarksView.debug_demo.
func debug_marks_demo(unit_id: int) -> void:
	var unit := _sim.state.get_unit(unit_id)
	if unit == null:
		push_error("debug_marks_demo: no unit %d" % unit_id)
		return
	var pitch := TacticalSpace.TILE_PITCH_M * _overlays.units_per_metre
	var at := BattleCursor.world_of(_sim.state, unit.position, _map_view.hex_size)
	_marks.debug_demo(unit, at, pitch, _map_view.ground_point)


## Screenshot debug hook (tools/screenshot.gd, SCREENSHOT_WRECK): the unit's view dies at once
## through the real wreck path (burnt, turret askew, smoke), without touching the simulation.
func debug_wreck_demo(unit_id: int) -> void:
	var view: UnitView = _unit_views.get(unit_id)
	var unit := _sim.state.get_unit(unit_id)
	if view == null or unit == null:
		push_error("debug_wreck_demo: no unit %d" % unit_id)
		return
	_unit_views.erase(unit_id)
	view.begin_wreck_death()
	view.set_wreck_time(EventQueue.DEATH_DURATION)
	var wreck := _wrecks.adopt(view, unit.position, _sim.state.radius_of(unit))
	wreck.process_mode = Node.PROCESS_MODE_ALWAYS  # the screenshot tool pauses the scene
	view.queue_free()
	_burn_ground(1, view.global_position, false)
	_wrecks.settle()


## Frame-suite hook (tools/perf_suite.gd, view "stress", TASK-230): a crowded battlefield around
## `center` (world x, z) made only of views – company groups of 3-4 models, wrecks with smoke and
## fire, craters and burnt circles – through the same paths a real battle uses; the simulation is
## untouched and the extra views stay out of `_unit_views` (no picking, no events). Returns
## what really exists afterwards: {"models", "wrecks", "craters", "burns", "decals"}.
func debug_stress(center: Vector2, units: int, wrecks: int, craters: int, burns: int) -> Dictionary:
	var plan := StressBattle.plan(center, _map_view.hex_size, units, wrecks, craters, burns)
	var serial := StressBattle.FIRST_UNIT_ID
	for model: Dictionary in plan["models"]:
		var view := _stress_view(model, serial, false)
		if view != null and not model["lead"]:
			view.hide_markers()  # one marker per company group, as TASK-136 draws it
		serial += 1
	var wreck_count := 0
	for wreck: Dictionary in plan["wrecks"]:
		var view := _stress_view(wreck, serial, true)
		serial += 1
		if view == null:
			continue
		view.begin_wreck_death()
		view.set_wreck_time(EventQueue.DEATH_DURATION)
		var at := (
			Vector2(view.global_position.x, view.global_position.z) / _overlays.units_per_metre
		)
		_wrecks.adopt(view, at, 0.0).process_mode = Node.PROCESS_MODE_ALWAYS
		_burn_ground(serial, view.global_position, false)
		view.queue_free()
		wreck_count += 1
	_wrecks.settle()
	var marks: Array[Dictionary] = []
	var crater_count := 0
	for strike: Vector2 in plan["strikes"]:
		if crater_count >= craters:
			break
		var at := Vector3(strike.x, _map_view.mesh_height_at(strike.x, strike.y), strike.y)
		var made := GroundMarks.craters(serial, at, 1250.0, 750.0, false)
		crater_count += made.size()
		marks.append_array(made)
		marks.append_array(GroundMarks.impact_scorch(serial, at, 1250.0, 750.0, false))
		serial += 1
	_add_marks(marks, false, false)  # view-only crowd: nothing to settle
	for spot: Vector2 in plan["burns"]:
		var at := Vector3(spot.x, _map_view.mesh_height_at(spot.x, spot.y), spot.y)
		_burn_ground(serial, at, false)
		serial += 1
	_map_view.finish_chunks(_camera_rig.target())
	return {
		"models": (plan["models"] as Array).size(),
		"wrecks": wreck_count,
		"craters": crater_count,
		"burns": (plan["burns"] as Array).size() + wreck_count,
		"decals": _marks.decal_count(),
		"stamps": _map_view.damage().stamps().size() if _map_view.damage() != null else 0,
	}


## Screenshot hook (tools/screenshot.gd, SCREENSHOT_PLATOON, TASK-317f): a view-only unit of type
## `type_id` at world `at` (x, z) facing `yaw`, `trail_m` metres of tracks behind it and, with
## `speed_mps`, the dust of driving. Its id, or -1 for an unknown type.
func debug_unit(
	type_id: StringName, at: Vector2, yaw: float, trail_m: float, speed_mps: float
) -> int:
	var owner := -1
	var definition: UnitDefinition = null
	for player in _sim.state.player_count:
		for candidate in _sim.state.faction_of(player).roster:
			if candidate.id == type_id:
				owner = player
				definition = candidate
	if definition == null:
		push_error("debug_unit: no unit type '%s' in the battle's factions" % type_id)
		return -1
	_debug_units += 1
	var entry := {"owner": owner, "definition": definition, "pos": at, "yaw": yaw}
	var view := _stress_view(entry, StressBattle.FIRST_UNIT_ID * 2 + _debug_units, false)
	if trail_m > 0.0:
		var from := at - TrackLanes.direction(yaw) * MapScale.to_units(trail_m)
		if _map_view.cars() != null:
			var half := maxf(absf(view.model_box().position.z), view.model_box().end.z)
			_map_view.cars().clear_way(from, at, half)
		var points := PackedVector3Array()
		for p: Vector2 in [from, at]:
			points.append(Vector3(p.x, _map_view.unit_ground_height(p.x, p.y), p.y))
		var segments := GroundMarks.track_segments(
			points, definition.unit_class, definition.mobility
		)
		var full := PackedFloat32Array([1.0])
		for decal in _marks.add_growing_tracks(segments):
			_marks.set_reveal(decal, 1.0)
		if _map_view.damage() != null and _map_view.damage().lanes:
			TrackLanes.new(_map_view.damage(), segments).advance(full)
	if speed_mps > 0.0:
		view.process_mode = Node.PROCESS_MODE_ALWAYS
		if view.motion_pool != null:
			# (the tool stops the battle and only then moves the camera here)
			view.motion_pool.process_mode = Node.PROCESS_MODE_ALWAYS
			view.motion_pool.max_distance = INF
		view.drive_effects(3.0, MapScale.to_units(speed_mps))
	return view.unit_id


## A view-only unit of a stress plan entry (`vehicle`: a type that leaves a wreck); null when
## the side has no such type.
func _stress_view(entry: Dictionary, serial: int, vehicle: bool) -> UnitView:
	var owner_id: int = entry["owner"]
	var faction := _sim.state.faction_of(owner_id)
	if faction == null:
		return null
	var types: Array[UnitDefinition] = []
	for definition in faction.default_force:
		if not vehicle or WreckPlan.leaves_wreck(definition):
			types.append(definition)
	if entry.has("definition"):
		types.assign([entry["definition"]])
	if types.is_empty():
		return null
	var pos: Vector2 = entry["pos"]
	var place := TacticalSpace.from_world(
		Vector3(pos.x, 0.0, pos.y) * (Hex.SIZE / _map_view.hex_size), _sim.state.map.metres_per_unit
	)
	var unit := Unit.new(serial, owner_id, types[int(entry.get("kind", 0)) % types.size()], place)
	var view := UnitView.new()
	_units_root.add_child(view)
	view.quality = quality
	view.light_pool = _wrecks.light_pool()
	view.motion_pool = _wrecks.motion_pool()
	view.terrain_at = _terrain_at
	view.footprint_radius = _sim.state.radius_of(unit) * _overlays.units_per_metre
	_ground_view(view)
	view.setup(
		unit,
		faction,
		Vector3(pos.x, _map_view.mesh_height_at(pos.x, pos.y), pos.y),
		_hud_root,
		_marker_ground()
	)
	view.set_facing_yaw(entry["yaw"])
	_flatten_under(view, unit.definition)
	return view


## The view has caught up with the simulation: refresh everything derived from the state.
func _on_queue_drained() -> void:
	var selected := _sim.state.get_unit(_selected_unit_id)
	if selected != null and (not selected.is_alive() or not _unit_views.has(selected.id)):
		_select(-1)
	_refresh_hud()
	if _phase_over:
		_phase_over = false
		_start_play()  # the first turn, after START BATTLE
	_refresh_hovered_unit(-1)  # units may have moved under the cursor: pick again
	_hover_dirty = true
	_refresh_selection_ui()


func _on_command_rejected(command: Command, reason: String) -> void:
	print("Rejected %s: %s" % [command.get_script().get_global_name(), reason])
	if _sim.state.current_player == human_player:
		_audio.play_ui(&"rejected")
	# Only the human's own rejected orders get a toast (the AI never reaches the UI).
	if _sim.state.current_player != human_player:
		return
	var text: String = REJECT_TOASTS.get(reason, "")
	var move := command as MoveUnitCommand
	if move != null and reason in ["unreachable", "blocked_destination"]:
		var unit := _sim.state.get_unit(move.unit_id)
		var model := MovePreviewModel.build(_sim.state, unit, move.target)
		text = model["text"] if model["text"] != "" else text
	if text != "":
		_hud.show_toast(text)


func _refresh_hud() -> void:
	_update_minimap_units()
	_hud.refresh(_sim.state)
	_hud.set_end_enabled(_input_allowed())


## The bottom action bar: the same effects as the keys Home, Esc and F5.
func _on_action_pressed(id: StringName) -> void:
	match id:
		BattleHud.ACTION_RESET_VIEW:
			_camera_rig.reset_view()
		BattleHud.ACTION_RESET_PLACES:
			if _deployment.is_active() and _input_allowed():
				_deployment.reset()
		BattleHud.ACTION_DESELECT:
			if _deployment.is_active():
				_deployment.put_back()
			elif _input_allowed() and not cancel_fire_support():
				_select(-1)
		BattleHud.ACTION_FIRE_SUPPORT:
			toggle_fire_support()
		BattleHud.ACTION_SAVE:
			_save_match()
		BattleHud.ACTION_OBJECTIVES:
			show_briefing()


func _on_end_turn_pressed() -> void:
	if _deployment.is_active():
		if _input_allowed():
			_deployment.start()
	elif _input_allowed():
		_end_human_turn()
