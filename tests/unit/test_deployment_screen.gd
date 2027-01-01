# gdlint: disable=max-public-methods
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
	screen.setup(sim, 0, hud, rig, views, _place, _pick, _open)
	root.add_child(screen)
	screen.set_process(false)
	screen.begin(_place)
	rig.clicked.connect(
		func(at: Vector2, button: MouseButton) -> void:
			if _open():  # as BattleController does
				screen.handle_click(button, null, at)
	)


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


func _mouse_button(pressed: bool, at: Vector2, shift := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.shift_pressed = shift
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


func test_shift_and_dragging_turns_the_unit() -> void:
	screen.pick(first)
	var target := first.position + Vector2(-80, 0)
	_mouse_button(true, target, true)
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


func test_a_click_with_the_pause_or_briefing_open_places_nothing() -> void:
	var before := state.snapshot()
	screen.pick(first)
	var ghost := (views[first.id] as UnitView).position
	var target := first.position + Vector2(-80, 20)
	menu_open = true
	screen.hover(target, target)
	assert_eq((views[first.id] as UnitView).position, ghost, "the ghost waits")
	_mouse_button(true, target)
	_mouse_button(false, target)
	menu_open = false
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


## The phase begun anew, the units placed by hand (what a player's battle does).
func _begin_by_hand() -> void:
	screen.finish()
	state.deploying.clear()
	state.deployment_used = false
	assert_true(sim.execute(BeginDeploymentCommand.new([0] as Array[int], true)))
	screen.begin(_place)


func test_a_unit_not_placed_is_not_on_the_map() -> void:
	_begin_by_hand()
	var view: UnitView = views[first.id]
	assert_true(view.off_map and not view.visible)
	assert_eq(view.model_hit(_place(first.position) + Vector3(0, 5, 0), Vector3.DOWN), INF)
	assert_true(BattleCursor.footprint_unit(state, first.position, 0) == null)
	screen.pick(first)
	assert_true(view.off_map, "no ghost before the cursor is over the map")
	screen.put_back()
	screen.handle_click(MOUSE_BUTTON_LEFT, second)
	assert_eq(state.unplaced_units(0).size(), 2)


func test_placing_takes_the_next_unit_by_itself() -> void:
	_begin_by_hand()
	screen.pick(first)
	var target := first.position + Vector2(-60, 0)
	screen.hover(target, target)
	assert_false((views[first.id] as UnitView).off_map, "the ghost")
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_true(state.is_placed(first.id))
	assert_false((views[first.id] as UnitView).off_map)
	assert_eq(screen.picked_id(), second.id)
	assert_true((views[second.id] as UnitView).off_map, "its ghost waits for the cursor")
	screen.hover(target, target)  # the scene asks again once the events are shown
	assert_true((views[second.id] as UnitView).off_map, "the cursor has not moved")
	screen.hover(target + Vector2(40, 0), target + Vector2(40, 0))
	assert_false((views[second.id] as UnitView).off_map, "it has now")
	screen.put_back()
	screen.pick(second)
	assert_true(screen.handle_key(KEY_ESCAPE))
	assert_eq(screen.picked_id(), -1)


func test_start_waits_for_all_and_place_for_me_fills_in() -> void:
	_begin_by_hand()
	screen.start()
	assert_true(state.is_deploying())
	screen.place_rest()
	assert_true(sim.history[-1] is PlaceRemainingCommand)
	assert_eq(state.unplaced_units(0).size(), 0)
	assert_false((views[first.id] as UnitView).off_map)
	screen.reset()
	assert_eq(state.unplaced_units(0).size(), 2)
	assert_true((views[first.id] as UnitView).off_map)
	screen.place_rest()
	screen.start()
	assert_false(state.is_deploying())


func test_the_minimap_stays_when_the_enemy_has_the_first_turn() -> void:
	var other := Fixtures.battle(Fixtures.plains_grid(14), 2, 1)
	other.add_unit(0, SQUAD, Fixtures.at(Vector2i(-7, 0)))
	other.add_unit(1, SQUAD, Fixtures.at(Vector2i(8, 0)))
	var game := GameSimulation.new(other)
	assert_true(game.execute(BeginDeploymentCommand.new([1] as Array[int])))
	var defender := BattleHud.new()
	root.add_child(defender)
	defender.setup(1)
	defender.refresh(other)
	assert_true(defender.minimap().visible, "the player places units, the enemy does not move")
	assert_true(game.execute(EndDeploymentCommand.new()))
	defender.refresh(other)
	assert_false(defender.minimap().visible, "now it is the enemy's turn")


func test_the_cursor_tells_how_to_turn_the_unit() -> void:
	screen.pick(first)
	var tag := root.get_node("DeploymentTag") as PlacementTag
	assert_eq(tag.hint_text(), tag.tr(PlacementTag.HINT))


## The phase begun by hand with two platoons: twelve units, six in each.
func _begin_platoons() -> Array[Unit]:
	state.vehicle_level = true
	first.platoon = "a"
	second.platoon = "a"
	for i in 10:
		@warning_ignore("integer_division")
		var tile := Vector2i(-6 - i / 4, 2 + i % 4)
		var unit := state.add_unit(0, SQUAD, Fixtures.at(tile))
		unit.platoon = "a" if i < 4 else "b"
		var view := UnitView.new()
		world.add_child(view)
		view.setup(
			unit, null, _place(unit.position), root, func(_x: float, _z: float) -> float: return 0.0
		)
		views[unit.id] = view
	_begin_by_hand()
	return PlatoonPlan.units_of(state, 0, "a")


func test_a_platoon_is_placed_with_one_click_and_the_next_is_taken() -> void:
	var units := _begin_platoons()
	assert_eq(units.size(), 6)
	hud.deployment_list.slot_grabbed.emit("a")
	hud.deployment_list.slot_dropped.emit(Vector2(5, 300))  # a plain click: still over the list
	assert_eq(screen.picked_platoon(), "a")
	assert_eq(state.unplaced_units(0).size(), 12)
	var target := Fixtures.at(Vector2i(-7, 0))
	screen._over_hud = false  # _process sees the cursor leave the list
	screen.hover(target, target)
	assert_true(units.all(func(u: Unit) -> bool: return not views[u.id].off_map), "all ghosts")
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_true(sim.history[-1] is DeployPlatoonCommand)
	assert_true(units.all(func(u: Unit) -> bool: return state.is_placed(u.id)))
	assert_eq(screen.picked_platoon(), "b", "the next one is in hand")
	assert_true(views[units[0].id].in_platoon, "the platoon's symbol, not its own label")


func test_a_platoon_is_dragged_from_the_list() -> void:
	var units := _begin_platoons()
	var list := hud.deployment_list
	hud.deployment_list.hide()  # the fake camera has the area under it
	hud.deployment_bar.hide()
	hud.minimap().hide()
	var target := Fixtures.at(Vector2i(-7, 0))
	list.slot_grabbed.emit("a")
	list.slot_dragged.emit(target)
	assert_eq(state.unplaced_units(0).size(), 12, "nothing until it is let go")
	list.slot_dropped.emit(target)
	assert_true(units.all(func(u: Unit) -> bool: return state.is_placed(u.id)))


func test_one_vehicle_is_moved_alone_and_its_symbol_takes_the_platoon() -> void:
	var units := _begin_platoons()
	screen.place_rest()
	screen.handle_click(MOUSE_BUTTON_LEFT, units[0])
	assert_eq([screen.picked_id(), screen.picked_platoon()], [units[0].id, ""])
	var others := units.slice(1).map(func(u: Unit) -> Vector2: return u.position)
	var target: Variant = Deployment.nearest_valid(
		state, units[0], units[0].position + Vector2(-60, 0)
	)
	screen.hover(target, target)
	_mouse_button(true, target)
	_mouse_button(false, target)
	assert_eq(units[0].position, target)
	assert_eq(units.slice(1).map(func(u: Unit) -> Vector2: return u.position), others)
	assert_eq(screen.picked_id(), -1, "nothing else is taken")
	screen.pick_slot("a")
	assert_eq(screen.picked_platoon(), "a")
	screen.put_back()
	assert_eq(views[units[0].id].position, _place(target), "back where it stood")


func test_the_labels_come_back_after_the_deployment() -> void:
	var units := _begin_platoons()
	screen.place_rest()
	screen.start()
	screen.finish()
	assert_false(views[units[0].id].in_platoon)


func test_the_words_survive_a_unit_behind_the_camera() -> void:
	var tag := root.get_node("DeploymentTag") as PlacementTag
	screen._mouse = Vector2.INF  # what _project says of it
	screen.pick(first)
	assert_true(tag.position.is_finite() and tag.size.is_finite())
	assert_false(tag.visible)
	var target := first.position + Vector2(-60, 0)
	screen.hover(target, target)
	assert_true(tag.visible and tag.size.is_finite())
