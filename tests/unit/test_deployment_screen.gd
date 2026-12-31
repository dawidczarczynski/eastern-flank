extends TestCase
## DeploymentScreen (TASK-210): the player's hands in the deployment phase. Every change of the
## state goes through GameSimulation.execute(): looking, carrying and putting back leave no trace.

const Fixtures := preload("res://tests/fixtures.gd")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const SCREEN_PX := 1.0  # the fake camera: 1 px = 1 m

var state: GameState
var sim: GameSimulation
var first: Unit
var second: Unit
var root: Control
var world: Node3D
var hud: BattleHud
var rig: CameraRig
var screen: DeploymentScreen
var views := {}
var menu_open := false
var blocked := false  # a briefing over the map


func before_each() -> void:
	menu_open = false
	blocked = false
	state = Fixtures.battle(Fixtures.plains_grid(14), 2, 1)
	first = state.add_unit(0, SQUAD, Fixtures.at(Vector2i(-7, 0)))
	second = state.add_unit(0, SQUAD, Fixtures.at(Vector2i(-7, 1)))
	state.add_unit(1, SQUAD, Fixtures.at(Vector2i(8, 0)))
	sim = GameSimulation.new(state)
	assert_true(sim.execute(BeginDeploymentCommand.new([0] as Array[int])))
	root = Control.new()
	world = Node3D.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	(Engine.get_main_loop() as SceneTree).root.add_child(world)
	hud = BattleHud.new()
	root.add_child(hud)
	hud.setup(0)
	rig = CameraRig.new()
	views = {}
	for unit in state.units_of(0):
		var view := UnitView.new()
		world.add_child(view)
		view.setup(
			unit, null, _place(unit.position), root, func(_x: float, _z: float) -> float: return 0.0
		)
		views[unit.id] = view
	screen = DeploymentScreen.new()
	screen.setup(sim, 0, hud, rig, views, _place, _pick, _open, _close_menu)
	root.add_child(screen)
	screen.set_process(false)
	screen.begin(_place)


func after_each() -> void:
	for node: Node in [root, world]:
		node.get_parent().remove_child(node)
		node.free()
	rig.free()


func _place(p: Vector2) -> Vector3:
	return Vector3(p.x, 0.0, p.y)


func _pick(at: Vector2) -> Dictionary:
	return {"point": at * SCREEN_PX, "unit": null}


func _open() -> bool:
	return not menu_open and not blocked


func _close_menu() -> bool:
	var was_open := menu_open
	menu_open = false
	return was_open


func _mouse_button(pressed: bool, at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = at
	rig._unhandled_input(event)


func test_carrying_a_unit_changes_nothing_until_the_button_is_released() -> void:
	var before := state.snapshot()
	var history := sim.history.size()
	screen.handle_click(MOUSE_BUTTON_LEFT, first)
	assert_eq(screen.picked_id(), first.id)
	var target := first.position + Vector2(-80, 20)
	screen.hover(target, target)
	assert_eq((views[first.id] as UnitView).position, _place(target), "the ghost is at the cursor")
	_mouse_button(true, target)
	assert_eq(state.snapshot(), before)
	assert_eq(sim.history.size(), history)
	_mouse_button(false, target)
	assert_eq(sim.history.size(), history + 1)
	assert_true(sim.history[-1] is DeployUnitCommand)
	assert_eq(first.position, target)
	assert_eq(screen.picked_id(), -1)
	assert_false(rig.left_is_tool, "the camera has its left button back")


func test_holding_and_dragging_turns_the_unit() -> void:
	screen.pick(first)
	var target := first.position + Vector2(-80, 0)
	_mouse_button(true, target)
	screen.hover(target + Vector2(100, 0), target + Vector2(100, 0))  # east
	_mouse_button(false, target + Vector2(100, 0))
	assert_eq(first.position, target, "it stays where the button went down")
	assert_true(absf(first.facing - PI / 2.0) < 0.001)


func test_a_place_that_is_not_legal_only_says_so() -> void:
	var before := state.snapshot()
	screen.pick(first)
	var near := (state.radius_of(second) + state.min_distance(first, second)) / 2.0
	var beside := second.position + Vector2(0, near)  # off its circle, inside the distance
	assert_eq(Deployment.problem(state, first, beside), "too_close")
	_mouse_button(true, beside)
	_mouse_button(false, beside)
	assert_eq(screen.picked_id(), first.id, "still in hand")
	assert_eq(state.snapshot(), before)


func test_a_click_on_another_own_unit_takes_that_one() -> void:
	var before := state.snapshot()
	screen.pick(first)
	var on_it := second.position + Vector2(0, 5)
	_mouse_button(true, on_it)
	_mouse_button(false, on_it)
	assert_eq(screen.picked_id(), second.id)
	assert_eq(state.snapshot(), before)


func test_a_click_with_the_menu_or_briefing_open_places_nothing() -> void:
	var before := state.snapshot()
	screen.pick(first)
	var ghost := (views[first.id] as UnitView).position
	var target := first.position + Vector2(-80, 20)
	menu_open = true
	screen.hover(target, target)
	assert_eq((views[first.id] as UnitView).position, ghost, "the ghost waits")
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_false(menu_open, "the click closes the menu")
	blocked = true
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_eq(state.snapshot(), before)
	assert_eq(screen.picked_id(), first.id)
	blocked = false
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_eq(first.position, target)


func test_rmb_and_esc_put_it_back() -> void:
	for back: Callable in [
		func() -> void: screen.handle_click(MOUSE_BUTTON_RIGHT, null),
		func() -> void: assert_true(screen.handle_key(KEY_ESCAPE)),
	]:
		var before := state.snapshot()
		var at := first.position
		screen.pick(first)
		screen.hover(at + Vector2(-60, 0), Vector2.ZERO)
		back.call()
		assert_eq(screen.picked_id(), -1)
		assert_eq((views[first.id] as UnitView).position, _place(at))
		assert_eq(state.snapshot(), before)
	assert_false(screen.handle_key(KEY_ESCAPE), "nothing in hand: Esc is the menu's")


func test_enemy_units_cannot_be_picked() -> void:
	screen.handle_click(MOUSE_BUTTON_LEFT, state.units_of(1)[0])
	assert_eq(screen.picked_id(), -1)


func test_tab_takes_the_next_unit() -> void:
	screen.handle_key(KEY_TAB)
	assert_eq(screen.picked_id(), first.id)
	screen.handle_key(KEY_TAB)
	assert_eq(screen.picked_id(), second.id)


func test_reset_and_start_are_commands_too() -> void:
	var at := first.position
	assert_true(sim.execute(DeployUnitCommand.new(first.id, at + Vector2(-50, 0), 0.0)))
	screen.reset()
	assert_true(sim.history[-1] is ResetDeploymentCommand)
	assert_eq(first.position, at)
	screen.handle_key(KEY_ENTER)
	assert_true(sim.history[-1] is EndDeploymentCommand)
	assert_false(state.is_deploying())
	screen.finish()
	assert_false(screen.is_active())
	assert_false(hud.minimap().has_outline())


func test_a_concealed_unit_has_no_label_and_cannot_be_picked_until_revealed() -> void:
	var enemy := state.units_of(1)[0]
	var view := UnitView.new()
	view.concealed = true
	world.add_child(view)
	view.setup(
		enemy, null, _place(enemy.position), root, func(_x: float, _z: float) -> float: return 0.0
	)
	view.refresh_label()
	var above := _place(enemy.position) + Vector3(0, 5, 0)
	assert_false(view.label().visible)
	assert_eq(view.model_hit(above, Vector3.DOWN), INF)
	view.reveal()
	assert_true(view.visible)
	assert_true(view.model_hit(above, Vector3.DOWN) < INF)


func test_the_line_under_the_time_line_tells_how_to_place_the_unit_in_hand() -> void:
	screen.pick(first)
	assert_true(hud.prompt().contains(screen.tr(DeploymentScreen.PROMPT)), hud.prompt())
	screen.put_back()
	assert_eq(hud.prompt(), "")
