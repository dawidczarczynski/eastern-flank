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


func _ribbon(selected := -1) -> Dictionary:
	return BattleRibbonModel.build(state, knowledge, names, selected)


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


func test_each_own_unit_has_a_slot_with_strength_and_the_rules_numbers() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	_unit(&"rosomak", 0, 1)
	_unit(&"t72b3", 1, 6)
	tank.hp = 5
	tank.move_budget_left = 890 * NavGrid.COST_PER_M
	var ribbon := _ribbon(tank.id)
	assert_eq(ribbon["slots"].size(), 2, "own units only")
	var slot: Dictionary = ribbon["slots"][0]
	assert_eq([slot["name"], slot["chosen"], slot["spent"]], ["Abrams", true, false])
	assert_eq(slot["lit"], StaffMapFormations.lit_segments(5, tank.definition.max_hp))
	var facts: Dictionary = ribbon["selected"]
	assert_eq(facts["move_m"], 890)
	assert_eq(facts["defense"], AttackCommand.defence(state, tank))
	assert_eq(facts["range"], RangeText.metres(tank.definition.max_range_m))


func test_units_that_acted_are_spent_and_leave_the_count() -> void:
	var tank := _unit(&"m1a2_sepv3", 0, 0)
	_unit(&"rosomak", 0, 1)
	tank.end_movement()
	tank.has_attacked = true
	var ribbon := _ribbon()
	assert_true(ribbon["slots"][0]["spent"])
	assert_eq(ribbon["can_act"], Vector2i(1, 2))
	assert_eq(ribbon["selected"], {})


func test_many_units_are_grouped_by_platoon() -> void:
	_platoons(8, 4)
	state.units_of(0)[5].hp = 0
	var ribbon := _ribbon(state.units_of(0)[6].id)
	assert_eq(ribbon["slots"].size(), 8)
	assert_eq(ribbon["slots"][1]["ids"].size(), 3, "the lost one is out")
	assert_eq(ribbon["can_act"], Vector2i(31, 31))
	var chosen := (ribbon["slots"] as Array).filter(func(s: Dictionary) -> bool: return s["chosen"])
	assert_eq(chosen.size(), 1, "the platoon of the selected unit")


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
	assert_eq(_ribbon(enemy.id)["selected"], {})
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
