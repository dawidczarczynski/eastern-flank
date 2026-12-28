extends TestCase
## BattleController routing of the orders menu (TASK-082 review): Esc closes the menu before any
## other handler (the selection stays), and ending the turn resets the menu. The controller is
## built from its script only (no scene, no map): the paths under test touch only the
## simulation, the orders menu and the target ring.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")

var battle: BattleController
var root: Control
var sim: GameSimulation
var tank: Unit


func before_each() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	state.add_unit(1, SQUAD, Fixtures.at(Vector2i(6, 0)))
	sim = GameSimulation.new(state)
	battle = BattleController.new()
	battle.set("_sim", sim)
	battle.is_built = true
	root = Control.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	var orders: OrdersMenuController = battle.get("_orders")
	orders.setup(
		sim,
		0,
		root,
		func(_id: int) -> Variant: return Vector2(400, 300),
		func() -> Vector2: return Vector2(1600, 900),
		func() -> bool: return true
	)
	root.add_child(orders)


func after_each() -> void:
	root.get_parent().remove_child(root)
	root.free()
	battle.free()


func _orders() -> OrdersMenuController:
	return battle.get("_orders")


func _key(keycode: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.pressed = true
	battle._unhandled_input(event)


func test_esc_closes_the_orders_menu_before_deselecting() -> void:
	battle.set("_selected_unit_id", tank.id)
	assert_true(_orders().open(tank.id))
	_key(KEY_ESCAPE)
	assert_false(_orders().is_open())
	assert_eq(battle.get("_selected_unit_id"), tank.id, "the Esc was used by the menu")


func test_esc_leaves_the_targeting_mode_first() -> void:
	battle.set("_selected_unit_id", tank.id)
	_orders().open(tank.id)
	_key(KEY_3)  # Smoke screen: targeting
	assert_true(_orders().is_targeting())
	_key(KEY_ESCAPE)
	assert_false(_orders().is_targeting())
	assert_eq(battle.get("_selected_unit_id"), tank.id)


func test_number_keys_reach_the_menu() -> void:
	_orders().open(tank.id)
	_key(KEY_5)
	assert_true(tank.dug)
	assert_true(sim.history[0] is DigInCommand)


func test_ending_the_turn_resets_the_menu() -> void:
	_orders().open(tank.id)
	battle.call("_end_human_turn")
	assert_false(_orders().is_open())
	assert_false(_orders().is_targeting())
