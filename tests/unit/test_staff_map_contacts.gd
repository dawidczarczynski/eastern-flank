extends TestCase
## The waiting battles of the staff map (TASK-094a, 346k): a scripted contact brings up the screen
## "battle begins"; it can be put aside; resolving closes it and End turn works again.

static var _map: StaffMap
static var _previous_locale: String


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_map = StaffMap.new()
	_map.auto_build = false
	_map.viewer_player = 0
	(Engine.get_main_loop() as SceneTree).root.add_child(_map)
	assert_true(_map.build_now(), "staff map builds")


func after_all() -> void:
	_map.free()
	_map = null
	TranslationServer.set_locale(_previous_locale)


## Puts the Russian formation `attacker` next to the NATO `defender` and lets ContactRules start
## the battle as the end of a turn would; the events reach the map like real ones.
func _contact(attacker: Formation, defender: Formation) -> void:
	var state := _map.simulation().state
	for neighbor in Hex.neighbors(defender.coord):
		if state.formation_at(neighbor) == null:
			attacker.coord = neighbor
			break
	var events: Array[Dictionary] = [
		{
			"type": &"formation_halted",
			"formation_id": attacker.id,
			"at": attacker.coord,
			"reason": &"contact",
		}
	]
	ContactRules.start_battles(state, events)
	for event in events:
		_map.simulation().event_emitted.emit(event)


func _pair(index: int) -> Array[Formation]:
	var state := _map.simulation().state
	var own: Array[Formation] = []
	var enemy: Array[Formation] = []
	for formation in state.formations:
		(own if formation.owner_id == 0 else enemy).append(formation)
	return [enemy[index], own[index]]


func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	_map._unhandled_input(event)


## The moment in which a new screen does not hear an answer is over.
func _wait() -> void:
	var later := Time.get_ticks_msec() + 10000
	_map.contacts().screen.clock = func() -> int: return later


func test_contact_shows_the_screen_and_resolving_closes_it() -> void:
	var state := _map.simulation().state
	var contacts := _map.contacts()
	var screen := contacts.screen
	assert_false(screen.visible)
	var pair := _pair(0)
	_contact(pair[0], pair[1])
	assert_eq(state.pending_battles.size(), 1)
	assert_true(screen.visible)
	assert_eq(screen.side_text(0, "name"), tr(pair[1].display_name), "own side first")
	assert_eq(screen.side_text(1, "name"), tr(pair[0].display_name))
	assert_true(screen.title_text().begins_with("Defence"), screen.title_text())
	for side in 2:  # TASK-099b: both sides' conditions are listed before the choice
		assert_true(screen.side_text(side, "support").begins_with("Fire support"))
	assert_false(screen.resolve.visible, "no debug button without --debug")
	assert_eq(screen.queue_texts(), [] as Array[String], "one battle: no queue")
	assert_false(_map.end_turn(), "End turn is blocked by the pending battle")
	assert_true(_map.turn_bar().end_button().disabled)
	assert_true(contacts.resolve_as_draw(), "the debug draw resolves it")
	assert_eq(state.pending_battles.size(), 0)
	assert_false(screen.visible)
	assert_false(contacts.waiting.visible)
	assert_false(_map.turn_bar().end_button().disabled, "End turn is back")
	assert_true(_map.end_turn())


func test_two_contacts_queue_in_order() -> void:
	var state := _map.simulation().state
	var contacts := _map.contacts()
	var first := _pair(1)
	var second := _pair(2)
	_contact(first[0], first[1])
	_contact(second[0], second[1])
	assert_eq(state.pending_battles.size(), 2)
	var words := contacts.screen.queue_texts()
	assert_eq(words[0], "2 battles wait")
	assert_true(words.has("Now") and words.has("Next"), str(words))
	assert_eq(contacts.screen.side_text(1, "name"), tr(first[0].display_name))
	contacts.resolve_as_draw()
	assert_true(contacts.screen.visible, "the second contact follows")
	assert_eq(contacts.screen.side_text(1, "name"), tr(second[0].display_name))
	assert_eq(contacts.screen.queue_texts(), [] as Array[String])
	contacts.resolve_as_draw()
	assert_false(contacts.screen.visible)


func test_the_battle_can_be_put_aside_and_brought_back() -> void:
	var contacts := _map.contacts()
	var pair := _pair(0)
	_contact(pair[0], pair[1])
	_press(KEY_ESCAPE)
	assert_true(contacts.screen.visible, "a key pressed as it appears is not an answer")
	_wait()
	_press(KEY_J)
	assert_false(_map.journal_window().is_open(), "the map's keys wait")
	_press(KEY_ESCAPE)
	assert_false(contacts.screen.visible)
	assert_true(contacts.waiting.visible)
	assert_true(contacts.waiting.message().begins_with("Battle waits: "))
	assert_true(contacts.ring.visible)
	_press(KEY_J)
	assert_true(_map.journal_window().is_open(), "the map can be looked at")
	_map.set_viewer(0)
	assert_false(contacts.screen.visible, "it stays aside")
	_press(KEY_B)
	assert_true(contacts.screen.visible, "B brings it back")
	contacts.put_aside()
	contacts.waiting.button.pressed.emit()
	assert_true(contacts.screen.visible, "and so does the button")
	contacts.resolve_as_draw()
	assert_false(contacts.waiting.visible)
	_map.close_journal()


func test_a_double_click_does_not_answer_for_the_next_battle() -> void:
	var contacts := _map.contacts()
	var now := [100000]
	contacts.screen.clock = func() -> int: return now[0]
	var answers := [0]
	var count := func() -> void: answers[0] += 1
	contacts.screen.aside_pressed.connect(count)
	_contact(_pair(1)[0], _pair(1)[1])
	_contact(_pair(2)[0], _pair(2)[1])
	now[0] += 1000
	contacts.resolve_as_draw()  # the second battle comes up in the same place
	contacts.screen.press_aside()
	assert_eq(answers[0], 0)
	now[0] += HudScreen.DEAF_MSEC
	contacts.screen.press_aside()
	assert_eq(answers[0], 1)
	contacts.screen.aside_pressed.disconnect(count)
	contacts.resolve_as_draw()


func test_tab_selects_nothing_behind_a_screen() -> void:
	var pair := _pair(0)
	_contact(pair[0], pair[1])
	assert_true(_map.contacts().screen.visible)
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	_map._input(tab)
	assert_eq(_map.selected_formation(), &"")
	_map.contacts().put_aside()
	_map._input(tab)
	assert_true(_map.selected_formation() != &"", "on the map it does")
	_map.select_formation(&"")
	_map.contacts().resolve_as_draw()


func test_a_message_over_a_screen_stays_off_its_words() -> void:
	var pair := _pair(0)
	_contact(pair[0], pair[1])
	var screen := _map.contacts().screen
	for percent: int in [100, 150]:
		HudSize.choose(percent)
		screen.size = Vector2(1280, 720)
		screen.place()
		_map._toast_message("A brigade cannot go there", Color.WHITE)
		_map._center_toast()
		var toast := _map.toast().get_rect()
		assert_true(toast.end.y <= screen.scroll().position.y, "at %d %%" % percent)
		assert_true(toast.position.y >= HudSize.px(40.0), "under the time line")
	HudSize.choose(HudSize.DEFAULT)
	_map.contacts().resolve_as_draw()


## TASK-094b debug preview: while the contact-map panel is open, two clicks pick the attacker and
## an adjacent defender hex, the cut is outlined on the relief and "Open battle map" hands over
## the built setup.
func test_debug_contact_map_outlines_the_cut_and_opens_it() -> void:
	var debug := _map.contact_debug()
	var state := _map.simulation().state
	var opened: Array[BattleSetup] = []
	debug.open_battle = func(setup: BattleSetup) -> void: opened.append(setup)
	debug.toggle(Vector2(16, 130))
	assert_true(debug.is_open())
	var formation := state.formations[0]
	var target := formation.coord
	for n in Hex.neighbors(formation.coord):
		if state.grid.has_tile(n) and state.grid.get_terrain(n) != Terrain.Type.WATER:
			target = n
			break
	_map.click_at(_map.hex_screen_position(formation.coord))
	assert_eq(debug.preview().attacker_hex, formation.coord)
	assert_eq(_map.selected_formation(), &"", "the click picks, it does not select")
	_map.click_at(_map.hex_screen_position(target))
	assert_true(debug.preview().setup != null, debug.preview().problem)
	assert_true(debug.outline_line().point_count() > 5, "the outline follows the relief")
	assert_true(debug.panel().open_enabled())
	debug.panel().press_open()
	assert_eq(opened.size(), 1)
	assert_eq(opened[0].map_region, debug.preview().setup.map_region)
	debug.toggle(Vector2.ZERO)
	assert_false(debug.is_open())
	assert_eq(debug.outline_line().point_count(), 0, "closing removes the outline")
