extends TestCase
## The moving map behind the main menu and the start of the game (TASK-346i).

const Menu := preload("res://src/presentation/ui/main_menu.gd")
const TEMP := "user://test_menu_moving.cfg"


func after_each() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))


func test_the_camera_never_leaves_the_middle_of_the_map() -> void:
	for seconds: float in [0.0, 12.0, 600.0, 3600.0, 86400.0]:
		var camera := MenuMapCamera.new(MenuMapCamera.DESIGN, seconds)
		var away := (camera.target - MenuMapCamera.CENTRE).abs()
		assert_true(away.x <= MenuMapCamera.SWAY.x and away.y <= MenuMapCamera.SWAY.y)
		assert_true(absf(camera.turn - MenuMapCamera.TURN) <= MenuMapCamera.TURN_SWAY)


func test_the_view_is_tilted_and_the_same_on_a_larger_screen() -> void:
	var camera := MenuMapCamera.new(MenuMapCamera.DESIGN, 12.0)
	var near := camera.target + Vector2(0, 300)
	var far := camera.target - Vector2(0, 300)
	assert_true(camera.scale_at(near) > camera.scale_at(far) * 1.3, "far things are smaller")
	assert_true(camera.project(near, 50.0).y < camera.project(near).y, "height goes up")
	var twice := MenuMapCamera.new(MenuMapCamera.DESIGN * 2.0, 12.0)
	assert_true((camera.project(near) * 2.0).distance_to(twice.project(near)) < 0.01)


func test_the_moving_map_is_data_on_the_picture() -> void:
	var data := MenuMapData.shipped()
	var picture := Rect2(Vector2.ZERO, data.picture.get_size())
	assert_eq(data.brigade_names.size(), data.brigade_points.size())
	assert_eq(data.rocket_from.size(), data.rocket_to.size())
	assert_eq(data.rocket_from.size(), data.rocket_delays.size())
	assert_true(data.lanes.size() > data.eastern_lanes and data.eastern_lanes > 0)
	var places := data.brigade_points + data.rocket_from + data.rocket_to
	for lane in data.lanes:
		places += lane
	for place in places:
		assert_true(picture.has_point(data.pixel(place)), str(place))
	var definition := OperationDefinition.find(&"suwalki_gap")
	assert_eq(data.caption, definition.display_name)
	assert_eq(data.caption_date, definition.start_date)


func test_a_rocket_flies_again_after_its_period() -> void:
	assert_eq(MenuLivingMap.rocket_phase(3.0, 3.0, 15.0), 0.0)
	assert_true(MenuLivingMap.rocket_phase(2.9, 3.0, 15.0) > 2.0, "not yet")
	var first := MenuLivingMap.rocket_phase(4.0, 3.0, 15.0)
	assert_true(absf(MenuLivingMap.rocket_phase(19.0, 3.0, 15.0) - first) < 0.001)


func test_the_logo_goes_from_the_splash_screen_to_the_menu() -> void:
	var target := Rect2(68, 350, 330, 98)
	var view := Vector2(1280, 720)
	var first := MenuIntro.logo_place(0.0, view, target)
	assert_true(first.position.distance_to(Vector2(340, 407.0 * 2.0 / 3.0)) < 1.0)
	assert_true(absf(first.size.x - 600.0) < 0.5)
	assert_eq(MenuIntro.logo_place(1.0, view, target), target)


func test_the_start_ends_by_itself_and_shows_the_menu() -> void:
	var menu := Control.new()
	var logo := Control.new()
	var intro := MenuIntro.new(menu, logo)
	var ended := [0]
	intro.finished.connect(func() -> void: ended[0] += 1)
	assert_eq(menu.modulate.a, 0.0)
	assert_eq(logo.self_modulate.a, 0.0, "one logo, not two")
	intro.show_moment(1.0)
	assert_eq(ended[0], 0)
	intro.show_moment(MenuIntro.TIME)
	assert_eq(ended[0], 1)
	assert_eq(menu.modulate.a, 1.0)
	assert_eq(logo.self_modulate.a, 1.0)
	menu.free()
	logo.free()


func test_the_setting_stops_the_map_and_is_kept() -> void:
	var menu: Control = Menu.new()
	menu.settings_path = TEMP
	menu._ready()
	var living: MenuLivingMap = menu._backdrop.living
	assert_true(living.moving, "on by default")
	var settings: MenuSettingsPage = menu.page_of("settings")
	assert_eq(settings.chosen("moving"), true)
	settings.choice("moving", false).pressed.emit()
	assert_false(living.moving)
	assert_false(GameSettings.load_moving_background(TEMP))
	menu.free()


func test_the_menu_is_large_alone_and_small_beside_a_page() -> void:
	var menu: Control = Menu.new()
	menu.settings_path = TEMP
	menu._ready()
	var entry: MenuEntry = menu.entry("units")
	assert_eq(entry.custom_minimum_size.y, MenuEntry.LARGE_HEIGHT)
	menu.show_page("settings")
	assert_eq(entry.custom_minimum_size.y, MenuEntry.HEIGHT)
	assert_false(menu._backdrop.shows_map())
	menu.show_page("campaign")
	assert_true(menu._backdrop.shows_map())
	menu.show_page("")
	assert_eq(entry.custom_minimum_size.y, MenuEntry.LARGE_HEIGHT)
	menu.free()
