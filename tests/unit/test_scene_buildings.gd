extends TestCase
## The buildings of the battle look (TASK-317d): SceneBuildings (data), SceneFacade (the pattern of
## every wall), SceneParts (balconies, parapets, roof houses) on the centre of Suwalki. LOW has
## none of it.

const Field := preload("res://tests/unit/test_building_field.gd")
const Mass := preload("res://tests/unit/test_building_mass.gd")
const SCENE := "res://assets/shaders/building_scene.gdshaderinc"

## Offset tiles of the block estates in the north of Suwalki.
const REGION := Rect2i(696, 678, 6, 6)

static var _look: SceneBuildings
static var _set: BuildingSet
static var _meshes: BuildingMeshes
static var _parts: SceneParts
static var _facades := {}


func before_all() -> void:
	_look = SceneBuildings.shipped()
	var layer := TacticalLayer.find(Field.LAYER_ID)
	var geometry := RegionBuildings.cut(layer, REGION, Scenario.WATER_MARGIN_M)
	_set = BuildingSet.make(geometry, Vector2.ZERO, false)
	var ground := BuildingGround.new(_set, null, func(_x: float, _z: float) -> float: return 0.0)
	_meshes = BuildingMeshes.new(_set, ground, _look)
	_parts = SceneParts.new()
	_parts.setup(_look, _meshes)


func after_all() -> void:
	_parts.free()
	_parts = null
	_meshes = null
	_set = null
	_look = null
	_facades = {}
	MapScale.reset()


## [facade set, floors, plan, walls] of building `i`; empty: no facade.
func _facade(i: int) -> Array:
	if not _facades.has(i):
		_facades[i] = _make_facade(i)
	return _facades[i]


func _make_facade(i: int) -> Array:
	var mass := BuildingMass.build(
		_set.geometry, i, BuildingDefaults.shipped(), 0, 1.0, _look.flat_from_storeys
	)
	var plan: Dictionary = mass["plan"]
	if plan.is_empty() or _meshes.facade_set(i, plan) == &"":
		return []
	var set_name := _meshes.facade_set(i, plan)
	return [set_name, int(plan["floors"]), plan, _parts.walls_of(mass, i, set_name)]


func _near(a: float, b: float, tolerance: float, what := "") -> void:
	assert_true(absf(a - b) <= tolerance, "%s: %f, expected %f" % [what, a, b])


func test_the_shipped_data_is_well_formed() -> void:
	assert_eq(_look.problem(), "")
	assert_true(_look.patterns.size() > 20)


func test_the_wall_colours_are_muted() -> void:
	var count := 0
	for kind: StringName in _look.wall_colours:
		for colour in _look.wall_colours[kind]:
			count += 1
			assert_true(colour.s <= 0.351, "%s %s" % [kind, colour])
	assert_true(count >= 6)
	for colour in _look.field_colours:
		assert_true(colour.s <= 0.351, "painted field %s" % colour)
	assert_true(_look.wall_colours[&"concrete_panel"].size() >= 6)


func test_a_loud_tagged_roof_is_muted_and_no_tag_stays_none() -> void:
	assert_eq(BuildingMeshes.muted(0, Vector2(0.4, 0.4)), 0)
	var c := Color.hex((BuildingMeshes.muted(0xFF2000, Vector2(0.4, 0.4)) << 8) | 0xFF)
	assert_true(c.s <= 0.41 and c.v <= 0.41, str(c))
	assert_eq(BuildingMeshes.muted(0x202020, Vector2(0.4, 0.4)), 0x202020)


func test_openings_and_doors_have_real_sizes() -> void:
	for kind in _look.kinds:
		var style := int(kind[SceneBuildings.K_STYLE])
		if style == SceneBuildings.Style.WINDOW or style == SceneBuildings.Style.STAIRS:
			var depth := kind[SceneBuildings.K_DEPTH]
			assert_true(depth >= 0.15 and depth <= 0.25, "window depth %s" % depth)
		if style == SceneBuildings.Style.DOOR:
			var height := kind[SceneBuildings.K_HEIGHT]
			assert_true(height >= 1.9 and height <= 2.25, "door height %s" % height)
		if style == SceneBuildings.Style.LOGGIA:
			assert_true(kind[SceneBuildings.K_DEPTH] <= 1.201)
	assert_true(_look.balcony_depth_m <= 1.2)
	for name: StringName in [&"block", &"tower", &"house"]:
		var base: float = _look.sets[name]["base"]
		assert_true(base >= 0.4 and base <= 1.0, "plinth of %s" % name)


## Every block front of 4 storeys up shows loggias or balconies, unless all its walls are short.
func test_blocks_have_loggias_or_balconies() -> void:
	var tall := 0
	var with := 0
	for i in _set.count():
		var facade := _facade(i)
		if facade.is_empty() or facade[1] < 4 or not ([&"block", &"tower"].has(facade[0])):
			continue
		var longest := 0.0
		var found := false
		for w: Dictionary in facade[3]:
			longest = maxf(longest, w["length"])
			for letter: String in _look.patterns[w["pattern"]]["text"]:
				var style := int(_look.kinds[_look.kind_of(letter)][SceneBuildings.K_STYLE])
				found = (
					found
					or style == SceneBuildings.Style.LOGGIA
					or style == SceneBuildings.Style.BALCONY
				)
		if longest < 14.0:
			continue
		tall += 1
		with += int(found)
	assert_true(tall > 10, "the cut has blocks: %d" % tall)
	assert_true(with >= 0.9 * tall, "%d of %d" % [with, tall])


func test_every_house_and_block_has_a_door() -> void:
	var count := 0
	for i in _set.count():
		var facade := _facade(i)
		if facade.is_empty() or not ([&"block", &"tower", &"house"].has(facade[0])):
			continue
		var plan: Dictionary = facade[2]
		var door := false
		var can := false
		for w: Dictionary in facade[3]:
			can = can or float(w["length"]) >= 4.5
			var lay := SceneFacade.layout(
				w["length"], plan["wall_height"], facade[1], w["pattern"], _look
			)
			for column in int(lay["columns"]):
				var kind := SceneFacade.kind_at(w["pattern"], column, 0, lay, w["door"], _look)
				if int(_look.kinds[kind][SceneBuildings.K_STYLE]) == SceneBuildings.Style.DOOR:
					door = true
		if can:
			count += 1
			assert_true(door, "building %d (%s)" % [_set.geometry.ids[i], facade[0]])
	assert_true(count > 50, "%d buildings" % count)


func test_a_stack_in_the_outline_is_a_bay() -> void:
	# A front with a 3 m wide piece standing 1.5 m out of it, ring order as BuildingMass numbers it.
	var ring := PackedVector2Array(
		[
			Vector2(-15, 6),
			Vector2(-3, 6),
			Vector2(-3, 7.5),
			Vector2(0, 7.5),
			Vector2(0, 6),
			Vector2(15, 6),
			Vector2(15, -6),
			Vector2(-15, -6)
		]
	)
	var mass := Mass._build({"rings": [ring], "type": "apartments", "levels": 5})
	var walls := BuildingFacadeLayout.walls_of(mass["walls"]["wall_info"])
	var bays := 0
	for wall: int in walls:
		if SceneFacade.is_bay(walls, wall):
			bays += 1
			_near(walls[wall][1], 3.0, 0.01)
	assert_eq(bays, 1)


func test_packing_round_trips() -> void:
	for values: Array in [[1, 0, 63, 0], [63, 95, 62, 5], [11, 40, 3, 2]]:
		var got := SceneFacade.unpacked(
			SceneFacade.packed(values[0], values[1], values[2], values[3])
		)
		assert_eq(Array(got), values)


func test_the_shader_has_the_layout_and_the_array_sizes() -> void:
	var text := FileAccess.get_file_as_string(SCENE)
	assert_true(text.contains(SceneFacade.SHADER_LAYOUT))
	assert_true(text.contains("scene_kind_a[%d]" % SceneBuildings.MAX_KINDS))
	assert_true(text.contains("scene_pattern_a[%d]" % SceneBuildings.MAX_PATTERNS))
	@warning_ignore("integer_division")
	assert_true(text.contains("scene_columns[%d]" % (SceneBuildings.MAX_COLUMNS / 4)))
	assert_true(text.contains("fract(seed * 57.31 + 0.13) * 7.99"), "SceneParts.rail_pick")


## The map's outline and eaves stay; only untagged high buildings change their roof (flat, at the
## same total height).
func test_footprints_and_heights_are_those_of_high() -> void:
	var defaults := BuildingDefaults.shipped()
	var checked := 0
	for i in mini(_set.count(), 400):
		var high := BuildingMass.build(_set.geometry, i, defaults, 0)
		var scene := BuildingMass.build(_set.geometry, i, defaults, 0, 0.0, _look.flat_from_storeys)
		if high["plan"].is_empty() or high["plan"].get("round", false):
			continue
		checked += 1
		var a := Mass._box_of(high["walls"]["vertices"])
		var b := Mass._box_of(scene["walls"]["vertices"])
		if scene["plan"]["roof_name"] != high["plan"]["roof_name"]:
			# LOW's gable ends stand on the roof's box, a flat roof's walls on the outline itself.
			var ring := BuildingFootprint.clean(_set.geometry.outer_ring(i))
			a = AABB(Vector3(ring[0].x, 0, ring[0].y), Vector3.ZERO)
			for q in ring:
				a = a.expand(Vector3(q.x, 0, q.y))
		_near(a.position.x, b.position.x, 0.01)
		_near(a.size.x, b.size.x, 0.01)
		_near(a.size.z, b.size.z, 0.01)
		var tall: float = high["plan"]["ridge_height"]
		_near(scene["plan"]["ridge_height"], tall, 0.01, "height of %d" % i)
	assert_true(checked > 100)


## Every building of the town that the battle look alone makes flat is as high as a silhouette as it
## is close up.
func test_the_towns_buildings_made_flat_keep_their_height() -> void:
	var defaults := BuildingDefaults.shipped()
	var checked := 0
	for i in _set.count():
		if _set.drawable[i] == 0 or not _meshes.made_flat(i):
			continue
		var fine := BuildingMass.build(_set.geometry, i, defaults, 0, 0.0, 4)
		if fine["plan"].is_empty() or fine["plan"].get("round", false):
			continue
		checked += 1
		assert_eq(fine["plan"]["roof_name"], "flat")
		_near(_meshes.silhouette_m(i), fine["plan"]["wall_height"], 0.05, "building %d" % i)
	assert_true(checked > 5, "%d buildings made flat" % checked)


## No balcony of the town reaches into another building, the tiles around included.
func test_no_balcony_of_the_town_reaches_into_a_neighbour() -> void:
	var stacks := 0
	for i in _set.count():
		var facade := _facade(i)
		if facade.is_empty() or not ([&"block", &"tower"].has(facade[0])):
			continue
		var rows := SceneParts.Rows.new()
		rows.u = _set.units_per_m
		_parts.plan_building(rows, i)
		var others := _meshes._neighbours(i)
		for k in range(0, rows.stacks.size(), SceneParts.FLOATS):
			stacks += 1
			var x := Vector2(rows.stacks[k], rows.stacks[k + 8]) / rows.u
			var z := Vector2(rows.stacks[k + 2], rows.stacks[k + 10]) / rows.u
			var at := Vector2(rows.stacks[k + 3], rows.stacks[k + 11]) / rows.u
			var stand := PackedVector2Array(
				[at - 0.5 * x, at + 0.5 * x, at + 0.5 * x + z, at - 0.5 * x + z]
			)
			for ring in others:
				for part in Geometry2D.intersect_polygons(stand, ring):
					var area := BuildingFootprint.area(part)
					assert_true(area < 0.05, "%d: %.2f m2" % [_set.geometry.ids[i], area])
	assert_true(stacks > 50, "%d stacks" % stacks)


## LOD1 of a flat-roofed building has the walls of LOD0: nothing jumps at the hand-over.
func test_both_lods_of_a_block_have_the_same_walls() -> void:
	var defaults := BuildingDefaults.shipped()
	var checked := 0
	for i in _set.count():
		var facade := _facade(i)
		if facade.is_empty() or facade[2]["roof_name"] != "flat" or facade[1] < 4:
			continue
		var fine := BuildingMass.build(_set.geometry, i, defaults, 0, 0.0, 4)
		var coarse := BuildingMass.build(_set.geometry, i, defaults, 1, 0.0, 4)
		assert_eq(fine["walls"]["wall_info"], coarse["walls"]["wall_info"], "building %d" % i)
		checked += 1
	assert_true(checked > 10)


func test_balconies_stand_out_by_their_depth_at_most() -> void:
	var tiles: Dictionary = _set.index[0]
	var stacks := 0
	var worst := 0.0
	for tile: Vector2i in tiles:
		var count := ceili(_set.in_tile(tile).size() / float(SceneParts.PART_BUILDINGS))
		for part in count:
			var rows := _parts.plan_tile(tile, part, count)
			for list: PackedFloat32Array in [rows.large, rows.small, rows.stacks]:
				assert_eq(list.size() % SceneParts.FLOATS, 0)
			stacks += rows.stacks.size() / SceneParts.FLOATS
			for k in range(0, rows.stacks.size(), SceneParts.FLOATS):
				var depth := Vector2(rows.stacks[k + 2], rows.stacks[k + 10]).length()
				worst = maxf(worst, depth / _set.units_per_m)
	assert_true(stacks > 5, "balconies in the cut")
	assert_true(worst <= 1.2001, "a balcony stands out %.2f m" % worst)


func test_a_plan_is_the_same_every_time() -> void:
	var tile: Vector2i = _set.index[0].keys()[0]
	var a := _parts.plan_tile(tile, 0, 1)
	var b := _parts.plan_tile(tile, 0, 1)
	assert_eq(a.large, b.large)
	assert_eq(a.small, b.small)
	assert_eq(a.stacks, b.stacks)


func test_high_has_no_parts_and_its_own_shaders() -> void:
	var plain := BuildingMeshes.new(_set, _meshes.ground)
	var i: int = _set.in_tile(_set.index[0].keys()[0])[0]
	assert_true(plain.mesh_of(i, 0, Vector2.ZERO) != _meshes.mesh_of(i, 0, Vector2.ZERO))
	var again := BuildingMeshes.new(_set, _meshes.ground)
	assert_eq(plain.mesh_of(i, 0, Vector2.ZERO), again.mesh_of(i, 0, Vector2.ZERO))
	for shader: Shader in BuildingField.SHADERS:
		assert_false(shader.code.contains("#define SCENE_LOOK"))
		assert_true(SceneGround.variant_of(shader).code.contains("#define SCENE_LOOK"))
