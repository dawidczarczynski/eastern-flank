# gdlint: disable=max-public-methods
extends TestCase
## OrdersMenuController (TASK-082): RMB on an own unit opens the menu (not on enemies, not on the
## AI's turn), keys 1–6 trigger, Esc closes, every command goes through GameSimulation.execute(),
## the ring follows a (fake) projection and stays on screen, the targeting mode highlights the
## command's legal targets and a cancel leaves the state unchanged.

const Fixtures := preload("res://tests/fixtures.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const VIEWPORT := Vector2(1600, 900)

var state: GameState
var sim: GameSimulation
var tank: Unit
var enemy: Unit
var menu: OrdersMenuController
var root: Control
var screen := {}  # unit id -> Vector2, the fake projection
var allowed := true
var executed: Array[Dictionary] = []  # events the simulation emitted
var highlighted := {}
var bar_title := ""
var moves: Array[int] = []
var rejections: Array[String] = []


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(10), 2, 1)
	tank = state.add_unit(0, ABRAMS, Fixtures.at(Vector2i(0, 0)))
	enemy = state.add_unit(1, SQUAD, Fixtures.at(Vector2i(2, 0)))
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(func(e: Dictionary) -> void: executed.append(e))
	screen = {tank.id: Vector2(800, 450), enemy.id: Vector2(900, 450)}
	root = Control.new()
	root.size = VIEWPORT
	(Engine.get_main_loop() as SceneTree).root.add_child(root)
	menu = OrdersMenuController.new()
	menu.setup(
		sim,
		0,
		root,
		func(id: int) -> Variant: return screen.get(id),
		func() -> Vector2: return VIEWPORT,
		func() -> bool: return allowed
	)
	root.add_child(menu)
	menu.set_process(false)
	menu.targeting_changed.connect(
		func(plan: Dictionary, title: String, _u: String, _h: String) -> void:
			highlighted = plan
			bar_title = title
	)
	menu.move_requested.connect(func(id: int) -> void: moves.append(id))
	menu.rejected.connect(func(reason: String) -> void: rejections.append(reason))


func after_each() -> void:
	root.queue_free()
	root.get_parent().remove_child(root)


func _event_types() -> Array[StringName]:
	var result: Array[StringName] = []
	for e in executed:
		result.append(e["type"])
	return result


func test_rmb_click_on_an_own_unit_opens_the_menu() -> void:
	assert_true(menu.handle_click(MOUSE_BUTTON_RIGHT, tank.position, tank))
	assert_true(menu.is_open())
	assert_eq(menu.unit_id(), tank.id)
	assert_true(menu.ring().visible)
	assert_true(menu.card().visible)


func test_lmb_on_an_own_unit_does_not_open_it() -> void:
	assert_false(menu.handle_click(MOUSE_BUTTON_LEFT, tank.position, tank))
	assert_false(menu.is_open())


func test_enemy_units_do_not_open_it() -> void:
	assert_false(menu.handle_click(MOUSE_BUTTON_RIGHT, enemy.position, enemy))
	assert_false(menu.is_open())
	assert_false(menu.open(enemy.id))


func test_not_on_the_ai_turn_or_while_input_is_blocked() -> void:
	allowed = false
	assert_false(menu.handle_click(MOUSE_BUTTON_RIGHT, tank.position, tank))
	assert_false(menu.is_open())


func test_rmb_on_an_enemy_with_the_menu_open_closes_it_and_leaves_the_click() -> void:
	menu.open(tank.id)
	# the target ring takes it
	assert_false(menu.handle_click(MOUSE_BUTTON_RIGHT, enemy.position, enemy))
	assert_false(menu.is_open())


func test_lmb_elsewhere_closes_it() -> void:
	menu.open(tank.id)
	assert_true(menu.handle_click(MOUSE_BUTTON_LEFT, Fixtures.at(Vector2i(-3, 0)), null))
	assert_false(menu.is_open())


func test_esc_closes() -> void:
	menu.open(tank.id)
	assert_true(menu.handle_key(KEY_ESCAPE))
	assert_false(menu.is_open())
	assert_false(menu.handle_key(KEY_ESCAPE))  # nothing left to close


func test_number_keys_map_to_slots() -> void:
	assert_eq(OrdersMenuController.slot_for_key(KEY_1), 0)
	assert_eq(OrdersMenuController.slot_for_key(KEY_6), 5)
	assert_eq(OrdersMenuController.slot_for_key(KEY_KP_3), 2)
	assert_eq(OrdersMenuController.slot_for_key(KEY_7), -1)
	assert_eq(OrdersMenuController.slot_for_key(KEY_0), -1)


func test_key_5_digs_in_through_the_simulation() -> void:
	menu.open(tank.id)
	assert_true(menu.handle_key(KEY_5))
	assert_false(menu.is_open())
	assert_true(tank.dug)
	assert_eq(sim.history.size(), 1)
	assert_true(sim.history[0] is DigInCommand)
	assert_true(_event_types().has(&"unit_order_issued"))


func test_a_disabled_slot_only_shows_why() -> void:
	menu.open(tank.id)
	var before := state.snapshot()
	assert_true(menu.handle_key(KEY_6))  # Camouflage: not built
	assert_true(menu.is_open())
	assert_eq(menu.ring().hovered, 5)
	assert_eq(state.snapshot(), before)
	assert_eq(sim.history.size(), 0)


func test_key_1_hands_the_unit_to_the_move_selection() -> void:
	menu.open(tank.id)
	menu.handle_key(KEY_1)
	assert_eq(moves, [tank.id] as Array[int])
	assert_false(menu.is_open())
	assert_eq(sim.history.size(), 0)


func test_menu_follows_the_projection_and_stays_on_screen() -> void:
	menu.open(tank.id)
	assert_eq(menu.ring_center(), Vector2(800, 450))
	screen[tank.id] = Vector2(700, 500)  # the camera moved
	menu.follow()
	assert_eq(menu.ring_center(), Vector2(700, 500))
	screen[tank.id] = Vector2(-50, 2000)  # off the bottom-left corner
	menu.follow()
	var half := RadialRingGeometry.SIZE * 0.5
	assert_eq(menu.ring_center(), Vector2(half, VIEWPORT.y - half))
	var card := Rect2(menu.card().position, menu.card().card_size())
	assert_true(Rect2(Vector2.ZERO, VIEWPORT).encloses(card), "card on screen: %s" % card)


func test_menu_closes_when_the_unit_leaves_the_screen_or_input_stops() -> void:
	menu.open(tank.id)
	screen.erase(tank.id)
	menu.follow()
	assert_false(menu.is_open())
	screen[tank.id] = Vector2(800, 450)
	menu.open(tank.id)
	allowed = false
	menu.follow()
	assert_false(menu.is_open())


func test_targeting_highlights_exactly_the_legal_targets() -> void:
	menu.open(tank.id)
	menu.handle_key(KEY_2)  # Blind fire
	assert_true(menu.is_targeting())
	assert_eq(menu.targeting_order(), OrderRules.BLIND_FIRE)
	assert_eq(highlighted, OrdersMenuModel.targeting(state, tank.id, OrderRules.BLIND_FIRE))
	assert_eq(highlighted["enemies"], [enemy.id] as Array[int])
	assert_true(menu.accepts(enemy.position, enemy))
	assert_false(menu.accepts(Fixtures.at(Vector2i(1, 0))), "bare ground")
	assert_eq(bar_title, "Blind fire")
	menu.handle_key(KEY_3)  # Smoke from the menu is not reachable while targeting
	assert_eq(menu.targeting_order(), OrderRules.BLIND_FIRE)


func test_cancel_leaves_the_state_unchanged() -> void:
	var before := state.snapshot()
	menu.open(tank.id)
	menu.handle_key(KEY_2)
	assert_true(menu.handle_click(MOUSE_BUTTON_RIGHT, enemy.position, enemy))
	assert_false(menu.is_targeting())
	assert_true(highlighted.is_empty())
	menu.open(tank.id)
	menu.handle_key(KEY_3)  # Smoke
	assert_true(menu.handle_key(KEY_ESCAPE))
	assert_false(menu.is_targeting())
	assert_eq(state.snapshot(), before)
	assert_eq(sim.history.size(), 0)


func test_lmb_on_a_target_fires_through_the_simulation() -> void:
	menu.open(tank.id)
	menu.handle_key(KEY_2)
	assert_true(menu.handle_click(MOUSE_BUTTON_LEFT, Fixtures.at(Vector2i(1, 0)), null))
	assert_eq(rejections, ["No enemy at that point."] as Array[String])
	assert_true(menu.is_targeting())
	assert_eq(sim.history.size(), 0)
	assert_true(menu.handle_click(MOUSE_BUTTON_LEFT, enemy.position, enemy))
	assert_false(menu.is_targeting())
	assert_eq(sim.history.size(), 1)
	assert_true(sim.history[0] is BlindFireCommand)
	assert_true(_event_types().has(&"unit_order_issued"))


func test_targeting_ends_when_input_stops() -> void:
	menu.open(tank.id)
	menu.handle_key(KEY_3)
	allowed = false
	menu.follow()
	assert_false(menu.is_targeting())


func test_the_hole_toggles_the_unit_card_in_place_of_the_summary() -> void:
	menu.open(tank.id)
	assert_true(menu.card().visible)
	menu.toggle_info()
	assert_true(menu.info().visible)
	assert_false(menu.card().visible)
	menu.toggle_info()
	assert_false(menu.info().visible)
	assert_true(menu.card().visible)


func test_an_order_goes_to_the_exact_point() -> void:
	menu.open(tank.id)
	menu.handle_key(KEY_3)  # Smoke
	var point := Fixtures.at(Vector2i(1, 0)) + Vector2(31.25, -17.5)
	assert_true(menu.handle_click(MOUSE_BUTTON_LEFT, point, null))
	assert_eq((sim.history[0] as SmokeCommand).target, point)


func test_blind_fire_hits_the_clicked_one_of_two_close_enemies() -> void:
	var second := state.add_unit(1, SQUAD, enemy.position - Vector2(141, 0))
	menu.open(tank.id)
	menu.handle_key(KEY_2)
	assert_true(menu.handle_click(MOUSE_BUTTON_LEFT, enemy.position, second))
	assert_eq((sim.history[0] as BlindFireCommand).target, second.position)
	assert_true(second.hp < SQUAD.max_hp or not second.is_alive(), "the clicked one was hit")
	assert_eq(enemy.hp, SQUAD.max_hp)
