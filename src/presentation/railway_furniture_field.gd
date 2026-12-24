class_name RailwayFurnitureField
extends Node3D
## Draws what stands along the railways (TASK-219c) as a ChunkLayer "railway_furniture": a chunk is
## planned on a worker (RailwayFurniturePlanner, RailwayFurnitureMesh) and drawn as at most two
## nodes, `Solid_<x>_<z>` and `Lines_<x>_<z>` (wires and fences), no shadows, each with its
## visibility range. Only built on a map with a railway.

const LAYER := &"railway_furniture"
const CHUNK_UNITS := 4.0
## Half size of the warm-up nodes' bounds before their scale: the whole map.
const WARM_UP_BOUNDS := 1.0e8
## Metres of track a worker job plans at most, about (`parts`).
const PART_LENGTH_M := 300.0
const SOLID_SHADER := preload("res://assets/shaders/railway_furniture.gdshader")
const LINES_SHADER := preload("res://assets/shaders/railway_lines.gdshader")

var _planner: RailwayFurniturePlanner
var _railways: RailwayPlanner
var _area := Rect2()
var _mpu := 1.0
var _solid: ShaderMaterial
var _lines: ShaderMaterial
## Vector2i chunk -> Array[MeshInstance3D]; chunk -> number of items.
var _nodes := {}
var _counts := {}
var _warm: Array[MeshInstance3D] = []


## False without a railway (`railways` null) or rules. `cover`: the land cover (settlement), `water`
## the water terrain (null: none). Main thread.
func setup(
	railways: RailwayPlanner,
	points: Array[RailPoint],
	area: Rect2,
	cover: LandCover,
	water: WaterTerrain
) -> bool:
	var rules := RailwayFurnitureRules.load_default()
	if railways == null or rules == null:
		return false
	_mpu = MapScale.metres_per_unit
	_area = area
	var mpu := _mpu
	var built_up := func(p: Vector2) -> bool:
		return cover != null and cover.class_at(p.x / mpu, p.y / mpu) == LandCover.Kind.URBAN
	var wet := func(p: Vector2) -> bool:
		return water != null and not is_nan(water.water_level_at(p.x / mpu, p.y / mpu))
	_planner = RailwayFurniturePlanner.new(railways, rules, points, built_up, wet)
	_railways = railways
	BuildingGround.ensure_globals()
	_solid = ShaderMaterial.new()
	_solid.shader = SOLID_SHADER
	_lines = ShaderMaterial.new()
	_lines.shader = LINES_SHADER
	for material: ShaderMaterial in [_solid, _lines]:
		material.set_shader_parameter(&"units_per_m", MapScale.to_units(1.0))
	_lines.set_shader_parameter(&"post_pitch_m", rules.fence_post_m)
	_lines.set_shader_parameter(&"fade_from_m", rules.line_visibility_m * 0.5)
	_lines.set_shader_parameter(&"fade_to_m", rules.line_visibility_m)
	_add_warm_up()
	return true


## One item of each mesh, shrunk to a point and always in view: the pipelines compile behind the
## loading screen, not at the first look at a railway (TASK-240b). Until end_warm_up().
func _add_warm_up() -> void:
	var items: Array[RailwayFurniturePlanner.Item] = []
	for kind: int in [RailwayFurniturePlanner.Kind.LAMP, RailwayFurniturePlanner.Kind.FENCE]:
		var item := RailwayFurniturePlanner.Item.new()
		item.kind = kind
		item.to = Vector2.RIGHT
		item.extent = Vector3.UP
		items.append(item)
	var made := RailwayFurnitureMesh.build(items, Vector2.ZERO, _mpu)
	for mesh: ArrayMesh in [mesh_of(made["solid"], _solid), mesh_of(made["lines"], _lines)]:
		var node := MeshInstance3D.new()
		node.name = "RailwayWarmUp%d" % _warm.size()
		node.mesh = mesh
		node.scale = Vector3.ONE * 0.0001
		node.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_warm.append(node)


func end_warm_up() -> void:
	for node in _warm:
		node.queue_free()
	_warm.clear()


func planner() -> RailwayFurniturePlanner:
	return _planner


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, plan_chunk)
	layer.parts = parts
	layer.plan_part = plan_part
	layer.assemble = assemble
	layer.reach_m = _planner.rules.visibility_m
	layer.extra_stats = func() -> Dictionary:
		var items := 0
		for count: int in _counts.values():
			items += count
		return {"items": items, "draws": chunk_nodes().size()}
	return layer


func plan_chunk(chunk: Vector2i) -> Variant:
	return assemble(chunk, [plan_part(chunk, 0, 1)])


## Worker jobs of `chunk`, a square number: a station has many tracks side by side.
func parts(chunk: Vector2i) -> int:
	var size := CHUNK_UNITS * _mpu
	var length := _railways.length_in(Rect2(Vector2(chunk) * size, Vector2.ONE * size))
	var side := 1
	while side < 4 and length > PART_LENGTH_M * side * side:
		side *= 2
	return side * side


## The arrays of part `part` of `count` of `chunk` (worker).
func plan_part(chunk: Vector2i, part: int, count: int) -> Dictionary:
	var side := roundi(sqrt(count))
	var size := CHUNK_UNITS * _mpu / side
	var at := chunk * side + Vector2i(part % side, part / side)
	var items := _planner.plan_rect(Rect2(Vector2(at) * size, Vector2.ONE * size))
	if items.is_empty():
		return {}
	var made := RailwayFurnitureMesh.build(items, Vector2(chunk) * CHUNK_UNITS * _mpu, _mpu)
	made["items"] = items.size()
	return made


## The meshes [solid, lines] (null: nothing) and the number of items of a chunk (worker).
func assemble(_chunk: Vector2i, plans: Array) -> Dictionary:
	var whole := {}
	for plan: Dictionary in plans:
		if plan.is_empty():
			continue
		if whole.is_empty():
			whole = plan
			continue
		whole["items"] += plan["items"]
		for name: String in ["solid", "lines"]:
			for key: String in whole[name]:
				whole[name][key].append_array(plan[name][key])
	if whole.is_empty():
		return {}
	return {
		"meshes": [mesh_of(whole["solid"], _solid), mesh_of(whole["lines"], _lines)],
		"items": whole["items"],
	}


static func mesh_of(data: Dictionary, material: Material) -> ArrayMesh:
	if (data["vertices"] as PackedVector3Array).is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = data["normals"]
	arrays[Mesh.ARRAY_COLOR] = data["colours"]
	arrays[Mesh.ARRAY_TEX_UV] = data["uv"]
	arrays[Mesh.ARRAY_CUSTOM0] = data["custom0"]
	arrays[Mesh.ARRAY_CUSTOM1] = data["custom1"]
	var format := (
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		| (Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, material)
	return mesh


func build_chunk(chunk: Vector2i, plan: Variant) -> void:
	free_chunk(chunk)
	var data: Dictionary = plan if plan is Dictionary else {}
	if data.is_empty():
		return
	var nodes: Array[MeshInstance3D] = []
	var rules := _planner.rules
	for k in 2:
		var mesh: ArrayMesh = data["meshes"][k]
		if mesh == null:
			continue
		var node := MeshInstance3D.new()
		node.name = "%s_%d_%d" % [["Solid", "Lines"][k], chunk.x, chunk.y]
		node.mesh = mesh
		node.position = Vector3(chunk.x, 0.0, chunk.y) * CHUNK_UNITS
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Measured to the middle of the chunk: its far corner is still seen at the range itself.
		var range_m := rules.visibility_m if k == 0 else rules.line_visibility_m
		node.visibility_range_end = MapScale.to_units(range_m) + CHUNK_UNITS * 0.71
		add_child(node)
		nodes.append(node)
	_nodes[chunk] = nodes
	_counts[chunk] = data["items"]


func free_chunk(chunk: Vector2i) -> void:
	for node: MeshInstance3D in _nodes.get(chunk, []):
		remove_child(node)
		node.queue_free()
	_nodes.erase(chunk)
	_counts.erase(chunk)


func chunk_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for nodes: Array[MeshInstance3D] in _nodes.values():
		result.append_array(nodes)
	return result
