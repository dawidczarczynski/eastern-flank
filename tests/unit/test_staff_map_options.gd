extends TestCase
## The map options of the staff map: the Map button opens a window with the layer toggles.

static var _map: StaffMap


func before_all() -> void:
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")


func after_all() -> void:
	_map.free()
	_map = null


func test_map_toggles_live_in_the_options_window() -> void:
	var window := _map.options_window()
	assert_false(window.visible)
	_map.toggle_options()
	assert_true(window.visible)
	assert_eq(
		window.ids().size(),
		8,
		"grid, names, borders, politics, view, air defence cover, control, objectives"
	)
	var before := _map.view().grid_visible()
	window.option(StaffMap.ACTION_GRID).pressed.emit()
	assert_eq(_map.view().grid_visible(), not before)
	window.option(StaffMap.ACTION_GRID).pressed.emit()
	assert_true(window.close())


func _button_lit() -> bool:
	_map.debug_sync()
	return ((_map.hud().get(&"_buttons") as Dictionary)[&"map"] as HudButton).button_pressed


func _press_on_map() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(700, 500)
	_map.call(&"_on_mouse_button", event)


func test_options_window_lights_its_button() -> void:
	_map.toggle_options()
	assert_true(_button_lit(), "button lit")
	_map.toggle_options()
	assert_false(_map.options_window().is_open())
	assert_false(_button_lit(), "button dim")


func test_x_closes_the_options_window() -> void:
	_map.toggle_options()
	_map.options_window().close_button().pressed.emit()
	assert_false(_map.options_window().is_open())
	assert_false(_button_lit())


func test_click_on_the_map_closes_every_docked_window() -> void:
	_map.toggle_options()
	_press_on_map()
	assert_false(_map.options_window().is_open(), "options close on a map click")
	_map.open_country_card(_map.simulation().state.countries[0].id)
	assert_true(_map.country_card().visible)
	_press_on_map()
	assert_false(_map.country_card().visible, "the country card closes on a map click")


func test_one_docked_window_at_a_time_on_the_left() -> void:
	_map.open_country_card(_map.simulation().state.countries[0].id)
	_map.toggle_options()
	assert_true(_map.options_window().is_open())
	assert_false(_map.country_card().visible, "options take the card's place")
	_map.open_country_card(_map.simulation().state.countries[0].id)
	assert_false(_map.options_window().is_open(), "the card takes the options' place")
	assert_false(_button_lit())
	_map.country_card().hide()


func test_facts_open_and_close_without_touching_the_selection() -> void:
	var own := _map.simulation().state.formations[0]
	_map.select_formation(own.id)
	assert_eq(_map.hud().info_id(), &"")
	_map.open_info(own.id)
	assert_eq(_map.hud().info_id(), own.id)
	assert_true(_map.close_info())
	assert_eq(_map.selected_formation(), own.id, "the selection stays")
	_map.select_formation(&"")
