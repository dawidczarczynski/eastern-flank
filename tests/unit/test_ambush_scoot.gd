# gdlint: disable=max-public-methods
extends TestCase
## Ambush (reaction strike, counter bonus) and Scoot (TASK-081c, GDD "Unit orders").

const Fixtures := preload("res://tests/fixtures.gd")
## Just short of two tiles west: the cost counts whole navigation cells, so exactly 500 m is a
## little more than the 2 points of a Scoot.
const TWO_WEST := Vector2(-480, 0)

var sim: GameSimulation
var state: GameState
var events: Array[Dictionary] = []
var rejections: Array[String] = []


func before_each() -> void:
	events = []
	rejections = []
	_build(Fixtures.plains_grid(6))


func _build(grid: HexGrid, seed_value := 1) -> void:
	state = Fixtures.battle(grid, 2, seed_value)
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)


func _typed(definition: UnitDefinition, unit_class: StringName) -> UnitDefinition:
	definition.unit_class = unit_class
	return definition


func _inf(coord: Vector2i, owner := 0, attack := 4, defense := 2) -> Unit:
	return state.add_unit(
		owner, _typed(Fixtures.fighter(attack, defense, 10, 1), &"infantry"), Fixtures.at(coord)
	)


## An ambusher whose every shot hits: a strike deals exactly its HP.
func _sure_inf(coord: Vector2i, owner: int, max_hp: int) -> Unit:
	return state.add_unit(
		owner, _typed(Fixtures.sure_fighter(max_hp), &"infantry"), Fixtures.at(coord)
	)


func _tank(coord: Vector2i, owner := 0) -> Unit:
	return state.add_unit(owner, _typed(Fixtures.generic_tank(), &"tank"), Fixtures.at(coord))


## Rocket artillery (3 move points) hitting 3-8 hexes.
func _mlrs(coord: Vector2i, owner := 0) -> Unit:
	var definition := _typed(Fixtures.fighter(6, 1, 6), &"mlrs")
	Fixtures.set_range(definition, 8, 8, 3, UnitDefinition.FIRE_INDIRECT)
	return state.add_unit(owner, definition, Fixtures.at(coord))


func _types() -> Array:
	return events.map(func(e: Dictionary) -> StringName: return e["type"])


func _of_type(type: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in events:
		if e["type"] == type:
			result.append(e)
	return result


func _end_turns(count: int) -> void:
	for i in count:
		assert_true(sim.execute(EndTurnCommand.new()))


# --- data ---------------------------------------------------------------------------------


func test_order_data_and_class_lists() -> void:
	var ambush := OrderRules.definition(&"ambush")
	assert_eq(ambush.allowed_classes, [&"infantry"])
	assert_eq(ambush.attack_modifier, 1)
	var scoot := OrderRules.definition(&"scoot")
	assert_eq(scoot.allowed_classes, [&"mlrs"])
	assert_eq(scoot.move_budget, 2)
	assert_eq(OrderRules.orders_for(_inf(Vector2i(0, 0))), [&"blind_fire", &"ambush", &"dig_in"])
	assert_eq(OrderRules.orders_for(_mlrs(Vector2i(0, 1))), [&"blind_fire", &"scoot"])
	assert_eq(OrderRules.orders_for(_tank(Vector2i(0, 2))), [&"blind_fire", &"smoke", &"dig_in"])


# --- ambush order -------------------------------------------------------------------------


func test_ambush_applies_state_and_events() -> void:
	var unit := _inf(Vector2i(0, 0))
	assert_true(sim.execute(AmbushCommand.new(unit.id)))
	assert_true(unit.ambush)
	assert_true(unit.has_attacked)
	assert_true(unit.activated)
	assert_eq(unit.slot_order, &"ambush")
	assert_eq(unit.move_budget_left, 0)
	assert_eq(
		events[0],
		{
			"type": &"unit_order_issued",
			"unit_id": unit.id,
			"order": &"ambush",
			"target": unit.position
		}
	)
	assert_eq(state.snapshot()["units"][0]["ambush"], true)


func test_ambush_rejections() -> void:
	var unit := _inf(Vector2i(0, 0))
	var tank := _tank(Vector2i(0, 1))
	var mlrs := _mlrs(Vector2i(0, 2))
	var foe := _inf(Vector2i(1, 0), 1)
	assert_eq(AmbushCommand.new(tank.id).validate(state), "order_not_available")
	assert_eq(AmbushCommand.new(mlrs.id).validate(state), "order_not_available")
	assert_eq(AmbushCommand.new(99).validate(state), "unit_not_found")
	assert_eq(AmbushCommand.new(foe.id).validate(state), "not_your_unit")
	unit.ambush = true
	assert_eq(AmbushCommand.new(unit.id).validate(state), "already_ambushing")
	unit.ambush = false
	assert_true(sim.execute(AttackCommand.new(unit.id, foe.id)))
	assert_eq(AmbushCommand.new(unit.id).validate(state), "already_acted")


func test_ambush_needs_command_points() -> void:
	var unit := _inf(Vector2i(0, 0))
	var other := _inf(Vector2i(0, 1))
	state.set_command_points_per_turn([1, 1])
	assert_true(sim.execute(DigInCommand.new(other.id)))
	assert_eq(AmbushCommand.new(unit.id).validate(state), "no_command_points")


func test_dug_unit_keeps_dug_while_ambushing() -> void:
	var unit := _inf(Vector2i(0, 0))
	unit.dug = true
	assert_true(sim.execute(AmbushCommand.new(unit.id)))
	assert_true(unit.dug)
	assert_true(unit.ambush)


func test_availability() -> void:
	var unit := _inf(Vector2i(0, 0))
	var mlrs := _mlrs(Vector2i(0, 2))
	assert_eq(OrderRules.availability(state, unit.id, &"ambush"), {"enabled": true, "reason": ""})
	assert_eq(
		OrderRules.availability(state, mlrs.id, &"scoot"), {"enabled": false, "reason": "not_fired"}
	)
	assert_eq(
		OrderRules.availability(state, unit.id, &"scoot"),
		{"enabled": false, "reason": "order_not_available"}
	)


# --- counter bonus ------------------------------------------------------------------------


func test_ambush_counter_modifier_and_forecast() -> void:
	var attacker := _inf(Vector2i(0, 0))
	var defender := _inf(Vector2i(1, 0), 1)
	assert_eq(OrderRules.counter_modifier(defender), 0)
	assert_eq(AttackCommand.forecast(state, attacker, defender).counter_hit_on, 2)
	defender.ambush = true
	assert_eq(OrderRules.counter_modifier(defender), 1)
	var f := AttackCommand.forecast(state, attacker, defender)
	assert_eq(f.counter_hit_on, 3)
	# The attacker's own strike is unchanged.
	assert_eq(f.hit_on, 2)
	# A non-ambushing defender's counter keeps margin 2.
	attacker.ambush = true
	assert_eq(AttackCommand.forecast(state, defender, attacker).hit_on, 2)


func _counter_damage(seed_value: int, ambush: bool) -> int:
	events = []
	_build(Fixtures.plains_grid(3), seed_value)
	var attacker := _inf(Vector2i(0, 0))
	var defender := _inf(Vector2i(1, 0), 1)
	defender.ambush = ambush
	assert_true(sim.execute(AttackCommand.new(attacker.id, defender.id)))
	var total := 0
	for e in _of_type(&"unit_attacked"):
		if e["counter"]:
			total += e["damage"]
	return total


func test_ambushing_counter_hits_harder_with_the_same_rolls() -> void:
	var plain := 0
	var ambushed := 0
	for s in range(1, 21):
		var a := _counter_damage(s, false)
		var b := _counter_damage(s, true)
		assert_true(b >= a)
		plain += a
		ambushed += b
	assert_true(ambushed > plain)


# --- reaction strike ----------------------------------------------------------------------


func test_reaction_strike_on_a_mover_ending_adjacent() -> void:
	var mover := _inf(Vector2i(0, 0))
	var ambusher := _sure_inf(Vector2i(3, 0), 1, 3)
	ambusher.ambush = true
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_eq(mover.hp, 7)
	assert_eq(_types(), [&"unit_moved", &"unit_attacked", &"unit_order_cleared"])
	var hit := events[1]
	assert_eq(hit["attacker_id"], ambusher.id)
	assert_eq(hit["target_id"], mover.id)
	assert_eq(hit["damage"], 3)
	assert_eq(hit["shots"], 3)
	assert_eq(hit["reaction"], true)
	assert_eq(hit["counter"], false)
	assert_eq(hit["blind"], false)
	assert_eq(
		events[2],
		{
			"type": &"unit_order_cleared",
			"unit_id": ambusher.id,
			"order": &"ambush",
			"reason": &"spent"
		}
	)
	assert_false(ambusher.ambush)
	assert_false(ambusher.has_attacked)
	assert_false(ambusher.activated)
	# No counter by the mover.
	assert_eq(ambusher.hp, 3)


func test_reaction_strike_rolls_one_die_per_hp() -> void:
	var mover := _inf(Vector2i(0, 0))
	var ambusher := _inf(Vector2i(3, 0), 1)
	ambusher.hp = 4
	ambusher.ambush = true
	var probe := RandomNumberGenerator.new()
	probe.seed = state.rng.seed
	probe.state = state.rng.state
	for i in 4:
		probe.randi_range(1, 10)
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_eq(state.rng.state, probe.state)


func test_other_events_carry_reaction_false() -> void:
	var attacker := _inf(Vector2i(0, 0))
	var defender := _inf(Vector2i(1, 0), 1)
	assert_true(sim.execute(AttackCommand.new(attacker.id, defender.id)))
	for e in _of_type(&"unit_attacked"):
		assert_eq(e["reaction"], false)


func test_passing_by_does_not_trigger() -> void:
	var mover := _inf(Vector2i(0, 0))
	# In its range from the start: coming into it on the way would stop the mover (TASK-208).
	var ambusher := _sure_inf(Vector2i(0, 1), 1, 3)
	ambusher.ambush = true
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	var path: PackedVector2Array = events[0]["path"]
	var near := Geometry2D.get_closest_point_to_segment(ambusher.position, path[0], path[-1])
	assert_true(near.distance_to(ambusher.position) < 250.0, "passed within its reach")
	assert_eq(mover.hp, 10)
	assert_true(ambusher.ambush)
	assert_eq(_of_type(&"unit_attacked").size(), 0)


func test_friendly_mover_does_not_trigger() -> void:
	var mover := _inf(Vector2i(0, 0))
	var friend := _sure_inf(Vector2i(3, 0), 0, 3)
	friend.ambush = true
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_eq(mover.hp, 10)
	assert_true(friend.ambush)


func test_several_ambushers_strike_in_id_order() -> void:
	var mover := _inf(Vector2i(0, 0))
	var a := _sure_inf(Vector2i(3, 0), 1, 2)
	var b := _sure_inf(Vector2i(2, 1), 1, 3)
	a.ambush = true
	b.ambush = true
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	var hits := _of_type(&"unit_attacked")
	assert_eq(hits.size(), 2)
	assert_eq(hits[0]["attacker_id"], a.id)
	assert_eq(hits[1]["attacker_id"], b.id)
	assert_eq(mover.hp, 5)
	assert_false(a.ambush)
	assert_false(b.ambush)


func test_dead_mover_ends_the_command() -> void:
	var mover := _inf(Vector2i(0, 0))
	_inf(Vector2i(-3, 0))
	var a := _sure_inf(Vector2i(3, 0), 1, 10)
	var b := _sure_inf(Vector2i(2, 1), 1, 3)
	a.ambush = true
	b.ambush = true
	var hexes: Array[Vector2i] = [Vector2i(2, 0)]
	state.set_objectives(Fixtures.objectives(0, hexes, [1], []))
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_false(mover.is_alive())
	assert_eq(_types(), [&"unit_moved", &"unit_attacked", &"unit_order_cleared", &"unit_died"])
	assert_true(b.ambush)
	# A dead mover captures nothing.
	assert_eq(state.objective_owners[0], 1)


func test_reaction_kill_may_end_the_game() -> void:
	var mover := _inf(Vector2i(0, 0))
	var a := _sure_inf(Vector2i(3, 0), 1, 10)
	a.ambush = true
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_true(state.is_over())
	assert_eq(state.winner, 1)
	assert_eq(
		_types(),
		[&"unit_moved", &"unit_attacked", &"unit_order_cleared", &"unit_died", &"game_over"]
	)
	assert_false(a.ambush)


func test_reaction_ignores_command_points() -> void:
	var mover := _inf(Vector2i(0, 0))
	var a := _sure_inf(Vector2i(3, 0), 1, 3)
	a.ambush = true
	state.set_command_points_per_turn([1, 1])
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_eq(state.command_points, 0)
	assert_eq(mover.hp, 7)
	assert_eq(
		_types(),
		[&"unit_moved", &"command_points_changed", &"unit_attacked", &"unit_order_cleared"]
	)


func test_surviving_mover_captures_after_the_reaction() -> void:
	var mover := _inf(Vector2i(0, 0))
	var a := _sure_inf(Vector2i(3, 0), 1, 3)
	a.ambush = true
	var hexes: Array[Vector2i] = [Vector2i(2, 0)]
	state.set_objectives(Fixtures.objectives(0, hexes, [1], []))
	assert_true(sim.execute(MoveUnitCommand.new(mover.id, Fixtures.at(Vector2i(2, 0)))))
	assert_eq(_types().back(), &"objective_captured")
	assert_eq(state.objective_owners[0], 0)


# --- clearing -----------------------------------------------------------------------------


func test_ambush_clears_when_the_unit_moves() -> void:
	var unit := _inf(Vector2i(0, 0))
	unit.ambush = true
	unit.dug = true
	assert_true(sim.execute(MoveUnitCommand.new(unit.id, Fixtures.at(Vector2i(1, 0)))))
	assert_false(unit.ambush)
	assert_false(unit.dug)
	var cleared := _of_type(&"unit_order_cleared")
	assert_eq(cleared.size(), 2)
	assert_eq(cleared[0]["order"], &"dig_in")
	assert_eq(
		cleared[1],
		{"type": &"unit_order_cleared", "unit_id": unit.id, "order": &"ambush", "reason": &"moved"}
	)


func test_ambush_lasts_through_enemy_turn_and_clears_at_owner_turn_start() -> void:
	var unit := _inf(Vector2i(0, 0))
	assert_true(sim.execute(AmbushCommand.new(unit.id)))
	_end_turns(1)
	assert_true(unit.ambush)
	events = []
	_end_turns(1)
	assert_false(unit.ambush)
	var cleared := _of_type(&"unit_order_cleared")
	assert_eq(
		cleared,
		[
			{
				"type": &"unit_order_cleared",
				"unit_id": unit.id,
				"order": &"ambush",
				"reason": &"turn_started"
			}
		]
	)
	assert_eq(_types().find(&"turn_started") < _types().find(&"unit_order_cleared"), true)


# --- scoot --------------------------------------------------------------------------------


func test_scoot_after_firing_moves_and_marks() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	events = []
	assert_true(sim.execute(ScootCommand.new(gun.id, TWO_WEST)))
	assert_eq(gun.position, TWO_WEST)
	assert_true(gun.scoot_used)
	assert_eq(gun.move_budget_left, 0)
	assert_eq(_types(), [&"unit_order_issued", &"unit_moved"])
	assert_eq(
		events[0],
		{"type": &"unit_order_issued", "unit_id": gun.id, "order": &"scoot", "target": TWO_WEST}
	)
	assert_eq(events[1]["from"], Vector2.ZERO)
	assert_eq(events[1]["to"], TWO_WEST)
	assert_eq((events[1]["path"] as PackedVector2Array)[-1], TWO_WEST)
	assert_eq(state.snapshot()["units"][0]["scoot_used"], true)


func test_scoot_after_blind_fire() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(4, 0), 1)
	assert_true(sim.execute(BlindFireCommand.new(gun.id, foe.position)))
	assert_true(sim.execute(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0)))))


func test_scoot_costs_no_command_point() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	state.set_command_points_per_turn([1, 1])
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	events = []
	assert_true(sim.execute(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0)))))
	assert_false(_types().has(&"command_points_changed"))
	assert_eq(state.command_points, 0)


func test_scoot_rejections() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var inf := _inf(Vector2i(0, 3))
	var foe := _inf(Vector2i(5, 0), 1)
	_inf(Vector2i(0, -1))
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0))).validate(state), "not_fired")
	assert_eq(ScootCommand.new(99, Fixtures.at(Vector2i(-1, 0))).validate(state), "unit_not_found")
	assert_eq(
		ScootCommand.new(foe.id, Fixtures.at(Vector2i(5, 1))).validate(state), "not_your_unit"
	)
	assert_eq(
		ScootCommand.new(inf.id, Fixtures.at(Vector2i(0, 4))).validate(state), "order_not_available"
	)
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-3, 0))).validate(state), "unreachable")
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(0, 0))).validate(state), "unreachable")
	assert_eq(
		ScootCommand.new(gun.id, Fixtures.at(Vector2i(0, -1))).validate(state),
		"blocked_destination"
	)
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(20, 0))).validate(state), "unreachable")
	assert_true(sim.execute(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0)))))
	assert_eq(
		ScootCommand.new(gun.id, Fixtures.at(Vector2i(-2, 0))).validate(state), "already_scooted"
	)
	_end_turns(2)
	assert_false(gun.scoot_used)
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-2, 0))).validate(state), "not_fired")


func test_scoot_budget_ignores_the_units_own_movement_left() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	# Firing ended its movement; the Scoot still has its own budget of 2 points.
	assert_eq(gun.move_budget_left, 0)
	assert_true(sim.execute(ScootCommand.new(gun.id, TWO_WEST)))
	assert_eq(gun.position, TWO_WEST)
	assert_eq(gun.move_budget_left, 0)


func test_scoot_counts_terrain_cost() -> void:
	var grid := Fixtures.plains_grid(6)
	grid.set_terrain(Vector2i(-1, 0), Terrain.Type.FOREST)
	_build(grid)
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	# Plains + forest (2) = 3 points: beyond the budget of 2.
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-2, 0))).validate(state), "unreachable")
	assert_eq(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0))).validate(state), "")


func test_scoot_captures_an_objective() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	var hexes: Array[Vector2i] = [Vector2i(-1, 0)]
	state.set_objectives(Fixtures.objectives(0, hexes, [1], []))
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	events = []
	assert_true(sim.execute(ScootCommand.new(gun.id, Fixtures.at(Vector2i(-1, 0)))))
	assert_eq(_types().back(), &"objective_captured")
	assert_eq(state.objective_owners[0], 0)


func test_scoot_ending_next_to_an_ambusher_triggers_it() -> void:
	var gun := _mlrs(Vector2i(0, 0))
	var foe := _inf(Vector2i(5, 0), 1)
	var a := _sure_inf(Vector2i(-3, 0), 1, 2)
	a.position = TWO_WEST - Vector2(250, 0)
	a.ambush = true
	assert_true(sim.execute(AttackCommand.new(gun.id, foe.id)))
	assert_true(sim.execute(ScootCommand.new(gun.id, TWO_WEST)))
	assert_eq(gun.hp, 4)
	assert_false(a.ambush)


# --- codec and replay ---------------------------------------------------------------------


func test_codec_round_trip() -> void:
	var ambush := AmbushCommand.new(7)
	var scoot := ScootCommand.new(8, Fixtures.at(Vector2i(-3, 4)))
	assert_eq(ambush.to_dict(), {"type": "order_ambush", "unit_id": 7})
	assert_eq(
		scoot.to_dict(),
		{"type": "order_scoot", "unit_id": 8, "target": TacticalSpace.to_cm(scoot.target)}
	)
	var a: Variant = CommandCodec.from_dict(JSON.parse_string(JSON.stringify(ambush.to_dict())))
	var s: Variant = CommandCodec.from_dict(JSON.parse_string(JSON.stringify(scoot.to_dict())))
	assert_true(a is AmbushCommand)
	assert_eq((a as AmbushCommand).unit_id, 7)
	assert_true(s is ScootCommand)
	assert_eq((s as ScootCommand).unit_id, 8)
	assert_eq((s as ScootCommand).target, scoot.target)
	assert_eq(scoot.target, Fixtures.at(Vector2i(-3, 4)))
	assert_true(CommandCodec.from_dict({"type": "order_ambush"}) == null)
	assert_true(CommandCodec.from_dict({"type": "order_scoot", "unit_id": 1}) == null)
	assert_true(CommandCodec.from_dict({"type": "order_scoot", "target": [1, 2]}) == null)


func _scripted_run() -> Dictionary:
	events = []
	_build(Fixtures.plains_grid(6))
	var gun := _mlrs(Vector2i(-4, 0))
	var mover := _inf(Vector2i(0, 0))
	var ambusher := _inf(Vector2i(3, 0), 1)
	var script: Array[Dictionary] = [
		{"type": "end_turn"},
		{"type": "order_ambush", "unit_id": ambusher.id},
		{"type": "end_turn"},
		{
			"type": "move",
			"unit_id": mover.id,
			"target": TacticalSpace.to_cm(Fixtures.at(Vector2i(2, 0)))
		},
		{"type": "attack", "attacker_id": gun.id, "target_id": ambusher.id},
		{
			"type": "order_scoot",
			"unit_id": gun.id,
			"target": TacticalSpace.to_cm(Fixtures.at(Vector2i(-5, 1)))
		},
		{"type": "end_turn"},
	]
	for d in script:
		var command := CommandCodec.from_dict(JSON.parse_string(JSON.stringify(d)))
		assert_true(command != null)
		assert_true(sim.execute(command))
	assert_eq(
		_of_type(&"unit_attacked").filter(func(e: Dictionary) -> bool: return e["reaction"]).size(),
		1
	)
	return state.snapshot()


func test_scripted_match_with_ambush_and_scoot_is_deterministic() -> void:
	var a := _scripted_run()
	var b := _scripted_run()
	assert_eq(a, b)
