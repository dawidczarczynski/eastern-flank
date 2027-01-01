extends TestCase
## BattleController's map clicks (TASK-210): a click is a metre point and the unit under the cursor,
## and becomes a command (rule 3 of CLAUDE.md: the view never changes the state itself). Built from
## the script only; `Clicks` stands in for the scene.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")

var battle: BattleController
var state: GameState
var sim: GameSimulation
var tank: Unit
var other: Unit
var enemy: Unit
var orders: BattleOrdersController
var root: Control


class Silent:
	extends AudioDirector

	func play_ui(_action: StringName) -> bool:
		return false


class Clicks:
	extends BattleController

	var under := {}  # what _pick finds
	var told: Array[String] = []  # what the orders reported

	func _on_orders_changed() -> void:
		told.append("order")

	func _on_orders_aimed() -> void:
		told.append("aim")

	func _on_orders_pointed() -> void:
		told.append("pointed")

	func _on_orders_rejected(_reason: String) -> void:
		pass

	func _refresh_hud() -> void:
		pass

	func _pick(_screen_position: Vector2) -> Dictionary:
		return under


## A unit view hit by its marker and / or its model.
class FakeView:
	extends UnitView

	var on_marker := false
	var model_at := INF

	func marker_hit(_at: Vector2) -> bool:
		return on_marker

	func model_hit(_origin: Vector3, _direction: Vector3) -> float:
		return model_at

	func distance_to_camera() -> float:
		return 1.0

	func _update_label() -> void:
		pass  # no label without setup()


class BareMap:
	extends MapView

	func cars() -> SceneCars:
		return null

	func damage() -> DamageField:
		return null


func before_each() -> void:
	_build_state()
	sim = GameSimulation.new(state)
	battle = Clicks.new()
	battle.set("_sim", sim)
	battle.set("_audio", Silent.new())
	battle.is_built = true
	root = Control.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	orders = battle.get("_orders")
	orders.setup(sim, battle.get("_knowledge"), root, _stage())
	battle.add_child(orders)


func _build_state() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	other = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)) + Vector2(150, 0))
	enemy = state.add_unit(1, ABRAMS, Fixtures.at(Vector2i(3, 0)))


func after_each() -> void:
	root.get_parent().remove_child(root)
	root.free()
	(battle.get("_audio") as Node).free()
	battle.free()


func _stage() -> BattleOrdersController.Stage:
	var stage := BattleOrdersController.Stage.new()
	stage.ground = func(p: Vector2) -> Vector3: return Vector3(p.x, 0.0, p.y)
	stage.project = func(p: Vector3) -> Variant: return Vector2(p.x, p.z)
	stage.input_allowed = func() -> bool: return true
	return stage


func _press(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	battle._unhandled_input(event)


func _click(point: Variant, unit: Unit) -> void:
	battle.call("_on_map_clicked", point, unit)


func test_a_click_on_one_of_two_close_units_selects_that_one() -> void:
	var before := state.snapshot()
	_click(other.position, other)
	assert_eq(battle.get("_selected_unit_id"), other.id)
	_click(tank.position, tank)
	assert_eq(battle.get("_selected_unit_id"), tank.id)
	assert_eq(state.snapshot(), before)
	assert_eq(sim.history.size(), 0)


func test_a_click_on_the_ground_orders_a_move_to_that_very_point() -> void:
	battle.call("_select", tank.id)
	var point := tank.position + Vector2(-123.45, 67.89)
	_click(point, null)
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as MoveUnitCommand).target, point)


func test_the_second_click_on_an_enemy_attacks_exactly_it() -> void:
	battle.call("_select", tank.id)
	_click(enemy.position + Vector2(10, 0), enemy)
	assert_eq(sim.history.size(), 0, "one click only aims")
	_click(enemy.position + Vector2(10, 0), enemy)
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as AttackCommand).target_id, enemy.id)


func test_a_click_with_nothing_selected_or_off_the_map_orders_nothing() -> void:
	_click(Vector2(100, 100), null)
	_click(enemy.position, enemy)
	battle.call("_select", tank.id)
	_click(null, null)
	assert_eq(sim.history.size(), 0)


func test_everything_a_click_changed_is_in_the_history() -> void:
	battle.call("_select", tank.id)
	_click(tank.position + Vector2(-200, 0), null)
	_click(enemy.position, enemy)
	_click(enemy.position, enemy)
	assert_eq(sim.history.size(), 2)
	var played := state.snapshot()
	_build_state()
	var again := GameSimulation.new(state)
	for command in sim.history:
		assert_true(again.execute(command))
	assert_eq(state.snapshot(), played)


func test_right_click_and_esc_leave_the_aim_then_the_selection() -> void:
	(battle as Clicks).under = {"point": null, "unit": null}
	for drop: Callable in [
		func() -> void: battle.call("_on_camera_clicked", Vector2.ZERO, MOUSE_BUTTON_RIGHT),
		_press.bind(KEY_ESCAPE),
	]:
		_click(tank.position, tank)
		_click(enemy.position, enemy)
		assert_eq(orders.aimed_unit(), enemy.id)
		drop.call()
		assert_eq(battle.get("_selected_unit_id"), tank.id)
		assert_eq(orders.order(), BattleOrdersModel.MOVE)
		drop.call()
		assert_eq(battle.get("_selected_unit_id"), -1)
		assert_eq(orders.order(), &"")
	assert_eq(sim.history.size(), 0)


func test_enter_fires_at_an_aimed_target_and_ends_the_turn_otherwise() -> void:
	battle.call("_select", tank.id)
	_click(enemy.position, enemy)
	_press(KEY_ENTER)
	assert_eq(sim.history.size(), 1)
	assert_true(sim.history[0] is AttackCommand)
	assert_eq(state.current_player, 0, "the turn goes on")
	_press(KEY_ENTER)
	assert_true(sim.history[1] is EndTurnCommand)


func test_f_calls_fire_support_and_gives_it_up() -> void:
	state.fire_support_left[0] = 1
	battle.call("_select", tank.id)
	_press(KEY_F)
	assert_eq(orders.order(), BattleOrdersModel.SUPPORT)
	assert_true(orders.preview().is_empty(), "no move is planned meanwhile")
	_press(KEY_F)
	assert_eq(orders.order(), BattleOrdersModel.MOVE)
	assert_eq(sim.history.size(), 0)


func test_selecting_a_unit_reads_its_orders_once() -> void:
	battle.call("_select", tank.id)
	assert_eq((battle as Clicks).told, ["order"] as Array[String])


func test_a_right_click_on_the_arc_deselects_like_one_on_the_map() -> void:
	(battle as Clicks).under = {"point": null, "unit": null}
	battle.call("_select", tank.id)
	orders.arc().dismissed.emit()
	assert_eq(battle.get("_selected_unit_id"), -1)
	assert_eq(sim.history.size(), 0)


func _views() -> Dictionary:
	var views: Dictionary = battle.get("_unit_views")
	for unit: Unit in [tank, other, enemy]:
		var view := FakeView.new()
		view.unit_id = unit.id
		views[unit.id] = view
		battle.add_child(view)
	return views


func _under(point: Vector2) -> Unit:
	return battle.call(
		"_unit_under", Vector2.ZERO, Vector3(0, 10, 0), Vector3.DOWN, Vector3.ZERO, point
	)


func test_the_marker_wins_over_the_model_and_the_model_over_the_circle() -> void:
	var views := _views()
	assert_eq(_under(tank.position + Vector2(3, 0)), tank, "the circle")
	assert_eq(_under(tank.position + Vector2(0, -400)), null)
	(views[other.id] as FakeView).model_at = 9.0
	assert_eq(_under(tank.position), other, "the model")
	(views[enemy.id] as FakeView).on_marker = true
	assert_eq(_under(tank.position), enemy, "the marker")


func test_before_the_start_the_enemy_is_out_of_sight_and_reach() -> void:
	var views := _views()
	battle.deployment = true
	(views[enemy.id] as FakeView).concealed = true
	battle.call("_conceal_enemy")
	assert_false((views[enemy.id] as FakeView).visible)
	assert_true((views[tank.id] as FakeView).visible)
	assert_eq(_under(enemy.position), null, "its circle does not answer either")
	var map := BareMap.new()
	battle.set("_map_view", map)
	battle.call("_on_deployment_ended")
	assert_true((views[enemy.id] as FakeView).visible)
	assert_eq(_under(enemy.position), enemy)
	battle.set("_map_view", null)
	map.free()


func test_units_on_their_way_hold_up_no_orders() -> void:
	var queue: EventQueue = battle.get("_event_queue")
	var running: Array[Dictionary] = battle.get("_running")
	var shot := {"type": &"unit_attacked", "attacker_id": tank.id, "target_id": enemy.id}
	running.append({"type": &"unit_moved", "unit_id": tank.id})
	assert_true(battle.call("_input_allowed"))
	queue.push(shot)
	assert_true(battle.call("_input_allowed"), "its shot waits until it is there")
	assert_true(battle.call("_is_state_ahead"), "but the losses are not told yet")
	running.append(queue.pop())
	assert_false(battle.call("_input_allowed"), "a shot is watched")
	running.pop_back()
	queue.push({"type": &"turn_ended", "player": 0})
	assert_false(battle.call("_input_allowed"), "the turn is over")


# --- platoons (TASK-361) ---


## Two platoons of tanks, 6 each, far from the enemy.
func _platoons() -> Array[Unit]:
	state.vehicle_level = true
	var units: Array[Unit] = []
	for i in 12:
		var at := Fixtures.at(Vector2i(-4, 0)) + Vector2(60.0 * (i % 6), 200.0 * floori(i / 6.0))
		units.append(state.add_unit(0, ABRAMS, at))
		units[-1].platoon = "a/p%d" % floori(i / 6.0)
	return units


func test_one_click_on_the_map_picks_a_vehicle_and_shift_adds_others() -> void:
	var units := _platoons()
	_click(units[1].position, units[1])
	assert_eq(orders.unit_ids(), [units[1].id] as Array[int])
	assert_false(orders.is_group())
	battle.call("_on_map_clicked", units[3].position, units[3], "", true)
	assert_eq(orders.unit_ids(), [units[1].id, units[3].id] as Array[int])
	var all: Array[int] = []
	for unit: Unit in units.slice(0, 6):
		all.append(unit.id)
	battle.call("_on_map_clicked", units[3].position, units[3], "0:a/p0")
	assert_eq(orders.unit_ids(), all, "the symbol takes the whole platoon")


func test_esc_goes_from_the_vehicle_to_the_platoon_to_nothing() -> void:
	var units := _platoons()
	_click(units[7].position, units[7])
	_press(KEY_ESCAPE)
	assert_eq(orders.unit_ids().size(), 6)
	(battle as Clicks).under = {"point": null, "unit": null}
	battle.call("_on_camera_clicked", Vector2.ZERO, MOUSE_BUTTON_RIGHT)
	assert_eq(battle.get("_selected_unit_id"), -1)
	assert_eq(orders.unit_ids(), [] as Array[int])


func test_a_platoon_moves_with_one_click_and_keeps_its_choice() -> void:
	var units := _platoons()
	battle.call("_take_group", "0:a/p1")
	_click(units[6].position + Vector2(0, 150), null)
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as MoveGroupCommand).unit_ids.size(), 6)
	assert_eq(orders.unit_ids().size(), 6)


func test_space_leaves_the_platoon_out_of_the_queue() -> void:
	_platoons()
	battle.call("_take_group", "0:a/p1")
	_press(KEY_SPACE)
	var selection: BattleSelection = battle.call("_chosen")
	assert_true(selection.is_left("0:a/p1"))
	orders.order_issued.emit(BattleOrdersModel.MOVE)
	battle.call("_on_order_issued", BattleOrdersModel.MOVE)
	assert_false(selection.is_left("0:a/p1"), "an order brings it back")
	_press(KEY_ENTER)
	assert_true(sim.history[-1] is EndTurnCommand, "Enter ends the turn")


func test_a_box_takes_the_own_vehicles_inside_it() -> void:
	var units := _platoons()
	var places := {}
	for i in units.size():
		places[units[i].id] = Vector2(100 + 10 * i, 50)
	# Drawn from the lower right to the upper left.
	var inside := BattleSelectBox.inside(places, Vector2(125, 80), Vector2(95, 20))
	assert_eq(inside, [units[0].id, units[1].id, units[2].id] as Array[int])
	battle.call("_on_box_drawn", inside)
	assert_eq(orders.unit_ids(), inside)
	battle.call("_on_box_drawn", [] as Array[int])
	assert_eq(orders.unit_ids(), inside, "an empty box changes nothing")
