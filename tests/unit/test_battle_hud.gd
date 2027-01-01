extends TestCase
## Scene test for the battle HUD in the v4 look (TASK-346d): built headless, refreshed with a
## two-sided state; every function of the old bars has its place.

const Fixtures := preload("res://tests/fixtures.gd")

var _hud: BattleHud
var _state: GameState
var _knowledge: BattleKnowledge


func before_each() -> void:
	_state = Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	for y in 3:
		_state.add_unit(0, _type(&"rosomak"), Fixtures.at(Vector2i(-3, y)))
	_state.add_unit(1, _type(&"t72b3"), Fixtures.at(Vector2i(3, 0)))
	_state.add_unit(1, _type(&"t72b3"), Fixtures.at(Vector2i(3, -1)))
	_knowledge = BattleKnowledge.new(0)
	_hud = BattleHud.new()
	_hud.setup(0, _knowledge)


func after_each() -> void:
	_hud.free()


func _type(id: StringName) -> UnitDefinition:
	return load("res://data/units/%s.tres" % id) as UnitDefinition


func _t(key: String) -> String:
	return String(TranslationServer.translate(key))


func _play(event: Dictionary) -> void:
	var ground := func(p: Vector2) -> Variant: return Vector3(p.x, 0.0, p.y)
	_hud.play_event(event, func(id: int) -> Variant: return Vector3(id, 0.0, 0.0), ground)


func _turn(turn: int, player: int) -> void:
	_play({"type": &"turn_started", "turn": turn, "player": player})


func _shot(from: Unit, to: Unit, damage: int, left: int) -> Dictionary:
	return {
		"type": &"unit_attacked",
		"attacker_id": from.id,
		"target_id": to.id,
		"damage": damage,
		"target_hp": left,
		"counter": false
	}


func test_ribbon_and_time_line_show_the_state() -> void:
	_hud.refresh(_state)
	assert_eq(_hud.ribbon.slots().size(), 3)
	assert_eq([_hud.line.left_text, _hud.line.right_text], [_t("Poland"), _t("Russia")])
	assert_eq(_hud.line.title, _t("Turn %d") % 1)
	assert_eq(_hud.ribbon.count_text(), _t("%d of %d can act") % [3, 3])
	assert_false(_hud.ribbon.end_turn.disabled)
	_hud.set_end_enabled(false)
	assert_true(_hud.ribbon.end_turn.disabled)


func test_a_russian_player_has_red_drawings_and_the_sides_stay_put() -> void:
	var hud := BattleHud.new()
	hud.setup(1)
	hud.refresh(_state)
	assert_eq(hud.ribbon.slots().size(), 2)
	assert_false(hud.ribbon.slots()[0].nato)
	assert_eq(hud.line.left_text, _t("Poland"))
	hud.free()


func test_the_ribbon_is_made_again_only_when_its_data_changed() -> void:
	_hud.refresh(_state)
	var drawn := _hud.ribbon.redraws()
	_hud.refresh(_state)
	_hud.select(-1)
	assert_eq(_hud.ribbon.redraws(), drawn)
	var first := _hud.ribbon.slots()[0]
	_state.units_of(0)[0].hp -= 1
	_hud.refresh(_state)
	assert_eq(_hud.ribbon.redraws(), drawn + 1)
	assert_true(_hud.ribbon.slots()[0] == first, "the slot is kept")


func test_a_click_on_a_slot_asks_for_the_unit_and_the_selection_opens_it() -> void:
	_hud.refresh(_state)
	var chosen: Array[int] = []
	_hud.unit_chosen.connect(func(id: int) -> void: chosen.append(id))
	var unit := _state.units_of(0)[1]
	_hud.ribbon.slots()[1].pressed.emit()
	assert_eq(chosen, [unit.id] as Array[int])
	assert_false(_hud.ribbon.slots()[1].button_pressed, "the game selects, not the click")
	_hud.select(unit.id)
	assert_true(_hud.ribbon.slots()[1].button_pressed)
	var facts := _hud.ribbon.details(str(unit.id))
	assert_eq(facts.reach.text, "%s %s" % [_t("Range"), "3.0 km"])
	assert_true(facts.weapon.text != "" and not facts.weapon.text.begins_with("WEAPON_"))
	_hud.select(-1, true)
	assert_false(_hud.ribbon.slots()[1].button_pressed, "dropped while events play")


func test_sixty_units_fit_a_1280_px_window() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(9), 2, 1)
	state.vehicle_level = true
	for i in 60:
		var unit := state.add_unit(
			0, _type(&"rosomak"), Fixtures.at(Vector2i(i % 8 - 4, floori(i / 8.0) - 4))
		)
		unit.hp = 2
		unit.platoon = "a/p%d" % floori(i / 4.0)
	_hud.refresh(state)
	_hud.select(state.units_of(0)[5].id)
	assert_eq(_hud.ribbon.slots().size(), 15)
	assert_eq(_hud.ribbon.details("a/p1").members.get_child_count(), 4)
	# Slots that do not fit are reached with the arrows; what must fit is End turn and one chosen slot.
	var chosen := _hud.ribbon.slots()[1]
	var needed := (
		_hud.ribbon.needed_width()
		+ chosen.get_combined_minimum_size().x
		+ _hud.ribbon.details_of(chosen).get_combined_minimum_size().x
	)
	assert_true(needed < 1280.0, "%d px" % needed)


func test_the_buttons_do_what_the_old_bar_did() -> void:
	var pressed: Array[StringName] = []
	_hud.action_pressed.connect(func(id: StringName) -> void: pressed.append(id))
	for id: StringName in BattleHud.BUTTONS:
		_hud.button(id).pressed.emit()
		assert_true(_hud.button(id).text != "")
	assert_eq(pressed.size(), 5)
	assert_true(_hud.button(BattleHud.ACTION_SAVE).tooltip_text.contains("F5"))
	assert_false(_hud.button(BattleHud.ACTION_OBJECTIVES).visible)
	_hud.set_campaign("Take the hill")
	assert_true(_hud.button(BattleHud.ACTION_OBJECTIVES).visible)


func test_fire_support_button_shows_the_counter_and_the_reason() -> void:
	var button := _hud.button(BattleHud.ACTION_FIRE_SUPPORT)
	assert_false(button.visible, "hidden without missions at the start")
	_state.fire_support_left[0] = 2
	_hud.set_fire_support_start(2)
	_hud.refresh(_state)
	assert_true(button.visible and button.text.ends_with(" 2"))
	assert_false(button.disabled)
	_state.fire_support_left[0] = 1
	_state.fire_support_used_turn[0] = true
	_hud.refresh(_state)
	assert_true(button.disabled, "used this turn")
	assert_true(button.tooltip_text.contains(_t("FIRE SUPPORT ALREADY USED THIS TURN")))


func test_command_points_only_when_limited() -> void:
	_hud.refresh(_state)
	assert_eq(_hud.ribbon.points_text(), "")
	_state.set_command_points_per_turn([3, 3] as Array[int])
	_state.activate(_state.units_of(0)[0])
	_hud.refresh(_state)
	assert_eq(_hud.ribbon.points_text(), _t("Commands left: %d of %d") % [2, 3])


func test_units_without_points_left_count_as_done() -> void:
	_state.set_command_points_per_turn([1, 0] as Array[int])
	_state.activate(_state.units_of(0)[0])
	assert_false(UnitStatus.is_done(_state, _state.units_of(0)[0]))
	assert_true(UnitStatus.is_done(_state, _state.units_of(0)[1]))
	assert_false(UnitStatus.is_done(_state, _state.units_of(1)[0]))


func test_the_line_of_facts_tells_the_unit_or_the_ground() -> void:
	_hud.refresh(_state)
	_hud.show_facts(_state.units_of(1)[0], {})
	assert_true(_hud.facts_text().begins_with("T-72B3 · " + _t("enemy")), _hud.facts_text())
	var ground := TerrainPanelModel.build(_state.map.grid(), Vector2i.ZERO, -1.0, 0.0)
	_hud.show_facts(null, ground)
	assert_true(_hud.facts_text().contains(ground["elevation"]), _hud.facts_text())
	_hud.show_facts(null, {})
	assert_eq(_hud.facts_text(), "")
	_knowledge.enemy_hidden = true
	_hud.show_facts(_state.units_of(1)[0], {})
	assert_eq(_hud.facts_text(), "", "a hidden enemy")


func test_the_enemy_turn_is_told_and_summed_up() -> void:
	_hud.refresh(_state)
	var own := _state.units_of(0)[0]
	var enemy := _state.units_of(1)[0]
	_turn(1, 1)
	assert_true(_hud.is_enemy_moving())
	assert_false(_hud.ribbon.visible or _hud.minimap().visible, "ribbon and minimap make room")
	assert_eq(_hud.line.title, _t("Turn %d, %s is moving") % [1, _t("Russia")])
	for i in 3:
		_play(_shot(enemy, own, 1, 1))
	assert_eq(_hud.log_words().size(), 2)
	assert_true(_hud.notes().words()[0].begins_with("Rosomak 1"), "on the map as well")
	_turn(2, 0)
	assert_true(_hud.ribbon.visible and _hud.minimap().visible)
	assert_true(_hud.log_words().size() in [1, 2])
	assert_true(_hud.log_words()[0].contains("Rosomak 1"), "what was hit is still read")
	_play({"type": &"unit_moved", "unit_id": own.id})
	assert_eq(_hud.log_words().size(), 0, "until the player acts")


func test_the_enemy_turn_does_not_tell_how_it_ends() -> void:
	_state.set_objectives(Fixtures.objectives(8, [Vector2i(0, 0)], [0], []))
	_hud.refresh(_state)
	_state.set_objectives(Fixtures.objectives(8, [Vector2i(0, 0)], [1], []))  # taken in this turn
	_turn(1, 1)
	assert_eq(_hud.line.goals, [HudTimeLine.Goal.NATO] as Array[HudTimeLine.Goal])
	_turn(2, 0)
	assert_eq(_hud.line.goals, [HudTimeLine.Goal.RUSSIA] as Array[HudTimeLine.Goal])


func test_a_hidden_enemy_is_never_written() -> void:
	_hud.refresh(_state)
	_turn(1, 1)
	_knowledge.enemy_hidden = true
	_play(_shot(_state.units_of(1)[0], _state.units_of(0)[0], 1, 1))
	_play(_shot(_state.units_of(0)[0], _state.units_of(1)[0], 1, 1))
	var all := _hud.log_words() + _hud.notes().words()
	assert_eq(_hud.log_words().size(), 1)
	for words in all:
		assert_false(words.contains("T-72"), words)


func test_mission_line_click_opens_the_briefing() -> void:
	var fired := [false]
	_hud.mission_pressed.connect(func() -> void: fired[0] = true)
	_hud.set_campaign("Take the hill", "Battle of Suwalki")
	assert_eq(_hud.mission_line(), "Battle of Suwalki: Take the hill")
	var click := InputEventMouseButton.new()
	click.pressed = true
	click.button_index = MOUSE_BUTTON_LEFT
	_hud._on_mission_input(click)
	assert_true(fired[0])


func test_the_result_names_the_reason_and_leads_on() -> void:
	_state.set_objectives(Fixtures.objectives(8, [], [], [] as Array[VictoryCondition]))
	_state.turn = 8
	_state.finish(-1, &"turn_limit")
	_hud.refresh(_state)
	var screen := _hud.result_screen
	assert_eq(screen.model()["reason"], _t(BattleSummaryModel.DRAW_REASON) % 8)
	assert_true(screen.fight_again.visible and screen.change_setup.visible)
	assert_true(screen.main_menu.visible)
	assert_false(screen.report.visible)
	assert_true(_hud.report_button() == null, "not a campaign battle")
	var asked := [0]
	_hud.fight_again_pressed.connect(func() -> void: asked[0] += 1)
	screen.fight_again.pressed.emit()
	assert_eq(asked[0], 1)


func test_a_campaign_battle_leads_back_to_the_map() -> void:
	_hud.set_campaign("Take the hill")
	_state.finish(0, &"eliminated")
	_hud.refresh(_state)
	var screen := _hud.result_screen
	assert_eq(_hud.report_button(), screen.report)
	assert_true(screen.report.visible)
	assert_false(screen.fight_again.visible or screen.main_menu.visible)


func test_the_speed_of_movement_shows_only_while_units_move() -> void:
	var row := _hud.tempo_row()
	assert_false(row.visible)
	_hud.show_movement(3, 4)
	assert_true(row.visible)
	assert_eq(row.words(), _t("On the way: %d") % 3)
	var got: Array = []
	_hud.tempo_chosen.connect(func(tempo: int) -> void: got.append(tempo))
	_hud.skip_moves_pressed.connect(func() -> void: got.append("skip"))
	for i in GameSettings.TEMPOS.size():
		assert_eq(row.part_at(row.tempo_box(i).get_center()), i)
		row.press(i)
	var end := Vector2(row.custom_minimum_size.x - 2.0, 5.0)
	assert_eq(row.part_at(end), MovementTempoRow.SKIP)
	row.press(row.part_at(end))
	row.press(row.part_at(Vector2(1, 1)))
	assert_eq(got, [1, 4, 16, "skip"])
	_hud.show_movement(0, 4)
	assert_false(row.visible)
