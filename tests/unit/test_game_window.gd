extends TestCase
## Full screen or a window: the stored choice, its row on the Settings page and the window mode.

const TEMP := "user://test_game_window.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(TEMP)


func after_each() -> void:
	DirAccess.remove_absolute(TEMP)


func test_the_game_is_full_screen_until_the_player_says_otherwise() -> void:
	assert_true(GameSettings.load_full_screen(TEMP))
	assert_true(GameSettings.save_hud_size(125, TEMP))
	assert_true(GameSettings.save_full_screen(false, TEMP))
	assert_false(GameSettings.load_full_screen(TEMP))
	assert_eq(GameSettings.load_hud_size(TEMP), 125, "other entries stay")


func test_the_settings_page_stores_the_choice() -> void:
	var page := MenuSettingsPage.new(TEMP, GameSettings.load_sound(TEMP))
	page.refresh_texts()
	assert_eq(page.chosen(MenuSettingsPage.FULL_SCREEN), true)
	page.choice(MenuSettingsPage.FULL_SCREEN, false).pressed.emit()
	assert_false(GameSettings.load_full_screen(TEMP))
	page.free()


func test_the_window_mode_follows_the_choice() -> void:
	assert_eq(GameWindow.mode_for(true, Window.MODE_WINDOWED), Window.MODE_FULLSCREEN)
	assert_eq(GameWindow.mode_for(false, Window.MODE_FULLSCREEN), Window.MODE_WINDOWED)
	assert_eq(GameWindow.mode_for(false, Window.MODE_MAXIMIZED), Window.MODE_MAXIMIZED)


func test_tools_and_tests_keep_their_window() -> void:
	assert_false(GameWindow._is_game_run())
