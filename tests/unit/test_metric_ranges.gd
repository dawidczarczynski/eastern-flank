extends TestCase
## Ranges in metres (TASK-207, ADR 0029 decision 4): the hex range fields of the balance data get
## metre values beside them, filled by the converter (TacticalSpace.hexes_to_m, the tile pitch of
## the tactical map). The hex fields stay until TASK-213.

const ORDERS_DIR := "res://data/orders/"
const UNITS_DIR := "res://data/units/"


func _resources(dir: String) -> Array[Resource]:
	var result: Array[Resource] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".tres"):
			result.append(load(dir + file))
	return result


func test_tile_pitch_is_the_hex_spacing_of_the_tactical_map() -> void:
	# Centre-to-centre distance of two neighbouring hexes on a default-scale map.
	var map := TacticalMap.from_grid(HexGrid.new())
	var pitch := map.hex_centre(Vector2i(1, 0)).distance_to(map.hex_centre(Vector2i.ZERO))
	assert_true(absf(pitch - TacticalSpace.TILE_PITCH_M) < 1e-3, "pitch %f" % pitch)
	assert_eq(TacticalSpace.hexes_to_m(0), 0)
	assert_eq(TacticalSpace.hexes_to_m(3), 750)


func test_converter_fills_the_order_metre_ranges() -> void:
	var def := OrderDefinition.new()
	def.min_range = 1
	def.max_range = 2
	def.class_ranges = {&"mlrs": Vector2i(3, 6)}
	def.fill_metres_from_hexes()
	assert_eq(def.min_range_m, 250)
	assert_eq(def.max_range_m, 500)
	assert_eq(def.class_ranges_m, {&"mlrs": Vector2i(750, 1500)})
	assert_eq(def.range_m_for(&"mlrs"), Vector2i(750, 1500))
	assert_eq(def.range_m_for(&"tank"), Vector2i(250, 500))


## Fails when an order .tres has a hex range and no (or a different) metre value.
func test_every_order_file_has_its_metre_ranges() -> void:
	var checked := 0
	for res in _resources(ORDERS_DIR):
		var def := res as OrderDefinition
		var expected := def.duplicate() as OrderDefinition
		expected.fill_metres_from_hexes()
		assert_eq(def.min_range_m, expected.min_range_m, "%s min_range_m" % def.id)
		assert_eq(def.max_range_m, expected.max_range_m, "%s max_range_m" % def.id)
		assert_eq(def.class_ranges_m, expected.class_ranges_m, "%s class_ranges_m" % def.id)
		if def.max_range > 0:
			checked += 1
	assert_true(checked >= 2, "smoke and blind fire have ranges (%d)" % checked)


## Unit weapon ranges are already metres (TASK-131a); the hex counts derive from them and the
## metre test of a converted hex distance agrees with the hex test.
func test_unit_ranges_agree_with_their_hex_counts() -> void:
	for res in _resources(UNITS_DIR):
		var def := res as UnitDefinition
		for n in range(0, 200):
			var m := float(TacticalSpace.hexes_to_m(n))
			assert_eq(m <= def.max_range_m, n <= def.max_hexes(), "%s max at %d" % [def.id, n])
			assert_eq(m >= def.min_range_m, n >= def.min_hexes(), "%s min at %d" % [def.id, n])


func test_smoke_cloud_has_a_radius() -> void:
	var smoke := OrderRules.definition(OrderRules.SMOKE)
	assert_true(smoke.radius_m > 0, "smoke radius_m")
