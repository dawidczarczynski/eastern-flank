extends TestCase
## The Units page of the main menu (TASK-084, TASK-346c): every unit in the ribbon, the functions of
## the old unit catalog.

static var _page: MenuUnitsPage


func before_all() -> void:
	TranslationServer.set_locale("en")
	_page = MenuUnitsPage.new()
	_page.size = Vector2(1920, 1080)
	_page.quality = GraphicsQuality.features(GraphicsQuality.Level.LOW)
	_page._ready()


func after_all() -> void:
	_page.free()
	_page = null


func _unit(id: StringName) -> UnitDefinition:
	for definition in CatalogUnits.definitions():
		if definition.id == id:
			return definition
	return null


func test_the_ribbon_holds_the_units_of_both_sides_nato_first() -> void:
	var slots := _page.ribbon.slots()
	assert_eq(slots.size(), CatalogUnits.definitions().size())
	var russian := false
	for slot in slots:
		assert_true(slot.caption != "")
		assert_false(russian and slot.nato, "NATO stands left of Russia")
		russian = russian or not slot.nato
	assert_true(russian)


func test_choosing_a_unit_shows_its_model_and_animations() -> void:
	_page.slot(&"homar_k").pressed.emit()
	assert_eq(_page.selected_unit().id, &"homar_k")
	assert_eq(_page.stage().definition().id, &"homar_k")
	assert_true(_page.slot(&"homar_k").button_pressed)
	assert_eq(_page._name.text, "Homar-K")
	for id in _page.stage().animations():
		assert_true(_page.animation_buttons().has(id), String(id))
	for id in CatalogAnimations.COMMON:
		assert_true(_page.animation_buttons().has(id), String(id))


func test_every_army_that_fields_a_unit_can_be_shown() -> void:
	for definition in CatalogUnits.definitions():
		var factions := CatalogUnits.factions_for(definition)
		if factions.size() < 2:
			continue
		_page.select_unit(definition)
		assert_eq(_page._factions.get_child_count(), factions.size())
		(_page._factions.get_child(1) as Button).pressed.emit()
		assert_eq(_page.stage().faction().id, factions[1].id)
		return


func test_mouse_turns_and_zooms_and_a_double_click_goes_back() -> void:
	_page.select_unit(_unit(&"m1a2_sepv3"))
	var start := _page.orbit_state()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_page._on_view_input(press)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(80, 20)
	_page._on_view_input(drag)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.factor = 1.0
	_page._on_view_input(wheel)
	assert_true(_page.orbit_state()["yaw"] != start["yaw"])
	assert_true(_page.orbit_state()["distance"] < start["distance"])
	press.double_click = true
	_page._on_view_input(press)
	assert_eq(_page.orbit_state(), start)
