class_name FoliageChunks
extends RefCounted
## The planted scenery of a MapView as two chunk layers (TASK-072b): "scatter" – bushes and rocks
## (ScatterChunks nodes under "Bushes", "Rocks", "BackdropBushes", "BackdropRocks") – and "trees"
## (TreeField chunks: trees, young trees, edge shrubs, ground cover, meadow scrub). A chunk's
## content is the ScatterPlanner plan of the map (plus hedgerows) and of the virtual tile ring
## around it (the backdrop: nearest map terrain, BACKDROP_SCATTER_DENSITY, within
## BACKDROP_SCATTER_REACH of the playable mesh) restricted to the chunk – the same items an eager
## plan of the whole map has there, whatever the build order. Both layers read one cached plan per
## chunk (planned once, on a worker thread). Burnt ground (BurntGround) is remembered and applied
## to chunks built later.

const SCATTER_NODES: Array[String] = ["Bushes", "Rocks", "BackdropBushes", "BackdropRocks"]
const LAYER_COUNT := 2
## How long a layer waits for the other layer's plan of a chunk before planning it itself.
const SOURCE_WAIT_MS := 60000
## The ScatterPlanner plan keys of the shrub sources the GPU shrubs replace (gpu_shrubs).
const SHRUB_KEYS: Array[String] = ["bushes", "edge_shrubs", "meadow_scrub"]

## Real scale (TASK-135): Callable(x, z) -> the drawn near surface height the map trees stand on
## (unset: their planned height).
var ground := Callable()
## Real tree features (TASK-199b, TreeFeatureSet, BattleCover.tree_features_for_battle): the OSM
## trees of the map, or null; the rule fill of TreeFeatures needs none. Set before the first plan.
var tree_features: TreeFeatureSet
## The GPU-placed shrubs draw every shrub (TASK-217a, ShrubField; the `true` preset): the CPU
## shrub sources plan none – ScatterChunks' bushes, the forest-edge shrubs and open-ground
## thickets of ScatterPlanner, the hedge shrubs (plan_hedges) and the riparian shrubs
## (RiparianPlanner); their trees stay. On under `true` (MapView builds the ShrubField there).
var gpu_shrubs := VisualScale.is_true_size()
## The GPU tree lines draw the tree rows (TASK-253b, TreeLineField; the `true` preset): the OSM
## tree rows and roadside lines of TreeFeatures and the trees of the real parcels' hedge balks
## (ScatterPlanner.plan_hedges) are not planned here. On under `true` (MapView builds the lines).
var gpu_tree_lines := VisualScale.is_true_size()

var _grid: HexGrid
var _surface: TerrainSurface
var _parcels: ParcelMap
var _seed := 0
## Playable mesh rectangle (backdrop thinning) and the playable tiles' bounds (TreeField).
var _inner := Rect2()
var _playable := Rect2()
var _trees: TreeField
## Virtual backdrop tiles and the ground they stand on (null: no backdrop scatter).
var _ring: HexGrid
var _ring_surface: TerrainSurface
## The land-cover look (TASK-108g), or null: the scatter follows the hex types.
var _look: CoverLook
var _parents: Dictionary = {}
var _crown_material: StandardMaterial3D
var _rock_material: StandardMaterial3D
var _mutex := Mutex.new()
## Vector2i chunk -> {"plan": {map, backdrop}, "taken": {layer: true}}.
var _cache: Dictionary = {}
## Vector2i chunks whose plan a job is computing right now.
var _planning: Dictionary = {}
## Vector2i chunk -> Array[MultiMeshInstance3D] of the scatter layer.
var _scatter_nodes: Dictionary = {}
## Burnt circles: Vector3(x, radius, z).
var _burns: Array[Vector3] = []


func _init(
	grid: HexGrid,
	surface: TerrainSurface,
	parcels: ParcelMap,
	seed_value: int,
	inner: Rect2,
	playable: Rect2,
	trees: TreeField,
	ring: HexGrid = null,
	ring_surface: TerrainSurface = null,
	look: CoverLook = null
) -> void:
	_grid = grid
	_look = look
	_surface = surface
	_parcels = parcels
	_seed = seed_value
	_inner = inner
	_playable = playable
	_trees = trees
	_ring = ring
	_ring_surface = ring_surface
	for node_name in SCATTER_NODES:
		var parent := Node3D.new()
		parent.name = node_name
		_parents[node_name] = parent
	_crown_material = _scatter_material(Color.WHITE, 0.92, true)
	# The rock mesh has no vertex colours (white); the instance colour tints it.
	_rock_material = _scatter_material(Color.WHITE, 0.95, true)


## The parent nodes (added to the map view by the caller; backdrop ones only with a ring).
func parents() -> Array[Node3D]:
	var result: Array[Node3D] = []
	for node_name in SCATTER_NODES:
		if _ring != null or not node_name.begins_with("Backdrop"):
			result.append(_parents[node_name])
	return result


## Where foliage can stand: the playable mesh and the backdrop scatter reach around it.
func area() -> Rect2:
	return _inner.grow(MapView.BACKDROP_SCATTER_REACH if _ring != null else 0.0)


func scatter_layer() -> ChunkLayer:
	var result := ChunkLayer.new(
		&"scatter", TreeField.CHUNK_SIZE, area(), build_scatter, free_scatter, plan_scatter
	)
	result.prepare = prepare
	return result


func tree_layer() -> ChunkLayer:
	var result := ChunkLayer.new(
		&"trees", TreeField.CHUNK_SIZE, area(), build_trees, free_trees, plan_trees
	)
	result.prepare = prepare
	return result


## Main thread, before plans run on the worker threads: fills the lazy caches they read.
func prepare() -> void:
	_surface.prime()
	TreeField.prime_sizes()
	FeatureRibbonPlanner.is_clear(_grid, 0.0, 0.0)


## Remembers a burnt circle and burns the built chunks it touches (BurntGround).
func burn(center: Vector2, radius: float) -> void:
	_burns.append(Vector3(center.x, radius, center.y))
	var nodes: Array = []
	for list: Array in _scatter_nodes.values():
		nodes.append_array(list)
	nodes.append_array(_trees.get_children())
	BurntGround.burn_instances(nodes, center, radius)


## The map and backdrop plan of `chunk` for layer `consumer`, planned once for both layers.
func source(chunk: Vector2i, consumer: StringName) -> Dictionary:
	# One job computes a chunk's plan; the other layer's job for it waits for the result instead
	# of planning the same chunk again (TASK-222: both layers' jobs start together, so nearly
	# every chunk used to be planned twice).
	var plan: Dictionary
	var mine := false
	_mutex.lock()
	var entry: Variant = _cache.get(chunk)
	if entry == null and not _planning.has(chunk):
		_planning[chunk] = true
		mine = true
	_mutex.unlock()
	if mine:
		plan = _plan_source(chunk)
		_mutex.lock()
		_cache[chunk] = {"plan": plan, "taken": {}}
		_planning.erase(chunk)
		_mutex.unlock()
	else:
		var deadline := Time.get_ticks_msec() + SOURCE_WAIT_MS
		while entry == null:
			OS.delay_usec(500)
			_mutex.lock()
			entry = _cache.get(chunk)
			var owner_gone := not _planning.has(chunk)
			_mutex.unlock()
			if entry == null and (owner_gone or Time.get_ticks_msec() > deadline):
				# The owner never stored a plan (it failed) or takes too long: plan it here.
				plan = _plan_source(chunk)
				_mutex.lock()
				if not _cache.has(chunk):
					_cache[chunk] = {"plan": plan, "taken": {}}
				entry = _cache[chunk]
				_mutex.unlock()
	_mutex.lock()
	var stored: Dictionary = _cache[chunk]
	(stored["taken"] as Dictionary)[consumer] = true
	plan = stored["plan"]
	if (stored["taken"] as Dictionary).size() >= LAYER_COUNT:
		_cache.erase(chunk)
	_mutex.unlock()
	return plan


func _plan_source(chunk: Vector2i) -> Dictionary:
	var rect := Rect2(Vector2(chunk) * TreeField.CHUNK_SIZE, Vector2.ONE * TreeField.CHUNK_SIZE)
	var map := ScatterPlanner.plan_rect(_grid, _surface, _seed, rect, _parcels, _look)
	if gpu_shrubs:
		_drop_shrubs(map)
	var hedges := ScatterPlanner.plan_hedges(_grid, _surface, _parcels, rect, not gpu_tree_lines)
	(map["trees"] as Array).append_array(hedges["trees"])
	# Riparian belt of shrubs and alders along rivers (empty on maps without rivers).
	var riparian := RiparianPlanner.plan(_grid, _surface, _parcels, rect, _look)
	(map["trees"] as Array).append_array(riparian["trees"])
	if not gpu_shrubs:
		(map["edge_shrubs"] as Array).append_array(hedges["edge_shrubs"])
		(map["edge_shrubs"] as Array).append_array(riparian["edge_shrubs"])
	# Real tree features (TASK-199b; true preset only, the list is empty otherwise).
	(map["trees"] as Array).append_array(
		TreeFeatures.plan(
			_grid, _surface, _seed, rect, _parcels, _look, tree_features, not gpu_tree_lines
		)
	)
	var backdrop := {}
	for key: String in ScatterPlanner.PLAN_KEYS:
		backdrop[key] = []
	if _ring != null and not _inner.encloses(rect):
		backdrop = ScatterPlanner.plan_rect(_ring, _ring_surface, _seed, rect, _parcels, _look)
		# Far away: the ground cover is not worth its triangles.
		backdrop["ground_cover"] = []
		# Deterministic per-position thinning (no spatial pattern from the plan order).
		for key: String in ScatterPlanner.PLAN_KEYS:
			var kept: Array = []
			for item: Dictionary in backdrop[key]:
				var p: Vector3 = item["position"]
				var q := Vector2(p.x, p.z)
				if (
					(
						q.distance_to(q.clamp(_inner.position, _inner.end))
						<= MapView.BACKDROP_SCATTER_REACH
					)
					and (
						TerrainNoise.hash(p.x * 7.13, p.z * 5.71, MapView.BACKDROP_THIN_SEED)
						< MapView.BACKDROP_SCATTER_DENSITY
					)
				):
					kept.append(item)
			backdrop[key] = kept
	if gpu_shrubs:
		_drop_shrubs(backdrop)
	return {"map": map, "backdrop": backdrop}


## Empties the shrub lists of a ScatterPlanner plan (the GPU shrubs stand there instead).
static func _drop_shrubs(plan: Dictionary) -> void:
	for key: String in SHRUB_KEYS:
		if plan.has(key):
			plan[key] = []


## Bush and rock instances of `chunk` per node name: {name: [Array[Transform3D], colours]}.
func plan_scatter(chunk: Vector2i) -> Dictionary:
	var plan := source(chunk, &"scatter")
	var result := {}
	for prefix: String in ["", "Backdrop"]:
		var part: Dictionary = plan["backdrop" if prefix == "Backdrop" else "map"]
		var bushes: Array = part["bushes"]
		result[prefix + "Bushes"] = [
			_tree_transforms(bushes, VisualScale.bush_scale()),
			_tree_colors(bushes, MapView.BUSH_COLOR_A, MapView.BUSH_COLOR_B)
		]
		var rock_transforms: Array[Transform3D] = []
		var rock_colors := PackedColorArray()
		for r: Dictionary in part["rocks"]:
			var s: float = r["scale"] * VisualScale.rock_scale()
			var basis := (
				Basis.from_euler(r["rotation"], EULER_ORDER_XYZ)
				* Basis.from_scale(Vector3(s, 0.7 * s, s))
			)
			rock_transforms.append(Transform3D(basis, r["position"]))
			rock_colors.append(
				MapView.ROCK_COLOR_A.lerp(
					MapView.ROCK_COLOR_B, fposmod(s * MapView.ROCK_SHADE_FREQ, 1.0)
				)
			)
		result[prefix + "Rocks"] = [rock_transforms, rock_colors]
	return result


func build_scatter(chunk: Vector2i, plan: Dictionary) -> void:
	free_scatter(chunk)
	var nodes: Array[MultiMeshInstance3D] = []
	for node_name: String in plan:
		if not _parents.has(node_name):
			continue
		var entry: Array = plan[node_name]
		var bushes := node_name.ends_with("Bushes")
		var built := ScatterChunks.build_chunk(
			node_name,
			FoliageMeshes.bush() if bushes else FoliageMeshes.rock(),
			_crown_material if bushes else _rock_material,
			entry[0],
			entry[1],
			chunk,
			FoliageMeshes.bush_far() if bushes else null
		)
		for node in built:
			(_parents[node_name] as Node3D).add_child(node)
		nodes.append_array(built)
	_scatter_nodes[chunk] = nodes
	_apply_burns(nodes)


func free_scatter(chunk: Vector2i) -> void:
	for node: MultiMeshInstance3D in _scatter_nodes.get(chunk, []):
		node.get_parent().remove_child(node)
		node.queue_free()
	_scatter_nodes.erase(chunk)


## The TreeField plan of `chunk` (map trees with the open-ground thickets, backdrop trees).
func plan_trees(chunk: Vector2i) -> Dictionary:
	var plan := source(chunk, &"trees")
	var lists: Array = []
	for part_name: String in ["map", "backdrop"]:
		var part: Dictionary = plan[part_name]
		var trees: Array = []
		for key: String in ["trees", "young_trees", "edge_shrubs", "ground_cover"]:
			trees.append_array(part[key])
		# Thickets on open ground (TASK-070) belong to the playable map only.
		if part_name == "map":
			trees.append_array(part["meadow_scrub"])
		lists.append(trees)
	return TreeField.plan_chunk(chunk, lists[0], lists[1], _playable, ground, is_forest)


## Whether `position` lies on a forest tile of the map, or on the forest cover with a land-cover
## raster (its trees' impostors end at the canopy shell, TASK-135). Pure.
func is_forest(position: Vector3) -> bool:
	if _look != null:
		return _look.is_forest(position.x, position.z)
	var coord := Hex.from_world(position, TerrainField.HEX_SIZE)
	return _grid.has_tile(coord) and _grid.get_terrain(coord) == Terrain.Type.FOREST


func build_trees(chunk: Vector2i, plan: Dictionary) -> void:
	_trees.build_chunk(chunk, plan)
	_apply_burns(_trees.chunk_nodes(chunk))


func free_trees(chunk: Vector2i) -> void:
	_trees.free_chunk(chunk)


## Scatter nodes of the built chunks (statistics, tests).
func scatter_nodes() -> Array[MultiMeshInstance3D]:
	var result: Array[MultiMeshInstance3D] = []
	for list: Array in _scatter_nodes.values():
		result.append_array(list)
	return result


func _apply_burns(nodes: Array) -> void:
	for burn_circle in _burns:
		BurntGround.burn_instances(nodes, Vector2(burn_circle.x, burn_circle.z), burn_circle.y)


## Bush transforms (trees: TreeField.tree_transform): the meshes are built with their base at
## y = 0 and sit on the planted position. `size_multiplier` (VisualScale) scales the instance
## about its base, so the planned positions stay the same.
static func _tree_transforms(trees: Array, size_multiplier: float = 1.0) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for tree: Dictionary in trees:
		var s: float = tree["scale"] * size_multiplier
		var h: float = tree["height_scale"] * size_multiplier
		var basis := Basis(Vector3.UP, tree["yaw"]) * Basis.from_scale(Vector3(s, h, s))
		result.append(Transform3D(basis, tree["position"]))
	return result


static func _tree_colors(trees: Array, a: Color, b: Color) -> PackedColorArray:
	var colors := PackedColorArray()
	for tree: Dictionary in trees:
		colors.append(a.lerp(b, tree["k"]))
	return colors


static func _scatter_material(
	color: Color, roughness: float, use_vertex_color: bool
) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = 0.0
	material.vertex_color_use_as_albedo = use_vertex_color
	return material
