extends TestCase
## The fast rays of TASK-209 (SightBounds, TacticalLineOfSight.blocker, SightLines) answer exactly
## what the plain rule of TASK-207 answers, sample by sample; and the path search ignores only
## circles that cannot matter.

const Fixtures := preload("res://tests/fixtures.gd")
const EYE := LineOfSight.EYE_HEIGHT_M

static var _battle: GameState


static func _suwalki() -> GameState:
	if _battle == null:
		_battle = Scenario.suwalki_battle(1)
	return _battle


## The rule as TASK-207 wrote it: every sample in order, exact heights.
static func _reference(map: TacticalMap, p: Vector2, q: Vector2) -> bool:
	var a := p
	var b := q
	if b.y < a.y or (b.y == a.y and b.x < a.x):
		a = q
		b = p
	var length := a.distance_to(b)
	var clear := TacticalLineOfSight.ENDPOINT_CLEAR_M + 0.01
	if length <= 2.0 * clear:
		return true
	var start := map.ground_m_at(a) + EYE
	var end := map.ground_m_at(b) + EYE
	var n := ceili(length / TacticalLineOfSight.SAMPLE_STEP_M)
	for k in range(1, n):
		var t := float(k) / n
		var along := t * length
		if along <= clear or length - along <= clear:
			continue
		var s := a.lerp(b, t)
		if not map.in_bounds(s):
			continue
		if map.ground_m_at(s) + map.obstacle_m_at(s) > lerpf(start, end, t):
			return false
	return true


## `count` point pairs spread over (and a little beyond) the map, up to `reach` metres apart.
static func _pairs(map: TacticalMap, count: int, reach: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 209
	var area := map.bounds_m.grow(200.0)
	var result: Array = []
	for i in count:
		var a := TacticalSpace.snap(area.position + area.size * Vector2(rng.randf(), rng.randf()))
		var way := Vector2.from_angle(rng.randf() * TAU) * reach * rng.randf()
		result.append([a, TacticalSpace.snap(a + way)])
	return result


func _compare(map: TacticalMap, pairs: Array) -> void:
	var different := 0
	var clear := 0
	var none := PackedVector3Array()
	for pair: Array in pairs:
		var expected := _reference(map, pair[0], pair[1])
		clear += 1 if expected else 0
		if TacticalLineOfSight.visible(map, pair[0], pair[1], EYE, EYE, none) != expected:
			different += 1
	assert_eq(different, 0, "rays that differ from the plain rule")
	assert_true(clear > 5 and clear < pairs.size() - 5, "both answers occur (%d clear)" % clear)


func test_rays_on_an_imported_map_match_the_plain_rule() -> void:
	var map := _suwalki().map
	assert_true(map.sight_bounds() != null, "the raster map has bounds")
	_compare(map, _pairs(map, 400, 1500.0))
	_compare(map, _pairs(map, 150, 4000.0))


## TASK-211: the view asks a copy from a worker thread, so rays there must not touch the rules' map.
func test_a_sight_copy_answers_the_same_and_learns_alone() -> void:
	var map := _suwalki().map
	SightBounds.use_native = false
	var copy := map.sight_copy()
	var before := map.sight_bounds().cell_top.duplicate()
	var middle := map.bounds_m.get_center()
	var lines := SightLines.new(copy)
	var answers: Array[bool] = []
	for i in 40:
		answers.append(lines.trace(middle, middle + Vector2.from_angle(i * 0.157) * 900.0))
	assert_eq(map.sight_bounds().cell_top, before, "the original learned nothing")
	assert_true(copy.sight_bounds().cell_top != before, "the copy did")
	var plain := SightLines.new(map)
	for i in 40:
		assert_eq(plain.trace(middle, middle + Vector2.from_angle(i * 0.157) * 900.0), answers[i])
	SightBounds.use_native = true


func test_rays_on_a_hand_made_map_match_the_plain_rule() -> void:
	var map := TacticalMap.from_grid(Fixtures.mixed_map())
	assert_true(map.sight_bounds() == null)
	_compare(map, _pairs(map, 200, 1500.0))


## One fixed point against many: neighbouring points in a row, as along a move, so that the guess
## where the ray is blocked is used, with and without smoke.
func test_sight_lines_match_the_state_with_and_without_smoke() -> void:
	var state := _suwalki()
	state.smoke = [{"position": _middle_of_a_clear_ray(state), "radius_m": 125, "owner": 0}]
	var with_smoke := SightLines.of_state(state)
	var terrain := SightLines.of_state(state, false)
	var different := 0
	var hidden_by_smoke := 0
	for unit in state.living_units().slice(0, 4):
		for k in 60:
			var p := _point_around(unit, k)
			var expected := _reference(state.map, unit.position, p)
			different += 1 if terrain.visible(unit.position, p) != expected else 0
			var smoky := state.has_line_of_sight(unit.position, p)
			different += 1 if with_smoke.visible(unit.position, p) != smoky else 0
			hidden_by_smoke += 1 if expected and not smoky else 0
	state.smoke = []
	assert_eq(different, 0)
	assert_true(hidden_by_smoke > 0, "the smoke hides something")


## The `k`-th of 60 neighbouring points on a spiral 300-1500 m around `unit`.
func _point_around(unit: Unit, k: int) -> Vector2:
	var way := Vector2.from_angle(TAU * k / 60.0)
	return TacticalSpace.snap(unit.position + way * (300.0 + 20.0 * k))


## Half way along the first clear ray that the test above looks at.
func _middle_of_a_clear_ray(state: GameState) -> Vector2:
	for unit in state.living_units().slice(0, 4):
		for k in 60:
			var p := _point_around(unit, k)
			if _reference(state.map, unit.position, p):
				return TacticalSpace.snap((unit.position + p) * 0.5)
	assert_true(false, "no clear ray to put smoke on")
	return Vector2.ZERO


func test_every_guess_gives_the_same_answer() -> void:
	var map := _suwalki().map
	for pair: Array in _pairs(map, 60, 2500.0):
		var a: Vector2 = pair[0]
		var b: Vector2 = pair[1]
		var start := map.ground_m_at(a) + EYE
		var end := map.ground_m_at(b) + EYE
		var blocked := TacticalLineOfSight.blocker(map, a, b, start, end, 0.0) >= 0.0
		for guess: float in [-50.0, 700.0, 1400.0, 9999.0]:
			var at := TacticalLineOfSight.blocker(map, a, b, start, end, guess)
			assert_eq(at >= 0.0, blocked)


func test_left_out_circles_do_not_change_the_reachable_area() -> void:
	var state := _suwalki()
	var nav := state.map.nav()
	var left_out := 0
	for unit in state.living_units():
		var all := Movement.search_circles(state, unit)
		var near := Movement.search_circles(state, unit, unit.move_budget_left)
		left_out += all.size() - near.size()
		var a := nav.reachable_area(unit.position, unit.move_budget_left, all)
		var b := nav.reachable_area(unit.position, unit.move_budget_left, near)
		assert_eq(b.cells, a.cells)
		assert_eq(b.costs, a.costs)
		assert_eq(b.parent, a.parent)
	assert_true(left_out > 0)


## TASK-346e: the fire view marks where a ray is blocked and by what, seen from the shooter.
func test_first_block_names_the_nearest_thing_in_the_way() -> void:
	var grid := Fixtures.plains_grid(8)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	grid.set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	grid.set_terrain(Vector2i(4, 0), Terrain.Type.URBAN)
	grid.set_terrain(Vector2i(0, 3), Terrain.Type.HILLS)
	grid.set_elevation(Vector2i(0, 3), 50.0 / LineOfSight.ELEVATION_METRES)
	var map := TacticalMap.from_grid(grid)
	var west := map.hex_centre(Vector2i(0, 0))
	var east := map.hex_centre(Vector2i(6, 0))
	var lines := SightLines.new(map)
	var out := lines.first_block(west, east)
	assert_eq(out["cause"], SightLines.FOREST)
	assert_eq(map.hex_at(out["at"]), Vector2i(2, 0))
	var back := lines.first_block(east, west)
	assert_eq(back["cause"], SightLines.BUILDINGS, "from the other end the town comes first")
	assert_eq(map.hex_at(back["at"]), Vector2i(4, 0))
	var south := map.hex_centre(Vector2i(0, 6))
	assert_eq(lines.first_block(west, south)["cause"], SightLines.GROUND)
	assert_eq(lines.first_block(west, map.hex_centre(Vector2i(6, -6))), {}, "nothing in the way")
	var zone := map.hex_centre(Vector2i(1, 0))
	var smoky := SightLines.new(map, PackedVector3Array([Vector3(zone.x, zone.y, 100.0)]))
	var cloud := smoky.first_block(west, east)
	assert_eq(cloud["cause"], SightLines.SMOKE, "the smoke stands before the forest")
	assert_true(absf((cloud["at"] as Vector2).distance_to(zone) - 100.0) < 0.5, "at its rim")
	assert_eq(smoky.first_block(east, west)["cause"], SightLines.BUILDINGS)


func test_first_block_agrees_with_the_line_of_sight() -> void:
	var state := _suwalki()
	var lines := SightLines.of_state(state)
	for pair: Array in _pairs(state.map, 150, 2000.0):
		var seen := state.has_line_of_sight(pair[0], pair[1])
		assert_eq(lines.first_block(pair[0], pair[1]).is_empty(), seen, "%s" % [pair])


## The native ray (native/src/native_sight.cpp) returns exactly the number of the GDScript one,
## wherever it starts looking.
func test_native_rays_equal_the_script() -> void:
	var map := _suwalki().map
	assert_true(map.sight_bounds().native != null, "run tools/build_native.sh")
	var rng := RandomNumberGenerator.new()
	rng.seed = 292
	var different := 0
	var blocked := 0
	for pair: Array in _pairs(map, 500, 5000.0):
		var a: Vector2 = pair[0]
		var b: Vector2 = pair[1]
		SightBounds.use_native = false
		var start := map.ground_m_at(a) + EYE
		SightBounds.use_native = true
		different += 1 if map.ground_m_at(a) + EYE != start else 0
		var end := map.ground_m_at(b) + EYE
		var first := rng.randf() * a.distance_to(b)
		var answers: Array[float] = []
		for native: bool in [true, false]:
			SightBounds.use_native = native
			answers.append(TacticalLineOfSight.blocker(map, a, b, start, end, first))
		different += 1 if answers[0] != answers[1] else 0
		blocked += 1 if answers[0] >= 0.0 else 0
	SightBounds.use_native = true
	assert_eq(different, 0, "native rays that differ from the script")
	assert_true(blocked > 50 and blocked < 450, "both answers occur (%d blocked)" % blocked)


## Many points to one in one call answer as one ray after the other, native or not, in smoke too.
func test_many_rays_at_once_equal_single_ones() -> void:
	var state := _suwalki()
	state.smoke = [{"position": _middle_of_a_clear_ray(state), "radius_m": 125, "owner": 0}]
	var at := PackedVector2Array()
	for pair: Array in _pairs(state.map, 60, 3000.0):
		at.append(pair[0])
	var middle := state.map.bounds_m.get_center()
	for native: bool in [true, false]:
		SightBounds.use_native = native
		var lines := SightLines.of_state(state)
		var eyes := lines.eyes_of(at)
		var hints := PackedFloat64Array()
		hints.resize(at.size())
		var different := 0
		for step in 12:
			var p := TacticalSpace.snap(middle + Vector2(50.0, 20.0) * step)
			hints = lines.blocked_from(at, eyes, hints, p)
			for i in at.size():
				different += 1 if (hints[i] < 0.0) != state.has_line_of_sight(at[i], p) else 0
		assert_eq(different, 0, "native %s" % native)
	SightBounds.use_native = true
	state.smoke = []
