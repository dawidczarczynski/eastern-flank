# gdlint: disable=max-public-methods
extends TestCase
## The journal and the Strikes and Politics tabs of the ribbon (TASK-174a, 346h, 346k): one of the
## three at a time, keys, Esc / X, selection, one window at the left. Reads the shipped operation.

const Fixtures := preload("res://tests/fixtures.gd")

static var _map: StaffMap
static var _previous_locale: String


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")
	Fixtures.add_generic_strike_means(_map.simulation().state)


func after_all() -> void:
	_map.free()
	_map = null
	TranslationServer.set_locale(_previous_locale)


func before_each() -> void:
	var state := _map.simulation().state
	_map.viewer_player = 0
	state.current_player = 0
	state.escalation_level = 1
	state.strikes_left = 2
	state.stand_down_until = [-1, -1]
	state.pending_battles.clear()
	_map.close_journal()
	_map.close_info()
	_map.select_formation(&"")
	_map.strike_hud().close()
	_map.decisions_hud().close()


func _journal_open() -> bool:
	return _map.journal_window().is_open()


func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_map._unhandled_input(event)


func test_s_opens_the_strikes_in_the_ribbon_and_s_again_closes() -> void:
	_press(KEY_S)
	assert_true(_map.strike_hud().is_open())
	assert_true(_map.strike_hud().page().is_shown())
	_press(KEY_S)
	assert_false(_map.strike_hud().is_open())
	assert_false(_map.strike_hud().page().is_shown())


func test_j_leaves_the_strike_mode_and_s_the_journal() -> void:
	_press(KEY_S)
	_press(KEY_J)
	assert_true(_journal_open())
	assert_false(_map.strike_hud().is_open(), "never two sections")
	assert_true(_map.journal_window().visible)
	_press(KEY_S)
	assert_false(_journal_open())
	assert_true(_map.strike_hud().is_open(), "the opposite switch re-enters strike mode")
	assert_false(_map.journal_window().visible)


func test_j_twice_closes_and_the_bar_lights_follow() -> void:
	var bar := _map.action_bar()
	_press(KEY_J)
	assert_true(bar.button(StaffMap.ACTION_JOURNAL).button_pressed)
	assert_false(bar.button(StaffMap.ACTION_STRIKE).button_pressed)
	_press(KEY_J)
	assert_false(_journal_open())
	assert_false(bar.button(StaffMap.ACTION_JOURNAL).button_pressed)


func test_esc_and_x_close_the_journal() -> void:
	_press(KEY_J)
	_press(KEY_ESCAPE)
	assert_false(_journal_open(), "Esc")
	_press(KEY_J)
	_map.journal_window().close_button().pressed.emit()
	assert_false(_journal_open(), "X on the journal")
	_press(KEY_S)
	_press(KEY_ESCAPE)
	assert_false(_map.strike_hud().is_open(), "Esc leaves the strike mode")


func test_a_click_on_the_bare_map_leaves_the_journal_open() -> void:
	_press(KEY_J)
	_map.close_docked_windows()
	assert_true(_journal_open())
	assert_true(_map.journal_window().visible)


func test_selecting_a_unit_closes_the_journal_and_it_stays_closed() -> void:
	_press(KEY_J)
	var own := _map.simulation().state.formations[0]
	_map.select_formation(own.id)
	assert_false(_journal_open())
	assert_false(_map.journal_window().visible)
	_map.select_formation(&"")
	assert_false(_journal_open(), "deselecting does not reopen")
	_press(KEY_J)
	assert_true(_journal_open(), "J opens it again")


func test_info_closes_the_journal() -> void:
	_press(KEY_J)
	_map.open_info(_map.simulation().state.formations[0].id)
	assert_false(_journal_open())
	assert_true(_map.hud().info_id() != &"", "its facts are in the ribbon")


func test_a_selection_keeps_the_strike_mode() -> void:
	_press(KEY_S)
	_map.select_formation(_map.simulation().state.formations[0].id)
	assert_true(_map.strike_hud().is_open())


func test_the_journal_shares_the_place_at_the_left() -> void:
	_map.open_objectives()
	_press(KEY_J)
	assert_false(_map.objectives_window().visible, "one window at a time")
	assert_eq(_map.journal_window().position, StaffMapWindow.GLASS_CORNER)
	_press(KEY_O)
	assert_true(_map.objectives_window().visible)
	assert_false(_journal_open())
	_press(KEY_O)
	_press(KEY_J)
	_map.toggle_options()
	assert_false(_journal_open())
	_map.close_options()


func test_a_chosen_journal_line_keeps_its_ring_until_the_journal_closes() -> void:
	var entry := OperationalJournal.Entry.new()
	entry.turn = 1
	entry.category = &"move"
	entry.kind = &"order_completed"
	entry.coord = _map.simulation().state.formations[0].coord
	entry.has_coord = true
	_map.simulation().state.journal.entries.append(entry)
	_press(KEY_J)
	_map.journal_window().click_row(0)
	_map.call(&"_tick_journal")
	assert_eq(_map.place_ring().hexes(), [entry.coord] as Array[Vector2i])
	assert_true(_map.journal_window().row(0).lit)
	_press(KEY_J)
	_map.call(&"_tick_journal")
	assert_false(_map.place_ring().visible)
	_map.simulation().state.journal.entries.erase(entry)


# --- Politics (TASK-174b, in the ribbon since TASK-346h) ---


func test_h_opens_politics_and_h_again_closes() -> void:
	_press(KEY_H)
	assert_true(_map.decisions_hud().is_open())
	assert_true(_map.decisions_hud().page().is_shown())
	_press(KEY_H)
	assert_false(_map.decisions_hud().is_open())
	assert_false(_map.decisions_hud().page().is_shown())


func test_s_and_j_switch_from_politics_and_p_opens_nothing() -> void:
	_press(KEY_H)
	_press(KEY_J)
	assert_true(_journal_open())
	assert_false(_map.decisions_hud().is_open())
	_press(KEY_H)
	assert_false(_journal_open())
	_press(KEY_S)
	assert_true(_map.strike_hud().is_open())
	assert_false(_map.decisions_hud().is_open())
	_press(KEY_H)
	assert_false(_map.strike_hud().is_open())
	_press(KEY_ESCAPE)
	assert_false(_map.decisions_hud().is_open(), "Esc")
	var tint := _map.politics_hud().tint_enabled()
	_press(KEY_P)
	assert_false(_journal_open(), "P is only the tint toggle")
	assert_eq(_map.politics_hud().tint_enabled(), not tint)
	_press(KEY_P)


func test_selecting_a_unit_closes_politics() -> void:
	_press(KEY_H)
	_map.select_formation(_map.simulation().state.formations[0].id)
	assert_false(_map.decisions_hud().is_open())
	_map.select_formation(&"")


func test_the_support_window_shares_the_place_at_the_left() -> void:
	_press(KEY_H)
	_map.decisions_hud().pick(StaffMapSupportModel.DECISION)
	var window := _map.decisions_hud().support_window()
	assert_true(window.visible)
	assert_eq(window.position, StaffMapWindow.GLASS_CORNER)
	_map.toggle_options()
	assert_false(window.visible, "one window at a time")
	_map.close_options()
	_map.decisions_hud().pick(StaffMapSupportModel.DECISION)
	_press(KEY_H)
	assert_false(window.visible, "gone with the tab")


func test_the_other_side_gets_its_own_goals_without_the_old_ring() -> void:
	_map.open_objectives()
	_map.objectives_window().activate_row(0)
	assert_true(_map.place_ring().is_active())
	_map.set_viewer(1)
	assert_eq(_map.objectives_window().selected_row(), -1)
	assert_false(_map.place_ring().is_active())
	_map.objectives_window().activate_row(1)
	var wanted: Array[Vector2i] = []
	wanted.assign(StaffMapObjectivesModel.rows(_map.simulation().state, 1)[1]["hexes"])
	assert_eq(_map.place_ring().hexes(), wanted, "the ring of the new side's goal")
	_map.set_viewer(0)
	_map.close_objectives()
