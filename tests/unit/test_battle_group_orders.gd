extends TestCase
## Orders to several units (TASK-361): the preview is the plan of the command, one click moves or
## fires, and the plan is worked out beside the game without touching its state.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const T72B3 := preload("res://data/units/t72b3.tres")

var state: GameState
var sim: GameSimulation
var orders: BattleOrdersController
var root: Control
var ids: Array[int] = []
var enemy: Unit
var refused: Array[String] = []


func before_each() -> void:
	TranslationServer.set_locale("en")
	state = Fixtures.battle(Fixtures.plains_grid(12), 2, 1)
	ids = []
	refused = []
	for i in 4:
		var tank := state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(-2, 0)) + Vector2(0, 400.0 * i))
		tank.platoon = "a/p0"
		ids.append(tank.id)
	enemy = state.add_unit(1, T72B3, Fixtures.at(Vector2i(3, 0)))
	sim = GameSimulation.new(state)
	root = Control.new()
	root.size = Vector2(1280, 720)
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	orders = BattleOrdersController.new()
	orders.setup(sim, BattleKnowledge.new(0), root, _stage())
	root.add_child(orders)
	orders.rejected.connect(func(reason: String) -> void: refused.append(reason))


func after_each() -> void:
	root.get_parent().remove_child(root)
	root.free()


func _stage() -> BattleOrdersController.Stage:
	var made := BattleOrdersController.Stage.new()
	made.ground = func(p: Vector2) -> Vector3: return Vector3(p.x, 0.0, p.y)
	made.project = func(p: Vector3) -> Variant: return Vector2(640, 340) + Vector2(p.x, p.z) * 0.2
	made.view = func() -> Transform3D: return Transform3D()
	made.tags = func() -> Dictionary: return {}
	made.clear_area = func() -> Rect2: return Rect2(14, 64, 1252, 540)
	made.panels = func() -> Array[Rect2]: return [] as Array[Rect2]
	made.input_allowed = func() -> bool: return true
	return made


func _place() -> Vector2:
	return state.get_unit(ids[0]).position + Vector2(-100, 600)


func _places() -> Array:
	return ids.map(func(id: int) -> Vector2: return state.get_unit(id).position)


func test_the_copies_stand_where_the_order_takes_the_vehicles() -> void:
	orders.select_units(ids)
	var before := state.snapshot()
	orders.hover(_place(), null)
	assert_eq(orders.group_move(), {}, "planned on the worker")
	orders.finish_track()
	orders.follow()
	assert_eq(state.snapshot(), before, "nobody moved for the preview")
	var move := orders.group_move()
	assert_true(move["ok"])
	assert_eq([move["title"], move["detail"]], ["Move here: 4", "Same layout"])
	assert_eq(orders.marks().lines.size(), 4)
	assert_false(orders.arc().visible, "no orders of one unit")
	var planned: Array = move["steps"].map(func(s: Dictionary) -> Vector2: return s["place"])
	assert_true(orders.handle_click(MOUSE_BUTTON_LEFT, _place(), null))
	assert_true(sim.history[0] is MoveGroupCommand)
	for place: Vector2 in _places():
		assert_true(planned.has(place), str(place))


func test_the_words_say_who_stays_and_why_nobody_goes() -> void:
	orders.select_units(ids)
	state.get_unit(ids[3]).end_movement()
	orders.hover(_place(), null)
	orders.finish_track()
	var move := orders.group_move()
	assert_eq([move["title"], move["detail"]], ["Move here: 3", "Stay: 1"])
	for id in ids:
		state.get_unit(id).end_movement()
	orders.refresh()
	orders.finish_track()
	assert_eq(orders.group_move()["title"], "No movement left")


func test_only_the_newest_point_is_planned() -> void:
	var job := GroupPlanJob.new()
	job.ask(state, ids, _place())
	assert_eq(job.take(), null, "begins the work")
	job.ask(state, ids, _place() + Vector2(50, 0))
	job.settle()
	assert_eq(job.take(), null, "the older plan is dropped")
	job.settle()
	var plan := job.take()
	assert_true(plan != null)
	var middle := Vector2.ZERO
	for step in plan.steps:
		middle += step.place / plan.steps.size()
	assert_true(middle.distance_to(_place() + Vector2(50, 0)) < 1.0, str(middle))
	assert_eq(job.take(), null, "taken once")
	job.ask(state, ids, _place())
	job.forget()
	assert_eq(job.finish(), null)


func test_pointing_at_an_enemy_shows_who_fires_and_a_click_fires() -> void:
	orders.select_units(ids)
	state.get_unit(ids[1]).has_attacked = true
	state.get_unit(ids[3]).position = Fixtures.at(Vector2i(-12, 0))
	orders.hover(enemy.position, enemy)
	var fire := orders.group_fire()
	assert_eq(fire["shooters"], [ids[0], ids[2]])
	assert_true((fire["title"] as String).begins_with("2 of 4 fire, "), fire["title"])
	assert_true((fire["detail"] as String).contains("Already fired: 1"), fire["detail"])
	assert_true((fire["detail"] as String).contains("Out of range: 1"), fire["detail"])
	assert_eq(orders.marks().lines.size(), 2, "a line from each that fires")
	assert_true(orders.handle_click(MOUSE_BUTTON_LEFT, enemy.position, enemy))
	assert_true(sim.history[0] is AttackGroupCommand)
	assert_true(state.get_unit(ids[0]).has_attacked and state.get_unit(ids[2]).has_attacked)


func test_when_nobody_can_fire_the_click_says_so() -> void:
	orders.select_units(ids)
	for id in ids:
		state.get_unit(id).has_attacked = true
	orders.hover(enemy.position, enemy)
	assert_false(orders.group_fire()["ok"])
	assert_true(orders.handle_click(MOUSE_BUTTON_LEFT, enemy.position, enemy))
	assert_eq(sim.history.size(), 0)
	assert_eq(refused, ["No one can fire"] as Array[String])


func test_without_command_points_both_previews_say_so() -> void:
	state.per_order_points = true
	state.set_command_points_per_turn([1, 0] as Array[int])
	state.command_points = 0
	orders.select_units(ids)
	orders.hover(enemy.position, enemy)
	assert_eq(orders.group_fire()["title"], "No commands left")
	orders.hover(_place(), null)
	orders.finish_track()
	assert_eq(orders.group_move()["title"], "No commands left")


func test_the_cost_is_told_when_it_is_more_than_one_command() -> void:
	state.per_order_points = true
	state.set_command_points_per_turn([5, 0] as Array[int])
	state.get_unit(ids[0]).platoon = "a/p1"
	var fire := GroupOrderModel.fire(state, ids, enemy)
	assert_true((fire["detail"] as String).ends_with("Commands: 2"), fire["detail"])


func test_dashes_go_round_corners() -> void:
	var run := PackedVector2Array([Vector2.ZERO, Vector2(10, 0), Vector2(10, 10)])
	var pieces := BattleOrderMarks.dashes(run, 7.0, 5.0)
	assert_eq(
		pieces, PackedVector2Array([Vector2.ZERO, Vector2(7, 0), Vector2(10, 2), Vector2(10, 9)])
	)
