extends TestCase
## The music of the main menu plays on over the loading screens and fades out after them.

const Menu := preload("res://src/presentation/ui/main_menu.gd")

var _music: MenuMusic


func before_each() -> void:
	_music = MenuMusic.new()


func after_each() -> void:
	_music.free()


func _fade_in() -> void:
	for i in ceili(MenuMusic.FADE_IN / MenuMusic.MAX_STEP) + 1:
		_music.fade(MenuMusic.MAX_STEP, true)


func test_the_track_repeats_on_the_music_bus() -> void:
	assert_eq(_music.bus, &"Music")
	assert_true((_music.stream as AudioStreamMP3).loop)


func test_the_menu_and_a_loading_screen_keep_it_playing() -> void:
	var menu: Control = Menu.new()
	var screen := LoadingScreen.new()
	assert_true(menu.is_in_group(MenuMusic.GROUP))
	assert_true(screen.is_in_group(MenuMusic.GROUP))
	menu.free()
	screen.free()


func test_it_fades_in_to_full_volume() -> void:
	assert_true(_music.volume_db <= -79.0)
	_fade_in()
	assert_true(is_equal_approx(_music.volume_db, 0.0))


func test_the_long_frame_after_a_load_does_not_cut_it() -> void:
	_fade_in()
	assert_true(_music.fade(20.0, false), "still playing")
	assert_true(_music.volume_db > -1.0, "only one small step quieter")


func test_it_fades_out_and_ends() -> void:
	_fade_in()
	var steps := 1
	while _music.fade(MenuMusic.MAX_STEP, false) and steps < 1000:
		steps += 1
	assert_true(absf(steps * MenuMusic.MAX_STEP - MenuMusic.FADE_OUT) < 0.11)


func test_a_new_screen_turns_the_fade_back() -> void:
	_fade_in()
	for i in 20:
		_music.fade(MenuMusic.MAX_STEP, false)
	var faded := _music.volume_db
	_music.fade(MenuMusic.MAX_STEP, true)
	assert_true(_music.volume_db > faded)
