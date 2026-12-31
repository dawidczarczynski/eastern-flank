extends TestCase
## The Skirmish page of the main menu (TASK-345d part B) and the way from it to the builder and
## back. Settings and brigades live in temp places only.

const Menu := preload("res://src/presentation/ui/main_menu.gd")
const SETTINGS := "user://test_skirmish_page.cfg"
const BRIGADES := "user://test_skirmish_page_brigades"

var _previous_locale: String
var _menu: Control


func before_each() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_clear()
	_menu = Menu.new()
	_menu.settings_path = SETTINGS
	_menu.brigade_dir = BRIGADES
	_menu._ready()
	_menu.show_page("skirmish")


func after_each() -> void:
	_menu.free()
	_clear()
	TranslationServer.set_locale(_previous_locale)


func _clear() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))
	for saved in BrigadeStore.list_all(BRIGADES):
		BrigadeStore.delete(saved["path"])


func _page() -> MenuSkirmishPage:
	return _menu.page_of("skirmish")


func test_the_page_offers_the_choices_of_the_mock_up() -> void:
	var page := _page()
	assert_eq(page.values("side"), [&"poland", &"russia"])
	assert_eq(page.values("place"), [&"szurpily", &"augustow", &"kuznica"])
	assert_eq(page.values("mission"), [&"attack", &"defend", &"meet"])
	assert_eq(page.values("limit"), [250, 350])
	assert_eq(page.choice("enemy", SkirmishModel.ANY).text, "Any")
	assert_eq(page.tabs.size(), 4)
	assert_true(page.shown_words()[1].ends_with("units"))
	assert_false(page.start.disabled)


func test_choices_change_the_lists_and_the_sentence() -> void:
	var page := _page()
	page.choice("mission", &"meet").pressed.emit()
	assert_eq(page.shown_words()[0], tr("SKIRMISH_TEXT_MEET"))
	page.choice("side", &"russia").pressed.emit()
	page.choice("limit", 250).pressed.emit()
	assert_eq(page.values("enemy").size(), 5)
	assert_true(page.values("enemy").has(&"pl_wave_250") == false)
	assert_true(page.values("enemy").has(&"pl_steel_wall_250"))


func test_a_heavy_brigade_disables_the_start() -> void:
	var page := _page()
	var brigade := ReadyBrigades.shipped().find(&"pl_balanced").brigade()
	var saved := BrigadeStore.save(BrigadeTemplate.create("Heavy", brigade), BRIGADES)
	page.model.limit = 250
	page.return_from_builder(saved["path"])
	assert_eq(page.tabs.size(), 5)
	assert_true(page.tabs[4].button_pressed)
	assert_true(page.start.disabled)
	assert_true(page.shown_words()[2].ends_with("over the limit"))


func test_edit_opens_the_builder_on_the_brigade_and_back_keeps_it() -> void:
	var page := _page()
	page.edit.pressed.emit()
	var builder: BrigadeBuilderScreen = _menu.builder
	assert_eq(builder.model.budget, 350)
	assert_eq(builder.model.points(), (page.model.own_entry()["brigade"] as Brigade).points())
	assert_true(builder.can_fight)
	builder.back_requested.emit()
	assert_eq(_menu.builder, null)
	assert_eq(page.model.own_ready, &"pl_balanced", "nothing was saved")
	page.edit.pressed.emit()
	builder = _menu.builder
	builder.model.save_as("Kept")
	builder.back_requested.emit()
	assert_eq(page.model.own_entry()["name"], "Kept")


func test_deleting_the_chosen_brigade_in_the_builder_falls_back_to_the_default() -> void:
	var page := _page()
	var brigade := ReadyBrigades.shipped().find(&"pl_balanced").brigade()
	var saved := BrigadeStore.save(BrigadeTemplate.create("Gone", brigade), BRIGADES)
	page.return_from_builder(saved["path"])
	assert_eq(page.model.own_entry()["name"], "Gone")
	BrigadeStore.delete(saved["path"])
	page.return_from_builder("")
	assert_eq(page.model.own_ready, &"pl_balanced")
	assert_false(page.start.disabled)
	assert_eq(SkirmishModel.new(SETTINGS, BRIGADES).own_ready, &"pl_balanced", "remembered")


func test_start_hands_over_a_run() -> void:
	var page := _page()
	var runs: Array[SkirmishRun] = []
	page.start_requested.disconnect(_menu._start_skirmish)  # it would open the battle
	page.start_requested.connect(func(run: SkirmishRun) -> void: runs.append(run))
	page.start.pressed.emit()
	assert_eq(runs.size(), 1)
	assert_eq(runs[0].mission, &"defend")
