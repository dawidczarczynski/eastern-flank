extends TestCase
## MovePreviewModel (TASK-210): the planned move of the selected unit says exactly what
## MoveUnitCommand would do, with its cost or the reason in words; and Movement.refusal's codes.

const Fixtures := preload("res://tests/fixtures.gd")
const CSV_PATH := "res://assets/i18n/strings.csv"
const LAKE := Vector2i(2, 0)

var state: GameState
var unit: Unit


func before_each() -> void:
	var grid := Fixtures.plains_grid(10)
	grid.set_terrain(LAKE, Terrain.Type.WATER)
	state = Fixtures.battle(grid, 2, 1)
	unit = state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(-8, 0)))


func test_a_reachable_point_shows_the_route_and_its_cost() -> void:
	var p := Fixtures.at(Vector2i(0, 1)) + Vector2(12.5, 7.25)
	var model := MovePreviewModel.build(state, unit, p)
	assert_true(model["ok"])
	assert_eq(model["target"], p)
	var found := Movement.route(state, unit, p, unit.move_budget_left)
	assert_eq(model["path"], found["path"])
	var before := unit.move_budget_left
	assert_eq(model["left_m"], roundi(float(before) / NavGrid.COST_PER_M))
	var sim := GameSimulation.new(state)
	assert_true(sim.execute(MoveUnitCommand.new(unit.id, p)))
	var spent := before - unit.move_budget_left
	assert_eq(model["cost_m"], roundi(float(spent) / NavGrid.COST_PER_M))
	assert_true(model["cost_m"] > 0)


func test_the_preview_accepts_exactly_what_the_command_accepts() -> void:
	state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 1)))
	var accepted := 0
	for i in 200:
		var p := Vector2.from_angle(i * 2.4) * (i * 8.0)
		var ok := MoveUnitCommand.new(unit.id, p).validate(state) == ""
		var model := MovePreviewModel.build(state, unit, p)
		assert_eq(model["ok"], ok, "at %s" % p)
		if not ok:
			assert_true(model["reason"] != &"", "a reason at %s" % p)
		accepted += int(ok)
	assert_true(accepted > 10 and accepted < 190, "both kinds were tried: %d" % accepted)


func test_a_scoot_has_a_budget_of_its_own() -> void:
	unit.move_budget_left = 0
	var p := unit.position + Vector2(100, 0)
	assert_eq(MovePreviewModel.build(state, unit, p)["reason"], &"no_movement")
	var model := MovePreviewModel.build(state, unit, p, true)
	assert_true(model["ok"])
	assert_eq(model["left_m"], roundi(float(ScootCommand.budget()) / NavGrid.COST_PER_M))


func test_the_ground_is_named_with_the_cover_the_rules_give() -> void:
	var grid := Fixtures.plains_grid(4)
	grid.set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
	var map := Fixtures.battle(grid, 2, 1).map
	var said := func(key: String) -> String: return TranslationServer.translate(key)
	assert_eq(
		MovePreviewModel.ground_text(map, Fixtures.at(Vector2i(-2, 0))), said.call("Open field")
	)
	var at := Fixtures.at(Vector2i(1, 0))
	var bonus := map.defense_bonus_at(at)
	assert_true(bonus > 0)
	assert_eq(
		MovePreviewModel.ground_text(map, at),
		"%s, %s" % [said.call("Forest"), said.call("cover +%d") % bonus]
	)


func test_every_refusal_has_its_reason() -> void:
	var other := state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 1)))
	var reasons := {
		&"own_place": unit.position,
		&"off_map": Vector2(1e5, 0),
		&"water": Fixtures.at(LAKE),
		&"too_close": other.position + Vector2(5, 0),
		&"out_of_reach": Fixtures.at(Vector2i(0, 8)),
	}
	for reason: StringName in reasons:
		assert_eq(MovePreviewModel.build(state, unit, reasons[reason])["reason"], reason)
	unit.move_budget_left = 0
	var near := Fixtures.at(Vector2i(-1, 0))
	assert_eq(MovePreviewModel.build(state, unit, near)["reason"], &"no_movement")


func test_every_reason_is_translated() -> void:
	var keys := {}
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() >= 3 and row[2] != "":
			keys[row[0]] = true
	for reason: StringName in MovePreviewModel.TEXTS:
		assert_true(keys.has(MovePreviewModel.TEXTS[reason]), String(reason))
	for word: String in MovePreviewModel.GROUNDS.values() + ["Road", "Open field", "cover +%d"]:
		assert_true(keys.has(word), word)
	assert_false(MovePreviewModel.TEXTS.has(&"own_place"), "nothing to say about the own place")


func test_points_show_one_decimal_only_when_there_is_one() -> void:
	assert_eq(MovePreviewModel.points_text(3.0), "3")
	assert_eq(MovePreviewModel.points_text(1.44), "1.4")
	assert_eq(MovePreviewModel.points_text(1.96), "2")
	assert_eq(MovePreviewModel.points_text(0.0), "0")


func test_the_track_keeps_to_the_route() -> void:
	var path := PackedVector2Array([Vector2(0, 0), Vector2(300, 0), Vector2(300, 200)])
	var track := MovePreviewModel.track(path)
	assert_eq(track[0], path[0])
	assert_eq(track[track.size() - 1], path[2])
	var corner := INF
	for i in track.size():
		corner = minf(corner, track[i].distance_to(path[1]))
		var a := Geometry2D.get_closest_point_to_segment(track[i], path[0], path[1])
		var b := Geometry2D.get_closest_point_to_segment(track[i], path[1], path[2])
		var off := minf(track[i].distance_to(a), track[i].distance_to(b))
		assert_true(off < 8.0, "%f m off the route" % off)
		if i > 0:
			var piece := track[i].distance_to(track[i - 1])
			assert_true(piece <= MovePreviewModel.TRACK_STEP_M + 0.01)
	assert_true(corner < 15.0, "the corner is only rounded")
	var single := PackedVector2Array([Vector2.ZERO])
	assert_eq(MovePreviewModel.track(single), single)
