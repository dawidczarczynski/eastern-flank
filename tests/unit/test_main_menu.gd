extends TestCase
## The main menu (TASK-084, TASK-124): entries and their pages beside the menu
## (HUD v4, TASK-346c), language switch re-translates.

const Menu := preload("res://src/presentation/ui/main_menu.gd")
const TEMP := "user://test_menu_settings.cfg"

var _previous_locale: String
var _menu: Control


func before_each() -> void:
	_previous_locale = TranslationServer.get_locale()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
	TranslationServer.set_locale("en")
	_menu = Menu.new()
	_menu.settings_path = TEMP
	_menu._ready()


func after_each() -> void:
	GraphicsQuality.player_choice = -1
	HudSize.choose(HudSize.DEFAULT)
	BattleSetup.vehicle_level_default = false
	_menu.free()
	TranslationServer.set_locale(_previous_locale)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))


func _settings() -> MenuSettingsPage:
	return _menu.page_of("settings")


func test_the_menu_has_its_entries_in_order() -> void:
	var texts: Array[String] = []
	for page_name in ["continue", "campaign", "scenario", "units", "settings", "quit"]:
		texts.append(_menu.entry(page_name).text)
	assert_eq(texts, ["Continue", "Campaign", "Start scenario", "Units", "Settings", "Quit"])
	assert_eq(_menu.page(), "", "no page is open at the start")
	assert_eq(_menu.entry("devtools"), null)


func test_a_page_opens_beside_the_menu_and_closes() -> void:
	for page_name in ["campaign", "scenario", "settings"]:
		_menu.entry(page_name).pressed.emit()
		assert_eq(_menu.page(), page_name)
		assert_true(_menu.entry(page_name).chosen)
		assert_true(_menu.page_of(page_name).visible)
		assert_true(_menu.page_of(page_name).first_focus() != null, "the keyboard gets in")
	assert_false(_menu.page_of("scenario").visible, "one page at a time")
	_menu.show_page("")
	assert_eq(_menu.page(), "")
	assert_false(_menu.page_of("settings").visible)
	assert_false(_menu.entry("settings").chosen)


func test_language_choice_translates_the_menu_and_the_page_and_is_kept() -> void:
	_settings().choice("locale", "pl").pressed.emit()
	assert_eq(TranslationServer.get_locale(), "pl")
	assert_eq(_menu.entry("units").text, "Jednostki")
	assert_eq(_menu.entry("settings").text, "Ustawienia")
	assert_eq(_settings().chosen("locale"), "pl")
	assert_eq(GameSettings.load_locale(TEMP), "pl")
	TranslationServer.set_locale("en")
	var next: Control = Menu.new()
	next.settings_path = TEMP
	next._ready()
	assert_eq(next.entry("units").text, "Jednostki", "kept for the next start")
	next.free()


func test_graphics_choice_is_stored() -> void:
	assert_eq(_settings().chosen("quality"), GameSettings.QUALITY_AUTO)
	assert_true(MenuSettingsPage.quality_note().begins_with("Auto picks "))
	for level: int in GameSettings.QUALITIES.values():
		assert_true(_settings().choice("quality", level).text != "", "every level has a button")
	_settings().choice("quality", GraphicsQuality.Level.ULTRA).pressed.emit()
	assert_eq(GraphicsQuality.player_choice, GraphicsQuality.Level.ULTRA)
	assert_eq(_settings().chosen("quality"), GraphicsQuality.Level.ULTRA)
	assert_eq(GameSettings.load_quality(TEMP), GraphicsQuality.Level.ULTRA)


func test_hud_size_choice_resizes_the_menu_and_is_stored() -> void:
	var entry: MenuEntry = _menu.entry("units")
	_menu.show_page("settings")
	_settings().choice("hud_size", 150).pressed.emit()
	assert_eq(HudSize.percent, 150)
	assert_eq(entry.custom_minimum_size.y, MenuEntry.HEIGHT * 1.5)
	assert_eq(GameSettings.load_hud_size(TEMP), 150)
	assert_eq(_settings().chosen("hud_size"), 150)


func test_sound_controls_persist() -> void:
	assert_eq(_settings().chosen("sound"), true)
	_settings().choice("sound", false).pressed.emit()
	_settings().master.value_changed.emit(0.4)
	_settings().ambient.value_changed.emit(0.25)
	_settings().music.value_changed.emit(0.5)
	var stored := GameSettings.load_sound(TEMP)
	assert_true(stored["muted"])
	assert_eq(stored["master"], 0.4)
	assert_eq(stored["ambient"], 0.25)
	assert_eq(stored["music"], 0.5)
	var bus := AudioServer.get_bus_index(&"Music")
	assert_true(is_equal_approx(AudioServer.get_bus_volume_db(bus), linear_to_db(0.5)))
	SoundMix.apply(GameSettings.load_sound("user://does_not_exist.cfg"))  # restore the buses


func test_the_menu_plays_its_track_in_a_loop() -> void:
	var players: Array[Node] = _menu.get_children().filter(
		func(node: Node) -> bool: return node is MenuMusic
	)
	assert_eq(players.size(), 1)
	var music := players[0] as MenuMusic
	assert_eq(music.bus, &"Music")
	assert_true((music.stream as AudioStreamMP3).loop)


func test_scene_targets_exist() -> void:
	assert_true(ResourceLoader.exists(Menu.BATTLE_SCENE))
	assert_true(ResourceLoader.exists(Menu.UNITS_PAGE))
	assert_eq(
		ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/ui/main_menu.tscn"
	)


func test_the_menu_offers_only_the_suwalki_battle() -> void:
	BattleOptions.menu_choice = ""
	var page: MenuScenarioPage = _menu.page_of("scenario")
	assert_eq(page.buttons.keys(), ["suwalki_battle"])
	assert_eq(page.chosen, "suwalki_battle", "the default battle is not offered")
	assert_eq((page.buttons["suwalki_battle"] as Button).text, "Szurpiły Lakes")
	assert_eq(page.preview.scenario(), "suwalki_battle")
	var started: Array[String] = []
	page.start_requested.disconnect(_menu._on_scenario_chosen)  # it would open the battle
	page.start_requested.connect(func(scenario: String) -> void: started.append(scenario))
	page.start.pressed.emit()
	assert_eq(started, ["suwalki_battle"] as Array[String])


func test_preview_geometry_is_built_for_every_scenario_and_cached() -> void:
	for scenario_name in Scenario.NAMES:
		var data := ScenarioPreview.geometry(scenario_name)
		assert_true((data["hexes"] as Array).size() > 0)
		assert_true((data["bounds"] as Rect2).size.x > 0.0)
		assert_true(ScenarioPreview.geometry(scenario_name) == data)


## TASK-094d: Continue is disabled with a reason without a save, loads the latest campaign into
## Session (viewer side, pending battle) and reports a corrupt save without leaving the menu.
func test_continue_follows_the_saves() -> void:
	var dir := "user://test_menu_campaigns"
	var path := CampaignSaver.path_for("suwalki_gap", dir)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_menu.save_dir = dir
	_menu.refresh_continue()
	assert_true(_menu.entry("continue").disabled, "no save yet")
	assert_eq(_menu.continue_note(), "No saved campaign yet")
	var simulation := OperationalSimulation.new(Operation.build(&"suwalki_gap", 1))
	Session.start_campaign(simulation, &"suwalki_gap", 1)
	assert_true(simulation.execute(EndOperationalTurnCommand.new()))
	assert_eq(CampaignSaver.save(Session.record(1), path), OK)
	Session.abandon()
	_menu.refresh_continue()
	assert_false(_menu.entry("continue").disabled)
	assert_eq(_menu.entry("continue").text, "Continue")
	assert_true(_menu.continue_campaign(), "the save loads")
	assert_true(Session.resuming())
	assert_eq(Session.human_player, 1)
	assert_eq(Session.simulation.state.snapshot(), simulation.state.snapshot())
	Session.abandon()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	assert_false(_menu.continue_campaign(), "a corrupt save is rejected")
	assert_false(Session.resuming())
	assert_eq(_menu.continue_note(), "The saved campaign is damaged")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


func _debug_menu() -> Control:
	var menu: Control = Menu.new()
	menu.settings_path = TEMP
	menu.debug = true
	menu._ready()
	return menu


func test_devtools_page_exists_only_in_a_debug_run() -> void:
	var menu := _debug_menu()
	assert_eq(menu.entry("devtools").text, "Devtools")
	menu.entry("devtools").pressed.emit()
	assert_eq(menu.page(), "devtools")
	assert_true(ResourceLoader.exists(MenuDevtoolsPage.ARENA_SCENE))
	assert_true(ResourceLoader.exists(MenuDevtoolsPage.HUD_PARTS_SCENE))
	menu.free()


func test_vehicle_level_switch_sets_the_dev_flag() -> void:
	var menu := _debug_menu()
	var page: MenuDevtoolsPage = menu.page_of("devtools")
	assert_false(BattleSetup.vehicle_level_default)
	page.switch_vehicle_units()
	assert_true(BattleSetup.vehicle_level_default)
	assert_true(Scenario.suwalki_battle_setup(1).vehicle_level)
	page.switch_vehicle_units()
	assert_false(BattleSetup.vehicle_level_default)
	menu.free()
