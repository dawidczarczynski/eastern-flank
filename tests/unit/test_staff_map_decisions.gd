# gdlint: disable=max-public-methods
extends TestCase
## Decisions panel view-model (TASK-117): names per side, disabled states with the reason, never
## letting an invalid state through, symmetric for both players; plus the Politics tab of the
## ribbon.


func _state(player := 0) -> OperationalState:
	var state := Operation.build(&"suwalki_gap", 7)
	state.current_player = player
	return state


func _row(rows: Array[Dictionary], id: StringName) -> Dictionary:
	for row in rows:
		if row["id"] == id:
			return row
	return {}


func test_five_rows_in_order() -> void:
	var rows := StaffMapDecisionsModel.rows(_state(), 0)
	var ids: Array[StringName] = []
	for row in rows:
		ids.append(row["id"])
	assert_eq(ids, StaffMapDecisionsModel.ORDER)


func test_escalate_shows_levels_and_is_enabled() -> void:
	var state := _state()
	var choice: Dictionary = _row(StaffMapDecisionsModel.rows(state, 0), &"escalate")["choices"][0]
	assert_true(choice["enabled"])
	assert_eq(choice["new_level"], state.escalation_level + 1)
	assert_true(String(choice["effect"]).contains("%d → %d" % [1, 2]), choice["effect"])


func test_stand_down_disabled_at_floor() -> void:
	var state := _state()
	state.escalation_level = 0
	var choice: Dictionary = _row(StaffMapDecisionsModel.rows(state, 0), &"stand_down")["choices"][0]
	assert_false(choice["enabled"])
	assert_eq(choice["code"], "at_floor")
	assert_true(String(choice["reason"]) != "")


func test_invoke_alliance_named_per_side_from_data() -> void:
	var state := _state()
	for player in 2:
		var side := SideDefinition.find(state.player_sides[player])
		var title := StaffMapDecisionsModel.title(state, player, &"invoke_alliance")
		assert_eq(title, String(TranslationServer.translate(side.alliance_decision_name)))
	assert_true(
		(
			StaffMapDecisionsModel.title(state, 0, &"invoke_alliance")
			!= StaffMapDecisionsModel.title(state, 1, &"invoke_alliance")
		)
	)


func test_budget_spent_disables_every_row() -> void:
	var state := _state()
	state.decisions_left = 0
	for row in StaffMapDecisionsModel.rows(state, 0):
		for choice: Dictionary in row["choices"]:
			assert_false(choice["enabled"], str(row["id"]))


func test_not_your_turn_disables_for_the_other_viewer() -> void:
	var state := _state(0)
	for row in StaffMapDecisionsModel.rows(state, 1):
		for choice: Dictionary in row["choices"]:
			assert_false(choice["enabled"])
			assert_eq(choice["code"], "not_your_turn")


func test_level_cap_is_disabled() -> void:
	var state := _state()
	state.escalation_level = state.ladder.cap()
	var choice: Dictionary = _row(StaffMapDecisionsModel.rows(state, 0), &"escalate")["choices"][0]
	assert_false(choice["enabled"])
	assert_eq(choice["code"], "level_cap")
	assert_eq(choice["tag"], &"blocked")
	state.escalation_level = state.ladder.cap() - 1
	choice = _row(StaffMapDecisionsModel.rows(state, 0), &"escalate")["choices"][0]
	assert_true(choice["enabled"])
	assert_true(choice["danger"], "the step to the cap is red")


func _collapse(state: OperationalState, player: int) -> void:
	state.fielded_strength[player] = CollapseRules.present_strength(state, player) * 3


func _ids(rows: Array[Dictionary]) -> Array[StringName]:
	var ids: Array[StringName] = []
	for row in rows:
		ids.append(row["id"])
	return ids


func test_nuclear_card_only_for_the_nuclear_side() -> void:
	var state := _state(1)
	assert_false(_ids(StaffMapDecisionsModel.rows(state, 0)).has(&"nuclear_strike"), "not for NATO")
	assert_true(_ids(StaffMapDecisionsModel.rows(state, 1)).has(&"nuclear_strike"), "for Russia")
	assert_eq(StaffMapDecisionsModel.ids(state, 0), StaffMapDecisionsModel.ORDER)
	assert_eq(StaffMapDecisionsModel.hot_key(&"nuclear_strike"), 6)


func test_nuclear_card_reasons_per_state() -> void:
	var state := _state(1)
	state.escalation_level = state.ladder.cap() - 1
	_collapse(state, 1)
	var rows := StaffMapDecisionsModel.rows(state, 1)
	var choice: Dictionary = _row(rows, &"nuclear_strike")["choices"][0]
	assert_false(choice["enabled"])
	assert_eq(choice["code"], "level_too_low")
	assert_eq(String(choice["reason"]), "Only at the highest level of escalation")
	state = _state(1)
	state.escalation_level = state.ladder.cap()
	choice = _row(StaffMapDecisionsModel.rows(state, 1), &"nuclear_strike")["choices"][0]
	assert_eq(choice["code"], "no_collapse")
	assert_eq(String(choice["reason"]), "Only while the army is collapsing")
	_collapse(state, 1)
	choice = _row(StaffMapDecisionsModel.rows(state, 1), &"nuclear_strike")["choices"][0]
	assert_true(choice["enabled"], choice["reason"])
	assert_true(choice["danger"], "red")
	assert_eq(choice["new_level"], state.ladder.top())
	assert_eq(
		choice["confirm"],
		"Use a nuclear weapon? This ends the operation. Russia is judged to have crossed the line."
	)
	assert_eq(StaffMapDecisionsModel.command(&"nuclear_strike").validate(state), "")


func test_level_cap_blocks_escalate_for_both_sides_even_in_collapse() -> void:
	for player in 2:
		var state := _state(player)
		state.escalation_level = state.ladder.cap()
		_collapse(state, player)
		var rows := StaffMapDecisionsModel.rows(state, player)
		var choice: Dictionary = _row(rows, &"escalate")["choices"][0]
		assert_eq(choice["code"], "level_cap")
		assert_eq(String(choice["reason"]), "Already at the highest level")


func test_enabled_always_agrees_with_the_command() -> void:
	# An enabled button must be accepted, a disabled one rejected, for both players.
	for player in 2:
		var state := _state(player)
		for row in StaffMapDecisionsModel.rows(state, player):
			for choice: Dictionary in row["choices"]:
				var cmd := StaffMapDecisionsModel.command(row["id"], choice["country"])
				assert_eq(choice["enabled"], cmd.validate(state) == "", str(row["id"]))


func test_stand_down_cooldown_counter() -> void:
	var state := _state()
	assert_eq(StaffMapDecisionsModel.cooldown(state, 0), 0)
	state.stand_down_until[0] = state.turn + 1
	assert_eq(StaffMapDecisionsModel.cooldown(state, 0), 2)
	assert_eq(StaffMapDecisionsModel.cooldown(state, 1), 0)


func test_log_text_names_side_and_country() -> void:
	var state := _state()
	var text := StaffMapDecisionsModel.log_text(
		state, {"player": 0, "decision": &"escalate", "country": &""}
	)
	assert_true(text.contains(StaffMapTurnBar.side_name(state, 0)), text)


func test_the_tab_issues_the_command() -> void:
	var map := _map()
	var state := map.simulation().state
	map.toggle_decisions()
	var hud := map.decisions_hud()
	assert_true(hud.page().is_shown(), "the ribbon shows the decisions")
	assert_eq(hud.chosen(), &"", "nothing chosen: Enter can not take one by accident")
	assert_true(hud.handle_key(KEY_ENTER))
	assert_eq(state.decisions_left, 1)
	assert_eq(hud.page().end_text(), "1 decision left")
	hud.page().slot_chosen(hud.page().slot(&"escalate"))
	var beside := hud.page().details(&"escalate")
	assert_true(beside.take.visible, "escalate can be taken")
	assert_true(beside.effect.text != "", "what it does")
	var level := state.escalation_level
	beside.take.pressed.emit()
	assert_eq(state.escalation_level, level + 1)
	assert_eq(state.decisions_left, 0)
	assert_eq(hud.page().end_text(), "0 decisions left")
	assert_false(beside.take.visible, "the decision of the turn is taken")
	assert_eq(beside.reason.text, "One decision per turn: already taken")
	map.free()


func test_a_dangerous_decision_asks_twice() -> void:
	var map := _map()
	var state := map.simulation().state
	state.escalation_level = state.ladder.cap() - 1
	map.toggle_decisions()
	var hud := map.decisions_hud()
	var now := [1000]
	hud.clock = func() -> int: return now[0]
	hud.pick(&"escalate")
	hud.confirm()
	assert_true(hud.is_asking())
	assert_eq(state.escalation_level, state.ladder.cap() - 1, "asks first")
	assert_eq(hud.page().details(&"escalate").effect.text, hud.choice()["confirm"])
	assert_true(hud.page().details(&"escalate").drop.visible, "Cancel")
	hud.page().details(&"escalate").drop.pressed.emit()
	assert_false(hud.is_asking())
	hud.confirm()
	now[0] += StaffMapDecisionsHud.ASK_PAUSE_MSEC - 1
	hud.page().details(&"escalate").take.pressed.emit()
	hud.handle_key(KEY_ENTER)
	assert_true(hud.is_asking(), "a double click is not the answer")
	assert_eq(state.escalation_level, state.ladder.cap() - 1)
	now[0] += 1
	hud.confirm()
	assert_eq(state.escalation_level, state.ladder.cap())
	map.free()


func test_the_nuclear_question_names_the_deed_on_its_button() -> void:
	var state := _state(1)
	state.escalation_level = state.ladder.cap()
	_collapse(state, 1)
	var hud := StaffMapDecisionsHud.new(OperationalSimulation.new(state), func() -> int: return 1)
	var ribbon := HudRibbon.new()
	hud.open()
	hud.page().enter(ribbon)
	hud.pick(&"nuclear_strike")
	var beside := hud.page().details(&"nuclear_strike")
	assert_eq(beside.take.text, "Confirm")
	assert_eq(
		beside.effect.text,
		"The operation ends and nobody wins. For Russia it is a defeat (level 5 → 6)."
	)
	hud.confirm()
	assert_eq(beside.take.text, "Use nuclear weapon")
	assert_eq(beside.effect.text, hud.choice()["confirm"])
	hud.page().leave()
	hud.support_window().free()
	ribbon.free()


func test_after_the_last_choice_comes_the_first() -> void:
	var state := _state()
	var hud := StaffMapDecisionsHud.new(OperationalSimulation.new(state), func() -> int: return 0)
	hud.open()
	hud.pick(StaffMapSupportModel.DECISION)
	var count := StaffMapSupportModel.packages(state, 0).size()
	assert_true(count > 1)
	var first: StringName = hud.choice()["package"]
	hud.step_choice(-1)
	assert_true(hud.choice()["package"] != first)
	hud.step_choice(1)
	assert_eq(hud.choice()["package"], first)
	for i in count:
		assert_true(hud.handle_key(KEY_RIGHT))
	assert_eq(hud.choice()["package"], first, "once round")
	hud.support_window().free()


func test_the_countries_stand_on_the_darkened_map() -> void:
	var map := _map()
	assert_true(map.country_states().rows().is_empty())
	map.toggle_decisions()
	assert_eq(map.country_states().rows().size(), map.simulation().state.countries.size())
	var hud := map.decisions_hud()
	hud.pick(&"declare_hostilities")
	assert_true(hud.target_country() != &"")
	assert_eq(map.country_states().hot(), hud.target_country(), "the country in question")
	map.toggle_decisions()
	assert_true(map.country_states().rows().is_empty(), "gone with the tab")
	map.free()


func test_country_states_say_stance_and_brigades() -> void:
	var state := _state()
	for row in StaffMapCountryStates.build(state, 0):
		var lines: Array = row["lines"]
		assert_true(
			String(lines[0]).ends_with("open to you") or String(lines[0]).ends_with("closed to you")
		)
		assert_true(String(row["iso"]) != "" and String(row["name"]) != "", str(row))
	var with_brigades := StaffMapCountryStates.build(state, 0).filter(
		func(row: Dictionary) -> bool: return (row["lines"] as Array).size() > 1
	)
	assert_true(with_brigades.size() > 0, "brigades are counted")


func test_the_tab_closes_when_the_turn_ends() -> void:
	var map := _map()
	map.toggle_decisions()
	assert_true(map.decisions_hud().is_open())
	assert_true(map.end_turn())
	assert_false(map.decisions_hud().is_open(), "closed by the turn end")
	map.free()


func _map() -> StaffMap:
	var map := StaffMap.new()
	map.auto_build = false
	map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(map)
	assert_true(map.build_now(), "staff map builds")
	map.set_viewer(map.simulation().state.current_player)
	return map


## Every text of the panel's model, the side / level / country names and the tab's own labels
## has a Polish entry in the CSV (the translation source).
func test_every_decision_text_has_a_polish_translation() -> void:
	var rows := {}
	var file := FileAccess.open("res://assets/i18n/strings.csv", FileAccess.READ)
	file.get_csv_line()
	while not file.eof_reached():
		var line := file.get_csv_line()
		if line.size() >= 3:
			rows[line[0]] = line[2]
	var keys: Array[String] = [
		"TIP_DECISIONS",
		"Confirm",
		"Cancel",
		"Free",
		"No cost",
		"Level +%d",
		"Level -1",
		"Wider strikes: level %s",
		"De-escalate: level %s, no escalating for %d turns",
		"%s becomes hostile to the enemy, level %s",
		"%s becomes hostile to the enemy (casus belli, no level change)",
		"%s enters the war on your side, level %s",
		"%s is forced back to neutrality",
		"%s? Level %d → %d (%s)",
		"– the highest level of escalation",
		"Use a nuclear weapon? This ends the operation. %s is judged to have crossed the line.",
		StaffMapDecisionsModel.NUCLEAR_EFFECT,
		"DECISIONS_LEFT_ONE %d",
		"DECISIONS_LEFT_FEW %d",
		"DECISIONS_LEFT_MANY %d",
		"open to you",
		"closed to you",
		"Brigades there: yours %d, enemy %d",
		"Brigades that come if it joins: %d",
		"Support from abroad",
		", turns left: %d",
		StaffMapDecisionsHud.RULES_TEXT,
	]  # gdlint: disable=max-line-length
	keys.append_array(StaffMapDecisionsModel.TITLES.values())
	keys.append_array(StaffMapDecisionsModel.REASONS.values())
	for text: String in StaffMapDecisionsModel.NO_TARGET_EFFECTS.values():
		if text != "":
			keys.append(text)
	var state := _state()
	for side_id in state.player_sides:
		var side := SideDefinition.find(side_id)
		keys.append(side.display_name)
		if side.alliance_decision_name != "":
			keys.append(side.alliance_decision_name)
	for level in state.ladder.levels:
		keys.append(level.display_name)
	for country in state.countries:
		keys.append(country.definition.display_name)
	for key in keys:
		assert_true(rows.has(key) and String(rows[key]) != "", "no Polish text for: " + key)
