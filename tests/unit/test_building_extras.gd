# gdlint: disable=max-public-methods
extends TestCase
## Building mass extras (TASK-194b): chimneys, ridge cap, annex step, silos, towers and stacks,
## `man_made` points and the 12-building sample sheet.

const Base := preload("res://tests/unit/test_building_mass.gd")
const POINT := BuildingGeometry.FLAG_POINT
## Sum of the triangles of the 12 sheet buildings (regression guard: change it on purpose only).
const SHEET_TRIS := 367


static func _house(id: int, extra := {}) -> Dictionary:
	var spec := {"rings": [Base._rect(11, 8)], "type": "house", "roof": "gabled", "id": id * 1024}
	spec.merge(extra, true)
	return spec


static func _point(type: String, id: int, extra := {}) -> Dictionary:
	var spec := {
		"rings": [PackedVector2Array([Vector2(30, -20)])],
		"type": type,
		"flags": POINT,
		"id": id * 1024
	}
	spec.merge(extra, true)
	return spec


static func _chimneys(mass: Dictionary) -> Array:
	return mass["plan"]["chimneys"]


## First id from `from` whose house has `count` chimneys.
static func _id_with(count: int, from := 1) -> int:
	for id in range(from, from + 400):
		if _chimneys(Base._build(_house(id))).size() == count:
			return id
	return -1


func test_a_share_of_houses_has_chimneys_by_id() -> void:
	var with := 0
	for id in 1000:
		if not _chimneys(Base._build(_house(id + 1))).is_empty():
			with += 1
	assert_true(with >= 550 and with <= 750, "%d of 1000 houses have a chimney" % with)


func test_the_same_id_gives_the_same_chimneys() -> void:
	var id := _id_with(2)
	assert_true(id > 0)
	var a := Base._build(_house(id))
	var b := Base._build(_house(id))
	assert_eq(_chimneys(a), _chimneys(b))
	assert_eq(a["walls"]["vertices"], b["walls"]["vertices"])
	assert_eq(_chimneys(a).size(), 2)


func test_sheds_barns_halls_and_blocks_have_no_chimneys() -> void:
	for type: String in ["shed", "barn", "industrial", "apartments"]:
		for id in 60:
			var spec := {"rings": [Base._rect(30, 12)], "type": type, "id": (id + 1) * 1024}
			assert_true(_chimneys(Base._build(spec)).is_empty(), "%s %d" % [type, id])


func test_flat_roofs_and_lod1_have_no_chimneys() -> void:
	var id := _id_with(1)
	assert_true(_chimneys(Base._build(_house(id, {"roof": "flat"}))).is_empty())
	assert_true(_chimneys(Base._build(_house(id), 1)).is_empty())
	assert_true(_chimneys(Base._build(_house(id, {"roof": "skillion"}))).is_empty())


func test_a_chimney_stands_on_the_ridge_roof_surface() -> void:
	var checked := 0
	for id in range(1, 120):
		for roof: String in ["gabled", "hipped"]:
			var mass := Base._build(_house(id, {"roof": roof}))
			var plan: Dictionary = mass["plan"]
			var main: Dictionary = plan["rectangles"][0]
			var hy: float = main["half"].y
			var surface: float = plan["wall_height"] + main["rise"]
			for chimney: Dictionary in _chimneys(mass):
				var d: Vector2 = chimney["centre"] - main["centre"]
				var half: float = chimney["half"]
				assert_true(absf(d.dot(main["axis"])) + half <= main["half"].x, "inside the roof")
				assert_true(
					absf(d.dot(Vector2(-main["axis"].y, main["axis"].x))) < 0.01, "on the ridge"
				)
				var plane: float = surface - half * float(main["rise"]) / hy
				assert_true(absf(chimney["base_y"] - plane) <= 0.05, "base on the roof plane")
				var above: float = chimney["top_y"] - surface
				assert_true(above >= 1.0 - 0.01 and above <= 1.5 + 0.01, "height %f" % above)
				assert_true(absf(d.dot(main["axis"])) > 0.1, "off the middle")
				checked += 1
	assert_true(checked > 100, "%d chimneys checked" % checked)


func test_an_l_house_puts_its_chimney_on_the_main_body() -> void:
	var checked := 0
	for id in range(1, 80):
		var mass := Base._build(
			{
				"rings": [Base._ring(Base.L_HOUSE)],
				"type": "house",
				"roof": "gabled",
				"id": id * 1024
			}
		)
		var main: Dictionary = mass["plan"]["rectangles"][0]
		for chimney: Dictionary in _chimneys(mass):
			var d: Vector2 = chimney["centre"] - main["centre"]
			assert_true(absf(d.dot(main["axis"])) < main["half"].x)
			checked += 1
	assert_true(checked > 0)


func test_the_ridge_cap_is_a_thin_strip_on_the_ridge() -> void:
	var mass := Base._build(_house(_id_with(0)))
	var plan: Dictionary = mass["plan"]
	var roof: PackedVector3Array = mass["details"]["vertices"]
	var crest := 0
	var main: Dictionary = plan["rectangles"][0]
	var top: float = plan["wall_height"] + main["rise"] + BuildingExtras.CAP_HEIGHT_M
	for q in roof:
		if absf(q.y - top) < 1e-3:
			crest += 1
	assert_eq(crest, 6, "the cap crest: two slope faces and the two ends")
	assert_true(absf(plan["ridge_height"] + BuildingExtras.CAP_HEIGHT_M - top) < 0.2)
	var plain := Base._build(_house(_id_with(0)), 1)
	assert_true(plain["tris"] <= 24)
	assert_true((plain["details"]["indices"] as PackedInt32Array).is_empty(), "no cap at LOD1")


## TASK-195a playtest regression (the cap stood clear of the slopes as an open box: holes at its
## ends): the cap of a gabled and a hipped roof at several turns hugs the roof (every vertex at most
## 0.15 m above the roof surface, none below it), is closed at both ends of the ridge, faces out
## (front faces, normals away from the ridge line) and ends where the roof ends.
func test_the_ridge_cap_hugs_the_slopes_and_is_closed() -> void:
	var eaves := 3.0
	var rise := 2.5
	var overhang := 0.4
	for shape: BuildingMass.Roof in [BuildingMass.Roof.GABLED, BuildingMass.Roof.HIPPED]:
		for angle in [0.0, 35.0, 90.0, 160.0, 250.0]:
			var axis := Vector2.RIGHT.rotated(deg_to_rad(angle))
			var box := BuildingFootprint.Box.new(Vector2(12.0, -7.0), axis, Vector2(6.0, 4.0))
			var surface := BuildingMass.Surface.new(false)
			BuildingExtras.ridge_cap(surface, box, shape, eaves, rise, overhang)
			var cap := surface.to_dict()
			Base.new()._assert_front_faces(cap)
			var v: PackedVector3Array = cap["vertices"]
			var n: PackedVector3Array = cap["normals"]
			var idx: PackedInt32Array = cap["indices"]
			assert_eq(idx.size() / 3, 6, "6 triangles")
			var reach := (
				box.half.x + overhang
				if shape == BuildingMass.Roof.GABLED
				else box.half.x - box.half.y
			)
			var ends := [0, 0]
			for q in v:
				var d := Vector2(q.x, q.z) - box.centre
				var along := d.dot(axis)
				var off := absf(d.dot(box.across()))
				var roof_y := eaves + rise - off * rise / box.half.y
				assert_true(q.y >= roof_y - 1e-4, "vertex %s under the roof" % q)
				assert_true(
					q.y - roof_y <= 0.15, "vertex %s %.2f m above the roof" % [q, q.y - roof_y]
				)
				assert_true(absf(along) <= reach + 1e-4, "vertex %s past the ridge end" % q)
			for k in range(0, idx.size(), 3):
				var mid := (v[idx[k]] + v[idx[k + 1]] + v[idx[k + 2]]) / 3.0
				var face := n[idx[k]]
				var d := Vector2(mid.x, mid.z) - box.centre
				var along := d.dot(axis)
				if absf(Vector2(face.x, face.z).dot(axis)) > 0.9:
					# An end face: at the end of the ridge, facing away from the middle.
					assert_true(absf(absf(along) - reach) < 1e-3, "end face at the ridge end")
					assert_true(Vector2(face.x, face.z).dot(axis) * along > 0.0, "end faces out")
					ends[0 if along < 0.0 else 1] += 1
				else:
					var off := d.dot(box.across())
					assert_true(
						Vector2(face.x, face.z).dot(box.across()) * off > 0.0, "slope faces out"
					)
					assert_true(face.y > 0.0, "slope faces up")
			assert_eq(ends, [1, 1], "both ends closed (shape %d, %s deg)" % [shape, angle])


func test_the_cap_adds_at_most_twelve_triangles() -> void:
	for roof: String in ["gabled", "hipped"]:
		var id := _id_with(0)
		var mass := Base._build(_house(id, {"roof": roof}))
		var cap: int = mass["details"]["indices"].size() / 3
		assert_true(cap <= 12 and cap > 0, "%s cap tris %d" % [roof, cap])


func test_an_l_house_annex_has_a_lower_ridge_that_meets_the_main_roof() -> void:
	for id in range(1, 40):
		var mass := Base._build(
			{
				"rings": [Base._ring(Base.L_HOUSE)],
				"type": "house",
				"roof": "gabled",
				"id": id * 1024
			}
		)
		var plan: Dictionary = mass["plan"]
		var main: Dictionary = plan["rectangles"][0]
		var annex: Dictionary = plan["rectangles"][1]
		assert_true(annex["rise"] <= main["rise"] - 0.5 + 1e-4, "annex ridge lower (id %d)" % id)
		# The end of the annex ridge nearest the main body must not lie inside the main roof.
		var across := Vector2(-main["axis"].y, main["axis"].x)
		for end: float in [-1.0, 1.0]:
			var p: Vector2 = (
				annex["centre"] + annex["axis"] * annex["half"].x * end - main["centre"]
			)
			if absf(p.dot(main["axis"])) > main["half"].x or absf(p.dot(across)) > main["half"].y:
				continue
			var main_height: float = main["rise"] * (1.0 - absf(p.dot(across)) / main["half"].y)
			assert_true(
				main_height - annex["rise"] <= 0.1, "ridge end inside the main roof, id %d" % id
			)


func test_bounds_include_the_chimney_tops() -> void:
	var mass := Base._build(_house(_id_with(2)))
	var top := 0.0
	for chimney: Dictionary in _chimneys(mass):
		top = maxf(top, chimney["top_y"])
	assert_true(top > float(mass["plan"]["ridge_height"]) + 0.9)
	assert_true(absf((mass["bounds"] as AABB).end.y - top) < 1e-3, "bounds reach the chimney top")


func test_two_chimneys_never_overlap() -> void:
	for id in range(1, 300):
		for width: float in [3.2, 4.0, 11.0]:
			var mass := Base._build(
				{
					"rings": [Base._rect(width, 2.5)],
					"type": "house",
					"roof": "gabled",
					"id": id * 1024
				}
			)
			var list := _chimneys(mass)
			if list.size() == 2:
				var gap: float = (list[0]["centre"] as Vector2).distance_to(list[1]["centre"])
				assert_true(gap >= 0.5 - 1e-4, "id %d width %f gap %f" % [id, width, gap])


func test_triangle_budgets_with_extras() -> void:
	var two := Base._build(_house(_id_with(2)))
	assert_true(two["tris"] <= 120, "house with 2 chimneys %d" % two["tris"])
	var l_house := Base._build(
		{"rings": [Base._ring(Base.L_HOUSE)], "type": "house", "roof": "gabled", "id": _id_with(2)}
	)
	assert_true(l_house["tris"] <= 120, "L-house %d" % l_house["tris"])
	for id in range(1, 60):
		assert_true(Base._build(_house(id), 1)["tris"] <= 24)


func test_a_silo_is_a_twelve_segment_cylinder_with_a_dome_or_cone() -> void:
	for roof: String in ["dome", "cone"]:
		var mass := Base._build(_point("silo", 5, {"roof": roof}))
		assert_true(mass["tris"] > 0 and mass["tris"] <= 60, "%s %d tris" % [roof, mass["tris"]])
		assert_eq(Base._wall_ids(mass).size(), 12)
		assert_eq(mass["plan"]["roof_name"], roof)
		var box: AABB = mass["bounds"]
		assert_true(absf(box.size.x - 8.0) < 0.01, "radius 4 m")
		assert_true(
			absf(box.get_center().x - 30.0) < 0.01 and absf(box.get_center().z + 20.0) < 0.01
		)
		assert_true(mass["plan"]["wall_height"] >= 12.0 and mass["plan"]["wall_height"] <= 25.0)
		assert_true(box.size.y > mass["plan"]["wall_height"], "a top above the wall")


func test_silo_uvs_are_metres_around_and_up() -> void:
	var mass := Base._build(_point("silo", 5))
	var uvs: PackedVector2Array = mass["walls"]["uvs"]
	var v: PackedVector3Array = mass["walls"]["vertices"]
	var chord := 2.0 * 4.0 * sin(PI / 12.0)
	var max_u := 0.0
	for k in uvs.size():
		assert_true(absf(uvs[k].y - v[k].y) < 1e-4, "v is height")
		max_u = maxf(max_u, uvs[k].x)
	assert_true(absf(max_u - 12.0 * chord) < 0.01, "u runs once around: %f" % max_u)


func test_silo_height_comes_from_the_tag_or_the_hash() -> void:
	assert_eq(Base._build(_point("silo", 5, {"height_dm": 180}))["plan"]["wall_height"], 18.0)
	var low := INF
	var high := 0.0
	for id in 200:
		var h: float = Base._build(_point("silo", id + 1))["plan"]["wall_height"]
		low = minf(low, h)
		high = maxf(high, h)
	assert_true(low >= 12.0 and high <= 25.0 and high - low > 8.0, "%f..%f" % [low, high])
	var dome := 0
	for id in 200:
		if Base._build(_point("storage_tank", id + 1))["plan"]["roof_name"] == "dome":
			dome += 1
	assert_true(dome > 60 and dome < 140, "the top is a hash: %d domes of 200" % dome)


func test_tank_types_are_silos() -> void:
	for type: String in ["storage_tank", "slurry_tank", "digester"]:
		var mass := Base._build(_point(type, 3))
		assert_eq(mass["plan"]["class"], "silo")
		assert_true(mass["tris"] <= 60)


func test_a_silo_footprint_takes_its_radius_from_the_area() -> void:
	var circle := PackedVector2Array()
	for k in 24:
		circle.append(Vector2(6, 0).rotated(-TAU * k / 24.0))
	var mass := Base._build({"rings": [circle], "type": "silo", "id": 9 * 1024})
	assert_true(absf(mass["bounds"].size.x - 12.0) < 0.5, "%f" % mass["bounds"].size.x)
	assert_true(mass["tris"] <= 60 and mass["plan"]["class"] == "silo")


func test_a_tower_is_a_tapered_eight_segment_cylinder() -> void:
	var mass := Base._build(_point("tower", 4))
	assert_true(mass["tris"] > 0 and mass["tris"] <= 80, "%d" % mass["tris"])
	assert_eq(Base._wall_ids(mass).size(), 8)
	var top := 0.0
	var base := 0.0
	var h: float = mass["plan"]["wall_height"]
	for q: Vector3 in mass["walls"]["vertices"]:
		var r := Vector2(q.x - 30.0, q.z + 20.0).length()
		if absf(q.y - h) < 1e-3:
			top = maxf(top, r)
		elif absf(q.y) < 1e-3:
			base = maxf(base, r)
	assert_true(top < base and top > 0.0, "tapered %f -> %f" % [base, top])


func test_a_chimney_stack_is_forty_metres_from_1_5_to_1_0_radius() -> void:
	var mass := Base._build(_point("chimney", 4))
	assert_eq(mass["plan"]["wall_height"], 40.0)
	assert_true(mass["tris"] <= 80)
	var top := 0.0
	var base := 0.0
	for q: Vector3 in mass["walls"]["vertices"]:
		var r := Vector2(q.x - 30.0, q.z + 20.0).length()
		if absf(q.y - 40.0) < 1e-3:
			top = maxf(top, r)
		elif absf(q.y) < 1e-3:
			base = maxf(base, r)
	assert_true(absf(base - 1.5) < 0.01 and absf(top - 1.0) < 0.01, "%f %f" % [base, top])
	assert_eq(Base._build(_point("chimney", 4, {"height_dm": 650}))["plan"]["wall_height"], 65.0)


func test_a_water_tower_has_a_tank_twice_as_wide_and_six_metres_high() -> void:
	var mass := Base._build(_point("water_tower", 4))
	assert_true(mass["tris"] > 0 and mass["tris"] <= 80, "%d" % mass["tris"])
	var plain := Base._build(_point("tower", 4))
	assert_true(absf(mass["bounds"].size.x - 2.0 * plain["bounds"].size.x) < 0.05)
	var shaft: float = mass["plan"]["wall_height"]
	assert_true(mass["bounds"].end.y > shaft + 6.0)


func test_points_differ_only_by_their_hashed_variants() -> void:
	var a := Base._build(_point("silo", 11, {"roof": "dome"}))
	var b := Base._build(_point("silo", 12, {"roof": "dome"}))
	assert_eq(a["bounds"].size.x, b["bounds"].size.x)
	assert_eq(a["bounds"].position.x, b["bounds"].position.x)
	assert_eq(a["plan"]["radius"], b["plan"]["radius"])
	assert_true(a["plan"]["wall_height"] != b["plan"]["wall_height"])


func test_a_point_never_makes_a_house() -> void:
	for type: String in ["house", "", "barn", "apartments"]:
		assert_eq(Base._build(_point(type, 3))["tris"], 0, type)


func test_round_masses_at_lod1_are_cheaper() -> void:
	for type: String in ["silo", "tower", "chimney", "water_tower"]:
		var full: int = Base._build(_point(type, 3))["tris"]
		var cheap: int = Base._build(_point(type, 3), 1)["tris"]
		assert_true(cheap > 0 and cheap < full, "%s %d -> %d" % [type, full, cheap])


func test_the_sample_sheet_builds_twelve_masses() -> void:
	var started := Time.get_ticks_usec()
	var masses := BuildingSheet.build_all()
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	assert_eq(masses.size(), 12)
	var total := 0
	for mass in masses:
		assert_true(
			mass["tris"] > 0 and not (mass["walls"]["vertices"] as PackedVector3Array).is_empty()
		)
		total += mass["tris"]
	print("  sheet: %d tris, %.1f ms" % [total, ms])
	assert_eq(total, SHEET_TRIS)
	assert_true(ms < 50.0, "%.1f ms" % ms)
	assert_false(_chimneys(masses[4]).is_empty(), "the first house has a chimney")
	assert_true(_chimneys(masses[5]).is_empty(), "the second house has none")
