extends TestCase
## The lake shores of the GPU vegetation (TASK-223k): ShoreField (depth band round a lake from the
## WaterTerrain), the reed, lily and carr rules (the GDScript reference of grass_rules.gdshaderinc /
## shrub_rules.gdshaderinc) over a synthetic lake with a data bridge and a built-up shore.

const SEED := 9001
const LAKE_CENTRE := Vector2(600.0, 600.0)
const LAKE_HALF_M := 150.0
const LEVEL_M := 100.0
## The land round the lake, metres above the lake level.
const LAND_M := 1.0
const SHORE_INCLUDE := "res://assets/shaders/shrub_rules.gdshaderinc"
const GRASS_INCLUDE := "res://assets/shaders/grass_rules.gdshaderinc"

static var _terrain: WaterTerrain
static var _field: ShoreField
static var _masks: VegetationMasks


func before_all() -> void:
	MapScale.reset()
	VisualScale.apply(VisualScale.TRUE_PRESET)
	LookPreset.apply(&"muted_summer")
	var water := WaterGeometry.new()
	water.polygon_ids.append(1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(LEVEL_M)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	var ring := PackedVector2Array(
		[
			LAKE_CENTRE + Vector2(-LAKE_HALF_M, -LAKE_HALF_M),
			LAKE_CENTRE + Vector2(-LAKE_HALF_M, LAKE_HALF_M),
			LAKE_CENTRE + Vector2(LAKE_HALF_M, LAKE_HALF_M),
			LAKE_CENTRE + Vector2(LAKE_HALF_M, -LAKE_HALF_M),
		]
	)
	water.ring_sizes.append(ring.size())
	water.ring_points.append_array(ring)
	# A road bridge over the lake's east shore.
	water.bridge_way_ids.append(1)
	water.bridge_kinds.append(WaterGeometry.BridgeKind.ROAD)
	water.bridge_positions.append(LAKE_CENTRE + Vector2(LAKE_HALF_M, 0.0))
	water.bridge_lengths.append(30.0)
	var settings := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	settings.smoothing_m = 0.0
	var bounds := Rect2(0.0, 0.0, 1200.0, 1200.0)
	var field := RenderHeightfield.from_dem(
		func(_p: Vector2) -> float: return LEVEL_M + LAND_M, bounds, settings
	)
	_terrain = WaterTerrain.from_field(
		field, water, MapScale.metres_per_unit, Vector2(1.0, 0.0), settings
	)
	# Built-up land on the south shore, x 450..550.
	var n := 60
	var cell := 1200.0 / n
	var cells := PackedByteArray()
	cells.resize(n * n)
	for j in n:
		for i in n:
			var c := Vector2((i + 0.5) * cell, (j + 0.5) * cell)
			var urban := c.x > 450.0 and c.x < 550.0 and c.y > 740.0 and c.y < 800.0
			cells[j * n + i] = LandCover.Kind.URBAN if urban else LandCover.Kind.OPEN
	var cover := LandCover.from_cells(
		cells, n, n, Vector2.ONE * MapScale.to_units(cell) * 0.5, MapScale.to_units(cell)
	)
	_field = ShoreField.build(_terrain, cover)
	var area := Rect2(0.0, 0.0, MapScale.to_units(1200.0), MapScale.to_units(1200.0))
	_masks = VegetationMasks.build(
		area, {"water": _terrain.network, "cover": cover, "shore": _field}
	)


func after_all() -> void:
	_terrain = null
	_field = null
	_masks = null
	LookPreset.reset()
	VisualScale.reset()
	MapScale.reset()


func _grass_rules() -> GrassRules:
	return GrassRules.new(
		_masks, func(_x: float, _z: float) -> float: return 1.0, Vector2.ZERO, SEED, null
	)


## The point `d` metres out into the lake from its west shore (negative: land), at z = `z`.
func _west(d: float, z := 600.0) -> Vector2:
	return Vector2(LAKE_CENTRE.x - LAKE_HALF_M + d, z)


func test_the_depth_code_round_trips() -> void:
	for d in [-4.0, -1.0, 0.0, 0.2, 1.2, 2.0, 4.0]:
		assert_true(absf(ShoreField.decode_depth(ShoreField.encode_depth(d)) - d) < 0.03, "%f" % d)
	assert_eq(ShoreField.encode_depth(99.0), 255)
	assert_true(ShoreField.encode_depth(-99.0) >= 1, "0 is reserved for no data")


func test_the_depth_follows_the_terrain_bed() -> void:
	# The bed falls lake_shore_slope from the shoreline; the land stays at the bank height.
	var slope := _terrain.settings.lake_shore_slope
	for d in [8.0, 16.0, 24.0]:
		var s := _field.sample(_west(d))
		assert_false(s.is_empty(), "data %f m out" % d)
		var truth := LEVEL_M - _terrain.height_m(_west(d))
		assert_true(absf(float(s["depth"]) - truth) < 0.12, "depth %f vs %f" % [s["depth"], truth])
		assert_true(absf(float(s["depth"]) - slope * d) < 0.2, "the data's slope at %f m" % d)
		assert_true(absf(float(s["slope"]) - slope) < 0.03, "bed slope %f" % s["slope"])
	var land := _field.sample(_west(-12.0))
	assert_true(float(land["depth"]) < 0.0, "land is above the water")


func test_nothing_far_from_the_shore_and_nothing_on_a_bridge_or_built_up_land() -> void:
	assert_true(_field.sample(LAKE_CENTRE).is_empty(), "no data in the deep middle")
	assert_true(_field.sample(Vector2(50.0, 50.0)).is_empty(), "no data away from the lake")
	var bridge := LAKE_CENTRE + Vector2(LAKE_HALF_M, 0.0)
	for dz in [-12.0, 0.0, 12.0]:
		assert_true(_field.sample(bridge + Vector2(-10.0, dz)).is_empty(), "bridge %f" % dz)
	assert_true(_field.sample(Vector2(500.0, 750.0)).is_empty(), "built-up land")
	# The water in front of the built-up shore (south shore x 450..550): none within 12 m of it.
	assert_true(_field.sample(Vector2(500.0, 732.0)).is_empty(), "water in front of a village")
	assert_false(_field.sample(Vector2(500.0, 720.0)).is_empty(), "farther out there is data")


func test_the_reed_density_bands() -> void:
	assert_eq(ShoreField.reed_density(0.0, 0.05, 1.0), 0.0, "dry land")
	assert_eq(ShoreField.reed_density(-0.5, 0.05, 1.0), 0.0, "above the water")
	assert_eq(ShoreField.reed_density(1.2, 0.05, 1.0), 0.0, "too deep")
	assert_eq(ShoreField.reed_density(2.5, 0.05, 1.0), 0.0, "deep water")
	assert_eq(ShoreField.reed_density(0.5, 0.3, 1.0), 0.0, "a steep shore")
	assert_eq(ShoreField.reed_density(0.5, 0.05, 0.0), 0.0, "a gap in the belt")
	assert_eq(ShoreField.reed_density(0.5, 0.05, 1.0), 1.0, "the peak")
	assert_true(ShoreField.reed_density(0.05, 0.05, 1.0) < 1.0, "thinner at the shore")
	assert_true(ShoreField.reed_density(1.0, 0.05, 1.0) < 1.0, "thinner in the deeper water")
	assert_true(ShoreField.reed_density(1.0, 0.05, 1.0) > 0.0)


func test_the_lily_chance_needs_depth_and_shelter() -> void:
	assert_eq(ShoreField.lily_chance(0.3, 1.0, 1.0), 0.0, "too shallow")
	assert_eq(ShoreField.lily_chance(2.5, 1.0, 1.0), 0.0, "too deep")
	assert_eq(ShoreField.lily_chance(1.0, 0.0, 1.0), 0.0, "open water")
	assert_eq(ShoreField.lily_chance(1.0, 1.0, 0.0), 0.0, "between the patches")
	assert_eq(ShoreField.lily_chance(1.0, 1.0, 1.0), ShoreField.LILY_CHANCE)
	assert_true(ShoreField.LILY_CHANCE <= 0.3, "sparse")


func test_the_carr_needs_flat_wet_land() -> void:
	assert_true(ShoreField.is_carr(-1.0, 0.02))
	assert_false(ShoreField.is_carr(-1.0, 0.2), "too steep (over 5 degrees)")
	assert_false(ShoreField.is_carr(-3.0, 0.02), "too high above the water")
	assert_false(ShoreField.is_carr(0.4, 0.02), "in the water")


func test_water_clumps_stand_in_the_depth_bands_only() -> void:
	var rules := _grass_rules()
	var reeds := 0
	var lilies := 0
	var bad := 0
	var area := Rect2(
		MapScale.to_units(LAKE_CENTRE.x - LAKE_HALF_M - 40.0),
		MapScale.to_units(LAKE_CENTRE.y - LAKE_HALF_M - 40.0),
		MapScale.to_units(LAKE_HALF_M * 2.0 + 80.0),
		MapScale.to_units(LAKE_HALF_M * 2.0 + 80.0)
	)
	for clump in rules.plan_rect(area):
		var kind: int = clump["kind"]
		if kind != GrassRules.Kind.REED and kind != GrassRules.Kind.LILY:
			continue
		if not clump.has("depth"):
			continue
		var depth: float = clump["depth"]
		if kind == GrassRules.Kind.REED:
			reeds += 1
			bad += int(depth <= 0.0 or depth >= ShoreField.REED_DEPTH_MAX_M)
			assert_true(
				float(clump["height"]) * rules.card_height * float(clump["scale"]) > 0.0, "height"
			)
		else:
			lilies += 1
			bad += int(depth < ShoreField.LILY_DEPTH_FROM_M or depth > ShoreField.LILY_DEPTH_TO_M)
	assert_eq(bad, 0, "every water clump is in its depth band")
	assert_true(reeds > 500, "%d reeds" % reeds)
	assert_true(lilies > 20, "%d lilies" % lilies)
	assert_true(lilies < reeds, "lilies are sparse (%d against %d reeds)" % [lilies, reeds])


func test_a_reed_stands_above_the_water_and_a_lily_floats_on_it() -> void:
	var rules := _grass_rules()
	var y_per_m := _field.y_per_m
	var checked := 0
	var area := Rect2(
		MapScale.to_units(LAKE_CENTRE.x - 60.0),
		MapScale.to_units(LAKE_CENTRE.y + LAKE_HALF_M - 60.0),
		MapScale.to_units(120.0),
		MapScale.to_units(80.0)
	)
	for clump in rules.plan_rect(area):
		if not clump.has("depth"):
			continue
		var depth: float = clump["depth"]
		if clump["kind"] == GrassRules.Kind.REED:
			var top_m := (
				float(clump["height"]) * rules.card_height * float(clump["scale"]) / y_per_m
			)
			assert_true(
				(
					top_m - depth >= ShoreField.REED_ABOVE_M.x - 0.01
					and top_m - depth <= ShoreField.REED_ABOVE_M.y + 0.01
				),
				"a reed's top is %f m over the water" % (top_m - depth)
			)
			checked += 1
		else:
			assert_true(
				absf(float(clump["lift"]) - (depth + ShoreField.LILY_LIFT_M) * y_per_m) < 1e-6
			)
			checked += 1
	assert_true(checked > 20, "%d water clumps" % checked)


func test_nothing_grows_on_the_bridge() -> void:
	var rules := _grass_rules()
	var bridge := LAKE_CENTRE + Vector2(LAKE_HALF_M, 0.0)
	var area := Rect2(
		MapScale.to_units(bridge.x - 10.0),
		MapScale.to_units(bridge.y - 10.0),
		MapScale.to_units(10.0),
		MapScale.to_units(20.0)
	)
	for clump in rules.plan_rect(area):
		assert_false(clump.has("depth"), "a water clump under the bridge")


func test_alder_carr_stands_on_flat_wet_shores_within_the_band() -> void:
	var rules := ShrubRules.new(
		_masks, func(_x: float, _z: float) -> float: return 1.0, SEED, null, LookPreset.vegetation()
	)
	var carr := 0
	var checked := 0
	for k in 40:
		var p_m := _west(-2.0 - k * 0.7, 560.0 + k)
		var p := p_m / MapScale.metres_per_unit
		if _field.sample(p_m).is_empty():
			continue
		checked += 1
		if rules.habitat_at(p) == ShrubRules.Habitat.RIPARIAN_CARR:
			carr += 1
	assert_true(checked > 20, "%d samples" % checked)
	assert_eq(carr, checked, "every flat wet shore point within the band is carr")
	# Beyond the carr band the ordinary habitat returns.
	var far := _west(-(ShoreField.CARR_BAND_M + 25.0)) / MapScale.metres_per_unit
	assert_true(rules.habitat_at(far) != ShrubRules.Habitat.RIPARIAN_CARR, "none beyond the band")
	# In the water the habitat is none (keep-off).
	assert_eq(rules.habitat_at(_west(15.0) / MapScale.metres_per_unit), ShrubRules.Habitat.NONE)


func test_the_carr_is_denser_alder_than_the_belt() -> void:
	var carr := ShrubRules.Habitat.RIPARIAN_CARR
	assert_true(
		ShrubRules.HABITAT_CHANCE[carr] > ShrubRules.HABITAT_CHANCE[ShrubRules.Habitat.RIPARIAN_MID]
	)
	assert_true(
		ShrubRules.TREE_SHARES[carr].x > ShrubRules.TREE_SHARES[ShrubRules.Habitat.RIPARIAN_MID].x
	)
	var share := ShrubRules.KIND_SHARES[carr]
	assert_true(
		(
			absf(
				(
					share.x
					+ share.y
					+ share.z
					+ share.w
					+ ShrubRules.TREE_SHARES[carr].x
					+ ShrubRules.TREE_SHARES[carr].y
					- 1.0
				)
			)
			< 1e-6
		),
		"the shares sum to one"
	)
	assert_eq(ShrubRules.HABITAT_CHANCE.size(), ShrubRules.HABITAT_COUNT)
	assert_eq(ShrubRules.KIND_SHARES.size(), ShrubRules.HABITAT_COUNT)
	assert_eq(ShrubRules.TREE_SHARES.size(), ShrubRules.HABITAT_COUNT)
	assert_eq(GrassRules.HABITAT_CHANCE.size(), ShrubRules.HABITAT_COUNT)


func test_the_includes_carry_the_shore_constants() -> void:
	var shrub_text := FileAccess.get_file_as_string(SHORE_INCLUDE)
	var grass_text := FileAccess.get_file_as_string(GRASS_INCLUDE)
	var expected := {
		"SHORE_DEPTH_RANGE_M": ShoreField.DEPTH_RANGE_M,
		"SHORE_CARR_ABOVE_M": ShoreField.CARR_ABOVE_M,
		"SHORE_CARR_MAX_SLOPE": ShoreField.CARR_MAX_SLOPE,
		"SHORE_REED_DEPTH_MAX_M": ShoreField.REED_DEPTH_MAX_M,
		"SHORE_REED_PEAK_FROM_M": ShoreField.REED_PEAK_FROM_M,
		"SHORE_REED_PEAK_TO_M": ShoreField.REED_PEAK_TO_M,
		"SHORE_REED_MAX_SLOPE": ShoreField.REED_MAX_SLOPE,
		"SHORE_REED_CHANCE": ShoreField.REED_CHANCE,
		"SHORE_REED_GAP_WAVELENGTH_M": ShoreField.REED_GAP_WAVELENGTH_M,
		"SHORE_REED_GAP_FROM": ShoreField.REED_GAP_FROM,
		"SHORE_REED_GAP_TO": ShoreField.REED_GAP_TO,
		"SHORE_MARSH_REED_ABOVE_M": ShoreField.MARSH_REED_ABOVE_M,
		"SHORE_LILY_DEPTH_FROM_M": ShoreField.LILY_DEPTH_FROM_M,
		"SHORE_LILY_DEPTH_TO_M": ShoreField.LILY_DEPTH_TO_M,
		"SHORE_LILY_SHELTER_FROM": ShoreField.LILY_SHELTER_FROM,
		"SHORE_LILY_SHELTER_TO": ShoreField.LILY_SHELTER_TO,
		"SHORE_LILY_CHANCE": ShoreField.LILY_CHANCE,
		"SHORE_LILY_PATCH_WAVELENGTH_M": ShoreField.LILY_PATCH_WAVELENGTH_M,
		"SHORE_LILY_PATCH_FROM": ShoreField.LILY_PATCH_FROM,
		"SHORE_LILY_PATCH_TO": ShoreField.LILY_PATCH_TO,
		"SHORE_LILY_LIFT_M": ShoreField.LILY_LIFT_M,
	}
	var found := {}
	var regex := RegEx.create_from_string(r"const float (SHORE_\w+) = ([0-9.]+);")
	for text in [shrub_text, grass_text]:
		for m in regex.search_all(text):
			found[m.get_string(1)] = float(m.get_string(2))
	for name: String in expected:
		assert_true(found.has(name), "%s in the includes" % name)
		assert_eq(found.get(name, -1.0), float(expected[name]), name)
	assert_eq(found.size(), expected.size(), "every shared shore constant is checked")
	var above := (
		RegEx
		. create_from_string(r"const vec2 SHORE_REED_ABOVE_M = vec2\(([0-9.]+), ([0-9.]+)\);")
		. search(grass_text)
	)
	assert_true(absf(float(above.get_string(1)) - ShoreField.REED_ABOVE_M.x) < 1e-5)
	assert_true(absf(float(above.get_string(2)) - ShoreField.REED_ABOVE_M.y) < 1e-5)
	# The code range of the depth encoding is the shader's too.
	assert_true(shrub_text.contains("(round(c00.x) - 1.0) * k - SHORE_DEPTH_RANGE_M"))


## The reed impostors (far reed band) are built only for chunks that hold reed-depth water.
func test_reed_water_marks_the_rects_of_the_reed_belt() -> void:
	var half := Vector2(15.0, 15.0)
	assert_true(_field.has_reed_water(Rect2(_west(10.0) - half, half * 2.0)), "the west belt")
	assert_false(_field.has_reed_water(Rect2(_west(40.0) - half, half * 2.0)), "lily depth only")
	assert_false(_field.has_reed_water(Rect2(LAKE_CENTRE - half, half * 2.0)), "the deep middle")
	assert_false(_field.has_reed_water(Rect2(Vector2(20.0, 20.0), half * 2.0)), "far land")
	assert_false(_field.has_reed_water(Rect2(_west(-25.0) - half, half * 2.0)), "the shore land")
