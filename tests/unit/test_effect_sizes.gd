extends TestCase
## Real sizes of the battle effects (TASK-137) at 144.34 m per unit, +-5 %, and their pixel floor.


func before_each() -> void:
	MapScale.reset()


func _m(units: float) -> float:
	return units * MapScale.metres_per_unit


func _near(actual_m: float, expected_m: float) -> bool:
	return absf(actual_m - expected_m) <= expected_m * 0.05


func _in_range(metres: float, lo: float, hi: float) -> bool:
	return metres >= lo * 0.95 and metres <= hi * 1.05


func test_flash_launch_flash_and_rocket_have_real_sizes() -> void:
	assert_true(_in_range(EffectSizes.FLASH_M, 3.0, 5.0))
	assert_true(_in_range(EffectSizes.LAUNCH_FLASH_M, 5.0, 10.0))
	assert_true(_in_range(EffectSizes.ROCKET_LENGTH_M, 4.0, 8.0))
	assert_true(_near(_m(MuzzleFlash.new().setup(false).flash_size), EffectSizes.FLASH_M))


func test_puffs_and_columns_have_real_sizes() -> void:
	assert_true(_in_range(EffectSizes.DUST_START_M, 5.0, 15.0))
	assert_true(_in_range(EffectSizes.DUST_END_M, 5.0, 15.0))
	assert_true(_in_range(EffectSizes.SMOKE_START_M, 5.0, 20.0))
	assert_true(_in_range(EffectSizes.SMOKE_END_M, 5.0, 20.0))
	var column_min := EffectSizes.SMOKE_RISE_MIN_MPS * WreckView.SMOKE_LIFETIME
	var column_max := EffectSizes.SMOKE_RISE_MAX_MPS * WreckView.SMOKE_LIFETIME
	assert_true(column_min >= 50.0 and column_max <= 100.0)
	assert_true(_near(_m(WreckView.smoke_size_end()), EffectSizes.SMOKE_END_M))


func test_marks_have_real_sizes() -> void:
	assert_true(_near(_m(GroundMarks.wreck_burnt_radius()) * 2.0, 20.0))
	assert_true(_near(_m(GroundMarks.death_scorch_radius()) * 2.0, 10.0))
	assert_true(_near(_m(GroundMarks.impact_scorch_radius()) * 2.0, 5.0))
	for i in 20:
		for mark in GroundMarks.craters(i, Vector3.ZERO, 1250.0, 750.0, false):
			assert_true(_in_range(_m(mark["length"]), 2.0, 5.0), "crater %d" % i)
	var tracks := GroundMarks.track_segments(
		PackedVector3Array([Vector3.ZERO, Vector3(0, 0, 1)]), &"tank"
	)
	assert_true(_near(_m(tracks[0]["width"]), 3.7))


func test_effect_units_follow_the_map_scale() -> void:
	var size := EffectSizes.units(4.0)
	MapScale.metres_per_unit = MapScale.DEFAULT_METRES_PER_UNIT * 2.0
	assert_true(absf(EffectSizes.units(4.0) - size * 0.5) < 0.00001)
	MapScale.reset()


func test_pixel_floor_keeps_big_effects_and_grows_small_ones() -> void:
	# 1080 px, 45 deg fov, 1 unit away: ~1303 px per unit.
	assert_eq(EffectSizes.pixel_floor(1.0, 1.0, 45.0, 1080.0), 1.0, "already big")
	var grown := EffectSizes.pixel_floor(0.01, 24.0, 45.0, 1080.0)
	var px_per_unit := 1080.0 / (2.0 * 24.0 * tan(deg_to_rad(22.5)))
	assert_true(absf(grown * px_per_unit - EffectSizes.FLASH_MIN_PIXELS) < 0.01)
	assert_true(grown > 0.01)


func test_pixel_floor_is_capped_and_ignores_a_missing_camera() -> void:
	assert_eq(EffectSizes.pixel_floor(0.001, 500.0, 45.0, 1080.0), 0.001 * EffectSizes.MAX_GROWTH)
	assert_eq(EffectSizes.pixel_floor(0.02, 24.0, 0.0, 1080.0), 0.02)
	assert_eq(EffectSizes.pixel_floor_for(null, Vector3.ZERO, 0.02), 0.02)


func test_the_flash_is_visible_from_the_default_camera_distance() -> void:
	var size := EffectSizes.pixel_floor(
		EffectSizes.units(EffectSizes.FLASH_M), CameraRig.DEFAULT_DISTANCE, 45.0, 1080.0
	)
	var px_per_unit := 1080.0 / (2.0 * CameraRig.DEFAULT_DISTANCE * tan(deg_to_rad(22.5)))
	assert_true(size * px_per_unit >= 2.0)
