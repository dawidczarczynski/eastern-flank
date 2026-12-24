extends TestCase
## The trees of the towns (TASK-274c): TownTreeRules, the GDScript reference of the town pass of
## area_tree_cells.glsl, on fixture towns of one zone each.

const Green := preload("res://tests/unit/test_town_green.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const GROUND := TownGroundRules.Ground
const SEED := 20240518
const INCLUDE := "res://assets/shaders/town_trees.gdshaderinc"
## Metres of the fixture square: 2 x 2 blocks, 26 ha.
const SIDE_M := 512.0


func after_each() -> void:
	Paving._alive.clear()


static func rules_of(
	green: TownGreenMap, table_seed := SEED, parcels: ParcelMap = null
) -> TownTreeRules:
	var mpu := MapScale.metres_per_unit
	var area := Rect2(Vector2.ONE * -100.0 / mpu, Vector2.ONE * 1000.0 / mpu)
	var flat := func(_x: float, _z: float) -> float: return 1.0
	var masks := VegetationMasks.build(area, {})
	var open := AreaTreeRules.new(masks, flat, table_seed, parcels)
	open.green = green
	return TownTreeRules.new(green, open, flat, table_seed)


static func trees_in(rules: TownTreeRules, metres: Rect2) -> Array[Dictionary]:
	var mpu := MapScale.metres_per_unit
	return rules.plan_rect(Rect2(metres.position / mpu, metres.size / mpu))


static func town(zone: int, ground := GROUND.LAWN) -> Paving.Town:
	return Paving.Town.new().fill(Rect2(0, 0, SIDE_M, SIDE_M), zone, ground)


func test_every_zone_has_the_trees_per_hectare_of_the_table() -> void:
	var table := TownGreenRules.shipped()
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	var hectares := SIDE_M * SIDE_M / 10000.0
	for row: Array in [
		[3, GROUND.LAWN, 30.0],
		[6, GROUND.ROUGH_GRASS, 20.0],
	]:
		var habitat := table.habitat(row[0], row[1], 0)
		assert_eq(table.trees_by_habitat[habitat], row[2], "the table, zone %d" % row[0])
		var trees := trees_in(rules_of(Green.green_of(town(row[0], row[1]))), square)
		var density := trees.size() / hectares
		assert_true(absf(density / row[2] - 1.0) <= 0.2, "zone %d: %.1f / ha" % [row[0], density])
		for tree in trees:
			var species: StringName = TreeSpecies.all()[tree["species"]]
			var tall: float = tree["height_scale"] * VegetationRanges.species_height_m(species)
			var limits := table.tree_height_by_habitat[habitat]
			assert_true(tall >= limits.x - 0.01 and tall <= limits.y + 0.01, "%.1f m" % tall)


func test_garden_trees_stand_round_the_houses_alone() -> void:
	var houses := Green.hamlet(Rect2(0, 0, 256, SIDE_M))
	for zone: int in [4, 7, 8]:
		var green := Green.green_of(town(zone), [], houses)
		var free := 0
		for at in green.size.x * green.size.y:
			var garden := green.habitat(at) == TownGreenRules.Habitat.GARDEN
			free += 1 if garden and green.keep(at) < TownGreenRules.Keep.TREES else 0
		var trees := trees_in(rules_of(green), Rect2(0, 0, SIDE_M, SIDE_M))
		var density := trees.size() / (free * TownGreenMap.CELL_M * TownGreenMap.CELL_M / 10000.0)
		assert_true(absf(density / 15.0 - 1.0) <= 0.25, "zone %d: %.1f / ha" % [zone, density])
		for tree in trees:
			var p: Vector3 = tree["position"] * MapScale.metres_per_unit
			var off := Green.from_houses(Vector2(p.x, p.z), houses)
			assert_true(off <= 25.0 + 3.0, "zone %d: %.1f m from a house" % [zone, off])


func test_no_garden_tree_stands_on_a_field() -> void:
	var field := Rect2(60, 0, 100, SIDE_M)
	var houses := Green.hamlet(Rect2(0, 0, 256, SIDE_M))
	for zone: int in [4, 7]:
		var rules := rules_of(
			Green.green_of(town(zone), [], houses), SEED, Green.parcels_over(field)
		)
		var trees := trees_in(rules, Rect2(0, 0, SIDE_M, SIDE_M))
		assert_true(trees.size() > 20, "%d trees" % trees.size())
		for tree in trees:
			var p: Vector3 = tree["position"] * MapScale.metres_per_unit
			assert_false(
				field.grow(5.0).has_point(Vector2(p.x, p.z)), "zone %d: a tree at %s" % [zone, p]
			)


func test_the_inner_town_has_trees_only_in_parks_cemeteries_and_on_squares() -> void:
	for kind in ["leisure=park", "landuse=cemetery", "place=square"]:
		var made := town(1 if kind == "place=square" else 2)
		var park := Rect2(100, 100, 300, 200)
		made.add_area(1, Green.tag(kind), Green.ring(park))
		var trees := trees_in(rules_of(Green.green_of(made)), Rect2(0, 0, SIDE_M, SIDE_M))
		var density := trees.size() / 6.0
		assert_true(absf(density / 50.0 - 1.0) <= 0.2, "%s: %.1f / ha" % [kind, density])
		for tree in trees:
			var p: Vector3 = tree["position"] * MapScale.metres_per_unit
			assert_true(park.grow(3.0).has_point(Vector2(p.x, p.z)), "%s at %s" % [kind, p])
	for ground in [1, 2, 3, 4, GROUND.TRODDEN]:
		var hard := rules_of(Green.green_of(town(3, ground)))
		assert_eq(trees_in(hard, Rect2(0, 0, SIDE_M, SIDE_M)).size(), 0, "class %d" % ground)


func test_trees_keep_away_from_houses_and_streets() -> void:
	var houses: Array = []
	for x in 4:
		for y in 3:
			houses.append(Rect2(30 + x * 55, 20 + y * 75 + (20 if y > 0 else 0), 15, 40))
	var walks := TownPavingRules.shipped()
	for zone in [3, 4]:
		var runs := [Paving.street(3, 80.0), Paving.street(4, 240.0)]
		var green := Green.green_of(town(zone), runs, houses)
		var trees := trees_in(rules_of(green), Rect2(0, 0, 256, 256))
		assert_true(trees.size() > 20, "zone %d: %d trees" % [zone, trees.size()])
		var least := 6.0 if zone == 3 else 4.0
		for tree in trees:
			var at: Vector3 = tree["position"] * MapScale.metres_per_unit
			var p := Vector2(at.x, at.z)
			var off := Green.from_houses(p, houses)
			assert_true(off >= least, "zone %d: %.1f m from a house" % [zone, off])
			assert_true(absf(p.y - 80.0) >= walks.reach_m(zone, 3) + 3.0, "sidewalk, class 3")
			assert_true(absf(p.y - 240.0) >= walks.reach_m(zone, 4) + 3.0, "sidewalk, class 4")


func test_the_open_country_leaves_the_town_ground_and_keeps_its_trees_elsewhere() -> void:
	var rules := rules_of(Green.green_of(town(3)))
	var open := rules._open
	var mpu := MapScale.metres_per_unit
	var area := Rect2(Vector2.ONE * -100.0 / mpu, Vector2.ONE * 1000.0 / mpu)
	var with_town := open.plan_rect(area)
	open.green = null
	var kept: Array[Dictionary] = []
	for tree in open.plan_rect(area):
		var p: Vector3 = tree["position"] * mpu
		if not Rect2(0, 0, SIDE_M, SIDE_M).has_point(Vector2(p.x, p.z)):
			kept.append(tree)
	assert_true(kept.size() > 10, "%d trees outside" % kept.size())
	assert_eq(with_town, kept, "the same trees outside the town, none in it")
	var before := open.plan_rect(area)
	for zone: int in [7, 8]:
		open.green = Green.green_of(town(zone), [Paving.street(3)])
		assert_eq(open.plan_rect(area), before, "a village keeps its trees, zone %d" % zone)
	open.green.pave([[Vector2(0, 256), Vector2(SIDE_M, 256), 256.0]])
	assert_eq(open.plan_rect(area), kept, "but on a sidewalk")


func test_a_tree_depends_on_its_cell_alone() -> void:
	var green := Green.green_of(town(3))
	var rules := rules_of(green)
	var whole := {}
	for tree in trees_in(rules, Rect2(0, 0, 256, 256)):
		whole[tree["cell"]] = tree
	var parts := 0
	for quarter in [3, 1, 0, 2]:
		var corner := Vector2(quarter % 2, quarter / 2) * 128.0
		for tree in trees_in(rules, Rect2(corner, Vector2(128, 128))):
			assert_eq(tree, whole[tree["cell"]])
			parts += 1
	assert_eq(parts, whole.size())
	var other := trees_in(rules_of(green, SEED + 1), Rect2(0, 0, 256, 256))
	assert_true(not other.is_empty() and not whole.has(other[0]["cell"]) or other.size() != parts)


func test_the_shader_has_the_same_constants_and_formulas() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	for line in [
		"const uint TOWN_TREE_POINT_SALT = %du;" % TownTreeRules.POINT_SALT,
		"const uint TOWN_TREE_VALUE_SALT = %du;" % TownTreeRules.VALUE_SALT,
		"const uint TOWN_TREE_CLUMP_SALT = %du;" % TownTreeRules.CLUMP_SALT,
		"const float TOWN_TREE_JITTER = %s;" % TownTreeRules.JITTER,
		"const int TOWN_TREE_PART_CHANCE = %d;" % TownTreeRules.PART_CHANCE,
		"const int TOWN_TREE_PART_HEIGHT = %d;" % TownTreeRules.PART_HEIGHT,
		"const int TOWN_TREE_PART_WIDTH = %d;" % TownTreeRules.PART_WIDTH,
		"const int TOWN_TREE_PART_SPECIES = %d;" % TownTreeRules.PART_SPECIES,
		"const float TOWN_TREE_CLUMP_FROM = %s;" % TownTreeRules.CLUMP_FROM,
		"const float TOWN_TREE_WIDTH_MIN = %s;" % TownTreeRules.WIDTH_MIN,
		"const float TOWN_TREE_WIDTH_SPAN = %s;" % TownTreeRules.WIDTH_SPAN,
		"town_keep(c) >= (found == TOWN_ESTATE ? TOWN_KEEP_ESTATE : TOWN_KEEP_TREES)",
		(
			"height = mix(limits.x, limits.y, veg_unit(h, TOWN_TREE_PART_HEIGHT))"
			+ " / town_species_m[species];"
		),
		"area_parcel_blocks(p + steps[k] * town_field_edge)",
		"cell_class == 0 && (area_texel_byte(p) == AREA_KEEP_OFF || area_is_forest(p))",
	]:
		assert_true(text.contains(line), line)
	assert_eq(text.count("\nconst "), 11, "every constant is checked")
