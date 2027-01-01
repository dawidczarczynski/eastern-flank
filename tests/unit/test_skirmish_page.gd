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


func _save(ready_id: StringName, brigade_name: String) -> String:
	var brigade := ReadyBrigades.shipped().find(ready_id).brigade()
	return BrigadeStore.save(BrigadeTemplate.create(brigade_name, brigade), BRIGADES)["path"]


func _titles(picker: SkirmishBrigadePicker) -> Array:
	return picker.rows.map(func(row: SkirmishBrigadeRow) -> String: return row.title)


func test_the_page_offers_the_choices_of_the_mock_up() -> void:
	var page := _page()
	assert_eq(page.values("side"), [&"poland", &"russia"])
	assert_eq(page.values("place"), [&"szurpily", &"augustow", &"kuznica"])
	assert_eq(page.values("mission"), [&"attack", &"defend", &"meet"])
	assert_eq(page.values("limit"), [250, 350])
	assert_eq(page.own_card.shown_words()[1], "Balanced")
	assert_true(page.own_card.shown_words()[2].ends_with("units"))
	assert_eq(page.enemy_card.shown_words()[1], "Any brigade")
	assert_false(page.start.disabled)


func test_every_place_has_its_ready_picture() -> void:
	var page := _page()
	for id: StringName in page.values("place"):
		var card: SkirmishPlaceCard = page.choice("place", id)
		assert_true(ResourceLoader.exists(card.picture_path(id)), "tools/skirmish_places.sh: " + id)
		assert_true(card.picture.texture != null)


func test_choices_change_the_sentence_and_the_sides_of_the_cards() -> void:
	var page := _page()
	page.choice("mission", &"meet").pressed.emit()
	assert_eq(page.sentence(), tr("SKIRMISH_TEXT_MEET"))
	page.choice("place", &"kuznica").pressed.emit()
	assert_eq(page.model.place, &"kuznica")
	assert_true(page.choice("place", &"kuznica").button_pressed)
	page.choice("side", &"russia").pressed.emit()
	assert_eq(page.own_card.shown_words()[0], "You, Russia")
	assert_eq(page.enemy_card.shown_words()[0], "Enemy, Poland")


func test_the_picker_lists_saved_then_ready_made_and_takes_one() -> void:
	_save(&"pl_steel_wall", "Zulu")
	_save(&"pl_long_reach", "alpha")
	_save(&"ru_wave", "Foe")
	var page := _page()
	page.own_card.change.pressed.emit()
	var picker := page.picker
	assert_true(picker.visible)
	assert_eq(_titles(picker).slice(0, 2), ["alpha", "Zulu"])
	assert_eq(picker.rows.size(), 6)
	assert_eq(picker.marked["name"], "Balanced", "the chosen one is marked")
	picker.rows[1].marked.emit(picker.rows[1])
	assert_eq(page.model.own_entry()["name"], "Balanced", "marking changes nothing")
	picker.take.pressed.emit()
	assert_eq(page.model.own_entry()["name"], "Zulu")
	assert_false(picker.visible)
	assert_eq(page.own_card.shown_words()[1], "Zulu")


func test_the_picker_searches_filters_and_sorts() -> void:
	_save(&"pl_steel_wall", "Iron Bridge")
	_save(&"pl_steel_wall_250", "Small one")
	var page := _page()
	page.open_picker(false)
	var picker := page.picker
	picker.search.text = "iron"
	picker.search.text_changed.emit("iron")
	assert_eq(_titles(picker), ["Iron Bridge"])
	assert_eq(picker.marked["name"], "Iron Bridge")
	picker.search.text = "no such"
	picker.search.text_changed.emit("no such")
	assert_true(picker.rows.is_empty() and picker.take.disabled)
	picker.search.text = ""
	picker.filters[1].pressed.emit()
	assert_eq(_titles(picker), ["Iron Bridge", "Small one"])
	_save(&"pl_steel_wall", "Iron 10")
	_save(&"pl_steel_wall", "Iron 9")
	picker.refresh()
	assert_eq(_titles(picker).slice(0, 2), ["Iron 9", "Iron 10"], "numbers in their order")
	picker.filters[2].pressed.emit()
	assert_eq(picker.rows.size(), 4)
	picker.sorts[2].pressed.emit()
	var costs := picker.rows.map(func(row: SkirmishBrigadeRow) -> int: return int(row.points))
	var sorted := costs.duplicate()
	sorted.sort()
	sorted.reverse()
	assert_eq(costs, sorted, "the dearest first")


func test_the_enemy_picker_offers_any_ready_made_and_saved_brigades() -> void:
	_save(&"ru_wave", "Foe")
	_save(&"pl_steel_wall", "Mine")
	var page := _page()
	page.enemy_card.change.pressed.emit()
	var picker := page.picker
	assert_eq(_titles(picker).slice(0, 2), ["Any brigade", "Foe"])
	assert_eq(picker.rows.size(), 6)
	assert_true(picker.rows[0].chosen)
	assert_false(picker.edit.visible, "there is nothing to edit")
	picker.rows[1].taken.emit(picker.rows[1])
	assert_eq(page.enemy_card.shown_words()[1], "Foe")
	page.open_picker(true)
	picker.rows[0].taken.emit(picker.rows[0])
	assert_eq(page.model.enemy_entry(), {})


func test_a_heavy_brigade_disables_the_start() -> void:
	var page := _page()
	page.model.limit = 250
	page.return_from_builder(_save(&"pl_balanced", "Heavy"))
	assert_true(page.start.disabled)
	assert_true("over the limit" in page.sentence())
	page.open_picker(false)
	assert_true(page.picker.rows[0].bad)
	page.close_picker()
	page.model.choose_own(0)
	page.return_from_builder(_save(&"ru_balanced", "Heavy foe"), true)
	assert_true(page.start.disabled)
	assert_true(page.sentence().begins_with("Enemy: "))


func test_edit_opens_the_builder_on_the_brigade_and_back_keeps_it() -> void:
	var page := _page()
	page.open_picker(false)
	page.picker.edit.pressed.emit()
	var builder: BrigadeBuilderScreen = _menu.builder
	assert_eq(builder.model.budget, 350)
	assert_eq(builder.model.points(), (page.model.own_entry()["brigade"] as Brigade).points())
	assert_true(builder.can_fight)
	builder.back_requested.emit()
	assert_eq(_menu.builder, null)
	assert_eq(page.model.own_ready, &"pl_balanced", "nothing was saved")
	assert_true(page.picker.visible, "back in the list")
	page.picker.edit.pressed.emit()
	builder = _menu.builder
	builder.model.save_as("Kept")
	builder.back_requested.emit()
	assert_eq(page.model.own_entry()["name"], "Kept")
	assert_false(page.picker.visible)


func test_a_new_enemy_brigade_is_built_for_the_other_side_and_chosen() -> void:
	var page := _page()
	page.open_picker(true)
	page.picker.fresh.pressed.emit()
	var builder: BrigadeBuilderScreen = _menu.builder
	assert_eq(builder.model.brigade.faction, &"russia")
	assert_eq(builder.model.points(), 0)
	assert_false(builder.can_fight)
	builder.start_from(&"ru_wave")
	builder.model.save_as("Built foe")
	builder.back_requested.emit()
	assert_eq(page.model.enemy_entry()["name"], "Built foe")
	assert_eq(page.model.own_ready, &"pl_balanced")


func test_deleting_the_chosen_brigade_in_the_builder_falls_back_to_the_default() -> void:
	var page := _page()
	var path := _save(&"pl_balanced", "Gone")
	page.return_from_builder(path)
	assert_eq(page.model.own_entry()["name"], "Gone")
	BrigadeStore.delete(path)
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
