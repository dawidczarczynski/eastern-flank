extends TestCase
## The named weapons of the strike mode (TASK-141b, HUD v4: TASK-346h): the means list model (side,
## order, stock 0, km, interceptability words), the text helpers, the Strikes tab of the ribbon
## (slots, facts of the chosen one, salvo) and a smoke test of the heads the layer draws.

const Strikes := preload("res://tests/unit/test_strikes.gd")
const A1 := &"a1"

static var _previous_locale: String


func before_all() -> void:
	_previous_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_all() -> void:
	TranslationServer.set_locale(_previous_locale)


## A state that holds every shipped weapon; NATO stock as in the shipped operation (Storm Shadow
## and Tomahawk at 0), Russian stock everywhere.
static func _state() -> OperationalState:
	var state := Strikes._state(Strikes._definition())
	state.strike_means = StrikeMeansDefinition.shipped()
	for player in 2:
		state.strike_stock[player].clear()
		for id: StringName in state.strike_means:
			var means: StrikeMeansDefinition = state.strike_means[id]
			if means.usable_by(player):
				state.strike_stock[player][id] = 0 if means.side == 0 and id in _allied() else 5
	return state


static func _allied() -> Array[StringName]:
	return [&"storm_shadow", &"tomahawk"]


static func _ids(list: Array[Dictionary]) -> Array:
	return list.map(func(entry: Dictionary) -> Variant: return entry["id"])


# --- list model ---


func test_each_side_lists_only_its_own_weapons() -> void:
	var state := _state()
	var nato := _ids(StaffMapStrike.means_list(state, 0))
	var russia := _ids(StaffMapStrike.means_list(state, 1))
	assert_false(nato.has(&"iskander_m"), "no Iskander-M for NATO")
	assert_false(russia.has(&"jassm_er"))
	for id: StringName in [
		&"jassm_er", &"homar_k", &"atacms", &"prsm", &"warmate", &"storm_shadow"
	]:
		assert_true(nato.has(id), "NATO has %s" % id)
	assert_eq(nato.size(), 7, str(nato))
	for id: StringName in [&"iskander_m", &"kinzhal", &"kalibr", &"kh101", &"geran_2"]:
		assert_true(russia.has(id), "Russia has %s" % id)
	assert_eq(russia.size(), 5, str(russia))


func test_order_is_stock_first_then_range_descending_then_id() -> void:
	var list := StaffMapStrike.means_list(_state(), 0)
	assert_eq(
		_ids(list),
		[&"jassm_er", &"prsm", &"atacms", &"homar_k", &"warmate", &"tomahawk", &"storm_shadow"]
	)
	for entry in list:
		assert_eq(entry["enabled"], entry["stock"] > 0)
	assert_false(list[5]["enabled"], "Tomahawk is listed greyed, not hidden")
	assert_false(list[6]["enabled"])
	var state := _state()
	state.strike_stock[0][&"storm_shadow"] = 2
	assert_eq(StaffMapStrike.means_list(state, 0)[1]["id"], &"storm_shadow", "stock sorts up")


func test_entry_carries_the_card_data() -> void:
	var jassm: Dictionary = StaffMapStrike.means_list(_state(), 0)[0]
	assert_eq(jassm["name"], "JASSM-ER")
	assert_eq(jassm["designation"], "AGM-158B")
	assert_eq(jassm["class_text"], "Cruise")
	assert_eq(jassm["glyph"], &"missile")
	assert_eq(jassm["range_km"], jassm["range_hexes"] * 5)
	assert_eq(jassm["range_text"], "925 km", "always km, no whole-map text")
	var atacms: Dictionary = StaffMapStrike.means_list(_state(), 0)[2]
	assert_eq(atacms["range_text"], "300 km")
	assert_eq(atacms["glyph"], &"ballistic")


func test_range_and_interceptability_words() -> void:
	assert_eq(StaffMapStrike.range_text(60), "300 km")
	assert_eq(StaffMapStrike.range_text(120), "600 km")
	assert_eq(StaffMapStrike.range_text(500), "2500 km")
	assert_eq(StaffMapStrike.intercept_text(50), "hard to intercept")
	assert_eq(StaffMapStrike.intercept_text(51), "normal")
	assert_eq(StaffMapStrike.intercept_text(110), "normal")
	assert_eq(StaffMapStrike.intercept_text(111), "easy to intercept")
	assert_eq(StaffMapStrike.intercept_word(45), "hard")
	assert_eq(StaffMapStrike.intercept_word(150), "easy")


# --- texts ---


func test_toast_and_reason_use_the_weapon_name() -> void:
	var state := _state()
	var event := {
		"type": &"strike_resolved",
		"player": 1,
		"means": &"iskander_m",
		"target": A1,
		"count": 2,
		"intercepted": 0,
		"hits": 2,
		"misses": 0,
		"damage_dealt": 0,
		"target_destroyed": false,
	}
	assert_true(StaffMapStrikeText.resolved(state, event).begins_with("Iskander-M ×2 on "))
	assert_eq(
		StaffMapStrike.reason_text(state, 0, A1, &"iskander_m", "out_of_range"),
		"Out of range of Iskander-M"
	)


# --- the Strikes tab ---


## [the ribbon (in the tree, free it), the page shown on it].
func _page(state: OperationalState, chosen := &"jassm_er", limit := 4) -> Array:
	var ribbon := HudRibbon.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(ribbon)
	var page := StaffMapStrikePage.new()
	page.show_weapons(StaffMapStrike.means_list(state, 0), chosen, 2, limit, 1, true)
	page.enter(ribbon)
	return [ribbon, page]


func test_slots_follow_the_list_and_say_how_many_are_left() -> void:
	var made := _page(_state())
	var page: StaffMapStrikePage = made[1]
	assert_eq(page.weapon_ids().size(), 7)
	assert_eq(page.slot(&"jassm_er").caption, "JASSM-ER 5")
	assert_false(page.slot(&"jassm_er").used_up)
	assert_eq(page.slot(&"tomahawk").caption, "Tomahawk 0")
	assert_true(page.slot(&"tomahawk").used_up)
	assert_eq(page.end_text(), "1 strike left")
	page.leave()
	(made[0] as Node).free()


func test_a_click_picks_also_a_weapon_with_none_left() -> void:
	var made := _page(_state())
	var page: StaffMapStrikePage = made[1]
	var picks: Array[StringName] = []
	page.weapon_picked.connect(func(id: StringName) -> void: picks.append(id))
	page.slot_chosen(page.slot(&"atacms"))
	page.slot_chosen(page.slot(&"tomahawk"))
	assert_eq(picks, [&"atacms", &"tomahawk"] as Array[StringName])
	page.leave()
	(made[0] as Node).free()


func test_the_chosen_weapon_shows_its_facts_and_the_salvo() -> void:
	var made := _page(_state(), &"atacms")
	var page: StaffMapStrikePage = made[1]
	assert_true(page.slot(&"atacms").button_pressed)
	assert_false(page.slot(&"jassm_er").button_pressed)
	var beside := page.details(&"atacms")
	assert_eq((beside.range_fact.get_child(1) as Label).text, "300 km")
	assert_true((beside.accuracy.get_child(1) as Label).text.ends_with("%"))
	assert_eq(beside.salvo.text, "Fire 2 at once")
	var steps: Array[int] = []
	page.salvo_stepped.connect(func(delta: int) -> void: steps.append(delta))
	beside.more.pressed.emit()
	beside.fewer.pressed.emit()
	assert_eq(steps, [1, -1] as Array[int])
	page.show_weapons(StaffMapStrike.means_list(_state(), 0), &"atacms", 4, 4, 1, true)
	assert_true(beside.more.disabled, "the salvo limit")
	page.show_weapons(StaffMapStrike.means_list(_state(), 0), &"atacms", 1, 4, 1, true)
	assert_true(beside.fewer.disabled)
	page.leave()
	(made[0] as Node).free()


func test_a_weapon_with_none_left_says_why_it_can_not_be_used() -> void:
	var made := _page(_state(), &"tomahawk", 0)
	var beside := (made[1] as StaffMapStrikePage).details(&"tomahawk")
	assert_eq(beside.note.text, "None left. No more will come.", "this state has no packages")
	assert_false(beside.stepper.visible)
	(made[1] as StaffMapStrikePage).leave()
	(made[0] as Node).free()


func test_none_left_says_what_really_brings_more() -> void:
	var state := Operation.build(&"suwalki_gap", 7)
	assert_eq(
		StaffMapStrike.empty_text(state, 0, &"tomahawk"), "None left. Only allies can send more."
	)
	assert_eq(StaffMapStrike.empty_text(state, 0, &"atacms"), "None left. No more will come.")
	assert_eq(StaffMapStrike.empty_text(state, 0, &"jassm_er"), "None left. 4 more come each turn.")
	assert_eq(StaffMapStrike.empty_text(state, 1, &"kh101"), "None left. 3 more come each turn.")
	state.strike_resupply[0][&"jassm_er"] = 1
	assert_eq(
		StaffMapStrike.empty_text(state, 0, &"jassm_er"), "None left. 1 more comes each turn."
	)
	for support in state.support:
		support.delivered = true
	assert_eq(StaffMapStrike.empty_text(state, 0, &"tomahawk"), "None left. No more will come.")


func test_no_strikes_left_stands_in_place_of_the_salvo() -> void:
	var made := _page(_state(), &"atacms")
	var page: StaffMapStrikePage = made[1]
	page.show_weapons(StaffMapStrike.means_list(_state(), 0), &"atacms", 1, 4, 0, true)
	var beside := page.details(&"atacms")
	assert_eq(beside.note.text, "No strikes left this turn")
	assert_false(beside.stepper.visible)
	page.show_weapons(StaffMapStrike.means_list(_state(), 0), &"atacms", 1, 4, 1, true)
	assert_true(beside.stepper.visible)
	assert_eq(beside.note.text, "Click a target on the map")
	page.leave()
	(made[0] as Node).free()


func test_the_tooltip_keeps_what_the_old_card_said() -> void:
	var jassm: Dictionary = StaffMapStrike.means_list(_state(), 0)[0]
	var words := StaffMapStrikePage.hint(jassm)
	assert_true(words.contains("AGM-158B, cruise"), words)
	assert_true(words.contains("For air defence: "), words)
	assert_true(words.contains("At most %d at once" % jassm["max_salvo"]), words)
	assert_true(words.contains(" m"), "real size: " + words)


func test_every_shipped_weapon_has_a_drawing() -> void:
	for id in StrikeMeansDefinition.SHIPPED:
		assert_true(WeaponBlueprint.side_size(id, 15.0, 44.0).x > 0.0, "drawing of %s" % id)


# --- the layer: one head per flying missile, no node per missile ---


func _layer(state: OperationalState, means: StringName, count: int) -> Array:
	var layer := StaffMapStrikeLayer.new()
	var trail := StaffMapStrikeTrail.new()
	layer.setup(
		StaffMapPalette.new(), func(hex: Vector2i) -> Vector2: return Vector2(hex) * 40.0, trail
	)
	var coord := state.get_installation(A1).coord
	(
		trail
		. on_event(
			state,
			0,
			{
				"type": &"strike_launched",
				"player": 0,
				"means": means,
				"count": count,
				"target": A1,
				"coord": coord,
				"class_id": &"airfield",
			}
		)
	)
	(
		trail
		. on_event(
			state,
			0,
			{
				"type": &"strike_resolved",
				"player": 0,
				"means": means,
				"target": A1,
				"count": count,
				"intercepted": 0,
				"hits": count,
				"misses": 0,
			}
		)
	)
	for trace in trail.traces:
		trace["duration"] = 2.0  # all missiles of the salvo in the air at once
	return [layer, trail]


func test_salvo_heads_are_drawn_without_extra_nodes() -> void:
	var state := _state()
	for case: Array in [[&"kalibr", 4, 4], [&"geran_2", 6, 6], [&"geran_2", 16, 6]]:
		var made := _layer(state, case[0], case[1])
		var layer: StaffMapStrikeLayer = made[0]
		var trail: StaffMapStrikeTrail = made[1]
		assert_eq(layer.get_child_count(), 0)
		assert_eq(layer.heads().size(), 0, "nothing flies before the clock runs")
		trail.clock = StaffMapLauncherMarker.LEAD_IN_SECONDS + 1.5  # the whole salvo is up
		var heads := layer.heads()
		assert_eq(heads.size(), case[2], "%s x%d" % [case[0], case[1]])
		assert_eq(layer.get_child_count(), 0, "no node per missile")
		assert_eq(
			(heads[0]["look"] as StrikeWeaponLook).glyph, StrikeWeaponLook.for_means(case[0]).glyph
		)
		trail.clock = 5.0
		assert_eq(layer.heads().size(), 0, "after impact the heads are gone")
		layer.free()


func test_weapon_without_a_look_still_flies_with_the_default() -> void:
	var made := _layer(_state(), &"home_made", 2)
	var trail: StaffMapStrikeTrail = made[1]
	trail.clock = StaffMapLauncherMarker.LEAD_IN_SECONDS + 0.6
	assert_eq((made[0] as StaffMapStrikeLayer).heads().size(), 2)
	(made[0] as StaffMapStrikeLayer).free()


func test_faint_trace_keeps_the_weapon_arc() -> void:
	var made := _layer(_state(), &"iskander_m", 1)
	var layer: StaffMapStrikeLayer = made[0]
	var trail: StaffMapStrikeTrail = made[1]
	trail.clock = 5.0
	var trace := trail.traces[0]
	var points := layer._points(trace, 1.0)
	var chord_mid := (points[0] + points[points.size() - 1]) / 2.0
	var apex := chord_mid.y - points[points.size() / 2].y
	assert_true(apex > 0.0, "the arc is still bowed upward when the trace is faint")
	layer.free()


# --- the words beside a target ---


func test_the_words_stand_where_no_symbol_is_and_inside_the_screen() -> void:
	var block := StaffMapAimBlock.new()
	var model := {"ok": true, "raise": false, "title": "45 % hit", "rows": [], "warnings": []}
	block.present(model, true)
	var clear := Rect2(0, 70, 1280, 560)
	var target := Vector2(600, 350)
	var none: Array[Rect2] = []
	block.place(target, clear, none)
	var free := Rect2(block.position, block.size)
	assert_true(free.position.x > target.x and free.position.y < target.y, "at the upper right")
	var symbol := Rect2(free.position, Vector2(40, 40))
	block.place(target, clear, [symbol] as Array[Rect2])
	assert_false(Rect2(block.position, block.size).intersects(symbol), "clear of the symbol")
	block.place(Vector2(1270, 80), clear, none)
	assert_true(clear.encloses(Rect2(block.position, block.size)), "whole on the screen")
	block.follow(Vector2(1260, 90))
	assert_eq(block.position.x, block.position.round().x)
	block.free()
