class_name RoadJunctionProps
extends Node3D
## Roundabouts and traffic lights of the real scale (TASK-218b): a ChunkLayer ("junction_props")
## whose chunk plan (worker thread) is RoadJunctionSites' sites in the chunk, built into one
## vertex-coloured mesh (RoadJunctionMesh); the chunk is one MeshInstance3D (one draw), no
## shadows, a visibility range. Sites are rare (a few per chunk), so unlike the repeated furniture
## (RoadFurnitureField, GPU placed) the geometry is built on the CPU. Built only where the
## furniture layer is (real roads on the true-size scale) and the rules have junction rows.

const LAYER := &"junction_props"
const SHADER := preload("res://assets/shaders/junction_props.gdshader")
## Chunk side in world units (as the furniture layer).
const CHUNK_UNITS := 2.0
## Props further away than this (metres) are not drawn.
const VISIBILITY_M := 500.0
const WARM_UP_BOUNDS := 10000.0

var rules: RoadFurnitureRules

var _sites: RoadJunctionSites
var _mpu := 1.0
var _area := Rect2()
## Callable(Vector2 world units) -> ground height (world units).
var _ground := Callable()
var _material: ShaderMaterial
var _warm_up: MeshInstance3D
## Vector2i chunk -> MeshInstance3D.
var _nodes := {}
## Vector2i chunk -> [roundabouts, signals] of the live chunks.
var _live := {}


## Builds the layer. `ground` = Callable(x, z world units) -> float (thread-safe); `cover` the
## land cover (settlement), `water` the water terrain (null: none). False: nothing to draw.
func setup(
	grid: HexGrid,
	area: Rect2,
	ground: Callable,
	cover: LandCover,
	water: WaterTerrain,
	seed_value: int,
	furniture_rules: RoadFurnitureRules
) -> bool:
	clear()
	rules = furniture_rules
	if rules == null or rules.junction_rows.is_empty() or not RoadFurnitureField.active(grid):
		return false
	_mpu = MapScale.metres_per_unit
	_area = area
	_ground = func(p: Vector2) -> float: return ground.call(p.x, p.y)
	var world := {
		"built_up": func(p: Vector2) -> bool: return _is_urban(cover, p),
		"water": func(p: Vector2) -> bool: return _is_water(water, p),
	}
	_sites = RoadJunctionSites.new(rules, RoadFurnitureRuns.runs_of(grid), world, seed_value)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_add_warm_up()
	return true


## One triangle without area, everywhere in view while the loading screen shows: the props' first
## site in play would otherwise compile their pipelines in that frame (TASK-317b).
func _add_warm_up() -> void:
	var corners := PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	var normals := PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	var colours := PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	_warm_up = _prop_node(&"JunctionsWarmUp", [corners, normals, colours])
	_warm_up.visibility_range_end = 0.0
	_warm_up.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)


func end_warm_up() -> void:
	if is_instance_valid(_warm_up):
		remove_child(_warm_up)
		_warm_up.queue_free()
	_warm_up = null


func _is_urban(cover: LandCover, p: Vector2) -> bool:
	return cover != null and cover.class_at(p.x / _mpu, p.y / _mpu) == LandCover.Kind.URBAN


func _is_water(water: WaterTerrain, p: Vector2) -> bool:
	return water != null and not is_nan(water.water_level_at(p.x / _mpu, p.y / _mpu))


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, plan_chunk)
	layer.reach_m = VISIBILITY_M
	layer.extra_stats = stats
	return layer


func stats() -> Dictionary:
	var result := {"roundabouts": 0, "signals": 0}
	for counts: Array in _live.values():
		result["roundabouts"] += counts[0]
		result["signals"] += counts[1]
	return result


## Worker thread: the parts of the chunk's sites as arrays in world units relative to the chunk
## origin ({} when the chunk has no site).
func plan_chunk(chunk: Vector2i) -> Variant:
	var rect := Rect2(Vector2(chunk) * CHUNK_UNITS * _mpu, Vector2.ONE * CHUNK_UNITS * _mpu)
	var sites := _sites.plan_rect(rect)
	if sites.is_empty():
		return {}
	var mpu := _mpu
	var ground := _ground
	var metres := func(p: Vector2) -> float: return float(ground.call(p / mpu)) * mpu
	var origin := Vector3(rect.position.x, 0.0, rect.position.y)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var counts := [0, 0]
	for site: Dictionary in sites:
		var row := rules.junction_rows[site["row"]]
		var parts := RoadJunctionMesh.build(site, row, metres)
		for v: Vector3 in parts["vertices"]:
			vertices.append((v - origin) / mpu)
		normals.append_array(parts["normals"])
		colours.append_array(parts["colours"])
		counts[row.type] += 1
	return {
		"arrays": [vertices, normals, colours],
		"counts": counts,
		"origin": Vector3(rect.position.x, 0.0, rect.position.y) / mpu,
	}


func build_chunk(chunk: Vector2i, plan: Variant) -> void:
	free_chunk(chunk)
	var data: Dictionary = plan if plan is Dictionary else {}
	if data.is_empty():
		return
	var node := _prop_node(StringName("Junctions_%d_%d" % [chunk.x, chunk.y]), data["arrays"])
	node.position = data["origin"]
	_nodes[chunk] = node
	_live[chunk] = data["counts"]


## A child drawing `data` = [vertices, normals, colours].
func _prop_node(node_name: StringName, data: Array) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data[0]
	arrays[Mesh.ARRAY_NORMAL] = data[1]
	arrays[Mesh.ARRAY_COLOR] = data[2]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var node := MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = VISIBILITY_M
	add_child(node)
	return node


func free_chunk(chunk: Vector2i) -> void:
	var node: MeshInstance3D = _nodes.get(chunk)
	if node != null:
		remove_child(node)
		node.queue_free()
	_nodes.erase(chunk)
	_live.erase(chunk)


func clear() -> void:
	end_warm_up()
	for chunk: Vector2i in _nodes.keys():
		free_chunk(chunk)
	_sites = null


## The site planner (tests).
func sites() -> RoadJunctionSites:
	return _sites
