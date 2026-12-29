extends TestCase
## TASK-211: the range circles in metres, the ground direct fire cannot see (RangeSight) and the
## range texts.

const Fixtures := preload("res://tests/fixtures.gd")
const T72B3 := preload("res://data/units/t72b3.tres")
const HOMAR := preload("res://data/units/homar_k.tres")
const URAGAN := preload("res://data/units/bm27_uragan.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const RU_SQUAD := preload("res://data/units/ru_motor_rifle.tres")


func _flat_state(radius: int) -> GameState:
	var grid := Fixtures.plains_grid(radius)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	return Fixtures.battle(grid, 2, 1)


func test_a_tank_has_an_effective_and_a_maximum_circle_and_rings_between() -> void:
	var model := RangeOverlayModel.build(T72B3)
	assert_eq([model["min_m"], model["effective_m"], model["max_m"]], [0, 2000, 3000])
	assert_eq(model["rings_m"], PackedInt32Array([1000]), "2 and 3 km are the circles themselves")
	assert_false(model["indirect"])


func test_artillery_has_a_minimum_circle_and_a_bounded_number_of_rings() -> void:
	var model := RangeOverlayModel.build(URAGAN)
	assert_eq(model["min_m"], 750)
	assert_true(model["indirect"])
	assert_eq((model["rings_m"] as PackedInt32Array).size(), RangeOverlayModel.MAX_RINGS)


func test_every_shipped_unit_has_ordered_circles() -> void:
	for path: String in DirAccess.get_files_at("res://data/units"):
		if not path.ends_with(".tres"):
			continue
		var model := RangeOverlayModel.build(load("res://data/units/" + path) as UnitDefinition)
		var effective: int = model["effective_m"]
		assert_true(effective == 0 or effective < model["max_m"], path)
		for ring: int in model["rings_m"]:
			assert_true(
				ring > model["min_m"] and ring < model["max_m"], "%s ring %d" % [path, ring]
			)


func test_sight_sees_everything_on_an_open_plain() -> void:
	var state := _flat_state(5)
	var sight := RangeSight.new(SightLines.of_state(state), Vector2.ZERO, 600.0, state.map.bounds_m)
	assert_true(sight.advance())
	assert_true(sight.traces > 0)
	assert_false(sight.data.has(0))


func test_sight_is_blocked_behind_a_forest_as_the_fire_rules_say() -> void:
	var state := _flat_state(8)
	state.map.grid().set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	var sight := RangeSight.new(
		SightLines.of_state(state), Vector2.ZERO, 1500.0, state.map.bounds_m
	)
	sight.advance()
	assert_true(sight.sees(Fixtures.at(Vector2i(1, 0))), "before the wood")
	assert_false(sight.sees(Fixtures.at(Vector2i(5, 0))), "behind the wood")
	assert_true(sight.sees(Fixtures.at(Vector2i(-5, 0))), "the other side")
	for azimuth in [0, 7, 96]:
		for step in sight.steps:
			var p := sight.sample_point(azimuth, step)
			if state.map.bounds_m.has_point(p):
				assert_eq(sight.sees(p), state.has_line_of_sight(Vector2.ZERO, p), str(p))


func test_sight_far_beyond_the_map_costs_no_more_than_the_map() -> void:
	var state := _flat_state(2)
	var lines := SightLines.of_state(state)
	var sight := RangeSight.new(lines, Vector2.ZERO, 35000.0, state.map.bounds_m)
	sight.advance()
	assert_true(sight.reach_m <= state.map.bounds_m.size.length())
	assert_true(sight.traces < RangeSight.AZIMUTHS * RangeSight.MAX_STEPS)


func test_sight_stops_on_request_and_goes_on_later() -> void:
	var state := _flat_state(3)
	var sight := RangeSight.new(SightLines.of_state(state), Vector2.ZERO, 700.0, state.map.bounds_m)
	sight.stop = true
	assert_false(sight.advance())
	sight.stop = false
	assert_true(sight.advance())


func test_range_texts() -> void:
	assert_eq(RangeText.line(T72B3), "2.0 km, max 3.0 km")
	assert_eq(RangeText.line(RU_SQUAD), "500 m, max 750 m")
	assert_eq(RangeText.line(URAGAN), "35 km (whole map), min 750 m")
	assert_eq(RangeText.short_text(URAGAN), "35 km (whole map)")
	assert_eq(RangeText.falloff(0.75), "-25 %")
	assert_eq(RangeText.falloff(0.5), "-50 %")
	assert_eq(RangeText.falloff(1.0), "")


func test_catalog_range_matches_the_data_for_every_unit() -> void:
	for path: String in DirAccess.get_files_at("res://data/units"):
		if not path.ends_with(".tres"):
			continue
		var d := load("res://data/units/" + path) as UnitDefinition
		var text := RangeText.line(d)
		assert_true(
			text.contains(RangeText.metres(d.effective_range_m)) or RangeText.is_whole_map(d), path
		)
		assert_true(text.contains(RangeText.metres(d.max_range_m)), path)


func test_ring_reason_texts_for_sight_and_minimum_range() -> void:
	var state := _flat_state(10)
	state.map.grid().set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	var tank := state.add_unit(0, T72B3, Fixtures.at(Vector2i.ZERO))
	var hidden := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(5, 0)))
	assert_eq(TargetRingModel.attack_reason(state, tank.id, hidden.id), "NO LINE OF SIGHT")
	var gun := state.add_unit(0, URAGAN, Fixtures.at(Vector2i(0, 6)))
	var close := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(0, 8)))
	assert_eq(TargetRingModel.attack_reason(state, gun.id, close.id), "TARGET TOO CLOSE")
	assert_false(AttackCommand.valid_targets(state, tank.id).has(hidden.id))
