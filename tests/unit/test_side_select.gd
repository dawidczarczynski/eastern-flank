extends TestCase
## The Campaign page of the main menu (TASK-149, TASK-346c): one card per side with texts from the
## operation, the first one chosen, Start hands the side to Session for the staff map.

const Menu := preload("res://src/presentation/ui/main_menu.gd")
const TEMP := "user://test_side_select_settings.cfg"

var _menu: Control
var _page: MenuCampaignPage
var _definition: OperationDefinition


func before_each() -> void:
	TranslationServer.set_locale("en")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))
	_definition = OperationDefinition.find(&"suwalki_gap")
	_menu = Menu.new()
	_menu.settings_path = TEMP
	_menu._ready()
	_menu.entry("campaign").pressed.emit()
	_page = _menu.page_of("campaign")


func after_each() -> void:
	_menu.free()
	Session.chosen_side = &""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))


func test_one_card_per_side_and_the_first_is_chosen() -> void:
	assert_eq(_menu.page(), "campaign")
	assert_eq(_page.cards.size(), 2)
	assert_eq(_page.chosen_side(), &"nato")
	assert_true(_page.cards[0].button_pressed)
	assert_eq(_page.start.text, "Start as NATO")


func test_choosing_a_card_changes_the_start_button_the_route_and_the_ribbon() -> void:
	_page.cards[1].pressed.emit()
	assert_eq(_page.chosen_side(), &"russia")
	assert_eq(_page.start.text, "Start as Russia")
	assert_eq(_page.overlay.route_side, 1)
	var slots := _page.ribbon.slots()
	assert_eq(slots.size(), MenuCampaignPage.unit_counts(_definition, 1).size())
	for slot in slots:
		assert_false(slot.nato)


func test_the_texts_come_from_the_operation() -> void:
	assert_true(_page.cards[1].task.text.contains(str(_definition.closed_rounds_to_win)))
	for index in 2:
		var count := MenuCampaignPage.formation_count(_definition, index)
		assert_true(count > 0)
		assert_true(_page.cards[index].values[1].text.contains(str(count)))
		var companies := 0
		for placement in _definition.formations:
			if placement.player == index:
				companies += placement.definition.companies.size()
		var counted := 0
		for number: int in MenuCampaignPage.unit_counts(_definition, index).values():
			counted += number
		assert_eq(counted, companies)


func test_start_sets_the_session_side() -> void:
	_page.choose(1)
	_page.start.pressed.emit()  # outside a tree: records the side, no scene change
	assert_eq(Session.chosen_side, &"russia")


func test_session_side_is_taken_once_and_cleared_by_abandon() -> void:
	Session.chosen_side = &"russia"
	assert_eq(Session.take_chosen_side(), &"russia")
	assert_eq(Session.take_chosen_side(), &"")
	Session.chosen_side = &"nato"
	Session.abandon()
	assert_eq(Session.chosen_side, &"")


func test_staff_map_plays_the_chosen_side_against_the_ai() -> void:
	Session.chosen_side = &"russia"
	var map := StaffMap.new()
	map.auto_build = false
	(Engine.get_main_loop() as SceneTree).root.add_child(map)
	assert_true(map.build_now())
	var sides := map.simulation().state.player_sides
	assert_eq(sides[map.viewer_player], &"russia")
	assert_eq(sides[map.ai_side], &"nato")
	assert_eq(Session.chosen_side, &"", "taken by the staff map")
	map.free()


func test_chooser_lists_nato_first_then_russia() -> void:
	assert_eq(_definition.sides[0].id, &"nato")
	assert_eq(_definition.sides[1].id, &"russia")


func test_side_argument_skips_the_chooser_unknown_value_does_not() -> void:
	assert_eq(Menu.side_from_args(PackedStringArray(["--side=russia"]), _definition), &"russia")
	assert_eq(Menu.side_from_args(PackedStringArray(["--side=NATO"]), _definition), &"nato")
	assert_eq(Menu.side_from_args(PackedStringArray(["--side=mars"]), _definition), &"")
	assert_eq(Menu.side_from_args(PackedStringArray(), _definition), &"")
