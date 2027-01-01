class_name SceneCars
extends Node3D
## The parked cars of the battle look (TASK-317f, SceneCarPlan, SceneCarModels) as two chunk layers:
## those in marked bays, seen from far, and those in the yards, whose plans ask for the fences of
## the towns and which end with them. Per tile a MultiMesh of far models and near ones (per third of
## a big tile), all with one mesh and one material each, so a town of cars is two pipelines and a
## few draws. Every car changes from the far to the near model, and ends, at its own distance
## (scene_car.gdshader). A car a unit stands on or drives over is gone for the rest of the battle
## (`clear_way`); look only, no rule knows of the cars.

const LAYER := &"scene_cars"
const YARD_LAYER := &"scene_yard_cars"
## Side of a tile of yard cars, in tiles of buildings: small, as their reach is short.
const YARD_TILE_SHARE := 0.5
const SHADER := preload("res://assets/shaders/scene_car.gdshader")
const FLOATS := 20
## Near nodes per side of a tile of bays (a tile of yards has one).
const PARTS := 3
## Jobs a tile is planned in, per side.
const SLICES := 2
## Types the shader has room for (`car_size`, `car_marks` in scene_car.gdshader).
const TYPES_MAX := 8
## Cars stand this far above the terrain: the painted asphalt lies on it (RoadRibbons.BASE_LIFT_M).
const LIFT_M := 0.05
const WARM_UP_BOUNDS := 100000.0
## A car of a yard may stand so far outside its tile, its row belongs to the cell of its middle.
const SPILL_M := 16.0
## Ways looked back at for one that the next one carries on.
const WAYS_BACK := 8

var _life: SceneLife
var _plan: SceneCarPlan
var _ground := Callable()
var _near: ShaderMaterial
var _far: ShaderMaterial
var _models := {}
## Vector3i(tile, 1 for a yard tile) -> Tile.
var _tiles := {}
## Cleared ways: [from, to (world x, z), half width].
var _ways: Array = []
var _warm_up: Array[Node] = []


## The cars of a tile: instance rows of the far node and of the near ones, and for every car where
## it stands, its nose, half its length and width (world units) and its number in its near node.
class Tile:
	extends RefCounted
	var area := Rect2()
	## Near nodes per side.
	var sides := 1
	var far := PackedFloat32Array()
	var near: Array[PackedFloat32Array] = []
	var at := PackedVector2Array()
	var ahead := PackedVector2Array()
	var half := PackedVector2Array()
	var part := PackedInt32Array()
	var number := PackedInt32Array()
	var low := INF
	var high := -INF
	var node: Node3D
	var far_multi: MultiMesh
	var near_multi: Array[MultiMesh] = []


## `ground`: Callable(x, z) -> height of the drawn ground (world units), thread-safe.
func setup(life: SceneLife, plan: SceneCarPlan, ground: Callable) -> void:
	_life = life
	_plan = plan
	_ground = ground
	_models = SceneCarModels.shipped(life)
	var change := MapScale.to_units(life.car_near_m)
	_near = _material(_models["near_table"], Vector2(0.0, change))
	_far = _material(_models["far_table"], Vector2(change, MapScale.to_units(life.car_reach_m)))
	_add_warm_up()


## The layers of the bays and of the yards.
func layers(area: Rect2) -> Array[ChunkLayer]:
	var out: Array[ChunkLayer] = []
	for in_yard: bool in [false, true]:
		var result := ChunkLayer.new(
			YARD_LAYER if in_yard else LAYER,
			tile_size(in_yard),
			area,
			_build.bind(in_yard),
			_free.bind(in_yard),
			plan_tile.bind(in_yard)
		)
		# A tile of a town centre is planned as several short jobs.
		result.parts = func(_chunk: Vector2i) -> int: return SLICES ** 2
		result.plan_part = _plan_slice.bind(in_yard)
		result.assemble = _assemble.bind(in_yard)
		result.reach_m = _life.yard_reach_m if in_yard else _life.car_reach_m
		# The fences of a place are planned by their own layer first.
		result.priority = TownFenceField.PRIORITY - 1
		result.extra_stats = func() -> Dictionary: return {"cars": count(in_yard)}
		out.append(result)
	return out


static func tile_size(in_yard: bool) -> float:
	return BuildingLod.TILE_UNITS * (YARD_TILE_SHARE if in_yard else 1.0)


static func _key(chunk: Vector2i, in_yard: bool) -> Vector3i:
	return Vector3i(chunk.x, chunk.y, int(in_yard))


## Cars of the built tiles of the bays or the yards.
func count(in_yard: bool) -> int:
	var total := 0
	for key: Vector3i in _tiles:
		if key.z == int(in_yard):
			total += (_tiles[key] as Tile).at.size()
	return total


## Pure, worker threads: the cars of slice `part` of `chunk`.
func _plan_slice(chunk: Vector2i, part: int, _count: int, in_yard: bool) -> Array:
	var size := tile_size(in_yard) * MapScale.metres_per_unit / SLICES
	@warning_ignore("integer_division")
	var at := Vector2(chunk * SLICES + Vector2i(part % SLICES, part / SLICES)) * size
	var area := Rect2(at, Vector2(size, size))
	return _plan.yard_cars(area) if in_yard else _plan.bay_cars(area)


## The bays' or the yards' cars of a whole tile at once; the chunk streaming plans it in slices.
func plan_tile(chunk: Vector2i, in_yard: bool) -> Tile:
	var slices := []
	var count := SLICES ** 2
	for part in count:
		slices.append(_plan_slice(chunk, part, count, in_yard))
	return _assemble(chunk, slices, in_yard)


## The tile of `chunk` with the cars of its `slices`; any thread.
func _assemble(chunk: Vector2i, slices: Array, in_yard: bool) -> Tile:
	var out := Tile.new()
	var size := tile_size(in_yard)
	var corner := Vector2(chunk) * size
	out.area = Rect2(corner, Vector2(size, size))
	out.sides = 1 if in_yard else PARTS
	out.near.resize(out.sides * out.sides)
	var mpu := MapScale.metres_per_unit
	var cars: Array[SceneCarPlan.Car] = []
	for slice: Array in slices:
		cars.append_array(slice)
	for car in cars:
		var at := car.at / mpu
		var most := Vector2.ONE * (out.sides - 1)
		var cell := ((at - corner) / size * out.sides).floor().clamp(Vector2.ZERO, most)
		var part := int(cell.y) * out.sides + int(cell.x)
		var row := _row(car, corner)
		@warning_ignore("integer_division")
		out.number.append(out.near[part].size() / FLOATS)
		out.part.append(part)
		out.at.append(at)
		out.ahead.append(car.ahead)
		out.half.append(_half_of(car.type))
		out.near[part].append_array(row)
		out.far.append_array(row)
		out.low = minf(out.low, row[7])
		out.high = maxf(out.high, row[7])
	return out


## Half the length and the width of a car of type `type` (world units).
func _half_of(type: int) -> Vector2:
	var length := _life.shape(type, SceneCarModels.Shape.LENGTH)
	return Vector2(length, _life.shape(type, SceneCarModels.Shape.WIDTH)) * MapScale.to_units(0.5)


## The instance row of `car`: standing on the ground under its wheels.
func _row(car: SceneCarPlan.Car, corner: Vector2) -> PackedFloat32Array:
	var u := 1.0 / MapScale.metres_per_unit
	var at := car.at * u
	var half := _life.shape(car.type, SceneCarModels.Shape.LENGTH) * 0.3 * u
	var wide := _life.shape(car.type, SceneCarModels.Shape.WIDTH) * 0.45 * u
	var yaw := atan2(-car.ahead.y, car.ahead.x)
	var center := Vector3(at.x, 0.0, at.y)
	var tilt := Locomotion.slope_tilt(_ground, center, yaw, half, wide)
	var y := Locomotion.stand_height(_ground, center, yaw, half, wide, tilt) + LIFT_M * u
	var basis := Basis(Vector3.UP, yaw) * Basis.from_euler(Vector3(tilt.y, 0.0, tilt.x))
	basis = basis.scaled(Vector3.ONE * u)
	var colour := _life.car_colours[car.colour].srgb_to_linear()
	var shade := 0.88 + 0.24 * car.seed
	# Over the last share of the reach they end one by one, in an order of their own.
	var reach := (_life.yard_reach_m if car.in_yard else _life.car_reach_m) * u
	var ends := reach * (1.0 - _life.car_thin * fposmod(car.seed * 61.8, 1.0))
	return PackedFloat32Array(
		[
			basis.x.x,
			basis.y.x,
			basis.z.x,
			at.x - corner.x,
			basis.x.y,
			basis.y.y,
			basis.z.y,
			y,
			basis.x.z,
			basis.y.z,
			basis.z.z,
			at.y - corner.y,
			colour.r * shade,
			colour.g * shade,
			colour.b * shade,
			1.0,
			car.type,
			car.seed,
			ends,
			0.0
		]
	)


func _build(chunk: Vector2i, plan: Variant, in_yard: bool) -> void:
	_free(chunk, in_yard)
	var tile: Tile = plan
	_tiles[_key(chunk, in_yard)] = tile
	if tile.at.is_empty():
		return
	tile.node = Node3D.new()
	tile.node.name = "%s_%d_%d" % ["YardCars" if in_yard else "Cars", chunk.x, chunk.y]
	tile.node.position = Vector3(tile.area.position.x, 0.0, tile.area.position.y)
	tile.far_multi = _add(
		tile, tile.far, Rect2(Vector2.ZERO, tile.area.size), _models["far"], _far, 0.0
	)
	var part_size := tile.area.size / tile.sides
	var ends := MapScale.to_units(_life.car_near_m + SPILL_M) + part_size.x
	for part in tile.near.size():
		var multi: MultiMesh = null
		if not tile.near[part].is_empty():
			@warning_ignore("integer_division")
			var corner := Vector2(part % tile.sides, part / tile.sides) * part_size
			multi = _add(
				tile, tile.near[part], Rect2(corner, part_size), _models["near"], _near, ends
			)
		tile.near_multi.append(multi)
	tile.far = PackedFloat32Array()
	tile.near.clear()
	add_child(tile.node)
	for way: Array in _ways:
		_clear_in(tile, way)


## The multimesh of `rows` over `box` (tile space); the near ones (`ends` > 0) cast shadows.
func _add(
	tile: Tile,
	rows: PackedFloat32Array,
	box: Rect2,
	mesh: ArrayMesh,
	material: ShaderMaterial,
	ends: float
) -> MultiMesh:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.use_custom_data = true
	multi.mesh = mesh
	@warning_ignore("integer_division")
	multi.instance_count = rows.size() / FLOATS
	multi.buffer = rows
	var room := MapScale.to_units(SPILL_M)
	multi.custom_aabb = AABB(
		Vector3(box.position.x - room, tile.low - room, box.position.y - room),
		Vector3(box.size.x + 2.0 * room, tile.high - tile.low + 2.0 * room, box.size.y + 2.0 * room)
	)
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.material_override = material
	node.visibility_range_end = ends
	node.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if ends > 0.0
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	tile.node.add_child(node)
	return multi


func _free(chunk: Vector2i, in_yard: bool) -> void:
	var tile: Tile = _tiles.get(_key(chunk, in_yard))
	_tiles.erase(_key(chunk, in_yard))
	if tile != null and tile.node != null:
		remove_child(tile.node)
		tile.node.queue_free()


# --- units ---


## The cars any part of which lies within `half_width` of the way `from`-`to` (world units, x and
## z) are gone from now on.
func clear_way(from: Vector2, to: Vector2, half_width: float) -> void:
	var way := [from, to, half_width]
	for tile: Tile in _tiles.values():
		_clear_in(tile, way)
	_remember(way)


## Keeps `way` for tiles built later, as a longer one where it carries on a way just driven.
func _remember(way: Array) -> void:
	var from: Vector2 = way[0]
	var to: Vector2 = way[1]
	var loose := MapScale.to_units(0.1)
	for back in mini(WAYS_BACK, _ways.size()):
		var known: Array = _ways[-1 - back]
		var start: Vector2 = known[0]
		var end: Vector2 = known[1]
		if absf(float(known[2]) - float(way[2])) > loose:
			continue
		var on_it := Geometry2D.get_closest_point_to_segment(from, start, end)
		if on_it.distance_to(from) > loose:
			continue
		# (measured from the start of the known way: the known end must lie on the longer one)
		if Geometry2D.get_closest_point_to_segment(end, start, to).distance_to(end) <= loose:
			known[1] = to
			return
		if Geometry2D.get_closest_point_to_segment(to, start, end).distance_to(to) <= loose:
			return
	_ways.append(way)


## Where cars stand that were not cleared (world units), for tests and checks.
func standing() -> PackedVector2Array:
	var out := PackedVector2Array()
	for tile: Tile in _tiles.values():
		for k in tile.at.size():
			if tile.number[k] >= 0:
				out.append(tile.at[k])
	return out


static func _clear_in(tile: Tile, way: Array) -> void:
	if tile.node == null:
		return
	var room := MapScale.to_units(SPILL_M)
	var around := Rect2(way[0], Vector2.ZERO).expand(way[1]).grow(float(way[2]) + room)
	if not around.intersects(tile.area, true):
		return
	for k in tile.at.size():
		if tile.number[k] < 0 or not around.has_point(tile.at[k]):
			continue
		if gap(tile.at[k], tile.ahead[k], tile.half[k], way[0], way[1]) > float(way[2]):
			continue
		var gone := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
		tile.far_multi.set_instance_transform(k, gone)
		tile.near_multi[tile.part[k]].set_instance_transform(tile.number[k], gone)
		tile.number[k] = -1


## How far the segment `from`-`to` passes a rectangle: middle `at`, `half` its sizes along the unit
## vector `ahead` and across it; 0 where they touch.
static func gap(at: Vector2, ahead: Vector2, half: Vector2, from: Vector2, to: Vector2) -> float:
	var across := ahead.orthogonal()
	var a := Vector2((from - at).dot(ahead), (from - at).dot(across))
	var b := Vector2((to - at).dot(ahead), (to - at).dot(across))
	var best := minf(
		(a.abs() - half).max(Vector2.ZERO).length(), (b.abs() - half).max(Vector2.ZERO).length()
	)
	var corners: Array[Vector2] = [half, Vector2(half.x, -half.y), -half, Vector2(-half.x, half.y)]
	for k in 4:
		var next := corners[(k + 1) % 4]
		if Geometry2D.segment_intersects_segment(a, b, corners[k], next) != null:
			return 0.0
		var near := Geometry2D.get_closest_point_to_segment(corners[k], a, b)
		best = minf(best, near.distance_to(corners[k]))
	return best


# --- material ---


func _material(table: ImageTexture, reach: Vector2) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = SHADER
	out.set_shader_parameter(&"shapes", table)
	out.set_shader_parameter(&"reach", reach)
	var sizes := PackedVector4Array()
	var marks := PackedVector4Array()
	var wheels := PackedVector4Array()
	for type in _life.car_types():
		var s := func(field: int) -> float: return _life.shape(type, field)
		var f := SceneCarModels.Shape
		sizes.append(Vector4(s.call(f.LENGTH), s.call(f.WIDTH), s.call(f.HEIGHT), s.call(f.BELT_H)))
		marks.append(
			Vector4(s.call(f.COWL), s.call(f.ROOF_FRONT), s.call(f.PILLAR), s.call(f.ROOF_REAR))
		)
		wheels.append(
			Vector4(
				s.call(f.FRONT_WHEEL), s.call(f.REAR_WHEEL), s.call(f.WHEEL_R), s.call(f.GLASS_END)
			)
		)
	if sizes.size() > TYPES_MAX:
		push_error(
			"SceneCars: %d car types, the shader has room for %d" % [sizes.size(), TYPES_MAX]
		)
	# (a uniform array is set whole)
	sizes.resize(TYPES_MAX)
	marks.resize(TYPES_MAX)
	wheels.resize(TYPES_MAX)
	out.set_shader_parameter(&"car_size", sizes)
	out.set_shader_parameter(&"car_marks", marks)
	out.set_shader_parameter(&"car_wheels", wheels)
	return out


## One folded car of each mesh in view behind the loading screen, so that no pipeline is compiled
## in play (as SceneParts).
func _add_warm_up() -> void:
	var tile := Tile.new()
	tile.low = 0.0
	tile.high = 0.0
	tile.node = Node3D.new()
	var rows := PackedFloat32Array()
	rows.resize(FLOATS)
	rows[18] = WARM_UP_BOUNDS
	for entry: Array in [[_models["near"], _near, 1.0], [_models["far"], _far, 0.0]]:
		var multi := _add(tile, rows, Rect2(0, 0, 1, 1), entry[0], entry[1], entry[2])
		multi.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
	for node: MultiMeshInstance3D in tile.node.get_children():
		node.visibility_range_end = 0.0
	add_child(tile.node)
	_warm_up.append(tile.node)


func end_warm_up() -> void:
	for node in _warm_up:
		node.queue_free()
	_warm_up.clear()
