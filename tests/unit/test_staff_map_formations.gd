extends TestCase
## Formation symbols and facts on the staff map (TASK-092b): view rules (StaffMapFormations),
## the viewer swap on a counter, translations of the shipped names, and a scene smoke test that
## builds the staff map with the shipped operation (one build shared by the scene tests).

const CSV_PATH := "res://assets/i18n/strings.csv"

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


func test_viewer_relation() -> void:
	assert_eq(StaffMapFormations.viewer_relation(0, 0), StaffMapFormations.OWN)
	assert_eq(StaffMapFormations.viewer_relation(1, 0), StaffMapFormations.ENEMY)
	assert_eq(StaffMapFormations.viewer_relation(1, 1), StaffMapFormations.OWN)
	assert_eq(StaffMapFormations.viewer_relation(0, 1), StaffMapFormations.ENEMY)


func test_strength_segments() -> void:
	var lit: Array[int] = []
	for strength in [40, 30, 20, 10]:
		lit.append(StaffMapFormations.lit_segments(strength, 40))
	assert_eq(lit, [5, 4, 3, 1] as Array[int])
	assert_eq(StaffMapFormations.lit_segments(0, 40), 0)
	assert_eq(StaffMapFormations.lit_segments(1, 40), 1, "anything left lights one")
	assert_eq(StaffMapFormations.lit_segments(18, 18), 5)


func test_designation() -> void:
	assert_eq(
		StaffMapFormations.designation("1st Mechanised Battalion", "15th Mechanised Brigade"),
		"1/15"
	)
	assert_eq(StaffMapFormations.designation("2nd MLRS Battalion", "1st Guards Tank Army"), "2/1")
	assert_eq(StaffMapFormations.designation("Recon", "11th Army Corps"), "11")
	assert_eq(StaffMapFormations.designation("3rd Battalion", ""), "3")


func test_viewer_from_args() -> void:
	var sides: Array[StringName] = [&"nato", &"russia"]
	assert_eq(StaffMapFormations.viewer_from_args(PackedStringArray(), sides), 0)
	assert_eq(StaffMapFormations.viewer_from_args(PackedStringArray(["--side=russia"]), sides), 1)
	assert_eq(StaffMapFormations.viewer_from_args(PackedStringArray(["--side=NATO"]), sides), 0)
	var reversed: Array[StringName] = [&"russia", &"nato"]
	assert_eq(StaffMapFormations.viewer_from_args(PackedStringArray(), reversed), 1)


func test_next_in_cycle() -> void:
	var ids: Array[StringName] = [&"a", &"b", &"c"]
	assert_eq(StaffMapFormations.next_in_cycle(ids, &""), &"a")
	assert_eq(StaffMapFormations.next_in_cycle(ids, &"b"), &"c")
	assert_eq(StaffMapFormations.next_in_cycle(ids, &"c"), &"a")
	assert_eq(StaffMapFormations.next_in_cycle([] as Array[StringName], &"a"), &"")


func test_swapping_the_viewer_swaps_the_shape() -> void:
	var formation := Operation.build(&"suwalki_gap", 1).formations[0]
	var symbol := StaffMapSymbol.new()
	symbol.setup(formation, 0)
	assert_true(symbol.is_own())
	symbol.set_viewer(formation.owner_id, 1)
	assert_false(symbol.is_own())
	assert_eq(symbol.owner_id, formation.owner_id, "the colour goes by the owner")
	symbol.free()


func test_shipped_formation_texts_are_translation_keys() -> void:
	var keys := {}
	var file := FileAccess.open(CSV_PATH, FileAccess.READ)
	file.get_csv_line()
	while not file.eof_reached():
		var row := file.get_csv_line()
		keys[row[0]] = true
	var state := Operation.build(&"suwalki_gap", 1)
	for formation in state.formations:
		for text in [formation.display_name, formation.parent, formation.definition.display_name]:
			assert_true(keys.has(text), "'%s' is not in the CSV" % text)
	for side_id in state.player_sides:
		assert_true(keys.has(SideDefinition.find(side_id).display_name), String(side_id))
	TranslationServer.set_locale("pl")
	assert_eq(tr("1st Mechanised Battalion"), "1. Batalion Zmechanizowany")
	TranslationServer.set_locale("en")


func test_scene_has_one_counter_per_formation() -> void:
	var state := _map.simulation().state
	assert_eq(state.formations.size(), 13)
	assert_eq(_map.counters().counter_count(), state.formations.size())
	for formation in state.formations:
		var node := _map.counters().get_node_or_null(String(formation.id))
		assert_true(node is StaffMapSymbol, String(formation.id))
	assert_true(_map.counters().shown_ids().size() > 0, "some counters on screen")


func test_scene_selecting_opens_no_facts() -> void:
	_map.select_formation(&"pl_mech_1")
	assert_eq(_map.hud().info_id(), &"", "a selection does not open the facts (TASK-151)")
	assert_true(_map.counters().counter(&"pl_mech_1").selected)
	assert_true(_map.open_info(&"pl_mech_1"))
	assert_eq(_map.hud().info_id(), &"pl_mech_1")
	_map.select_formation(&"")
	assert_eq(_map.hud().info_id(), &"pl_mech_1", "deselecting alone keeps them")
	assert_true(_map.close_info())
	assert_false(_map.counters().counter(&"pl_mech_1").selected)


func test_scene_click_picks_a_counter_and_empty_map_deselects() -> void:
	var shown := _map.counters().shown_ids()
	var id: StringName = shown[0]
	_map.click_at(_frame_centre(id))
	assert_eq(_map.selected_formation(), id)
	_map.open_info(id)
	_map.click_at(Vector2(-1000, -1000))
	assert_eq(_map.selected_formation(), &"")
	assert_eq(_map.hud().info_id(), &"", "a click on the bare map closes the facts")


func test_scene_viewer_swap() -> void:
	assert_true(_map.counters().counter(&"pl_mech_1").is_own())
	assert_false(_map.counters().counter(&"ru_mr_1").is_own())
	_map.set_viewer(1)
	assert_false(_map.counters().counter(&"pl_mech_1").is_own())
	assert_true(_map.counters().counter(&"ru_mr_1").is_own())
	assert_eq(_map.counters().own_ids().size(), 7)
	_map.set_viewer(0)
	assert_eq(_map.counters().own_ids().size(), 6)


func test_view_follows_the_side_to_play() -> void:
	var state := _map.simulation().state
	var mover := state.current_player
	_map.ai_side = -1  # hot-seat: no AI side, so the view follows the side to play
	_map.set_viewer(mover)
	_map.call(&"_on_turn_started", {"type": &"operational_turn_started", "player": 1 - mover})
	assert_eq(_map.viewer_player, 1 - mover, "hot-seat: the view moves to the bloc to play")
	_map.set_viewer(mover)


## Where the symbol of a formation is drawn and clicked (it floats over its place).
func _frame_centre(id: StringName) -> Vector2:
	var symbol := _map.counters().counter(id)
	return symbol.position + symbol.frame_rect().get_center()
