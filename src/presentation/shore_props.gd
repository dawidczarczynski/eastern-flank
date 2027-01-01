class_name ShoreProps
extends RefCounted
## Jetties and stones on the lake shores of the battle look and stones on the rivers' (TASK-317e,
## TASK-331, SceneWater). `plan` is pure and
## deterministic: it walks the shore lines of the map's lakes (metres, the water network's frame)
## and picks places by a hash of the lake and the place, off houses, roads and other water. A CPU
## plan, because every item follows from the outline, the bed's depth and the footprints (map
## geometry, not a scatter); it runs once per battle on a worker while the map loads. View only: no
## rule knows them.

const NODE := "ShoreProps"
const WARM_UP := "WarmUp"
const WARM_UP_BOUNDS := 1.0e7
const SALT := 317005
## Steps along the shore between two places asked for a jetty and for a stone (metres).
const JETTY_STEP_M := 12.0
const STONE_STEP_M := 3.0
## Water a jetty needs at its end, and open water beyond it (metres).
const JETTY_DEPTH_M := 0.45
const JETTY_OPEN_M := 25.0
## The deck starts this far inland, stands this high over the water and is this wide (metres).
const JETTY_LAND_M := 2.5
const DECK_M := 0.5
const DECK_WIDTH_M := 1.8
const PLANK_M := 0.17
const POST_STEP_M := 3.0
## Clearance of a deck and of a stone to houses and to roads (metres).
const HOUSE_CLEAR_M := 3.0
const ROAD_CLEAR_M := 4.0
const STONE_CLEAR_M := 1.0
## Stones lie this far off the shore line, on land and in the water, in stretches this long.
const STONE_LAND_M := 1.4
const STONE_WATER_M := 1.8
const STRETCH_M := 45.0
const STONE_SHAPES := 3
const STONE_CELL_M := 200.0
## A stone of a metre is a pixel beyond this (metres), a jetty a few.
const STONE_REACH_M := 700.0
const JETTY_REACH_M := 1800.0
## Water under every corner of a moored boat, its gap to the deck and to the deck's end (metres),
## and the share of the jetties with boats that have one on the other side too.
const BOAT_DEPTH_M := 0.3
const BOAT_GAP_M := 0.22
const BOAT_END_M := 0.5
const SECOND_BOAT := 0.35
## The hull below the water and the boards above it (metres).
const DRAUGHT_M := 0.14
const BOARDS_M := 0.07
const WOOD := "res://assets/third_party/textures/buildings/planks/"
const ROCK := "res://assets/third_party/textures/ground/rock/"
## Makes the brown planks weathered grey.
const WOOD_TINT := Color(1.0, 1.15, 1.3)

## Per jetty (metres): from x, z on land to x, z over the water; and the level of its lake (metres).
var jetties := PackedVector4Array()
var levels := PackedFloat32Array()
## Per rowing boat (TASK-317f): x, z (metres), its yaw, a roll (0..1) for the paint;
## the water's level.
var boats := PackedVector4Array()
var boat_levels := PackedFloat32Array()
## Per stone: x, z (metres), size (metres), turn (0..1); and the ground it lies on (metres).
var stones := PackedVector4Array()
var grounds := PackedFloat32Array()


## Plans the shores of the lakes of `water` that touch `clip_m` (metres; empty: all of them) and,
## with `ways` (what the rivers' shores keep clear of), the stones of its rivers.
static func plan(
	water: WaterTerrain,
	houses: BuildingFootprints,
	streets: BuildingStreets,
	scene: SceneWater,
	clip_m := Rect2(),
	ways: ShoreKeepOff = null
) -> ShoreProps:
	var out := ShoreProps.new()
	if ways != null:
		for reach in water.network.reaches:
			out._plan_river_stones(water, houses, ways, scene, reach, clip_m)
	for body in water.network.bodies:
		if body.kind != WaterGeometry.PolygonKind.STILL:
			continue
		if clip_m.has_area() and not body.box.intersects(clip_m):
			continue
		if body.box.get_area() < scene.stone_min_lake_m2:
			continue
		for r in body.rings.size():
			out._plan_stones(water, houses, streets, scene, body, r, clip_m)
		if body.box.get_area() >= scene.jetty_min_lake_m2:
			out._plan_jetties(water, houses, streets, scene, body, clip_m)
	return out


## Moors rowing boats at the jetties: at the water end, along the deck, where every corner floats.
func plan_boats(water: WaterTerrain, life: SceneLife) -> void:
	for i in jetties.size():
		var h := VegetationHash.cell_hash(SALT, Vector2i(i, roundi(jetties[i].x)), 5)
		if VegetationHash.unit(h, 0) >= life.boat_share:
			continue
		var to := Vector2(jetties[i].z, jetties[i].w)
		var along := (to - Vector2(jetties[i].x, jetties[i].y)).normalized()
		var side := along.orthogonal() * (1.0 if VegetationHash.unit(h, 1) < 0.5 else -1.0)
		var wanted := 2 if VegetationHash.unit(h, 2) < SECOND_BOAT else 1
		for k in mini(wanted, life.boats_at_most):
			var out := DECK_WIDTH_M * 0.5 + life.boat_m.y * 0.5 + BOAT_GAP_M
			var back := life.boat_m.x * 0.5 + BOAT_END_M + 1.2 * VegetationHash.unit(h, 3 + k)
			var centre := to - along * back + side * out
			var turn := deg_to_rad(3.0) * (VegetationHash.unit(h, 5 + k) - 0.5)
			var ahead := along.rotated(turn)
			if _floats(water, centre, ahead, life.boat_m, levels[i]):
				var paint := VegetationHash.unit(h, 7 + k)
				boats.append(Vector4(centre.x, centre.y, ahead.angle(), paint))
				boat_levels.append(levels[i])
			side = -side


static func _floats(
	water: WaterTerrain, centre: Vector2, ahead: Vector2, size: Vector3, level: float
) -> bool:
	for x: float in [-0.5, 0.0, 0.5]:
		for z: float in [-0.5, 0.5]:
			var p := centre + ahead * size.x * x + ahead.orthogonal() * size.y * z
			if level - water.height_m(p) < BOAT_DEPTH_M:
				return false
	return true


## Whether a deck from `from` to `to` (metres) keeps off houses and roads and stands in the water of
## `body` from its shore on, with open water beyond its end.
static func fits(
	water: WaterTerrain,
	houses: BuildingFootprints,
	streets: BuildingStreets,
	body: WaterNetwork.Body,
	from: Vector2,
	to: Vector2
) -> bool:
	var along := (to - from).normalized()
	var length := from.distance_to(to)
	if body.level - water.height_m(to) < JETTY_DEPTH_M or body.level - water.height_m(from) > 0.0:
		return false
	if body.level - water.height_m(to + along * JETTY_OPEN_M) <= 0.0:
		return false
	var at := 0.0
	while at <= length:
		var p := from + along * at
		if at > JETTY_LAND_M + 1.0 and body.level - water.height_m(p) <= 0.0:
			return false
		if houses != null and houses.contains(p, HOUSE_CLEAR_M):
			return false
		if streets != null:
			if streets.distance_to(p) < ROAD_CLEAR_M:
				return false
		at += 1.0
	return true


func _plan_jetties(
	water: WaterTerrain,
	houses: BuildingFootprints,
	streets: BuildingStreets,
	scene: SceneWater,
	body: WaterNetwork.Body,
	clip_m: Rect2
) -> void:
	var found: Array = []
	var places := along_ring(body.rings[0], JETTY_STEP_M)
	for k in places.size():
		var h := VegetationHash.cell_hash(SALT, Vector2i(body.id, k), 1)
		found.append([VegetationHash.unit(h, 0), k, h])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var made: Array[Vector2] = []
	for entry: Array in found:
		if made.size() >= scene.jetties_per_lake:
			return
		var place: Vector4 = places[entry[1]]
		var shore := Vector2(place.x, place.y)
		if clip_m.has_area() and not clip_m.has_point(shore):
			continue
		if made.any(func(m: Vector2) -> bool: return m.distance_to(shore) < scene.jetty_gap_m):
			continue
		# People come on foot: a way must be near.
		if streets != null:
			if streets.distance_to(shore) > scene.jetty_way_m:
				continue
		var normal := Vector2(place.z, place.w)
		if body.level - water.height_m(shore + normal * 4.0) <= 0.0:
			normal = -normal
		var length := lerpf(scene.jetty_m.x, scene.jetty_m.y, VegetationHash.unit(entry[2], 1))
		var from := shore - normal * JETTY_LAND_M
		var to := from + normal * length
		if not fits(water, houses, streets, body, from, to):
			continue
		made.append(shore)
		jetties.append(Vector4(from.x, from.y, to.x, to.y))
		levels.append(body.level)


func _plan_stones(
	water: WaterTerrain,
	houses: BuildingFootprints,
	streets: BuildingStreets,
	scene: SceneWater,
	body: WaterNetwork.Body,
	ring: int,
	clip_m: Rect2
) -> void:
	var places := along_ring(body.rings[ring], STONE_STEP_M)
	for k in places.size():
		var place: Vector4 = places[k]
		var h := VegetationHash.cell_hash(SALT, Vector2i(body.id * 64 + ring, k), 2)
		var shore := Vector2(place.x, place.y)
		var stony := smoothstep(
			0.55, 0.85, VegetationHash.value_noise(SALT, shore.x, shore.y, STRETCH_M, 3)
		)
		if VegetationHash.unit(h, 0) >= scene.stone_share * lerpf(0.08, 1.0, stony):
			continue
		if clip_m.has_area() and not clip_m.has_point(shore):
			continue
		var side := Vector2(-place.w, place.z)
		var land := Vector2(place.z, place.w)
		if water.height_m(shore + land * 2.0) < water.height_m(shore - land * 2.0):
			land = -land
		var p := (
			shore
			+ land * lerpf(-STONE_WATER_M, STONE_LAND_M, VegetationHash.unit(h, 1))
			+ side * (VegetationHash.unit(h, 2) - 0.5) * STONE_STEP_M
		)
		if houses != null and houses.contains(p, STONE_CLEAR_M):
			continue
		if streets != null:
			if streets.distance_to(p) < ROAD_CLEAR_M:
				continue
		var roll := VegetationHash.unit(h, 3)
		var size := lerpf(scene.stone_m.x, scene.stone_m.y, roll * roll * roll)
		stones.append(Vector4(p.x, p.y, size, VegetationHash.unit(h, 4)))
		grounds.append(water.height_m(p))


## Stones on both banks of `reach`: the lakes' rule, fewer and smaller, off the ways, the bridges
## and the lakes.
func _plan_river_stones(
	water: WaterTerrain,
	houses: BuildingFootprints,
	ways: ShoreKeepOff,
	scene: SceneWater,
	reach: WaterNetwork.Reach,
	clip_m: Rect2
) -> void:
	var left := STONE_STEP_M * 0.5
	var place := 0
	for i in reach.points.size() - 1:
		var a := reach.points[i]
		var b := reach.points[i + 1]
		var length := a.distance_to(b)
		while left <= length:
			var t := left / length
			var middle := a.lerp(b, t)
			var half := lerpf(reach.width[i], reach.width[i + 1], t) * 0.5
			left += STONE_STEP_M
			place += 1
			if clip_m.has_area() and not clip_m.has_point(middle):
				continue
			var normal := ((b - a) / length).orthogonal()
			for side in 2:
				var h := VegetationHash.cell_hash(SALT, Vector2i(reach.id * 2 + side, place), 6)
				var out := normal * (1.0 if side == 0 else -1.0)
				var edge := middle + out * half
				edge += out * WaterSurfaces.area_beyond(water.network, edge, out)
				var stony := smoothstep(
					0.55, 0.85, VegetationHash.value_noise(SALT, edge.x, edge.y, STRETCH_M, 3)
				)
				var chance := scene.stone_share * scene.river_stone_share * lerpf(0.05, 1.0, stony)
				if VegetationHash.unit(h, 0) >= chance:
					continue
				var away := lerpf(-STONE_WATER_M, STONE_LAND_M, VegetationHash.unit(h, 1))
				var p := edge + out * away * scene.river_stone_off
				if ways.blocked(p, scene.river_clear_of_ways_m):
					continue
				if houses != null and houses.contains(p, STONE_CLEAR_M):
					continue
				if water.network.body_at(p, true) >= 0:
					continue
				var roll := VegetationHash.unit(h, 3)
				var size := lerpf(scene.stone_m.x, scene.stone_m.y, roll * roll * roll)
				size = clampf(
					size, scene.stone_m.x, maxf(scene.river_stone_size * half, scene.stone_m.x)
				)
				stones.append(Vector4(p.x, p.y, size, VegetationHash.unit(h, 4)))
				grounds.append(water.height_m(p))
		left -= length


## Places every `step` metres along the closed `ring`: x, z and the unit normal (one side of it).
static func along_ring(ring: PackedVector2Array, step: float) -> PackedVector4Array:
	var out := PackedVector4Array()
	var left := step * 0.5
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var length := a.distance_to(b)
		if length < 0.01:
			continue
		var dir := (b - a) / length
		while left <= length:
			var p := a + dir * left
			out.append(Vector4(p.x, p.y, -dir.y, dir.x))
			left += step
		left -= length
	return out


## The nodes of the plan under one new node. `water` gives the world heights. Main thread.
func build(water: WaterTerrain) -> Node3D:
	var parent := Node3D.new()
	parent.name = NODE
	var unit := 1.0 / water.metres_per_unit
	if not jetties.is_empty():
		var wood := _material(WOOD, WOOD_TINT, 0.5)
		for i in jetties.size():
			var j := jetties[i]
			var from := Vector2(j.x, j.y)
			var to := Vector2(j.z, j.w)
			var node := MeshInstance3D.new()
			node.name = "Jetty%d" % i
			node.mesh = jetty_mesh(from.distance_to(to))
			node.material_override = wood
			var dir := (to - from).normalized()
			node.transform = Transform3D(
				Basis(
					Vector3(-dir.y, 0.0, dir.x) * unit,
					Vector3.UP * unit,
					Vector3(-dir.x, 0.0, -dir.y) * unit
				),
				Vector3(from.x * unit, water.to_world_y(levels[i]), from.y * unit)
			)
			node.visibility_range_end = MapScale.to_units(JETTY_REACH_M)
			parent.add_child(node)
		_build_boats(parent, water, unit, wood)
	if not stones.is_empty():
		_build_stones(parent, water, unit)
	_add_warm_up(parent)
	return parent


## The boats share the jetties' wood; the paint is in their vertex colours, one mesh per paint.
func _build_boats(
	parent: Node3D, water: WaterTerrain, unit: float, wood: StandardMaterial3D
) -> void:
	var life := SceneGround.life()
	if life == null or life.boat_colours.is_empty():
		return
	wood.vertex_color_use_as_albedo = true
	var meshes: Dictionary[int, ArrayMesh] = {}
	for i in boats.size():
		var paint := mini(int(boats[i].w * life.boat_colours.size()), life.boat_colours.size() - 1)
		if not meshes.has(paint):
			meshes[paint] = boat_mesh(life.boat_m, life.boat_colours[paint].srgb_to_linear())
		var node := MeshInstance3D.new()
		node.name = "Boat%d" % i
		node.mesh = meshes[paint]
		node.material_override = wood
		node.transform = Transform3D(
			Basis(Vector3.UP, -boats[i].z - PI * 0.5).scaled(Vector3.ONE * unit),
			Vector3(boats[i].x * unit, water.to_world_y(boat_levels[i]), boats[i].y * unit)
		)
		node.visibility_range_end = MapScale.to_units(STONE_REACH_M)
		parent.add_child(node)


## One collapsed jetty, boat and stone, always in view (nothing is drawn): their pipelines compile
## behind the loading screen and not when the camera first comes near a shore. Freed by end_warm_up.
static func _add_warm_up(parent: Node3D) -> void:
	var holder := Node3D.new()
	holder.name = WARM_UP
	# A pipeline belongs to a material and a vertex format: a boat has no UV, a jetty has.
	var seen: Dictionary[Array, bool] = {}
	for child: GeometryInstance3D in parent.get_children():
		var mesh: ArrayMesh
		if child is MultiMeshInstance3D:
			mesh = (child as MultiMeshInstance3D).multimesh.mesh as ArrayMesh
		else:
			mesh = (child as MeshInstance3D).mesh as ArrayMesh
		var key := [child.material_override, mesh.surface_get_format(0)]
		if seen.has(key):
			continue
		seen[key] = true
		var warm := child.duplicate() as GeometryInstance3D
		if warm is MultiMeshInstance3D:
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = (warm as MultiMeshInstance3D).multimesh.mesh
			multi.instance_count = 1
			multi.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3.ZERO)))
			(warm as MultiMeshInstance3D).multimesh = multi
			warm.transform = Transform3D.IDENTITY
		else:
			warm.transform = Transform3D(Basis.from_scale(Vector3.ONE * 1e-6), Vector3.ZERO)
		warm.visibility_range_end = 0.0
		warm.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
		holder.add_child(warm)
	parent.add_child(holder)


## Frees the warm-up nodes under `parent` (the map's root).
static func end_warm_up(parent: Node) -> void:
	var holder := parent.get_node_or_null(NodePath(NODE + "/" + WARM_UP))
	if holder != null:
		holder.queue_free()


func _build_stones(parent: Node3D, water: WaterTerrain, unit: float) -> void:
	var rock := _material(ROCK, Color(0.55, 0.54, 0.5), 0.7)
	var meshes: Array[ArrayMesh] = []
	# Vector3i(cell x, cell y, shape) -> the stones of one node, so that far ones are not drawn.
	var cells: Dictionary[Vector3i, PackedInt32Array] = {}
	for i in stones.size():
		var cell := Vector2i((Vector2(stones[i].x, stones[i].y) / STONE_CELL_M).floor())
		var key := Vector3i(cell.x, cell.y, i % STONE_SHAPES)
		if not cells.has(key):
			cells[key] = PackedInt32Array()
		cells[key].append(i)
	for shape in STONE_SHAPES:
		meshes.append(stone_mesh(shape))
	for key in cells:
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = meshes[key.z]
		var transforms: Array[Transform3D] = []
		var centre := (Vector2(key.x, key.y) + Vector2(0.5, 0.5)) * STONE_CELL_M * unit
		for i in cells[key]:
			var s := stones[i]
			var basis := Basis(Vector3.UP, s.w * TAU).scaled(
				Vector3(1.0, 0.55 + 0.35 * fposmod(s.w * 7.3, 1.0), 1.0) * (s.z * 0.5 * unit)
			)
			# A third of the stone is in the ground.
			var y := water.to_world_y(grounds[i]) + s.z * 0.12 * unit
			transforms.append(
				Transform3D(basis, Vector3(s.x * unit - centre.x, y, s.y * unit - centre.y))
			)
		multi.instance_count = transforms.size()
		for i in transforms.size():
			multi.set_instance_transform(i, transforms[i])
		var node := MultiMeshInstance3D.new()
		node.name = "Stones_%d_%d_%d" % [key.x, key.y, key.z]
		node.position = Vector3(centre.x, 0.0, centre.y)
		node.visibility_range_end = MapScale.to_units(STONE_REACH_M)
		# Too small and low for the sun's cascades (four more draws a cell).
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.multimesh = multi
		node.material_override = rock
		parent.add_child(node)


## A photographed texture of `folder`, laid on by the world's axes, one repeat per `per_m` metres.
static func _material(folder: String, tint: Color, per_m: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_texture = load(folder + "albedo.jpg")
	material.albedo_color = tint
	material.roughness = 0.95
	material.metallic_specular = 0.2
	material.uv1_triplanar = true
	material.uv1_scale = Vector3.ONE * per_m
	return material


## A jetty `length` metres long: planks across two beams on pairs of posts. Metres; it starts at the
## origin and runs along -Z, y = 0 is the water.
static func jetty_mesh(length: float) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := DECK_WIDTH_M * 0.5
	var count := floori(length / PLANK_M)
	for i in count:
		var h := VegetationHash.cell_hash(SALT, Vector2i(i, count), 4)
		var wide := DECK_WIDTH_M + 0.12 * (VegetationHash.unit(h, 0) - 0.5)
		var lift := 0.015 * VegetationHash.unit(h, 1)
		_box(tool, Vector3(0.0, DECK_M + lift, -(i + 0.5) * PLANK_M), Vector3(wide, 0.05, 0.14))
	for side: float in [-1.0, 1.0]:
		_box(
			tool,
			Vector3(side * (half - 0.25), DECK_M - 0.12, -length * 0.5),
			Vector3(0.12, 0.18, length)
		)
		var at := length - 0.1
		var last := true
		while at > JETTY_LAND_M:
			# The posts at the end stand up for the boats.
			var top := DECK_M + (0.55 if last else -0.03)
			_box(tool, Vector3(side * half, (top - 3.0) * 0.5, -at), Vector3(0.18, top + 3.0, 0.18))
			at -= POST_STEP_M
			last = false
	return tool.commit()


static func _box(tool: SurfaceTool, centre: Vector3, size: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = size
	tool.append_from(box, 0, Transform3D(Basis.IDENTITY, centre))


## A rowing boat of `size` (length, width, height of the side; metres), bow to -Z, y = 0 the water:
## an open hull painted `paint` (linear) outside, bare boards, three seats and two oars inside.
static func boat_mesh(size: Vector3, paint: Color) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bare := Color(0.75, 0.72, 0.68)
	var stations := 10
	# Per station: the gunwale, the chine and the keel of one side, and the inside of the boards.
	var rows: Array[PackedVector3Array] = []
	for k in stations + 1:
		var t := float(k) / stations
		var wide := 0.5 * size.y * sqrt(maxf(1.0 - pow(maxf(0.62 - t, 0.0) / 0.62, 2.2), 0.0))
		wide *= 1.0 - 0.22 * smoothstep(0.6, 1.0, t)
		wide = maxf(wide, 0.03)
		var z := (t - 0.5) * size.x
		var rise := 0.16 * pow(1.0 - t, 3.0)
		var top := size.z - DRAUGHT_M + rise
		var low := -DRAUGHT_M + rise * 0.6
		(
			rows
			. append(
				PackedVector3Array(
					[
						Vector3(0.0, low, z),
						Vector3(wide * 0.72, low + 0.05, z),
						Vector3(wide, top, z),
						Vector3(maxf(wide - 0.05, 0.01), top, z),
						Vector3(maxf(wide * 0.8 - 0.04, 0.005), BOARDS_M + rise * 0.6, z),
						Vector3(0.0, BOARDS_M + rise * 0.6, z),
					]
				)
			)
		)
	var hints: Array[Vector3] = [Vector3.DOWN, Vector3.RIGHT, Vector3.UP, Vector3.LEFT, Vector3.UP]
	for k in stations:
		for j in 5:
			var colour := paint if j < 2 else bare
			for side: float in [1.0, -1.0]:
				var flip := Vector3(side, 1.0, 1.0)
				_quad(
					tool,
					rows[k][j] * flip,
					rows[k + 1][j] * flip,
					rows[k + 1][j + 1] * flip,
					rows[k][j + 1] * flip,
					hints[j] * flip,
					colour
				)
	# The flat stern, outside and inside.
	var stern := rows[stations]
	for face: float in [1.0, -1.0]:
		var at := Vector3(0.0, 0.0, 0.0 if face > 0.0 else -0.04)
		for side: float in [1.0, -1.0]:
			var flip := Vector3(side, 1.0, 1.0)
			var head := Vector3(0.0, stern[2].y, stern[0].z)
			_quad(
				tool,
				stern[0] * flip + at,
				stern[1] * flip + at,
				stern[2] * flip + at,
				head + at,
				Vector3(0.0, 0.0, face),
				paint if face > 0.0 else bare
			)
	var seat := size.z - DRAUGHT_M - 0.12
	for z: float in [-0.22, 0.08, 0.36]:
		var wide := size.y * 0.76
		_plank(tool, Vector3(0.0, seat, z * size.x), Vector3(wide, 0.03, 0.24), bare)
	for side: float in [-1.0, 1.0]:
		var at := Vector3(side * 0.22, seat + 0.05, 0.05 * size.x)
		_plank(tool, at, Vector3(0.05, 0.05, 0.6 * size.x), Color(1.1, 1.0, 0.85))
	return tool.commit()


static func _plank(tool: SurfaceTool, centre: Vector3, size: Vector3, colour: Color) -> void:
	var h := size * 0.5
	for axis in 3:
		for face: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = face
			var a := Vector3.ZERO
			var b := Vector3.ZERO
			a[(axis + 1) % 3] = h[(axis + 1) % 3]
			b[(axis + 2) % 3] = h[(axis + 2) % 3]
			var c := centre + n * h[axis]
			_quad(tool, c - a - b, c + a - b, c + a + b, c - a + b, n, colour)


## The quad a, b, c, d (in order round it) seen from the side `outward` points to.
static func _quad(
	tool: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	outward: Vector3,
	colour: Color
) -> void:
	var normal := (c - a).cross(d - b)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	var points := [a, c, b, a, d, c]
	if normal.dot(outward) < 0.0:
		normal = -normal
		points = [a, b, c, a, c, d]
	for p: Vector3 in points:
		tool.set_color(colour)
		tool.set_normal(normal)
		tool.add_vertex(p)


## Stone `shape`: a ball of radius 1 with dents and flat faces.
static func stone_mesh(shape: int) -> ArrayMesh:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 10
	ball.rings = 5
	var arrays := ball.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.seed = SALT + shape
	noise.frequency = 0.55
	for i in points.size():
		var p := points[i]
		var grown := 1.0 + 0.55 * noise.get_noise_3dv(p * 1.6)
		points[i] = (p * grown).clamp(Vector3(-0.85, -0.8, -0.95), Vector3(0.95, 0.75, 0.8))
	arrays[Mesh.ARRAY_VERTEX] = points
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var tool := SurfaceTool.new()
	tool.create_from(made, 0)
	tool.generate_normals()
	return tool.commit()
