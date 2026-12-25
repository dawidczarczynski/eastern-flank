# gdlint: disable=max-public-methods
extends TestCase
## Building masses (TASK-194a): BuildingMass, BuildingFootprint and BuildingDefaults. Footprints
## are synthetic rings in the layer frame (x east, z south), outer counter-clockwise seen from
## above with north up; the cost test reads a real Suwałki layer chunk.

const SUWALKI_CHUNK := "res://data/maps/suwalki_tactical/chunk_4_4.res"
const EPS := 0.01
const L_HOUSE := [
	Vector2(0, 0), Vector2(6, 0), Vector2(6, -6), Vector2(12, -6), Vector2(12, -12), Vector2(0, -12)
]


## Rectangle `w` (along x before turning) by `d` metres, turned `angle_deg` counter-clockwise
## seen from above, outer winding.
static func _rect(
	w: float, d: float, angle_deg := 0.0, centre := Vector2.ZERO
) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Vector2 in [Vector2(-w, d), Vector2(w, d), Vector2(w, -d), Vector2(-w, -d)]:
		out.append(centre + (q * 0.5).rotated(-deg_to_rad(angle_deg)))
	return out


## A ring given as corners in the order east along the south side first (counter-clockwise).
static func _ring(corners: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q: Vector2 in corners:
		out.append(q)
	return out


## One building: `spec` keys rings (Array of PackedVector2Array), id, type (name), levels,
## height_dm, roof (shape name), flags.
static func _geometry(specs: Array) -> BuildingGeometry:
	var tags := BuildingTags.shipped()
	var g := BuildingGeometry.new()
	var ids := PackedInt64Array()
	var types := PackedByteArray()
	var flags := PackedByteArray()
	var levels := PackedByteArray()
	var zeros := PackedByteArray()
	var roofs := PackedByteArray()
	var heights := PackedInt32Array()
	var colours := PackedInt32Array()
	var counts := PackedInt32Array()
	var sizes := PackedInt32Array()
	var points := PackedVector2Array()
	for k in specs.size():
		var spec: Dictionary = specs[k]
		ids.append(spec.get("id", (5000 + k) * 1024))
		types.append(tags.type_id(spec.get("type", "")))
		flags.append(spec.get("flags", 0))
		levels.append(spec.get("levels", 0))
		zeros.append(0)
		roofs.append(tags.roof_shape_id(spec.get("roof", "")))
		heights.append(spec.get("height_dm", 0))
		colours.append(0)
		var rings: Array = spec["rings"]
		counts.append(rings.size())
		for ring: PackedVector2Array in rings:
			sizes.append(ring.size())
			points.append_array(ring)
	g.ids = ids
	g.types = types
	g.flags = flags
	g.levels = levels
	g.materials = zeros
	g.roof_shapes = roofs
	g.roof_materials = zeros
	g.heights_dm = heights
	g.roof_colours = colours
	g.ring_counts = counts
	g.ring_sizes = sizes
	g.points = points
	return g


static func _build(spec: Dictionary, lod := 0) -> Dictionary:
	return BuildingMass.build(_geometry([spec]), 0, BuildingDefaults.shipped(), lod)


static func _box_of(vertices: PackedVector3Array) -> AABB:
	var box := AABB(vertices[0], Vector3.ZERO)
	for q in vertices:
		box = box.expand(q)
	return box


## Bounds of walls and roof (without the chimneys and the ridge cap).
static func _mass_box(mass: Dictionary) -> AABB:
	var all := PackedVector3Array(mass["walls"]["vertices"])
	all.append_array(mass["roof"]["vertices"])
	return _box_of(all)


static func _wall_ids(mass: Dictionary) -> Dictionary:
	var info: PackedFloat32Array = mass["walls"]["wall_info"]
	var seen := {}
	for k in range(0, info.size(), 4):
		seen[int(info[k])] = true
	return seen


## Sum of the triangle areas of a surface projected on the ground.
static func _plan_area(surface: Dictionary) -> float:
	var v: PackedVector3Array = surface["vertices"]
	var idx: PackedInt32Array = surface["indices"]
	var total := 0.0
	for k in range(0, idx.size(), 3):
		var a := Vector2(v[idx[k]].x, v[idx[k]].z)
		var b := Vector2(v[idx[k + 1]].x, v[idx[k + 1]].z)
		var c := Vector2(v[idx[k + 2]].x, v[idx[k + 2]].z)
		total += absf((b - a).cross(c - a)) * 0.5
	return total


func _near(a: float, b: float, tolerance := EPS) -> bool:
	return absf(a - b) <= tolerance


func test_the_shipped_defaults_are_well_formed() -> void:
	var d := BuildingDefaults.shipped()
	assert_eq(d.problem(), "")
	assert_eq(BuildingTags.shipped().problem(), "")


# --- Determinism ---------------------------------------------------------------------------------


func test_the_same_building_builds_the_same_arrays() -> void:
	var spec := {"rings": [_rect(12, 8, 23.0, Vector2(300, -40))], "type": "house"}
	var g := _geometry([spec, spec])
	var d := BuildingDefaults.shipped()
	var first := BuildingMass.build(g, 0, d)
	var again := BuildingMass.build(g, 0, d)
	assert_eq(again, first)
	assert_true(int(first["tris"]) > 0)


func test_another_id_changes_only_the_hashed_variants() -> void:
	var d := BuildingDefaults.shipped()
	var house := d.class_index("house")
	var shapes := {}
	var pitches := {}
	var first_walls := {}
	for k in 40:
		var mass := _build({"rings": [_rect(12, 8)], "type": "house", "id": (900 + k * 37) * 1024})
		var plan: Dictionary = mass["plan"]
		assert_eq(plan["class"], "house")
		assert_true(_near(plan["wall_height"], 6.0), str(plan["wall_height"]))
		var pitch: float = plan["pitch_deg"]
		assert_true(pitch >= d.pitch_min_deg[house] - EPS and pitch <= d.pitch_max_deg[house] + EPS)
		shapes[plan["roof_name"]] = true
		pitches[snappedf(pitch, 0.1)] = true
		# Walls below the eaves (the 4 ring walls, built first) are the same whatever the id.
		assert_eq(_wall_ids(mass).size(), 4)
		var walls := {}
		for key: String in ["vertices", "normals", "uvs", "wall_info"]:
			var values: Variant = mass["walls"][key]
			var per_vertex := 4 if key == "wall_info" else 1
			walls[key] = values.slice(0, 16 * per_vertex)
		walls["quads"] = (mass["walls"]["indices"] as PackedInt32Array).slice(0, 24)
		if first_walls.is_empty():
			first_walls = walls
		assert_eq(walls, first_walls, "the ring walls do not depend on the id")
	assert_eq(shapes.keys().size(), 2, "gabled and hipped both picked: %s" % str(shapes.keys()))
	assert_true(pitches.size() > 10, "pitches vary with the id")


# --- Heights ------------------------------------------------------------------------------------


func test_a_height_tag_beats_levels_and_the_default() -> void:
	var mass := _build(
		{"rings": [_rect(12, 6)], "type": "house", "levels": 4, "height_dm": 95, "roof": "gabled"}
	)
	var plan: Dictionary = mass["plan"]
	assert_true(_near(plan["ridge_height"], 9.5), str(plan["ridge_height"]))
	var rise: float = 3.0 * tan(deg_to_rad(plan["pitch_deg"]))
	assert_true(_near(plan["wall_height"], 9.5 - rise), str(plan["wall_height"]))
	assert_true(_near(_box_of(mass["roof"]["vertices"]).end.y, 9.5))
	# A tagged height lower than the roof keeps the lowest eaves.
	var low := _build({"rings": [_rect(12, 6)], "type": "house", "height_dm": 30, "roof": "gabled"})
	assert_true(_near(low["plan"]["wall_height"], BuildingDefaults.shipped().min_eaves_m))
	assert_true(_near(low["plan"]["ridge_height"], 3.0))


func test_levels_beat_the_type_default() -> void:
	var house := _build({"rings": [_rect(12, 6)], "type": "house", "levels": 3})
	assert_true(_near(house["plan"]["wall_height"], 9.0), str(house["plan"]["wall_height"]))
	var block := _build({"rings": [_rect(30, 12)], "type": "apartments", "levels": 4})
	assert_true(_near(block["plan"]["wall_height"], 3.8 + 3 * 3.0))
	var shop := _build({"rings": [_rect(20, 12)], "type": "retail", "levels": 1})
	assert_true(_near(shop["plan"]["wall_height"], 3.8))


func test_tagged_levels_are_plain_floors_outside_flats_and_shops() -> void:
	var barn := _build({"rings": [_rect(30, 12)], "type": "barn", "levels": 1})
	assert_true(_near(barn["plan"]["wall_height"], 3.0), str(barn["plan"]["wall_height"]))
	var hall := _build({"rings": [_rect(100, 80)], "type": "industrial", "levels": 2})
	assert_true(_near(hall["plan"]["wall_height"], 6.0), str(hall["plan"]["wall_height"]))
	var church := _build({"rings": [_rect(30, 12)], "type": "church", "levels": 3})
	assert_true(_near(church["plan"]["wall_height"], 9.0))
	var shed := _build({"rings": [_rect(5, 4)], "levels": 1})
	assert_true(_near(shed["plan"]["wall_height"], 3.0))


func test_without_tags_the_type_default_sets_the_height() -> void:
	assert_true(
		_near(_build({"rings": [_rect(12, 6)], "type": "house"})["plan"]["wall_height"], 6.0)
	)
	assert_true(
		_near(_build({"rings": [_rect(30, 12)], "type": "barn"})["plan"]["wall_height"], 6.0)
	)
	var small: Dictionary = _build({"rings": [_rect(30, 20)], "type": "warehouse"})["plan"]
	var big: Dictionary = _build({"rings": [_rect(100, 80)], "type": "industrial"})["plan"]
	var small_hall: float = small["wall_height"]
	var big_hall: float = big["wall_height"]
	assert_true(small_hall >= 7.0 and small_hall < big_hall and big_hall <= 9.0 + EPS)
	assert_true(_near(big_hall, 9.0), str(big_hall))


# --- Heuristic ----------------------------------------------------------------------------------


static func _class_of(area: float, aspect: float, type := "") -> String:
	var short := sqrt(area / aspect)
	return _build({"rings": [_rect(short * aspect, short)], "type": type})["plan"]["class"]


func test_the_footprint_heuristic_classes_vague_buildings() -> void:
	assert_eq(_class_of(20, 1.2), "shed")
	assert_eq(_class_of(100, 1.5), "house")
	assert_eq(_class_of(600, 4), "barn")
	assert_eq(_class_of(2000, 1.3), "hall")
	assert_eq(_class_of(800, 1.2), "apartments")
	assert_eq(_class_of(600, 4, "residential"), "barn", "residential is vague")
	var shed := _build({"rings": [_rect(5, 4)]})
	assert_eq(shed["plan"]["type"], BuildingTags.shipped().type_id("shed"))


func test_a_long_thin_vague_strip_is_a_low_shed_not_a_barn() -> void:
	# As the untagged 3.5 x 47 m strips of Suwałki chunk_4_4 (garage rows / lean-tos).
	var strip: Dictionary = _build({"rings": [_rect(47, 3.5, 20.0)]})["plan"]
	assert_eq(strip["class"], "shed")
	assert_true(float(strip["ridge_height"]) < 4.0, str(strip["ridge_height"]))
	var d := BuildingDefaults.shipped().duplicate() as BuildingDefaults
	d.strip_max_width_m = 3.0
	var g := _geometry([{"rings": [_rect(47, 3.5)]}])
	assert_eq(BuildingMass.build(g, 0, d)["plan"]["class"], "barn", "the width comes from data")
	# A tagged strip keeps its type.
	assert_eq(_build({"rings": [_rect(47, 3.5)], "type": "barn"})["plan"]["class"], "barn")


func test_far_from_the_layer_origin_a_polygon_roof_stays_on_its_footprint() -> void:
	# Kilometre coordinates in single-precision Vector2 once put hip apexes kilometres away.
	var pentagon := PackedVector2Array()
	var centre := Vector2(41234.5, -28765.3)
	for k in 5:
		pentagon.append(centre + Vector2(6, 0).rotated(-TAU * k / 5.0))
	var mass := _build({"rings": [pentagon], "type": "house", "roof": "hipped"})
	assert_true(mass["plan"]["polygon"])
	var box: AABB = mass["bounds"]
	assert_true(Vector2(box.get_center().x, box.get_center().z).distance_to(centre) < 1.5, str(box))
	assert_true(box.size.x < 12.5 and box.size.z < 12.5 and box.size.y < 15.0, str(box))
	var rect := BuildingFootprint.min_rect(_rect(12, 6, 33.0, centre))
	assert_true(rect.centre.distance_to(centre) <= 0.05 and absf(rect.half.x - 6.0) <= 0.05)


func test_an_explicit_type_is_never_overridden() -> void:
	assert_eq(_class_of(2000, 1.3, "house"), "house")
	assert_eq(_class_of(20, 1.2, "church"), "church")
	var tags := BuildingTags.shipped()
	var church := _build({"rings": [_rect(5, 4)], "type": "church"})
	assert_eq(church["plan"]["type"], tags.type_id("church"))


func test_the_heuristic_thresholds_come_from_the_data() -> void:
	var d := BuildingDefaults.shipped().duplicate() as BuildingDefaults
	var g := _geometry([{"rings": [_rect(5, 4)]}])
	assert_eq(BuildingMass.build(g, 0, d)["plan"]["class"], "shed")
	d.shed_max_area_m2 = 10.0
	assert_eq(BuildingMass.build(g, 0, d)["plan"]["class"], "house")
	d.hall_min_area_m2 = 15.0
	assert_eq(BuildingMass.build(g, 0, d)["plan"]["class"], "hall")


# --- Walls --------------------------------------------------------------------------------------


func test_a_box_has_four_outward_walls() -> void:
	var mass := _build({"rings": [_rect(10, 8)], "type": "house", "height_dm": 60, "roof": "flat"})
	assert_eq(_wall_ids(mass).size(), 4)
	var walls: Dictionary = mass["walls"]
	var box := _box_of(walls["vertices"])
	assert_true(box.position.distance_to(Vector3(-5, 0, -4)) <= EPS, str(box))
	assert_true(box.size.distance_to(Vector3(10, 6, 8)) <= EPS, str(box))
	var vertices: PackedVector3Array = walls["vertices"]
	var normals: PackedVector3Array = walls["normals"]
	for k in vertices.size():
		var out := Vector2(vertices[k].x, vertices[k].z)
		var n := Vector2(normals[k].x, normals[k].z)
		assert_true(n.dot(out) > 0.0, "wall normal %s at %s faces out" % [n, out])
	_assert_front_faces(walls)


## Every triangle is clockwise seen from the side its normals face (Godot's front face).
func _assert_front_faces(surface: Dictionary) -> void:
	var v: PackedVector3Array = surface["vertices"]
	var n: PackedVector3Array = surface["normals"]
	var idx: PackedInt32Array = surface["indices"]
	for k in range(0, idx.size(), 3):
		var cross := (v[idx[k + 1]] - v[idx[k]]).cross(v[idx[k + 2]] - v[idx[k]])
		assert_true(cross.dot(n[idx[k]]) <= 1e-6, "triangle %d is a front face" % (k / 3))


func test_a_hole_gets_an_inward_wall_ring_and_no_roof() -> void:
	var outer := _rect(40, 40)
	var hole := _rect(20, 20)
	hole.reverse()
	var mass := _build({"rings": [outer, hole], "type": "apartments"})
	assert_eq(_wall_ids(mass).size(), 8)
	var walls: Dictionary = mass["walls"]
	var info: PackedFloat32Array = walls["wall_info"]
	var vertices: PackedVector3Array = walls["vertices"]
	var normals: PackedVector3Array = walls["normals"]
	for k in vertices.size():
		var at := Vector2(vertices[k].x, vertices[k].z)
		var n := Vector2(normals[k].x, normals[k].z)
		if int(info[k * 4]) >= 4:
			assert_true(at.length() < 15.0 and n.dot(at) < 0.0, "a courtyard wall faces in")
		else:
			assert_true(n.dot(at) > 0.0)
	var roof: Dictionary = mass["roof"]
	var rv: PackedVector3Array = roof["vertices"]
	var ri: PackedInt32Array = roof["indices"]
	for k in range(0, ri.size(), 3):
		var c := (rv[ri[k]] + rv[ri[k + 1]] + rv[ri[k + 2]]) / 3.0
		assert_false(absf(c.x) < 10.0 and absf(c.z) < 10.0, "no roof over the courtyard")


func test_wall_uvs_ids_and_azimuths() -> void:
	var ring := _ring(
		[
			Vector2(0, 0),
			Vector2(14, 0),
			Vector2(14, -6),
			Vector2(6, -6),
			Vector2(6, -12),
			Vector2(0, -12)
		]
	)
	var mass := _build({"rings": [ring], "type": "house", "roof": "flat", "height_dm": 70})
	var walls: Dictionary = mass["walls"]
	var info: PackedFloat32Array = walls["wall_info"]
	var v: PackedVector3Array = walls["vertices"]
	var n: PackedVector3Array = walls["normals"]
	var uv: PackedVector2Array = walls["uvs"]
	assert_eq(_wall_ids(mass).keys(), [0, 1, 2, 3, 4, 5])
	for k in v.size():
		var id := int(info[k * 4])
		var a := ring[id]
		var b := ring[(id + 1) % ring.size()]
		assert_true(_near(info[k * 4 + 2], a.distance_to(b)), "wall length")
		assert_true(_near(uv[k].y, v[k].y), "v = metres of height")
		assert_true(
			_near(uv[k].x, Vector2(v[k].x, v[k].z).distance_to(a)), "u = metres from the start"
		)
		assert_true(uv[k].x >= -EPS and uv[k].x <= info[k * 4 + 2] + EPS)
		var azimuth := atan2(n[k].x, -n[k].z)
		assert_true(absf(angle_difference(info[k * 4 + 1], azimuth)) <= EPS, "azimuth")
		assert_eq(int(info[k * 4 + 3]), 2, "floors")
	# Wall 0 runs east along the south side: it faces south (PI).
	assert_true(absf(angle_difference(info[1], PI)) <= EPS)


func test_roof_uvs_are_metres_in_the_roof_plane() -> void:
	var mass := _build({"rings": [_rect(12, 6, 30.0)], "type": "house", "roof": "hipped"})
	var roof: Dictionary = mass["roof"]
	var v: PackedVector3Array = roof["vertices"]
	var uv: PackedVector2Array = roof["uvs"]
	var idx: PackedInt32Array = roof["indices"]
	for k in range(0, idx.size(), 3):
		for e in 3:
			var i := idx[k + e]
			var j := idx[k + (e + 1) % 3]
			assert_true(_near(v[i].distance_to(v[j]), uv[i].distance_to(uv[j])))


func test_walls_and_roof_are_two_surfaces() -> void:
	for roof: String in ["gabled", "skillion", "hipped", "flat"]:
		var mass := _build({"rings": [_rect(12, 6)], "type": "house", "roof": roof})
		for key: String in ["walls", "roof"]:
			assert_true(mass.has(key))
		for q: Vector3 in mass["walls"]["normals"]:
			assert_true(absf(q.y) < 1e-6, "walls (gables too) are vertical")
		for q: Vector3 in mass["roof"]["normals"]:
			assert_true(q.y > 0.0, "the roof faces up")
		_assert_front_faces(mass["walls"])
		_assert_front_faces(mass["roof"])
		assert_eq(
			int(mass["tris"]),
			(
				(
					mass["walls"]["indices"].size()
					+ mass["roof"]["indices"].size()
					+ mass["details"]["indices"].size()
				)
				/ 3
			)
		)
	# Gable triangles are in the walls.
	var gabled := _build({"rings": [_rect(12, 6)], "type": "house", "roof": "gabled"})
	assert_eq(gabled["walls"]["indices"].size() / 3, 8 + 2)


# --- Roofs --------------------------------------------------------------------------------------


func test_roof_shapes_follow_the_tag_then_the_type() -> void:
	var expect := {
		"flat": "flat",
		"gabled": "gabled",
		"hipped": "hipped",
		"half_hipped": "hipped",
		"pyramidal": "pyramidal",
		"skillion": "skillion",
	}
	for tag: String in expect:
		var plan: Dictionary = _build({"rings": [_rect(12, 9)], "type": "house", "roof": tag})["plan"]
		assert_eq(plan["roof_name"], expect[tag], tag)
		assert_eq(plan["roof"], BuildingTags.shipped().roof_shape_id(expect[tag]))
	var d := BuildingDefaults.shipped()
	for k in 12:
		var id := (77 + k * 101) * 1024
		var house: Dictionary = _build(
			{"rings": [_rect(12, 9)], "type": "house", "id": id, "roof": "dome"}
		)["plan"]
		assert_true(house["roof_name"] in ["gabled", "hipped"], "unknown tag -> house default")
		assert_true(house["pitch_deg"] >= 30.0 - EPS and house["pitch_deg"] <= 45.0 + EPS)
		var barn: Dictionary = _build({"rings": [_rect(30, 12)], "type": "barn", "id": id})["plan"]
		assert_eq(barn["roof_name"], "gabled")
		assert_true(barn["pitch_deg"] >= 25.0 - EPS and barn["pitch_deg"] <= 35.0 + EPS)
		var block: Dictionary = _build({"rings": [_rect(30, 12)], "type": "apartments", "id": id})["plan"]
		assert_eq(block["roof_name"], "flat")
		var pitched_block: Dictionary = _build(
			{"rings": [_rect(30, 12)], "type": "apartments", "id": id, "roof": "hipped"}
		)["plan"]
		assert_true(_near(pitched_block["pitch_deg"], 5.0))
		var hall: Dictionary = _build({"rings": [_rect(60, 30)], "type": "industrial", "id": id})["plan"]
		assert_true(hall["roof_name"] in ["skillion", "flat"])
	assert_eq(d.roof_shapes[d.class_index("hall")], "skillion|flat")


func test_the_gable_ridge_runs_along_the_long_axis_at_any_rotation() -> void:
	for angle: float in [0.0, 17.0, 45.0, 90.0, 133.0, 271.5]:
		var centre := Vector2(120, -75)
		var mass := _build(
			{"rings": [_rect(12, 6, angle, centre)], "type": "house", "roof": "gabled"}
		)
		var plan: Dictionary = mass["plan"]
		var rects: Array = plan["rectangles"]
		assert_eq(rects.size(), 1)
		var axis: Vector2 = rects[0]["axis"]
		var long_dir := Vector2(1, 0).rotated(-deg_to_rad(angle))
		var off := rad_to_deg(acos(clampf(absf(axis.dot(long_dir)), 0.0, 1.0)))
		assert_true(off <= 1.0, "ridge %.2f deg off at %.1f deg" % [off, angle])
		assert_true((rects[0]["centre"] as Vector2).distance_to(centre) <= EPS)
		var rise := 3.0 * tan(deg_to_rad(plan["pitch_deg"]))
		assert_true(_near(plan["ridge_height"] - plan["wall_height"], rise))
		# The highest roof vertices lie on the centre line.
		var top: float = plan["ridge_height"]
		for q: Vector3 in mass["roof"]["vertices"]:
			if _near(q.y, top):
				var d := Vector2(q.x, q.z) - centre
				assert_true(absf(d.dot(Vector2(-long_dir.y, long_dir.x))) <= EPS, "ridge centred")


func test_the_roof_overhangs_the_walls() -> void:
	var house := _build({"rings": [_rect(10, 8)], "type": "house", "roof": "hipped"})
	var box := _box_of(house["roof"]["vertices"])
	assert_true(box.position.distance_to(Vector3(-5.4, box.position.y, -4.4)) <= EPS, str(box))
	assert_true(_near(box.size.x, 10.8) and _near(box.size.z, 8.8))
	var gabled := _build({"rings": [_rect(10, 8)], "type": "house", "roof": "gabled"})
	box = _box_of(gabled["roof"]["vertices"])
	assert_true(_near(box.size.x, 10.8) and _near(box.size.z, 8.8), str(box))
	var block := _build({"rings": [_rect(30, 12)], "type": "apartments"})
	box = _box_of(block["roof"]["vertices"])
	assert_true(_near(box.size.x, 30.2) and _near(box.size.z, 12.2), str(box))
	assert_true(_near(box.size.y, 0.0), "a flat roof")


# --- Decomposition ------------------------------------------------------------------------------


func test_an_l_house_is_two_rectangles_with_their_own_ridges() -> void:
	var mass := _build({"rings": [_ring(L_HOUSE)], "type": "house", "roof": "gabled"})
	var plan: Dictionary = mass["plan"]
	var rects: Array = plan["rectangles"]
	assert_eq(rects.size(), 2)
	assert_false(plan["polygon"])
	var main: Dictionary = rects[0]
	var annex: Dictionary = rects[1]
	var perpendicular := absf((main["axis"] as Vector2).dot(annex["axis"])) < 0.02
	assert_true(perpendicular or float(annex["rise"]) < float(main["rise"]) - EPS)
	assert_true(_near(float(main["half"].x), 6.0) and _near(float(main["half"].y), 3.0), str(main))
	# Both ridges are drawn (the annex's lower, TASK-194b).
	for rect: Dictionary in rects:
		var ridges := {}
		for q: Vector3 in mass["roof"]["vertices"]:
			if _near(q.y, float(plan["wall_height"]) + float(rect["rise"])):
				ridges[Vector2(snappedf(q.x, 0.01), snappedf(q.z, 0.01))] = true
		assert_true(ridges.size() >= 2, str(ridges.keys()))


func test_t_and_u_shapes_take_at_most_three_rectangles() -> void:
	var t := _ring(
		[
			Vector2(4, 0),
			Vector2(8, 0),
			Vector2(8, -8),
			Vector2(12, -8),
			Vector2(12, -14),
			Vector2(0, -14),
			Vector2(0, -8),
			Vector2(4, -8)
		]
	)
	var u := _ring(
		[
			Vector2(0, 0),
			Vector2(16, 0),
			Vector2(16, -12),
			Vector2(11, -12),
			Vector2(11, -5),
			Vector2(5, -5),
			Vector2(5, -12),
			Vector2(0, -12)
		]
	)
	for ring: PackedVector2Array in [t, u]:
		var plan: Dictionary = _build({"rings": [ring], "type": "house", "roof": "gabled"})["plan"]
		assert_false(plan["polygon"])
		var count: int = plan["rectangles"].size()
		assert_true(count >= 2 and count <= 3, str(count))


func test_a_pentagon_and_a_round_ring_get_a_polygon_roof() -> void:
	var pentagon := PackedVector2Array()
	var round := PackedVector2Array()
	for k in 5:
		pentagon.append(Vector2(8, 0).rotated(-TAU * k / 5.0))
	for k in 24:
		round.append(Vector2(9, 0).rotated(-TAU * k / 24.0) + Vector2(50, 50))
	for ring: PackedVector2Array in [pentagon, round]:
		for roof: String in ["gabled", "flat"]:
			var mass := _build({"rings": [ring], "type": "house", "roof": roof})
			var plan: Dictionary = mass["plan"]
			assert_true(plan["polygon"])
			assert_true(plan["roof_name"] in ["flat", "hipped"])
			var area := BuildingFootprint.area(ring)
			assert_true(absf(_plan_area(mass["roof"]) - area) <= 0.01 * area, "roof covers it")
			assert_eq(_wall_ids(mass).size(), ring.size())
	# A concave polygon that is no rectangle mix gets a flat roof.
	var arrow := _ring([Vector2(0, 0), Vector2(10, -5), Vector2(20, 0), Vector2(10, -15)])
	var plan: Dictionary = _build({"rings": [arrow], "type": "house"})["plan"]
	assert_true(plan["polygon"])
	assert_eq(plan["roof_name"], "flat")


func test_a_flat_roof_over_several_rectangles_is_one_polygon() -> void:
	for lod in 2:
		var mass := _build({"rings": [_ring(L_HOUSE)], "type": "house", "roof": "flat"}, lod)
		var plan: Dictionary = mass["plan"]
		assert_eq(plan["roof_name"], "flat")
		assert_eq(plan["rectangles"].size(), 2)
		var area := _plan_area(mass["roof"])
		assert_true(absf(area - 108.0) <= 1.08, "roof area %.2f at LOD%d" % [area, lod])
		for q: Vector3 in mass["roof"]["vertices"]:
			assert_true(_near(q.y, plan["wall_height"]))


func test_a_courtyard_block_has_a_flat_roof_around_the_hole() -> void:
	var hole := _rect(20, 20)
	hole.reverse()
	var mass := _build({"rings": [_rect(40, 40), hole], "type": "apartments"})
	assert_eq(mass["plan"]["roof_name"], "flat")
	var area := _plan_area(mass["roof"])
	assert_true(absf(area - 1200.0) <= 12.0, "roof area %.1f" % area)
	assert_true(_near(_box_of(mass["roof"]["vertices"]).size.x, 40.0))


func test_footprint_min_rect_and_convexity() -> void:
	var rect := BuildingFootprint.min_rect(_rect(12, 6, 33.0, Vector2(5, 5)))
	assert_true(_near(rect.half.x, 6.0) and _near(rect.half.y, 3.0))
	assert_true(rect.centre.distance_to(Vector2(5, 5)) <= EPS)
	assert_true(BuildingFootprint.is_convex(_rect(4, 3)))
	assert_false(BuildingFootprint.is_convex(_ring(L_HOUSE)))
	var l_rect := BuildingFootprint.min_rect(_ring(L_HOUSE))
	assert_eq(BuildingFootprint.decompose(_ring(L_HOUSE), l_rect).size(), 2)


# --- Bounds, degenerate, budgets, LOD1 ----------------------------------------------------------


static func _samples() -> Dictionary:
	return {
		"house": {"rings": [_rect(10, 8, 0.0, Vector2(30, 20))], "type": "house", "roof": "gabled"},
		"barn": {"rings": [_rect(30, 12, 0.0, Vector2(-50, 0))], "type": "barn"},
		"block": {"rings": [_rect(40, 12)], "type": "apartments"},
		"hall": {"rings": [_rect(60, 30)], "type": "industrial", "roof": "skillion"},
		"l_house": {"rings": [_ring(L_HOUSE)], "type": "house", "roof": "gabled"},
	}


func test_bounds_are_footprint_plus_overhang_and_the_ridge() -> void:
	var d := BuildingDefaults.shipped()
	for name: String in _samples():
		var spec: Dictionary = _samples()[name]
		var mass := _build(spec)
		var plan: Dictionary = mass["plan"]
		var o: float = d.overhangs_m[d.class_index(plan["class"])]
		if plan["roof_name"] == "flat":
			o = d.flat_overhang_m
		var ring: PackedVector2Array = spec["rings"][0]
		var foot := Rect2(ring[0], Vector2.ZERO)
		for q in ring:
			foot = foot.expand(q)
		var box := _mass_box(mass)
		var tol := 0.05
		assert_true(_near(box.position.x, foot.position.x - o, tol), "%s x %s" % [name, box])
		assert_true(_near(box.position.z, foot.position.y - o, tol), "%s z %s" % [name, box])
		assert_true(_near(box.size.x, foot.size.x + 2 * o, tol), "%s w %s" % [name, box])
		assert_true(_near(box.size.z, foot.size.y + 2 * o, tol), "%s d %s" % [name, box])
		assert_true(_near(box.position.y, 0.0, tol))
		assert_true(_near(box.end.y, plan["ridge_height"], tol), "%s h %s" % [name, box])
		assert_true(float(plan["ridge_height"]) >= float(plan["wall_height"]))


func test_a_skirt_extends_the_walls_below_the_ground() -> void:
	var g := _geometry([{"rings": [_rect(10, 8)], "type": "house"}])
	var mass := BuildingMass.build(g, 0, BuildingDefaults.shipped(), 0, 0.6)
	var walls := _box_of(mass["walls"]["vertices"])
	assert_true(_near(walls.position.y, -0.6), str(walls))
	assert_true(_near((mass["bounds"] as AABB).position.y, -0.6))


func test_degenerate_footprints_build_nothing_or_a_plain_mass() -> void:
	var cases := {
		"collinear": _ring([Vector2(0, 0), Vector2(5, 0), Vector2(10, 0)]),
		"tiny": _rect(1.5, 1.5),
		"two points": _ring([Vector2(0, 0), Vector2(5, 0)]),
		"one point": _ring([Vector2(3, 3)]),
		"duplicates":
		_ring(
			[
				Vector2(0, 0),
				Vector2(0, 0),
				Vector2(8, 0),
				Vector2(8, 0),
				Vector2(8, -6),
				Vector2(0, -6),
				Vector2(0, 0)
			]
		),
		"self-touching":
		_ring(
			[
				Vector2(0, 0),
				Vector2(5, 0),
				Vector2(5, -5),
				Vector2(10, -5),
				Vector2(10, -10),
				Vector2(5, -10),
				Vector2(5, -5),
				Vector2(0, -5)
			]
		),
		"clockwise": _ring([Vector2(0, 0), Vector2(0, -6), Vector2(8, -6), Vector2(8, 0)]),
	}
	for name: String in cases:
		var mass := _build({"rings": [cases[name]], "type": "house"})
		assert_true(mass.has("walls") and mass.has("roof") and mass.has("bounds"), name)
		var tris: int = mass["tris"]
		if name in ["collinear", "tiny", "two points", "one point"]:
			assert_eq(tris, 0, name)
		else:
			assert_true(tris > 0, name)
			_assert_front_faces(mass["walls"])
			_assert_front_faces(mass["roof"])
	var dup := _build({"rings": [cases["duplicates"]], "type": "house"})
	assert_eq(_wall_ids(dup).size(), 4)
	var cw := _build({"rings": [cases["clockwise"]], "type": "house", "roof": "flat"})
	var v: PackedVector3Array = cw["walls"]["vertices"]
	var n: PackedVector3Array = cw["walls"]["normals"]
	for k in v.size():
		assert_true(Vector2(n[k].x, n[k].z).dot(Vector2(v[k].x - 4, v[k].z + 3)) > 0.0)
	var point := _build(
		{
			"rings": [_ring([Vector2(1, 1)])],
			"type": "chimney",
			"flags": BuildingGeometry.FLAG_POINT,
			"height_dm": 300
		}
	)
	assert_true(point["tris"] > 0 and point["plan"]["round"], "a chimney point is a round mass")
	var house_point := _build(
		{"rings": [_ring([Vector2(1, 1)])], "type": "house", "flags": BuildingGeometry.FLAG_POINT}
	)
	assert_eq(house_point["tris"], 0)
	assert_eq((house_point["walls"]["vertices"] as PackedVector3Array).size(), 0)
	assert_eq((house_point["roof"]["indices"] as PackedInt32Array).size(), 0)


func test_triangle_budgets_at_lod0() -> void:
	var budgets := {"house": 120, "block": 200, "hall": 150, "barn": 120, "l_house": 120}
	var counts := {}
	for name: String in budgets:
		var tris: int = _build(_samples()[name])["tris"]
		counts[name] = tris
		assert_true(tris > 0 and tris <= budgets[name], "%s %d tris" % [name, tris])
	var hole := _rect(20, 20)
	hole.reverse()
	var courtyard: int = _build({"rings": [_rect(40, 40), hole], "type": "apartments"})["tris"]
	assert_true(courtyard <= 200, "courtyard %d" % courtyard)
	print("  LOD0 tris: %s, courtyard %d" % [counts, courtyard])


func test_lod1_is_boxes_and_the_same_roof() -> void:
	var counts := {}
	for name: String in _samples():
		var spec: Dictionary = _samples()[name]
		var full := _build(spec)
		var box := _build(spec, 1)
		var tris: int = box["tris"]
		counts[name] = tris
		if name != "l_house":
			assert_true(tris <= 24, "%s %d tris at LOD1" % [name, tris])
		var a := _mass_box(full)
		var b := _mass_box(box)
		assert_true(
			a.position.distance_to(b.position) <= 0.3 and a.end.distance_to(b.end) <= 0.3, name
		)
		assert_eq(box["plan"]["roof_name"], full["plan"]["roof_name"])
		assert_eq(box["plan"]["rectangles"].size(), full["plan"]["rectangles"].size(), name)
	assert_eq(_build(_samples()["l_house"], 1)["plan"]["rectangles"].size(), 2)
	print("  LOD1 tris: %s" % counts)


## An L-shaped plan keeps its walls at LOD1 (TASK-316): the same ids, azimuths, lengths and floors,
## so its windows and door stay where they are at the hand-over.
func test_an_l_house_has_the_same_walls_at_both_lods() -> void:
	for roof: String in ["gabled", "hipped", "flat"]:
		var spec := {"rings": [_ring(L_HOUSE)], "type": "house", "roof": roof}
		var sets: Array = []
		for lod in 2:
			var info: PackedFloat32Array = _build(spec, lod)["walls"]["wall_info"]
			var walls := {}
			var ids := {}
			for v in range(0, info.size(), 4):
				walls[info.slice(v, v + 4)] = true
				ids[info[v]] = true
			assert_eq(ids.size(), 6, "%s LOD%d" % [roof, lod])
			sets.append(walls.keys())
		assert_eq(sets[1], sets[0], roof)


## TASK-195a regression (LOD1 boxes were wound the other way round: their walls faced inwards
## and were culled, a house showed only its two far walls from inside): at LOD0 and LOD1 every
## wall triangle is a front face whose outward side leaves the footprint, for every sample and a
## rectangle at several turns.
func test_every_wall_faces_out_of_its_footprint_at_both_lods() -> void:
	var specs: Array = []
	for name: String in _samples():
		specs.append(_samples()[name])
	for angle in [0.0, 30.0, 90.0, 135.0, 200.0, 290.0]:
		specs.append({"rings": [_rect(10, 7, angle)], "type": "house", "roof": "gabled"})
		specs.append({"rings": [_rect(10, 7, angle)], "type": "house", "roof": "flat"})
	for spec: Dictionary in specs:
		var outer: PackedVector2Array = (spec["rings"] as Array)[0]
		for lod in 2:
			var walls: Dictionary = _build(spec, lod)["walls"]
			_assert_front_faces(walls)
			var v: PackedVector3Array = walls["vertices"]
			var idx: PackedInt32Array = walls["indices"]
			var faces := 0
			for k in range(0, idx.size(), 3):
				var a := v[idx[k]]
				# Godot's front face is clockwise: its outward normal is (c - a) x (b - a).
				var n := (v[idx[k + 2]] - a).cross(v[idx[k + 1]] - a)
				if n.length() < 1e-9 or absf(n.normalized().y) > 0.5:
					continue
				n = n.normalized()
				var mid := (a + v[idx[k + 1]] + v[idx[k + 2]]) / 3.0
				var ahead := Vector2(mid.x + n.x * 0.3, mid.z + n.z * 0.3)
				var behind := Vector2(mid.x - n.x * 0.3, mid.z - n.z * 0.3)
				assert_false(
					(
						Geometry2D.is_point_in_polygon(ahead, outer)
						and not Geometry2D.is_point_in_polygon(behind, outer)
					),
					"LOD %d wall at %s faces into its footprint" % [lod, mid]
				)
				faces += 1
			assert_true(faces >= 8, "LOD %d: %d wall triangles" % [lod, faces])


func test_lod1_of_polygon_plans_keeps_their_bounds_and_plan() -> void:
	var pentagon := PackedVector2Array()
	var round := PackedVector2Array()
	for k in 5:
		pentagon.append(Vector2(8, 0).rotated(-TAU * k / 5.0 + 0.3))
	for k in 24:
		round.append(Vector2(9, 0).rotated(-TAU * k / 24.0 + 0.1) + Vector2(50, 50))
	var hole := _rect(20, 20)
	hole.reverse()
	var cases := {
		"pentagon": {"rings": [pentagon], "type": "house", "roof": "gabled", "height_dm": 80},
		"pentagon flat": {"rings": [pentagon], "type": "house", "roof": "flat"},
		"round": {"rings": [round], "type": "house", "roof": "hipped", "height_dm": 90},
		"courtyard": {"rings": [_rect(40, 40), hole], "type": "apartments"},
	}
	for name: String in cases:
		var full := _build(cases[name])
		var low := _build(cases[name], 1)
		assert_true(int(low["tris"]) <= 24, "%s: %d tris at LOD1" % [name, low["tris"]])
		var a: AABB = full["bounds"]
		var b: AABB = low["bounds"]
		assert_true(
			a.position.distance_to(b.position) <= 0.3 and a.end.distance_to(b.end) <= 0.3,
			"%s: %s vs %s" % [name, a, b]
		)
		for key: String in ["wall_height", "ridge_height", "roof_name", "polygon"]:
			assert_eq(low["plan"][key], full["plan"][key], "%s %s" % [name, key])


# --- Threads and cost ---------------------------------------------------------------------------


static func _mixed(count: int) -> BuildingGeometry:
	var specs: Array = []
	var hole := _rect(20, 20, 0.0, Vector2(500, 500))
	hole.reverse()
	specs.append({"rings": [_rect(40, 40, 0.0, Vector2(500, 500)), hole], "type": "apartments"})
	for k in count - 1:
		var at := Vector2((k % 40) * 60.0, (k / 40) * 60.0)
		var angle := float(k * 13 % 180)
		match k % 6:
			0:
				specs.append({"rings": [_rect(4, 3.5, angle, at)]})
			1, 2:
				specs.append({"rings": [_rect(11, 8.5, angle, at)]})
			3:
				specs.append({"rings": [_rect(34, 12, angle, at)], "type": "barn"})
			4:
				var ring := PackedVector2Array()
				for q: Vector2 in L_HOUSE:
					ring.append(at + q)
				specs.append({"rings": [ring], "type": "house"})
			5:
				specs.append({"rings": [_rect(45, 14, angle, at)], "levels": 4})
	return _geometry(specs)


func test_threads_build_the_same_arrays() -> void:
	var source := _mixed(200)
	var packed := source.pack()
	# Fresh copies: the threads race the geometry's first decode and the defaults' type index.
	var g := BuildingGeometry.new()
	g.packed = packed
	var d := BuildingDefaults.shipped().duplicate() as BuildingDefaults
	var results: Array = []
	results.resize(source.count())
	var threads: Array[Thread] = []
	for t in 4:
		var thread := Thread.new()
		thread.start(_build_slice.bind(g, d, t, results))
		threads.append(thread)
	for thread in threads:
		thread.wait_to_finish()
	var sequential := BuildingGeometry.new()
	sequential.packed = packed
	var d2 := BuildingDefaults.shipped().duplicate() as BuildingDefaults
	for i in source.count():
		assert_eq(results[i], BuildingMass.build(sequential, i, d2), "building %d" % i)


func _build_slice(g: BuildingGeometry, d: BuildingDefaults, slot: int, results: Array) -> void:
	for i in range(slot, g.count(), 4):
		results[i] = BuildingMass.build(g, i, d)


func test_a_thousand_suwalki_buildings_build_within_budget() -> void:
	var chunk := (
		ResourceLoader.load(SUWALKI_CHUNK, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
	)
	assert_true(chunk != null and chunk.buildings != null)
	var b := chunk.buildings
	var d := BuildingDefaults.shipped()
	var picked := PackedInt32Array()
	var holed := -1
	for i in b.count():
		if b.ring_counts[i] > 1 and not b.is_point(i):
			holed = i
			break
	assert_true(holed >= 0, "a courtyard building in the chunk")
	picked.append(holed)
	var step := maxi(1, b.count() / 1000)
	var i := 0
	while picked.size() < 1000 and i < b.count():
		if not b.is_point(i):
			picked.append(i)
		i += step
	var classes := {}
	# The defaults' type index is built once per game (warmed on a synthetic building); the chunk
	# is loaded again, so its first decode and ring index are in the time.
	BuildingMass.build(_geometry([{"rings": [_rect(10, 8)]}]), 0, d)
	b = (
		(ResourceLoader.load(SUWALKI_CHUNK, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk)
		. buildings
	)
	# The first read decodes the whole chunk and builds its ring index (one cost per chunk, shared
	# by all its buildings): timed apart and charged per building of the chunk.
	var started := Time.get_ticks_usec()
	var count := b.count()
	b.rings(0)
	var decode_ms := (Time.get_ticks_usec() - started) / 1000.0
	started = Time.get_ticks_usec()
	var tris := 0
	for index in picked:
		var mass := BuildingMass.build(b, index, d)
		tris += int(mass["tris"])
		if not (mass["plan"] as Dictionary).is_empty():
			classes[mass["plan"]["class"]] = int(classes.get(mass["plan"]["class"], 0)) + 1
	var build_ms := (Time.get_ticks_usec() - started) / 1000.0 / picked.size()
	var ms := build_ms + decode_ms / count
	print(
		(
			(
				"  %d Suwalki buildings: %.3f ms each (build %.3f + chunk decode %.1f ms / %d buildings),"
				+ " %.1f tris each, classes %s"
			)
			% [picked.size(), ms, build_ms, decode_ms, count, float(tris) / picked.size(), classes]
		)
	)
	for name: String in ["shed", "house", "barn"]:
		assert_true(classes.has(name), "the mix has %s: %s" % [name, classes])
	# 0.3 ms before the extras (TASK-194b: chimneys and ridge caps, +60 % triangles, ~0.33 ms).
	assert_true(ms <= 0.4, "%.3f ms per building" % ms)
