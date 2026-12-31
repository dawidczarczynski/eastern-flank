extends TestCase
## Politics tab (TASK-117, HUD v4: TASK-346h): view-model extras (hot keys, tags, stance) and the
## keys on the staff map (Esc, 1-7, arrows, Enter, the open key).


func _state(player := 0) -> OperationalState:
	var state := Operation.build(&"suwalki_gap", 7)
	state.current_player = player
	return state


func _row(rows: Array[Dictionary], id: StringName) -> Dictionary:
	for row in rows:
		if row["id"] == id:
			return row
	return {}


func _first_choice(state: OperationalState, id: StringName) -> Dictionary:
	return _row(StaffMapDecisionsModel.rows(state, 0), id)["choices"][0]


func test_hot_keys_follow_the_order() -> void:
	assert_eq(StaffMapDecisionsModel.hot_key(&"escalate"), 1)
	assert_eq(StaffMapDecisionsModel.hot_key(&"demand_neutrality"), 5)
	assert_eq(StaffMapDecisionsModel.hot_key(&"nuclear_strike"), 6)
	assert_eq(StaffMapDecisionsModel.hot_key(StaffMapSupportModel.DECISION), 7)


func test_the_ribbon_ends_with_request_support() -> void:
	var rows := StaffMapDecisionsModel.ribbon_rows(_state(), 0)
	assert_eq(rows.back()["id"], StaffMapSupportModel.DECISION)
	assert_eq(rows.back()["choices"].size(), 2, "one choice per package")
	var state := _state()
	state.support.clear()
	assert_eq(StaffMapDecisionsModel.ribbon_rows(state, 0).size(), 5, "no support, no slot")


func test_choice_has_tag_cost_kind_and_stance() -> void:
	var state := _state()
	var escalate: Dictionary = _first_choice(state, &"escalate")
	assert_eq(escalate["tag"], &"")
	assert_eq(escalate["cost_kind"], &"up")
	var stand_down: Dictionary = _first_choice(state, &"stand_down")
	assert_eq(stand_down["cost_kind"], &"down")
	state.escalation_level = state.ladder.cap()
	escalate = _first_choice(state, &"escalate")
	assert_eq(escalate["tag"], &"blocked")
	assert_eq(escalate["code"], "level_cap")
	state.decisions_left = 0
	escalate = _first_choice(state, &"escalate")
	assert_eq(escalate["tag"], &"blocked")
	var declare := _row(StaffMapDecisionsModel.rows(state, 0), &"declare_hostilities")
	for choice: Dictionary in declare["choices"]:
		assert_true(choice["relation"] in [&"own", &"hostile", &"neutral"], str(choice["relation"]))
		assert_true(String(choice["stance_text"]) != "")


func test_taken_text_names_the_decision_and_the_country() -> void:
	var state := _state()
	var row := _row(StaffMapDecisionsModel.rows(state, 0), &"declare_hostilities")
	var choice: Dictionary = row["choices"][0]
	choice["id"] = &"declare_hostilities"
	var text := StaffMapDecisionsModel.taken_text(state, 0, choice)
	assert_true(text.begins_with(row["title"]) and text.ends_with(choice["name"]), text)


func _open_map() -> StaffMap:
	var map := StaffMap.new()
	map.auto_build = false
	map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(map)
	assert_true(map.build_now(), "staff map builds")
	map.set_viewer(map.simulation().state.current_player)
	map.toggle_decisions()
	return map


func test_esc_cancels_a_confirmation_then_closes() -> void:
	var map := _open_map()
	var hud := map.decisions_hud()
	map.simulation().state.escalation_level = map.simulation().state.ladder.cap() - 1
	hud.refresh()
	hud.pick(&"escalate")
	assert_true(hud.handle_key(KEY_ENTER))  # to the highest level -> asks first
	assert_true(hud.is_asking())
	assert_true(hud.handle_key(KEY_ESCAPE))
	assert_false(hud.is_asking())
	assert_true(hud.is_open(), "first Esc only cancels")
	assert_true(hud.handle_key(KEY_ESCAPE))
	assert_false(hud.is_open(), "second Esc closes")
	map.free()


func test_number_keys_choose_and_enter_takes() -> void:
	var map := _open_map()
	var state := map.simulation().state
	var level := state.escalation_level
	var hud := map.decisions_hud()
	assert_true(hud.handle_key(KEY_1))
	assert_eq(hud.chosen(), &"escalate")
	hud.handle_key(KEY_ENTER)
	assert_eq(state.escalation_level, level + 1)
	assert_true(map.toast().message() != "", "a message says it")
	map.free()


func test_arrow_keys_change_the_country() -> void:
	var map := _open_map()
	var state := map.simulation().state
	var hud := map.decisions_hud()
	assert_false(hud.handle_key(KEY_LEFT), "nothing chosen: the arrows move the map")
	CountryRules.set_stance(state, &"lithuania", &"neutral", -1, &"test", -1)
	hud.refresh()
	var choices: Array = _row(StaffMapDecisionsModel.rows(state, 0), &"declare_hostilities")["choices"]
	assert_true(choices.size() > 1)
	hud.pick_choice(&"declare_hostilities", choices[0]["country"])
	assert_eq(hud.target_country(), choices[0]["country"])
	hud.handle_key(KEY_RIGHT)
	assert_eq(hud.target_country(), choices[1]["country"])
	hud.page().details(&"declare_hostilities").earlier.pressed.emit()
	assert_eq(hud.target_country(), choices[0]["country"])
	hud.handle_key(KEY_LEFT)
	assert_eq(hud.target_country(), choices[-1]["country"], "wraps round to the last")
	map.free()


func test_open_key_closes_and_is_not_a_pan_key() -> void:
	assert_true(
		StaffMapDecisionsHud.OPEN_KEY not in [KEY_D, KEY_P, KEY_A, KEY_W, KEY_S, KEY_Q, KEY_E]
	)
	var map := _open_map()
	map.decisions_hud().handle_key(StaffMapDecisionsHud.OPEN_KEY)
	assert_false(map.decisions_hud().is_open())
	map.free()


func test_wheel_still_zooms_the_map_while_the_tab_is_open() -> void:
	var map := _open_map()
	var zoom := map.zoom()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = Vector2(640, 360)
	map._unhandled_input(wheel)
	assert_true(map.zoom() != zoom, "the map stays live under the Politics tab")
	map.free()
