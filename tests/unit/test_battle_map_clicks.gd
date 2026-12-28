extends TestCase
## BattleController's map clicks (TASK-210): a click is a metre point and the unit under the cursor,
## and becomes a command (rule 3 of CLAUDE.md: the view never changes the state itself). Built from
## the script only, as test_battle_orders_arbitration does.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")

var battle: BattleController
var state: GameState
var sim: GameSimulation
var tank: Unit
var other: Unit
var enemy: Unit


class Silent:
	extends AudioDirector

	func play_ui(_action: StringName) -> bool:
		return false


class Clicks:
	extends BattleController

	var under := {}  # what _pick finds

	func _refresh_selection_ui() -> void:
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


func _build_state() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(8), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	other = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)) + Vector2(150, 0))
	enemy = state.add_unit(1, ABRAMS, Fixtures.at(Vector2i(3, 0)))


func after_each() -> void:
	(battle.get("_audio") as Node).free()
	battle.free()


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
	battle.set("_selected_unit_id", tank.id)
	var point := tank.position + Vector2(-123.45, 67.89)
	_click(point, null)
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as MoveUnitCommand).target, point)


func test_a_click_on_an_enemy_attacks_exactly_it() -> void:
	battle.set("_selected_unit_id", tank.id)
	_click(enemy.position + Vector2(10, 0), enemy)
	assert_eq(sim.history.size(), 1)
	assert_eq((sim.history[0] as AttackCommand).target_id, enemy.id)


func test_a_click_with_nothing_selected_or_off_the_map_orders_nothing() -> void:
	_click(Vector2(100, 100), null)
	_click(enemy.position, enemy)
	battle.set("_selected_unit_id", tank.id)
	_click(null, null)
	assert_eq(sim.history.size(), 0)


func test_everything_a_click_changed_is_in_the_history() -> void:
	battle.set("_selected_unit_id", tank.id)
	_click(tank.position + Vector2(-200, 0), null)
	_click(enemy.position, enemy)
	assert_eq(sim.history.size(), 2)
	var played := state.snapshot()
	_build_state()
	var again := GameSimulation.new(state)
	for command in sim.history:
		assert_true(again.execute(command))
	assert_eq(state.snapshot(), played)


func test_right_click_and_esc_drop_the_planned_move() -> void:
	var ground := {"point": tank.position + Vector2(-200, 0), "unit": null}
	(battle as Clicks).under = ground
	battle.set("_hover_point", ground["point"])
	battle.is_built = true
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	for drop: Callable in [
		func() -> void: battle.call("_on_camera_clicked", Vector2.ZERO, MOUSE_BUTTON_RIGHT),
		func() -> void: battle._unhandled_input(esc),
	]:
		battle.set("_selected_unit_id", tank.id)
		assert_true(battle.call("_shows_move_preview", tank))
		drop.call()
		assert_eq(battle.get("_selected_unit_id"), -1)
		assert_false(battle.call("_shows_move_preview", state.get_unit(-1)))
	assert_eq(sim.history.size(), 0)


func test_no_move_is_planned_in_fire_support() -> void:
	battle.set("_hover_point", tank.position + Vector2(-200, 0))
	assert_true(battle.call("_shows_move_preview", tank))
	battle.set("_fire_support_mode", true)
	assert_false(battle.call("_shows_move_preview", tank))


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
