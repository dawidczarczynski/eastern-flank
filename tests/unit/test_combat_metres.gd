extends TestCase
## Metre-distance combat (TASK-207, ADR 0029 decision 4): AttackCommand.hit_on_at_m,
## fire_problem_m and CombatForecast.compute_at_m take a distance in metres. At the converted
## distance of N hexes (Tiles.metres) they give what the hex rules before TASK-208 gave
## for N; those two formulas live on here as the reference (_hex_range_factor, _hex_hit_on).

const Fixtures := preload("res://tests/fixtures.gd")
const Tiles := preload("res://tests/battle_tiles.gd")
const UNITS_DIR := "res://data/units/"
const RADIUS := 8

var state: GameState


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(RADIUS), 2, 1)


func _units() -> Array[UnitDefinition]:
	var result: Array[UnitDefinition] = []
	for file in DirAccess.get_files_at(UNITS_DIR):
		if file.ends_with(".tres"):
			result.append(load(UNITS_DIR + file) as UnitDefinition)
	result.append(Fixtures.set_range(Fixtures.fighter(5, 2), 2, 5))
	return result


func _pitch_ranges(def: UnitDefinition) -> bool:
	var pitch := Tiles.metres(1)
	return def.effective_range_m % pitch == 0 and def.max_range_m % pitch == 0


## Hex distances at which the metre falloff must equal the hex one: the near hexes and every
## hex around and inside the falloff band (effective .. maximum range, sampled) for ranges on the
## tile pitch; otherwise only up to the effective range (the one difference: the metre falloff
## is continuous between ranges that are not whole hexes, see the Implementation notes).
func _compared(def: UnitDefinition) -> Array[int]:
	var result: Array[int] = []
	var eff := _effective_tiles(def)
	var top := _max_tiles(def) + 2 if _pitch_ranges(def) else eff
	for n in top + 1:
		if n <= 6 or (n >= eff - 2 and (n <= eff + 6 or n >= top - 4 or n % 7 == 0)):
			result.append(n)
	return result


func _check_hit_on(vehicle_level: bool) -> void:
	for striker_def in _units():
		for victim_def in _units():
			state = Fixtures.battle(Fixtures.plains_grid(RADIUS), 2, 1)
			state.vehicle_level = vehicle_level
			var striker := state.add_unit(0, striker_def, Fixtures.at(Vector2i(0, 0)))
			var victim := state.add_unit(1, victim_def, Fixtures.at(Vector2i(1, 0)))
			for n in _compared(striker_def):
				for modifier in [0, -1]:
					var m := float(Tiles.metres(n))
					assert_eq(
						AttackCommand.hit_on_at_m(state, striker, victim, m, modifier),
						_hex_hit_on(striker, victim, n, modifier),
						"%s on %s at %d hexes (%d)" % [striker_def.id, victim_def.id, n, modifier]
					)


func test_hit_on_at_metres_equals_hexes_company_rolls() -> void:
	_check_hit_on(false)


func test_hit_on_at_metres_equals_hexes_vehicle_level() -> void:
	_check_hit_on(true)


func test_range_factor_at_metres_equals_hexes() -> void:
	for def in _units():
		for n in _compared(def):
			var m := float(Tiles.metres(n))
			assert_true(
				absf(AttackCommand.range_factor_m(def, m) - _hex_range_factor(def, n)) < 1e-9,
				"%s at %d" % [def.id, n]
			)


func test_metre_falloff_is_continuous_between_hexes() -> void:
	var def := Fixtures.set_range(Fixtures.fighter(5, 2), 2, 4)  # 500 m full, 1000 m half
	assert_eq(AttackCommand.range_factor_m(def, 500.0), 1.0)
	assert_eq(AttackCommand.range_factor_m(def, 625.0), 0.875)
	assert_eq(AttackCommand.range_factor_m(def, 1000.0), 0.5)


func test_fire_problem_at_metres_equals_hexes() -> void:
	for def in _units():
		for n in 200:
			var m := float(Tiles.metres(n))
			for los in [true, false]:
				var hex := _hex_fire_problem(def, n, los)
				assert_eq(
					AttackCommand.fire_problem_m(def, m, los),
					hex,
					"%s at %d (%s)" % [def.id, n, los]
				)
	var tank := load(UNITS_DIR + "t72b3.tres") as UnitDefinition
	assert_eq(AttackCommand.fire_problem_m(tank, 3000.0, true), "")
	assert_eq(AttackCommand.fire_problem_m(tank, 3000.05, true), "out_of_range")


## The distinct distances (metres) between real hex centres `n` hexes apart along the hex axes,
## snapped as rules store positions: up to about 1 cm off n x 250 m.
func _centre_distances(map: TacticalMap, n: int) -> Array[float]:
	var seen: Dictionary = {}
	for c in map.grid().coords():
		for direction in Hex.DIRECTIONS:
			var b := c + direction * n
			if map.grid().has_tile(b):
				var a_m := TacticalSpace.snap(map.hex_centre(c))
				seen[TacticalSpace.distance(a_m, TacticalSpace.snap(map.hex_centre(b)))] = true
				seen[TacticalSpace.distance(map.hex_centre(c), map.hex_centre(b))] = true
	var result: Array[float] = []
	result.assign(seen.keys())
	return result


## Snapping noise of real hex centres neither makes a shot at the exact range limit illegal nor
## costs a hit face.
func test_real_hex_centres_shoot_like_hexes() -> void:
	var map := TacticalMap.from_grid(Fixtures.plains_grid(12))
	var tank := load(UNITS_DIR + "t72b3.tres") as UnitDefinition
	var howitzer := load(UNITS_DIR + "k9_thunder.tres") as UnitDefinition
	var above := false
	for d in _centre_distances(map, 12):
		above = above or d > 3000.0
		assert_eq(AttackCommand.fire_problem_m(tank, d, true), "", "tank at %f" % d)
	assert_true(above, "some centres are more than 3000 m apart")
	var below := false
	for d in _centre_distances(map, 3):
		below = below or d < 750.0
		assert_eq(AttackCommand.fire_problem_m(howitzer, d, false), "", "howitzer at %f" % d)
	assert_true(below, "some centres are less than 750 m apart")
	assert_eq(AttackCommand.fire_problem_m(howitzer, 749.95, false), "too_close")
	var striker := state.add_unit(0, tank, Fixtures.at(Vector2i(0, 0)))
	var victim := state.add_unit(1, tank, Fixtures.at(Vector2i(1, 0)))
	for vehicle_level: bool in [false, true]:
		state.vehicle_level = vehicle_level
		for n in range(1, 13):
			var expected := _hex_hit_on(striker, victim, n)
			for d in _centre_distances(map, n):
				assert_eq(
					AttackCommand.hit_on_at_m(state, striker, victim, d),
					expected,
					"%d hexes, %f m (%s)" % [n, d, vehicle_level]
				)


## The falloff of the hex rules.
func _hex_range_factor(def: UnitDefinition, n: int) -> float:
	var span := _max_tiles(def) - _effective_tiles(def)
	var over := maxi(0, n - _effective_tiles(def))
	if span <= 0 or over <= 0:
		return 1.0
	return float(2 * span - over) / (2 * span)


## The hit threshold of the hex rules at `n` hexes.
func _hex_hit_on(striker: Unit, victim: Unit, n: int, modifier: int = 0) -> int:
	var definition := striker.definition
	var span := _max_tiles(definition) - _effective_tiles(definition)
	var over := maxi(0, n - _effective_tiles(definition))
	if state.vehicle_level:
		return VehicleCombat.hit_on(
			HitTable.shipped().chance(VehicleCombat.margin(state, striker, victim, modifier)),
			span,
			over
		)
	var damage := AttackCommand.compute_damage(state, striker, victim, modifier)
	return AttackCommand.hit_faces(damage, definition.max_hp, span, over)


## AttackCommand.fire_problem's verdict for hex distance n with line of sight `los`, without a
## map (the same order of checks).
func _hex_fire_problem(def: UnitDefinition, n: int, los: bool) -> String:
	if n > _max_tiles(def):
		return "out_of_range"
	if n < _min_tiles(def):
		return "too_close"
	if not def.is_indirect() and not los:
		return "no_line_of_sight"
	return ""


func _same_forecast(a: CombatForecast, b: CombatForecast, label: String) -> void:
	for field in [
		"range_factor",
		"line_of_sight",
		"problem",
		"shots",
		"hit_on",
		"die",
		"expected_damage",
		"damage_low",
		"damage_high",
		"kill_chance",
		"counter_possible",
		"counter_expected",
		"counter_low",
		"counter_high",
		"counter_hit_on",
		"attacker_loss_chance",
	]:
		assert_eq(a.get(field), b.get(field), "%s: %s" % [label, field])


func test_forecast_at_metres_equals_hexes() -> void:
	for vehicle_level in [false, true]:
		for attacker_def in _units():
			for defender_def in _units():
				state = Fixtures.battle(Fixtures.plains_grid(RADIUS), 2, 1)
				state.vehicle_level = vehicle_level
				var a := state.add_unit(0, attacker_def, Fixtures.at(Vector2i(0, 0)))
				var d := state.add_unit(1, defender_def, Fixtures.at(Vector2i(1, 0)))
				for n in [1, 2, 3, 5, RADIUS]:
					d.position = Fixtures.at(Vector2i(n, 0))
					var hex := CombatForecast.compute(state, a, d)
					var metres := CombatForecast.compute_at_m(
						state, a, d, float(Tiles.metres(n)), hex.line_of_sight
					)
					assert_eq(metres.distance_m, float(Tiles.metres(n)))
					_same_forecast(
						metres,
						hex,
						"%s on %s at %d (%s)" % [attacker_def.id, defender_def.id, n, vehicle_level]
					)


func test_forecast_at_metres_without_line_of_sight() -> void:
	state.map.grid().set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	var tank := load(UNITS_DIR + "t72b3.tres") as UnitDefinition
	var a := state.add_unit(0, tank, Fixtures.at(Vector2i(0, 0)))
	var d := state.add_unit(1, tank, Fixtures.at(Vector2i(4, 0)))
	var hex := CombatForecast.compute(state, a, d)
	assert_false(hex.line_of_sight)
	_same_forecast(CombatForecast.compute_at_m(state, a, d, 1000.0, false), hex, "forest")


## The ranges as the hex rules counted them: whole tiles, the minimum rounded up.
@warning_ignore("integer_division")
static func _effective_tiles(def: UnitDefinition) -> int:
	return def.effective_range_m / TacticalSpace.TILE_PITCH_M


@warning_ignore("integer_division")
static func _max_tiles(def: UnitDefinition) -> int:
	return def.max_range_m / TacticalSpace.TILE_PITCH_M


static func _min_tiles(def: UnitDefinition) -> int:
	return ceili(float(def.min_range_m) / TacticalSpace.TILE_PITCH_M)
