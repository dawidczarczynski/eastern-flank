extends TestCase
## The result screen's numbers (TASK-346f): units lost, strength and the losses per turn equal
## BattleResult for the same battle; names, reason and fate.

const Fixtures := preload("res://tests/fixtures.gd")


## Two companies a side on plains, played by hand: losses in turns 1 and 3, then the end.
func _battle() -> Dictionary:
	var setup := BattleSetup.new()
	setup.operation_name = "Test"
	setup.attacker = 0
	var state := Fixtures.battle(Fixtures.plains_grid(6), 2, 1)
	for player in 2:
		for i in 2:
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = Fixtures.infantry().id
			company.strength = 10
			setup.companies.append(company)
			var tile := Vector2i(-5 if player == 0 else 5, i)
			state.add_unit(player, Fixtures.infantry(), Fixtures.at(tile))
	for unit: Unit in state.units.values():
		unit.hp = 10
	var losses := BattleLosses.follow(GameSimulation.new(state), setup)
	state.get_unit(1).hp = 6
	state.get_unit(3).hp = 0
	losses.record(state)
	state.turn = 3
	state.get_unit(3 + 1).hp = 3
	losses.record(state)
	state.finish(0, &"enemy_destroyed")
	return {"setup": setup, "state": state, "losses": losses}


func test_the_sums_equal_the_battle_result() -> void:
	var battle := _battle()
	var setup: BattleSetup = battle["setup"]
	var state: GameState = battle["state"]
	var result := BattleResult.from_battle(setup, state)
	var model := BattleSummaryModel.build(state, battle["losses"], 0, setup, result)
	for player in 2:
		var start := 0
		var end := 0
		for company in result.companies:
			if company.player == player:
				start += company.strength_start
				end += company.strength_end
		var side: Dictionary = model["sides"][player]
		var per_turn := 0
		for value: int in side["lost"]:
			per_turn += value
		assert_eq(
			[side["strength_start"], side["strength_left"]], [start, end], "player %d" % player
		)
		assert_eq(per_turn, start - end, "the chart of player %d" % player)
	var enemy: Dictionary = model["sides"][1]
	assert_eq([enemy["units_left"], enemy["units_total"]], [1, 2])
	assert_eq(enemy["types"], [{"type": Fixtures.infantry().id, "total": 2, "left": 1}])
	assert_eq([model["turns"], model["slots"]], [3, BattleSummaryModel.WINDOW])


func test_own_side_first_with_outcome_reason_and_fate() -> void:
	var battle := _battle()
	var state: GameState = battle["state"]
	var result := BattleResult.from_battle(battle["setup"], state)
	var model := BattleSummaryModel.build(state, battle["losses"], 1, battle["setup"], result)
	assert_eq(model["outcome"], "Defeat")
	assert_false(model["sides"][0]["nato"], "Russia is red also when it is the player's")
	assert_eq(model["sides"][0]["fate"], BattleSummaryModel.RETREATS)
	assert_eq(model["sides"][1]["fate"], BattleSummaryModel.HELD)
	var lost := String(
		TranslationServer.translate(BattleSummaryModel.REASONS[&"enemy_destroyed"][1])
	)
	assert_eq(model["reason"], lost % 3)
	var plain := BattleSummaryModel.build(state, battle["losses"], 1)
	assert_eq(plain["sides"][0]["fate"], "", "only a campaign battle has a fate")


func test_pale_drawings_stand_for_the_lost() -> void:
	assert_eq(BattleFleetStrip.copies(3, 3), Vector2i(3, 0))
	assert_eq(BattleFleetStrip.copies(3, 0), Vector2i(3, 3))
	assert_eq(BattleFleetStrip.copies(20, 19), Vector2i(4, 1), "one lost shows")
	assert_eq(BattleFleetStrip.copies(20, 1), Vector2i(4, 3), "one left shows")


func test_many_turns_are_numbered_thinly() -> void:
	assert_eq(BattleLossChart.label_step(620.0 / 12), 1)
	assert_eq(BattleLossChart.label_step(620.0 / 40), 5)


func test_every_text_of_the_result_and_the_pause_is_translated() -> void:
	var keys := {}
	var file := FileAccess.open("res://assets/i18n/strings.csv", FileAccess.READ)
	while not file.eof_reached():
		var row := file.get_csv_line()
		if row.size() >= 3 and row[2] != "":
			keys[row[0]] = true
	var used: Array = [
		BattleSummaryModel.DRAW_REASON,
		BattleSummaryModel.HELD,
		BattleSummaryModel.RETREATS,
		BattleResultScreen.LOST_CAPTION,
		BattleResultScreen.UNITS_LEFT,
		BattleResultScreen.STRENGTH_LEFT,
		BattleFleetStrip.OF_TEXT,
		BattleLossChart.OWN_WORD,
		BattleLossChart.ENEMY_WORD,
		BattlePause.CAMPAIGN_LOSS,
		BattlePause.SINGLE_LOSS,
		BattlePause.RECORD_NOTE,
		BattlePause.SETTINGS_NOTE,
		"Victory",
		"Defeat",
		"Draw",
		"Back to the map",
		"Fight again",
		"Change setup",
		"Main menu",
		"Menu",
		"Resume",
		"Save record",
		"Settings",
		"Leave the battle",
		"Yes, leave",
		"Stay",
		"Match record saved",
		"Fire support used: %d",
	]
	for pair: Array in BattleSummaryModel.REASONS.values():
		used.append_array(pair)
	for key: String in used:
		assert_true(keys.has(key), key)
