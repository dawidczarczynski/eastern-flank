class_name Railways
extends Node3D
## Draws the railways (TASK-219b) as a ChunkLayer "railways" next to the road ribbons: per chunk
## with rail at most three nodes, `Tracks_<x>_<z>` (the ribbon with ballast, sleepers and rails and
## the cutting slopes, rail.gdshader), `RailBridges_<x>_<z>` (decks and portals) and
## `RailBanks_<x>_<z>` (embankments, both with RoadStructures' materials). RailwayPlanner plans a
## chunk on a worker; the main thread only adds the nodes. A chunk built in play fades in like the
## road ribbons.

const LAYER := &"railways"
const CHUNK_UNITS := 8.0
const FADE_SECONDS := 0.6
## Metres of track planned in one worker job (a few milliseconds).
const PART_LENGTH_M := 400.0
## Under the road ribbons (0): a road at a level crossing is drawn over the rails.
const RENDER_PRIORITY := -1
const SHADER := preload("res://assets/shaders/rail.gdshader")
const BANK_SHADER := preload("res://assets/shaders/rail_bank.gdshader")
## What macro_ground.gdshaderinc needs of the terrain material besides the baked texture.
const GROUND_PARAMETERS: Array[StringName] = [
	&"satellite_on",
	&"satellite_map",
	&"satellite_rect",
	&"satellite_edge",
	&"satellite_near_tint",
	&"satellite_blend",
	&"satellite_gain",
	&"satellite_saturation",
	&"grass_tone_on",
	&"grass_tone_ramp",
	&"grass_tone_colour",
	&"grass_tone_mix",
	&"parcel_satellite_hue",
]

var _planner: RailwayPlanner
var _solving: WorkerJob
var _colour := Callable()
var _material: ShaderMaterial
var _bank_material: ShaderMaterial
var _shadows := true
var _area := Rect2()
var _origin := Vector2.ZERO
var _manager: ChunkManager
## Vector2i chunk -> Array[MeshInstance3D].
var _nodes := {}
## MeshInstance3D -> fade 0..1 while it fades in.
var _fading := {}


## The planner of the railways of `grid`, null without one. `drape`: Callable(points
## PackedVector2Array world units) -> PackedVector3Array, the exact ground (thread-safe); `water`
## as RailwayPlanner; `roads`: the index of the real roads (null: none); `buildings`: what the
## slopes give way to (null: nothing). Main thread.
static func planner_of(
	grid: HexGrid,
	drape: Callable,
	water: WaterTerrain,
	roads: RoadRibbonChunks,
	buildings: BuildingFootprints = null
) -> RailwayPlanner:
	if grid == null or not grid.has_rail():
		return null
	var near := roads.runs_in if roads != null else Callable()
	var rises := Callable()
	if roads != null:
		rises = func(run: int) -> bool: return not roads.is_river_bridge(run)
	var made := RailwayPlanner.new(grid, metres_ground(drape), water, near, rises)
	made.buildings = buildings
	return null if made.is_empty() else made


## False when the map has no railway (`railways` null). With `threads` the lines are placed on a
## worker from now on (`finish`). `ground`: the terrain material; `colour` as
## RoadRibbonField.ground_colour. Main thread.
func setup(
	railways: RailwayPlanner,
	ground: ShaderMaterial,
	colour: Callable,
	area: Rect2,
	manager: ChunkManager,
	shadows := true,
	threads := false
) -> bool:
	if railways == null:
		return false
	_planner = railways
	if threads:
		_solving = WorkerJob.start(func() -> bool: return _solved(railways), true, "Railways")
	RoadStructures.concrete_material()
	_material = material(_planner.styles, ground)
	_bank_material = bank_material(ground)
	_colour = colour
	_area = area
	_manager = manager
	_shadows = shadows
	return true


static func _solved(railways: RailwayPlanner) -> bool:
	railways.solve()
	return true


## Whether the lines are placed (`finish` would not wait).
func solved() -> bool:
	return _solving == null or _solving.done()


## Takes the worker job of `setup` over. Main thread.
func finish() -> void:
	if _solving != null:
		_solving.result()
		_solving = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _solving != null:
		_solving.discard()


## `drape` (world units) as a ground of metres in and out.
static func metres_ground(drape: Callable) -> Callable:
	var mpu := MapScale.metres_per_unit
	return func(points: PackedVector2Array) -> PackedFloat32Array:
		var units := PackedVector2Array()
		units.resize(points.size())
		for k in points.size():
			units[k] = points[k] / mpu
		var draped: PackedVector3Array = drape.call(units)
		var out := PackedFloat32Array()
		out.resize(draped.size())
		for k in draped.size():
			out[k] = draped[k].y * mpu
		return out


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(
		LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, Callable(), _origin
	)
	layer.parts = parts
	layer.plan_part = plan_part
	layer.assemble = assemble
	layer.extra_stats = func() -> Dictionary: return _planner.stats
	return layer


## The materials that take the colour of the baked ground (TerrainMacro.follow).
func ground_readers() -> Array[ShaderMaterial]:
	return [_material, _bank_material]


## The embankments' shader (rail_bank.gdshader) with the look values of the terrain material
## `ground` (null in tests); `shader`: the road's twin of it (RoadRibbonField).
static func bank_material(ground: ShaderMaterial, shader: Shader = BANK_SHADER) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = shader
	_set_earth(result, ground)
	return result


static func _set_earth(result: ShaderMaterial, ground: ShaderMaterial) -> void:
	result.set_shader_parameter(&"earth_albedo", RoadStructures.bank_material().albedo_texture)
	result.set_shader_parameter(&"earth_tile_m", RoadStructures.GRASS_TILE_M)
	var mean := RoadStructures.grass_mean()
	result.set_shader_parameter(&"earth_mean", Vector3(mean.r, mean.g, mean.b))
	result.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
	if ground == null:
		return
	for name in GROUND_PARAMETERS:
		result.set_shader_parameter(name, ground.get_shader_parameter(name))


func planner() -> RailwayPlanner:
	return _planner


## Worker jobs of `chunk`: a station's chunk is planned in 4, 16 or 64 squares.
func parts(chunk: Vector2i) -> int:
	var mpu := MapScale.metres_per_unit
	var length := _planner.length_in(
		Rect2((_origin + Vector2(chunk) * CHUNK_UNITS) * mpu, Vector2.ONE * CHUNK_UNITS * mpu)
	)
	if length <= PART_LENGTH_M:
		return 1
	if length <= 4.0 * PART_LENGTH_M:
		return 4
	return 16 if length <= 8.0 * PART_LENGTH_M else 64


## The arrays of part `part` of `count` of `chunk` (worker, RailwayPlanner.plan).
func plan_part(chunk: Vector2i, part: int, count: int) -> Dictionary:
	var side := roundi(sqrt(count))
	var size := CHUNK_UNITS * MapScale.metres_per_unit / side
	var at := chunk * side + Vector2i(part % side, part / side)
	return _planner.plan(
		Rect2(_origin * MapScale.metres_per_unit + Vector2(at) * size, Vector2.ONE * size), _colour
	)


## The meshes of a chunk from its parts (worker): [track, concrete, embankment], null where there
## is none.
func assemble(_chunk: Vector2i, plans: Array) -> Array:
	var made := RailwayMesh.joined(plans)
	return [
		track_mesh(made["track"], _material),
		RoadStructures.mesh(made["concrete"], RoadStructures.concrete_material()),
		RoadStructures.mesh(made["bank"], _bank_material),
	]


## The ArrayMesh of RailwayMesh's track arrays; null without triangles.
static func track_mesh(data: Dictionary, surface: Material) -> ArrayMesh:
	var vertices: PackedVector3Array = data["vertices"]
	if vertices.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = data["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = data["uv"]
	arrays[Mesh.ARRAY_COLOR] = data["colours"]
	arrays[Mesh.ARRAY_CUSTOM0] = data["custom0"]
	arrays[Mesh.ARRAY_CUSTOM1] = data["custom1"]
	arrays[Mesh.ARRAY_INDEX] = data["indices"]
	var format := (
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		| (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, surface)
	return mesh


## The track shader with the numbers of `styles` and the ground textures of the terrain material
## `ground` (null in tests).
static func material(styles: RailStyles, ground: ShaderMaterial) -> ShaderMaterial:
	BuildingGround.ensure_globals()
	var result := ShaderMaterial.new()
	result.shader = SHADER
	result.render_priority = RENDER_PRIORITY
	if ground != null:
		result.set_shader_parameter(&"albedo_height", ground.get_shader_parameter(&"albedo_height"))
		result.set_shader_parameter(
			&"layer_repeat", ground.get_shader_parameter(&"layer_repeat_far")
		)
	_set_earth(result, ground)
	result.set_shader_parameter(&"concrete_colour", RoadStructures.CONCRETE_COLOR)
	var gauge := PackedFloat32Array()
	var sleeper := PackedFloat32Array()
	var ballast := PackedFloat32Array()
	var surface := PackedInt32Array()
	for kind in RailStyles.CLASS_SLOTS:
		var row := styles.class_style(kind)
		gauge.append(row.gauge_m)
		sleeper.append(row.sleeper_length_m)
		ballast.append(row.ballast_m)
		surface.append(row.surface)
	result.set_shader_parameter(&"gauge_m", gauge)
	result.set_shader_parameter(&"sleeper_m", sleeper)
	result.set_shader_parameter(&"ballast_m", ballast)
	result.set_shader_parameter(&"surface", surface)
	for key: StringName in [
		&"sleeper_pitch_m",
		&"sleeper_width_m",
		&"rail_head_m",
		&"ballast_colour",
		&"sleeper_colour",
		&"rail_side_colour",
		&"rail_head_colour",
		&"paved_colour",
		&"grass_colour",
	]:
		result.set_shader_parameter(key, styles.get(key))
	return result


func build_chunk(chunk: Vector2i, meshes: Variant) -> void:
	var nodes: Array[MeshInstance3D] = []
	var fade := _manager != null and not _manager.building_at_once()
	var names := ["Tracks", "RailBridges", "RailBanks"]
	for k in 3:
		var mesh: ArrayMesh = (meshes as Array)[k]
		if mesh == null:
			continue
		var node := Bridges.node(mesh, k == 1 and _shadows)
		node.name = "%s_%d_%d" % [names[k], chunk.x, chunk.y]
		if fade:
			node.transparency = 1.0
			_fading[node] = 0.0
		add_child(node)
		nodes.append(node)
	if not nodes.is_empty():
		_nodes[chunk] = nodes


func free_chunk(chunk: Vector2i) -> void:
	for node: MeshInstance3D in _nodes.get(chunk, []):
		_fading.erase(node)
		node.queue_free()
	_nodes.erase(chunk)


## The nodes of the built chunks (tests, statistics).
func chunk_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for nodes: Array[MeshInstance3D] in _nodes.values():
		result.append_array(nodes)
	return result


func _process(delta: float) -> void:
	for node: MeshInstance3D in _fading.keys():
		var fade := minf(float(_fading[node]) + delta / FADE_SECONDS, 1.0)
		node.transparency = 1.0 - fade
		if fade >= 1.0:
			_fading.erase(node)
		else:
			_fading[node] = fade
