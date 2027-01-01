# gdlint: disable=max-public-methods
extends TestCase
## The pure models of the battle HUD (TASK-346d): time line, ribbon, names and the log of the
## enemy's turn, and the one filter of what the player may know.

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState
var knowledge: BattleKnowledge
var names: BattleNames


func before_each() -> void:
	TranslationServer.set_locale("en")
	state = Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
	state.player_factions = [&"poland", &"russia"] as Array[StringName]
	knowledge = BattleKnowledge.new(0)
	names = BattleNames.new(state, 0)


func _unit(type: StringName, owner: int, x: int, y := 0) -> Unit:
	var definition := load("res://data/units/%s.tres" % type) as UnitDefinition
	return state.add_unit(owner, definition, Fixtures.at(Vector2i(x, y)))


func _ribbon(selection: BattleSelection = null) -> Dictionary:
	var chosen := selection if selection != null else BattleSelection.new(state)
	var readiness := BattleReadiness.read(state, knowledge)
	return BattleRibbonModel.build(state, knowledge, names, chosen, readiness)


func _selection(unit: Unit) -> BattleSelection:
	var selection := BattleSelection.new(state)
	selection.pick(unit.id)
	return selection


func _platoons(count: int, each: int) -> void:
	for p in count:
		for i in each:
			_unit(&"rosomak", 0, -6 + i, p - 6).platoon = "a/p%d" % p


# --- names ---


func test_own_units_of_one_type_are_numbered_and_keep_their_number() -> void:
	var first := _unit(&"rosomak", 0, 0)
	var second := _unit(&"rosomak", 0, 1)
	var tank := _unit(&"m1a2_sepv3", 0, 2)
	assert_eq(names.unit_name(second), "Rosomak 2")
	assert_eq(names.unit_name(tank), "Abrams", "the only one has no number")
	first.hp = 0
	assert_eq(names.unit_name(second), "Rosomak 2", "after a loss")
	assert_eq(names.unit_name(_unit(&"t72b3", 1, 5)), "T-72B3")


func test_units_of_a_platoon_carry_its_number() -> void:
	_platoons(2, 3)
	assert_eq(names.platoon_name("a/p1"), "Rosomak, 2nd platoon")
	assert_eq(names.unit_name(state.units_of(0)[4]), "Rosomak 2.2")


func test_a_platoon_with_a_squad_is_called_after_its_vehicle() -> void:
	_unit(&"pl_mech_infantry", 0, 0).platoon = "a/p1"
	_unit(&"rosomak", 0, 1).platoon = "a/p1"
	assert_eq(names.platoon_name("a/p1"), "Rosomak, 1st platoon")
	assert_eq(names.platoon_type("a/p1"), &"rosomak")


# --- time line ---


func test_time_line_shows_turn_limit_sides_and_goals() -> void:
	state.set_objectives(
		Fixtures.objectives(8, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], [0, 1, -1], [])
	)
	state.turn = 3
	var line := BattleTimeLineModel.build(state, 0, 3, 0)
	assert_eq(line["title"], "Turn 3 of 8")
	assert_eq([line["steps"], line["current"], line["enemy_turn"]], [8, 3, false])
	assert_eq([line["left_text"], line["right_text"]], ["Poland", "Russia"])
	var goals: Array[HudTimeLine.Goal] = [
		HudTimeLine.Goal.NATO, HudTimeLine.Goal.RUSSIA, HudTimeLine.Goal.NONE
	]
	assert_eq(line["goals"], goals)
	assert_eq(line["events"], [{"at": 8.0, "text": "Last turn"}])


func test_time_line_keeps_the_sides_for_a_russian_player() -> void:
	var line := BattleTimeLineModel.build(state, 1, 2, 0)
	assert_eq([line["left_text"], line["right_text"]], ["Poland", "Russia"])
	assert_true(line["enemy_turn"])
	assert_eq(line["title"], "Turn 2, Poland is moving")


func test_time_line_without_a_limit_moves_with_the_turn() -> void:
	var line := BattleTimeLineModel.build(state, 0, 30, 0)
	assert_eq([line["title"], line["steps"], line["current"]], ["Turn 30", 12, 3])
	assert_eq(line["events"].size(), 0)


func test_only_the_own_smoke_is_announced() -> void:
	state.smoke.append({"position": Vector2.ZERO, "radius_m": 125, "owner": 1})
	assert_eq(BattleTimeLineModel.build(state, 0, 1, 0)["events"].size(), 0)
	state.smoke.append({"position": Vector2.ONE, "radius_m": 125, "owner": 0})
	assert_eq(
		BattleTimeLineModel.build(state, 0, 1, 0)["events"], [{"at": 2.0, "text": "Smoke clears"}]
	)


# --- ribbon ---


func test_each_of_few_units_has_a_tile_whose_marks_are_its_strength() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	_unit(&"rosomak", 0, 1)
	_unit(&"rosomak", 0, 2)
	_unit(&"t72b3", 1, 6)
	tank.hp = 5
	tank.move_budget_left = 890 * NavGrid.COST_PER_M
	var ribbon := _ribbon(_selection(tank))
	var tiles: Array = ribbon["tiles"]
	assert_eq(tiles.map(func(t: Dictionary) -> String: return t["number"]), ["1", "1", "2"])
	assert_eq(
		[tiles[0]["type_words"], tiles[0]["chosen"], tiles[0]["spent"]], ["Abrams", true, false]
	)
	var lit := StaffMapFormations.lit_segments(5, tank.definition.max_hp)
	assert_eq((tiles[0]["marks"] as Array).count(BattleRibbonModel.Mark.READY), lit)
	assert_eq((tiles[0]["marks"] as Array).count(BattleRibbonModel.Mark.LOST), 5 - lit)
	var chosen: Dictionary = ribbon["chosen"]
	assert_eq([chosen["title"], chosen["move"]], ["Abrams", "Move 890 m"])
	assert_eq(chosen["range"], "Range " + RangeText.metres(tank.definition.max_range_m))
	assert_eq(chosen["movers"], "", "said only of several")


func test_units_that_acted_are_spent_and_leave_the_queue() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	var other := _unit(&"rosomak", 0, 1)
	tank.end_movement()
	tank.has_attacked = true
	var ribbon := _ribbon()
	assert_true(ribbon["tiles"][0]["spent"])
	assert_eq([ribbon["can_act"], ribbon["can_fire"], ribbon["next_words"]], [1, 0, "Rosomak"])
	assert_eq(ribbon["chosen"], {})
	other.end_movement()
	assert_eq([_ribbon()["can_act"], _ribbon()["next"]], [0, ""])


func test_every_platoon_has_a_tile_with_a_mark_per_vehicle() -> void:
	_platoons(8, 4)
	var own := state.units_of(0)
	own[5].hp = 0
	own[6].hp -= 1
	own[7].end_movement()
	var tiles: Array = _ribbon(_selection(own[6]))["tiles"]
	assert_eq(tiles.size(), 8)
	assert_eq([tiles[1]["number"], tiles[1]["chosen"], tiles[2]["chosen"]], ["2", true, false])
	var mark := BattleRibbonModel.Mark
	assert_eq(
		tiles[1]["marks"], [mark.READY, mark.LOST, mark.READY_DAMAGED, mark.DONE] as Array[int]
	)
	assert_eq(tiles[1]["tip"], "Rosomak, 2nd platoon\n2 of 3 can act")


func test_an_enemy_in_range_marks_the_tile_and_stands_in_its_tip() -> void:
	_platoons(3, 4)
	var enemy := _unit(&"t72b3", 1, -4, -5)
	var tiles: Array = _ribbon()["tiles"]
	assert_true(tiles[0]["fires"])
	assert_true((tiles[0]["tip"] as String).ends_with("T-72B3 in range of 4"), tiles[0]["tip"])
	knowledge.enemy_hidden = true
	tiles = _ribbon()["tiles"]
	assert_false(tiles[0]["fires"], "an unknown enemy")
	assert_false((tiles[0]["tip"] as String).contains("T-72"))
	assert_true(enemy.is_alive())


func test_the_chosen_platoon_shows_its_vehicles_and_who_of_them_is_picked() -> void:
	_platoons(3, 4)
	var own := state.units_of(0)
	own[4].end_movement()
	own[5].hp = 0
	var selection := BattleSelection.new(state)
	selection.take("0:a/p1")
	var chosen: Dictionary = _ribbon(selection)["chosen"]
	assert_eq(chosen["title"], "Rosomak, 2nd platoon")
	assert_eq(chosen["movers"], "2 of 3 can move")
	assert_true(chosen["can_leave"])
	var vehicles: Array = chosen["vehicles"]
	assert_eq(vehicles.map(func(v: Dictionary) -> bool: return v["on"]), [true, false, true, true])
	assert_eq(
		vehicles.map(func(v: Dictionary) -> bool: return v["lost"]), [false, true, false, false]
	)
	selection.pick(own[6].id)
	assert_eq(_ribbon(selection)["chosen"]["title"], "Rosomak 2.3")
	selection.toggle(own[7].id)
	assert_eq(_ribbon(selection)["chosen"]["title"], "Rosomak, 2nd platoon: 3, 4")


func test_a_platoon_that_is_left_is_dashed_and_out_of_the_count() -> void:
	_platoons(3, 4)
	var selection := BattleSelection.new(state)
	selection.take("0:a/p0")
	selection.leave()
	var ribbon := _ribbon(selection)
	assert_eq([ribbon["can_act"], ribbon["tiles"][0]["spent"]], [2, true])
	assert_false(ribbon["chosen"]["can_leave"])
	assert_true((ribbon["tiles"][0]["tip"] as String).ends_with("Stays where it is"))


func test_equal_states_give_equal_models() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	var before := _ribbon()
	assert_eq(_ribbon(), before)
	tank.hp -= 2
	assert_true(_ribbon() != before)


func test_command_points_are_shown_when_limited() -> void:
	_unit(&"m1a2_sepv3", 0, 0)
	assert_eq(_ribbon()["points"], Vector2i(-1, -1))
	state.set_command_points_per_turn([3, 0] as Array[int])
	assert_eq(_ribbon()["points"], Vector2i(3, 3))


# --- the enemy's turn ---


func _attack(from: Unit, to: Unit, damage: int, left: int) -> Dictionary:
	return {
		"type": &"unit_attacked",
		"attacker_id": from.id,
		"target_id": to.id,
		"damage": damage,
		"target_hp": left,
		"counter": false
	}


func test_the_log_keeps_two_lines_and_sums_the_turn_up() -> void:
	var first := _unit(&"rosomak", 0, 0)
	var second := _unit(&"rosomak", 0, 1)
	var enemy := _unit(&"t72b3", 1, 5)
	var log := BattleTurnLog.new(state, knowledge, names)
	assert_eq(log.add({"type": &"unit_moved", "unit_id": enemy.id}), {})
	var line := log.add(_attack(enemy, first, 1, 1))
	assert_eq([line["name"], line["nato"]], ["T-72B3", false])
	assert_eq(line["words"], "fires at Rosomak 1, hits: 1, strength 1 of 2")
	log.add(_attack(enemy, second, 0, 2))
	log.add(_attack(enemy, second, 3, 0))
	assert_eq(log.lines().size(), 2)
	assert_eq(log.lines()[1]["words"], "fires at Rosomak 2, destroyed")
	var summary := log.summary()
	assert_eq(summary.size(), 1)
	assert_eq(summary[0]["words"], "Enemy turn: Destroyed: Rosomak 2. Hit: Rosomak 1")
	log.clear()
	assert_eq(log.lines().size(), 0)
	assert_eq(log.summary()[0]["words"], "Enemy turn: No unit of ours was hit")


func test_the_log_tells_who_stopped_the_enemy_and_which_goal_fell() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	var enemy := _unit(&"btr_82a", 1, 5)
	var log := BattleTurnLog.new(state, knowledge, names)
	var stop := {
		"type": &"move_interrupted",
		"unit_id": enemy.id,
		"at": Vector2(10, 20),
		"reason": &"sight",
		"enemy_ids": [tank.id]
	}
	assert_eq(log.add(stop)["map_words"], "BTR-82A stopped, spotted by Abrams")
	var goal := {
		"type": &"objective_captured",
		"index": 1,
		"position": Vector2.ZERO,
		"player": 1,
		"previous_owner": 0
	}
	assert_eq(log.add(goal)["map_words"], "Russia takes goal 2")
	assert_true(log.summary().size() <= BattleTurnLog.LINES)


# --- what the player may not know ---


func test_a_hidden_enemy_comes_out_of_none_of_the_models() -> void:
	var own := _unit(&"rosomak", 0, 0)
	var enemy := _unit(&"t72b3", 1, 5)
	knowledge.enemy_hidden = true
	assert_eq(knowledge.units(state), [own] as Array[Unit], "minimap and ribbon")
	assert_eq(_ribbon()["tiles"].size(), 1)
	var log := BattleTurnLog.new(state, knowledge, names)
	var shot := log.add(_attack(enemy, own, 1, 9))
	assert_eq([shot["name"], shot["from"]], ["", -1], "neither name nor place of the shooter")
	assert_eq(log.add(_attack(own, enemy, 3, 7)), {}, "nor that it was hit")
	var stop := {
		"type": &"move_interrupted", "unit_id": enemy.id, "at": Vector2.ZERO, "reason": &"range"
	}
	assert_eq(log.add(stop), {})
	for line in log.lines() + log.summary():
		assert_false(str(line).contains("T-72"), str(line))


func test_words_on_the_map_are_never_cut_by_the_screen() -> void:
	var screen := Vector2(1280, 720)
	var room := Vector2(200, 18)
	var whole := Rect2(Vector2.ZERO, screen)
	for at: Vector2 in [
		Vector2(-90, 300),
		Vector2(5, 300),
		Vector2(1275, 300),
		Vector2(640, -20),
		Vector2(1400, 760)
	]:
		var first := BattleTurnNotes.place_words(at, room, screen, 1.0, [])
		assert_true(whole.encloses(first), "%s: %s" % [at, first])
		var second := BattleTurnNotes.place_words(at, room, screen, 1.0, [first])
		assert_true(whole.encloses(second), "%s: %s" % [at, second])
		assert_false(second.intersects(first), "the notes at %s overlap" % at)


func test_words_stand_right_of_the_place_where_there_is_room() -> void:
	var box := BattleTurnNotes.place_words(
		Vector2(640, 360), Vector2(200, 18), Vector2(1280, 720), 1.0, []
	)
	assert_eq(box.position, Vector2(640 + BattleTurnNotes.RING + 8.0, 351))
