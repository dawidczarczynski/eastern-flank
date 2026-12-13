extends TestCase
## The facade grammar (TASK-196b, BuildingFacadeLayout): bays, rows, doors, gates, blank gables and
## strips of the GDScript twin, the shader's layout block evaluated against it for random walls,
## the per-vertex encoding and the style data.

const FACADE := "res://assets/shaders/building_facade.gdshaderinc"
const BODY := "res://assets/shaders/building_body.gdshaderinc"
const ERAS := BuildingStyleData.ERAS


func _data() -> BuildingStyleData:
	return BuildingStyleData.shipped()


func _type(name: String) -> int:
	return _data().type_names.find(name)


## A copy of the shipped data whose style `style` has the given window grid.
func _grid_data(style: int, width: float, spacing: float, share := 1.0) -> BuildingStyleData:
	var data: BuildingStyleData = _data().duplicate(true)
	data.facade_window_w_m[style] = width
	data.facade_spacing_m[style] = spacing
	data.facade_window_share[style] = share
	data.prepare()
	return data


## wall_info of a rectangle `along` x `across` metres, long axis x: walls south (+z), east, north,
## west, ids 0..3 (azimuth: 0 = north, PI / 2 = east).
func _box_info(along: float, across: float, floors := 1) -> PackedFloat32Array:
	var info := PackedFloat32Array()
	for wall: Array in [[0, PI, along], [1, PI / 2, across], [2, 0.0, along], [3, -PI / 2, across]]:
		for k in 4:
			info.append_array([wall[0], wall[1], wall[2], floors])
	return info


func test_style_data_has_the_facade_values() -> void:
	assert_eq(_data().problem(), "")
	_near(_data().type_floor_heights_m[_type("house")], 2.8, 1e-4)
	_near(_data().type_floor_heights_m[_type("apartments")], 3.0, 1e-4)
	assert_eq(_data().facade_door_rule[_type("house")], BuildingStyleData.DOOR_STREET)
	assert_eq(_data().facade_door_rule[_type("barn")], BuildingStyleData.DOOR_GATE)
	assert_eq(_data().facade_door_rule[_type("silo")], BuildingStyleData.DOOR_NONE)
	_near(_data().facade_door_w_m[_type("barn")], 3.0, 1e-4)
	assert_eq(_data().facade_strip[_type("industrial")], 1)
	for era in ERAS:
		var k := _type("industrial") * ERAS + era
		_near(_data().facade_window_h_m[k], 1.2, 1e-4)
		_near(_data().facade_sill_m[k], 4.0, 1e-4)
		# A strip keeps every bay (the share rule does not thin it).
		_near(_data().facade_window_share[k], 1.0, 1e-4)


func test_weathering_strength_falls_with_the_era() -> void:
	var d := _data()
	assert_true(d.weather_roof_moss[0] > d.weather_roof_moss[1], "pre-war > 1960-89")
	assert_true(d.weather_roof_moss[1] > d.weather_roof_moss[2], "1960-89 > post-2000")
	assert_true(d.weather_stain[0] > d.weather_stain[2])
	_near(d.weather_plinth_dark[0], 0.25, 1e-4)
	_near(d.weather_new_plaster[2], 0.1, 1e-4)
	_near(d.weather_new_plaster[0], 0.0, 1e-4)
	_near(d.weather_stain_min_m, 0.5, 1e-4)
	_near(d.weather_stain_max_m, 1.5, 1e-4)


func test_a_three_floor_wall_has_three_rows() -> void:
	var house := _type("house") * ERAS
	var eaves := BuildingDefaults.shipped().eaves_height(0, 3, 100.0)
	var lay := BuildingFacadeLayout.layout(
		12.0, eaves, 3, BuildingFacadeLayout.ROLE_PLAIN, house, _data()
	)
	assert_eq(int(lay["rows"]), 3)
	_near(lay["floor_h"], 2.8, 1e-4)
	var apartments := _type("apartments") * ERAS + 1
	lay = BuildingFacadeLayout.layout(
		12.0, 3.8 + 2 * 3.0, 3, BuildingFacadeLayout.ROLE_PLAIN, apartments, _data()
	)
	assert_eq(int(lay["rows"]), 3)
	# Never more rows than floors, none where no window fits under the eaves.
	lay = BuildingFacadeLayout.layout(
		12.0, 20.0, 2, BuildingFacadeLayout.ROLE_PLAIN, house, _data()
	)
	assert_eq(int(lay["rows"]), 2)
	lay = BuildingFacadeLayout.layout(12.0, 2.0, 1, BuildingFacadeLayout.ROLE_PLAIN, house, _data())
	assert_eq(int(lay["rows"]), 0)


func test_windows_are_centred_in_their_bays() -> void:
	var style := _type("house") * ERAS + 1
	var data := _grid_data(style, 1.2, 3.0)
	var lay := BuildingFacadeLayout.layout(
		9.0, 3.0, 1, BuildingFacadeLayout.ROLE_PLAIN, style, data
	)
	var wins := BuildingFacadeLayout.windows(lay)
	assert_eq(wins.size(), 3)
	_near(wins[0].get_center().x, 1.5, 1e-4, "first margin")
	_near(9.0 - wins[2].get_center().x, 1.5, 1e-4, "last margin")
	_near(wins[1].get_center().x, 4.5, 1e-4)
	_near(wins[0].size.x, 1.2, 1e-4)
	_near(wins[0].position.x, 9.0 - wins[2].end.x, 1e-4, "equal edge margins")
	# Shorter than one bay: no window.
	lay = BuildingFacadeLayout.layout(2.9, 3.0, 1, BuildingFacadeLayout.ROLE_PLAIN, style, data)
	assert_eq(BuildingFacadeLayout.windows(lay).size(), 0)


func test_the_window_share_spreads_the_windows_evenly() -> void:
	var style := _type("barn") * ERAS
	var data := _grid_data(style, 0.6, 3.0, 0.5)
	var lay := BuildingFacadeLayout.layout(
		24.0, 6.0, 1, BuildingFacadeLayout.ROLE_PLAIN, style, data
	)
	assert_eq(BuildingFacadeLayout.windows(lay).size(), 4, "half of 8 bays")
	assert_false(BuildingFacadeLayout.bay_has_window(0, 0.5))
	assert_true(BuildingFacadeLayout.bay_has_window(1, 0.5))
	for i in 10:
		assert_true(BuildingFacadeLayout.bay_has_window(i, 1.0))
		assert_false(BuildingFacadeLayout.bay_has_window(i, 0.0))


func test_a_house_has_one_door_on_its_street_side() -> void:
	var house := _type("house")
	var info := _box_info(10.0, 8.0, 2)
	# The street is to the east.
	var roles := BuildingFacadeLayout.wall_roles(info, house, Vector2.RIGHT, Vector2.RIGHT, _data())
	var doors := 0
	for id: int in roles:
		if roles[id] == BuildingFacadeLayout.ROLE_DOOR:
			doors += 1
			assert_eq(id, 1, "the east wall")
	assert_eq(doors, 1)
	# North: the north wall; no road: the longest wall.
	roles = BuildingFacadeLayout.wall_roles(info, house, Vector2.RIGHT, Vector2.UP, _data())
	assert_eq(roles[2], BuildingFacadeLayout.ROLE_DOOR)
	roles = BuildingFacadeLayout.wall_roles(info, house, Vector2.RIGHT, Vector2.ZERO, _data())
	assert_eq(roles[0], BuildingFacadeLayout.ROLE_DOOR)
	# The door wall has the door at floor 0 in its middle bay and no window there.
	var style := house * ERAS
	var eaves := 6.0
	var lay := BuildingFacadeLayout.layout(
		8.0, eaves, 2, BuildingFacadeLayout.ROLE_DOOR, style, _data()
	)
	var door := BuildingFacadeLayout.door_rect(lay)
	_near(door.position.y, 0.0, 1e-4, "at floor 0")
	_near(door.size.x, _data().facade_door_w_m[house], 1e-4)
	for w in BuildingFacadeLayout.windows(lay):
		assert_false(w.intersects(door), "a window over the door")
	var plain := BuildingFacadeLayout.layout(
		8.0, eaves, 2, BuildingFacadeLayout.ROLE_PLAIN, style, _data()
	)
	assert_eq(BuildingFacadeLayout.door_rect(plain), Rect2(), "no door on another wall")
	assert_true(
		BuildingFacadeLayout.windows(plain).size() > BuildingFacadeLayout.windows(lay).size()
	)


func test_barns_have_blank_gables_and_one_gate_on_a_long_wall() -> void:
	var barn := _type("barn")
	var info := _box_info(24.0, 10.0)
	var roles := BuildingFacadeLayout.wall_roles(info, barn, Vector2.RIGHT, Vector2.RIGHT, _data())
	assert_eq(roles[1], BuildingFacadeLayout.ROLE_BLANK, "east gable")
	assert_eq(roles[3], BuildingFacadeLayout.ROLE_BLANK, "west gable")
	var gates := 0
	for id: int in [0, 2]:
		if roles[id] == BuildingFacadeLayout.ROLE_DOOR:
			gates += 1
	assert_eq(gates, 1, "one gate, on a long wall, even with the street at the gable")
	var style := barn * ERAS
	var gable := BuildingFacadeLayout.layout(
		10.0, 6.0, 1, BuildingFacadeLayout.ROLE_BLANK, style, _data()
	)
	assert_eq(BuildingFacadeLayout.windows(gable).size(), 0)
	assert_eq(BuildingFacadeLayout.door_rect(gable), Rect2())
	var long := BuildingFacadeLayout.layout(
		24.0, 6.0, 1, BuildingFacadeLayout.ROLE_DOOR, style, _data()
	)
	_near(BuildingFacadeLayout.door_rect(long).size.x, 3.0, 1e-4, "a 3 m gate")
	# Silos: no door at all.
	roles = BuildingFacadeLayout.wall_roles(
		info, _type("silo"), Vector2.RIGHT, Vector2.RIGHT, _data()
	)
	for id: int in roles:
		assert_true(roles[id] != BuildingFacadeLayout.ROLE_DOOR)


func test_halls_get_one_strip_window_per_wall() -> void:
	var style := _type("industrial") * ERAS + 1
	var lay := BuildingFacadeLayout.layout(
		30.0, 7.0, 1, BuildingFacadeLayout.ROLE_PLAIN, style, _data()
	)
	var wins := BuildingFacadeLayout.windows(lay)
	assert_eq(wins.size(), 1)
	_near(wins[0].position.x, BuildingFacadeLayout.STRIP_END_M, 1e-4)
	_near(wins[0].end.x, 30.0 - BuildingFacadeLayout.STRIP_END_M, 1e-4)
	_near(wins[0].position.y, 4.0, 1e-4)
	_near(wins[0].size.y, 1.2, 1e-4)


func test_the_vertex_data_round_trips() -> void:
	var info := _box_info(10.0, 8.0, 3)
	var roles := {0: BuildingFacadeLayout.ROLE_DOOR, 1: BuildingFacadeLayout.ROLE_BLANK}
	var custom := BuildingFacadeLayout.wall_custom(info, roles, 8.5, 7)
	assert_eq(custom.size(), info.size())
	for k in range(0, custom.size(), 4):
		var wall := int(info[k])
		_near(custom[k], info[k + 2], 1e-4)
		_near(custom[k + 1], 8.5, 1e-4)
		var decoded := BuildingFacadeLayout.decode(custom[k + 2], custom[k + 3])
		assert_eq(decoded[0], int(roles.get(wall, BuildingFacadeLayout.ROLE_PLAIN)))
		assert_eq(decoded[1], 3)
		assert_eq(decoded[2], 7)
		assert_eq(decoded[3], wall)
	var roof := BuildingFacadeLayout.surface_custom(BuildingFacadeLayout.ROLE_ROOF, 5)
	assert_eq(BuildingFacadeLayout.decode(roof.b, roof.a)[0], BuildingFacadeLayout.ROLE_ROOF)


## The facade style follows the material pick's type and era.
func test_the_facade_style_is_the_picks_type_and_era() -> void:
	var data := _data()
	for id in 40:
		var h := id * 104729 + 3
		var style := BuildingStyle.facade_style("barn", "", 12, h, data)
		var pick := BuildingStyle.pick({"type": "barn", "cell": 12}, h)
		assert_eq(style, _type("barn") * ERAS + int(pick["era"]))


func test_the_include_holds_the_layout_block_and_the_constants() -> void:
	var text := FileAccess.get_file_as_string(FACADE)
	assert_true(text.contains(BuildingFacadeLayout.SHADER_LAYOUT), "the include is the reference")
	var expected := {
		"BUILDING_STRIP_END_M": BuildingFacadeLayout.STRIP_END_M,
		"BUILDING_EAVES_GAP_M": BuildingFacadeLayout.EAVES_GAP_M,
		"BUILDING_DOOR_END_M": BuildingFacadeLayout.DOOR_END_M,
		"BUILDING_DOOR_GAP_M": BuildingFacadeLayout.DOOR_GAP_M,
		"BUILDING_ROLE_STRIDE": float(BuildingFacadeLayout.ROLE_STRIDE),
		"BUILDING_STYLE_STRIDE": float(BuildingFacadeLayout.STYLE_STRIDE),
	}
	var consts := _constants(text)
	for name: String in expected:
		assert_true(consts.has(name), name)
		_near(consts.get(name, -1.0), expected[name], 1e-6, name)
	assert_true(
		text.contains("uniform vec4 building_facade_a[%d];" % BuildingFacadeLayout.MAX_STYLES)
	)


## Only LOD0 draws the grammar: the body includes it under BUILDING_LOD == 0.
func test_only_lod0_draws_the_grammar() -> void:
	var body := FileAccess.get_file_as_string(BODY)
	var include := '#include "res://assets/shaders/building_facade.gdshaderinc"'
	assert_true(body.contains("#if BUILDING_LOD == 0\n" + include), "included at LOD0 only")
	assert_eq(body.count(include), 1)
	var call := body.find("building_facade(v_facade")
	assert_true(call > 0)
	assert_true(body.rfind("#if BUILDING_LOD == 0", call) > body.rfind("#endif", call))


## The shader's layout block, evaluated line by line, gives the twin's layout for 100 random walls
## (1 cm).
func test_the_shader_layout_matches_the_twin_on_100_random_walls() -> void:
	var data := _data()
	var rows := BuildingFacadeLayout.style_rows(data)
	var consts := _constants(FileAccess.get_file_as_string(FACADE))
	var rng := RandomNumberGenerator.new()
	rng.seed = 196
	var styles := data.type_names.size() * ERAS
	for n in 100:
		var style := rng.randi_range(0, styles - 1)
		var wall_len := rng.randf_range(0.5, 40.0)
		var floors := rng.randi_range(1, 11)
		var eaves := rng.randf_range(2.0, 35.0)
		var role := rng.randi_range(0, 2)
		var seed := rng.randf()
		var inputs := consts.duplicate()
		inputs["wall_len"] = wall_len
		inputs["eaves"] = eaves
		inputs["floors"] = float(floors)
		inputs["blank"] = 1.0 if role == BuildingFacadeLayout.ROLE_BLANK else 0.0
		inputs["door"] = 1.0 if role == BuildingFacadeLayout.ROLE_DOOR else 0.0
		inputs["facade_a"] = rows["a"][style]
		inputs["facade_b"] = rows["b"][style]
		inputs["facade_c"] = rows["c"][style]
		inputs["facade_e"] = rows["e"][style]
		inputs["facade_seed"] = seed
		var shader := _evaluate(BuildingFacadeLayout.SHADER_LAYOUT, inputs)
		var twin := BuildingFacadeLayout.layout(wall_len, eaves, floors, role, style, data, seed)
		var label := (
			"wall %d: style %d, %.2f m, eaves %.2f, %d floors, role %d, seed %.3f"
			% [n, style, wall_len, eaves, floors, role, seed]
		)
		for key in ["count", "rows", "door_on"]:
			assert_eq(int(shader[key]), int(twin[key]), "%s %s" % [label, key])
		for key in ["first_x", "width", "door_x", "win_h"]:
			_near(float(shader[key]), float(twin[key]), 0.01, "%s %s" % [label, key])
		# The rectangles the shader's values give are the twin's.
		var from_shader := twin.duplicate()
		for key in ["count", "rows", "door_on", "first_x", "width", "door_x", "win_h"]:
			from_shader[key] = shader[key]
		var a := BuildingFacadeLayout.windows(from_shader)
		var b := BuildingFacadeLayout.windows(twin)
		assert_eq(a.size(), b.size(), label)
		for k in mini(a.size(), b.size()):
			assert_true(a[k].position.distance_to(b[k].position) <= 0.01, label)
			assert_true(a[k].size.distance_to(b[k].size) <= 0.01, label)


## The window size jitters per building within the style's ranges (playtest 1): a seed of 0 keeps
## the style's size, the seeds spread over the whole range, a jittered window fits its bay.
func test_the_window_size_jitters_per_building_within_the_data_range() -> void:
	var data := _data()
	var house := _type("house")
	var style := house * ERAS
	var plain := BuildingFacadeLayout.layout(12.0, 3.0, 1, 0, style, data)
	_near(plain["width"], data.facade_window_w_m[style], 1e-4, "seed 0")
	_near(plain["win_h"], data.facade_window_h_m[style], 1e-4, "seed 0")
	var jw := data.facade_window_jitter[house]
	var jh := data.facade_window_h_jitter[house]
	var lo := INF
	var hi := -INF
	for n in 200:
		var lay := BuildingFacadeLayout.layout(12.0, 3.0, 1, 0, style, data, n / 200.0)
		var w: float = lay["width"]
		lo = minf(lo, w)
		hi = maxf(hi, w)
		assert_true(w <= data.facade_window_w_m[style] * (1.0 + jw) + 1e-4)
		assert_true(w < data.facade_spacing_m[style])
		var h: float = lay["win_h"]
		assert_true(absf(h / data.facade_window_h_m[style] - 1.0) <= jh + 1e-4)
	# The seeds use most of the range on both sides.
	assert_true(lo < data.facade_window_w_m[style] * (1.0 - 0.7 * jw), "narrow %.3f" % lo)
	assert_true(hi > data.facade_window_w_m[style] * (1.0 + 0.7 * jw), "wide %.3f" % hi)


func test_the_variety_data_reaches_the_uniform_rows() -> void:
	var data := _data()
	var rows := BuildingFacadeLayout.style_rows(data)
	var n := BuildingStyleData.FRAME_VARIANTS
	assert_eq((rows["frames"] as PackedVector4Array).size(), ERAS * n)
	assert_eq((rows["palettes"] as PackedVector4Array).size(), 4 * BuildingStyleData.PALETTE_N)
	assert_eq((rows["variety"] as PackedVector4Array).size(), ERAS)
	var include := FileAccess.get_file_as_string(FACADE)
	assert_true(include.contains("uniform vec4 building_frame_colours[%d];" % (ERAS * n)))
	assert_true(include.contains("uniform vec4 building_palettes[%d];" % (4 * n)))
	var house := _type("house")
	var e: Vector4 = rows["e"][house * ERAS]
	assert_eq(e.x, data.facade_window_jitter[house])
	assert_eq(e.w, data.facade_shutter_share[house * ERAS])
	# Old houses get shutters, curtains and surrounds more often than new ones.
	assert_true(
		data.facade_shutter_share[house * ERAS] > data.facade_shutter_share[house * ERAS + 2]
	)
	assert_true(data.facade_surround_share[0] > data.facade_surround_share[2])
	# Mean-1 wall variety: small enough not to read as dirt.
	assert_true(data.weather_wall_tint <= 0.1 and data.weather_wall_macro <= 0.12)


## `const float NAME = value;` lines of a shader text.
func _constants(text: String) -> Dictionary:
	var out := {}
	var regex := RegEx.create_from_string("const float (\\w+) = ([-0-9.]+);")
	for found in regex.search_all(text):
		out[found.get_string(1)] = float(found.get_string(2))
	return out


## Runs straight-line shader float code (`float x = expr;` / `x = expr;`) with GDScript's
## Expression: the names of `inputs` and of every earlier line are bound.
func _evaluate(code: String, inputs: Dictionary) -> Dictionary:
	var values := inputs.duplicate()
	var regex := RegEx.create_from_string("^\\s*(?:float\\s+)?(\\w+)\\s*=\\s*(.+);\\s*$")
	for line in code.split("\n"):
		if line.strip_edges() == "":
			continue
		var found := regex.search(line)
		assert_true(found != null, "not straight-line code: %s" % line)
		if found == null:
			continue
		var expression := Expression.new()
		var names := PackedStringArray(values.keys())
		var error := expression.parse(found.get_string(2), names)
		assert_eq(error, OK, "%s: %s" % [line, expression.get_error_text()])
		var result: Variant = expression.execute(values.values())
		assert_false(expression.has_execute_failed(), line)
		values[found.get_string(1)] = float(result)
	return values


func _near(actual: Variant, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(float(actual) - expected) <= tolerance,
		"%s: %s, expected %s" % [message, actual, expected]
	)
