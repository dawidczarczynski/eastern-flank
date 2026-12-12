class_name BuildingSheet
extends Node3D
## Sample sheet of the building masses (TASK-194b): 12 fixed buildings side by side on a flat
## ground plate, each labelled, seen from one fixed camera. Built from BuildingMass only, so it
## shows what the generator makes before anything draws it in the battle scene. Rendered with
## `SCREENSHOT_SCENE=buildings tools/screenshot.sh` (deterministic: fixed ids, no randomness).

const CELL_M := 46.0
const COLUMNS := 4
const GROUND_COLOUR := Color(0.42, 0.5, 0.3)
const WALL_COLOUR := Color(0.86, 0.82, 0.74)
const ROOF_COLOUR := Color(0.55, 0.24, 0.18)
const DETAIL_COLOUR := Color(0.36, 0.2, 0.16)
const CAMERA_FOV := 30.0
## Ids picked so the first house has chimneys and the second none (the id is the only seed).
const HOUSE_WITH_CHIMNEY_ID := 7011 * 1024
const HOUSE_PLAIN_ID := 7001 * 1024


## `name`, the specs of BuildingSheet.geometry (rings relative to the building's own centre).
static func samples() -> Array[Dictionary]:
	var courtyard_hole := _rect(18, 18)
	courtyard_hole.reverse()
	var all: Array[Dictionary] = [
		{
			"name": "house",
			"id": HOUSE_WITH_CHIMNEY_ID,
			"type": "house",
			"roof": "gabled",
			"rings": [_rect(11, 8)]
		},
		{
			"name": "house, plain",
			"id": HOUSE_PLAIN_ID,
			"type": "house",
			"roof": "hipped",
			"rings": [_rect(9, 7)]
		},
		{
			"name": "L-house",
			"id": 7003 * 1024,
			"type": "house",
			"roof": "gabled",
			"rings":
			[
				PackedVector2Array(
					[
						Vector2(-6, 6),
						Vector2(0, 6),
						Vector2(0, 0),
						Vector2(6, 0),
						Vector2(6, -6),
						Vector2(-6, -6)
					]
				)
			],
		},
		{"name": "barn", "id": 7004 * 1024, "type": "barn", "rings": [_rect(26, 11)]},
		{"name": "shed", "id": 7005 * 1024, "type": "shed", "rings": [_rect(5, 4)]},
		{
			"name": "block of flats",
			"id": 7006 * 1024,
			"type": "apartments",
			"rings": [_rect(40, 12)]
		},
		{
			"name": "courtyard block",
			"id": 7007 * 1024,
			"type": "apartments",
			"rings": [_rect(38, 38), courtyard_hole],
		},
		{"name": "hall", "id": 7008 * 1024, "type": "industrial", "rings": [_rect(40, 22)]},
		{
			"name": "silo, dome",
			"id": 7009 * 1024,
			"type": "silo",
			"roof": "dome",
			"flags": BuildingGeometry.FLAG_POINT,
			"rings": [PackedVector2Array([Vector2.ZERO])],
		},
		{
			"name": "silo, cone",
			"id": 7010 * 1024,
			"type": "silo",
			"roof": "cone",
			"flags": BuildingGeometry.FLAG_POINT,
			"rings": [PackedVector2Array([Vector2.ZERO])],
		},
		{
			"name": "water tower",
			"id": 7111 * 1024,
			"type": "water_tower",
			"flags": BuildingGeometry.FLAG_POINT,
			"rings": [PackedVector2Array([Vector2.ZERO])],
		},
		{
			"name": "factory chimney",
			"id": 7012 * 1024,
			"type": "chimney",
			"flags": BuildingGeometry.FLAG_POINT,
			"rings": [PackedVector2Array([Vector2.ZERO])],
		},
	]
	# The tall ones in the back row, so that they hide no label.
	var out: Array[Dictionary] = all.slice(8)
	out.append_array(all.slice(0, 8))
	return out


## Centre of sample `k` on the ground plate (x east, z south).
static func cell_centre(k: int) -> Vector2:
	var rows := ceili(float(samples().size()) / COLUMNS)
	var col := k % COLUMNS
	var row := k / COLUMNS
	return Vector2((col - (COLUMNS - 1) * 0.5) * CELL_M, (row - (rows - 1) * 0.5) * CELL_M)


## One BuildingGeometry holding the 12 samples placed on their cells.
static func geometry() -> BuildingGeometry:
	var tags := BuildingTags.shipped()
	var list := samples()
	var g := BuildingGeometry.new()
	var ids := PackedInt64Array()
	var types := PackedByteArray()
	var flags := PackedByteArray()
	var zeros := PackedByteArray()
	var roofs := PackedByteArray()
	var heights := PackedInt32Array()
	var colours := PackedInt32Array()
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for k in list.size():
		var spec := list[k]
		var at := cell_centre(k)
		ids.append(spec["id"])
		types.append(tags.type_id(spec["type"]))
		flags.append(spec.get("flags", 0))
		zeros.append(0)
		roofs.append(tags.roof_shape_id(spec.get("roof", "")))
		heights.append(0)
		colours.append(0)
		var rings: Array = spec["rings"]
		counts.append(rings.size())
		for ring: PackedVector2Array in rings:
			sizes.append(ring.size())
			for q in ring:
				points.append(q + at)
	g.ids = ids
	g.types = types
	g.flags = flags
	g.levels = zeros
	g.materials = zeros
	g.roof_shapes = roofs
	g.roof_materials = zeros
	g.heights_dm = heights
	g.roof_colours = colours
	g.ring_counts = counts
	g.ring_sizes = sizes
	g.points = points
	return g


## The 12 masses in sample order.
static func build_all() -> Array[Dictionary]:
	var g := geometry()
	var defaults := BuildingDefaults.shipped()
	var out: Array[Dictionary] = []
	for k in g.count():
		out.append(BuildingMass.build(g, k, defaults))
	return out


static func _rect(w: float, d: float) -> PackedVector2Array:
	return PackedVector2Array(
		[Vector2(-w, d) * 0.5, Vector2(w, d) * 0.5, Vector2(w, -d) * 0.5, Vector2(-w, -d) * 0.5]
	)


func _ready() -> void:
	_add_environment()
	_add_ground()
	var list := samples()
	var masses := build_all()
	var wall_material := _material(WALL_COLOUR)
	var materials := {
		"walls": wall_material, "roof": _material(ROOF_COLOUR), "details": _material(DETAIL_COLOUR)
	}
	for k in masses.size():
		var mass := masses[k]
		var mesh := ArrayMesh.new()
		for surface: String in ["walls", "roof", "details"]:
			var data: Dictionary = mass[surface]
			if (data["indices"] as PackedInt32Array).is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = data["vertices"]
			arrays[Mesh.ARRAY_NORMAL] = data["normals"]
			arrays[Mesh.ARRAY_TEX_UV] = data["uvs"]
			arrays[Mesh.ARRAY_INDEX] = data["indices"]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(mesh.get_surface_count() - 1, materials[surface])
		var instance := MeshInstance3D.new()
		instance.name = "Building%d" % k
		instance.mesh = mesh
		add_child(instance)
		var at := cell_centre(k)
		var label := Label3D.new()
		label.text = "%s\n%d tris" % [list[k]["name"], mass["tris"]]
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.no_depth_test = true
		label.pixel_size = 0.05
		label.font_size = 48
		label.outline_size = 12
		label.position = Vector3(at.x, 0.5, at.y + CELL_M * 0.5 - 6.0)
		add_child(label)
	_add_camera()


func _material(colour: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	material.roughness = 0.9
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func _add_ground() -> void:
	var rows := ceili(float(samples().size()) / COLUMNS)
	var plate := MeshInstance3D.new()
	var quad := PlaneMesh.new()
	quad.size = Vector2(COLUMNS * CELL_M + 4.0, rows * CELL_M + 4.0)
	plate.mesh = quad
	plate.position.y = -0.02
	plate.material_override = _material(GROUND_COLOUR)
	add_child(plate)


func _add_environment() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.74, 0.86)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.8, 0.9)
	environment.ambient_light_energy = 0.6
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)


func _add_camera() -> void:
	var camera := Camera3D.new()
	camera.fov = CAMERA_FOV
	camera.far = 800.0
	camera.current = true
	add_child(camera)
	camera.position = Vector3(0.0, 185.0, 235.0)
	camera.look_at(Vector3(0.0, 8.0, 0.0), Vector3.UP)
	# SCREENSHOT_SHEET_CLOSE=<sample index>[:<yaw degrees>]: a close-up of one building (roof
	# details); with a yaw, a low close view from that side (e.g. 90: along the ridge of the
	# west-east houses, the ridge cap's end at the gable).
	var parts := OS.get_environment("SCREENSHOT_SHEET_CLOSE").split(":")
	var close := parts[0]
	if close.is_valid_int() and close.to_int() < samples().size():
		var at := cell_centre(close.to_int())
		camera.position = Vector3(at.x, 20.0, at.y + 30.0)
		var aim := Vector3(at.x, 3.0, at.y)
		if parts.size() > 1 and parts[1].is_valid_float():
			var yaw := deg_to_rad(parts[1].to_float())
			camera.position = Vector3(at.x + sin(yaw) * 24.0, 12.0, at.y + cos(yaw) * 24.0)
			aim = Vector3(at.x, 6.0, at.y)
		camera.look_at(aim, Vector3.UP)
