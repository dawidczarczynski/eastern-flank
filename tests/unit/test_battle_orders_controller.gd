# gdlint: disable=max-public-methods
extends TestCase
## BattleOrdersController (TASK-346e) and its routing in BattleController: a single click never
## fires, the second one, Enter or the button do; Esc, Back and the right button go one step back;
## the keys 1-5; nothing is computed while nothing changes.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const HOMAR := preload("res://data/units/homar_k.tres")
const T72B3 := preload("res://data/units/t72b3.tres")
const PX := 0.4  # screen pixels per metre

var state: GameState
var sim: GameSimulation
var knowledge: BattleKnowledge
var orders: BattleOrdersController
var stage: BattleOrdersController.Stage
var root: Control
var tank: Unit
var other: Unit
var enemy: Unit
var second: Unit
var allowed := true
var issued: Array[StringName] = []
var refused: Array[String] = []


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(12), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	other = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 2)))
	enemy = state.add_unit(1, T72B3, Fixtures.at(Vector2i(2, 0)))
	second = state.add_unit(1, T72B3, Fixtures.at(Vector2i(3, -2)))
	sim = GameSimulation.new(state)
	knowledge = BattleKnowledge.new(0)
	allowed = true
	issued = []
	refused = []
	root = Control.new()
	root.size = Vector2(1280, 720)
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	orders = BattleOrdersController.new()
	stage = _stage()
	orders.setup(sim, knowledge, root, stage)
	root.add_child(orders)
	orders.order_issued.connect(func(order: StringName) -> void: issued.append(order))
	orders.rejected.connect(func(reason: String) -> void: refused.append(reason))


func after_each() -> void:
	root.get_parent().remove_child(root)
	root.free()


func _stage() -> BattleOrdersController.Stage:
	var made := BattleOrdersController.Stage.new()
	made.ground = func(p: Vector2) -> Vector3: return Vector3(p.x, 0.0, p.y)
	made.project = func(p: Vector3) -> Variant: return Vector2(640, 340) + Vector2(p.x, p.z) * PX
	made.view = func() -> Transform3D: return Transform3D()
	made.tags = func() -> Dictionary: return {}
	made.clear_area = func() -> Rect2: return Rect2(14, 64, 1252, 540)
	made.panels = func() -> Array[Rect2]: return [] as Array[Rect2]
	made.input_allowed = func() -> bool: return allowed
	return made


func _left(point: Variant, unit: Unit = null) -> bool:
	return orders.handle_click(MOUSE_BUTTON_LEFT, point, unit)


func _right() -> bool:
	return orders.handle_click(MOUSE_BUTTON_RIGHT, Vector2.ZERO, null)


func _follow() -> bool:
	orders.finish_track()
	return orders.follow()


func test_a_selected_unit_moves_until_another_order_is_chosen() -> void:
	assert_eq(orders.order(), &"")
	orders.select(tank.id)
	assert_eq(orders.order(), BattleOrdersModel.MOVE)
	_follow()
	assert_true(orders.arc().visible)
	var point := tank.position + Vector2(-123.45, 67.89)
	assert_true(_left(point))
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as MoveUnitCommand).target, point)
	assert_eq(issued, [BattleOrdersModel.MOVE] as Array[StringName])
	orders.select(enemy.id)
	assert_eq(orders.order(), &"", "an enemy gets no orders")


func test_a_click_on_an_own_unit_is_the_callers() -> void:
	orders.select(tank.id)
	assert_false(_left(other.position, other))
	orders.choose(BattleOrdersModel.FIRE)
	assert_false(_left(other.position, other))
	assert_eq(sim.history.size(), 0)


func test_one_click_on_an_enemy_only_aims() -> void:
	orders.select(tank.id)
	assert_true(_left(enemy.position, enemy))
	assert_eq(orders.order(), BattleOrdersModel.FIRE)
	assert_eq(orders.aimed_unit(), enemy.id)
	assert_true(orders.card().visible)
	assert_true(_left(second.position, second), "another enemy: aims there")
	assert_eq(orders.aimed_unit(), second.id)
	assert_eq(sim.history.size(), 0)
	assert_true(_left(second.position, second))
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as AttackCommand).target_id, second.id)
	assert_eq(issued, [BattleOrdersModel.FIRE] as Array[StringName])
	assert_false(orders.is_waiting())


func test_enter_and_the_button_fire_too() -> void:
	orders.select(tank.id)
	_left(enemy.position, enemy)
	assert_true(orders.handle_key(KEY_ENTER))
	assert_eq(sim.history.size(), 1)
	orders.select(other.id)
	_left(enemy.position, enemy)
	orders.card().confirmed.emit()
	assert_eq(sim.history.size(), 2)


func test_esc_back_and_the_right_button_go_one_step_back() -> void:
	orders.select(tank.id)
	for leave: Callable in [
		func() -> void: assert_true(orders.handle_key(KEY_ESCAPE)),
		func() -> void: assert_true(_right()),
		func() -> void: orders.card().back_pressed.emit(),
	]:
		_left(enemy.position, enemy)
		assert_true(orders.is_waiting())
		leave.call()
		assert_eq(orders.order(), BattleOrdersModel.MOVE)
		assert_eq(orders.aimed_unit(), -1)
		assert_false(orders.card().visible)
	assert_false(orders.handle_key(KEY_ESCAPE), "nothing left: the caller deselects")
	assert_false(_right())
	assert_eq(sim.history.size(), 0)


func test_enter_waits_for_a_target_and_is_free_without_an_order() -> void:
	orders.select(tank.id)
	assert_false(orders.handle_key(KEY_ENTER), "ends the turn")
	orders.choose(OrderRules.SMOKE)
	assert_true(orders.handle_key(KEY_ENTER), "swallowed: nothing is aimed at")
	assert_eq(sim.history.size(), 0)
	assert_true(orders.is_waiting())


func test_the_number_keys() -> void:
	assert_false(orders.handle_key(KEY_4), "nothing selected")
	orders.select(tank.id)
	assert_true(orders.handle_key(KEY_2))
	assert_eq(orders.aimed_unit(), enemy.id, "the nearest one")
	orders.handle_key(KEY_3)
	assert_eq(orders.order(), OrderRules.SMOKE)
	orders.handle_key(KEY_5)
	assert_eq(orders.order(), OrderRules.BLIND_FIRE)
	orders.handle_key(KEY_1)
	assert_eq(orders.order(), BattleOrdersModel.MOVE)
	assert_eq(sim.history.size(), 0)
	orders.handle_key(KEY_KP_4)
	assert_true(sim.history[0] is DigInCommand)
	assert_true(tank.dug)
	orders.refresh()
	orders.handle_key(KEY_4)
	assert_eq(refused, ["Already acted"] as Array[String])
	assert_eq(sim.history.size(), 1)
	assert_eq(BattleOrdersController.slot_for_key(KEY_6), -1)


func test_smoke_is_aimed_then_laid() -> void:
	orders.select(tank.id)
	orders.choose(OrderRules.SMOKE)
	_left(tank.position + Vector2(9000, 0))
	assert_eq(orders.aimed_point(), null, "out of range")
	assert_eq(refused.size(), 1)
	var reach := OrderRules.definition(OrderRules.SMOKE).range_m_for(ABRAMS.unit_class)
	var at := TacticalSpace.snap(tank.position + Vector2(0, -(reach.x + reach.y) * 0.5))
	_left(at)
	assert_eq(orders.aimed_point(), at)
	assert_eq(sim.history.size(), 0)
	_left(at + Vector2(3, 0))
	assert_eq((sim.history[0] as SmokeCommand).target, at, "where it was aimed at")


func test_blind_fire_is_aimed_then_fired() -> void:
	enemy.position = tank.position + Vector2(400, 0)
	orders.select(tank.id)
	orders.choose(OrderRules.BLIND_FIRE)
	_left(tank.position + Vector2(0, 300))
	assert_eq(refused, ["No enemy there"] as Array[String])
	_left(enemy.position, enemy)
	assert_eq(orders.aimed_unit(), enemy.id)
	assert_eq(sim.history.size(), 0)
	orders.handle_key(KEY_KP_ENTER)
	assert_true(sim.history[0] is BlindFireCommand)


func test_a_scoot_goes_with_one_click() -> void:
	var gun := state.add_unit(0, HOMAR, Fixtures.at(Vector2i(-6, 0)))
	assert_true(sim.execute(AttackCommand.new(gun.id, enemy.id)))
	orders.select(gun.id)
	orders.handle_key(KEY_3)
	assert_eq(orders.order(), OrderRules.SCOOT)
	orders.hover(gun.position + Vector2(-80, 0), null)
	assert_true(orders.preview()["ok"])
	_left(gun.position + Vector2(-80, 0))
	assert_true(sim.history[1] is ScootCommand)


func test_fire_support_needs_no_unit_and_two_clicks() -> void:
	state.fire_support_left[0] = 1
	orders.choose(BattleOrdersModel.SUPPORT)
	assert_true(orders.is_waiting())
	_left(enemy.position, enemy)
	assert_eq(sim.history.size(), 0)
	_left(enemy.position, enemy)
	assert_true(sim.history[0] is FireSupportCommand)
	assert_eq(orders.order(), &"")


func test_an_enemy_that_can_not_be_hit_shows_why() -> void:
	state.map.grid().set_terrain(Vector2i(1, 0), Terrain.Type.FOREST)
	enemy.position = Fixtures.at(Vector2i(4, 0))
	orders.select(tank.id)
	_left(enemy.position, enemy)
	assert_eq(orders.card_model()["problem"], "no_line_of_sight")
	assert_true(orders.marks().shot["blocked"] != null)
	_left(enemy.position, enemy)
	assert_eq(sim.history.size(), 0)
	assert_eq(refused, ["No line of sight"] as Array[String])


func test_an_unknown_enemy_can_not_be_aimed_at() -> void:
	knowledge.enemy_hidden = true
	orders.select(tank.id)
	_left(enemy.position, enemy)
	assert_eq(orders.aimed_unit(), -1)
	assert_eq(sim.history.size(), 0)


func test_the_move_under_the_cursor() -> void:
	orders.select(tank.id)
	var point := tank.position + Vector2(-200, 0)
	orders.hover(point, null)
	_follow()
	assert_true(orders.preview()["ok"])
	var marks := orders.marks()
	assert_eq(marks.track.size(), marks.seen.size())
	var lines: Array = marks.words[0]["lines"]
	var spent := roundi(orders.preview()["cost_m"])
	assert_eq(
		lines[0][0],
		TranslationServer.translate("%d m of %d m") % [spent, orders.preview()["left_m"]]
	)
	assert_true(lines.size() == 2, "the ground and who sees it")
	orders.hover(enemy.position, enemy)
	assert_true(orders.preview().is_empty(), "a unit under the cursor: no move")
	orders.hover(null, null)
	assert_true(orders.preview().is_empty())


func test_nothing_is_done_while_nothing_changes() -> void:
	orders.select(tank.id)
	orders.hover(tank.position + Vector2(-200, 0), null)
	assert_true(_follow())
	var model := orders.preview()
	assert_false(orders.follow())
	orders.follow()
	assert_true(is_same(orders.preview(), model), "the same plan")


func test_the_words_cover_neither_each_other_nor_the_arc() -> void:
	orders.select(tank.id)
	for order: StringName in [
		BattleOrdersModel.MOVE, BattleOrdersModel.FIRE, OrderRules.BLIND_FIRE, OrderRules.SMOKE
	]:
		orders.choose(order)
		orders.hover(tank.position + Vector2(-150, 40), null)
		_follow()
		var boxes := orders.covered()
		var at := Vector2(640, 340) + tank.position * PX
		for i in boxes.size():
			assert_false(boxes[i].has_point(at), "%s: off the unit" % order)
			for j in i:
				assert_false(
					boxes[i].grow(-0.5).intersects(boxes[j]),
					"%s: %s over %s" % [order, boxes[i], boxes[j]]
				)


func test_it_closes_while_the_player_may_not_act() -> void:
	orders.select(tank.id)
	_left(enemy.position, enemy)
	allowed = false
	orders.follow()
	assert_false(orders.card().visible)
	assert_false(orders.arc().visible)
	assert_false(orders.is_waiting())
	assert_false(orders.handle_key(KEY_1))
	allowed = true
	_follow()
	assert_true(orders.arc().visible)
	assert_eq(orders.order(), BattleOrdersModel.MOVE)


func test_a_dead_target_is_dropped() -> void:
	orders.select(tank.id)
	_left(enemy.position, enemy)
	enemy.hp = 0
	orders.refresh()
	assert_eq(orders.aimed_unit(), -1)


func test_who_sees_the_place_is_named_once_per_type() -> void:
	var text := orders.watchers_text([enemy.id] as Array[int])
	assert_true(text != "")
	assert_eq(orders.watchers_text([enemy.id, second.id] as Array[int]).count(text), 1)


func test_the_first_click_after_key_2_only_takes_the_target_over() -> void:
	for start: Callable in [
		func() -> void: orders.handle_key(KEY_2),
		func() -> void: orders.arc().slot_pressed.emit(BattleOrdersModel.SLOT_FIRE),
	]:
		orders.select(tank.id)
		start.call()
		assert_eq(orders.aimed_unit(), enemy.id)
		_left(enemy.position, enemy)
		assert_eq(sim.history.size(), 0, "a single click never fires")
		assert_eq(orders.aimed_unit(), enemy.id)
		orders.back()
	orders.handle_key(KEY_2)
	_left(enemy.position, enemy)
	orders.handle_key(KEY_2)
	_left(enemy.position, enemy)
	assert_eq(sim.history.size(), 0, "taken up anew: the click before does not count")
	_left(enemy.position, enemy)
	assert_true(sim.history[0] is AttackCommand)


func test_enter_and_the_button_fire_at_once_after_key_2() -> void:
	orders.select(tank.id)
	orders.handle_key(KEY_2)
	orders.handle_key(KEY_ENTER)
	assert_eq(sim.history.size(), 1)
	orders.select(other.id)
	orders.handle_key(KEY_2)
	orders.card().confirmed.emit()
	assert_eq(sim.history.size(), 2)


func test_no_other_order_fires_with_the_first_click() -> void:
	enemy.position = tank.position + Vector2(400, 0)
	state.fire_support_left[0] = 1
	var kinds := {
		OrderRules.BLIND_FIRE: BlindFireCommand,
		OrderRules.SMOKE: SmokeCommand,
		BattleOrdersModel.SUPPORT: FireSupportCommand,
	}
	var units := {OrderRules.BLIND_FIRE: tank, OrderRules.SMOKE: other}
	other.position = tank.position + Vector2(0, 100)
	for action: StringName in kinds:
		var done := sim.history.size()
		orders.select(units[action].id if units.has(action) else -1)
		orders.hover(enemy.position, enemy)
		orders.choose(action)
		assert_true(orders.aimed_point() == null, "%s starts without a target" % action)
		_left(enemy.position, enemy)
		assert_eq(sim.history.size(), done, "%s: one click only aims" % action)
		_left(enemy.position, enemy)
		assert_eq(sim.history.size(), done + 1, "%s: the second gives it" % action)
		if sim.history.size() > done:
			assert_true(is_instance_of(sim.history[done], kinds[action]), action)


func test_blind_fire_hits_the_clicked_one_of_two_close_enemies() -> void:
	enemy.position = tank.position + Vector2(400, 0)
	second.position = enemy.position + Vector2(0, state.radius_of(enemy) * 1.5)
	orders.select(tank.id)
	for wanted: Unit in [second, enemy]:
		orders.choose(OrderRules.BLIND_FIRE)
		# The cursor is on the model of `wanted`, over ground inside both circles.
		var between := enemy.position.lerp(second.position, 0.5)
		_left(between, wanted)
		assert_eq(orders.aimed_unit(), wanted.id)
	_left(enemy.position.lerp(second.position, 0.5), enemy)
	var shot: BlindFireCommand = sim.history[0]
	assert_eq(shot.target, enemy.position)
	assert_eq(BlindFireCommand.victim_at(state, shot.target, 0), enemy)
	assert_eq(second.hp, second.definition.max_hp)


func test_a_unit_of_the_side_that_no_longer_plays_is_dropped() -> void:
	orders.select(tank.id)
	orders.hover(tank.position + Vector2(-200, 0), null)
	_follow()
	assert_true(orders.arc().visible)
	sim.execute(EndTurnCommand.new())
	knowledge.viewer = 1
	_follow()
	assert_eq(orders.unit_id(), -1)
	assert_eq(orders.order(), &"")
	assert_false(orders.arc().visible)
	assert_true(orders.preview().is_empty())
	assert_false(_left(tank.position + Vector2(-200, 0)), "no move for it")
	assert_eq(sim.history.size(), 1)


func test_a_right_click_on_the_arc_is_one_on_the_map() -> void:
	var told := []
	orders.right_clicked.connect(func() -> void: told.append(true))
	orders.select(tank.id)
	_follow()
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = orders.arc().size * 0.5 + orders.arc().circle_at(0)
	orders.arc()._gui_input(click)
	assert_eq(told.size(), 1)


func test_each_change_is_told_once_and_only_for_what_changed() -> void:
	var told: Array[String] = []
	orders.changed.connect(func() -> void: told.append("order"))
	orders.aim_changed.connect(func() -> void: told.append("aim"))
	orders.pointed.connect(func() -> void: told.append("pointed"))
	orders.select(tank.id)
	assert_eq(told, ["order"] as Array[String])
	told.clear()
	orders.arc().hovered = 3
	orders.arc().slot_hovered.emit(3)
	assert_eq(told, ["pointed"] as Array[String], "the ground marks stay")
	told.clear()
	_left(enemy.position, enemy)
	assert_eq(told, ["order"] as Array[String])
	told.clear()
	_left(second.position, second)
	assert_eq(told, ["aim"] as Array[String], "the same order, another target")
