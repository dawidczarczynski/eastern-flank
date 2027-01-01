# gdlint: disable=max-public-methods
extends TestCase
## The buildings of the battle look (TASK-317d) on single plans: U- and L-shaped blocks, a block
## with a courtyard, a row of houses, a garage, a short wall, neighbours wall to wall, a high
## building without a tagged roof; and the shader's grid evaluated against SceneFacade on random
## walls.

const Mass := preload("res://tests/unit/test_building_mass.gd")
const SCENE := "res://assets/shaders/building_scene.gdshaderinc"

static var _look: SceneBuildings


## Building plans laid out as one battle's.
class Town:
	extends RefCounted
	var buildings: BuildingSet
	var meshes: BuildingMeshes
	var parts: SceneParts

	func free_parts() -> void:
		parts.free()


func before_all() -> void:
	_look = SceneBuildings.shipped()


func after_all() -> void:
	_look = null
	MapScale.reset()


func _town(specs: Array, look: SceneBuildings = _look) -> Town:
	var town := Town.new()
	town.buildings = BuildingSet.make(Mass._geometry(specs), Vector2.ZERO, false)
	var flat := func(_x: float, _z: float) -> float: return 0.0
	town.meshes = BuildingMeshes.new(
		town.buildings, BuildingGround.new(town.buildings, null, flat), look
	)
	town.parts = SceneParts.new()
	town.parts.setup(_look, town.meshes)
	return town


## {"plan", "walls" (SceneParts.walls_of), "set", "rows"} of building `i`.
func _planned(town: Town, i := 0) -> Dictionary:
	var mass := BuildingMass.build(
		town.buildings.geometry, i, BuildingDefaults.shipped(), 0, 1.0, _look.flat_from_storeys
	)
	var set_name := town.meshes.facade_set(i, mass["plan"])
	var rows := SceneParts.Rows.new()
	rows.u = town.buildings.units_per_m
	town.parts.plan_building(rows, i)
	return {
		"plan": mass["plan"],
		"set": set_name,
		"walls": town.parts.walls_of(mass, i, set_name),
		"rows": rows,
	}


## [centre of the foot, y, size, axis] in metres of the boxes of `kind` in `list` (Rows.box).
func _boxes(rows: SceneParts.Rows, list: PackedFloat32Array, kind: int) -> Array:
	var out := []
	for k in range(0, list.size(), SceneParts.FLOATS):
		if int(list[k + 16]) != kind:
			continue
		var x := Vector2(list[k], list[k + 8]) / rows.u
		var z := Vector2(list[k + 2], list[k + 10]) / rows.u
		(
			out
			. append(
				[
					Vector2(list[k + 3], list[k + 11]) / rows.u,
					(list[k + 7] - rows.base) / rows.u,
					Vector3(x.length(), list[k + 5] / rows.u, z.length()),
					x.normalized(),
				]
			)
		)
	return out


func _corners(box: Array) -> PackedVector2Array:
	var x: Vector2 = box[3] * (0.5 * (box[2] as Vector3).x)
	var z := Vector2(-(box[3] as Vector2).y, (box[3] as Vector2).x) * (0.5 * (box[2] as Vector3).z)
	return PackedVector2Array([box[0] - x - z, box[0] + x - z, box[0] + x + z, box[0] - x + z])


func _doors(planned: Dictionary) -> int:
	var plan: Dictionary = planned["plan"]
	var doors := 0
	for w: Dictionary in planned["walls"]:
		var lay := SceneFacade.layout(
			w["length"], plan["wall_height"], int(plan["floors"]), w["pattern"], _look
		)
		for column in int(lay["columns"]):
			var kind := SceneFacade.kind_at(w["pattern"], column, 0, lay, w["door"], _look)
			var style := int(_look.kinds[kind][SceneBuildings.K_STYLE])
			doors += int(style == SceneBuildings.Style.DOOR)
	return doors


func _near(a: float, b: float, tolerance: float, what := "") -> void:
	assert_true(absf(a - b) <= tolerance, "%s: %f, expected %f" % [what, a, b])


static func _u_block() -> PackedVector2Array:
	return Mass._ring(
		[
			Vector2(-30, 20),
			Vector2(-18, 20),
			Vector2(-18, -8),
			Vector2(18, -8),
			Vector2(18, 20),
			Vector2(30, 20),
			Vector2(30, -20),
			Vector2(-30, -20)
		]
	)


# --- the shader's grid ---


## The layout, the kind of every column on every storey (door column and ground floor included) and
## the lit windows as the shader's own lines give them, against the twin.
func test_the_shaders_grid_is_the_twins() -> void:
	var text := FileAccess.get_file_as_string(SCENE)
	for block: String in [
		SceneFacade.SHADER_LAYOUT,
		SceneFacade.SHADER_KIND,
		SceneFacade.SHADER_GROUND,
		SceneFacade.SHADER_LIT
	]:
		assert_eq(text.count(block), 1, block)
	var uniforms := SceneFacade.uniforms(_look)
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	var overridden := 0
	var doors := 0
	for number in _look.patterns.size():
		var pattern: Vector4 = uniforms[&"scene_pattern_a"][number]
		var more: Vector4 = uniforms[&"scene_pattern_b"][number]
		var floors := rng.randi_range(1, 11)
		var values := {
			"wall_len": rng.randf_range(2.4, 60.0),
			"wanted": pattern.z,
			"eaves": 1.5 + 2.9 * floors,
			"base": more.x,
			"attic": more.y,
			"floors": float(floors),
			"length_n": pattern.y,
		}
		_run(SceneFacade.SHADER_LAYOUT, values)
		var lay := SceneFacade.layout(values["wall_len"], values["eaves"], floors, number, _look)
		var note := "pattern %d, %.2f m" % [number, values["wall_len"]]
		assert_eq(int(values["n"]), int(lay["columns"]), note)
		_near(values["pitch"], lay["pitch"], 1e-4, note)
		_near(values["storey"], lay["storey"], 1e-4, note)
		assert_eq(int(values["shift"]), int(lay["shift"]), note)
		var columns := int(lay["columns"])
		var door := rng.randi_range(0, columns - 1) if number % 2 == 0 else SceneFacade.NO_DOOR
		for column in columns:
			for row in mini(floors, 3):
				(
					values
					. merge(
						{
							"pattern": pattern,
							"door": float(door),
							"column": float(column),
							"row": float(row),
							"scene_kind_c": uniforms[&"scene_kind_c"],
						},
						true
					)
				)
				var upper := _shader_kind(values)
				values["kind"] = upper
				_run_if(SceneFacade.SHADER_GROUND, values)
				overridden += int(int(values["kind"]) != upper)
				doors += int(column == door)
				var twin := SceneFacade.kind_at(number, column, row, lay, door, _look)
				assert_eq(int(values["kind"]), twin, "%s, column %d, row %d" % [note, column, row])
	assert_true(overridden > 20, "ground floors differ: %d" % overridden)
	assert_true(doors > 20, "door columns: %d" % doors)


## The shader's own line decides which windows are lit: 5 to 10 % of them.
func test_a_few_windows_are_lit() -> void:
	var expression := Expression.new()
	var names := PackedStringArray(["column", "row", "wall_id", "own", "scene_shares"])
	var code := SceneFacade.SHADER_LIT.replace("+ seed * 53.0", "+ vec2(own * 53.0, own * 53.0)")
	assert_eq(expression.parse(code, names), OK, expression.get_error_text())
	var lit := 0
	var all := 0
	for building in 40:
		var seed := BuildingLod.phase(1000 + building * 77)
		for wall in 4:
			for column in 12:
				for row in 5:
					all += 1
					var inputs := [
						float(column),
						float(row),
						float(wall),
						seed,
						Vector4(0, _look.lit_share, 0, 0)
					]
					lit += int(float(expression.execute(inputs, self)) > 0.5)
	assert_false(expression.has_execute_failed())
	assert_false(FileAccess.get_file_as_string(SCENE).contains("TIME"))
	var share := float(lit) / all
	assert_true(share >= 0.05 and share <= 0.1, "lit share %.3f" % share)


# The functions the evaluated lines call.
func mod(a: float, b: float) -> float:
	return fposmod(a, b)


func vec2(x: float, y: float) -> Vector2:
	return Vector2(x, y)


func step(edge: float, x: float) -> float:
	return 0.0 if x < edge else 1.0


func scene_column(at: int) -> float:
	var columns: PackedVector4Array = SceneFacade.uniforms(_look)[&"scene_columns"]
	@warning_ignore("integer_division")
	return columns[at / 4][at % 4]


## building_facade_hash of building_body.gdshaderinc.
func building_facade_hash(p: Vector2) -> float:
	var q := Vector3(p.x, p.y, p.x) * 0.1031
	q = Vector3(fposmod(q.x, 1.0), fposmod(q.y, 1.0), fposmod(q.z, 1.0))
	q += Vector3.ONE * q.dot(Vector3(q.y, q.z, q.x) + Vector3.ONE * 33.33)
	return fposmod((q.x + q.y) * q.z, 1.0)


func _value(code: String, values: Dictionary) -> Variant:
	var expression := Expression.new()
	assert_eq(expression.parse(code, PackedStringArray(values.keys())), OK, code)
	var result: Variant = expression.execute(values.values(), self)
	assert_false(expression.has_execute_failed(), code)
	return result


## Runs `float x = expr;` / `x = expr;` lines.
func _run(code: String, values: Dictionary) -> void:
	var regex := RegEx.create_from_string("^\\s*(?:float\\s+)?(\\w+) = (.+);$")
	for line in code.split("\n", false):
		var found := regex.search(line)
		assert_true(found != null, line)
		values[found.get_string(1)] = _value(found.get_string(2), values)


## Runs one `if (condition) { lines }`.
func _run_if(code: String, values: Dictionary) -> void:
	var found := (
		RegEx.create_from_string("(?s)^\\s*if \\((.+?)\\) \\{\n(.+?)\n\\s*\\}\\s*$").search(code)
	)
	assert_true(found != null, code)
	if _value(found.get_string(1).replace("&&", "and"), values):
		_run(found.get_string(2), values)


## SHADER_KIND: `if (condition) { return a; } return b;`.
func _shader_kind(values: Dictionary) -> int:
	var found := (
		RegEx
		. create_from_string("(?s)if \\((.+?)\\) \\{\\s*return (.+?);\\s*\\}\\s*return (.+?);")
		. search(SceneFacade.SHADER_KIND)
	)
	var branch := 2 if _value(found.get_string(1), values) else 3
	return int(_value(found.get_string(branch), values))


# --- flat roofs of high buildings without a tagged roof ---


func test_a_high_building_made_flat_has_the_colours_of_a_flat_roof() -> void:
	var specs := []
	for k in 40:
		specs.append(
			{
				"rings": [Mass._rect(30, 12, 0.0, Vector2(k * 60.0, 0))],
				"id": 90001 + 7919 * k,
				"levels": 5,
				"height_dm": 160
			}
		)
	var town := _town(specs)
	var data := BuildingStyleData.shipped()
	var tagged_flat := []
	for spec: Dictionary in specs:
		tagged_flat.append(spec.merged({"roof": "flat"}))
	var flat := _town(tagged_flat)
	var plain := _town(specs, null)
	var changed := 0
	for i in specs.size():
		assert_true(town.meshes.made_flat(i))
		var roof: Color = town.meshes._colours(i)["roof"]
		assert_eq(roof, flat.meshes._colours(i)["roof"], "as a building tagged flat")
		assert_eq(
			town.meshes._colours(i, true)["roof"], flat.meshes._colours(i, true)["roof"], "far"
		)
		changed += int(plain.meshes._colours(i)["roof"].a != roof.a)
	assert_true(changed > 0, "LOW shows pitched roofs here")
	assert_true(data.flat_roof_kinds.size() > 0)
	for each: Town in [town, flat, plain]:
		each.free_parts()


## A tagged tile roof is a pitched one whatever its height; so is a church's.
func test_tagged_roofs_and_churches_are_not_made_flat() -> void:
	var ring := Mass._rect(30, 12)
	var geometry := Mass._geometry([{"rings": [ring], "levels": 5}])
	assert_true(BuildingMass.made_flat(geometry, 0, "block", 4))
	assert_false(BuildingMass.made_flat(geometry, 0, "church", 4))
	assert_false(BuildingMass.made_flat(geometry, 0, "block", 0), "LOW")
	assert_false(BuildingMass.made_flat(geometry, 0, "block", 6))
	var tags := BuildingTags.shipped()
	for k in tags.roof_materials.size():
		var name := BuildingTags.name_in(tags.roof_materials, k)
		geometry.roof_materials = PackedByteArray([k])
		if name == "roof_tiles" or name == "slate":
			assert_false(BuildingMass.made_flat(geometry, 0, "block", 4), name)
		elif name == "tar_paper" or name == "concrete":
			assert_true(BuildingMass.made_flat(geometry, 0, "block", 4), name)
	var gabled := Mass._geometry([{"rings": [ring], "levels": 5, "roof": "gabled"}])
	assert_false(BuildingMass.made_flat(gabled, 0, "block", 4))


## All three LODs of a building made flat end at the same height, with and without a tagged one.
func test_the_lods_of_a_building_made_flat_are_equally_high() -> void:
	var specs := []
	for k in 12:
		var spec := {
			"rings": [Mass._rect(24.0 + k, 13, 15.0 * k, Vector2(k * 70.0, 0))],
			"id": 4001 + 811 * k,
			"levels": 4 + k % 8
		}
		if k % 2 == 0:
			spec["height_dm"] = 130 + 30 * (k % 8)
		specs.append(spec)
	var town := _town(specs)
	var u := town.buildings.units_per_m
	for i in specs.size():
		var tops := PackedFloat32Array()
		for lod in 2:
			var mass := BuildingMass.build(
				town.buildings.geometry, i, BuildingDefaults.shipped(), lod, 1.0, 4
			)
			tops.append(Mass._box_of(mass["roof"]["vertices"]).end.y)
		var far: Array = town.meshes.silhouette_of(i, Vector2.ZERO).values()
		var top := -INF
		for value: Variant in far:
			if value is PackedVector3Array and (value as PackedVector3Array).size() == 8:
				var box := Mass._box_of(value)
				if box.size.length() > 1e-3 and box.size.y / u > 5.0:
					top = maxf(top, box.end.y / u)
		_near(tops[0], tops[1], 0.01, "LOD1 of %d" % i)
		_near(tops[0], top, 0.05, "silhouette of %d" % i)
	town.free_parts()


# --- plans ---


func test_a_u_shaped_block_has_a_whole_strip_and_parapet() -> void:
	var town := _town([{"rings": [_u_block()], "type": "apartments", "levels": 5}])
	var planned := _planned(town)
	var walls: Array[Dictionary] = planned["walls"]
	assert_eq(walls.size(), 8)
	for k in 8:
		assert_eq(int(walls[k]["next"]), (k + 1) % 8)
	var inner := 0
	for k in 8:
		inner += int(SceneParts.turn_at_end(walls, k) < 0)
	assert_eq(inner, 2, "the two inner corners of the U")
	var rows: SceneParts.Rows = planned["rows"]
	assert_eq(_boxes(rows, rows.large, SceneParts.Kind.PAVING).size(), 8)
	var eaves: float = planned["plan"]["wall_height"]
	var parapet := _boxes(rows, rows.large, SceneParts.Kind.PARAPET)
	assert_eq(parapet.size(), 8)
	for box: Array in parapet:
		_near(box[1] + (box[2] as Vector3).y, eaves + _look.parapet_m.y, 0.01, "parapet")
	assert_true(_doors(planned) >= 1)
	_check_roof(planned, [_u_block()])
	town.free_parts()


func test_an_l_shaped_block_keeps_its_roof_things_on_the_roof() -> void:
	var ring := PackedVector2Array()
	for p: Vector2 in Mass.L_HOUSE:
		ring.append(p * 4.0)
	var town := _town([{"rings": [ring], "type": "apartments", "levels": 9}])
	_check_roof(_planned(town), [ring])
	town.free_parts()


## A block around a courtyard: houses, vents and aerials stay off the hole.
func test_roof_things_stay_clear_of_a_courtyard() -> void:
	var outer := Mass._rect(44, 34)
	var hole := Mass._rect(20, 10)
	for id in 6:
		var town := _town(
			[{"rings": [outer, hole], "type": "apartments", "levels": 8, "id": 7001 + id * 977}]
		)
		var planned := _planned(town)
		assert_eq(SceneParts.rings_of(planned["walls"]).size(), 2)
		_check_roof(planned, [outer, hole])
		town.free_parts()


## The boxes on the roof of `planned`: some, all on the outline `rings`[0] and off its holes.
func _check_roof(planned: Dictionary, rings: Array) -> void:
	var rows: SceneParts.Rows = planned["rows"]
	var eaves: float = planned["plan"]["wall_height"]
	var found := 0
	var outline: PackedVector2Array = rings[0]
	for list: PackedFloat32Array in [rows.large, rows.small]:
		for kind: int in SceneParts.Kind.values():
			if kind == SceneParts.Kind.PARAPET:
				continue
			for box: Array in _boxes(rows, list, kind):
				if box[1] < eaves - 0.3:
					continue
				found += 1
				if box[2].x < 1.2 and box[2].z < 0.1:
					continue  # an aerial's bars reach over the edge of its house
				for p in _corners(box):
					assert_true(Geometry2D.is_point_in_polygon(p, outline), "off the roof: %s" % p)
				for k in range(1, rings.size()):
					var hit := Geometry2D.intersect_polygons(_corners(box), rings[k])
					assert_true(hit.is_empty(), "over the courtyard: %s" % [box])
	assert_true(found > 3, "%d things on the roof" % found)


## A row of houses has a door per house (one every 6 to 9 m), canopy and step at each; a single
## house has one.
func test_a_row_of_houses_has_a_door_per_house() -> void:
	for length: float in [18.0, 24.0, 33.0, 48.0, 65.0]:
		var town := _town([{"rings": [Mass._rect(length, 9)], "type": "terrace", "levels": 2}])
		var planned := _planned(town)
		assert_eq(planned["set"], &"house")
		var doors := _doors(planned)
		assert_true(
			doors >= floori(length / 9.5) and doors <= ceili(length / 6.0),
			"%d doors on %.0f m" % [doors, length]
		)
		var rows: SceneParts.Rows = planned["rows"]
		assert_true(_boxes(rows, rows.small, SceneParts.Kind.CONCRETE).size() >= 2 * doors)
		town.free_parts()
	var single := _town([{"rings": [Mass._rect(11, 9)], "type": "house", "levels": 1}])
	assert_eq(_doors(_planned(single)), 1)
	single.free_parts()


## Houses side by side as buildings of their own: the door is never on the wall between two of them,
## also where the nearest road runs past the end of the row (TASK-317e).
func test_a_house_of_a_row_has_its_door_on_a_free_wall() -> void:
	var specs: Array = []
	for k in 4:
		var ring := Mass._rect(6.7, 15.4, 0.0, Vector2(6.8 * k, 0.0))
		specs.append({"rings": [ring], "type": "house", "levels": 2, "id": 501 + k})
	for street: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2(0.95, -0.31).normalized()]:
		var town := _town(specs)
		town.buildings.street_dir.fill(street)
		for i in 4:
			var planned := _planned(town, i)
			# The long free wall of an end house counts as a row front of its own: two doors.
			var most := 2 if i == 0 or i == 3 else 1
			assert_true(_doors(planned) >= 1 and _doors(planned) <= most, "house %d" % i)
			for w: Dictionary in planned["walls"]:
				var one := planned.duplicate()
				one["walls"] = [w]
				if _doors(one) == 0:
					continue
				var side := (w["out"] as Vector2).x
				var end := (i == 0 and side < -0.9) or (i == 3 and side > 0.9)
				assert_true(absf(side) < 0.1 or end, "house %d: door between two houses" % i)
			_check_painted(town, planned, i)
		town.free_parts()


## A stepped row: every house stands a metre behind the last, and each has its door.
func test_a_stepped_row_has_a_door_on_every_step() -> void:
	var ring := [Vector2(-16, 5), Vector2(-8, 5), Vector2(-8, 4), Vector2(0, 4), Vector2(0, 3)]
	ring.append_array(
		[Vector2(8, 3), Vector2(8, 2), Vector2(16, 2), Vector2(16, -7), Vector2(-16, -7)]
	)
	var town := _town([{"rings": [Mass._ring(ring)], "type": "terrace", "levels": 2}])
	# The street is south, where the steps are.
	town.buildings.street_dir[0] = Vector2.DOWN
	var planned := _planned(town)
	for w: Dictionary in planned["walls"]:
		if (w["out"] as Vector2).dot(Vector2.DOWN) < 0.9:
			continue
		var one := planned.duplicate()
		one["walls"] = [w]
		assert_true(_doors(one) >= 1, "%.0f m piece" % w["length"])
	town.free_parts()


func test_the_plinth_strip_of_a_row_goes_round_it() -> void:
	var town := _town([{"rings": [Mass._rect(48, 9)], "type": "terrace", "levels": 2}])
	var planned := _planned(town)
	var rows: SceneParts.Rows = planned["rows"]
	var strips := _boxes(rows, rows.large, SceneParts.Kind.PAVING)
	assert_eq(strips.size(), 4)
	var metres := 0.0
	for box: Array in strips:
		metres += (box[2] as Vector3).x
		_near((box[2] as Vector3).z, _look.strip_m.y, 1e-3, "width")
		assert_true(box[1] < 0.0 and box[1] + (box[2] as Vector3).y > 0.0, "through the ground")
	_near(metres, 2.0 * (48 + 9) + 4.0 * _look.strip_m.y, 0.1, "round the house")
	assert_true(float(_look.patterns[planned["walls"][0]["pattern"]]["base"]) >= 0.4, "a plinth")
	town.free_parts()


func test_a_garage_has_gates_and_nothing_else() -> void:
	var town := _town([{"rings": [Mass._rect(18, 6)], "type": "garages", "levels": 1}])
	var planned := _planned(town)
	assert_eq(planned["set"], &"garage")
	var gates := 0
	for w: Dictionary in planned["walls"]:
		for letter: String in _look.patterns[w["pattern"]]["text"]:
			var style := int(_look.kinds[_look.kind_of(letter)][SceneBuildings.K_STYLE])
			gates += int(style == SceneBuildings.Style.GATE)
	assert_true(gates >= 1)
	assert_true((planned["rows"] as SceneParts.Rows).stacks.is_empty())
	assert_eq(_doors(planned), 0)
	town.free_parts()


func test_a_short_wall_stays_blank_and_its_layout_is_sound() -> void:
	var ring := Mass._ring(
		[
			Vector2(-15, 6),
			Vector2(14, 6),
			Vector2(14, 5),
			Vector2(15, 5),
			Vector2(15, -6),
			Vector2(-15, -6)
		]
	)
	var town := _town([{"rings": [ring], "type": "apartments", "levels": 5}])
	var short := 0
	for w: Dictionary in _planned(town)["walls"]:
		if w["length"] < SceneFacade.MIN_WALL_M:
			short += 1
			assert_eq(int(w["pattern"]), 0)
	assert_eq(short, 2)
	var lay := SceneFacade.layout(0.4, 15.0, 5, 0, _look)
	assert_eq(int(lay["columns"]), 1)
	town.free_parts()


# --- parts ---


func test_a_pitched_roof_has_gutters_under_its_eaves() -> void:
	for shape: String in ["gabled", "hipped"]:
		var town := _town(
			[{"rings": [Mass._rect(12, 8)], "type": "house", "levels": 1, "roof": shape}]
		)
		var planned := _planned(town)
		var rows: SceneParts.Rows = planned["rows"]
		var eaves: float = planned["plan"]["wall_height"]
		var gutters := _boxes(rows, rows.small, SceneParts.Kind.METAL)
		assert_eq(gutters.size(), 2 if shape == "gabled" else 4, shape)
		for box: Array in gutters:
			assert_true(box[1] < eaves and box[1] > eaves - 1.0, "%s at %.2f" % [shape, box[1]])
			assert_false(Geometry2D.is_point_in_polygon(box[0], Mass._rect(12, 8)), "outside")
		town.free_parts()


## Two blocks wall to wall or a metre apart: no balcony of one reaches into the other, the wall has
## loggias there; the painted wall (the mesh) has the same pattern as the parts.
func test_no_balcony_reaches_into_a_neighbour() -> void:
	var with := 0
	var without := 0
	for id in 24:
		var first := {
			"rings": [Mass._rect(42, 12)], "type": "apartments", "levels": 5, "id": 3001 + 613 * id
		}
		# In front of the south wall and in front of the north one.
		var south := {"rings": [Mass._rect(42, 12, 0.0, Vector2(0, 12.9))], "levels": 5}
		var north := {"rings": [Mass._rect(42, 12, 0.0, Vector2(0, -12.9))], "levels": 5}
		var alone := _town([first])
		var close := _town([first, south, north])
		with += (_planned(alone)["rows"] as SceneParts.Rows).stacks.size()
		var planned := _planned(close)
		without += (planned["rows"] as SceneParts.Rows).stacks.size()
		_check_painted(close, planned)
		_check_painted(alone, _planned(alone))
		alone.free_parts()
		close.free_parts()
	assert_true(with > 0, "blocks of this size have balconies")
	assert_eq(without, 0)


## The pattern every wall of mesh LOD0 and LOD1 carries is the one the parts were built for.
func _check_painted(town: Town, planned: Dictionary, i := 0) -> void:
	for lod in 2:
		var mass := BuildingMass.build(
			town.buildings.geometry, i, BuildingDefaults.shipped(), lod, 1.0, 4
		)
		var again: Array[Dictionary] = town.parts.walls_of(mass, i, planned["set"])
		assert_eq(again, planned["walls"], "LOD%d" % lod)
		var custom: PackedFloat32Array = town.meshes.mesh_of(i, lod, Vector2.ZERO)["custom1"]
		var seen := {}
		for k in range(0, custom.size(), 4):
			var data := SceneFacade.unpacked(custom[k + 2])
			if data[3] <= BuildingFacadeLayout.ROLE_BLANK:
				seen[data[1]] = true
		for w: Dictionary in planned["walls"]:
			assert_true(seen.has(int(w["pattern"])), "painted at LOD%d" % lod)
