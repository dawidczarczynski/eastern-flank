extends TestCase
## Outside support on the staff map (TASK-121 view): the Support tab model (supporters, package
## choices with the real rejection code, the other bloc's requests and free responses), the ghost
## counters of arrivals on the way and the toast texts; plus the support window.


func _state(player := 0) -> OperationalState:
	var state := Operation.build(&"suwalki_gap", 7)
	state.current_player = player
	return state


func _take(state: OperationalState, command: OperationalCommand) -> Array[Dictionary]:
	var sim := OperationalSimulation.new(state)
	var events: Array[Dictionary] = []
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	assert_true(sim.execute(command), command.validate(state))
	return events


func _pack(state: OperationalState, viewer: int, id: StringName) -> Dictionary:
	return StaffMapSupportModel.package(state, viewer, state.get_support(id))


func test_supporters_of_the_viewer_side() -> void:
	var state := _state()
	var nato := StaffMapSupportModel.supporters(state, 0)
	assert_eq(nato.size(), 1)
	assert_eq(nato[0]["id"], &"nato_allies")
	assert_eq(nato[0]["packages"].size(), 2)
	var russia := StaffMapSupportModel.supporters(state, 1)
	assert_eq(russia[0]["id"], &"north_korea")


func test_package_blocked_below_its_level_with_reason() -> void:
	var state := _state(1)
	var pack := _pack(state, 1, &"nk_troops")  # needs level 2, the operation starts at 1
	assert_false(pack["enabled"])
	assert_eq(pack["code"], "level_too_low")
	assert_true(String(pack["reason"]).contains("2"), pack["reason"])
	assert_eq(pack["state"], &"open")


func test_package_enabled_with_cost_and_confirmation() -> void:
	var state := _state()
	var pack := _pack(state, 0, &"allied_reinforcements")
	assert_true(pack["enabled"], pack["code"])
	assert_eq(pack["new_level"], state.escalation_level + 1)
	assert_true(String(pack["confirm"]).contains("Allied reinforcements"), pack["confirm"])
	assert_eq(pack["id"], StaffMapSupportModel.DECISION)
	assert_eq(pack["country"], &"allied_reinforcements")
	assert_true(String(pack["band"]) != "" and String(pack["what"]) != "")


func test_not_your_turn_disables() -> void:
	var state := _state(1)
	assert_eq(_pack(state, 0, &"allied_reinforcements")["code"], "not_your_turn")


func test_requested_package_shows_ghost_and_state() -> void:
	var state := _state()
	_take(state, RequestSupportCommand.new(&"allied_reinforcements"))
	var pack := _pack(state, 0, &"allied_reinforcements")
	assert_eq(pack["state"], &"on_way")
	assert_true(String(pack["state_text"]).contains("4"), pack["state_text"])
	var ghosts := StaffMapSupportModel.ghosts(state, 0)
	assert_eq(ghosts.size(), 2)  # two entry hexes
	assert_false(ghosts[0]["waiting"])
	assert_eq(ghosts[0]["turns"], 4)
	assert_eq(StaffMapSupportModel.ghosts(state, 1).size(), 0)  # not visible to the other side


func test_other_bloc_lists_request_and_free_response() -> void:
	var state := _state()
	_take(state, RequestSupportCommand.new(&"allied_reinforcements"))
	state.current_player = 1
	var found := StaffMapSupportModel.other_bloc(state, 1)
	assert_eq(found.size(), 1)
	assert_eq(found[0]["id"], &"allied_reinforcements")
	var answers: Array = found[0]["responses"]
	assert_eq(answers.size(), 1)
	assert_true(answers[0]["response"])
	assert_eq(answers[0]["cost_kind"], &"free")
	assert_eq(answers[0]["new_level"], state.escalation_level)
	# The open response is not repeated under the supporter.
	assert_eq(StaffMapSupportModel.supporters(state, 1)[0]["packages"].size(), 0)


func test_ghost_text_waiting_and_turns() -> void:
	assert_eq(StaffMapSupportModel.ghost_text(3, false, "Belarus"), "in 3 turns")
	assert_eq(StaffMapSupportModel.ghost_text(1, false, "Belarus"), "next turn")
	assert_eq(StaffMapSupportModel.ghost_text(0, true, "Belarus"), "waiting – Belarus closed")


func _is_requested(e: Dictionary) -> bool:
	return e["type"] == &"support_requested"


func test_toasts_for_the_recipient_only() -> void:
	var state := _state()
	var events := _take(state, RequestSupportCommand.new(&"allied_reinforcements"))
	var requested: Dictionary = events.filter(_is_requested)[0]
	assert_true(StaffMapSupportModel.toast_text(state, 0, requested).contains("4"))
	assert_true(StaffMapSupportModel.toast_text(state, 1, requested).contains("free response"))
	var withdrawn := {
		"type": &"support_withdrawn",
		"package": &"allied_reinforcements",
		"reason": &"level_too_high"
	}
	assert_true(StaffMapSupportModel.toast_text(state, 0, withdrawn).contains("level 3"))
	assert_eq(StaffMapSupportModel.toast_text(state, 1, withdrawn), "")
	var delayed := {
		"type": &"support_delayed", "package": &"allied_reinforcements", "reason": &"no_open_entry"
	}
	assert_true(StaffMapSupportModel.toast_text(state, 0, delayed).contains("waiting"))


func test_decision_command_maps_to_request() -> void:
	var cmd := StaffMapDecisionsModel.command(StaffMapSupportModel.DECISION, &"nk_troops")
	assert_true(cmd is RequestSupportCommand)
	assert_eq(cmd.package_id, &"nk_troops")


func test_the_window_chooses_a_package_and_enter_requests_it() -> void:
	var state := _state()
	var sim := OperationalSimulation.new(state)
	var hud := StaffMapDecisionsHud.new(sim, func() -> int: return 0)
	var wanted := [false]
	hud.support_wanted.connect(func(on: bool) -> void: wanted[0] = on)
	hud.open()
	hud.pick(StaffMapSupportModel.DECISION)
	assert_true(wanted[0], "the map gives the window its place")
	var window := hud.support_window()
	assert_true(window.visible)
	assert_eq(window.package_ids().size(), 2)
	window.package_picked.emit(&"allied_reinforcements")
	assert_eq(hud.choice()["package"], &"allied_reinforcements")
	var pack := _pack(state, 0, &"allied_reinforcements")
	assert_true(window.texts().has(pack["what"]), str(window.texts()))
	var level := state.escalation_level
	hud.confirm()
	assert_eq(state.escalation_level, level + 1)
	assert_eq(_pack(state, 0, &"allied_reinforcements")["state"], &"on_way")
	hud.pick(&"escalate")
	assert_false(window.visible, "another decision closes it")
	window.free()


func test_a_click_on_the_chosen_slot_opens_the_window_again() -> void:
	var map := StaffMap.new()
	map.auto_build = false
	map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(map)
	assert_true(map.build_now())
	map.set_viewer(map.simulation().state.current_player)
	map.toggle_decisions()
	var hud := map.decisions_hud()
	var slot := hud.page().slot(StaffMapSupportModel.DECISION)
	_click(slot)
	var window := hud.support_window()
	assert_true(window.visible, "the first click")
	for close: Callable in [window.close_requested.emit, map.close_docked_windows]:
		close.call()
		assert_false(window.visible)
		_click(slot)
		assert_true(window.visible, "a click on the chosen slot")
	assert_eq(hud.chosen(), StaffMapSupportModel.DECISION)
	map.free()


## What a click does to a slot: Godot reports `toggled(true)` also for the one already chosen (the
## tests run without a tree, so no real mouse event can be sent).
func _click(slot: BaseButton) -> void:
	slot.set_pressed_no_signal(true)
	slot.toggled.emit(true)


func test_the_window_scrolls_when_it_is_too_tall() -> void:
	var state := _state(1)
	var window := StaffMapSupportWindow.new()
	window.room = 120.0
	window.show_state(state, 1, &"nk_troops")
	assert_true(window.content_height() > 120.0)
	assert_eq(window.scroll().custom_minimum_size.y, 120.0)
	window.room = 5000.0
	window.show_state(state, 1, &"nk_troops")
	assert_eq(window.scroll().custom_minimum_size.y, window.content_height())
	window.free()


func test_the_window_says_why_a_package_can_not_be_asked_for() -> void:
	var state := _state(1)
	var window := StaffMapSupportWindow.new()
	window.show_state(state, 1, &"nk_troops")
	assert_true(window.texts().has(_pack(state, 1, &"nk_troops")["reason"]), str(window.texts()))
	window.free()


# --- strike means (TASK-122) ---


func test_means_stock_line_and_package_text() -> void:
	var state := _state(1)
	assert_eq(
		StaffMapSupportModel.means_stock_text(state, 1),
		"Iskander-M 18 · Kinzhal 6 · Kalibr 20 · Kh-101 20 · Geran-2 40"
	)
	var pack := _pack(state, 1, &"iran_drones")
	assert_eq(pack["what"], "Strike means: +8 Geran-2")
	assert_eq(pack["entry"], "")
	assert_eq(pack["delay"], "Arrives 2 turns after the request")
	_take(state, RequestSupportCommand.new(&"iran_drones"))
	pack = _pack(state, 1, &"iran_drones")
	assert_eq(pack["state"], &"on_way")
	assert_eq(pack["state_text"], "in 2 turns")


## Ends turns through the simulation until `kind` of `package` happens; returns that event.
func _run_until(state: OperationalState, kind: StringName, package: StringName) -> Dictionary:
	for i in 30:
		state.pending_battles.clear()
		if kind == &"support_withdrawn":
			state.escalation_caused[1] = 5  # the level itself decays; the record does not
		for e in EndOperationalTurnCommand.new().apply(state):
			if e["type"] == kind and e.get("package") == package:
				return e
	assert_true(
		false,
		(
			"%s happened (turn %d level %d result %s)"
			% [kind, state.turn, state.escalation_level, state.result]
		)
	)
	return {}


func test_means_delivery_toast_and_stock_line() -> void:
	var state := _state(1)
	_take(state, RequestSupportCommand.new(&"iran_drones"))
	var before := StaffMapSupportModel.means_stock_text(state, 1)
	assert_true(before.contains("Geran-2 40"))
	var delivered := _run_until(state, &"support_delivered", &"iran_drones")
	assert_eq(delivered["means"], {&"geran_2": 8})
	assert_eq(
		StaffMapSupportModel.toast_text(state, 1, delivered),
		"Iranian drones has arrived: +8 Geran-2"
	)
	assert_eq(StaffMapSupportModel.toast_text(state, 0, delivered), "")
	# Resupply of the round may add to the 8 delivered.
	var stock := StrikeRules.stock(state, 1, &"geran_2")
	assert_true(stock >= 48)
	assert_true(StaffMapSupportModel.means_stock_text(state, 1).contains("Geran-2 %d" % stock))


func test_withdrawn_package_toast() -> void:
	var state := _state(1)
	_take(state, RequestSupportCommand.new(&"china_components"))
	var withdrawn := _run_until(state, &"support_withdrawn", &"china_components")
	var text := StaffMapSupportModel.toast_text(state, 1, withdrawn)
	assert_true(
		text.contains("Chinese missile components") and text.contains("escalated too much"), text
	)
	assert_eq(StaffMapSupportModel.toast_text(state, 0, withdrawn), "")


func test_the_window_lists_the_weapons_in_stock() -> void:
	var state := _state(1)
	var window := StaffMapSupportWindow.new()
	window.show_state(state, 1, &"")
	assert_true(
		window.texts().any(func(t: String) -> bool: return t.contains("Kh-101 20")),
		str(window.texts())
	)
	state.strike_stock[1].clear()
	window.show_state(state, 1, &"")
	assert_false(window.texts().any(func(t: String) -> bool: return t.begins_with("Your weapons")))
	window.free()


func test_withdrawn_chinese_package_shows_reason() -> void:
	var state := _state(1)
	_take(state, RequestSupportCommand.new(&"china_components"))
	state.escalation_level = 3
	state.get_support(&"china_components").withdrawn = true
	var pack := _pack(state, 1, &"china_components")
	assert_eq(pack["state"], &"withdrawn")
	assert_true(pack["state_text"].contains("Only up to level 2"))
