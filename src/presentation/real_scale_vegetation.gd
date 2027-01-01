# gdlint: disable=max-public-methods
class_name RealScaleVegetation
extends RefCounted
## MapView's real-scale vegetation (TASK-135, ADR 0026): the dense
## forest (ForestField: GPU-placed full trees around the camera and impostors around the camera
## target, the ForestShell canopy beyond), the GPU-placed shrubs and near grass (ShrubField,
## GpuGrassField) and
## the second, camera-centred ChunkManager that carries the layers following the camera rather than
## its target. The near layers (full trees, near grass, impostors) are switched off while the camera
## is higher above the ground than they reach (with hysteresis), so a zoomed-out view plans and
## draws none of them.

## Water kept free of reeds round a jetty (metres, TASK-317e).
const JETTY_CLEAR_M := 3.0
## Main-thread build time per frame of the camera-centred layers, on top of the main manager's.
const CAMERA_CHUNK_BUDGET_USEC := 2000
## A layer goes off once the camera is this many times its reach above the ground and on again
## below LAYER_ON x: the lead lets the chunks stream in while the camera zooms down, before the
## canopy shell fades out and the layer has to carry the forest.
const LAYER_OFF := 2.5
const LAYER_ON := 2.0
## The compute-compacted layers (full trees, shrubs; TASK-236) run their pass when
## the camera moved or turned, and at least every this many frames (the drawn near heights fill in
## while the camera stands).
const COMPACTED_REFRESH_FRAMES := 15
## Drawn frames the warm-up nodes stay (TASK-275k): their pipelines compile on the first one; the
## rest covers the loading screen's frames, so no MapView.build caller keeps them.
const WARM_UP_FRAMES := 60

var forest := ForestField.new()
## GPU-placed shrubs (TASK-217a, ADR 0033): two instant layers on the camera manager.
var shrubs := ShrubField.new()
## GPU-placed near grass (TASK-217b, ADR 0033): one instant layer on the camera manager, HIGH only.
var grass := GpuGrassField.new()
## GPU-placed standing crops (TASK-217d, ADR 0033): one instant layer, HIGH only; its mid band
## (TASK-251, crops.far) beyond the ring.
var crops := CropPlantField.new()
## GPU-placed tree lines and hedgerows (TASK-253b, ADR 0041): impostors of every line slot, the
## full trees through the forest's compute pass.
var lines := TreeLineField.new()
## GPU-placed scattered trees (TASK-275k): the open-land, forest and young edge trees (impostors of
## their own, the full trees through the forest's compute pass).
var areas := AreaTreeField.new()
## The graves, hedges, sheds, playgrounds, flowers and weeds of the towns (TASK-274c).
var places := TownPlacesField.new()
## What `places` draws (MapView, before finish_lines; null: nothing).
var town_places: TownPlaces
## Room in the forest's lists for the trees the towns add to `tree_lines` between build_forest and
## finish_lines (TownGreen.take_capacity).
var town_capacity := PackedInt32Array()
## The tree lines of the map (MapView cuts them with TreeLines.Cut before build_forest and adds
## the towns' before finish_lines; null: none).
var tree_lines: TreeLines
var chunks := ChunkManager.new()
## The last camera position (INF: none yet).
var camera_position := Vector3.INF
## The lakes whose reeds and lilies the shore field holds (metres, ShoreField.build's clip; set
## before `prepare`): empty, every lake of the water; MapView sets the map's hexes when the water
## also holds the ring's lakes (TASK-226b: reeds off the map are out of scope).
var shore_clip_m := Rect2()
## The damage field the layers read (set_damage).
var damage: DamageField
## The town ground of the map (TASK-274e), set before `prepare`: no plant grows on its hard classes.
var town: TownGroundMap
## The jetties of the battle look (ShoreProps.jetties, TASK-317e), set before `build_forest`: no
## reeds there.
var jetties := PackedVector4Array()
## The habitats of the towns (TASK-274c), set before `build_forest`; null: no town plants.
var green: TownGreenMap
## How high over a lake the trees stand that it mirrors now (WaterMirror.rise; set before
## set_view by MapView); 0: no mirror.
var mirror_rise := 0.0
## The camera height above the ground under it (set_camera).
var _gap := 0.0

var _main: ChunkManager
var _active := false
## Layer id -> whether it is on.
var _on: Dictionary = {}
var _shrubs_on := false
var _grass_on := false
var _crops_on := false
## The drawn near heights the GPU-placed trees, shrubs and grass stand on (TASK-217a): one window
## on the camera target, shared (null: no near terrain, everything stands on the lattice).
var _near_heights: NearHeightCache
## Worker jobs of prepare(), joined (and dropped) by build_forest.
var _forest_masks: WorkerJob
## The forest masks without the ground under embankments (keep_off).
var _forest_cleared: WorkerJob
var _footprints := {}
var _shell_arrays: WorkerJob
var _shrub_base: WorkerJob
var _shrub_masks: WorkerJob
var _shore: WorkerJob
var _warm_lattice: TerrainLattice
## Drawn frames left before the warm-up nodes go (_on_frame_drawn; 0: none counting).
var _warm_frames_left := 0
## GraphicsQuality features of the build (the shrubs' range).
var _quality: Dictionary = {}
## The view the compacted layers' last pass ran for (set_view) and the frames since.
var _view_transform := Transform3D()
var _view_planes := PackedVector4Array()
## The planes for the trees: wider while a lake mirrors them (`mirror_rise`, WaterMirror.rise).
var _tree_planes := PackedVector4Array()
var _mirror_rise_used := 0.0
var _view_frames := 0
## The unit vector towards the sun (the frustum test sweeps shadows away from it). Taken once per
## build: the sun is fixed for a battle (ADR 0030); a moving sun would have to refresh it.
var _toward_sun := Vector3.UP


func _init() -> void:
	forest.name = "Forest"
	grass.name = "Grass"
	crops.name = "Crops"
	shrubs.name = "Shrubs"
	lines.name = "TreeLines"
	areas.name = "AreaTrees"
	places.name = "TownPlaces"


## A new build: a fresh camera manager (same rings and threading as `main`); nothing is active
## until build_forest / build_grass.
func reset(main: ChunkManager, low_quality: bool, threads: bool, quality := {}) -> void:
	wait()
	end_warm_up()
	_quality = quality
	chunks.reset()
	chunks = ChunkManager.new(ChunkRings.load_default(), low_quality)
	chunks.threads = threads
	chunks.budget_usec = CAMERA_CHUNK_BUDGET_USEC
	_main = main
	_on.clear()
	_active = true
	camera_position = Vector3.INF
	_view_planes = PackedVector4Array()
	_view_frames = COMPACTED_REFRESH_FRAMES
	_tree_planes = PackedVector4Array()
	_toward_sun = LookPreset.sun_toward(LookPreset.sun())
	clear_fields()
	town_places = null
	town_capacity = PackedInt32Array()
	tree_lines = null
	green = null
	_footprints = {}
	_shrubs_on = false
	_grass_on = false
	_crops_on = false
	_near_heights = null


## Empties every field and frees its GPU buffers: before the next map, and when the view goes
## (TASK-329: the compute layers are no nodes, nothing else would free them on leaving a battle).
func clear_fields() -> void:
	for field: Node3D in [forest, grass, crops, shrubs, lines, areas, places]:
		if is_instance_valid(field):
			field.call(&"clear")


## The view goes: the fields and the camera chunks forget everything (clear_fields).
func release() -> void:
	chunks.release()
	clear_fields()
	_near_heights = null


## Joins every worker task this object started (the loading-screen jobs, the lattice warm-up, the
## camera chunk planners) and drops the jobs; a view being rebuilt or freed calls it, so no task
## outlives what it reads.
func wait() -> void:
	for job: WorkerJob in [
		_forest_cleared, _forest_masks, _shell_arrays, _shrub_base, _shrub_masks, _shore
	]:
		if job != null:
			job.discard()
	_forest_cleared = null
	_forest_masks = null
	_shell_arrays = null
	_shrub_base = null
	_shrub_masks = null
	_shore = null
	if _warm_lattice != null:
		_warm_lattice.wait_blocks()
		_warm_lattice = null
	chunks.wait()


## Starts the background work of the loading screen: every height block of the lattice, and (when
## the forest is built later, `look` a land-cover look) the parts of build_forest that need neither
## the parcels nor the scene – the forest stand masks, the canopy shell mesh, the shrub masks' land
## cover and ribbons – on worker threads while the main thread builds the terrain. Call once the
## lattice exists and the ribbon caches are filled; build_forest joins the jobs (without this call
## it makes everything itself). `threads` false (tests): no workers, nothing started.
## `forest_rect` (TASK-204): the tree band the forest covers beyond the playable mesh (the lattice
## grown by whole mask texels): one stand mask over the band, the shrubs get its crop to the
## lattice; empty: the playable mesh only.
## `between` (TASK-275e) runs right after the longest job, the base shrub masks, is queued and
## before the others: the caller queues its own urgent work there (the pool is FIFO).
func prepare(
	grid: HexGrid,
	lattice: TerrainLattice,
	look: CoverLook,
	threads: bool,
	forest_rect := Rect2(),
	between := Callable()
) -> void:
	wait()
	if not threads or not _active:
		return
	_warm_lattice = lattice
	lattice.warm_blocks_async()
	if look == null or not _quality.get("foliage", true):
		return
	var rect := lattice.rect()
	var source := ForestField.mask_source(look, lattice.water())
	var area := forest_rect if forest_rect.has_area() else rect
	var cover: LandCover = look.cover if look != null else null
	var water: WaterTerrain = lattice.water()
	var network: WaterNetwork = water.network if water != null else null
	# TASK-275g: the ribbons of the shrub and forest masks in a compute pass where one can run (the
	# same bytes); decided here, on the main thread, where the shaders load.
	var gpu := MaskSegmentPainter.available()
	var paving := town
	if source is LandCoverForestMaskSource:
		(source as LandCoverForestMaskSource).gpu = gpu
	# The longest job first (TASK-275e): the parcels wait for it (clip_parcels).
	_shrub_base = WorkerJob.start(
		func() -> VegetationMasks:
			return VegetationMasks.make_base(grid, rect, cover, network, null, gpu, paving),
		true,
		"Shrub masks"
	)
	if between.is_valid():
		between.call()
	_forest_masks = WorkerJob.start(
		func() -> Dictionary:
			var band := ForestFill.stand_mask_of(
				source.build(TacticalMap.from_grid(grid), area, ForestFill.MASK_PER_UNIT)
			)
			var stand := crop_mask(band, area, rect)
			return {
				"stand": stand,
				"band": band,
				"blurred": VegetationMasks.blur_forest(rect, stand, rect),
			},
		true,
		"Forest mask"
	)
	# The shell and the shores are read only by build_forest, long after: low priority (TASK-275e),
	# so they run one after another beside the lattice warm-up and leave a thread free for the
	# terrain, buildings and ribbon work the main thread waits for meanwhile.
	var lift := ForestShell.lift_units()
	var height_fn := lattice.mesh_height_at
	_shell_arrays = WorkerJob.start(
		func() -> Array: return ForestShell.build_arrays(grid, rect, height_fn, lift, look),
		true,
		"Forest shell",
		false
	)
	var clip := shore_clip_m
	var scene := SceneGround.water()
	var roads := grid.roads() if scene != null else null
	var rails := grid.rails() if scene != null else null
	_shore = WorkerJob.start(
		func() -> ShoreField:
			if water == null:
				return null
			if scene == null:
				return ShoreField.build(water, cover, ShoreField.TEXEL_M, clip)
			# the battle look: the rivers have shores too (TASK-331).
			var field := ShoreField.build(water, cover, ShoreField.TEXEL_M, clip, true)
			var ways := ShoreKeepOff.shared(roads, rails, network)
			var mpu := water.metres_per_unit
			var margin := scene.river_clear_of_ways_m
			field.add_rivers(network, ways, margin, cover, mpu, scene.river_built_up_places)
			return field,
		true,
		"Lake shores",
		true
	)


## No plants under embankments (TASK-301): `footprints` (FeatureRibbonPlanner.footprints) are cut
## out of the forest masks on a worker and painted into the shrub masks. After `prepare` (which
## starts before they are known), before `build_forest`; nothing without footprints. `lattice`,
## `forest_rect` as `prepare`'s.
func keep_off(footprints: Dictionary, lattice: TerrainLattice, forest_rect := Rect2()) -> void:
	_footprints = footprints
	if _forest_masks == null or (footprints.get("lines", []) as Array).is_empty():
		return
	var made: Variant = _forest_masks.result()
	if not made is Dictionary:
		return
	var rect := lattice.rect()
	var area := forest_rect if forest_rect.has_area() else rect
	_forest_cleared = WorkerJob.start(
		func() -> Dictionary: return _cleared_masks(made["band"], area, rect, footprints),
		true,
		"Forest footprints"
	)


## The forest masks as `prepare` makes them from the band's stand mask without `footprints`.
static func _cleared_masks(
	band: Image, area: Rect2, rect: Rect2, footprints: Dictionary
) -> Dictionary:
	var cleared := ForestFill.clear_footprints(band, area, footprints)
	var stand := crop_mask(cleared, area, rect)
	return {
		"stand": stand,
		"band": cleared,
		"blurred": VegetationMasks.blur_forest(rect, stand, rect),
	}


## The part of `mask` (MASK_PER_UNIT texels over `area`) over `rect` (inside `area`, its edges
## whole texels from area's); `mask` itself when the two are the same.
static func crop_mask(mask: Image, area: Rect2, rect: Rect2) -> Image:
	if area == rect:
		return mask
	var offset := Vector2i(((rect.position - area.position) * ForestFill.MASK_PER_UNIT).round())
	var size := ForestMaskSource.mask_size(rect, ForestFill.MASK_PER_UNIT)
	return mask.get_region(Rect2i(offset, size))


## Whether the base shrub masks clip_parcels waits for are made (or none were started): a caller
## that may yield frames polls this before clip_parcels (TASK-275e).
func clip_ready() -> bool:
	return _shrub_base == null or _shrub_base.done()


## Fields end at the riparian belt (TASK-223g): erases `parcels` under the belt the shrub masks
## paint along the real water and gives `material` (the terrain's) the belt margin so that its
## fields end on a smooth line. Waits for the base masks (a worker job started by prepare); a no-op
## without them (no real water, or no worker pass). Call once, before the parcels are drawn.
func clip_parcels(parcels: ParcelMap, material: ShaderMaterial = null) -> void:
	if _shrub_base != null and _shrub_base.result() is VegetationMasks:
		var masks: VegetationMasks = _shrub_base.result()
		masks.clear_parcels(parcels, WorkerCrew.new("Parcel belt"))
		if material != null:
			masks.bind_belt(material)


## The forest of `grid` (or of the land-cover `look`, TASK-108g) over `rect`; returns the canopy
## shell node to add (null without forest).
## `lattice` is the drawn terrain lattice (the GPU-placed trees, impostors and the shell, ADR 0027).
## `forest_rect` / `ground` (TASK-204): the trees cover this tree band of the backdrop ring and
## stand on `ground` there (the shell stays on `rect`); empty / null: the playable mesh only.
func build_forest(
	grid: HexGrid,
	lattice: TerrainLattice,
	seed_value: int,
	rect: Rect2,
	parcels: ParcelMap,
	look: CoverLook = null,
	forest_rect := Rect2(),
	ground: ForestGround = null
) -> MeshInstance3D:
	if not _active:
		return null
	var made: Variant = _forest_masks.result() if _forest_masks != null else null
	if _forest_cleared != null:
		made = _forest_cleared.result()
	if not made is Dictionary:
		made = {}  # no job, or it failed: the field plans the mask itself
	var stand: Image = made.get("stand")
	if _shrub_base != null and stand != null and _shrub_base.result() is VegetationMasks:
		# The hedges of the parcels (now baked) are painted on a worker while the forest sets up.
		var base: VegetationMasks = _shrub_base.result()
		var blurred: Image = made["blurred"]
		var hedges := line_hedges()
		var footprints := _footprints
		_shrub_masks = WorkerJob.start(
			func() -> VegetationMasks:
				return VegetationMasks.complete(
					base, rect, parcels, stand, blurred, hedges, footprints
				),
			true,
			"Shrub masks"
		)
	# TASK-275p: every GPU mask pass of this build is answered by now: free the mask device (a
	# second D3D12 device alive in play; a later pass, if any, paints the same bytes on the CPU).
	if _shrub_base != null:
		_shrub_base.wait()
	MaskSegmentPainter.release()
	var area := forest_rect if forest_rect.has_area() else rect
	# The tree band (TASK-204): the mask over the band (null without the worker job: made here).
	var area_stand: Image = made.get("band")
	if area_stand == null and not (_footprints.get("lines", []) as Array).is_empty():
		var source := ForestField.mask_source(look, lattice.water())
		if source == null:
			# As ForestFill makes it on a map without land cover and real water.
			var values := VegetationRanges.values(LookPreset.vegetation())
			source = HexForestMaskSource.new(MapScale.to_units(float(values["forest_clearing_m"])))
		area_stand = ForestFill.clear_footprints(
			ForestFill.stand_mask_of(
				source.build(TacticalMap.from_grid(grid), area, ForestFill.MASK_PER_UNIT)
			),
			area,
			_footprints
		)
	forest.line_capacity = sum_capacities(
		TreeLineField.capacities(tree_lines) if tree_lines != null else PackedInt32Array(),
		AreaTreeField.capacities({}, green.rules if green != null else null)
	)
	forest.line_capacity = sum_capacities(forest.line_capacity, town_capacity)
	LoadTimeline.stage("forest_setup")
	forest.setup(grid, seed_value, area, lattice, parcels, look, area_stand, ground)
	LoadTimeline.done("forest_setup")
	forest.use_near_heights(_near_window(lattice))
	_main.register(forest.impostor_layer())
	LoadTimeline.stage("shrubs")
	build_shrubs(
		grid, lattice, seed_value, rect, parcels, look.cover if look != null else null, _quality
	)
	LoadTimeline.done("shrubs")
	# The scattered trees (TASK-275k) over the shrubs' masks, as far as the old trees layer reached.
	areas.damage = damage
	areas.green = green
	LoadTimeline.stage("area_trees")
	areas.setup(
		shrubs, forest, seed_value, parcels, ChunkRings.load_default().build_radius(&"trees")
	)
	LoadTimeline.done("area_trees")
	areas.use_near_heights(_near_window(lattice))
	_start_warm_up()
	var arrays: Variant = _shell_arrays.result() if _shell_arrays != null else null
	LoadTimeline.stage("shell")
	var shell := ForestShell.build(
		grid, rect, lattice.mesh_height_at, look, arrays if arrays is Array else null
	)
	LoadTimeline.done("shell")
	_forest_masks = null
	_forest_cleared = null
	_shell_arrays = null
	_shrub_base = null
	_shrub_masks = null
	_shore = null
	if shell != null:
		forest.bind_shell(shell.mesh.surface_get_material(0) as ShaderMaterial)
	return shell


## Sets up what needs the streets of the towns: the tree lines (`tree_lines`, now complete) and the
## town places. After build_forest, at the end of the build, before the first pass.
func finish_lines(lattice: TerrainLattice) -> void:
	if not _active:
		return
	lines.damage = damage
	LoadTimeline.stage("lines_setup")
	lines.setup(tree_lines, forest)
	LoadTimeline.done("lines_setup")
	lines.use_near_heights(_near_window(lattice))
	places.damage = damage
	LoadTimeline.stage("town_places")
	places.setup(town_places, forest)
	LoadTimeline.done("town_places")
	places.use_near_heights(_near_window(lattice))
	_start_warm_up()  # counts anew: the places' warm-up nodes are made only now


## The element-wise sum of two list capacity arrays (the longer one's length).
static func sum_capacities(a: PackedInt32Array, b: PackedInt32Array) -> PackedInt32Array:
	var result := a.duplicate() if a.size() >= b.size() else b.duplicate()
	var other := b if a.size() >= b.size() else a
	for i in other.size():
		result[i] += other[i]
	return result


## The tree lines' runs (world units) the shrub masks paint as hedges (TASK-253b: bushes under every
## tree line of the open country but old trees apart, none in the towns); empty without lines.
func line_hedges() -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if tree_lines != null:
		for n in tree_lines.runs.size():
			if TreeLines.has_bushes(tree_lines.run_kinds[n]):
				result.append(tree_lines.runs[n])
	return result


## The shrubs of `grid` over `rect` (TASK-217a; build_forest calls it after the forest, whose
## stand mask gives the forest edges); `quality` the GraphicsQuality features.
func build_shrubs(
	grid: HexGrid,
	lattice: TerrainLattice,
	seed_value: int,
	rect: Rect2,
	parcels: ParcelMap,
	land_cover: LandCover,
	quality: Dictionary
) -> void:
	if not _active:
		return
	var ready: VegetationMasks = _shrub_masks.result() if _shrub_masks != null else null
	# The single path of the shore data: prepare() -> the "Lake shores" job -> here -> setup().
	var shore: ShoreField = null
	if _shore != null and _shore.result() is ShoreField:
		shore = _shore.result()
		shore.block_segments(jetties, JETTY_CLEAR_M)
	shrubs.shore_input = shore
	shrubs.town_input = town
	shrubs.green = green
	shrubs.hedge_input = line_hedges()
	shrubs.setup(
		grid,
		lattice,
		seed_value,
		rect,
		parcels,
		land_cover,
		forest.fill(),
		quality,
		ready,
		lattice.water().network if lattice.water() != null else null
	)
	shrubs.use_near_heights(_near_window(lattice))
	# With a RenderingDevice the near shrubs are compute-compacted (TASK-236), not a chunk layer.
	if not shrubs.compacted():
		chunks.register(shrubs.near_layer())
		chunks.register(shrubs.impostor_layer())
	_shrubs_on = true


## The shared near-height window (null without a near terrain layer), made on first use.
func _near_window(lattice: TerrainLattice) -> NearHeightCache:
	if _near_heights == null:
		var near_layer := _main.layer(TerrainNear.LAYER)
		if near_layer != null and near_layer.build_chunk.get_object() is TerrainNear:
			var near := near_layer.build_chunk.get_object() as TerrainNear
			_near_heights = NearHeightCache.new(near, near_layer, lattice.origin)
			_near_heights.damage = damage
	return _near_heights


## The near grass (TASK-217b): over the maps of the shrubs (build_shrubs runs first: their masks,
## lattice heights and drawn near heights are the grass's), coloured by the ground textures'
## layers and the map's satellite colour layer (or null). None on a quality without "gpu_grass".
func build_grass(seed_value: int, parcels: ParcelMap, satellite: SatelliteColour) -> void:
	if not _active or not _shrubs_on or not _quality.get("gpu_grass", true):
		return
	var averages: Array = (
		TerrainTextures.arrays(TerrainGround.texture_size(_quality))["average_colors"]
	)
	var ground: Array = [averages[TerrainSplat.GRASS], averages[TerrainSplat.DRY_GRASS]]
	if grass.setup(shrubs, seed_value, parcels, ground, satellite, _quality):
		if grass.chunk_layer() != null:
			chunks.register(grass.chunk_layer())
		if grass.far_chunk_layer() != null:
			chunks.register(grass.far_chunk_layer())
		for layer in grass.reed_layers:
			chunks.register(layer.chunk_layer())
		_grass_on = true


## The standing crops (TASK-217d): over the maps of the shrubs (build_shrubs runs first) and the
## map's parcels, blending into the colour of the terrain material `ground` (TASK-249). None on a
## quality without "gpu_crops".
func build_crops(seed_value: int, parcels: ParcelMap, ground: ShaderMaterial = null) -> void:
	if not _active or not _shrubs_on or not _quality.get("gpu_crops", false):
		return
	if crops.setup(shrubs, seed_value, parcels, _quality, ground):
		if crops.chunk_layer() != null:
			chunks.register(crops.chunk_layer())
		_crops_on = true


## The viewport (`size` pixels) of `camera` over the ground under it (set_camera's gap): the full
## trees reach as far as the top of the picture, so they hand over to the impostors at the edge of
## the screen or beyond.
func set_view(camera: Camera3D, size: Vector2) -> void:
	if _active:
		var aspect := size.x / maxf(size.y, 1.0)
		var ground := camera_position.y - _gap
		var view_distance := far_view_distance_of(
			camera.global_transform, camera.fov, aspect, ground
		)
		forest.set_full_range(view_distance)
		lines.sync_cap()
		areas.sync_cap()
		if _grass_on:
			grass.set_view_distance(view_distance)
		var moved := camera.global_transform != _view_transform
		_view_transform = camera.global_transform
		_view_planes = ScatterCull.planes_of(camera)
		moved = moved or mirror_rise != _mirror_rise_used
		_mirror_rise_used = mirror_rise
		_tree_planes = (
			ScatterCull.with_mirror(_view_planes, mirror_rise)
			if mirror_rise > 0.0
			else _view_planes
		)
		_view_frames += 1
		if moved or _view_frames >= COMPACTED_REFRESH_FRAMES:
			_update_compacted()


## The compute passes of the compacted layers (TASK-236) for the camera and frustum of this frame.
func _update_compacted() -> void:
	_view_frames = 0
	if camera_position == Vector3.INF:
		return
	forest.update_full(camera_position, _tree_planes, _toward_sun)
	lines.update(camera_position, _tree_planes, _toward_sun)
	areas.update(camera_position, _tree_planes, _toward_sun)
	places.update(camera_position, _view_planes, _toward_sun)
	if _shrubs_on:
		shrubs.update_compacted(camera_position, _view_planes, _toward_sun)
	if _grass_on:
		grass.update_compacted(camera_position, _view_planes, _toward_sun)
	if _crops_on:
		crops.update_compacted(camera_position, _view_planes, _toward_sun)


## The distance from a camera (`transform`, vertical `fov` in degrees, `aspect` = width / height) to
## the ground plane at height `ground` along the farthest of the rays through the top corners and
## the top middle of the viewport, with a tenth of margin; INF when one of them does not reach the
## ground (the view sees the horizon).
static func far_view_distance_of(
	transform: Transform3D, fov: float, aspect: float, ground: float
) -> float:
	var half := tan(deg_to_rad(fov) * 0.5)
	var result := 0.0
	for x in [-1.0, 0.0, 1.0]:
		var ray := (transform.basis * Vector3(x * half * aspect, half, -1.0)).normalized()
		if ray.y > -0.02:
			return INF
		result = maxf(result, (ground - transform.origin.y) / ray.y)
	return result * 1.1


## The camera is at `position`, `gap` above the ground under it.
func set_camera(position: Vector3, gap: float) -> void:
	camera_position = position
	_gap = gap
	if not _active:
		return
	chunks.update(Vector2(position.x, position.z))
	var ranges := forest.max_ranges()
	_switch_full_trees(gap, ranges.x)
	places.set_active(_hysteresis(TownPlacesField.LAYER, gap, places.reach()), position)
	if _grass_on:
		if grass.core_compacted():
			grass.set_core_active(_hysteresis(GpuGrassField.LAYER, gap, grass.ring()))
		else:
			_switch(chunks, GpuGrassField.LAYER, gap, grass.ring())
		if grass.compacted():
			grass.set_far_active(_hysteresis(GpuGrassField.FAR_LAYER, gap, grass.far_ring()))
		elif grass.far_layer() != null:
			_switch(chunks, GpuGrassField.FAR_LAYER, gap, grass.far_ring())
		for layer in grass.reed_layers:
			_switch(chunks, layer.id, gap, MapScale.to_units(layer.reach_m))
	if _crops_on:
		if crops.compacted():
			crops.set_active(_hysteresis(CropPlantField.LAYER, gap, crops.ring()))
		else:
			_switch(chunks, CropPlantField.LAYER, gap, crops.ring())
		if crops.far != null:
			crops.far.set_active(_hysteresis(CropFarBand.LAYER, gap, crops.far.ring()))
	if _shrubs_on:
		var shrub_ranges := shrubs.ranges_m()
		var near_reach := MapScale.to_units(shrub_ranges.x)
		var far_reach := MapScale.to_units(shrub_ranges.y)
		if shrubs.compacted():
			shrubs.set_compacted_active(
				_hysteresis(ShrubField.NEAR_LAYER, gap, near_reach),
				_hysteresis(ShrubField.IMPOSTOR_LAYER, gap, far_reach)
			)
		else:
			_switch(chunks, ShrubField.NEAR_LAYER, gap, near_reach)
			_switch(chunks, ShrubField.IMPOSTOR_LAYER, gap, far_reach)
	# The impostors stay built at any height: they cost nothing drawn beyond their range
	# (visibility range).
	forest.update(position)


func process() -> void:
	chunks.process()
	_update_near()
	forest.flush_coverage()


## Builds every camera-centred chunk now (loading screen, tests, screenshots).
func finish() -> void:
	if camera_position == Vector3.INF:
		return
	chunks.finish_all()
	forest.update(camera_position)
	_update_near()
	_update_compacted()


## The near-height window follows the camera target (once a frame; a no-op when nothing changed).
func _update_near() -> void:
	if _near_heights != null and _main.has_target():
		_near_heights.update(_main.target())


func is_settled() -> bool:
	return camera_position == Vector3.INF or chunks.is_settled()


## The warm-up is over: frees the full trees', the area trees', the shrubs' and the reeds'
## warm-up nodes (their pipelines compiled behind the loading screen, TASK-275k, TASK-240b).
## Called by _on_frame_drawn after WARM_UP_FRAMES drawn frames, whoever built the map, or earlier
## by MapView.end_warm_up (the battle's loading screen is done).
func end_warm_up() -> void:
	if RenderingServer.frame_post_draw.is_connected(_on_frame_drawn):
		RenderingServer.frame_post_draw.disconnect(_on_frame_drawn)
	_warm_frames_left = 0
	var full := forest.full_trees_field()
	if full != null:
		full.end_warm_up()
	areas.end_warm_up()
	places.end_warm_up()
	shrubs.end_warm_up()
	grass.end_warm_up()


## Starts counting the drawn frames of the warm-up (build_forest, after the warm-up nodes exist).
func _start_warm_up() -> void:
	_warm_frames_left = WARM_UP_FRAMES
	if not RenderingServer.frame_post_draw.is_connected(_on_frame_drawn):
		RenderingServer.frame_post_draw.connect(_on_frame_drawn)


## RenderingServer.frame_post_draw (drawn frames count even where the scene does not process,
## e.g. screenshot runs): ends the warm-up after WARM_UP_FRAMES.
func _on_frame_drawn() -> void:
	_warm_frames_left -= 1
	if _warm_frames_left <= 0:
		end_warm_up()


## The damage field (TASK-238) the layers read: the spatial shaders through its globals, the
## compute passes (compacted shrubs, full trees) through their blocks and a texture binding, the
## CPU references (the forest's full trees, the near heights) through its reference. Set before
## the layers are built (MapView.build); null: no damage.
func set_damage(field: DamageField) -> void:
	damage = field
	forest.damage = field
	shrubs.damage = field
	lines.damage = field
	areas.damage = field
	places.damage = field
	if _near_heights != null:
		_near_heights.damage = field


## The GPU full trees (no chunk layer) run only while the camera is low enough to see trees within
## their range (the same hysteresis as the chunk layers).
func _switch_full_trees(gap: float, reach: float) -> void:
	var on: bool = _on.get(ForestField.FULL_TREES, true)
	on = gap < reach * (LAYER_OFF if on else LAYER_ON)
	_on[ForestField.FULL_TREES] = on
	forest.set_full_active(on)


func _switch(manager: ChunkManager, id: StringName, gap: float, reach: float) -> void:
	manager.set_enabled(id, _hysteresis(id, gap, reach))


## Whether layer `id` is on for a camera `gap` above the ground (with hysteresis), remembered.
func _hysteresis(id: StringName, gap: float, reach: float) -> bool:
	var on: bool = _on.get(id, true)
	on = gap < reach * (LAYER_OFF if on else LAYER_ON)
	_on[id] = on
	return on
