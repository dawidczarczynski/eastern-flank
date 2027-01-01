extends TestCase
## The pure models behind the HUD v4 operational map (TASK-346g): attack forecast, clock times of a
## route, time line, forces.

const TANKS: Array[StringName] = [&"m1a2_sepv3", &"t72b3"]

var _locale: String


func before_all() -> void:
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")


func after_all() -> void:
	TranslationServer.set_locale(_locale)


## Plains q 0…19, r 0…2; own "f" (player 0) on (0, 0), enemy "e" (player 1) on (12, 1).
static func _state(enemy_companies := 3) -> OperationalState:
	var state := OperationalState.new()
	var grid := HexGrid.new()
	for q in 20:
		for r in 3:
			grid.set_terrain(Vector2i(q, r), Terrain.Type.PLAINS)
	state.grid = grid
	state.start_date = "2027-06-15"
	state.player_factions = [&"poland", &"russia"]
	state.formations.append(_formation(&"f", 0, Vector2i.ZERO, 3))
	state.formations.append(_formation(&"e", 1, Vector2i(12, 1), enemy_companies))
	return state


static func _formation(id: StringName, owner: int, coord: Vector2i, n: int) -> Formation:
	var f := Formation.new()
	f.id = id
	f.display_name = "NAME_%s" % id
	f.owner_id = owner
	f.coord = coord
	f.definition = FormationDefinition.new()
	f.definition.move_points = 8
	for i in n:
		f.companies.append(Formation.Company.new(TANKS[owner], 5, "%s/%d" % [id, i + 1]))
	return f


func test_an_enemy_attacks_only_where_it_can_come_in_one_turn() -> void:
	var state := _state()
	var own := state.get_formation(&"f")
	assert_eq(AttackForecast.attacker(state, own, Vector2i(0, 0)), null, "12 hexes away")
	assert_eq(AttackForecast.attacker(state, own, Vector2i(10, 1)).id, &"e")
	assert_eq(AttackForecast.attacker(state, own, Vector2i(11, 1)).id, &"e", "already next to it")


func test_the_strongest_of_the_possible_attackers_is_named() -> void:
	var state := _state()
	state.formations.append(_formation(&"big", 1, Vector2i(12, 2), 5))
	var own := state.get_formation(&"f")
	assert_eq(AttackForecast.attacker(state, own, Vector2i(10, 1)).id, &"big")


func test_the_forecast_leaves_the_state_alone_and_repeats() -> void:
	var state := _state()
	var rng := state.rng.state
	var before := JSON.stringify(state.snapshot())
	var own := state.get_formation(&"f")
	var enemy := state.get_formation(&"e")
	var share := AttackForecast.hold_share(state, enemy, own, Vector2i(10, 1))
	assert_eq(AttackForecast.hold_share(state, enemy, own, Vector2i(10, 1)), share)
	assert_eq(state.rng.state, rng)
	assert_eq(JSON.stringify(state.snapshot()), before)


func test_more_enemies_make_the_odds_worse() -> void:
	var weak := _state(1)
	var strong := _state(8)
	var at := Vector2i(10, 1)
	var good := AttackForecast.hold_share(
		weak, weak.get_formation(&"e"), weak.get_formation(&"f"), at
	)
	var bad := AttackForecast.hold_share(
		strong, strong.get_formation(&"e"), strong.get_formation(&"f"), at
	)
	assert_true(good > bad, "%f > %f" % [good, bad])


func test_odds_are_rounded_to_simple_ratios() -> void:
	assert_eq(AttackForecast.ratio(0.6), Vector2i(3, 2))
	assert_eq(AttackForecast.ratio(1.0), Vector2i(5, 1))
	assert_eq(AttackForecast.ratio(0.0), Vector2i(1, 5))
	assert_eq(AttackForecast.grade(0.6), &"good")
	assert_eq(AttackForecast.grade(0.5), &"even")
	assert_eq(AttackForecast.grade(0.3), &"poor")


func test_times_follow_the_move_points_spent() -> void:
	var state := _state()
	var own := state.get_formation(&"f")
	var preview := StaffMapRoute.preview_in_posture(state, own, Vector2i(3, 0), &"march")
	var marks := StaffMapArrivals.marks(state, own, preview, &"march")
	var budget := OperationalOrders.budget(own, OperationalPosture.find(&"march"))
	var minutes := ceili(float(preview["cost"]) / budget * 24.0) * 30
	assert_eq(marks[-1]["kind"], &"end")
	assert_eq(marks[-1]["hex"], Vector2i(3, 0))
	assert_eq(marks[-1]["text"], StaffMapArrivals.text(1, state.start_date, minutes))


func test_a_long_route_has_a_mark_at_the_end_of_each_turn() -> void:
	var state := _state()
	state.formations.remove_at(1)
	var own := state.get_formation(&"f")
	var preview := StaffMapRoute.preview_in_posture(state, own, Vector2i(16, 0), &"march")
	var marks := StaffMapArrivals.marks(state, own, preview, &"march")
	var stops := marks.filter(func(m: Dictionary) -> bool: return m["kind"] != &"middle")
	assert_eq(stops.size(), preview["turns"])
	assert_eq(marks[0]["kind"], &"middle")
	assert_eq(stops[0]["text"], "18:00")
	assert_eq(stops[1]["text"], "06:00")


func test_clock_texts() -> void:
	assert_eq(StaffMapArrivals.text(1, "2027-06-15", 360), "12:00")
	assert_eq(StaffMapArrivals.text(2, "2027-06-15", 720), "06:00")
	assert_eq(StaffMapArrivals.text(1, "2027-06-15", 3 * 720), "16 June, 18:00")
	assert_eq(StaffMapArrivals.text(2, "2027-06-15", 3 * 720), "17 June, 06:00")


func test_time_line_of_the_first_and_a_later_turn() -> void:
	var state := _state()
	var line := StaffMapTimeLineModel.build(state, 0)
	assert_eq(line["title"], "15 June, 06:00 to 18:00")
	assert_eq(line["current"], 1)
	assert_eq(line["day_steps"], [1, 3, 5, 7] as Array[int])
	assert_false(line["enemy_turn"])
	state.turn = 6
	line = StaffMapTimeLineModel.build(state, 1)
	assert_eq(line["title"], "17 June, 18:00 to 06:00")
	assert_eq(line["current"], 3)
	assert_eq(line["first_turn"], 4)
	assert_true(line["enemy_turn"])


func test_time_line_names_the_weather_of_the_turn() -> void:
	var state := _state()
	state.weather_seed = 3
	for turn in range(1, 7):
		state.turn = turn
		var word: String = StaffMapTimeLineModel.WEATHER[state.mood()]
		assert_eq(StaffMapTimeLineModel.build(state, 0)["weather"], word, "turn %d" % turn)


func test_time_line_shows_only_the_viewers_support() -> void:
	var state := _state()
	var package := SupportPackage.new()
	package.display_name = "Help"
	package.side = 0
	package.delay_turns = 4
	var support := SupportState.from_package(package)
	support.requested_turn = 1
	state.support.append(support)
	var events: Array[Dictionary] = StaffMapTimeLineModel.build(state, 0)["events"]
	assert_eq(events, [{"at": 5.0, "text": "Help"}] as Array[Dictionary])
	assert_eq((StaffMapTimeLineModel.build(state, 1)["events"] as Array).size(), 0)


func test_who_can_act_is_limited_by_orders_and_formations() -> void:
	var state := _state()
	assert_eq(StaffMapForcesModel.can_act(state, 0), Vector2i(1, 1))
	assert_eq(StaffMapForcesModel.can_act(state, 1), Vector2i(0, 1), "not their move")
	state.get_formation(&"f").order = FormationOrder.new(Vector2i(3, 0))
	assert_eq(StaffMapForcesModel.can_act(state, 0), Vector2i(0, 1))


func test_companies_are_grouped_by_type_and_losses_count() -> void:
	var formation := _formation(&"x", 0, Vector2i.ZERO, 2)
	formation.companies.append(Formation.Company.new(&"rosomak", 5, "x/3"))
	formation.companies[0].strength = 0
	var groups := StaffMapForcesModel.groups(formation)
	assert_eq(groups.size(), 2)
	assert_eq(groups[0]["unit"], &"m1a2_sepv3")
	assert_eq(groups[0]["companies"], 1)
	var units := StaffMapForcesModel.units(formation)
	assert_true(units.x > 0 and units.x < units.y)


func test_when_the_enemy_moves_next() -> void:
	var state := _state()
	assert_eq(StaffMapForcesModel.enemy_time_text(state, 0), "today")
	state.turn = 2
	assert_eq(StaffMapForcesModel.enemy_time_text(state, 0), "tonight")
	state.first_player = 1
	assert_eq(StaffMapForcesModel.enemy_time_text(state, 0), "tomorrow")
