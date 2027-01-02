extends TestCase
## Platoons of the battle AI in vehicle-level battles (TASK-292): one goal each, fire on one target
## at a time, worn-down vehicles out of the enemy's sight.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const T72B3 := preload("res://data/units/t72b3.tres")
const ROSOMAK := preload("res://data/units/rosomak.tres")
const HOMAR := preload("res://data/units/homar_k.tres")

var state: GameState
var sim: GameSimulation
var attacks: Array[Dictionary] = []
var rejections: Array[String] = []


func before_each() -> void:
	_start(Fixtures.plains_grid(15), null)


func _start(grid: HexGrid, objectives: BattleObjectives) -> void:
	for c in grid.coords():
		grid.set_elevation(c, 0.0)
	state = Fixtures.battle(grid, 2, 1)
	state.vehicle_level = true
	if objectives != null:
		state.set_objectives(objectives)
	attacks = []
	rejections = []
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(
		func(e: Dictionary) -> void:
			if e["type"] == &"unit_attacked" and not e["counter"]:
				attacks.append(e)
	)
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)


## `count` units of one platoon in a line (60 m apart) south of `at`.
func _platoon(
	player: int, name: String, definition: UnitDefinition, count: int, at: Vector2
) -> Array[Unit]:
	var result: Array[Unit] = []
	for i in count:
		var unit := state.add_unit(player, definition, at + Vector2(0, 60 * i))
		unit.platoon = name
		unit.hp = definition.element_hp
		result.append(unit)
	return result


func _plans(goals: Array[Vector2] = []) -> AiPlatoons:
	return AiPlatoons.make(state, 0, goals, AiProfile.shipped())


func test_a_platoon_fires_at_one_target_until_it_dies() -> void:
	for seed_value in 5:
		_start(Fixtures.plains_grid(15), null)
		state.rng.seed = seed_value + 1
		_platoon(0, "a/p1", ABRAMS, 4, Vector2(-800, 0))
		_platoon(1, "b/p1", T72B3, 3, Vector2(800, 0))
		AiPlayer.new().take_turn(sim)
		assert_eq(attacks.size(), 4, "everyone fires")
		var targets: Array[int] = []
		for attack in attacks:
			var id: int = attack["target_id"]
			if targets.is_empty() or targets[-1] != id:
				if not targets.is_empty():
					assert_false(state.get_unit(targets[-1]).is_alive(), "the last one is dead")
				targets.append(id)
		assert_true(targets.size() <= 2, "%d targets" % targets.size())
		assert_eq(rejections, [] as Array[String])


func test_the_nearest_platoon_takes_an_open_objective() -> void:
	var far := _platoon(0, "a/p1", ABRAMS, 3, Vector2(-2000, 0))
	var near := _platoon(0, "a/p2", ABRAMS, 3, Vector2(-900, 0))
	_platoon(1, "b/p1", T72B3, 1, Vector2(2500, 0))
	var goals: Array[Vector2] = [Vector2.ZERO]
	var plans := _plans(goals)
	assert_eq(plans.plan_of(near[0]).goal, AiPlatoons.Goal.OBJECTIVE)
	assert_eq(plans.plan_of(near[2]), plans.plan_of(near[0]), "one plan for the platoon")
	assert_eq(plans.plan_of(far[0]).goal, AiPlatoons.Goal.SUPPORT, "one platoon per objective")
	assert_eq(plans.units_in_order()[0], near[0], "objectives first")


func test_a_platoon_in_the_objective_keeps_it() -> void:
	var holder := _platoon(0, "a/p1", ABRAMS, 2, Vector2(0, 0))
	var other := _platoon(0, "a/p2", ABRAMS, 2, Vector2(-400, 0))
	var plans := _plans([Vector2.ZERO] as Array[Vector2])
	assert_eq(plans.plan_of(holder[0]).goal, AiPlatoons.Goal.OBJECTIVE)
	assert_eq(plans.plan_of(other[0]).goal, AiPlatoons.Goal.SUPPORT)


func test_an_enemy_nearer_than_the_objective_is_fought_first() -> void:
	var tanks := _platoon(0, "a/p1", ABRAMS, 2, Vector2(-2000, 0))
	_platoon(1, "b/p1", T72B3, 1, Vector2(-1000, 0))
	var plans := _plans([Vector2.ZERO] as Array[Vector2])
	assert_eq(plans.plan_of(tanks[0]).goal, AiPlatoons.Goal.SUPPORT)


func test_a_worn_down_platoon_falls_back_while_another_fights() -> void:
	var worn := _platoon(0, "a/p1", ABRAMS, 3, Vector2(-800, 0))
	worn[0].hp = 0
	worn[1].hp = 0
	worn[2].hp = 1
	assert_eq(_plans().plan_of(worn[2]).goal, AiPlatoons.Goal.SUPPORT, "the last one fights")
	_platoon(0, "a/p2", ABRAMS, 3, Vector2(-800, 600))
	assert_eq(_plans().plan_of(worn[2]).goal, AiPlatoons.Goal.FALL_BACK)


## A wood between the two sides: the healthy tank goes where it can fire, the hit one behind it.
func test_a_damaged_vehicle_is_pulled_back_out_of_sight() -> void:
	var grid := Fixtures.plains_grid(15)
	for r in range(0, 4):
		grid.set_terrain(Vector2i(-4 - r / 2, r), Terrain.Type.FOREST)
	_start(grid, null)
	var tanks := _platoon(0, "a/p1", ABRAMS, 2, Vector2(-1000, -300))
	var enemy := _platoon(1, "b/p1", T72B3, 1, Vector2(1000, -300))[0]
	tanks[0].hp = 1
	AiPlayer.new().take_turn(sim)
	assert_false(
		(
			state.has_line_of_sight(enemy.position, tanks[0].position)
			and enemy.position.distance_to(tanks[0].position) <= T72B3.max_range_m
		),
		"the damaged tank at %s is out of fire" % tanks[0].position
	)
	assert_eq(attacks.size() > 0, true, "the other one fires")


## The hit points of one vehicle count (element_hp), not those of a company (TASK-295).
func test_whole_vehicles_are_not_worn_down() -> void:
	var tanks := _platoon(0, "a/p1", ABRAMS, 3, Vector2(-800, 0))
	var carriers := _platoon(0, "a/p2", ROSOMAK, 3, Vector2(-800, 600))
	var plans := _plans()
	for unit in tanks + carriers:
		assert_eq(plans.plan_of(unit).strength, 1.0)
		assert_false(AiPlatoons.is_worn(unit, AiProfile.shipped()), String(unit.definition.id))
	tanks[0].hp = 1
	assert_true(AiPlatoons.is_worn(tanks[0], AiProfile.shipped()))


## Two beaten sides do not hide from each other until the turn limit (TASK-295).
func test_worn_down_sides_fight_on_when_nobody_else_can() -> void:
	var own := _platoon(0, "a/p1", ABRAMS, 2, Vector2(-2000, 0))
	own.append_array(_platoon(0, "a/p2", ABRAMS, 1, Vector2(-2000, 600)))
	var guns := _platoon(0, "a/p3", HOMAR, 1, Vector2(-2300, 0))
	var enemy := _platoon(1, "b/p1", T72B3, 2, Vector2(2000, 0))
	for unit in own + enemy:
		unit.hp = 1
	assert_false(_plans().may_fall_back, "the artillery behind them does not count")
	assert_eq(_plans().plan_of(own[2]).goal, AiPlatoons.Goal.SUPPORT)
	assert_eq(guns[0].hp, HOMAR.element_hp)
	var ai := AiPlayer.new()
	for turn in 20:
		if not state.is_over():
			ai.take_turn(sim)
	assert_true(attacks.size() > 0, "they meet and fire")


func test_artillery_gets_no_objective() -> void:
	var guns := _platoon(0, "a/p1", HOMAR, 1, Vector2(-300, 0))
	var plans := _plans([Vector2(300, 0)] as Array[Vector2])
	assert_eq(plans.plan_of(guns[0]).goal, AiPlatoons.Goal.SUPPORT)


func test_the_same_state_gives_the_same_commands() -> void:
	var histories: Array[Array] = []
	for run in 2:
		_start(Fixtures.plains_grid(15), null)
		for k in 3:
			_platoon(0, "a/p%d" % k, ABRAMS, 3, Vector2(-1500, 400 * k))
			_platoon(1, "b/p%d" % k, T72B3, 3, Vector2(1500, 400 * k))
		var ai := AiPlayer.new()
		for turn in 4:
			ai.take_turn(sim)
		histories.append(sim.history.map(func(c: Command) -> Dictionary: return c.to_dict()))
	assert_true(histories[0].size() > 20)
	assert_eq(histories[0], histories[1])
