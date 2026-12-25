class_name RoadFurnitureField
extends Node3D
## The road furniture of the real scale (TASK-218a, ADR 0042): a ChunkLayer ("furniture")
## whose chunk plan (worker thread) is RoadFurniturePlanner's stretches of the roads in the
## chunk, packed per kind into a small float texture (RoadFurnitureTexture), and whose chunk is
## one MultiMeshInstance3D per kind with identity instances and no data - road_furniture.gdshader
## derives every item from its index. Roads are ribbons, so the layer scales with road length,
## not map area; per chunk and kind one draw, no shadows, a visibility range per kind (rules).
## Only built for a map with real roads (`active`): otherwise nothing
## exists, the ribbon looks as before.

const LAYER := &"furniture"
## Half size (world units) of a warm-up node's bounds: bigger than any map.
const WARM_UP_BOUNDS := 10000.0
## Material (metallic, roughness) per kind; kinds not listed use DEFAULT_SURFACE.
const SURFACE := {
	RoadFurnitureRules.Kind.GUARDRAIL: Vector2(0.5, 0.45),
	RoadFurnitureRules.Kind.LIGHT: Vector2(0.5, 0.45),
	RoadFurnitureRules.Kind.SIGN: Vector2(0.0, 0.35),
	RoadFurnitureRules.Kind.ZEBRA: Vector2(0.0, 0.9),
	RoadFurnitureRules.Kind.LANTERN: Vector2(0.4, 0.5),
}
const DEFAULT_SURFACE := Vector2(0.0, 0.8)
const SHADER := preload("res://assets/shaders/road_furniture.gdshader")
## Chunk side in world units (a quarter of a tree chunk; ~290 m at the 250 m hex scale).
const CHUNK_UNITS := 2.0
## Kinds that follow the slope of the road.
const PITCHED: Array[int] = [
	RoadFurnitureRules.Kind.GUARDRAIL,
	RoadFurnitureRules.Kind.MEDIAN,
	RoadFurnitureRules.Kind.SCREEN,
	RoadFurnitureRules.Kind.ZEBRA,
]

var rules: RoadFurnitureRules
## The earth under the raised roads (TASK-301; null: none), set before `setup`.
var earthworks: RoadEarthworks
## Whether the town's small things are drawn (quality; LOW draws shelters and lamps only).
var small_things := true
## The town's furniture (TASK-274d; null: none), set once, whole (`set_town`).
var town: TownFurniture

var _planner: RoadFurniturePlanner
var _mpu := 1.0
var _area := Rect2()
var _ground := Callable()
var _meshes: Array[ArrayMesh] = []
var _materials: Array[ShaderMaterial] = []
## Vector2i chunk -> Array[MultiMeshInstance3D].
var _nodes := {}
## Vector2i chunk -> PackedInt32Array items per kind.
var _live_counts := {}
var _atlas: ImageTexture
var _threads := true
var _warm_ups: Array[MultiMeshInstance3D] = []


## Whether `grid` gets road furniture: real road polylines.
static func active(grid: HexGrid) -> bool:
	return RoadRibbons.active(grid)


## Builds the layer for `grid`. `ground` = Callable(x, z world units) -> float (thread-safe, the
## drawn ground: the items' heights), `coarse` the same for the planner's slope test (the
## lattice: cheaper, and a steep slope is a feature of the lattice's scale), `cover` the land
## cover (settlement), `water` the water terrain (null: none), `bridges` the bridge sites (null:
## none; TASK-275h: a plan asks the lookup for the sites near its chunk, pure and cached, so the
## whole-cut list is never needed). Returns false when there is nothing to draw (no rules, no
## roads).
func setup(
	grid: HexGrid,
	area: Rect2,
	ground: Callable,
	coarse: Callable,
	cover: LandCover,
	water: WaterTerrain,
	bridges: BridgeSiteLookup,
	seed_value: int
) -> bool:
	clear()
	rules = RoadFurnitureRules.load_default()
	if rules == null or not active(grid):
		return false
	_mpu = MapScale.metres_per_unit
	_area = area
	_ground = func(p: Vector2) -> float: return ground.call(p.x, p.y)
	var mpu := _mpu
	var vertical := water.vertical.x if water != null else 1.0 / mpu
	var world := {
		"height":
		func(p: Vector2) -> float: return float(coarse.call(p.x / mpu, p.y / mpu)) / vertical,
		"built_up": func(p: Vector2) -> bool: return _is_urban(cover, p),
		"water": func(p: Vector2) -> bool: return _is_water(water, p),
	}
	var runs := RoadFurnitureRuns.runs_of(grid)
	if earthworks != null:
		for run in earthworks.runs():
			runs[run]["decks"] = earthworks.deck_spans(run)
	_planner = RoadFurniturePlanner.new(rules, runs, world, seed_value)
	_planner.earthworks = earthworks
	if bridges != null:
		_planner.bridge_source = func(area_m: Rect2) -> Array[Dictionary]:
			return metre_sites(bridges.sites_near(Rect2(area_m.position / mpu, area_m.size / mpu)))
	_atlas = RoadSignAtlas.texture()
	_make_kinds()
	return true


## Bridge sites in world units as the planner takes them: {position (metres), span_m}.
static func metre_sites(sites: Array[Dictionary]) -> Array[Dictionary]:
	var mpu := MapScale.metres_per_unit
	var result: Array[Dictionary] = []
	for site in sites:
		result.append({"position": (site["position"] as Vector2) * mpu, "span_m": site["span_m"]})
	return result


## One collapsed instance per kind (slice_count 0), always in view, so the shader's pipeline
## compiles while the battle loads (behind the loading screen), not when the first chunk with
## that kind appears.
func _add_warm_up(kind: int, material: ShaderMaterial) -> void:
	var warm := material.duplicate() as ShaderMaterial
	var image := Image.create(1, 1, false, Image.FORMAT_RGBAF)
	warm.set_shader_parameter(&"data", ImageTexture.create_from_image(image))
	warm.set_shader_parameter(&"slice_count", 0)
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = _meshes[kind]
	multi.instance_count = 1
	multi.set_instance_transform(0, Transform3D.IDENTITY)
	var node := MultiMeshInstance3D.new()
	node.name = "WarmUp_%s" % RoadFurnitureRules.KIND_NAMES[kind]
	node.multimesh = multi
	node.material_override = warm
	node.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_warm_ups.append(node)


func _is_urban(cover: LandCover, p: Vector2) -> bool:
	return cover != null and cover.class_at(p.x / _mpu, p.y / _mpu) == LandCover.Kind.URBAN


func _is_water(water: WaterTerrain, p: Vector2) -> bool:
	return water != null and not is_nan(water.water_level_at(p.x / _mpu, p.y / _mpu))


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, plan_chunk)
	var reach := 0.0
	for kind in RoadFurnitureRules.KIND_COUNT:
		reach = maxf(reach, rules.visibility_for(kind))
	layer.reach_m = reach
	layer.extra_stats = stats
	return layer


## Items per kind of the chunks that are built now (`stats()` of ChunkManager adds it).
func stats() -> Dictionary:
	var total := PackedInt32Array()
	total.resize(RoadFurnitureRules.KIND_COUNT)
	var nodes := 0
	for chunk: Vector2i in _live_counts:
		var counts: PackedInt32Array = _live_counts[chunk]
		for k in total.size():
			total[k] += counts[k]
		nodes += (_nodes.get(chunk, []) as Array).size()
	var result := {"draws": nodes}
	for k in total.size():
		result[RoadFurnitureRules.KIND_NAMES[k]] = total[k]
	return result


func _make_kinds() -> void:
	_meshes.clear()
	_materials.clear()
	for kind in RoadFurnitureRules.KIND_COUNT:
		_meshes.append(RoadFurnitureMeshes.mesh_of(kind, rules))
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.set_shader_parameter(&"sign_atlas", _atlas)
		m.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
		m.set_shader_parameter(&"seed_value", _planner.seed_value())
		m.set_shader_parameter(&"salt", RoadFurnitureItems.salt_of(rules, kind))
		m.set_shader_parameter(&"pitch", 1.0 if kind in PITCHED else 0.0)
		m.set_shader_parameter(&"across_scaled", kind == RoadFurnitureRules.Kind.ZEBRA)
		m.set_shader_parameter(&"is_sign", kind == RoadFurnitureRules.Kind.SIGN)
		var is_set := (
			kind == RoadFurnitureRules.Kind.STREET_SET or kind == RoadFurnitureRules.Kind.YARD
		)
		m.set_shader_parameter(&"is_set", is_set)
		var surface: Vector2 = SURFACE.get(kind, DEFAULT_SURFACE)
		m.set_shader_parameter(&"metallic_value", surface.x)
		m.set_shader_parameter(&"roughness_value", surface.y)
		_materials.append(m)
		_add_warm_up(kind, m)


## Worker thread: the stretches of the chunk, packed per kind. Returns {} when the chunk has none.
func plan_chunk(chunk: Vector2i) -> Variant:
	var rect := Rect2(Vector2(chunk) * CHUNK_UNITS * _mpu, Vector2.ONE * CHUNK_UNITS * _mpu)
	var made := town
	var slices: Array[Dictionary]
	if made == null:
		slices = _planner.plan_rect(rect)
	else:
		slices = made.apply(_planner, rect)
		if not small_things:
			slices = slices.filter(
				func(slice: Dictionary) -> bool:
					return slice["kind"] not in TownFurniture.SMALL_KINDS
			)
	if slices.is_empty():
		return {}
	var packs := []
	for kind in RoadFurnitureRules.KIND_COUNT:
		packs.append(RoadFurnitureTexture.pack(slices, kind, rules, _mpu, _ground, earthworks))
	return {"packs": packs, "counts": RoadFurniturePlanner.counts(slices)}


## Adds the town's furniture to every chunk planned from now on. Main thread.
func set_town(made: TownFurniture) -> void:
	town = made


## Every town item of `rect` (metres; TownFurniture.items_in), {} list without towns. Any thread.
func items_in(rect: Rect2) -> Array[Dictionary]:
	if town == null:
		return []
	return town.items_in(_planner, rect)


func build_chunk(chunk: Vector2i, plan: Variant) -> void:
	free_chunk(chunk)
	var data: Dictionary = plan if plan is Dictionary else {}
	if data.is_empty():
		return
	var made: Array[MultiMeshInstance3D] = []
	for kind in RoadFurnitureRules.KIND_COUNT:
		var packed: Dictionary = data["packs"][kind]
		if int(packed["instances"]) == 0:
			continue
		var multi := GpuVegetationLayer.identity_multimesh(_meshes[kind], packed["instances"])
		var material: ShaderMaterial = _materials[kind].duplicate()
		material.set_shader_parameter(
			&"data", ImageTexture.create_from_image(RoadFurnitureTexture.image_of(packed))
		)
		material.set_shader_parameter(&"slice_count", packed["slices"])
		var node := MultiMeshInstance3D.new()
		node.name = "%s_%d_%d" % [RoadFurnitureRules.KIND_NAMES[kind], chunk.x, chunk.y]
		node.multimesh = multi
		node.material_override = material
		node.custom_aabb = packed["bounds"]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = rules.visibility_for(kind)
		add_child(node)
		made.append(node)
	if not made.is_empty():
		_nodes[chunk] = made
		_live_counts[chunk] = data["counts"]


func free_chunk(chunk: Vector2i) -> void:
	for node: MultiMeshInstance3D in _nodes.get(chunk, []):
		remove_child(node)
		node.queue_free()
	_nodes.erase(chunk)
	_live_counts.erase(chunk)


func clear() -> void:
	for node in _warm_ups:
		remove_child(node)
		node.queue_free()
	_warm_ups.clear()
	town = null
	for chunk: Vector2i in _nodes.keys():
		free_chunk(chunk)
	_planner = null


## The planner (tests).
func planner() -> RoadFurniturePlanner:
	return _planner
