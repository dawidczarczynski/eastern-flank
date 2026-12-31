extends TestCase
## BrigadeBuilderScreen (TASK-345c): the wiring of the screen to its model, and the way there from
## the main menu.

const Menu := preload("res://src/presentation/ui/main_menu.gd")
const DIR := "user://test_brigade_builder_screen"
const SETTINGS := "user://test_brigade_builder_settings.cfg"
const NOWHERE := BrigadeBuilderModel.NOWHERE

var screen: BrigadeBuilderScreen
var previous_locale: String
var went_back := 0
var chosen: Array = []


func before_each() -> void:
	previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_clean()
	went_back = 0
	chosen = []
	screen = BrigadeBuilderScreen.new(&"poland", -1, DIR)
	screen.back_requested.connect(func() -> void: went_back += 1)
	screen.brigade_chosen.connect(
		func(brigade: Brigade, brigade_name: String) -> void: chosen.append([brigade, brigade_name])
	)


func after_each() -> void:
	screen.free()
	HudSize.choose(HudSize.DEFAULT)
	TranslationServer.set_locale(previous_locale)
	_clean()


func _clean() -> void:
	var access := DirAccess.open(DIR)
	if access != null:
		for file in access.get_files():
			access.remove(file)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SETTINGS))


func _slot(row: int, slot: int) -> BrigadeSlot:
	return screen.slots[Vector2i(row, slot)]


func _click(id: StringName) -> void:
	screen.press(id, NOWHERE, Vector2.ZERO)
	screen.release()


func test_a_click_adds_and_the_cross_removes() -> void:
	_click(&"m1a2_sepv3")
	assert_eq(_slot(0, 0).unit_id, &"m1a2_sepv3")
	assert_eq(_slot(0, 0).caption, "4 Abrams")
	assert_eq(screen.points_line.words(), "310 points left")
	assert_false(screen.undo_button.disabled)
	_slot(0, 0).remove_asked.emit(_slot(0, 0))
	assert_eq(_slot(0, 0).unit_id, Brigade.EMPTY)
	assert_eq(screen.points_line.words(), "350 points left")


func test_enter_adds_and_delete_removes() -> void:
	var row: BrigadeUnitRow = screen.unit_rows[&"k9_thunder"]
	row.activated.emit(row)
	assert_eq(_slot(1, 0).unit_id, &"k9_thunder")
	var key := InputEventKey.new()
	key.keycode = KEY_DELETE
	key.pressed = true
	_slot(1, 0)._gui_input(key)
	assert_eq(_slot(1, 0).unit_id, Brigade.EMPTY)
	screen.undo()
	assert_eq(_slot(1, 0).unit_id, &"k9_thunder")


func test_a_drag_lights_the_slots_shows_the_cost_and_drops() -> void:
	screen.press(&"m1a2_sepv3", NOWHERE, Vector2.ZERO)
	screen.drag_over(Vector2i(0, 2), true)
	assert_eq(_slot(0, 2).mark, BrigadeSlot.Mark.TARGET)
	assert_eq(_slot(0, 3).mark, BrigadeSlot.Mark.FITS)
	assert_eq(_slot(1, 0).mark, BrigadeSlot.Mark.NONE)
	var other_row := _slot(1, 0).get_parent().get_parent() as Control
	assert_true(is_equal_approx(other_row.modulate.a, 0.35), "the other row is dimmed")
	assert_eq(screen.ghost_words(), "+40 points")
	assert_eq(screen.points_line.words(), "40 of 350 points")
	screen.release()
	assert_eq(_slot(0, 2).unit_id, &"m1a2_sepv3")
	assert_eq(_slot(0, 3).mark, BrigadeSlot.Mark.NONE)
	assert_eq(screen.ghost_words(), "")


func test_a_refused_drop_says_why() -> void:
	screen.start_from(&"pl_long_reach")
	var before := screen.model.points()
	screen.press(&"m1a2_sepv3", NOWHERE, Vector2.ZERO)
	screen.drag_over(Vector2i(0, 11), true)
	var words := "%d points too many" % (before + 40 - 350)
	assert_eq(screen.ghost_words(), words)
	assert_eq(_slot(0, 11).mark, BrigadeSlot.Mark.REFUSED)
	screen.release()
	assert_eq(screen.toast, words)
	assert_eq(screen.model.points(), before)


func test_escape_cancels_a_drag_then_closes_the_list_then_goes_back() -> void:
	screen.open_list()
	screen.press(&"rosomak", NOWHERE, Vector2.ZERO)
	screen.escape()
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.LIST)
	screen.escape()
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)
	assert_eq(went_back, 0)
	screen.escape()
	assert_eq(went_back, 1)
	assert_eq(screen.model.points(), 0, "a cancelled drag adds nothing")


func test_saving_listing_loading_and_deleting() -> void:
	_click(&"m1a2_sepv3")
	screen.save()
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.ASK_NAME)
	screen.panel.name_given.emit("Guard")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)
	assert_eq(screen.name_edit.text, "Guard")
	assert_eq(screen.toast, "Guard saved")
	screen.clear()
	screen.open_list()
	var file: String = screen.model.saved()[0]["path"]
	(screen.panel.rows[file] as Button).pressed.emit()
	assert_eq(_slot(0, 0).unit_id, &"m1a2_sepv3")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)
	screen.open_list()
	(screen.panel.crosses[file] as Button).pressed.emit()
	assert_eq(screen.panel.question, file)
	screen.escape()
	assert_eq(screen.panel.question, "", "Esc keeps it")
	(screen.panel.crosses[file] as Button).pressed.emit()
	screen.panel.confirm.pressed.emit()
	assert_eq(screen.model.saved().size(), 0)


func test_a_taken_name_asks_and_replaces() -> void:
	_click(&"m1a2_sepv3")
	screen.save_as("Guard")
	screen.start_from(&"pl_balanced")
	screen.name_edit.text_changed.emit("Guard")
	screen.save()
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.ASK_NAME, "a new brigade")
	screen.panel.name_given.emit("Guard")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.TAKEN)
	screen.panel.confirm.pressed.emit()
	assert_eq(screen.model.saved().size(), 1)
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)


func test_fight_hands_over_a_brigade_that_may_fight() -> void:
	assert_false(screen.fight_button.visible, "only when the caller takes a brigade")
	screen.can_fight = true
	screen.fight()
	assert_eq(screen.toast, "Put at least one unit in a slot")
	assert_eq(chosen.size(), 0)
	screen.start_from(&"pl_balanced")
	assert_false(screen.fight_button.disabled)
	screen.fight()
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][1], "Balanced")
	assert_eq((chosen[0][0] as Brigade).points(), screen.model.points())


func test_a_broken_brigade_shows_its_problems_and_dims_fight() -> void:
	var over := BrigadeBuilderScreen.new(&"poland", 250, DIR)
	over.can_fight = true
	over.start_from(&"pl_balanced")
	assert_true(over.problems_label.visible)
	assert_true(over.problems_label.text.ends_with("points too many"), over.problems_label.text)
	assert_true(over.fight_button.disabled)
	over.free()


func test_a_language_switch_retranslates() -> void:
	_click(&"m1a2_sepv3")
	TranslationServer.set_locale("pl")
	screen.refresh_texts()
	assert_eq(screen.clear_button.text, "Wyczyść")
	assert_eq(screen.points_line.words(), "Zostało 310 punktów")
	assert_eq((screen.ready_buttons[&"pl_steel_wall"] as HudButton).text, "Stalowy mur")


func test_hud_size_scales_the_slots() -> void:
	HudSize.choose(150)
	assert_eq(_slot(0, 0).custom_minimum_size, BrigadeSlot.SIZE * 1.5)


func test_the_main_menu_opens_the_builder_for_a_chosen_side_and_comes_back() -> void:
	var menu: Control = Menu.new()
	menu.settings_path = SETTINGS
	menu.brigade_dir = DIR
	menu._ready()
	menu.entry("brigades").pressed.emit()
	assert_eq(menu.page(), "brigades")
	var page: MenuBrigadesPage = menu.page_of("brigades")
	assert_eq(page.cards.size(), 2)
	page.cards[1].pressed.emit()
	assert_eq(page.chosen_faction(), &"russia")
	page.build.pressed.emit()
	var builder: BrigadeBuilderScreen = menu.builder
	assert_eq(builder.model.faction, &"russia")
	assert_eq(builder.model.store_dir, DIR)
	assert_false(builder.fight_button.visible)
	assert_false(page.is_visible_in_tree() and menu._page_layer.visible)
	builder.escape()
	assert_eq(menu.builder, null)
	assert_true(menu._page_layer.visible)
	assert_eq(menu.page(), "brigades")
	menu.free()


func test_a_question_ends_when_the_brigade_or_its_name_changes() -> void:
	_click(&"m1a2_sepv3")
	screen.save_as("Guard")
	screen.start_from(&"pl_balanced")
	screen.save_as("Guard")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.TAKEN)
	screen.name_edit.text_changed.emit("Other")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)
	screen.save_as("Guard")
	screen.start_from(&"pl_balanced")
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED)


func test_undo_during_a_drag_ends_the_drag() -> void:
	_click(&"m1a2_sepv3")
	screen.press(&"m1a2_sepv3", Vector2i(0, 0), Vector2.ZERO)
	screen.drag_over(Vector2i(0, 3), true)
	screen.undo()
	screen.release()
	assert_eq(screen.model.points(), 0, "nothing is dropped after the undo")


func test_back_asks_before_an_unsaved_brigade_is_lost() -> void:
	_click(&"m1a2_sepv3")
	screen.back_button.pressed.emit()
	assert_eq(went_back, 0)
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.LEAVE)
	screen.escape()
	assert_eq(screen.panel.mode, BrigadeSavedPanel.Mode.CLOSED, "Esc stays")
	assert_eq(went_back, 0)
	screen.leave()
	screen.panel.confirm.pressed.emit()
	assert_eq(went_back, 1)
	screen.save_as("Guard")
	screen.leave()
	assert_eq(went_back, 2, "a saved one needs no question")
