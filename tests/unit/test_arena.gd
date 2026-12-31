extends TestCase
## The dev arena's starting state: flat, empty, two sides, nothing ends the battle.


func test_arena_starts_empty_flat_and_without_victory_conditions() -> void:
	var arena := ArenaController.new()
	var state := arena._initial_state()
	arena.free()
	assert_true(state != null)
	assert_eq(state.player_count, 2)
	assert_eq(state.units.size(), 0)
	assert_true(state.objectives.conditions.is_empty())
	for c in state.map.grid().coords():
		assert_eq(state.map.grid().get_terrain(c), Terrain.Type.PLAINS)
	assert_eq(
		state.map.grid().coords().size(), ArenaController.ARENA_WIDTH * ArenaController.ARENA_HEIGHT
	)


func test_ending_the_turn_on_an_empty_arena_passes_the_command_without_ending_the_battle() -> void:
	var arena := ArenaController.new()
	var state := arena._initial_state()
	arena.free()
	var sim := GameSimulation.new(state)
	assert_true(sim.execute(EndTurnCommand.new()))
	assert_eq(state.current_player, 1)
	assert_false(state.is_over())


class Bench:
	extends ArenaController

	func _on_orders_changed() -> void:
		pass

	func _sync_panel() -> void:
		pass


func test_the_side_that_ended_its_turn_keeps_no_unit_selected() -> void:
	var arena := Bench.new()
	var state := arena._initial_state()
	var sim := GameSimulation.new(state)
	var tank := state.add_unit(
		0, preload("res://data/units/m1a2_sepv3.tres"), state.map.bounds_m.get_center()
	)
	arena.set("_sim", sim)
	var orders: BattleOrdersController = arena.get("_orders")
	var stage := BattleOrdersController.Stage.new()
	stage.input_allowed = func() -> bool: return true
	var root := Control.new()
	orders.setup(sim, arena.get("_knowledge"), root, stage)
	arena.add_child(orders)
	arena.call("_select", tank.id)
	assert_eq(orders.unit_id(), tank.id)
	arena.call("_end_human_turn")
	assert_eq(state.current_player, 1)
	assert_eq(arena.get("_selected_unit_id"), -1)
	assert_eq(orders.unit_id(), -1)
	arena.free()
	root.free()
