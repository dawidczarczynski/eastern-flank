extends TestCase
## TASK-345d: the `hold_most` victory condition (the meeting engagement of a skirmish) and the AI
## going for neutral goals.

const Fixtures := preload("res://tests/fixtures.gd")
const NORTH := Vector2i(0, -5)
const SOUTH := Vector2i(0, 5)
const HOMES: Array[Vector2i] = [Vector2i(-10, 0), Vector2i(10, 0)]

var state: GameState
var sim: GameSimulation


func before_each() -> void:
	var grid := Fixtures.plains_grid(15)
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	state = Fixtures.battle(grid, 2, 1)
	var goals: Array[Vector2i] = [NORTH, SOUTH]
	var owners: Array[int] = [-1, -1]
	var conditions: Array[VictoryCondition] = [
		Fixtures.condition(VictoryCondition.Kind.HOLD_MOST, -1, goals),
		Fixtures.condition(VictoryCondition.Kind.ELIMINATE, -1),
	]
	state.set_objectives(Fixtures.objectives(12, goals, owners, conditions))
	sim = GameSimulation.new(state)


func _units() -> void:
	for player in 2:
		state.add_unit(player, Fixtures.fighter(4, 2), Fixtures.at(HOMES[player]))


## Ends turns until the battle is over or `turns` full turns passed.
func _end_turns(turns: int) -> void:
	for i in turns * 2:
		if state.winner != -1 or state.end_reason != &"":
			return
		assert_true(sim.execute(EndTurnCommand.new()), "end turn %d" % i)


func _play_to_the_limit(owners: Array[int]) -> void:
	_units()
	state.objective_owners = owners
	_end_turns(11)
	assert_eq(state.end_reason, &"", "no win before turn 12")
	_end_turns(1)
	assert_eq(state.end_reason, BattleRules.REASON_TURN_LIMIT)


func test_two_goals_to_none_wins_only_at_turn_12() -> void:
	_play_to_the_limit([1, 1])
	assert_eq(state.winner, 1)


func test_one_goal_to_none_wins() -> void:
	_play_to_the_limit([0, -1])
	assert_eq(state.winner, 0)


func test_one_goal_each_is_a_draw() -> void:
	_play_to_the_limit([0, 1])
	assert_eq(state.winner, -1)


func test_no_goals_is_a_draw() -> void:
	_play_to_the_limit([-1, -1])
	assert_eq(state.winner, -1)


func test_eliminating_the_enemy_wins_at_once() -> void:
	state.add_unit(0, Fixtures.sure_fighter(10), Fixtures.at(Vector2i.ZERO))
	var target := state.add_unit(1, Fixtures.fighter(4, 2, 1), Fixtures.at(Vector2i(1, 0)))
	state.objective_owners = [1, 1]
	var attacker := state.living_units()[0]
	assert_true(sim.execute(AttackCommand.new(attacker.id, target.id)))
	assert_eq(state.winner, 0)
	assert_eq(state.end_reason, BattleRules.REASON_ELIMINATED)


func test_a_goal_stays_owned_after_the_unit_leaves() -> void:
	var unit := state.add_unit(0, Fixtures.fighter(4, 2), Fixtures.at(NORTH + Vector2i(0, 1)))
	state.add_unit(1, Fixtures.fighter(4, 2), Fixtures.at(HOMES[1]))
	assert_true(sim.execute(MoveUnitCommand.new(unit.id, Fixtures.at(NORTH))))
	_end_turns(1)
	assert_true(sim.execute(MoveUnitCommand.new(unit.id, Fixtures.at(NORTH + Vector2i(0, 1)))))
	_end_turns(11)
	assert_eq(state.winner, 0)


func test_hold_most_uses_points_and_round_trips_json() -> void:
	var condition := state.objectives.conditions[0]
	assert_true(condition.uses_points())
	var parsed: Variant = JSON.parse_string(JSON.stringify(state.objectives.to_dict()))
	var back := BattleObjectives.from_dict(parsed)
	assert_eq(back.to_dict(), state.objectives.to_dict())
	assert_eq(back.conditions[0].kind, VictoryCondition.Kind.HOLD_MOST)
	assert_eq(back.conditions[0].to_dict()["kind"], "hold_most")


func test_snapshot_keeps_the_neutral_goals() -> void:
	for entry: Array in state.snapshot()["objectives"]:
		assert_eq(entry[2], -1)


## The enemy stands on the far side from both goals, so only a unit that wants a goal comes nearer
## to one; without `hold_most` it does not.
func test_ai_moves_towards_a_neutral_goal() -> void:
	var with_goals := _ai_approach_m()
	assert_true(with_goals > TacticalSpace.TILE_PITCH_M, "came nearer by %.0f m" % with_goals)
	before_each()
	state.objectives.conditions = [Fixtures.condition(VictoryCondition.Kind.ELIMINATE, -1)]
	var without := _ai_approach_m()
	assert_true(without <= 0.0, "no goals wanted: nearer by %.0f m" % without)


## Metres one AI turn brings its unit nearer to the closest goal.
func _ai_approach_m() -> float:
	state.add_unit(0, Fixtures.fighter(4, 2), Fixtures.at(Vector2i(14, 0)))
	var unit := state.add_unit(1, Fixtures.fighter(4, 2), Fixtures.at(Vector2i(6, 0)))
	var before := _nearest_goal_m(unit)
	sim.execute(EndTurnCommand.new())
	AiPlayer.new().take_turn(sim)
	return before - _nearest_goal_m(unit)


func _nearest_goal_m(unit: Unit) -> float:
	var points := state.objectives.points
	return minf(unit.position.distance_to(points[0]), unit.position.distance_to(points[1]))
