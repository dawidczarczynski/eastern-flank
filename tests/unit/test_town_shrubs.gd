extends TestCase
## The shrubs of the towns (TASK-274c): ShrubRules on the town ground, the GDScript reference of
## the TOWN_GREEN part of shrub_rules.gdshaderinc.

const Green := preload("res://tests/unit/test_town_green.gd")
const Trees := preload("res://tests/unit/test_town_trees.gd")
const Paving := preload("res://tests/unit/test_town_paving.gd")
const GROUND := TownGroundRules.Ground
const SIDE_M := 256.0


func after_each() -> void:
	Paving._alive.clear()


static func rules_of(green: TownGreenMap, parcels: ParcelMap = null) -> ShrubRules:
	var mpu := MapScale.metres_per_unit
	var area := Rect2(Vector2.ONE * -100.0 / mpu, Vector2.ONE * 500.0 / mpu)
	var masks := VegetationMasks.build(area, {})
	var flat := func(_x: float, _z: float) -> float: return 1.0
	var rules := ShrubRules.new(masks, flat, Trees.SEED, parcels)
	rules.green = green
	return rules


static func shrubs_in(rules: ShrubRules, metres: Rect2) -> Array[Dictionary]:
	var mpu := MapScale.metres_per_unit
	return rules.plan_rect(Rect2(metres.position / mpu, metres.size / mpu))


static func town(zone: int, ground: int) -> Paving.Town:
	return Paving.Town.new().fill(Rect2(0, 0, SIDE_M, SIDE_M), zone, ground)


func test_wasteland_is_overgrown_and_lawns_carry_no_scrub() -> void:
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	var hectares := SIDE_M * SIDE_M / 10000.0
	for row: Array in [
		[6, GROUND.ROUGH_GRASS, 200.0],
		[6, GROUND.SCRUB, 200.0],
		[6, GROUND.LAWN, 0.0],
		[3, GROUND.LAWN, 0.0],
		[5, GROUND.ASPHALT, 0.0],
		[6, GROUND.TRODDEN, 0.0],
	]:
		var found := shrubs_in(rules_of(Green.green_of(town(row[0], row[1]))), square)
		var density := found.size() / hectares
		var label := "zone %d class %d: %.0f / ha" % [row[0], row[1], density]
		assert_true(absf(density - row[2]) <= 0.2 * row[2], label)


func test_only_thujas_grow_on_the_lawns_and_only_by_a_house() -> void:
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	var lawn := town(4, GROUND.LAWN)
	assert_eq(shrubs_in(rules_of(Green.green_of(lawn)), square).size(), 0, "an open meadow")
	var houses := Green.hamlet(square)
	var found := shrubs_in(rules_of(Green.green_of(lawn, [], houses)), square)
	var thujas := 0
	for shrub in found:
		if shrub["kind"] == ShrubRules.Kind.JUNIPER:
			thujas += 1
			assert_true(shrub["height_m"] >= 1.5 and shrub["height_m"] <= 4.5)
			var at: Vector3 = shrub["position"] * MapScale.metres_per_unit
			var off := Green.from_houses(Vector2(at.x, at.z), houses)
			assert_true(off >= 4.0 and off <= 14.0 + 3.0, "%.1f m from a house" % off)
	assert_true(thujas > 40 and thujas > found.size() / 2, "%d of %d" % [thujas, found.size()])


func test_no_thuja_stands_on_a_field() -> void:
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	var field := Rect2(60, 0, 100, SIDE_M)
	var green := Green.green_of(town(4, GROUND.LAWN), [], Green.hamlet(square))
	var found := 0
	for shrub in shrubs_in(rules_of(green, Green.parcels_over(field)), square):
		if shrub["town"] == TownGreenRules.Habitat.GARDEN:
			var p: Vector3 = shrub["position"] * MapScale.metres_per_unit
			assert_false(field.grow(5.0).has_point(Vector2(p.x, p.z)), "a thuja at %s" % p)
			found += 1
	assert_true(found > 20, "%d thujas" % found)


func test_a_village_keeps_the_shrubs_it_had() -> void:
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	for zone: int in [7, 8]:
		var made := town(zone, GROUND.LAWN)
		var rules := rules_of(Green.green_of(made, [Paving.street(3)], Green.hamlet(square)))
		var after := {}
		for shrub in shrubs_in(rules, square):
			after[shrub["cell"]] = shrub
		rules.green = null
		var before := shrubs_in(rules, square)
		assert_true(before.size() > 5, "%d shrubs" % before.size())
		for shrub in before:
			assert_true(after.has(shrub["cell"]), "zone %d: still there" % zone)


func test_shrubs_keep_off_the_street_and_stay_as_they_were_outside() -> void:
	var made := town(6, GROUND.ROUGH_GRASS)
	var runs := [Paving.street(4, 128.0)]
	var rules := rules_of(Green.green_of(made, runs))
	var half := 2.0
	for shrub in shrubs_in(rules, Rect2(12, 0, 232, SIDE_M)):
		var z: float = shrub["position"].z * MapScale.metres_per_unit
		assert_true(absf(z - 128.0) > half, "a shrub on the carriageway")
	var outside := Rect2(270, 0, 110, SIDE_M)
	var with_town := shrubs_in(rules, outside)
	rules.green = null
	assert_true(with_town.size() > 5)
	assert_eq(with_town, shrubs_in(rules, outside), "the open country")


func test_a_scrub_polygon_in_the_open_adds_shrubs_and_moves_none() -> void:
	var made := town(6, GROUND.NONE)
	made.add_area(1, Green.tag("natural=scrub"), Green.ring(Rect2(20, 20, 200, 200)))
	var rules := rules_of(Green.green_of(made))
	var square := Rect2(0, 0, SIDE_M, SIDE_M)
	var after := {}
	for shrub in shrubs_in(rules, square):
		after[shrub["cell"]] = shrub
	rules.green = null
	var before := shrubs_in(rules, square)
	assert_true(after.size() > before.size() + 600, "%d -> %d" % [before.size(), after.size()])
	for shrub in before:
		assert_true(after.has(shrub["cell"]), "still there")


func test_the_shader_reads_as_the_reference() -> void:
	var text := FileAccess.get_file_as_string("res://assets/shaders/shrub_rules.gdshaderinc")
	for line in [
		"bool lawn = cell_class == TOWN_SOFT_FIRST && found != TOWN_GARDEN;",
		"found == TOWN_NONE || (lawn && town_lawn_scrub <= 0.0)",
		"density = shrub_clump_density(p) * town_lawn_scrub;",
		"found == TOWN_WASTE || found == TOWN_ROUGH ? shrub_clump_density(p) : 1.0",
		"roll >= town_scrub_chance[found] * density",
		"keep >= (found == TOWN_GARDEN ? TOWN_KEEP_TREES : TOWN_KEEP_PLANTS)",
		"town_takes(c, cell_class) || keep >= TOWN_KEEP_PAVED ? 0 : -1;",
		"found == TOWN_GARDEN && town_house(c) < TOWN_BY_HOUSE",
		"shrub_crop(p + steps[k] * town_field_edge) != SHRUB_CROP_NONE",
		"cell_class == 0 && shrub_ground(p) == SHRUB_NONE ? -1 : 1",
		"pick < upto.x ? 0 : (pick < upto.y ? 1 : (pick < upto.z ? 3 : 2))",
	]:
		assert_true(text.contains(line), line)
