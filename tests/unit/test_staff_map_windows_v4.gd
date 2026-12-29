extends TestCase
## The windows, cards and messages of the operational map in the HUD v4 look (TASK-346j, step 2,
## docs/design/hud_v4/map_windows.html): glass panels at one place, one at a time, plain words.

static var _map: StaffMap


func before_all() -> void:
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	_map.hud_v4 = true
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")
	_map.simulation().state.current_player = 0
	_map.set_viewer(0)


func after_all() -> void:
	_map.free()
	_map = null
	StaffMapInsets.use(false)


func before_each() -> void:
	_map.close_docked_windows()
	_map.cancel_exit()
	_map.select_formation(&"")


func _open_windows() -> Array[Control]:
	var open: Array[Control] = []
	for window: Control in [
		_map.options_window(),
		_map.menu_window(),
		_map.turn_report(),
		_map.levels_window(),
		_map.country_card()
	]:
		if window.visible:
			open.append(window)
	return open


func test_every_part_is_a_glass_panel() -> void:
	for panel: FramedPanel in [
		_map.options_window(),
		_map.menu_window(),
		_map.exit_confirm(),
		_map.turn_report(),
		_map.levels_window(),
		_map.country_card(),
		_map.installation_card(),
		_map.toast(),
		_map.join_notice()
	]:
		assert_true(panel.glass, panel.name)


func test_one_window_at_a_time_at_the_same_place() -> void:
	var corner := StaffMapWindow.GLASS_CORNER * HudSize.factor()
	for open: Callable in [
		_map.toggle_options,
		_map.toggle_report,
		_map.toggle_ladder,
		_map.open_country_card.bind(&"belarus"),
		_map.toggle_menu,
		_map.toggle_report,
		_map.open_country_card.bind(&"poland"),
		_map.toggle_ladder,
		_map.toggle_options
	]:
		open.call()
		var windows := _open_windows()
		assert_eq(windows.size(), 1, str(open))
		if windows.size() == 1:
			assert_eq(windows[0].position, corner, windows[0].name)


func test_map_options_switch_their_layer() -> void:
	var window := _map.options_window()
	assert_eq(window.ids().size(), 8)
	var row := window.option(StaffMap.ACTION_GRID) as HudRowButton
	var before := _map.view().grid_visible()
	row.pressed.emit()
	assert_eq(_map.view().grid_visible(), not before)
	assert_eq(row.state_text(), tr("MAP_OPTION_OFF") if before else tr("MAP_OPTION_ON"))
	row.pressed.emit()


func test_levels_name_the_current_one() -> void:
	_map.toggle_ladder()
	var state := _map.simulation().state
	assert_eq(_map.levels_window().row_count(), state.ladder.levels.size())
	assert_eq(_map.levels_window().current_row(), state.escalation_level)
	_map.toggle_ladder()
	assert_false(_map.levels_window().is_open(), "a second click closes them")


func test_country_card_colours_the_side_not_the_viewer() -> void:
	var state := _map.simulation().state
	for viewer in 2:
		var card := StaffMapCountryCard.new(true)
		card.show_info(StaffMapCountryCard.info(state, viewer, &"poland"), null)
		assert_eq(card.title_ink, HudColors.NATO)
		card.show_info(StaffMapCountryCard.info(state, viewer, &"russia"), null)
		assert_eq(card.title_ink, HudColors.RUSSIA)
		card.free()


func test_exit_question_has_one_main_button() -> void:
	for unsaved: bool in [true, false]:
		var ask := _map.exit_confirm()
		ask.present(unsaved, Vector2(1440, 900))
		assert_eq(ask.save_and_exit_button().visible, unsaved)
		var leave := ask.exit_button() as HudButton
		assert_eq(leave.kind == HudButton.Kind.MAIN, not unsaved)
	assert_true(_map.cancel_exit())


func test_messages_stand_under_the_time_line_and_not_on_each_other() -> void:
	_map.join_notice().present("Belarus joins Russia", [], HudColors.RUSSIA)
	_map.toast().show_message("This country is closed to your forces")
	_map.toast().shown.emit()
	var first := Rect2(_map.join_notice().position, _map.join_notice().size)
	var second := Rect2(_map.toast().position, _map.toast().size)
	assert_true(first.position.y >= HudSize.px(HudTimeLine.BOX.y), "under the time line")
	assert_false(first.intersects(second))
	_map.join_notice().advance(100.0)
	_map.toast().advance(100.0)


func test_enemy_move_tints_the_edges_own_move_does_not() -> void:
	var notice := _map.move_notice()
	_map.call(&"_on_turn_started", {"player": 1 if _map.ai_side == 1 else 0})
	assert_eq(notice.has_edges(), _map.ai_side == 1)
	assert_true(notice.words() != "")
	assert_false(_map.turn_banner().visible, "no banner over the map")
	notice.advance(HudMoveNotice.SECONDS)
	assert_false(notice.visible)


func test_facts_of_a_formation_give_way_to_a_window() -> void:
	_map.open_info(&"pl_tank_2")
	_map.debug_sync()
	var facts := _map.hud().get(&"_info") as Control
	assert_true(facts.visible)
	_map.toggle_options()
	_map.debug_sync()
	assert_false(facts.visible)
	_map.toggle_options()
	_map.debug_sync()
	assert_true(facts.visible)
	_map.close_info()


func _arc(on_hex := Vector2i.MAX) -> StaffMapOrderArc:
	var formation := _map.simulation().state.get_formation(&"pl_tank_2")
	_map.select_formation(formation.id)
	_map.open_order_ring(on_hex if on_hex != Vector2i.MAX else formation.coord + Vector2i(-1, 0))
	return _map.order_ring().ring() as StaffMapOrderArc


func test_orders_stand_in_an_arc_with_words() -> void:
	var arc := _arc()
	assert_true(arc != null)
	assert_true(_map.order_ring().is_open())
	assert_false(_map.order_ring().card().visible, "no card")
	assert_eq(arc.label_of(1), tr("POSTURE_ADVANCE"))
	assert_true(arc.shown().has(StaffMapOrderRingModel.SLOT_CANCEL), "said even without an order")
	var middle := arc.size * 0.5
	var rects: Array[Rect2] = []
	for slot in arc.shown():
		var usable: bool = not arc.slots[slot]["empty"]
		var at: Vector2 = arc.circle_at(slot) + middle
		assert_eq(arc.call(&"_usable_slot_at", at), slot if usable else -1)
		var rect: Rect2 = arc.call(&"_slot_rect", slot)
		for other in rects:
			assert_false(rect.intersects(other), "slot %d" % slot)
		rects.append(rect)
	assert_false(arc._has_point(middle), "the map keeps the clicks between the circles")
	_map.order_ring().close()


func test_arc_turns_to_the_left_at_the_right_edge() -> void:
	var arc := _arc()
	var clear := Rect2(0, 80, 1000, 700)
	arc.place(Vector2(500, 400), clear)
	assert_true(arc.circle_at(1).x > 0.0)
	arc.place(Vector2(980, 90), clear)
	assert_true(arc.circle_at(1).x < 0.0)
	assert_true(arc.position.y >= clear.position.y, "kept on the screen")
	_map.order_ring().close()


func test_border_question_is_answered_with_its_buttons() -> void:
	var prompt := _map.border_prompt()
	var formation := _map.simulation().state.get_formation(&"pl_tank_2")
	var warnings: Array[Dictionary] = [{"text": "Enters Russia: escalation +1", "chip": "+1"}]
	prompt.ask(formation.id, formation.coord + Vector2i(1, 0), &"march", warnings)
	assert_true(prompt.is_open())
	(prompt.find_child("Drop", true, false) as Button).pressed.emit()
	assert_false(prompt.is_open())
	assert_eq(formation.order, null)


func test_report_words_wrap_inside_the_window() -> void:
	var report := StaffMapTurnReport.new(true)
	var entries: Array[Dictionary] = [
		{
			"id": &"pl_tank_2",
			"kind": StaffMapTurnMarks.INTERRUPTED,
			"reason": &"retreated",
			"at": Vector2i(3, 3),
			"country": &""
		}
	]
	report.place_namer = func(_hex: Vector2i) -> String: return "Suwałki, 5 km east"
	report.show_report(_map.simulation().state, entries)
	assert_eq(report.entry_count(), 1)
	assert_true(report.row_text(0).contains("Suwałki, 5 km east"))
	assert_true(
		report.get_combined_minimum_size().x <= HudSize.px(StaffMapTurnReport.GLASS_WIDTH) + 1.0
	)
	report.free()


func test_goals_have_words_without_a_plate() -> void:
	var rows := StaffMapObjectivesModel.rows(_map.simulation().state, 0)
	var words := ""
	for row in rows:
		if row["tier"] == StaffMapObjectivesModel.MAIN:
			words = row["words"]
	assert_true(words.contains("+"), words)
	assert_false(words.contains("▪"))


func test_words_of_the_main_goal_keep_clear_of_symbols() -> void:
	var layer := _map.objectives_layer()
	var main := -1
	for i in layer.rows().size():
		if layer.rows()[i]["tier"] == StaffMapObjectivesModel.MAIN:
			main = i
	var place := func(c: Vector2i) -> Vector2: return _map.hex_screen_position(c)
	layer.plan([place], [[]])
	var free := layer.hit_rect(main)
	layer.plan([place], [[free]])
	assert_false(layer.hit_rect(main).intersects(free))
	layer.plan([place], [[]])


func test_a_refusal_is_amber_other_messages_are_ice() -> void:
	var palette := load(StaffMapPalette.PATH_V4) as StaffMapPalette
	assert_eq(_map.call(&"_message_ink", palette.ui_alert), HudColors.WARN_TEXT)
	assert_eq(_map.call(&"_message_ink", palette.ui_amber), HudColors.ICE)


func test_old_look_keeps_its_windows() -> void:
	assert_false(StaffMapOptionsWindow.new().glass)
	assert_false(StaffMapMenuWindow.new().glass)
	assert_false(Toast.new().glass)
	assert_false(StaffMapTurnReport.new().glass)
	assert_false(StaffMapInstallationCard.new().glass)
