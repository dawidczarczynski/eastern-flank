extends TestCase
## Where the lawn grass, the shrubs, the trees and the trodden paths of the battle look's towns lie
## (TASK-317c): TownLawn, WornPaths and the battle look's table of TownGreenRules.

const Green := preload("res://tests/unit/test_town_green.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const Trees := preload("res://tests/unit/test_town_trees.gd")
const Shrubs := preload("res://tests/unit/test_town_shrubs.gd")
const GROUND := TownGroundRules.Ground
const SEED := 20240518


func after_each() -> void:
	Paving._alive.clear()


static func scene() -> TownGreenRules:
	return SceneLook.shipped().town_green


func _estate() -> BuildingSet:
	var geometry := Paving.buildings_of(
		[Rect2(0, 0, 60, 12), Rect2(0, 40, 60, 12), Rect2(80, 0, 10, 9), Rect2(100, 0, 4, 4)]
	)
	var roads := _roads()
	return BuildingSet.make(geometry, Vector2.ZERO, false, roads)


func _roads() -> RoadGeometry:
	return Paving.roads_of([Paving.street(2, -20.0, -50.0, 200.0)])


func test_paths_lead_from_the_doors_to_the_street_and_across_the_yard() -> void:
	var paths := WornPaths.make(_estate(), _roads(), Vector2(0.5, 1.5), 60.0, false)
	assert_false(paths.is_empty())
	var to_street := 0
	for e in paths.ends:
		to_street += 1 if absf(e.w + 20.0) < 0.1 or absf(e.y + 20.0) < 0.1 else 0
	# Two entrances of the front block and the house; the shed has none.
	assert_true(to_street >= 3, "%d reach the street" % to_street)
	for half in paths.halves:
		assert_true(half >= 0.25 and half <= 0.75, "0.5 .. 1.5 m wide")
	for e in paths.ends:
		var middle := Vector2(e.x + e.z, e.y + e.w) * 0.5
		assert_true(paths.inside(middle) > 0.0, "the lookup finds %s" % middle)
		for house: Rect2 in [Rect2(0, 0, 60, 12), Rect2(0, 40, 60, 12), Rect2(80, 0, 10, 9)]:
			assert_false(house.has_point(middle), "%s in a house" % middle)
	assert_true(paths.inside(Vector2(500, 500)) < 0.0)
	var again := WornPaths.make(_estate(), _roads(), Vector2(0.5, 1.5), 60.0, false)
	assert_eq(paths.ends, again.ends, "deterministic")


func test_no_paths_without_a_width_or_houses() -> void:
	assert_true(WornPaths.make(_estate(), _roads(), Vector2.ZERO, 60.0, false).is_empty())
	assert_true(WornPaths.make(null, _roads(), Vector2.ONE, 60.0, false).is_empty())


func test_tufts_grow_on_grass_alone_and_not_on_a_path() -> void:
	for ground: int in [
		GROUND.SLABS, GROUND.ASPHALT, GROUND.LAWN, GROUND.ROUGH_GRASS, GROUND.TRODDEN
	]:
		var town := Paving.Town.new().fill(Rect2(0, 0, 64, 64), 4, ground)
		var lawn := TownLawn.new(Green.green_of(town, [], [], scene()), SEED)
		var found := 0
		for y in 60:
			for x in 60:
				found += 0 if lawn.cell_tuft(Vector2i(x + 40, y + 40)).is_empty() else 1
		assert_eq(found > 0, ground in [GROUND.LAWN, GROUND.ROUGH_GRASS], "ground %d" % ground)
	var whole := Paving.Town.new().fill(Rect2(-60, -60, 250, 250), 4, GROUND.LAWN)
	var paths := WornPaths.make(_estate(), _roads(), Vector2(1.5, 1.5), 60.0, false)
	var kept := TownLawn.new(Green.green_of(whole, [], [], scene()), SEED, paths)
	for y in range(-60, 0):
		for x in range(0, 170):
			var tuft := kept.cell_tuft(Vector2i(x, y))
			if not tuft.is_empty():
				assert_true(paths.inside(tuft["position"]) <= 0.0)


func test_the_lawn_and_path_shaders_match() -> void:
	var text := FileAccess.get_file_as_string("res://assets/shaders/town_places.gdshaderinc")
	for line: String in [
		"const uint LAWN_POINT_SALT = %du" % TownLawn.POINT_SALT,
		"const uint LAWN_VALUE_SALT = %du" % TownLawn.VALUE_SALT,
		"const uint LAWN_BARE_SALT = %du" % TownLawn.BARE_SALT,
		"const float LAWN_JITTER = %s;" % TownLawn.JITTER,
		"const float LAWN_BARE_M = %.1f;" % TownLawn.BARE_M,
		"const float LAWN_BARE_KEEP = %s;" % TownLawn.BARE_KEEP,
	]:
		assert_true(text.contains(line), line)
	var paths := FileAccess.get_file_as_string("res://assets/shaders/worn_paths.gdshaderinc")
	assert_true(paths.contains("(m - worn_corner_m) / %.1f" % WornPaths.CELL_M))
	assert_true(paths.contains("& %d" % (WornPaths.ROW - 1)))
	var cells := FileAccess.get_file_as_string("res://assets/shaders/town_places_cells.glsl")
	for shader: String in [paths, cells]:
		assert_true(shader.contains("code %% %d" % WornPaths.CODE_STEP))
		assert_true(shader.contains("code / %d" % WornPaths.CODE_STEP))


## A lawn town of `ground` with a street and a railway through it, on the battle look's table.
func _crossed(ground: int, houses: Array = []) -> TownGreenMap:
	var made := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3, ground)
	return Green.green_of(made, [Paving.street(2)], houses, scene(), [_rail()])


## A straight bed 6 m wide at x = 60 m, as RailRibbons hands it over.
func _rail() -> Array:
	return [PackedVector2Array([Vector2(60, 0), Vector2(60, 250)]), 3.0, Rect2(57, 0, 6, 250)]


func test_no_tuft_grows_on_a_street_a_railway_or_in_a_house() -> void:
	var houses := Green.hamlet(Rect2(90, 20, 90, 90))
	var green := _crossed(GROUND.LAWN, houses)
	var lawn := TownLawn.new(green, SEED)
	lawn.blocked = func(x: float, z: float) -> bool:
		var p := Vector2(x, z) * MapScale.metres_per_unit
		return houses.any(func(house: Rect2) -> bool: return house.has_point(p))
	var found := 0
	# Bands of 14 m round the street and the railway, and one house's yard.
	for area: Rect2 in [Rect2(100, 121, 40, 14), Rect2(53, 60, 14, 40), Rect2(95, 25, 24, 24)]:
		var first := Vector2i((area.position / TownLawn.CELL_M).floor())
		var last := Vector2i((area.end / TownLawn.CELL_M).ceil())
		for y in range(first.y, last.y):
			for x in range(first.x, last.x):
				var tuft := lawn.cell_tuft(Vector2i(x, y))
				if tuft.is_empty():
					continue
				found += 1
				var p: Vector2 = tuft["position"]
				assert_false(absf(p.y - 128.0) < 3.0, "%s on the carriageway" % p)
				assert_false(absf(p.x - 60.0) < 3.0, "%s on the rail bed" % p)
				for house: Rect2 in houses:
					assert_false(house.has_point(p), "%s in a house" % p)
	assert_true(found > 500, "%d tufts beside them" % found)


func test_no_lawn_shrub_grows_on_a_street_or_a_railway() -> void:
	var rules := Shrubs.rules_of(_crossed(GROUND.LAWN))
	var shrubs := Shrubs.shrubs_in(rules, Rect2(12, 0, 230, 250))
	assert_true(shrubs.size() > 50, "%d shrubs" % shrubs.size())
	for shrub in shrubs:
		var at: Vector3 = shrub["position"] * MapScale.metres_per_unit
		assert_true(absf(at.z - 128.0) > 3.0, "%s on the street" % at)
		assert_true(absf(at.x - 60.0) > 3.0, "%s on the rail bed" % at)


func test_no_tree_stands_on_the_strip_between_two_car_parks() -> void:
	var town := Paving.Town.new().fill(Rect2(0, 0, 250, 250), 3, GROUND.LAWN)
	# Asphalt but for a strip one cell wide every 20 m.
	for block: Vector2i in town._classes:
		var classes: PackedByteArray = town._classes[block]
		for k in classes.size():
			@warning_ignore("integer_division")
			if (k / TownData.BLOCK_CELLS) % 5 != 0:
				classes[k] = GROUND.ASPHALT
		town._classes[block] = classes
	var strips := Green.green_of(town, [], [], scene())
	assert_eq(Trees.trees_in(Trees.rules_of(strips), Rect2(10, 10, 230, 230)).size(), 0)
	assert_eq(TownGreenRules.shipped().tree_hard_m, 0.0, "LOW as before")
	var before := Green.green_of(town)
	assert_true(Trees.trees_in(Trees.rules_of(before), Rect2(0, 0, 250, 250)).size() > 3)


func test_a_crowded_cell_lists_every_path() -> void:
	var paths := WornPaths.new()
	for k in 14:
		paths.ends.append(Vector4(1.0 + k, 1.0, 1.0 + k, 15.0))
		paths.halves.append(0.3)
	paths._index()
	assert_eq(paths.dropped, 0)
	for k in 14:
		assert_true(paths.inside(Vector2(1.0 + k, 8.0)) > 0.0, "path %d" % k)


func test_the_paths_of_a_dense_yard_are_not_cut() -> void:
	var paths := WornPaths.new()
	for k in WornPaths.PER_CELL + 5:
		paths.ends.append(Vector4(1.0 + k * 0.1, 1.0, 1.0 + k * 0.1, 9.0))
		paths.halves.append(0.3)
	paths._index()
	assert_eq(paths.dropped, 5, "a full cell says so")
