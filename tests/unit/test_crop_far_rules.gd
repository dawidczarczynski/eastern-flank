extends TestCase
## CropFarRules, the GDScript reference of the crops' mid band (TASK-251), over the crop rules'
## fixture (two crop parcels, wheat west and maize east, rows along z, a road across): the band
## grows in where the near ring sinks (near + band = 1), sinks and blends into the terrain colour at
## its far end, keeps every card through the band (no hash switch), stands on the near plants'
## rows, only on standing kinds, and the include's constants match.

const CropRulesTest := preload("res://tests/unit/test_crop_plant_rules.gd")
const ShrubRulesTest := preload("res://tests/unit/test_shrub_rules.gd")
const INCLUDE := "res://assets/shaders/crop_far_rules.gdshaderinc"

static var _near: CropPlantRules
static var _rules: CropFarRules


func before_all() -> void:
	MapScale.reset()
	_near = CropRulesTest._make_rules(CropRulesTest.SEED)
	_rules = CropFarRules.new(_near, LookPreset.vegetation())


func after_all() -> void:
	_near = null
	_rules = null
	MapScale.reset()


## Every card whose cell centre lies in `metres` (a rectangle in metres).
static func cards_in(rules: CropFarRules, metres: Rect2) -> Array[Dictionary]:
	var cells := VegetationHash.cells_of(ShrubRulesTest.rect_u(metres), rules.cell_units)
	var result: Array[Dictionary] = []
	for j in range(cells.position.y, cells.end.y):
		for i in range(cells.position.x, cells.end.x):
			var c := rules.card(Vector2i(i, j))
			if not c.is_empty():
				result.append(c)
	return result


func test_the_look_values_are_the_band_defaults() -> void:
	var values := LookPreset.vegetation()
	assert_eq(values["crop_far_range_m"], 250.0)
	assert_eq(values["crop_far_cell_m"], 2.0)
	assert_eq(values["crop_fade_from"], 0.5, "shared with the near ring")
	for key: String in ["crop_far_height_k", "crop_far_density", "crop_far_end_from"]:
		assert_true(values.has(key), key)
	assert_eq(_rules.reach_m, 250.0)
	assert_eq(_rules.cell_m, 2.0)
	assert_eq(_rules.height_k, float(values["crop_far_height_k"]))
	assert_true(_rules.height_k > 1.0, "taller than the near plants")
	assert_eq(_rules.density, float(values["crop_far_density"]))


## The band factor, noise-free: 0 up to 30 m, 1 from 60 m on, monotonic between.
func test_the_band_grows_in_over_the_near_ring_band() -> void:
	var ring := VegetationRing.new(0, 30.0, 60.0, 0.0, 40.0)
	var near := CropRulesTest._make_rules(CropRulesTest.SEED)
	near.ring = ring
	var rules := CropFarRules.new(near, LookPreset.vegetation())
	var p := Vector2(700.0, 210.0)
	assert_eq(rules.band_factor(30.0, p), 0.0, "30 m")
	assert_true(absf(rules.band_factor(45.0, p) - 0.5) < 1.0e-6, "45 m")
	assert_eq(rules.band_factor(60.0, p), 1.0, "60 m")
	assert_eq(rules.band_factor(10.0, p), 0.0)
	var last := -1.0
	for d in range(20, 80):
		var f := rules.band_factor(float(d), p)
		assert_true(f >= last, "monotonic at %d m" % d)
		last = f


## Near + band = 1 everywhere on the band (the noise included): >= 16 distances x >= 8 points.
func test_near_and_band_add_up_to_one() -> void:
	var points: Array[Vector2] = []
	for i in 8:
		points.append(Vector2(650.0 + 37.0 * i, 150.0 + 23.0 * i))
	var shifts := {}
	for p in points:
		shifts[snappedf(_near.ring.shift_m(p), 0.01)] = true
		for step in 17:
			var d := 20.0 + step * 3.0
			var sum := _near.height_factor(d, p) + _rules.band_factor(d, p)
			assert_true(absf(sum - 1.0) < 1.0e-6, "%.1f m at %s: %f" % [d, p, sum])
	assert_true(shifts.size() >= 4, "the noise moves the band per place")


## The far end: full height to 0.8 x the reach, none at the reach, continuous.
func test_the_band_sinks_at_its_far_end() -> void:
	assert_eq(_rules.end_factor(30.0), 1.0)
	assert_eq(_rules.end_factor(60.0), 1.0)
	assert_eq(_rules.end_factor(0.8 * 250.0), 1.0)
	assert_eq(_rules.end_factor(250.0), 0.0)
	assert_eq(_rules.end_factor(300.0), 0.0)
	assert_true(absf(_rules.end_factor(225.0) - 0.5) < 1.0e-6)
	var p := Vector2(700.0, 210.0)
	var d := 0.0
	while d < 300.0:
		var a := _rules.height_factor(d, p)
		var b := _rules.height_factor(d + 0.1, p)
		assert_true(absf(b - a) < 0.02, "continuous at %.1f m" % d)
		d += 0.1
	assert_eq(_rules.height_factor(100.0, p), 1.0, "full in the middle of the band")
	assert_eq(_rules.height_factor(250.0, p), 0.0)


## The colour: the card's own inside the band, the terrain's at the far end (the near crops' twin
## CropPlantRules.ground_colour is the target) and where it grows in.
func test_the_card_blends_into_the_terrain_colour_at_the_far_end() -> void:
	var p := Vector2(700.0, 210.0)
	assert_eq(_rules.blend(100.0, p), 0.0)
	assert_eq(_rules.blend(0.8 * 250.0, p), 0.0)
	assert_eq(_rules.blend(250.0, p), 1.0)
	assert_true(absf(_rules.blend(225.0, p) - 0.5) < 1.0e-6)
	assert_eq(_rules.blend(10.0, p), 1.0, "not grown in: the ground")
	var ground := CropRulesTest._fixed_ground()
	var layer := Color(0.1, 0.2, 0.05)
	var catalog := CropCatalog.load_default()
	var wheat := FieldParcels.Kind.WHEAT
	var terrain := CropPlantRules.ground_colour(wheat, 0.25, p, ground, layer, 1.0, catalog)
	var own := Color(0.2, 0.5, 0.1)
	assert_eq(CropPlantRules.blended_albedo(own, terrain, _rules.blend(250.0, p)), terrain)
	assert_eq(CropPlantRules.blended_albedo(own, terrain, _rules.blend(150.0, p)), own)
	assert_true(absf(terrain.r - 0.43877) < 2.0e-4, "the near crops' fixed terrain colour")


## No card is dropped by a hash inside the band: every card of a patch stands at every distance of
## the band, sunk or grown by its continuous factor.
func test_every_card_stands_through_the_band() -> void:
	var cards := cards_in(_rules, Rect2(650.0, 150.0, 60.0, 60.0))
	assert_true(cards.size() > 500, "%d cards" % cards.size())
	for c in cards:
		var p: Vector2 = c["position"]
		for d: float in [70.0, 120.0, 190.0]:
			assert_eq(_rules.height_factor(d, p), 1.0)
		assert_true(_rules.height_factor(240.0, p) > 0.0)
		assert_false(c.has("fade"))


## The cards cover the parcel: one per cell (density 1) away from its edges.
func test_a_standing_crop_has_a_card_in_nearly_every_cell() -> void:
	var metres := Rect2(650.0, 150.0, 60.0, 60.0)
	var cards := cards_in(_rules, metres)
	var cells := metres.get_area() / (_rules.cell_m * _rules.cell_m)
	assert_true(cards.size() >= 0.9 * cells, "%d of %d cells" % [cards.size(), int(cells)])


## Rows: a card's centre lies on a near row line (k + 0.5) x the row spacing, and the near plant at
## the same place lies on the same row.
func test_cards_stand_on_the_near_plants_rows() -> void:
	var cards := cards_in(_rules, Rect2(700.0, 200.0, 30.0, 30.0))
	assert_true(cards.size() > 100)
	for c in cards:
		var spacing := _near.spacings[c["kind"]]
		var across := (c["position"] as Vector2).dot(c["normal"])
		assert_true(absf(across - (c["row"] + 0.5) * spacing) < 1.0e-4, "on its row")
		assert_eq(CropFarRules.row_of(across, spacing), c["row"])
	var segments := CropRulesTest.segments_in(_near, Rect2(700.0, 200.0, 30.0, 30.0))
	assert_true(segments.size() > 100)
	for s in segments:
		var spacing := _near.spacings[s["kind"]]
		var across := (s["position"] as Vector2).dot(s["normal"])
		assert_eq(CropFarRules.row_of(across, spacing), s["row"], "the same row function")


## Only the standing kinds (CropKind.PlantMesh.STRIP) carry cards.
func test_only_standing_kinds_carry_cards() -> void:
	var catalog := CropCatalog.load_default()
	var standing := {}
	for kind in catalog.kinds:
		var k := FieldParcels.CROPS.find(kind.kind_name)
		standing[kind.kind_name] = _rules.is_standing(k)
	for name: StringName in [&"wheat", &"green", &"rape", &"maize"]:
		assert_true(standing[name], "%s stands" % name)
	for name: StringName in [&"stubble", &"ploughed", &"meadow"]:
		assert_false(standing[name], "%s has no card" % name)
	for name: StringName in [&"wheat", &"green", &"rape", &"maize", &"stubble", &"ploughed"]:
		var rules := CropFarRules.new(_rules_on(FieldParcels.CROPS.find(name)))
		var count := cards_in(rules, Rect2(650.0, 150.0, 30.0, 30.0)).size()
		if standing[name]:
			assert_true(count > 100, "%s: %d cards" % [name, count])
			for c in cards_in(rules, Rect2(650.0, 150.0, 10.0, 10.0)):
				var range_m: Vector2 = catalog.get_kind(name).plant_height_m
				var hi := range_m.y * 1.1 * rules.height_k
				assert_true(c["height_m"] <= hi + 1.0e-6 and c["height_m"] > 0.0)
		else:
			assert_eq(count, 0, "%s: no cards" % name)


## Near rules over the fixture with the west parcel of `kind`.
static func _rules_on(kind: int) -> CropPlantRules:
	var near := CropRulesTest._make_rules(CropRulesTest.SEED)
	var parcels := ShrubRulesTest.fixture_parcels()
	var bytes := parcels.image.get_data()
	for i in range(0, bytes.size(), 2):
		if bytes[i] == 1:
			bytes[i] = kind
	parcels.image = Image.create_from_data(
		parcels.image.get_width(), parcels.image.get_height(), false, Image.FORMAT_RG8, bytes
	)
	return CropPlantRules.new(near._masks, parcels, CropRulesTest.SEED, LookPreset.vegetation())


## Nothing on the balk, the road, or outside the parcels; the card lies on crop interior.
func test_no_card_off_the_crop_interior() -> void:
	var road := cards_in(_rules, Rect2(700.0, CropRulesTest.ROAD_Z_M - 6.0, 40.0, 12.0))
	for c in road:
		var p: Vector2 = c["position"]
		assert_true(absf(p.y - CropRulesTest.ROAD_Z_M) > CropRulesTest.ROAD_HALF_M, "%s" % p)
	for c in cards_in(_rules, Rect2(650.0, 150.0, 40.0, 40.0)):
		var p: Vector2 = c["position"]
		var normal: Vector2 = c["normal"]
		var dir: Vector2 = c["dir"]
		for offset: Vector2 in [
			normal * 0.5 * c["width_m"], dir * 0.5 * c["length_m"], -dir * 0.5 * c["length_m"]
		]:
			assert_true(_near.is_crop(p + offset))


func test_fixed_cells_give_fixed_cards() -> void:
	var first := Vector2i(
		roundi(ShrubRulesTest.u(1000.0) / _rules.cell_units),
		roundi(ShrubRulesTest.u(300.0) / _rules.cell_units)
	)
	var a := _rules.card(first)
	assert_false(a.is_empty())
	assert_eq(a["kind"], FieldParcels.Kind.WHEAT)
	var again := CropFarRules.new(CropRulesTest._make_rules(CropRulesTest.SEED)).card(first)
	assert_eq(again, a, "a pure function of the cell")
	var other := CropFarRules.new(CropRulesTest._make_rules(CropRulesTest.SEED + 1)).card(first)
	assert_eq(other["row"], a["row"], "the rows do not depend on the seed")
	assert_eq(other["position"], a["position"])


func test_the_include_carries_the_rules_constants() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var expected := {
		"CROP_FAR_SALT": CropFarRules.CARD_SALT,
		"CROP_FAR_PART_KEEP": CropFarRules.PART_KEEP,
		"CROP_FAR_PART_HEIGHT": CropFarRules.PART_HEIGHT,
		"CROP_FAR_PART_VARIATION": CropFarRules.PART_VARIATION,
		"CROP_FAR_PART_LEAN": CropFarRules.PART_LEAN,
		"CROP_FAR_PART_MIRROR": CropFarRules.PART_MIRROR,
		"CROP_FAR_PART_TINT": CropFarRules.PART_TINT,
		"CROP_FAR_PART_PHASE": CropFarRules.PART_PHASE,
		"CROP_FAR_STANDING": CropKind.PlantMesh.STRIP,
	}
	var regex := RegEx.create_from_string("const (?:u?int|float) (CROP_FAR_\\w+) = ([-0-9.xu]+);")
	var found := {}
	for m in regex.search_all(text):
		found[m.get_string(1)] = m.get_string(2).trim_suffix("u").to_float()
	for key: String in expected:
		assert_true(found.has(key), "%s in the include" % key)
		assert_eq(found.get(key, -1.0), float(expected[key]), key)
	assert_eq(found.size(), expected.size(), "every constant is checked")
	# The same expressions as the reference.
	assert_true(
		text.contains("return 1.0 - veg_ring_height(shrub_seed, distance_m, p_m, crop_ring);")
	)
	assert_true(
		text.contains("return 1.0 - smoothstep(crop_far.y * crop_far.x, crop_far.x, distance_m);")
	)
	assert_true(text.contains("return int(floor(across / row_m));"))
	var uniform := _rules.uniform()
	assert_eq(uniform, Vector4(250.0, _rules.end_from, _rules.height_k, _rules.density))
