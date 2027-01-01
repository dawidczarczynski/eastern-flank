extends TestCase
## Groups, selection and the queue of "Next" in the battle (TASK-361).

const Fixtures := preload("res://tests/fixtures.gd")

var state: GameState
var selection: BattleSelection


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(10), 2, 1)


func _unit(type: StringName, owner: int, x: int, y: int, platoon := "") -> Unit:
	var definition := load("res://data/units/%s.tres" % type) as UnitDefinition
	var unit := state.add_unit(owner, definition, Fixtures.at(Vector2i(x, y)))
	unit.platoon = platoon
	return unit


## Two platoons of Rosomaks with one of tanks between them, 4 each.
func _brigade() -> void:
	var types: Array[StringName] = [&"rosomak", &"m1a2_sepv3", &"rosomak"]
	for p in 3:
		for i in 4:
			_unit(types[p], 0, -8 + i, p - 2, "a/p%d" % p)
	selection = BattleSelection.new(state)


func _ids(platoon: int) -> Array[int]:
	var ids: Array[int] = []
	for unit in state.units_of(0):
		if unit.platoon == "a/p%d" % platoon:
			ids.append(unit.id)
	return ids


func _finish(ids: Array[int]) -> void:
	for id in ids:
		state.get_unit(id).end_movement()
		state.get_unit(id).has_attacked = true


func _next() -> String:
	return selection.next(0, BattleReadiness.read(state, BattleKnowledge.new(0)))


func test_platoons_are_groups_by_type_and_stay_so_after_losses() -> void:
	_brigade()
	var keys := func() -> Array:
		return selection.groups.of_player(0).map(
			func(g: BattleGroups.Group) -> String: return g.key
		)
	assert_eq(keys.call(), ["0:a/p0", "0:a/p2", "0:a/p1"], "the Rosomaks together")
	for id in _ids(0):
		state.get_unit(id).hp = 0
	assert_eq(keys.call(), ["0:a/p0", "0:a/p2", "0:a/p1"], "8 left, still platoons")


func test_few_units_and_those_without_a_platoon_are_their_own_group() -> void:
	for i in 4:
		_unit(&"rosomak", 0, i, 0, "a/p0")
	var groups := BattleGroups.new(state)
	assert_eq(groups.of_player(0).size(), 4)
	for i in 8:
		_unit(&"rosomak", 0, i - 6, 3, "a/p1" if i < 7 else "")
	assert_eq(groups.of_player(0).size(), 3, "two platoons and one alone")


func test_a_vehicle_is_picked_and_others_of_its_platoon_added() -> void:
	_brigade()
	var ids := _ids(1)
	selection.pick(ids[1])
	assert_eq(selection.ids(), [ids[1]] as Array[int])
	assert_true(selection.is_picked())
	selection.toggle(ids[3])
	assert_eq(selection.ids(), [ids[1], ids[3]] as Array[int])
	selection.toggle(ids[1])
	assert_eq(selection.ids(), [ids[3]] as Array[int])
	selection.toggle(ids[3])
	assert_eq(selection.ids(), ids, "the last one out: the platoon")
	selection.toggle(ids[0])
	assert_eq(selection.ids(), [ids[0]] as Array[int], "picked out of the whole platoon")
	var other := _ids(0)[0]
	selection.toggle(other)
	assert_eq(selection.ids(), [other] as Array[int], "never two platoons")


func test_back_goes_from_vehicles_to_the_platoon_to_nothing() -> void:
	_brigade()
	selection.pick(_ids(1)[0])
	assert_true(selection.back())
	assert_eq(selection.ids(), _ids(1))
	assert_true(selection.back())
	assert_eq(selection.ids(), [] as Array[int])
	assert_eq(selection.lead(), -1)
	assert_false(selection.back())


func test_lost_units_leave_the_selection() -> void:
	_brigade()
	var ids := _ids(1)
	selection.pick(ids[0])
	state.get_unit(ids[0]).hp = 0
	selection.prune()
	assert_eq(selection.ids(), ids.slice(1), "the rest of the platoon")
	for id in ids:
		state.get_unit(id).hp = 0
	selection.prune()
	assert_eq(selection.key, "")


func test_next_takes_first_who_can_fire_then_goes_round() -> void:
	_brigade()
	_unit(&"t72b3", 1, -2, -1)  # in range of the tanks, if of anybody
	state.ignore_line_of_sight = true
	_finish(_ids(0))
	for id in _ids(2):
		state.get_unit(id).has_attacked = true
	assert_eq(_next(), "0:a/p1", "the tanks can fire")
	selection.take(_next())
	assert_eq(_next(), "0:a/p2", "can still move")
	selection.take(_next())
	assert_eq(_next(), "0:a/p1", "round to the start")
	_finish(_ids(1))
	assert_eq(_next(), "", "the only one that can act is chosen")
	_finish(_ids(2))
	assert_eq(
		selection.queue(0, BattleReadiness.read(state, BattleKnowledge.new(0))), [] as Array[String]
	)


func test_a_platoon_that_is_left_waits_for_the_next_turn_or_a_click() -> void:
	_brigade()
	selection.take("0:a/p0")
	assert_true(selection.leave())
	assert_true(selection.is_left("0:a/p0"))
	assert_false(
		selection.queue(0, BattleReadiness.read(state, BattleKnowledge.new(0))).has("0:a/p0")
	)
	state.turn += 1
	assert_false(selection.is_left("0:a/p0"), "a new turn")
	selection.leave()
	selection.take("0:a/p0")
	assert_false(selection.is_left("0:a/p0"), "taken again")


func test_readiness_agrees_with_the_status_of_each_unit() -> void:
	_brigade()
	_unit(&"t72b3", 1, -2, -1)
	_finish(_ids(2))
	state.get_unit(_ids(1)[0]).end_movement()
	var readiness := BattleReadiness.read(state, BattleKnowledge.new(0))
	for unit in state.units_of(0):
		assert_eq(readiness.can_act(unit.id), not UnitStatus.is_done(state, unit))
		assert_eq(
			readiness.targets_of(unit.id).is_empty(),
			unit.has_attacked or AttackCommand.valid_targets(state, unit.id).is_empty()
		)
