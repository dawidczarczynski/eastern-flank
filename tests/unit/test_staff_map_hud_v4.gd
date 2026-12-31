# gdlint: disable=max-public-methods
extends TestCase
## The operational map in the HUD v4 look (TASK-346g): the ribbon and time line follow the map,
## every function of the old bars is reachable, symbols and names never cover each other.

static var _map: StaffMap


func before_all() -> void:
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")
	_map.simulation().state.current_player = 0
	_map.set_viewer(0)


func after_all() -> void:
	_map.free()
	_map = null
	StaffMapInsets.use(false)


func before_each() -> void:
	_map.set_viewer(0)
	_map.select_formation(&"")


func _slot(id: StringName) -> StaffMapForceSlot:
	for slot in _map.hud().ribbon.slots():
		if (slot as StaffMapForceSlot).formation_id == id:
			return slot as StaffMapForceSlot
	return null


func test_ribbon_holds_every_own_formation() -> void:
	var own := 0
	for formation in _map.simulation().state.formations:
		if formation.owner_id == 0:
			own += 1
			assert_true(_slot(formation.id) != null, "%s has a slot" % formation.id)
	assert_eq(_map.hud().ribbon.slots().size(), own)


func test_the_old_bars_are_hidden() -> void:
	assert_false(_map.action_bar().is_visible_in_tree(), "bottom bar")
	assert_false(_map.turn_bar().is_visible_in_tree(), "turn bar")


func test_slot_and_map_select_the_same_formation() -> void:
	_map.select_formation(&"pl_mech_3")
	_map.debug_sync()
	assert_true(_slot(&"pl_mech_3").button_pressed, "the slot follows the map")
	_slot(&"pl_tank_2").button_pressed = true
	assert_eq(_map.selected_formation(), &"pl_tank_2", "the map follows the slot")
	_map.debug_sync()
	assert_false(_slot(&"pl_mech_3").button_pressed)


func test_an_enemy_selection_leaves_no_slot_chosen() -> void:
	_map.select_formation(&"pl_mech_3")
	_map.select_formation(&"ru_tank_1")
	_map.debug_sync()
	for slot in _map.hud().ribbon.slots():
		assert_false(slot.button_pressed)


func test_order_shows_when_it_arrives_and_can_be_cancelled() -> void:
	_map.select_formation(&"pl_mech_3")
	var formation := _map.simulation().state.get_formation(&"pl_mech_3")
	assert_true(_map.issue_order(formation.coord + Vector2i(-2, 0), &"march"), "order")
	_map.select_formation(&"pl_mech_3")
	_map.debug_sync()
	var details := _map.hud().details_of(&"pl_mech_3")
	assert_true(details.cancel.visible, "Cancel order is there")
	assert_true(details.note.text.contains(":"), "arrival time: %s" % details.note.text)
	details.cancel.pressed.emit()
	assert_true(formation.order == null, "cancelled")


func test_symbols_never_cover_each_other_and_stay_clickable() -> void:
	var limits := _map.zoom_limits()
	var middle := _map.view().world_bounds().get_center() / StaffMapView.UNIT
	for share: float in [0.0, 0.3, 0.7]:
		_map.debug_focus(middle, lerpf(limits.x, limits.y, share))
		var counters := _map.counters()
		var seen: Array[Rect2] = []
		for id in counters.shown_ids():
			var symbol := counters.counter(id) as StaffMapSymbol
			var rect := symbol.frame_rect()
			rect.position += symbol.position
			assert_eq(counters.counter_at(rect.get_center()), id, "a click finds %s" % id)
			for other in seen:
				assert_false(other.grow(-1.0).intersects(rect.grow(-1.0)), "%s is free" % id)
			seen.append(rect)


func test_installations_do_not_cover_symbols() -> void:
	var limits := _map.zoom_limits()
	_map.debug_focus(_map.view().world_bounds().get_center() / StaffMapView.UNIT, limits.x)
	for id in _map.counters().shown_ids():
		var symbol := _map.counters().counter(id) as StaffMapSymbol
		var rect := symbol.frame_rect()
		rect.position += symbol.position
		for mark in _map.installations().screen_rects():
			assert_false(mark.grow(-2.0).intersects(rect.grow(-2.0)), "%s under a marker" % id)


func test_symbol_shapes_and_colours_do_not_depend_on_the_viewer() -> void:
	for viewer in [0, 1]:
		_map.set_viewer(viewer)
		var nato := StaffMapFormations.side_colour(_palette(), 0)
		assert_true(nato.b > nato.r, "NATO stays blue")
		var russia := StaffMapFormations.side_colour(_palette(), 1)
		assert_true(russia.r > russia.b, "Russia stays red")
		for slot in _map.hud().ribbon.slots():
			var owner := _map.simulation().state.get_formation(
				(slot as StaffMapForceSlot).formation_id
			)
			assert_eq(owner.owner_id, viewer, "the ribbon shows the viewer's forces")


func _palette() -> StaffMapPalette:
	return load(StaffMapPalette.PATH_V4)


func test_tabs_and_buttons_open_the_old_windows() -> void:
	_map.hud().opened.emit(StaffMapHudV4.TABS.keys()[2])
	assert_true(_map.decisions_hud().is_open(), "Politics")
	_map.hud().opened.emit(StaffMapHudV4.TABS.keys()[0])
	assert_false(_map.decisions_hud().is_open(), "Forces closes it")
	_map.hud().opened.emit(StaffMapHudV4.BUTTONS.keys()[0])
	assert_true(_map.options_window().is_open(), "Map")
	_map.hud().opened.emit(StaffMapHudV4.BUTTONS.keys()[0])
	assert_false(_map.options_window().is_open())


func test_info_of_an_enemy_hides_its_numbers() -> void:
	assert_true(_map.open_info(&"ru_tank_1"))
	assert_eq(_map.hud().info_id(), &"ru_tank_1")
	for label in _map.hud().find_children("*", "HudLabel", true, false):
		assert_false(String(label.get(&"text")).contains(tr("Readiness %d %%").left(6)))


func test_times_stand_on_the_drawn_route() -> void:
	var line := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	assert_eq(StaffMapRoutePreview.nearest_on(line, Vector2(4, 3)), Vector2(4, 0))
	assert_eq(StaffMapRoutePreview.nearest_on(line, Vector2(12, 5)), Vector2(10, 5))


func test_reach_caption_gives_way_to_a_symbol() -> void:
	var notes := StaffMapNotes.new()
	notes.set_reach(Vector3(100, 0, 100))
	var project := func(at: Vector3) -> Vector2: return Vector2(at.x, at.z)
	var screen := Rect2(0, 0, 800, 600)
	notes.layout(project, Vector2.INF, screen, [] as Array[Rect2])
	assert_eq(notes.covered_rects().size(), 1, "the caption is there")
	notes.layout(project, Vector2.INF, screen, [Rect2(90, 100, 20, 20)] as Array[Rect2])
	assert_eq(notes.covered_rects().size(), 0, "hidden under a symbol")
	notes.free()


func test_names_follow_the_language() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("pl")
	_map.refresh_texts()
	var symbol := _map.counters().counter(&"pl_tank_2") as StaffMapSymbol
	assert_eq(symbol.title, "Czołgi 2/18")
	TranslationServer.set_locale("en")
	_map.refresh_texts()
	assert_eq(symbol.title, "Tanks 2/18")
	TranslationServer.set_locale(before)
	_map.refresh_texts()


func test_spread_keeps_clear_of_other_marks() -> void:
	var points := PackedVector2Array([Vector2(100, 100), Vector2(100, 100)])
	var mark: Array[Rect2] = [Rect2(60, 50, 60, 40)]
	var heads := StaffMapSymbolSpread.heads(points, 1.0, mark)
	assert_true(heads[0] != heads[1], "two on one place stand apart")
	for i in 2:
		var cell := Rect2(
			points[i] + heads[i] - StaffMapSymbolSpread.CELL * 0.5, StaffMapSymbolSpread.CELL
		)
		assert_false(cell.intersects(mark[0]), "clear of the mark")


func test_new_look_is_the_default() -> void:
	var map := StaffMap.new()
	assert_true(map.hud_v4)
	map.free()


func test_clicks_on_a_symbol_select_disarm_and_open_the_orders() -> void:
	var state := _map.simulation().state
	var own: Array[StringName] = []
	var enemy: StringName = &""
	for id in _map.counters().shown_ids():
		if state.get_formation(id).owner_id == 0:
			own.append(id)
		elif enemy == &"":
			enemy = id
	var place := _frame_centre(own[0])
	_map.click_at(place)
	assert_eq(_map.selected_formation(), own[0], "a click selects")
	_map.click_at(_frame_centre(own[0]))
	assert_eq(_map.selected_formation(), &"", "a second click lets go")
	assert_true(_map.right_click_at(_frame_centre(own[0])), "orders of the own formation")
	assert_true(_map.order_ring().is_open())
	_map.order_ring().close()
	_map.select_formation(own[0])
	assert_true(_map.right_click_at(_frame_centre(enemy)), "orders against the enemy")
	assert_eq(_map.order_ring().hex(), state.get_formation(enemy).coord)
	_map.order_ring().close()


func _frame_centre(id: StringName) -> Vector2:
	var symbol := _map.counters().counter(id) as StaffMapSymbol
	return symbol.position + symbol.frame_rect().get_center()


func test_end_turn_button_ends_the_turn() -> void:
	var state := _map.simulation().state
	var turn := state.current_player
	_map.debug_sync()
	assert_false(_map.hud().end_turn.disabled, "free to end")
	_map.hud().end_turn_pressed.emit()
	assert_true(_map.simulation().state.current_player != turn or _map.is_sliding(), "turn over")


func test_war_level_lights_every_box_up_to_the_current_one() -> void:
	var state := _map.simulation().state
	var model := StaffMapTimeLineModel.build(state, 0)
	assert_eq(model["war_levels"], state.ladder.top() + 1, "a box for each level, also the lowest")
	assert_eq(model["war_level"], state.escalation_level + 1)


func test_badges_stand_on_their_place_or_beside_what_is_there() -> void:
	var alone := StaffMapSymbolSpread.badges(PackedVector2Array([Vector2(50, 50)]), 1.0)
	assert_eq(alone[0], Vector2.ZERO, "alone: on its place")
	var same := PackedVector2Array([Vector2(50, 50), Vector2(52, 50), Vector2(50, 51)])
	var goal: Array[Rect2] = [Rect2(31, 31, 38, 38)]
	var shifts := StaffMapSymbolSpread.badges(same, 1.0, goal)
	var seen: Array[Rect2] = goal.duplicate()
	for i in same.size():
		var rect := StaffMapSymbolSpread.badge_rect(same[i] + shifts[i], 1.0).grow(-1.0)
		for other in seen:
			assert_false(other.intersects(rect), "badge %d is free" % i)
		seen.append(rect)


func test_every_installation_can_be_clicked() -> void:
	var limits := _map.zoom_limits()
	var middle := _map.view().world_bounds().get_center() / StaffMapView.UNIT
	for share: float in [0.0, 0.4]:
		_map.debug_focus(middle, lerpf(limits.x, limits.y, share))
		for installation in _map.simulation().state.installations:
			var marker := _map.installations().marker(installation.id)
			if marker.visible:
				assert_eq(_map.installations().marker_at(marker.position), installation.id)


## Playtest TASK-349: symbols, badges and names jumped while the map was dragged.
func test_dragging_the_map_moves_nothing_against_it() -> void:
	var limits := _map.zoom_limits()
	var middle := _map.view().world_bounds().get_center() / StaffMapView.UNIT
	_map.debug_focus(middle, lerpf(limits.x, limits.y, 0.2))
	var before := _leans()
	var chosen := _map.place_names().rebuild_count
	for step in 12:
		_map.debug_focus(middle + Vector2(step * 1.3, step * 0.9), _map.zoom())
		assert_eq(_leans(), before, "step %d" % step)
	assert_eq(_map.place_names().rebuild_count, chosen)


## In play a turning wheel moves nothing either; the new plan comes once it rests.
func test_a_new_plan_waits_until_the_zoom_rests() -> void:
	var limits := _map.zoom_limits()
	var middle := _map.view().world_bounds().get_center() / StaffMapView.UNIT
	_map.debug_focus(middle, limits.x)
	var names := _map.place_names()
	var chosen := names.rebuild_count
	_map.call(&"_ease_layout", 0.016)
	_map.call(&"_set_zoom", limits.x * 2.0)
	_map.call(&"_ease_layout", 0.016)
	assert_eq(names.rebuild_count, chosen, "the wheel may still turn")
	for i in 20:
		_map.call(&"_ease_layout", 0.016)
	assert_eq(names.rebuild_count, chosen + 1, "at rest")


## How each symbol and badge stands from its place, and the side of its name.
func _leans() -> Dictionary:
	var out := {}
	for id in _map.counters().shown_ids():
		var symbol := _map.counters().counter(id) as StaffMapSymbol
		out[id] = [symbol.head, symbol.title_side]
	for installation in _map.simulation().state.installations:
		out[installation.id] = _map.installations().shift_of(installation.id)
	return out


func test_badge_shape_says_whose_it_is() -> void:
	for viewer in [1, 0]:
		_map.set_viewer(viewer)
		for installation in _map.simulation().state.installations:
			var marker := _map.installations().marker(installation.id)
			assert_eq(marker.own, installation.owner == viewer)


func test_missiles_end_at_the_badge() -> void:
	for installation in _map.simulation().state.installations:
		var shift := _map.installations().shift_at(installation.coord)
		assert_eq(shift, _map.installations().shift_of(installation.id))
