extends TestCase
## TASK-345d: the skirmish data and the BattleSetup builder.

const Fixtures := preload("res://tests/fixtures.gd")
const PLACES: Array[StringName] = [&"szurpily", &"augustow", &"kuznica"]
const MISSIONS: Array[StringName] = [&"attack", &"defend", &"meet"]
const SIDES: Array[StringName] = [&"poland", &"russia"]
## Projected (EPSG:32634) metres of Lake Szurpily and the village of Kuznica.
const SZURPILY_LAKE := Vector2(623527, 6010658)
const KUZNICA := Vector2(675711, 5932552)

## "side/place/mission" -> BattleSetup, built once (a build loads the tactical layer).
static var _setups := {}


func after_all() -> void:
	_setups = {}


static func _brigade(id: StringName) -> Brigade:
	return ReadyBrigades.shipped().find(id).brigade()


static func _largest(side: StringName) -> Brigade:
	return _brigade(&"pl_town_fighters" if side == &"poland" else &"ru_tank_fist")


static func _build(
	side: StringName, place: StringName, mission: StringName, seed_value := 5
) -> BattleSetup:
	var other := SkirmishSettings.shipped().enemy_of(side)
	return Skirmish.build(side, place, mission, 350, _largest(side), _largest(other), seed_value)


static func _setup(side: StringName, place: StringName, mission: StringName) -> BattleSetup:
	var key := "%s/%s/%s" % [side, place, mission]
	if not _setups.has(key):
		_setups[key] = _build(side, place, mission)
	return _setups[key]


static func _map(setup: BattleSetup) -> TacticalMap:
	var layer := TacticalLayer.find(setup.map_id)
	return TacticalMap.from_grid(
		layer.region_grid(setup.map_region), null, layer.metres_per_world_unit()
	)


func test_settings_hold_the_places_missions_and_limits() -> void:
	var settings := SkirmishSettings.shipped()
	assert_eq(settings.problem(), "")
	assert_eq(settings.places.map(func(p: SkirmishPlace) -> StringName: return p.id), PLACES)
	assert_eq(settings.missions.map(func(m: SkirmishMission) -> StringName: return m.id), MISSIONS)
	assert_eq(settings.sides, SIDES)
	assert_eq(settings.limits, [250, 350] as Array[int])
	var hexes := [[17, 31, 18, 31], [19, 39, 20, 39], [19, 49, 20, 49]]
	for i in 3:
		var place := settings.places[i]
		assert_eq(place.west_hex, Vector2i(hexes[i][0], hexes[i][1]))
		assert_eq(place.east_hex, Vector2i(hexes[i][2], hexes[i][3]))


func test_the_setup_has_the_skirmish_rules() -> void:
	for mission in MISSIONS:
		var setup := _setup(&"poland", &"szurpily", mission)
		assert_true(setup.vehicle_level)
		assert_eq(setup.unit_cap, 60)
		assert_eq(setup.seed, 5)
		assert_eq(setup.map_id, &"suwalki_tactical")
		assert_eq(setup.map_region.size, Vector2i(40, 30))
		assert_eq(setup.operation_name, "Szurpiły Lakes")
		assert_eq(setup.objectives.turn_limit, ContactSettings.shipped().turn_limit)
		assert_eq(setup.objectives.turn_limit, 12)
		assert_eq(setup.objectives.radius_m, 125)
		for side in setup.conditions:
			assert_eq(side.command_points, 0)
			assert_eq(side.fire_support, 0)
			assert_eq(side.position_bonus, 0)


func test_companies_come_from_the_brigades() -> void:
	var setup := _setup(&"poland", &"szurpily", &"attack")
	for player in 2:
		var side := setup.factions[player]
		var expected := _largest(side).battle_companies(player, "skirmish_%d" % player)
		var got := setup.companies.filter(
			func(c: BattleSetup.Company) -> bool: return c.player == player
		)
		assert_eq(got.size(), expected.size())
		for i in got.size():
			assert_eq(got[i].unit_type, expected[i].unit_type)
			assert_eq(got[i].strength, expected[i].strength)
			assert_eq(got[i].ref, expected[i].ref)
			assert_true(got[i].detachment)


func test_attack_and_defend_set_players_attacker_and_missions() -> void:
	for side in SIDES:
		var other := SkirmishSettings.shipped().enemy_of(side)
		var attack := _setup(side, &"szurpily", &"attack")
		assert_eq(attack.factions, [side, other] as Array[StringName])
		assert_eq(attack.attacker, 0)
		assert_eq(attack.missions[0].task, &"attack")
		assert_eq(attack.missions[1].task, &"defend")
		assert_eq(SkirmishSettings.shipped().mission(&"attack").player_index(), 0)
		var defend := _setup(side, &"szurpily", &"defend")
		assert_eq(defend.factions, [other, side] as Array[StringName])
		assert_eq(defend.attacker, 0)
		assert_eq(defend.missions[1].task, &"defend")
		assert_eq(SkirmishSettings.shipped().mission(&"defend").player_index(), 1)
		for setup: BattleSetup in [attack, defend]:
			assert_eq(setup.objectives.initial_owners, [1, 1] as Array[int])
			var kinds := setup.objectives.conditions.map(
				func(c: VictoryCondition) -> Array: return [c.kind, c.player, c.points.size()]
			)
			assert_eq(
				kinds,
				[
					[VictoryCondition.Kind.TAKE_HEXES, 0, 2],
					[VictoryCondition.Kind.HOLD_HEXES, 1, 2],
					[VictoryCondition.Kind.ELIMINATE, -1, 0],
				]
			)


func test_meet_has_neutral_goals_and_no_attacker() -> void:
	var setup := _setup(&"russia", &"szurpily", &"meet")
	assert_eq(setup.factions, [&"russia", &"poland"] as Array[StringName])
	assert_eq(setup.attacker, -1)
	assert_eq(setup.missions[0].task, &"meet")
	assert_eq(setup.missions[1].task, &"meet")
	assert_eq(setup.objectives.initial_owners, [-1, -1] as Array[int])
	var first := setup.objectives.conditions[0]
	assert_eq(first.kind, VictoryCondition.Kind.HOLD_MOST)
	assert_eq(first.player, -1)
	assert_eq(first.points, setup.objectives.points)


func test_goals_are_north_and_south_on_passable_ground() -> void:
	for place in PLACES:
		var setup := _setup(&"poland", place, &"meet")
		var map := _map(setup)
		var centre := map.hex_centre(MapTiles.offset_to_axial(20, 15))
		var goals := setup.objectives.points
		assert_eq(goals.size(), 2)
		assert_true(goals[0].distance_to(goals[1]) >= 2000.0, str(goals))
		for i in 2:
			assert_true(map.passable_at(goals[i]), "%s %d" % [place, i])
			var target := centre + Vector2(0.0, -1500.0 if i == 0 else 1500.0)
			assert_true(goals[i].distance_to(target) <= 500.0, "%s %d %s" % [place, i, goals[i]])


func test_sides_deploy_in_their_thirds_and_the_defender_around_the_goals() -> void:
	for side in SIDES:
		for mission in MISSIONS:
			var setup := _setup(side, &"szurpily", mission)
			var map := _map(setup)
			var west_edge := map.hex_centre(MapTiles.offset_to_axial(0, 0)).x
			var width := map.hex_centre(MapTiles.offset_to_axial(39, 1)).x - west_edge
			var goal_index := 0
			for company in setup.companies:
				var label := "%s %s %s" % [side, mission, company.ref]
				var defends := setup.attacker >= 0 and company.player != setup.attacker
				if defends:
					var goal := setup.objectives.points[goal_index % 2]
					goal_index += 1
					assert_true(
						company.position.distance_to(goal) <= 1300.0,
						"%s %f" % [label, company.position.distance_to(goal)]
					)
					assert_false(setup.objectives.points.has(company.position), label)
				else:
					var share := (company.position.x - west_edge) / width
					var west := setup.factions[company.player] == &"poland"
					assert_true(share <= 0.34 if west else share >= 0.66, "%s %f" % [label, share])


func test_each_third_of_every_cut_is_half_passable_and_holds_the_named_ground() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	for place in PLACES:
		var setup := _setup(&"poland", place, &"meet")
		var grid := layer.region_grid(setup.map_region)
		var counts := [0, 0, 0]
		var open := [0, 0, 0]
		var forest := 0
		for r in 30:
			for c in 40:
				var t := grid.get_terrain(MapTiles.offset_to_axial(c, r))
				var third := mini(int(c * 3 / 40.0), 2)
				counts[third] += 1
				if t != Terrain.Type.WATER and Terrain.move_cost(t) != Terrain.IMPASSABLE:
					open[third] += 1
				if t == Terrain.Type.FOREST:
					forest += 1
		for i in 3:
			assert_true(open[i] * 2 >= counts[i], "%s third %d" % [place, i])
		if place == &"augustow":
			assert_true(forest > 600, "Augustow Forest: %d of 1200" % forest)
		else:
			var landmark := SZURPILY_LAKE if place == &"szurpily" else KUZNICA
			var wanted := Terrain.Type.WATER if place == &"szurpily" else Terrain.Type.URBAN
			var tile := layer.projected_to_offset(landmark.x, landmark.y)
			assert_true(setup.map_region.has_point(tile), "%s %s" % [place, tile])
			var found := false
			for dy in range(-3, 4):
				for dx in range(-3, 4):
					var local := tile + Vector2i(dx, dy) - setup.map_region.position
					var axial := MapTiles.offset_to_axial(local.x, local.y)
					found = found or (grid.has_tile(axial) and grid.get_terrain(axial) == wanted)
			assert_true(found, "%s: no %s at the landmark" % [place, wanted])


func test_same_choices_and_seed_give_the_same_battle() -> void:
	var a := _setup(&"poland", &"kuznica", &"attack")
	var b := _build(&"poland", &"kuznica", &"attack")
	assert_eq(a.to_dict(), b.to_dict())
	assert_eq(Scenario.from_setup(a).snapshot(), Scenario.from_setup(b).snapshot())
	var c := _build(&"poland", &"kuznica", &"attack", Skirmish.next_seed(5))
	assert_true(c.seed != a.seed)
	assert_eq(Skirmish.next_seed(5), c.seed)


func test_any_with_the_same_seed_draws_the_same_brigade() -> void:
	for limit: int in [250, 350]:
		var pick := BrigadeDraw.draw(&"russia", limit, 77, 1)
		assert_eq(BrigadeDraw.draw(&"russia", limit, 77, 1).id, pick.id)
		assert_true(
			(
				Skirmish.build(
					&"poland",
					&"szurpily",
					&"attack",
					limit,
					_brigade(&"pl_balanced_250"),
					pick.brigade(),
					77
				)
				!= null
			)
		)


func test_a_setup_from_the_builder_starts_with_unlimited_orders() -> void:
	var state := Scenario.from_setup(_setup(&"poland", &"szurpily", &"meet"))
	assert_true(state != null)
	assert_eq(state.command_points_per_turn, [0, 0] as Array[int])
	assert_eq(state.fire_support_left, [0, 0] as Array[int])
	assert_eq(state.objective_owners, [-1, -1] as Array[int])


func test_a_brigade_that_may_not_fight_gives_no_battle() -> void:
	var own := _largest(&"poland")
	var enemy := _largest(&"russia")
	var empty := Brigade.create(&"poland")
	for entry: Array in [[250, own, enemy], [350, enemy, own], [350, empty, enemy]]:
		var setup := Skirmish.build(&"poland", &"kuznica", &"meet", entry[0], entry[1], entry[2], 5)
		assert_true(setup == null, "%d points, %s" % [entry[0], entry[1].faction])
	assert_true(Skirmish.build(&"poland", &"nowhere", &"meet", 350, own, enemy, 5) == null)


func test_the_weather_comes_from_the_seed() -> void:
	var seen := {}
	for seed_value in 12:
		var picked := BattleMood.pick(BattleMood.NAMES, seed_value, 0)
		seen[picked] = true
	assert_true(seen.size() > 2)
	var setup := _setup(&"poland", &"kuznica", &"meet")
	assert_eq(setup.mood, BattleMood.pick(BattleMood.NAMES, setup.seed, 0))
