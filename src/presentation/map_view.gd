# gdlint: disable=max-public-methods,max-file-lines
class_name MapView
extends Node3D
## Map view: builds the terrain (heights from TerrainSurface, per-vertex ground layer weights from
## TerrainSplat drawn by assets/shaders/terrain.gdshader with the TerrainTextures arrays), a
## translucent water plane and faint hex grid lines from a HexGrid, draws the reach wash,
## attack-target rings, hover ring and path dots (TASK-017).
## Port of the design's terrain (docs/design/v1/game_screen.scene.js, "terrain mesh").
## The world is chunked (TASK-072b, ADR 0024): terrain, bushes and rocks, trees, grass, grid lines
## and ground marks are ChunkLayers of one ChunkManager and exist only within metre-based rings
## around the camera target (ChunkRings); the coarse terrain covers the rest of the map. Call
## set_camera_target() when the camera moves; _process() builds within the frame budget, and
## finish_chunks() builds everything at once (loading screen, tests, screenshots).
## Real scale (TASK-135): RealScaleVegetation (dense forest, near grass, camera-centred chunks).

## Emitted at the start of each group of build() stages (MapBuildStatus.STAGES ids): the
## loading screen's status line.
signal build_stage(stage: StringName)

## The terrain mesh covers the map bounds plus this margin (world units) on every side.
const EXTENT := 6.0
## Terrain mesh vertices per world unit (TASK-027: 4 was the compromise between build time and
## detail; the normal map supplies the fine detail, TerrainLattice.RESOLUTION).
const RESOLUTION := 4.0
## Farmland parcels (TASK-108f) reach this far beyond the playable mesh into the backdrop ring.
const PARCEL_MARGIN := 2.0
## How long a join (_join) sleeps between two looks at the workers it waits for.
const JOIN_POLL_USEC := 500
## Environment switch: 1 = no parked cars (before / after shots, perf).
const CARS_OFF := "SCENE_CARS_OFF"
## Scenery ring around the playable terrain mesh (TASK-052): width in world units (vertices at
## half the playable mesh density).
const BACKDROP_WIDTH := 14.0
## The ring and the off-map margin keep the map's own look (TASK-204: value and saturation factors
## 1; the haze of TASK-190 makes the distance), no blend at the seam.
const TRUE_BACKDROP_VALUE := 1.0
const TRUE_BACKDROP_SATURATION := 1.0
## Coarse terrain mesh UVs: world (x, z) / DETAIL_TILE (the shader samples in world space and
## reads no UV; fine and near chunks carry their fade-in morph source there instead, TASK-275n).
## DETAIL_SIZE is the procedural water normal map size.
const DETAIL_TILE := 1.45
const DETAIL_SIZE := 256
## RING_WATER_OFF=1 keeps the map's own water at HIGH (TASK-226b, `ring_water_on`).
const RING_WATER_OFF_ENV := "RING_WATER_OFF"
const GRID_LINE_COLOR := Color("#e9eddc")
## Grid lines float this far above the ground; each hex edge is split into segments so the
## lines follow the slopes.
const GRID_LINE_OFFSET := 0.025
const GRID_LINE_SEGMENTS := 5
## Overlay design values (TASK-017): patch scale, ring radii, alpha and lift above the ground.
## Overlay shapes: Vector2(scale, 0) is a hex patch, Vector2(r0, r1) a hex ring.
## Reach (TASK-049): outline along the outer boundary only, plus a dim over land outside it.
const REACH_LINE_WIDTH := 0.1
const REACH_LINE_ALPHA := 1.0
const REACH_LINE_LIFT := 0.045
const REACH_LINE_SEGMENTS := 3
const DIM_COLOR := Color("#0b0f0a", 0.6)
const DIM_SHAPE := Vector2(1.0, 0.0)
const DIM_LIFT := 0.035
const HOVER_FILL_ALPHA := 0.18
const ATTACK_COLOR := Color("#e07c5e")
const ATTACK_FILL_SHAPE := Vector2(0.9, 0.0)
const ATTACK_FILL_ALPHA := 0.25
const ATTACK_FILL_LIFT := 0.035
const ATTACK_RING_SHAPE := Vector2(0.86, 0.98)
const ATTACK_RING_ALPHA := 0.9
const ATTACK_RING_LIFT := 0.04
## Targets of a targeted order (TASK-082, README §04): #e2c069, fill .16, ring .6.
const ORDER_TARGET_COLOR := Color("#e2c069")
const ORDER_TARGET_FILL_ALPHA := 0.16
const ORDER_TARGET_RING_ALPHA := 0.6
## A wider band than the attack ring: the pale #e2c069 must read on sunlit fields at battle zoom.
const ORDER_TARGET_RING_SHAPE := Vector2(0.76, 0.98)
const HOVER_FILL_SHAPE := Vector2(0.92, 0.0)
const HOVER_FILL_LIFT := 0.035
const HOVER_RING_SHAPE := Vector2(0.9, 0.98)
const HOVER_RING_LIFT := 0.04
## Attack range (TASK-011): boundary outline + a very faint tint, in a warm threat colour that
## differs from the faction reach wash and the red-orange attack-target markers.
const RANGE_COLOR := Color("#f2b134")
const RANGE_FILL_SHAPE := Vector2(0.98, 0.0)
const RANGE_FILL_ALPHA := 0.07
const RANGE_FILL_LIFT := 0.025
const RANGE_LINE_WIDTH := 0.07
const RANGE_LINE_ALPHA := 0.95
const RANGE_LINE_LIFT := 0.045
const RANGE_LINE_SEGMENTS := 3
const PATCH_SUBDIVISIONS := 4
const RING_SEGMENTS := 5
const DOT_RADIUS := 0.05
const DOT_LIFT := 0.1
const LAST_DOT_SCALE := 1.8
## Scatter (TASK-018): view-local seed (never the simulation RNG) and mesh values.
const SCATTER_SEED := 20240518
const ROCK_COLOR_A := Color("#7d776a")
const ROCK_COLOR_B := Color("#9a958a")
## Rocks have no k in the plan: their colour mix is a pseudo-random function of scale.
const ROCK_SHADE_FREQ := 7.31

## Visual layers (VisualInstance3D.layers bits): everything defaults to layer 1; the terrain and
## backdrop meshes are also on layer 2, which ground decals (GroundMarksView) project onto
## exclusively. Camera and light masks are the defaults (all layers), so nothing else changes.
const TERRAIN_VISUAL_LAYER := 2
const TERRAIN_LAYER_MASK := 1 << (TERRAIN_VISUAL_LAYER - 1)
const GRASS_VISUAL_LAYER := 3
const GRASS_LAYER_MASK := 1 << (GRASS_VISUAL_LAYER - 1)
## How long the camera must stand still before the chunk rings plan at high pool priority
## (TASK-275n, note_camera).
const CAMERA_SETTLE_USEC := 500000

## Generated once per run: the water normal texture.

@export var hex_size: float = 1.0

## Graphics quality switches (GraphicsQuality.features), set by BattleController before use.
var quality: Dictionary = {}
## Awaited after each build() stage when set (BattleController: RenderingServer.frame_post_draw),
## so the loading screen keeps drawing; unset, build() never suspends.
var build_pause := Signal()
## build() skips a pause when less than this has passed since the last one (short stages do not
## each cost a frame; the terrain viewer's load log refreshes every 250 ms anyway).
var build_pause_usec := 250_000
## The land cover of the map (TASK-108g, LandCover.for_map), set before build(); null or without a
## raster: the look follows the hex types. `_look` is its CoverLook for this build.
var land_cover: LandCover
## The satellite colour layer of the map (TASK-192b, BattleCover.colour_for_battle), set before
## build(); null (no layer): the textured look only.
var satellite: SatelliteColour
## The satellite colour still being made on a worker (TASK-275e, BattleCover.colour_job), or null:
## build() joins it into `satellite` after shaping the water, before the land beyond the map.
var satellite_job: WorkerJob
## The road courses still being made on a worker (TASK-314, RoadCourses.start), or null:
## build() takes them over before its ribbon plans, or starts them itself.
var roads_job: WorkerJob
## The real field parcels of the map (TASK-215b, BattleCover.parcels_for_battle), set before
## build(); null (no polygons): the procedural strips only.
var real_parcels: RealParcels
## The OSM tree features of the map (TASK-199b, BattleCover.tree_features_for_battle), set before
## build(); null (none).
var tree_features: TreeFeatureSet
## The real land beyond the map (TASK-204, BattleCover.theatre_for_battle: the theatre layer's DEM
## for the ring), set before build(); null: the ring continues the border tiles (edge clamp).
var theatre: TheatreMargin
## The ground of the towns and villages (TASK-274e, TownGroundMap): made in build() with the land
## beyond the map; null without a theatre layer or without a settlement.
var town_ground: TownGroundMap
## Build timings of the ring (TASK-204, ms: "theatre_wait", "backdrop", "forest_ground",
## "ring_shell") of the last build().
var ring_stats: Dictionary = {}
## Chunk plans and the coarse terrain run on the worker threads; off: on the caller's thread,
## same result.
var threads := true
## The crop catalog, held for the whole build (TASK-275a): every CropCatalog.load_default() of the
## build is then a cache hit. A main-thread load() while the worker pool is busy with the build's
## jobs waited up to 5 s for a worker.
var _crop_catalog: CropCatalog
## True while build() runs, also while it is suspended at a build_pause (TASK-277).
var _in_build := false
## The map's ring this build shaped the water over (TASK-226b, `_start_water_job`); null: the map's
## own water (LOW, generated maps, no theatre layer).
var _map_ring: MapRing
## Posted once the worker of `start_water` has made the grid's ring; null when none is made there.
var _ring_made: Semaphore
## [grid, WorkerJob] of `start_water` until `build` takes it over, else empty.
var _early_water: Array = []
## The trodden paths being made (_start_worn_paths), null when none are.
var _worn_job: WorkerJob
## The jetties and stones being planned (_start_shore_props), null when none are.
var _shore_job: WorkerJob
## The pool task that bakes the parcels during a build, -1 when none runs.
var _bake_task := -1
var _paused_at := 0
var _look: CoverLook
var _grid: HexGrid
var _surface: TerrainSurface
## The terrain lattice (its origin, cell size and cell counts are kept as _mesh_* for the
## overlays and the backdrop seam).
var _lattice: TerrainLattice
var _furniture: RoadFurnitureField
var _junction_props: RoadJunctionProps
## The real-road ribbon chunk layer (TASK-275b), null without real roads.
var _road_ribbons: RoadRibbonField
## The railway chunk layer (TASK-219b), null without rail.
var _railways: Railways
var _rail_planner: RailwayPlanner
var _railway_furniture: RailwayFurnitureField
## The real buildings (TASK-195a; null: a map without buildings).
var _buildings: BuildingField
## The bridge sites of the last build (the road furniture keeps clear of the decks; TASK-275h:
## searched per chunk with real water and real roads).
var _bridge_sites: BridgeSiteLookup = BridgeSiteLookup.fixed([])
## The ground units stand on with the ULTRA look, made at its first question (null: none yet).
var _unit_ground: UnitGround
var _mesh_origin := Vector2.ZERO
var _mesh_step := Vector2.ONE
var _mesh_cells := Vector2i.ZERO
var _terrain: TerrainChunks
## The near terrain LOD (TASK-134), null on LOW quality.
var _near: TerrainNear
## The far macro texture of the ground (TASK-235), null when it does not apply (LOW, no
## RenderingDevice).
var _macro: TerrainMacro
var _damage: DamageField
## Whether the near terrain layer is on (camera close enough, TerrainNear.wanted).
var _near_on := false
var _chunks := ChunkManager.new()
## Whether _watch_rings printed its line for this build.
var _rings_done_reported := false
## The camera transform note_camera last saw change, and when (usec ticks; 0: never).
var _camera_transform := Transform3D()
var _camera_moved_usec := 0
## Real-scale forest and near grass, and the camera-centred chunk manager (TASK-135).
var _vegetation := RealScaleVegetation.new()
var _foliage: FoliageChunks
var _backdrop: BackdropMesh
## The backdrop ring's builder (MapBackdrop, TASK-204).
var _edge: MapBackdrop
## [land_cover made, land_cover given, satellite made, satellite given] of the last build.
var _given: Array = [null, null, null, null]
## [land_cover, satellite] the ring job of the running build continues (_start_ring_job).
var _ring_inputs: Array = [null, null]
## [texel_m, WorkerJob] of the far shadow roofs the build started (_start_roofs), or empty.
var _roofs: Array = []
## The tree line cut of the running build (TASK-275o; null: none): joined when the view goes.
var _lines_cut: TreeLines.Cut
## The plants of the towns (TASK-274c; null: no town ground).
var _town_green: TownGreen
## The fences, pipes and power lines of the towns (TASK-274f; null: none), the job of their index.
var _town_fences: TownFenceField
var _cars: SceneCars
var _fence_index: WorkerJob
var _fence_rules: TownFenceRules
## The ground ShaderMaterial shared by the terrain and the backdrop (one per build).
var _ground_material: ShaderMaterial
## The baked farmland parcels of this build (FieldParcels), or null on a map without fields.
var _parcels: ParcelMap
## The map terrain the backdrop copies (one per build, after the terrain mesh).
var _backdrop_types: BackdropTypes
var _tiles_root := Node3D.new()
## The mirror of the lakes (ULTRA, TASK-317e); null without one.
var _mirror: WaterMirror
var _reach_line := MeshInstance3D.new()
var _dim := MeshInstance3D.new()
## Reach tiles of the current selection (the unit's own tile excluded) and its colour.
var _reach_set := {}
var _reach_color := Color.WHITE
## Parent of the grid line chunks ("GridLines_<x>_<z>"); Vector2i chunk -> MeshInstance3D.
var _grid_lines: Node3D
var _grid_chunks: Dictionary = {}
var _grid_material: ShaderMaterial
var _grid_auto := true
var _camera_distance := CameraRig.DEFAULT_DISTANCE
var _attack_fill := MeshInstance3D.new()
var _attack_ring := MeshInstance3D.new()
var _order_fill := MeshInstance3D.new()
var _order_ring := MeshInstance3D.new()
var _range_fill := MeshInstance3D.new()
var _range_line := MeshInstance3D.new()
var _hover_fill := MeshInstance3D.new()
var _hover_ring := MeshInstance3D.new()
var _hover_ring_material: ShaderMaterial
var _hover_coord: Variant = null
## Draped overlay vertices (lift 0) per shape and tile: shape -> {Vector2i -> PackedVector3Array}.
## The terrain never changes, so each tile is draped once instead of on every rebuild.
var _shape_cache: Dictionary = {}
var _dots := MultiMeshInstance3D.new()
var _trees := TreeField.new()


func _ready() -> void:
	add_child(_tiles_root)
	_trees.name = "Trees"
	add_child(_trees)
	add_child(_vegetation.forest)
	add_child(_vegetation.grass)
	add_child(_vegetation.crops)
	add_child(_vegetation.shrubs)
	add_child(_vegetation.lines)
	add_child(_vegetation.areas)
	add_child(_vegetation.places)
	for overlay in [
		_reach_line,
		_dim,
		_attack_fill,
		_attack_ring,
		_order_fill,
		_order_ring,
		_range_fill,
		_range_line,
		_hover_fill,
		_hover_ring
	]:
		var instance: MeshInstance3D = overlay
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visible = false
		add_child(instance)
	_hover_ring_material = _overlay_material(Color(1, 1, 1, 0.6))
	_hover_ring.material_override = _hover_ring_material
	_hover_fill.material_override = _overlay_material(Color(1, 1, 1, HOVER_FILL_ALPHA), false)
	_setup_dots()


## Worker threads may still be planning chunks of this view: let them finish before it goes.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_chunks.wait()
		_vegetation.wait()
		# TASK-275e: no worker job of a build outlives the view (unread roofs, an unjoined colour).
		_discard_roofs()
		_drop_worn_paths()
		_drop_shore_props()
		_discard_early_water()
		if satellite_job != null:
			satellite_job.discard()
		if roads_job != null:
			roads_job.discard()
		if _lines_cut != null:
			_lines_cut.result()
		if _town_green != null:
			_town_green.discard()
		_drop_fence_index()
		if _terrain != null:
			_terrain.wait()
		if _grid != null:
			FeatureRibbonPlanner.discard_index(_grid)
		_join_bake()
		WaterSurfaces.discard_prepared()
		WaterField.discard_prepared()
		WorkerCrew.join_all()
		if _macro != null:
			_macro.free_all()
		if _damage != null:
			_damage.free_all()


## The hover ring pulses; geometry is only rebuilt in set_hover(). Chunks around the camera
## target are built within the frame budget (ChunkManager.process).
func _process(delta: float) -> void:
	if _in_build:
		return
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null:
		note_camera(camera.global_transform, Time.get_ticks_usec())
	_chunks.process()
	if _terrain != null:
		_terrain.fades.advance(delta)
	if _buildings != null:
		_buildings.advance_fades(delta)
	_watch_rings()
	_follow_viewport_camera()
	_vegetation.process()
	_update_buildings()
	if _hover_ring.visible:
		var color := GroundOverlay.color_of(_hover_ring_material)
		color.a = OverlayGeometry.hover_alpha(Time.get_ticks_msec())
		GroundOverlay.set_color(_hover_ring_material, color)


## Prints once how long after the loading screen's prebuild (ChunkManager.loading_ended_usec) the
## rings of every layer but the road ribbons were complete (TASK-275m: the start view first, the
## rest streams in; tools/load_time.sh shows the line).
func _watch_rings() -> void:
	if _rings_done_reported or _chunks.loading_ended_usec == 0 or not _chunks.shared_settled():
		return
	_rings_done_reported = true
	# TASK-275f: the summed worker plan time of the building layers over the whole ring (start view
	# + the rest), the task's load metric.
	var stats := _chunks.stats()
	var plans := ""
	for id: StringName in [&"buildings", &"buildings_far"]:
		if stats.has(id):
			plans += "; plan %s %.0f ms" % [id, float(stats[id]["plan_ms"])]
	print(
		(
			"Chunk rings: every layer but the road ribbons complete %.0f ms after loading ended%s"
			% [(Time.get_ticks_usec() - _chunks.loading_ended_usec) / 1000.0, plans]
		)
	)


## Builds the whole map for `grid`. With `build_pause` set (the battle's loading screen) it awaits
## that signal after each stage, so the window draws (loading screen, terrain viewer load log) and
## does not freeze for the whole build; without it (tests, tools) it never suspends and returns
## built. `_process` does nothing while a build runs, so a frame in between never reads a
## half-built map.
func build(grid: HexGrid) -> void:
	_in_build = true
	_paused_at = Time.get_ticks_usec()
	LoadTimeline.stage("reset")
	TownGreen.load_rules()  # before any worker of this build asks for one
	_town_fences = null
	_cars = null
	_drop_fence_index()
	# Before any material: the world shaders read the cloud and far sun shadow (TASK-234) globals.
	CloudShadows.setup(quality.get("clouds", true))
	FarSunShadow.register_off()
	ShadowCasterRules.register_off()
	DamageField.register_off()
	BuildingGround.register_off()
	BuildingMask.register_off()
	if _town_green != null:
		_town_green.discard()
	_town_green = null
	TownGreenMap.active = null
	_chunks.reset()
	_rings_done_reported = false
	if _macro != null:
		_macro.free_all()
		_macro = null
	_chunks = ChunkManager.new(ChunkRings.load_default(), quality.get("small_chunk_rings", false))
	_chunks.threads = threads
	_vegetation.reset(_chunks, quality.get("small_chunk_rings", false), threads, quality)
	_grid = grid
	FeatureRibbonPlanner.clear_footprints(grid)
	_shape_cache.clear()
	_clear_children(_tiles_root)
	_mirror = null
	_grid_chunks.clear()
	var centers: Array[Vector3] = []
	for c in grid.coords():
		centers.append(Hex.to_world(c, hex_size))
	var playable := CameraMath.map_bounds(centers, hex_size)
	var rect := playable.grow(EXTENT)
	ring_stats = {}
	LoadTimeline.done("reset")
	await _pause()
	build_stage.emit(&"start_jobs")
	LoadTimeline.stage("start_jobs")
	_crop_catalog = CropCatalog.load_default()  # before the jobs below fill the worker pool
	var outer := rect.grow(BACKDROP_WIDTH + 1.0)
	# TASK-204: the land beyond the map (the theatre layer's land cover, colour and DEM) is made on
	# a worker while the main thread shapes the water; joined before anything reads the look. It
	# reads the colour layer, so a colour still made on a worker (satellite_job) is joined first.
	var ring_job: WorkerJob = null
	# TASK-226b: the water terrain (over the map and its ring on HIGH) is shaped on a worker beside
	# the land beyond the map; its MapRing is made here first, on this thread (it reads the layer),
	# unless a colour job reads the layer now and the ring is not made yet (then after its join).
	# A job `start_water` began for this grid before the build is taken over.
	var water_job: WorkerJob = null
	if not _early_water.is_empty() and _early_water[0] == grid:
		join_ring()
		water_job = _early_water[1]
	else:
		_discard_early_water()
		_map_ring = null
		var layer_free := satellite_job == null or satellite_job.done()
		if layer_free or not _wants_ring_water(grid) or grid.ring_made():
			water_job = _start_water_job(grid)
	_early_water = []
	if satellite_job == null:
		ring_job = _start_ring_job(grid, outer)
	# The real buildings are gathered on a worker meanwhile (TASK-195a: decoding ~0.2 s); with a
	# colour job running, after it and the land beyond the map (all three read the layer).
	# TASK-314: the job of the road courses gathers them where the map has real roads.
	if roads_job == null and satellite_job == null:
		roads_job = RoadCourses.start(grid, threads)
	var buildings_job: WorkerJob = null
	if satellite_job == null and roads_job == null and BuildingField.active(grid):
		buildings_job = BuildingField.gather(grid, threads)
	# Packs the ground textures on worker threads while the mesh is built.
	TerrainTextures.request(TerrainGround.texture_size(quality))
	_ground_material = null
	LoadTimeline.done("start_jobs")
	await _pause()
	# The planners read the surface, rivers and ribbon plans from worker threads: fill the caches.
	var shaped := Time.get_ticks_usec()
	# TASK-275e: the road and river plans (the masks below read them on workers); the clearance
	# index's segment registrations follow on the pool once the masks are queued. They read no
	# water terrain: made while the worker shapes it (TASK-226b).
	build_stage.emit(&"water_terrain")
	LoadTimeline.stage("road_courses_wait")
	if roads_job != null:
		await _join(roads_job.done)
		RoadCourses.take(_grid, roads_job)
		roads_job = null
		if satellite_job == null and BuildingField.active(grid):
			buildings_job = BuildingField.gather(grid, threads)
	LoadTimeline.done("road_courses_wait")
	LoadTimeline.stage("ribbon_plans")
	FeatureRibbonPlanner.prime_plans(_grid)
	LoadTimeline.done("ribbon_plans")
	await _pause()
	if satellite_job != null:
		LoadTimeline.stage("colour_wait")
		await _join(satellite_job.done)
		satellite = satellite_job.result()
		satellite_job = null
		LoadTimeline.done("colour_wait")
		if water_job == null:
			water_job = _start_water_job(grid)
		ring_job = _start_ring_job(grid, outer)
	# The land beyond the map first (it is done before the water over the ring): the parcel bake, the
	# longest job of the pool, reads its land cover and no water, so it starts here (TASK-303).
	var ring_surface: RingSurface = null
	town_ground = null
	if ring_job != null:
		var started := Time.get_ticks_usec()
		LoadTimeline.stage("theatre_wait")
		await _join(ring_job.done)
		var made: Dictionary = ring_job.result()
		LoadTimeline.done("theatre_wait")
		ring_stats["theatre_wait"] = (Time.get_ticks_usec() - started) / 1000.0
		_given = [made["cover"], _ring_inputs[0], made["colour"], _ring_inputs[1]]
		# The buildings decode layer chunks too: gathered once no other job reads the layer.
		if buildings_job == null and BuildingField.active(grid):
			buildings_job = BuildingField.gather(grid, threads)
		land_cover = made["cover"]
		satellite = made["colour"]
		ring_surface = made["surface"]
		town_ground = made["town"]
	_look = CoverLook.make(land_cover)
	# Farmland parcels (TASK-108f) over the mesh and the near backdrop; null without fields. Baked
	# on a worker thread while the terrain and the backdrop are built (it reads the grid only).
	_parcels = null
	var bake_rect := rect.grow(PARCEL_MARGIN)
	var baked: Array = [null]
	var real := real_parcels
	var look := _look
	var paving := town_ground
	var bake_span: Array[int] = [0, 0]  # worker start / end (usec ticks; an Array: shared)
	var bake := func() -> void:
		bake_span[0] = Time.get_ticks_usec()
		var mpp := FieldParcels.DEFAULT_METRES_PER_PIXEL
		baked[0] = FieldParcels.bake(grid, hex_size, bake_rect, mpp, {}, look, real)
		if paving != null:  # with or without plants: the ground is drawn on every quality
			paving.clear_parcels(baked[0])
		bake_span[1] = Time.get_ticks_usec()
	_bake_task = -1
	if threads:
		_bake_task = WorkerThreadPool.add_task(
			LoadJobs.wrap(bake, "Farmland parcels"), true, "Farmland parcels"
		)
	else:
		bake.call()
	LoadTimeline.stage("water_terrain")
	await _join(water_job.done)
	var water: WaterTerrain = water_job.result()
	WaterSurfaces.prepare(water, threads)  # the water meshes' arrays, for the ribbons stage
	if quality.get("scene_look", false):
		_mirror = WaterMirror.add_to(_tiles_root, water)
	LoadTimeline.done("water_terrain")
	await _pause()
	build_stage.emit(&"surface")
	ring_stats["water"] = (Time.get_ticks_usec() - shaped) / 1000.0
	LoadTimeline.stage("surface")
	_surface = ring_surface if ring_surface != null else TerrainSurface.new(grid)
	LoadTimeline.done("surface")
	LoadTimeline.stage("surface_prime")
	_surface.prime()
	_surface.water = water
	if _map_ring != null and water != null and _surface is RingSurface:
		(_surface as RingSurface).use_ring_water()
	LoadTimeline.done("surface_prime")
	await _pause()
	build_stage.emit(&"lattice")
	LoadTimeline.stage("lattice")
	_lattice = TerrainLattice.new(rect, _surface)
	LoadTimeline.done("lattice")
	await _pause()
	var band := MapBackdrop.forest_band(_lattice.rect(), quality)
	# TASK-275e: the background masks start here, before the clearance index (they read only the
	# plans), so the long shrub mask is done before the parcels need it.
	LoadTimeline.stage("vegetation_prepare")
	# TASK-238, keeps the stamps
	_damage = DamageField.replace(_damage, _lattice.rect(), quality.get("scene_look", false))
	_vegetation.set_damage(_damage)
	# The coarse terrain's plans are queued right after the base shrub masks, before the other
	# masks: the main thread waits for them next (its material is set in terrain_chunks).
	_terrain = TerrainChunks.new(grid, hex_size, _lattice, null, _look)
	# The ground's water field (stamped on a worker beside the grass, joined at the end of the build:
	# TASK-275a, TASK-303) covers over the ring (TASK-226b) only the drawn map and ring, not the
	# whole area the ring's water was shaped over.
	var field_clip := Rect2()
	if _map_ring != null:
		var mpu := MapScale.metres_per_unit
		field_clip = Rect2(outer.position * mpu, outer.size * mpu)
	var coarse_plans := func() -> void: _terrain.start_coarse(threads)
	_vegetation.shore_clip_m = (
		MapRing.playable_rect(grid, MapScale.metres_per_unit) if _map_ring != null else Rect2()
	)
	_vegetation.town = town_ground
	_vegetation.prepare(grid, _lattice, _look, threads, band, coarse_plans)
	coarse_plans.call()  # nothing where `prepare` ran it
	LoadTimeline.done("vegetation_prepare")
	LoadTimeline.stage("ribbon_clearance_start")
	FeatureRibbonPlanner.start_index(_grid, threads)
	LoadTimeline.done("ribbon_clearance_start")
	await _pause()
	_mesh_origin = _lattice.origin
	_mesh_step = Vector2.ONE * TerrainLattice.STEP
	_mesh_cells = _lattice.cells
	build_stage.emit(&"terrain_mesh")
	LoadTimeline.stage("terrain_chunks")
	_terrain.use_material(_terrain_material())
	_terrain.at_once = _chunks.building_at_once  # fine / near chunks built in play fade in
	_tiles_root.add_child(_terrain.coarse_root)
	_tiles_root.add_child(_terrain.fine_root)
	LoadTimeline.done("terrain_chunks")
	LoadTimeline.stage("terrain_coarse")
	_terrain.start_coarse(threads)
	# The pool also runs the masks: this thread makes plans too, with frames in between (TASK-303).
	while _terrain.help_coarse():
		await _pause()
	await _join(_terrain.coarse_planned)
	_terrain.build_all_coarse(threads)
	_chunks.register(_terrain.chunk_layer())
	LoadTimeline.done("terrain_coarse")
	await _pause()
	LoadTimeline.stage("terrain_macro_attach")
	_macro = TerrainMacro.attach(_terrain, _terrain_material(), quality, _chunks, _tiles_root)
	LoadTimeline.done("terrain_macro_attach")
	await _pause()
	LoadTimeline.stage("terrain_near")
	_near = null
	if quality.get("terrain_lod", true):
		_near = TerrainNear.new(_terrain, _surface)
		_tiles_root.add_child(_near.root)
		_chunks.register(_near.chunk_layer())
		_near_on = TerrainNear.wanted(_camera_distance, false)
		_chunks.set_enabled(TerrainNear.LAYER, _near_on)
	LoadTimeline.done("terrain_near")
	await _pause()
	build_stage.emit(&"buildings")
	LoadTimeline.stage("buildings")
	_build_buildings(buildings_job)
	_start_worn_paths()
	_start_shore_props(water)
	LoadTimeline.done("buildings")
	await _pause()
	var started := Time.get_ticks_usec()
	build_stage.emit(&"backdrop")
	LoadTimeline.stage("backdrop")
	_edge = MapBackdrop.new(grid, hex_size, _lattice, _surface, _look, threads)
	_backdrop = _edge.mesh
	_backdrop_types = _edge.types
	_tiles_root.add_child(_edge.build_ground(_terrain_material()))
	LoadTimeline.done("backdrop")
	await _pause()
	ring_stats["backdrop"] = (Time.get_ticks_usec() - started) / 1000.0
	# The clearance index (started on the pool after the masks): the bridge sites read it. Joining it
	# makes the parts no worker has taken yet here (~50 ms in all, TASK-303).
	build_stage.emit(&"ribbons")
	LoadTimeline.stage("ribbon_clearance")
	FeatureRibbonPlanner.clearance_index(_grid)
	LoadTimeline.done("ribbon_clearance")
	LoadTimeline.stage("ribbons")
	var whole_sites := FeatureRibbons.add_to(
		_tiles_root,
		_grid,
		_ribbon_drape,
		_terrain_material(),
		quality,
		false,
		_surface.water,
		_road_drape,
		threads,
		true
	)
	LoadTimeline.stage("bridge_index")
	_bridge_sites = (
		BridgeSiteLookup.of_water(_grid, _surface.water)
		if FeatureRibbons.bridges_per_chunk(_grid, _surface.water, true)
		else BridgeSiteLookup.fixed(whole_sites)
	)
	_unit_ground = null
	LoadTimeline.done("bridge_index")
	LoadTimeline.stage("road_index")
	_build_road_ribbons()
	LoadTimeline.done("road_index")
	if quality.get("foliage", true):
		_town_green = TownGreen.start(
			town_ground,
			_buildings.mask().footprints if _buildings != null else null,
			_road_ribbons.paving if _road_ribbons != null else null,
			_road_ribbons.planner() if _road_ribbons != null else null,
			threads
		)
	_start_fence_index()
	LoadTimeline.stage("railways")
	_build_railways()
	LoadTimeline.done("railways")
	LoadTimeline.done("ribbons")
	await _pause()
	# The parcel bake and the base shrub masks (clip_parcels) on the workers; frames meanwhile.
	build_stage.emit(&"parcels")
	LoadTimeline.stage("parcels_wait")
	await _join(
		func() -> bool:
			return (
				(_bake_task < 0 or WorkerThreadPool.is_task_completed(_bake_task))
				and _vegetation.clip_ready()
			)
	)
	_join_bake()
	LoadTimeline.done("parcels_wait")
	LoadTimeline.span("parcel_bake", bake_span[0], bake_span[1], LoadTimeline.Lane.WORKER)
	LoadTimeline.stage("parcels_apply")
	_parcels = baked[0]
	_vegetation.clip_parcels(_parcels, _terrain_material())
	TerrainGround.set_parcels(_terrain_material(), _parcels, quality)
	LoadTimeline.done("parcels_apply")
	LoadTimeline.stage("road_elevation")
	await _finish_earthworks(band)
	LoadTimeline.done("road_elevation")
	if _town_green != null:
		LoadTimeline.stage("town_green")
		await _join(_town_green.map_ready)
		_vegetation.green = _town_green.take_map()
		_town_green.start_streets(SCATTER_SEED)
		LoadTimeline.done("town_green")
	await _pause()
	build_stage.emit(&"vegetation")
	LoadTimeline.stage("vegetation")
	_trees.clear()
	_foliage = null
	if quality.get("foliage", true):
		_foliage = FoliageChunks.new(
			grid, _surface, _parcels, SCATTER_SEED, _lattice.rect(), playable, _trees, _look
		)
		_foliage.tree_features = tree_features
		for parent in _foliage.parents():
			_tiles_root.add_child(parent)
		_chunks.register(_foliage.tree_layer())
	if _foliage != null:
		# Real scale (TASK-135): the map trees on the drawn near surface, the dense forest.
		_foliage.ground = vegetation_ground_height
		var ground: ForestGround = null
		if band.has_area():
			started = Time.get_ticks_usec()
			ground = ForestGround.extended(_lattice, _backdrop.mesh_height_at, band, threads)
			ring_stats["forest_ground"] = (Time.get_ticks_usec() - started) / 1000.0
			LoadTimeline.span("forest_ground", started, Time.get_ticks_usec())
		# The tree lines (TASK-253b): hedges, OSM rows and roadside lines, cut once.
		LoadTimeline.stage("tree_lines")
		started = Time.get_ticks_usec()
		# TASK-275o: cut on the pool while the build yields frames (_join), joined in predelete.
		_lines_cut = TreeLines.Cut.new(
			grid,
			_surface,
			SCATTER_SEED,
			_lattice.rect(),
			_parcels,
			_look,
			tree_features,
			_lattice.mesh_height_at,
			threads,
			true
		)
		await _join(_lines_cut.poll)
		_vegetation.tree_lines = _lines_cut.result()
		_lines_cut = null
		if _town_green != null:
			await _join(_town_green.capacity_ready)
			_vegetation.town_capacity = _town_green.take_capacity(_vegetation.tree_lines)
		ring_stats["tree_lines"] = (Time.get_ticks_usec() - started) / 1000.0
		LoadTimeline.done("tree_lines")
		await _pause()
		LoadTimeline.stage("forest")
		_add_shore_props(water)
		var shell := _vegetation.build_forest(
			grid, _lattice, SCATTER_SEED, _lattice.rect(), _parcels, _look, band, ground
		)
		LoadTimeline.done("forest")
		# The ground's water field, in the shadow of the grass and crops: earlier it would take a core
		# from the parcels and the tree lines the build waits for (TASK-303).
		WaterField.prepare(water, field_clip)
		await _pause()
		# The GPU area trees (TASK-275k) draw the open-land, forest and young edge trees; without
		# their compute pass the foliage plan keeps them (set before the first chunk plan).
		_foliage.gpu_area_trees = _vegetation.areas.gpu()
		if shell != null:
			SatelliteColour.apply(shell.mesh.surface_get_material(0) as ShaderMaterial, satellite)
			_tiles_root.add_child(shell)
		if _vegetation.forest.fill() != null:
			started = Time.get_ticks_usec()
			var ring_shell := _edge.build_shell(shell, satellite, _vegetation.forest)
			ring_stats["ring_shell"] = (Time.get_ticks_usec() - started) / 1000.0
			LoadTimeline.span("ring_shell", started, Time.get_ticks_usec())
			if ring_shell != null:
				_tiles_root.add_child(ring_shell)
		WaterSurfaces.bind_forest_of(_tiles_root, _vegetation.forest.fill(), quality)
	LoadTimeline.done("vegetation")
	await _pause()
	# TASK-275e: the far shadow's roof raster (read after the build) on a worker meanwhile.
	_start_roofs()
	build_stage.emit(&"water_plane")
	LoadTimeline.stage("water_plane")
	_tiles_root.add_child(WaterPlane.build(rect, DETAIL_SIZE))
	if quality.get("far_land", false) and _backdrop != null:
		_tiles_root.add_child(
			FarLand.build(_backdrop.outer_rect(), _backdrop.mesh_height_at, satellite)
		)
	Wind.setup(quality.get("wind", true))
	LoadTimeline.done("water_plane")
	await _pause()
	build_stage.emit(&"grass")
	LoadTimeline.stage("grass")
	_vegetation.build_grass(SCATTER_SEED, _parcels, satellite)
	LoadTimeline.done("grass")
	await _pause()
	LoadTimeline.stage("crops")
	_vegetation.build_crops(SCATTER_SEED, _parcels, _terrain_material())
	LoadTimeline.done("crops")
	await _pause()
	build_stage.emit(&"grid")
	LoadTimeline.stage("grid_and_furniture")
	_grid_lines = _build_grid_lines()
	_tiles_root.add_child(_grid_lines)
	_chunks.register(
		ChunkLayer.new(
			&"grid",
			TreeField.CHUNK_SIZE,
			_lattice.rect(),
			_build_grid_chunk,
			_free_grid_chunk,
			_plan_grid_chunk
		)
	)
	_build_road_furniture()
	_build_railway_furniture()
	_update_grid()
	LoadTimeline.done("grid_and_furniture")
	# The trees, hedges and places of the towns: their plans ran on the pool since the forest.
	if _foliage != null:
		LoadTimeline.stage("town_streets")
		if _town_green != null:
			await _join(_town_green.streets_ready)
			_town_green.take_streets(_vegetation.tree_lines)
			_vegetation.town_places = _town_green.places
		LoadTimeline.done("town_streets")
		_vegetation.finish_lines(_lattice)
	LoadTimeline.stage("town_furniture")
	await _add_town_furniture()
	LoadTimeline.done("town_furniture")
	# The water field, stamped on the pool beside the grass, is joined last: nothing drew or baked the
	# ground or the lakes before (TASK-303). Started here where the build made no forest.
	LoadTimeline.stage("set_water")
	WaterField.prepare(water, field_clip)
	TerrainGround.set_water(_terrain_material(), _surface.water)
	WaterSurfaces.bind_field_of(_tiles_root, _surface.water)
	if quality.get("scene_look", false) and _surface.water != null:
		if _vegetation.shrubs != null and _vegetation.shrubs.masks != null:
			WaterSurfaces.bind_shore_of(_tiles_root, _vegetation.shrubs.masks.shore)
		WaterSurfaces.bind_parks_of(_tiles_root, _vegetation.green)
		if _mirror != null:
			_mirror.bind()
	LoadTimeline.done("set_water")
	if _worn_job != null:
		var worn: WornPaths = _worn_job.result()
		WornPaths.apply(_terrain_material(), worn)
		_vegetation.places.worn = worn
		_worn_job = null
	WorkerCrew.reap()
	_in_build = false


## The buildings' roof raster of the far sun shadow at `texel_m` (BuildingField.far_shadow_roofs):
## the one the build started on a worker when it is for this texel, else made here; {} without
## buildings.
func far_shadow_roofs(texel_m: float) -> Dictionary:
	var started: Array = _roofs
	_roofs = []
	var made: Variant = (started[1] as WorkerJob).result() if not started.is_empty() else null
	if made is Dictionary and is_equal_approx(float(started[0]), texel_m):
		return made
	return _buildings.far_shadow_roofs(texel_m, false).result() if _buildings != null else {}


## Starts far_shadow_roofs on a worker (quality "far_shadow" with buildings): it reads only the
## buildings' set and ground, which nothing changes while the build finishes.
func _start_roofs() -> void:
	_discard_roofs()
	if _buildings == null or not quality.get("far_shadow", false):
		return
	var texel := float(quality.get("far_shadow_texel_m", 4.0))
	_roofs = [texel, _buildings.far_shadow_roofs(texel, threads)]


## Starts the trodden paths of the towns (quality "scene_look", ULTRA) on a worker; the end of the
## build hands them to the ground.
func _start_worn_paths() -> void:
	_drop_worn_paths()
	if _buildings == null or not quality.get("scene_look", false):
		return
	var look := SceneLook.shipped()
	var buildings := _buildings.buildings()
	var roads := _grid.roads()
	_worn_job = WorkerJob.start(
		func() -> WornPaths:
			return WornPaths.make(buildings, roads, look.path_width_m, look.path_reach_m, false),
		threads,
		"Worn paths"
	)


## Starts the plan of the jetties and stones on the lake shores (quality "scene_look", ULTRA) on a
## worker; _add_shore_props joins it before the forest's shore data is read.
func _start_shore_props(water: WaterTerrain) -> void:
	_drop_shore_props()
	_vegetation.jetties = PackedVector4Array()
	var scene := SceneGround.water()
	if scene == null or water == null or not quality.get("scene_look", false):
		return
	var geometry := _buildings.buildings().geometry if _buildings != null else null
	var roads := _grid.roads()
	var rails := _grid.rails()
	var clip := MapRing.playable_rect(_grid, MapScale.metres_per_unit)
	var life := SceneGround.life()
	_shore_job = WorkerJob.start(
		func() -> ShoreProps:
			var houses := BuildingFootprints.new(geometry) if geometry != null else null
			var streets := BuildingStreets.make(roads) if roads != null else null
			var ways := ShoreKeepOff.shared(roads, rails, water.network)
			var props := ShoreProps.plan(water, houses, streets, scene, clip, ways)
			if life != null:
				props.plan_boats(water, life)
			return props,
		threads,
		"Shore props"
	)


func _add_shore_props(water: WaterTerrain) -> void:
	if _shore_job == null:
		return
	var props: ShoreProps = _shore_job.result()
	_shore_job = null
	_tiles_root.add_child(props.build(water))
	_vegetation.jetties = props.jetties


func _drop_shore_props() -> void:
	if _shore_job != null:
		_shore_job.discard()
	_shore_job = null


func _drop_worn_paths() -> void:
	if _worn_job != null:
		_worn_job.discard()
	_worn_job = null


## Joins and drops the roof job of _start_roofs (nothing without one).
func _discard_roofs() -> void:
	if not _roofs.is_empty():
		(_roofs[1] as WorkerJob).discard()
	_roofs = []


## True while build() runs (it may be suspended at a `build_pause` frame).
func is_building() -> bool:
	return _in_build


func _pause() -> void:
	if build_pause.is_null():
		return
	var now := Time.get_ticks_usec()
	if now - _paused_at < build_pause_usec:
		return
	await build_pause
	_paused_at = Time.get_ticks_usec()


## Waits until `finished` (a Callable -> bool: worker jobs are done) holds. With `build_pause` set
## (TASK-275e) it yields a frame whenever `build_pause_usec` has passed since the last one, so the
## loading screen and the load log keep drawing while the main thread waits for the workers, and
## sleeps briefly in between; without it returns at once and the caller's join blocks.
func _join(finished: Callable) -> void:
	if build_pause.is_null():
		return
	while not finished.call():
		if Time.get_ticks_usec() - _paused_at >= build_pause_usec:
			await build_pause
			_paused_at = Time.get_ticks_usec()
		else:
			OS.delay_usec(JOIN_POLL_USEC)


## The worker job of the land beyond the map (TASK-204) for this build; remembers the inputs it
## continues (a rebuild continues the rasters it was given, not the ones it made last time).
func _start_ring_job(grid: HexGrid, outer: Rect2) -> WorkerJob:
	var inner_cover: LandCover = _given[1] if land_cover == _given[0] else land_cover
	var inner_colour: SatelliteColour = _given[3] if satellite == _given[2] else satellite
	_ring_inputs = [inner_cover, inner_colour]
	return MapBackdrop.land_beyond_job(
		theatre,
		inner_cover,
		inner_colour,
		grid,
		outer,
		threads,
		_map_ring,
		quality.get("scene_look", false)
	)


## Starts shaping the water terrain of `grid` (TASK-226b, `_start_water_job`) before `build`,
## which takes the job over: the battle calls it as soon as the map, the scale (MapScale) and
## `quality` are known, before any job reads the theatre layer, so the water's worker runs while the
## loading screen and the HUD are made.
func start_water(grid: HexGrid) -> void:
	TownGreen.load_rules()  # the worker decodes the towns of the ring
	_discard_early_water()
	_map_ring = null
	_early_water = [grid, _start_water_job(grid, true)]


## Waits until the MapRing `start_water` makes on the worker is there: until then no other thread
## may read the theatre layer or the grid's ring (TASK-303). The battle calls it before it loads the
## cover; nothing when no ring is being made.
func join_ring() -> void:
	if _ring_made == null:
		return
	_ring_made.wait()
	_ring_made = null
	_map_ring = (_early_water[0] as HexGrid).ring()


## Waits for the parcel bake, if one runs.
func _join_bake() -> void:
	if _bake_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_bake_task)
		_bake_task = -1


## Joins and drops a `start_water` job no build took over.
func _discard_early_water() -> void:
	if not _early_water.is_empty():
		(_early_water[1] as WorkerJob).discard()
	_early_water = []
	_ring_made = null


## Whether this build draws the water past the map edge (TASK-226b): quality "ring_water" on a map
## that may have a MapRing (an authored map inside a theatre layer).
func _wants_ring_water(grid: HexGrid) -> bool:
	return ring_water_on(quality) and grid.may_have_ring()


## Whether `quality_features` draw the water past the map edge (TASK-226b): quality "ring_water",
## unless RING_WATER_OFF=1 (before / after shots and perf runs).
static func ring_water_on(quality_features: Dictionary) -> bool:
	return (
		quality_features.get("ring_water", false) and OS.get_environment(RING_WATER_OFF_ENV) != "1"
	)


## The worker job of the water terrain (TASK-226b): over the map and its ring
## (WaterTerrain.for_ring, `_map_ring`) when `_wants_ring_water`, else the map's own
## (`for_grid`, the old view). The lazy reads the job would make – the grid's water, its ring (the
## theatre layer), the shipped settings and the static corner tables – are made here first, on
## this thread, so the worker reads only; with `ring_there` the worker makes the ring itself first
## (~0.17 s, TASK-303) and `join_ring` hands it over. It shares its long loops with a WorkerCrew
## (TASK-303: the build waits for this job while most of the pool is still idle).
func _start_water_job(grid: HexGrid, ring_there := false) -> WorkerJob:
	grid.water()
	WaterTerrainSettings.shipped()
	WaterNetworkSettings.shipped()
	MapRing.corners(0.0, 0.0)
	TerrainSurface.new(grid).prime()
	var made: Semaphore = null
	if _wants_ring_water(grid):
		if ring_there and threads and not grid.ring_made():
			made = Semaphore.new()
			_ring_made = made
		else:
			LoadTimeline.stage("water_ring")
			_map_ring = grid.ring()
			LoadTimeline.done("water_ring")
	var ready := _map_ring
	var mpu := MapScale.metres_per_unit
	var crew := WorkerCrew.new("Water terrain part") if threads else null
	return WorkerJob.start(
		func() -> WaterTerrain:
			var ring := ready
			if made != null:
				ring = grid.ring()
				made.post()
			return WaterTerrain.for_ring(grid, ring, mpu, crew),
		threads,
		"Water terrain"
	)


## The real-road ribbon (TASK-275b): a chunk layer over the whole-cut road index, draped on the
## near mesh's lattice over the exact ground on the planning workers.
func _build_road_ribbons() -> void:
	_road_ribbons = null
	_rail_planner = null
	var field := RoadRibbonField.new()
	field.name = "RoadRibbons"
	field.ground_colour = _ground_colour()
	field.ground_material = _terrain_material()
	field.rails = _plan_railways
	field.paving = _town_paving()
	var surface := _surface
	var origin := _lattice.origin
	var drape := func(points: PackedVector2Array) -> PackedVector3Array:
		return LatticeDrape.drape(
			points, surface.ground_height, origin, TerrainNear.STEP, 0.0, false
		)
	if field.setup(
		_grid,
		_bridge_sites,
		drape,
		FeatureRibbons.real_road_material(_terrain_material()),
		_lattice.rect(),
		Vector2.ZERO,
		_chunks,
		threads,
		_bridge_drape(),
		quality.get("shadows", true)
	):
		_road_ribbons = field
		_tiles_root.add_child(field)
		var layer := field.chunk_layer()
		# The rings file's reach without the LOW factor: roads cover what the farthest zoom shows
		# on every quality (before TASK-275b the whole cut's roads always existed).
		layer.reach_m = float(ChunkRings.load_default().reach_m.get(RoadRibbonField.LAYER, 0.0))
		_chunks.register(layer)
	else:
		field.free()
		if _bridge_sites.per_chunk():
			# No drawn road to chunk (data bridges only): their decks as one node, as before.
			var bridges := Bridges.build(
				_bridge_sites.all_sites(), _ribbon_drape, quality.get("shadows", true)
			)
			if bridges != null:
				_tiles_root.add_child(bridges)


## The sidewalks and markings of the towns (TASK-274b); null without town ground.
## TOWN_PAVING_OFF=1: none (before / after shots and perf runs).
func _town_paving() -> TownPaving:
	if town_ground == null or OS.get_environment("TOWN_PAVING_OFF") == "1":
		return null
	var footprints := _buildings.mask().footprints if _buildings != null else null
	var paving := TownPaving.of(town_ground.ground, footprints)
	if paving == null:
		return null
	var mpu := MapScale.metres_per_unit
	var water := _surface.water
	if water != null:
		paving.water = func(p: Vector2) -> bool:
			return not is_nan(water.water_level_at(p.x / mpu, p.y / mpu))
	var lines := FeatureRibbonPlanner.lines(_grid, FeatureRibbonPlanner.Kind.RAIL)
	var halves := FeatureRibbonPlanner.half_widths(_grid, FeatureRibbonPlanner.Kind.RAIL)
	for n in lines.size():
		paving.add_rail(
			Transform2D(0.0, Vector2(mpu, mpu), 0.0, Vector2.ZERO) * lines[n], halves[n][0] * mpu
		)
	return paving


## Waits for the heights of the raised roads and of the railways, solved on workers since
## `_build_road_ribbons` and `_build_railways` (TASK-301, TASK-306): the roads' embankments take the
## colour of the baked ground, and the plants keep off all earth (`band`: the tree band). Before the
## first plant and road chunk is planned.
func _finish_earthworks(band: Rect2) -> void:
	if _road_ribbons != null:
		await _join(_road_ribbons.planner().elevation_done)
		_road_ribbons.finish_elevation()
		if _macro != null:
			for material in _road_ribbons.ground_readers():
				_macro.follow(material)
		var earth := _road_ribbons.planner().earthworks()
		if not earth.is_empty():
			FeatureRibbonPlanner.set_footprints(
				_grid, &"roads", earth.footprints(MapScale.metres_per_unit)
			)
	if _railways != null:
		await _join(_railways.solved)
		_railways.finish()
		FeatureRibbonPlanner.set_footprints(_grid, &"rail", _railways.planner().footprints())
	var all := FeatureRibbonPlanner.footprints(_grid)
	if not (all["lines"] as Array).is_empty():
		_vegetation.keep_off(all, _lattice, band)


## The earth under the raised roads (null: none on this map).
func _road_earthworks() -> RoadEarthworks:
	if _road_ribbons == null or _road_ribbons.planner().elevation() == null:
		return null
	return _road_ribbons.planner().earthworks()


## The railways' planner over the road index `roads` (null: no real roads), kept in `_rail_planner`;
## returns what RoadElevation asks for the rails under a road bridge (invalid: no railway). Called
## by the road ribbons between their index and their heights (TASK-306).
func _plan_railways(roads: RoadRibbonChunks) -> Callable:
	# The exact ground at each point: the samples lie metres apart, a lattice drape would ask for
	# three or four heights each.
	var surface := _surface
	var drape := func(points: PackedVector2Array) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, 0.0)
	var houses := _buildings.mask().footprints if _buildings != null else null
	var planner := Railways.planner_of(_grid, drape, _surface.water, roads, houses)
	_rail_planner = planner
	if planner == null:
		return Callable()
	return func(course: PackedVector2Array) -> Array: return planner.under_course(course)


## The railways (TASK-219b): a chunk layer on the ground of the road ribbons; the roads they cross
## come from the road ribbons' index.
func _build_railways() -> void:
	_railways = null
	if _rail_planner == null:
		_plan_railways(null)
	if _rail_planner == null:
		return
	var field := Railways.new()
	field.name = "Railways"
	if not field.setup(
		_rail_planner,
		_terrain_material(),
		_ground_colour(),
		_lattice.rect(),
		_chunks,
		quality.get("shadows", true),
		threads
	):
		field.free()
		return
	_railways = field
	if _macro != null:
		for material in field.ground_readers():
			_macro.follow(material)
	_tiles_root.add_child(field)
	_chunks.register(field.chunk_layer())


## What stands along the railways (TASK-219c): a chunk layer over their solved tracks.
func _build_railway_furniture() -> void:
	_railway_furniture = null
	if _railways == null:
		return
	var field := RailwayFurnitureField.new()
	field.name = "RailwayFurniture"
	if not field.setup(
		_railways.planner(), _grid.rail_points(), _lattice.rect(), land_cover, _surface.water
	):
		field.free()
		return
	_railway_furniture = field
	_tiles_root.add_child(field)
	_chunks.register(field.chunk_layer())


## The layer of the masts, signals, crossings and platforms (null: no railway on the map).
func railway_furniture() -> RailwayFurnitureField:
	return _railway_furniture


## The railway layer (null: no railway on the map), for tests and statistics.
func railways() -> Railways:
	return _railways


## The satellite colour at a world point (TASK-255: the embankments take the ground's hue);
## invalid without a colour layer. Thread-safe (one raster, read only).
func _ground_colour() -> Callable:
	if satellite == null or satellite.image == null or satellite.image.get_width() == 0:
		return Callable()
	var cell := satellite.rect.size.x / satellite.image.get_width()
	var raster := ColourRaster.from_image(
		satellite.image, cell, satellite.rect.position + Vector2.ONE * cell * 0.5
	)
	return func(x: float, z: float) -> Color: return raster.sample(x, z)


## The exact drape of the bridge decks (MapView._ribbon_drape's ground, one thread: the road
## ribbon workers call it, TASK-275h).
func _bridge_drape() -> Callable:
	var surface := _surface
	return func(points: PackedVector2Array, lift: float) -> PackedVector3Array:
		return OverlayGeometry.drape_with(points, surface.ground_height, lift)


## The real-road ribbon layer (null: no real roads), for tests and statistics.
func road_ribbons() -> RoadRibbonField:
	return _road_ribbons


## The real buildings of the real scale (TASK-195a): three chunk layers (BuildingField).
func _build_buildings(job: WorkerJob) -> void:
	if is_instance_valid(_buildings):
		_buildings.mask().stop()
		_buildings.queue_free()
	_buildings = null
	if job == null:
		return
	var started := Time.get_ticks_usec()
	var geometry: BuildingGeometry = job.result()
	var field := BuildingField.new()
	field.name = "Buildings"
	var low: bool = quality.get("small_chunk_rings", false)
	if quality.get("scene_look", false):
		field.scene = SceneLook.shipped().facades()
	var area := _lattice.rect()
	var roads := _grid.roads() if _grid != null else null
	if field.setup(geometry, area, _lattice.origin, mesh_height_at, low, _near, threads, roads):
		_buildings = field
		field.at_once = _chunks.building_at_once  # tiles built in play fade in
		_tiles_root.add_child(field)
		for layer in field.layers():
			_chunks.register(layer)
		field.set_near_on(_near_on)
		if not _near_on:
			_chunks.set_enabled(BuildingField.NEAR_LAYER, false)
	else:
		field.free()
	ring_stats["buildings"] = (Time.get_ticks_usec() - started) / 1000.0


func _update_buildings() -> void:
	if _buildings == null:
		return
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	var position := camera.global_position if camera != null else Vector3.ZERO
	_buildings.update(_chunks.target(), position)


## The real buildings (null: none drawn), for tests and statistics.
func buildings() -> BuildingField:
	return _buildings


## The road furniture of the real scale (TASK-218a): a chunk layer over the real roads.
func _build_road_furniture() -> void:
	if is_instance_valid(_furniture):
		_furniture.clear()
	_furniture = null
	if is_instance_valid(_junction_props):
		_junction_props.clear()
		_junction_props.queue_free()
	_junction_props = null
	if not RoadFurnitureField.active(_grid):
		return
	var field := RoadFurnitureField.new()
	field.name = "RoadFurniture"
	field.earthworks = _road_earthworks()
	var area := _lattice.rect()
	if field.setup(
		_grid,
		area,
		vegetation_ground_height,
		mesh_height_at,
		land_cover,
		_surface.water,
		_bridge_sites,
		SCATTER_SEED
	):
		_furniture = field
		_tiles_root.add_child(field)
		_chunks.register(field.chunk_layer())
		_build_junction_props(field.rules, area)
	else:
		field.free()


## The street furniture of the towns (TASK-274d) for the road furniture layer: after the street
## trees are planned, before any chunk. TOWN_FURNITURE_OFF=1: none (before / after shots, perf).
func _add_town_furniture() -> void:
	if _furniture == null or _road_ribbons == null or _road_ribbons.paving == null:
		return
	var buildings := _grid.buildings() if _buildings != null else null
	var life := SceneGround.life() if quality.get("scene_look", false) else null
	var table := life.furniture_of(TownFurnitureRules.shipped()) if life != null else null
	var made := TownFurniture.make(_road_ribbons.paving, _road_ribbons.planner(), buildings, table)
	if made == null:
		return
	if _foliage != null and _town_green != null:
		made.avoid_sources(_vegetation.tree_lines, _town_green.places)
	if OS.get_environment("TOWN_FURNITURE_OFF") != "1":
		_furniture.small_things = quality.get("town_furniture_small", true)
		_furniture.set_town(made)
	await _add_town_fences(made)
	_add_cars(made)


## The parked cars (quality "scene_look", ULTRA, TASK-317f): after the street furniture and the
## fences, which they keep off.
func _add_cars(furniture: TownFurniture) -> void:
	var life := SceneGround.life()
	if life == null or not quality.get("scene_look", false) or OS.get_environment(CARS_OFF) == "1":
		return
	var paving := _road_ribbons.paving
	var plan := SceneCarPlan.new(paving, life, SCATTER_SEED, furniture, _furniture.planner())
	plan.fences = _town_fences.fences if _town_fences != null else null
	_cars = SceneCars.new()
	_cars.name = "SceneCars"
	_cars.setup(life, plan, drawn_ground_height)
	_tiles_root.add_child(_cars)
	for layer in _cars.layers(_lattice.rect()):
		_chunks.register(layer)


## The parked cars (null: none, as on HIGH).
func cars() -> SceneCars:
	return _cars if is_instance_valid(_cars) else null


## Gathers what the town fences are planned from on a worker (TASK-274f), once the roads have their
## index. TOWN_FENCES_OFF=1: none (before / after shots, perf); TOWN_VILLAGE_FENCES=0 / 1: without /
## with the fences of the villages, whatever the rules say.
func _start_fence_index() -> void:
	_drop_fence_index()
	if _road_ribbons == null or _road_ribbons.paving == null:
		return
	if OS.get_environment("TOWN_FENCES_OFF") == "1":
		return
	_fence_rules = TownFenceRules.shipped()
	var villages := OS.get_environment("TOWN_VILLAGE_FENCES")
	if villages != "":
		_fence_rules = TownFenceRules.load_default()
		_fence_rules.village_fences_enabled = villages == "1"
	BuildingTags.shipped()
	var paving := _road_ribbons.paving
	var roads := _road_ribbons.planner()
	var buildings := _grid.buildings() if _buildings != null else null
	var table := _fence_rules
	_fence_index = WorkerJob.start(
		func() -> TownFenceIndex:
			return TownFenceIndex.make(paving, roads, buildings, table, SCATTER_SEED & 0xFFFFFFFF),
		threads,
		"Town fences"
	)


func _drop_fence_index() -> void:
	if _fence_index != null:
		_fence_index.discard()
	_fence_index = null


## The fences and walls, pipes, transformers and power lines of the towns and villages (TASK-274f):
## a chunk layer of its own that keeps off the street furniture `furniture`.
func _add_town_fences(furniture: TownFurniture) -> void:
	_town_fences = null
	if _fence_index == null:
		return
	await _join(_fence_index.done)
	var index: TownFenceIndex = _fence_index.result()
	_fence_index = null
	var fences := TownFences.make(furniture, _furniture.planner(), index, _fence_rules)
	if fences == null:
		return
	furniture.keeps_standing = true
	var mpu := MapScale.metres_per_unit
	var ground := vegetation_ground_height
	fences.ground = func(p: Vector2) -> float: return float(ground.call(p.x / mpu, p.y / mpu)) * mpu
	if _town_green != null and _town_green.streets != null:
		for hedge in _town_green.streets.hedges:
			fences.hedges.append(TownFences.Line.new(hedge, 0, TownFences.Kind.HOUSE))
	var field := TownFenceField.new()
	field.name = "TownFences"
	field.setup(
		_lattice.rect(),
		vegetation_ground_height,
		_fence_rules,
		quality.get("town_fences_small", true)
	)
	field.fences = fences
	_town_fences = field
	_tiles_root.add_child(field)
	for layer in field.chunk_layers():
		_chunks.register(layer)


## The layer of the town fences (null: none), for tests and statistics.
func town_fences() -> TownFenceField:
	return _town_fences


## Roundabouts and traffic lights (TASK-218b), a chunk layer next to the furniture.
func _build_junction_props(rules: RoadFurnitureRules, area: Rect2) -> void:
	var props := RoadJunctionProps.new()
	props.name = "RoadJunctionProps"
	var ground := vegetation_ground_height
	var earth := _road_earthworks()
	if earth != null:
		var mpu := MapScale.metres_per_unit
		ground = func(x: float, z: float) -> float:
			return maxf(
				vegetation_ground_height(x, z), earth.height_over(Vector2(x, z) * mpu) / mpu
			)
	if props.setup(_grid, area, ground, land_cover, _surface.water, SCATTER_SEED, rules):
		_junction_props = props
		_tiles_root.add_child(props)
		_chunks.register(props.chunk_layer())
	else:
		props.free()


## The roundabout / traffic light layer (null: none), for tests and statistics.
func junction_props() -> RoadJunctionProps:
	return _junction_props


## The road furniture layer (null: balanced preset or no real roads), for tests and statistics.
func road_furniture() -> RoadFurnitureField:
	return _furniture


## The chunk manager of this view: other systems (GroundMarksView) register their layers here.
func chunks() -> ChunkManager:
	return _chunks


## Where the camera looks (XZ): chunks near it are built (in _process, within the frame budget),
## chunks far from it freed.
func set_camera_target(target: Vector2) -> void:
	_chunks.update(target)


## Builds every chunk the rings ask for around the current camera target now (loading screen,
## tests, screenshots); `target` moves the target first; the camera-centred layers too.
func finish_chunks(target: Variant = null) -> void:
	if target != null:
		_chunks.update(target)
	_follow_viewport_camera()
	_chunks.finish_all()
	# Meshes made on the planning workers (the road ribbons, TASK-275b) are uploaded with the next
	# frame; flush them now, while the caller waits anyway (screenshots, the frame suite's views).
	RenderingServer.force_sync()
	_vegetation.finish()
	_update_buildings()


## The start view of the chunk layers' start rules (TASK-275m, ChunkManager.set_start_view): the
## frustum of `camera` over the height band of the drawn ground; null clears it (no stale planes:
## every chunk within a start radius counts as seen).
func set_start_view(camera: Camera3D) -> void:
	if camera == null:
		_chunks.set_start_view([] as Array[Plane])
		return
	_chunks.set_start_view(
		ChunkManager.frustum_of(camera), ChunkManager.height_band(_lattice.rect(), mesh_height_at)
	)


## True when every chunk around the camera target (and the camera) is built.
func chunks_settled() -> bool:
	return _chunks.is_settled() and _vegetation.is_settled()


func vegetation() -> RealScaleVegetation:
	return _vegetation


## Camera position (world) for the real-scale vegetation; _process() passes the viewport camera's.
func set_camera_position(position: Vector3) -> void:
	if _lattice == null:
		return
	_vegetation.set_camera(position, position.y - visible_ground_height(position.x, position.z))


## Tells the chunk manager whether the camera has stood still for CAMERA_SETTLE_USEC (pan, zoom
## and tilt all move its transform): the rings then plan at high pool priority (TASK-275n,
## ChunkManager.camera_still). `now_usec`: Time.get_ticks_usec().
func note_camera(transform: Transform3D, now_usec: int) -> void:
	if not transform.is_equal_approx(_camera_transform) or _camera_moved_usec == 0:
		_camera_transform = transform
		_camera_moved_usec = now_usec
	_chunks.camera_still = now_usec - _camera_moved_usec >= CAMERA_SETTLE_USEC


func _follow_viewport_camera() -> void:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera != null:
		if camera.global_position != _vegetation.camera_position:
			set_camera_position(camera.global_position)
		var size := get_viewport().get_visible_rect().size
		_vegetation.mirror_rise = _mirror.rise(camera) if _mirror != null else 0.0
		_vegetation.set_view(camera, size)
		ShadowCasterRules.update_view(camera, size.x / maxf(size.y, 1.0))


## The drawn ground real-size vegetation stands on (TASK-135): the near terrain surface, else the
## lattice; `point`: the surface at the point (impostors: 1/3 of the cost, cm apart). Thread-safe.
func vegetation_ground_height(x: float, z: float, point := false) -> float:
	if _near != null and _lattice.rect().has_point(Vector2(x, z)):
		return _near.surface_point_height(x, z) if point else _near.surface_height_at(x, z)
	return _lattice.mesh_height_at(x, z)


## The loading screen's warm-up is over (TASK-240b): the layers' warm-up nodes go now, not after
## RealScaleVegetation's own frame count, so none is left in play.
func end_warm_up() -> void:
	_vegetation.end_warm_up()
	if _railway_furniture != null:
		_railway_furniture.end_warm_up()
	if is_instance_valid(_junction_props):
		_junction_props.end_warm_up()
	if _buildings != null and _buildings.parts != null:
		_buildings.parts.end_warm_up()
	if is_instance_valid(_cars):
		_cars.end_warm_up()
	if _mirror != null:
		_mirror.end_warm_up()
	ShoreProps.end_warm_up(_tiles_root)


## The terrain chunks (fine and coarse nodes), for tests and statistics.
func terrain() -> TerrainChunks:
	return _terrain


## The far macro texture of the ground (TASK-235), null when it does not apply.
func terrain_macro() -> TerrainMacro:
	return _macro


## The near terrain LOD (null on LOW quality), for tests and statistics.
func terrain_near() -> TerrainNear:
	return _near


## The bushes and rocks (null without foliage), for tests and statistics.
func foliage() -> FoliageChunks:
	return _foliage


## Burns the non-real-scale foliage around a wreck (BurntGround), also in chunks built later (the
## real-scale vegetation reads the damage field, TASK-238).
func burn_ground(center: Vector2, radius: float) -> void:
	if _foliage != null:
		_foliage.burn(center, radius)


## The damage field of the map (TASK-238; null before build()).
func damage() -> DamageField:
	return _damage


## The ground a unit stands on: the surface, sunk into the damage field's craters where the near
## mesh is drawn (only it sinks; look only, the rules' heights never do). On ULTRA ("scene_look",
## TASK-317f) the ground the player sees (UnitGround).
func unit_ground_height(x: float, z: float) -> float:
	if quality.get("scene_look", false):
		if _unit_ground == null:
			_unit_ground = UnitGround.new(
				drawn_ground_height, _crater_depth, _surface.water, _bridge_sites, _bridge_drape()
			)
		return _unit_ground.height(x, z)
	return _surface.ground_height(x, z) - _crater_depth(x, z)


func _crater_depth(x: float, z: float) -> float:
	var sunk := _damage != null and _near != null and _near.is_drawn_at(x, z)
	return _damage.depth_at(x, z) if sunk else 0.0


## The drawn near ground at (x, z), or the embankment of a raised road over it. Thread-safe.
func drawn_ground_height(x: float, z: float) -> float:
	var ground := vegetation_ground_height(x, z)
	var earth := _road_earthworks()
	if earth == null:
		return ground
	var mpu := MapScale.metres_per_unit
	return maxf(ground, earth.height_over(Vector2(x, z) * mpu) / mpu)


## The trees (TASK-060), for tests and statistics.
func trees() -> TreeField:
	return _trees


## The surface the terrain mesh is built from; use it for picking and placing things.
func surface() -> TerrainSurface:
	return _surface


## Height of the drawn terrain mesh at (x, z) – what overlays and markers drape onto. Thread-safe
## (the grass plans read it).
func mesh_height_at(x: float, z: float) -> float:
	return _lattice.mesh_height_at(x, z)


## Height of the ground the player sees at (x, z): the terrain mesh on the playable rectangle,
## the backdrop beyond it. The camera keeps its clearance above this.
func visible_ground_height(x: float, z: float) -> float:
	if _lattice.rect().has_point(Vector2(x, z)):
		return _lattice.mesh_height_at(x, z)
	return maxf(_backdrop.height_at(x, z), TerrainSurface.WATER_SURFACE)


## The ground the camera keeps its clearance above (TASK-111): visible_ground_height, and on the
## playable rectangle also the finer surface the near terrain LOD (TerrainNear) draws, which can
## rise above the coarser lattice between its vertices – at a 26 m close-up that matters – and
## never below the water plane (WaterPlane), so the camera stays out of a lake.
func camera_ground_height(x: float, z: float) -> float:
	var h := maxf(visible_ground_height(x, z), TerrainSurface.WATER_SURFACE)
	if _near != null and _lattice.rect().has_point(Vector2(x, z)):
		h = maxf(h, _near.surface_height_at(x, z))
	return h


## The tile under a pick ray, or null: rays that miss the map or hit the backdrop scenery pick
## nothing (the backdrop is not part of the TerrainSurface the ray is cast against).
func pick_coord(origin: Vector3, direction: Vector3) -> Variant:
	var hit: Variant = _surface.raycast(origin, direction)
	if hit == null:
		return null
	var coord := Hex.from_world(hit, hex_size)
	if not _grid.has_tile(coord):
		return null
	return coord


func tile_top_position(c: Vector2i) -> Vector3:
	var p := Hex.to_world(c, hex_size)
	p.y = _surface.ground_height(p.x, p.z)
	return p


## World point on the ground at (`world`.x, `world`.z), where a unit standing there is drawn.
func ground_point(world: Vector3) -> Vector3:
	return Vector3(world.x, _surface.ground_height(world.x, world.z), world.z)


## Ground layer weights (TerrainSplat) at vertex `v` with normal Y `normal_y` on terrain type
## `type` (-1 off the map); `noise` from GroundNoise.splat_noise(v.x, v.z).
static func _splat(type: int, normal_y: float, v: Vector3, noise: Vector2) -> PackedFloat32Array:
	return TerrainSplat.weights(
		type, 1.0 - normal_y, v.y, TerrainSurface.WATER_SURFACE, noise.x, noise.y
	)


## The ground material shared by the playable terrain and the backdrop (TerrainGround); `build` adds
## the water field to it later (TASK-303).
func _terrain_material() -> ShaderMaterial:
	if _ground_material == null:
		LoadTimeline.stage("ground_material")
		LoadTimeline.stage("material")
		_ground_material = TerrainGround.material(quality)
		LoadTimeline.done("material")
		LoadTimeline.stage("set_parcels")
		TerrainGround.set_parcels(_ground_material, _parcels, quality)
		LoadTimeline.done("set_parcels")
		LoadTimeline.stage("satellite")
		SatelliteColour.apply(_ground_material, satellite)
		LoadTimeline.done("satellite")
		TerrainGround.set_grass_tone(_ground_material)
		TerrainGround.set_cheap_ground(_ground_material, quality)
		TerrainGround.set_town_ground(_ground_material, town_ground, quality)
		if quality.get("scene_look", false):
			TownGroundMap.set_edges(_ground_material, SceneLook.shipped().paving_edge_m)
			_ground_material.set_shader_parameter(&"specular", SceneLook.shipped().ground_specular)
		LoadTimeline.done("ground_material")
	return _ground_material


## The value and saturation factors of the ring's ground (BackdropTypes.backdrop_vertex).
static func ring_look() -> Vector2:
	return Vector2(TRUE_BACKDROP_VALUE, TRUE_BACKDROP_SATURATION)


## The value factor of the off-map margin of the playable mesh: 1 (TASK-204: the landscape
## continues, the margin is not marked).
static func off_map_value() -> float:
	return TRUE_BACKDROP_VALUE


## Height of the terrain mesh at (x, z) (TerrainLattice.mesh_height_at): matches the drawn mesh
## exactly (lines never sink into it) and is much cheaper than TerrainSurface.ground_height.
func _mesh_ground_height(x: float, z: float) -> float:
	return _lattice.mesh_height_at(x, z)


## The parent of the grid line chunks and their shared material (the "grid" chunk layer builds
## the lines of the tiles whose centre lies in a chunk; shared edges are drawn twice, like in the
## design). An unpulled ground overlay (unshaded, alpha, no depth write) without the fills' mask:
## the lines follow the buildings' flattened ground (TASK-195b).
func _build_grid_lines() -> Node3D:
	var material := GroundOverlay.material(GRID_LINE_COLOR, false)
	material.set_shader_parameter(&"ground_only", false)
	_grid_material = material
	var root := Node3D.new()
	root.name = "GridLines"
	return root


## The line points of the tile outlines in `chunk` (worker thread: reads the grid and the mesh
## heights only).
func _plan_grid_chunk(chunk: Vector2i) -> PackedVector3Array:
	var rect := Rect2(Vector2(chunk) * TreeField.CHUNK_SIZE, Vector2.ONE * TreeField.CHUNK_SIZE)
	return OverlayGeometry.grid_outline_points(
		_grid, hex_size, rect, GRID_LINE_SEGMENTS, GRID_LINE_OFFSET, _mesh_ground_height
	)


func _build_grid_chunk(chunk: Vector2i, points: PackedVector3Array) -> void:
	_free_grid_chunk(chunk)
	if points.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	mesh.surface_set_material(0, _grid_material)
	var instance := MeshInstance3D.new()
	instance.name = "GridLines_%d_%d" % [chunk.x, chunk.y]
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grid_lines.add_child(instance)
	_grid_chunks[chunk] = instance


func _free_grid_chunk(chunk: Vector2i) -> void:
	var node: MeshInstance3D = _grid_chunks.get(chunk)
	if node != null:
		_grid_lines.remove_child(node)
		node.queue_free()
	_grid_chunks.erase(chunk)


## The built grid line chunks, for tests.
func grid_line_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	result.assign(_grid_chunks.values())
	return result


func center() -> Vector3:
	var sum := Vector3.ZERO
	var tiles := _grid.coords()
	for c in tiles:
		sum += Hex.to_world(c, hex_size)
	return sum / maxf(tiles.size(), 1.0)


func _clear_children(root: Node3D) -> void:
	for child in root.get_children():
		root.remove_child(child)
		child.queue_free()


## Reach outline (outer boundary of reach + the unit tile) in the faction colour `color`, and a
## dim over every land tile outside it.
func show_reach(coords: Array[Vector2i], color: Color, unit_tile: Vector2i) -> void:
	_reach_set.clear()
	for c in coords:
		_reach_set[c] = true
	_reach_color = color
	var area: Array[Vector2i] = coords.duplicate()
	area.append(unit_tile)
	var edges := OverlayGeometry.boundary_edges(area, hex_size)
	var ribbons := OverlayGeometry.edge_ribbons(edges, REACH_LINE_WIDTH, REACH_LINE_SEGMENTS)
	_reach_line.mesh = _triangles_mesh(_drape(ribbons, 0.0))
	_reach_line.position.y = REACH_LINE_LIFT
	_reach_line.material_override = _overlay_material(Color(color, REACH_LINE_ALPHA))
	_reach_line.visible = true
	var outside: Array[Vector2i] = []
	for c in _grid.coords():
		if _grid.get_terrain(c) != Terrain.Type.WATER and not _reach_set.has(c) and c != unit_tile:
			outside.append(c)
	_set_overlay(_dim, outside, DIM_SHAPE, DIM_COLOR, DIM_LIFT)
	_update_grid()
	_refresh_hover_fill()


## Marks tiles holding attackable enemies (ring + wash). Replaces only the previous markers.
func show_attack_targets(coords: Array[Vector2i]) -> void:
	_set_overlay(
		_attack_fill,
		coords,
		ATTACK_FILL_SHAPE,
		Color(ATTACK_COLOR, ATTACK_FILL_ALPHA),
		ATTACK_FILL_LIFT
	)
	_set_overlay(
		_attack_ring,
		coords,
		ATTACK_RING_SHAPE,
		Color(ATTACK_COLOR, ATTACK_RING_ALPHA),
		ATTACK_RING_LIFT
	)


## Marks the legal targets of a targeted order (TASK-082 targeting mode): fill + ring in
## ORDER_TARGET_COLOR. An empty list clears them.
func show_order_targets(coords: Array[Vector2i]) -> void:
	_set_overlay(
		_order_fill,
		coords,
		ATTACK_FILL_SHAPE,
		Color(ORDER_TARGET_COLOR, ORDER_TARGET_FILL_ALPHA),
		ATTACK_FILL_LIFT
	)
	_set_overlay(
		_order_ring,
		coords,
		ORDER_TARGET_RING_SHAPE,
		Color(ORDER_TARGET_COLOR, ORDER_TARGET_RING_ALPHA),
		ATTACK_RING_LIFT
	)


## Marks the tiles a ranged unit can shoot at (RangeOverlayModel sets): tint and outline of the
## effective range, a paler band for the `extended` range and a dark wash on the `blocked` tiles
## (RangeOverlayMesh). Two meshes in all, the tints are vertex colours.
func show_attack_range(
	effective: Array[Vector2i], extended: Array[Vector2i] = [], blocked: Array[Vector2i] = []
) -> void:
	var any := not effective.is_empty() or not extended.is_empty()
	_range_fill.visible = any
	_range_line.visible = any
	if not any:
		_range_fill.mesh = null
		_range_line.mesh = null
		return
	var tile_shape := func(c: Vector2i) -> PackedVector3Array:
		return _tile_shape(c, RANGE_FILL_SHAPE)
	var fill := RangeOverlayMesh.fill(effective, extended, blocked, tile_shape)
	_range_fill.mesh = _triangles_mesh(fill[0], fill[1])
	_range_fill.position.y = RANGE_FILL_LIFT
	_range_fill.material_override = _overlay_material(Color.WHITE, false)
	var outline := RangeOverlayMesh.outline(effective, extended, hex_size, _drape)
	_range_line.mesh = _triangles_mesh(outline[0], outline[1])
	_range_line.position.y = RANGE_LINE_LIFT
	_range_line.material_override = _overlay_material(Color.WHITE)


func clear_attack_range() -> void:
	show_attack_range([] as Array[Vector2i])


## Clears the reach wash, the attack-target markers and the attack range; the path preview has
## its own clear_path().
func clear_highlights() -> void:
	clear_attack_range()
	for instance in [_reach_line, _dim, _attack_fill, _attack_ring]:
		(instance as MeshInstance3D).visible = false
		(instance as MeshInstance3D).mesh = null
	_reach_set.clear()
	_update_grid()
	_refresh_hover_fill()


## Hover ring + fill on `coord` (Vector2i), or hidden for null. Geometry is rebuilt only
## when the tile changes.
func set_hover(coord: Variant) -> void:
	if typeof(coord) == typeof(_hover_coord) and coord == _hover_coord:
		return
	_hover_coord = coord
	var show := coord != null
	_hover_ring.visible = show
	if not show:
		_hover_fill.visible = false
		return
	_hover_ring.mesh = _triangles_mesh(_tile_shape(coord, HOVER_RING_SHAPE))
	_hover_ring.position.y = HOVER_RING_LIFT
	_hover_fill.mesh = _triangles_mesh(_tile_shape(coord, HOVER_FILL_SHAPE))
	_hover_fill.position.y = HOVER_FILL_LIFT
	_refresh_hover_fill()


## The hover wash (faction colour) shows only on a tile inside the current reach.
func _refresh_hover_fill() -> void:
	var inside := _hover_coord != null and _reach_set.has(_hover_coord)
	_hover_fill.visible = inside
	if inside:
		GroundOverlay.set_color(
			_hover_fill.material_override as ShaderMaterial, Color(_reach_color, HOVER_FILL_ALPHA)
		)


## Camera distance drives the grid fade (called by the battle controller on change).
func set_camera_distance(distance: float) -> void:
	if is_equal_approx(distance, _camera_distance):
		return
	_camera_distance = distance
	if _near != null:
		_near_on = TerrainNear.wanted(distance, _near_on)
		_chunks.set_enabled(TerrainNear.LAYER, _near_on)
		if _buildings != null:
			# LOD0 and the flattening only with the near terrain (TASK-195a).
			_chunks.set_enabled(BuildingField.NEAR_LAYER, _near_on)
			_buildings.set_near_on(_near_on)
	_update_grid()


## Grid mode auto (fades with zoom) <-> off. A view setting only. Returns whether the grid is on.
func cycle_grid_mode() -> bool:
	_grid_auto = not _grid_auto
	_update_grid()
	return _grid_auto


## Sets the grid mode (auto on / off) without toggling; a view setting only.
func set_grid_auto(on: bool) -> void:
	_grid_auto = on
	_update_grid()


func _update_grid() -> void:
	if _grid_lines == null:
		return
	_grid_lines.visible = _grid_auto
	var color := GRID_LINE_COLOR
	color.a = OverlayGeometry.grid_alpha(_camera_distance, _reach_line.visible)
	GroundOverlay.set_color(_grid_material, color)


## One merged mesh of `shape` over all `coords`, lifted by moving the instance.
func _set_overlay(
	instance: MeshInstance3D, coords: Array[Vector2i], shape: Vector2, color: Color, lift: float
) -> void:
	instance.visible = not coords.is_empty()
	if coords.is_empty():
		instance.mesh = null
		return
	var vertices := PackedVector3Array()
	for c in coords:
		vertices.append_array(_tile_shape(c, shape))
	instance.mesh = _triangles_mesh(vertices)
	instance.position.y = lift
	instance.material_override = _overlay_material(color, shape.y != 0.0)  # patches: fills


## Draped (lift 0) triangle list of `shape` on tile `c`, cached (see _shape_cache).
func _tile_shape(c: Vector2i, shape: Vector2) -> PackedVector3Array:
	var per_tile: Dictionary = _shape_cache.get_or_add(shape, {})
	if not per_tile.has(c):
		var center := Hex.to_world(c, hex_size)
		var c2 := Vector2(center.x, center.z)
		var flat := (
			OverlayGeometry.hex_patch(c2, shape.x, PATCH_SUBDIVISIONS)
			if shape.y == 0.0
			else OverlayGeometry.hex_ring(c2, shape.x, shape.y, RING_SEGMENTS)
		)
		per_tile[c] = _drape(flat, 0.0)
	return per_tile[c]


## Ribbon and bridge points: the exact ground (TerrainSurface), which the near terrain LOD draws
## close up; the coarse mesh seen from afar can rise above it, so the ribbon shaders pull the
## ribbon towards the camera in depth instead of lifting the geometry.
func _ribbon_drape(points: PackedVector2Array, lift: float) -> PackedVector3Array:
	# Bridges and the hex ribbons (the real roads take _road_drape): large hex maps on all cores.
	if threads:
		return OverlayGeometry.drape_threaded(points, _surface.ground_height, lift)
	return OverlayGeometry.drape_with(points, _surface.ground_height, lift)


## The real-road ribbon's points (TASK-266: ~2 M in a town cut) on the near mesh's triangles over
## the exact ground (LatticeDrape): each near-mesh vertex under a road is queried once, and the
## ribbon follows the near lattice's triangle split (the exact ground, not the river-carved
## drawn heights).
func _road_drape(points: PackedVector2Array, lift: float) -> PackedVector3Array:
	return LatticeDrape.drape(
		points, _surface.ground_height, _lattice.origin, TerrainNear.STEP, lift, threads
	)


## Overlay points follow the drawn mesh (_mesh_ground_height), not TerrainSurface.ground_height:
## the mesh is a coarse linear interpolation of the surface, so hills can poke through
## overlays that follow the exact surface, and the mesh query is ~100x cheaper in GDScript
## (thousands of vertices per rebuild).
func _drape(points: PackedVector2Array, lift: float) -> PackedVector3Array:
	return OverlayGeometry.drape_with(points, _mesh_ground_height, lift)


static func _triangles_mesh(
	vertices: PackedVector3Array, colors := PackedColorArray()
) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _overlay_material(color: Color, pulled := true) -> ShaderMaterial:
	return GroundOverlay.material(color, pulled)


func _setup_dots() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = DOT_RADIUS
	sphere.height = DOT_RADIUS * 2.0
	sphere.radial_segments = 10
	sphere.rings = 8
	var material := StandardMaterial3D.new()
	material.albedo_color = Color.WHITE
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sphere.material = material
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = sphere
	multi.instance_count = OverlayGeometry.MAX_DOTS_POINTS
	multi.visible_instance_count = 0
	_dots.multimesh = multi
	_dots.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dots)


## Draws white dots along a smooth curve from `from` (the unit's tile) through `path`
## (excludes `from`, as HexGrid.path_to returns it).
## The path comes from the caller (no path logic here).
func show_path(from: Vector2i, path: Array[Vector2i]) -> void:
	clear_path()
	if path.is_empty():
		return
	var centers := PackedVector2Array()
	for c in [from] + path:
		var p := Hex.to_world(c, hex_size)
		centers.append(Vector2(p.x, p.z))
	var tiles := centers.size()
	var count := mini(OverlayGeometry.MAX_DOTS_POINTS, (tiles - 1) * 5)
	var points := OverlayGeometry.curve_points(centers, count)
	var multi := _dots.multimesh
	var dots := OverlayGeometry.path_dot_count(tiles)
	var last := Vector3.ZERO
	for i in dots:
		var p := points[i + OverlayGeometry.SKIPPED_POINTS]
		last = Vector3(p.x, _mesh_ground_height(p.x, p.y) + DOT_LIFT, p.y)
		var s := LAST_DOT_SCALE if i == dots - 1 else 1.0
		multi.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * s), last))
	multi.visible_instance_count = dots


func clear_path() -> void:
	_dots.multimesh.visible_instance_count = 0
