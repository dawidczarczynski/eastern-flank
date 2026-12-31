extends TestCase
## BattleOrdersModel and BattleFireModel (TASK-346e): five orders with the reason where one is not
## possible, exactly as the commands judge them, and forecasts equal to the core's.

const Fixtures := preload("res://tests/fixtures.gd")
const CSV_PATH := "res://assets/i18n/strings.csv"
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const T72B3 := preload("res://data/units/t72b3.tres")
const URAGAN := preload("res://data/units/bm27_uragan.tres")
const HOMAR := preload("res://data/units/homar_k.tres")

var state: GameState
var knowledge: BattleKnowledge
var names: BattleNames
var tank: Unit
var enemy: Unit


func before_each() -> void:
	var grid := Fixtures.plains_grid(12)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	state = Fixtures.battle(grid, 2, 1)
	knowledge = BattleKnowledge.new(0)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	enemy = state.add_unit(1, T72B3, Fixtures.at(Vector2i(3, 0)))
	names = BattleNames.new(state, 0)


func _slot(unit: Unit, slot: int) -> Dictionary:
	return BattleOrdersModel.slots(state, knowledge, unit)[slot]


func _t(key: String) -> String:
	return TranslationServer.translate(key)


func test_the_five_orders_of_each_class() -> void:
	var cases := {ABRAMS: OrderRules.SMOKE, SQUAD: OrderRules.AMBUSH, HOMAR: OrderRules.SCOOT}
	for definition: UnitDefinition in cases:
		var unit := state.add_unit(0, definition, Fixtures.at(Vector2i(0, 6)))
		var wanted: Array[StringName] = [
			BattleOrdersModel.MOVE,
			BattleOrdersModel.FIRE,
			cases[definition],
			OrderRules.DIG_IN,
			OrderRules.BLIND_FIRE
		]
		assert_eq(BattleOrdersModel.actions(unit), wanted)
		state.units.erase(unit.id)


func test_an_order_that_can_not_be_given_says_why() -> void:
	assert_true(_slot(tank, BattleOrdersModel.SLOT_MOVE)["enabled"])
	assert_true(_slot(tank, BattleOrdersModel.SLOT_FIRE)["enabled"])
	tank.position = Fixtures.at(Vector2i(-8, 0))
	enemy.position = Fixtures.at(Vector2i(12, 0))
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_FIRE)["reason"], "No enemy in range")
	tank.position = Fixtures.at(Vector2i(0, 0))
	enemy.position = Fixtures.at(Vector2i(4, 0))
	state.map.grid().set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_FIRE)["reason"], "No enemy in sight")
	tank.move_budget_left = 0
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_MOVE)["reason"], "No movement left")
	tank.dug = true
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_DIG_IN)["reason"], "Already dug in")
	tank.has_attacked = true
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_FIRE)["reason"], "Already acted")


func test_enemies_the_player_does_not_know_are_no_reason_and_no_target() -> void:
	knowledge.enemy_hidden = true
	assert_eq(BattleOrdersModel.enemies(state, knowledge).size(), 0)
	assert_eq(_slot(tank, BattleOrdersModel.SLOT_FIRE)["reason"], "No enemy in range")


func test_targets_are_the_valid_ones_nearest_first() -> void:
	tank.position = Fixtures.at(Vector2i(-3, 0))
	var near := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(2, 0)) + Vector2(0, 60))
	var far := state.add_unit(1, SQUAD, Fixtures.at(Vector2i(12, 0)))
	var ids := BattleOrdersModel.targets(state, knowledge, tank.id, BattleOrdersModel.FIRE)
	assert_eq(ids, [near.id, enemy.id] as Array[int])
	assert_false(ids.has(far.id))
	var valid := AttackCommand.valid_targets(state, tank.id)
	for id in ids:
		assert_true(valid.has(id))
	assert_eq(ids.size(), valid.size())


func _value(card: Dictionary, label: String) -> String:
	for row: Array in card["rows"]:
		if row[0] == _t(label):
			return row[1]
	return ""


func _near(actual: float, wanted: float) -> void:
	assert_true(absf(actual - wanted) < 0.0001, "%f, not %f" % [actual, wanted])


func test_the_forecast_shown_is_the_core_forecast() -> void:
	var f := AttackCommand.forecast(state, tank, enemy)
	var fire := BattleOrdersModel.FIRE
	var card := BattleFireModel.shot(state, names, fire, tank, enemy, 0)
	assert_eq(card["problem"], "")
	_near(card["hit"], float(f.hit_on) / f.die)
	var hit := BattleFireModel.percent(float(f.hit_on) / f.die)
	assert_eq(card["title"], _t("%s hit") % hit)
	assert_eq(
		_value(card, "Expected loss"), _t("%s of %d") % ["%.1f" % f.expected_damage, enemy.hp]
	)
	var metres := tank.position.distance_to(enemy.position)
	assert_eq(_value(card, "Distance"), "%d m" % roundi(metres))
	assert_true(f.counter_possible)
	var answer := BattleFireModel.percent(float(f.counter_hit_on) / AttackCommand.die(state, enemy))
	assert_eq(
		_value(card, "Return fire"), _t("%s, loss %s") % [answer, "%.1f" % f.counter_expected]
	)
	assert_eq(card["confirm"], _t("Fire"))
	var words := BattleFireModel.words_at(state, fire, tank, enemy, 0)
	assert_eq(words, {"ok": true, "text": hit})


func test_a_target_without_return_fire_says_none() -> void:
	var launcher := state.add_unit(1, URAGAN, Fixtures.at(Vector2i(1, 0)))
	assert_false(AttackCommand.forecast(state, tank, launcher).counter_possible)
	var card := BattleFireModel.shot(state, names, BattleOrdersModel.FIRE, tank, launcher, 0)
	assert_eq(_value(card, "Return fire"), _t("none"))


func test_a_blind_shot_uses_its_own_faces() -> void:
	enemy.position = tank.position + Vector2(400, 0)
	var action := OrderRules.BLIND_FIRE
	var card := BattleFireModel.shot(state, names, action, tank, enemy, 0)
	assert_eq(card["problem"], "")
	var faces := CombatForecast.blind_hit_on(state, tank, enemy)
	_near(card["hit"], float(faces) / AttackCommand.die(state, tank))


func test_a_blocked_shot_says_what_is_in_the_way_and_where() -> void:
	state.map.grid().set_terrain(Vector2i(2, 0), Terrain.Type.FOREST)
	enemy.position = Fixtures.at(Vector2i(4, 0))
	var card := BattleFireModel.shot(state, names, BattleOrdersModel.FIRE, tank, enemy, 0)
	assert_eq(card["problem"], "no_line_of_sight")
	assert_eq(card["title"], _t("No line of sight"))
	assert_eq(card["confirm"], "")
	assert_eq(card["hit"], -1.0)
	var block := BattleFireModel.blocked(state, tank, enemy)
	assert_eq(block["text"], _t("Blocked by forest"))
	var on_line := Geometry2D.get_closest_point_to_segment(
		block["at"], tank.position, enemy.position
	)
	assert_true(on_line.distance_to(block["at"]) < 1.0)
	var gun := state.add_unit(0, HOMAR, Fixtures.at(Vector2i(-6, 0)))
	assert_eq(BattleFireModel.blocked(state, gun, enemy), {}, "indirect fire needs no sight")
	card = BattleFireModel.shot(state, names, BattleOrdersModel.FIRE, gun, enemy, 0)
	assert_eq(card["problem"], "")


func test_fire_support_shows_its_command_odds() -> void:
	state.fire_support_left[0] = 2
	var card := BattleFireModel.shot(state, names, BattleOrdersModel.SUPPORT, null, enemy, 0)
	assert_eq(card["problem"], "")
	var share := float(FireSupportCommand.hit_on(state, enemy)) / FireSupportCommand.die(state)
	_near(card["hit"], share)
	assert_eq(_value(card, "Left afterwards"), "1")
	assert_eq(_value(card, "Return fire"), _t("none"))


func test_percent_at_the_edges() -> void:
	assert_eq(BattleFireModel.percent(0.0), "0 %")
	assert_eq(BattleFireModel.percent(0.0001), "<1 %")
	assert_eq(BattleFireModel.percent(0.6331), "63 %")
	assert_eq(BattleFireModel.percent(0.996), ">99 %")
	assert_eq(BattleFireModel.percent(1.0), "100 %")


func test_the_facts_of_every_order_are_words() -> void:
	for definition: UnitDefinition in [ABRAMS, SQUAD, HOMAR]:
		var unit := state.add_unit(0, definition, Fixtures.at(Vector2i(0, 6)))
		for action in BattleOrdersModel.actions(unit):
			var text := BattleOrdersModel.facts(state, unit, action)
			assert_true(text.contains(BattleOrdersModel.JOIN), text)
			assert_false(text.contains("%"), text)
		state.units.erase(unit.id)


func test_every_text_has_both_languages() -> void:
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	var keys := {}
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() >= 3 and row[1] != "" and row[2] != "":
			keys[row[0]] = true
	var wanted: Array = BattleOrdersModel.REASON_TEXTS.values()
	wanted.append_array(BattleOrdersModel.ORDER_REASON_TEXTS.values())
	for texts: Dictionary in BattleOrdersModel.TEXTS.values():
		wanted.append(texts["title"])
		if texts.has("instruction"):
			wanted.append(texts["instruction"])
	var pattern := RegEx.create_from_string('(?:_t|tr)\\(\\s*"([^"]+)"')
	for path in [
		"battle_hud/battle_orders_model.gd",
		"battle_hud/battle_fire_model.gd",
		"battle_hud/battle_fire_card.gd",
		"battle_orders_controller.gd",
		"battle_controller.gd",
		"map_overlays.gd",
	]:
		var source := FileAccess.get_file_as_string("res://src/presentation/" + path)
		for found in pattern.search_all(source):
			wanted.append(found.get_string(1))
	wanted.append_array(
		["Blocked by forest", "Blocked by buildings", "Blocked by a hill", "Blocked by smoke"]
	)
	for key: String in wanted:
		assert_true(keys.has(key), key)


func test_the_seen_parts_of_a_track_are_what_the_movement_rule_sees() -> void:
	state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
	var points := PackedVector2Array()
	for i in 30:
		points.append(tank.position + Vector2(-100, -400 + i * 30))
	var enemies := BattleOrdersModel.enemies(state, knowledge)
	var exposure := TrackExposure.new(SightLines.of_state(state), points, enemies)
	exposure.stop = true
	assert_false(exposure.advance(), "stopped from another thread")
	exposure.stop = false
	assert_true(exposure.advance())
	var both := {}
	for i in points.size():
		var sees := SightLines.of_state(state).trace(enemy.position, points[i])
		assert_eq(exposure.seen[i] == 1, sees, "point %d" % i)
		both[sees] = true
	assert_eq(both.size(), 2, "seen and hidden parts were tried")
	var last := SightLines.of_state(state).trace(enemy.position, points[-1])
	assert_eq(exposure.watchers.has(enemy.id), last)


func test_the_red_runs_of_a_track() -> void:
	var runs := BattleOrderMarks.seen_runs(PackedByteArray([0, 1, 1, 0, 1, 0, 0, 1]))
	assert_eq(runs, [Vector2i(1, 2), Vector2i(3, 4), Vector2i(6, 7)] as Array[Vector2i])
	assert_eq(BattleOrderMarks.seen_runs(PackedByteArray()).size(), 0)


func test_smoke_may_be_aimed_exactly_where_the_band_says() -> void:
	var plan := BattleOrdersModel.plan(state, tank.id, OrderRules.SMOKE)
	assert_eq(plan["aim_radius_m"], float(OrderRules.definition(OrderRules.SMOKE).radius_m))
	assert_eq(plan["area"], null)
	var band: Dictionary = plan["band"]
	assert_eq(band["at"], tank.position)
	for distance in _round_the_edges(band):
		var p := tank.position + Vector2(distance, 0)
		var valid := SmokeCommand.new(tank.id, p).validate(state) == ""
		assert_eq(valid, distance >= band["min_m"] and distance <= band["max_m"], str(distance))


func test_blind_fire_reaches_exactly_the_enemies_in_the_band() -> void:
	var plan := BattleOrdersModel.plan(state, tank.id, OrderRules.BLIND_FIRE)
	assert_eq(plan["aim_radius_m"], 0.0)
	var band: Dictionary = plan["band"]
	for distance in _round_the_edges(band):
		enemy.position = tank.position + Vector2(distance, 0)
		var valid := BlindFireCommand.new(tank.id, enemy.position).validate(state) == ""
		assert_eq(valid, distance >= band["min_m"] and distance <= band["max_m"], str(distance))


## Distances on, just inside and just outside both edges of `band` and in its middle.
func _round_the_edges(band: Dictionary) -> Array[float]:
	var near: float = band["min_m"]
	var far: float = band["max_m"]
	return [near - 1.0, near, near + 1.0, (near + far) * 0.5, far - 1.0, far, far + 1.0]


## The area also holds places too close to closed ground or a unit to stand on (Movement.reachable).
func test_a_scoot_may_end_exactly_in_its_area() -> void:
	var gun := state.add_unit(0, HOMAR, Fixtures.at(Vector2i(-6, 0)))
	gun.has_attacked = true
	state.map.grid().set_terrain(Vector2i(-5, 0), Terrain.Type.WATER)
	var plan := BattleOrdersModel.plan(state, gun.id, OrderRules.SCOOT)
	var area: NavArea = plan["area"]
	assert_eq(plan["band"], {})
	var both := {}
	for i in 12:
		for metres: float in [80.0, 200.0, 350.0, 900.0]:
			var p := TacticalSpace.snap(gun.position + Vector2.from_angle(TAU * i / 12.0) * metres)
			var valid := ScootCommand.new(gun.id, p).validate(state) == ""
			var stands := Movement.stand_problem(state, gun, p) == ""
			assert_eq(valid, area.contains(p) and stands, "%s" % (p - gun.position))
			both[valid] = true
	assert_eq(both.size(), 2, "places in and out of reach were tried")


## The codes stand as literals in the commands and the rules they ask.
func test_every_reason_of_the_commands_has_a_player_text() -> void:
	var pattern := RegEx.create_from_string('(?:return|problem =|"problem":) "([a-z_]+)"')
	var found := {}
	for path in [
		"commands/move_unit_command.gd",
		"commands/attack_command.gd",
		"commands/smoke_command.gd",
		"commands/scoot_command.gd",
		"commands/blind_fire_command.gd",
		"commands/dig_in_command.gd",
		"commands/ambush_command.gd",
		"commands/fire_support_command.gd",
		"order_rules.gd",
		"movement.gd",
	]:
		var source := FileAccess.get_file_as_string("res://src/core/" + path)
		for hit in pattern.search_all(source):
			found[hit.get_string(1)] = path
	assert_true(found.size() > 15, str(found.keys()))
	for reason: String in found:
		var known := BattleOrdersModel.REASON_TEXTS.has(reason)
		assert_true(known, "%s (%s)" % [reason, found[reason]])


func test_the_models_only_read_the_state() -> void:
	state.add_unit(0, HOMAR, Fixtures.at(Vector2i(-6, 0)))
	state.add_unit(0, SQUAD, Fixtures.at(Vector2i(0, 6)))
	state.fire_support_left[0] = 1
	var before := state.snapshot()
	for unit in state.units_of(0):
		BattleOrdersModel.slots(state, knowledge, unit)
		for action in BattleOrdersModel.actions(unit):
			BattleOrdersModel.plan(state, unit.id, action)
			BattleOrdersModel.facts(state, unit, action)
	for action in BattleOrdersModel.AT_UNITS:
		BattleOrdersModel.targets(state, knowledge, tank.id, action)
		BattleFireModel.shot(state, names, action, tank, enemy, 0)
		BattleFireModel.words_at(state, action, tank, enemy, 0)
	BattleFireModel.smoke(state, tank, tank.position + Vector2(300, 0))
	BattleFireModel.blocked(state, tank, enemy)
	assert_eq(state.snapshot(), before)
