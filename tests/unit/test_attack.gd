# gdlint: disable=max-public-methods
extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")
const Tiles := preload("res://tests/battle_tiles.gd")

var sim: GameSimulation
var state: GameState
var unit: Unit
var enemy: Unit
var far_enemy: Unit
var events: Array[Dictionary] = []
var rejections: Array[String] = []


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(4), 2, 1)
	unit = state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 0)))
	enemy = state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(1, 0)))
	far_enemy = state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(-3, 0)))
	sim = GameSimulation.new(state)
	sim.event_emitted.connect(func(e: Dictionary) -> void: events.append(e))
	sim.command_rejected.connect(
		func(_c: Command, reason: String) -> void: rejections.append(reason)
	)


func _events_of(type: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for e in events:
		if e["type"] == type:
			result.append(e)
	return result


## A player-0 unit at (0, 1) (next to `enemy`) whose every shot hits: it deals exactly `hp`.
func _sure(hp: int) -> Unit:
	return state.add_unit(0, Fixtures.sure_fighter(hp), Fixtures.at(Vector2i(0, 1)))


func test_attack_adjacent_enemy_deals_one_damage_per_hit() -> void:
	var striker := _sure(2)
	assert_true(sim.execute(AttackCommand.new(striker.id, enemy.id)))
	assert_eq(enemy.hp, 8)


func test_attack_reduces_hp_by_the_damage_of_the_event() -> void:
	assert_true(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_eq(enemy.hp, 10 - int(events[0]["damage"]))


func test_hit_chance_is_at_least_one_face_of_the_die() -> void:
	var tank := state.add_unit(1, Fixtures.fighter(1, 9), Fixtures.at(Vector2i(0, 1)))
	assert_eq(AttackCommand.hit_on(state, unit, tank), 1)  # max(1, 4 - 9)
	var striker := state.add_unit(0, Fixtures.fighter(4, 2, 1), Fixtures.at(Vector2i(1, 1)))
	assert_true(sim.execute(AttackCommand.new(striker.id, tank.id)))  # a d1 hitting on 1
	assert_eq(tank.hp, 9)


func test_unit_attacked_event_fields() -> void:
	var striker := _sure(2)
	sim.execute(AttackCommand.new(striker.id, enemy.id))
	var e := events[0]
	assert_eq(e["type"], &"unit_attacked")
	assert_false(e["counter"])
	assert_eq(e["attacker_id"], striker.id)
	assert_eq(e["target_id"], enemy.id)
	assert_eq(e["shots"], 2)
	assert_eq(e["damage"], 2)
	assert_eq(e["target_hp"], 8)
	assert_eq(events[1]["type"], &"unit_attacked", "the target's counter")
	assert_true(events[1]["counter"])
	assert_eq(events[1]["shots"], 8)


func test_out_of_range_is_rejected() -> void:
	assert_false(sim.execute(AttackCommand.new(unit.id, far_enemy.id)))
	assert_eq(rejections, ["out_of_range"] as Array[String])
	assert_eq(far_enemy.hp, 10)


func test_attack_range_comes_from_definition() -> void:
	var ranged := state.add_unit(0, Fixtures.fighter(4, 2, 10, 2), Fixtures.at(Vector2i(-1, 0)))
	assert_true(sim.execute(AttackCommand.new(ranged.id, enemy.id)))  # distance 2


func test_target_beyond_attack_range_is_rejected() -> void:
	var ranged := state.add_unit(0, Fixtures.fighter(4, 2, 10, 2), Fixtures.at(Vector2i(-2, 0)))
	assert_false(sim.execute(AttackCommand.new(ranged.id, enemy.id)))  # distance 3
	assert_eq(rejections, ["out_of_range"] as Array[String])


func test_cannot_attack_own_unit() -> void:
	var friend := state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(0, 1)))
	assert_false(sim.execute(AttackCommand.new(unit.id, friend.id)))
	assert_eq(rejections, ["not_an_enemy"] as Array[String])


func test_cannot_attack_with_enemy_unit() -> void:
	assert_false(sim.execute(AttackCommand.new(enemy.id, unit.id)))
	assert_eq(rejections, ["not_your_unit"] as Array[String])


func test_missing_units_are_rejected() -> void:
	assert_false(sim.execute(AttackCommand.new(999, enemy.id)))
	assert_false(sim.execute(AttackCommand.new(unit.id, 999)))
	assert_eq(rejections, ["unit_not_found", "unit_not_found"] as Array[String])


func test_cannot_attack_dead_unit() -> void:
	enemy.hp = 0
	assert_false(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_eq(rejections, ["unit_not_found"] as Array[String])


func test_can_attack_only_once_per_turn() -> void:
	assert_true(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_false(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_eq(rejections, ["already_attacked"] as Array[String])
	assert_eq(enemy.hp, 10 - int(events[0]["damage"]))


func test_attack_zeroes_remaining_moves() -> void:
	assert_true(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_true(unit.has_attacked)
	assert_eq(unit.move_budget_left, 0)
	assert_false(sim.execute(MoveUnitCommand.new(unit.id, Fixtures.at(Vector2i(-1, 0)))))


func test_attack_resets_on_next_own_turn() -> void:
	var striker := _sure(2)
	sim.execute(AttackCommand.new(striker.id, enemy.id))
	sim.execute(EndTurnCommand.new())
	assert_true(striker.has_attacked)  # still the enemy's turn
	sim.execute(EndTurnCommand.new())
	assert_false(striker.has_attacked)
	assert_eq(striker.move_budget_left, Fixtures.budget(3))
	striker.hp = 2  # whatever the counter left
	assert_true(sim.execute(AttackCommand.new(striker.id, enemy.id)))
	assert_eq(enemy.hp, 6)


func test_lethal_attack_kills_and_emits_unit_died() -> void:
	enemy.hp = 2
	assert_true(sim.execute(AttackCommand.new(_sure(2).id, enemy.id)))
	assert_eq(enemy.hp, 0)
	assert_false(enemy.is_alive())
	assert_eq(events.size(), 2)
	assert_eq(events[0]["type"], &"unit_attacked")
	assert_eq(events[0]["target_hp"], 0)
	assert_eq(events[1], {"type": &"unit_died", "unit_id": enemy.id})


func test_hp_does_not_go_below_zero() -> void:
	enemy.hp = 1
	sim.execute(AttackCommand.new(_sure(2).id, enemy.id))
	assert_eq(enemy.hp, 0)
	assert_eq(events[0]["damage"], 2)


func test_dead_unit_is_not_returned_and_does_not_block() -> void:
	enemy.hp = 2
	sim.execute(AttackCommand.new(_sure(2).id, enemy.id))
	assert_eq(Tiles.unit_at(state, Vector2i(1, 0)), null)
	assert_false(state.units_of(1).has(enemy))
	assert_eq(state.units_of(1).size(), 1)
	assert_true(state.units_near(Fixtures.at(Vector2i(1, 0)), 100.0).is_empty())
	# Another own unit can step onto the freed tile.
	var other := state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(1, 1)))
	assert_true(sim.execute(MoveUnitCommand.new(other.id, Fixtures.at(Vector2i(1, 0)))))


func test_killing_last_enemy_ends_game() -> void:
	far_enemy.hp = 0
	enemy.hp = 2
	assert_true(sim.execute(AttackCommand.new(_sure(2).id, enemy.id)))
	assert_eq(state.winner, 0)
	assert_eq(events.size(), 3)
	assert_eq(events[1]["type"], &"unit_died")
	assert_eq(events[2], {"type": &"game_over", "winner": 0, "reason": &"eliminated"})


func test_killing_non_last_enemy_does_not_end_game() -> void:
	enemy.hp = 2
	sim.execute(AttackCommand.new(_sure(2).id, enemy.id))
	assert_eq(state.winner, -1)
	assert_eq(_events_of(&"game_over").size(), 0)


func test_game_continues_while_two_players_have_units() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(4), 3, 1)
	unit = state.add_unit(0, Fixtures.sure_fighter(2), Fixtures.at(Vector2i(0, 0)))
	enemy = state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(1, 0)))
	state.add_unit(2, Fixtures.infantry(), Fixtures.at(Vector2i(-3, 0)))
	sim = GameSimulation.new(state)
	enemy.hp = 2
	assert_true(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_false(enemy.is_alive())
	assert_eq(state.winner, -1)


func test_commands_rejected_after_game_over() -> void:
	far_enemy.hp = 0
	enemy.hp = 2
	var second := state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(1, -1)))
	sim.execute(AttackCommand.new(_sure(2).id, enemy.id))
	assert_true(state.is_over())
	rejections.clear()
	assert_false(sim.execute(MoveUnitCommand.new(second.id, Fixtures.at(Vector2i(1, -2)))))
	assert_false(sim.execute(AttackCommand.new(second.id, enemy.id)))
	assert_false(sim.execute(EndTurnCommand.new()))
	assert_eq(rejections, ["game_over", "game_over", "game_over"] as Array[String])
	assert_eq(state.current_player, 0)


func _damage_on(terrain: Terrain.Type, attack: int, attacker_terrain := Terrain.Type.PLAINS) -> int:
	state.map.grid().set_terrain(Vector2i(0, 0), attacker_terrain)
	state.map.grid().set_terrain(Vector2i(1, 0), terrain)
	var striker := state.add_unit(0, Fixtures.fighter(attack, 2), Fixtures.at(Vector2i(0, 0)))
	return AttackCommand.compute_damage(state, striker, enemy)


func test_position_bonus_raises_defender_defense() -> void:
	var base := _damage_on(Terrain.Type.PLAINS, 5)
	state.position_bonus_per_player[enemy.owner_id] = 1
	assert_eq(_damage_on(Terrain.Type.PLAINS, 5), base - 1)
	state.position_bonus_per_player[enemy.owner_id] = -1
	assert_eq(_damage_on(Terrain.Type.PLAINS, 5), base + 1)
	state.position_bonus_per_player[enemy.owner_id] = 9
	assert_eq(_damage_on(Terrain.Type.PLAINS, 5), 1)


func test_compute_damage_attack_four_by_terrain() -> void:
	assert_eq(_damage_on(Terrain.Type.PLAINS, 4), 2)
	assert_eq(_damage_on(Terrain.Type.FOREST, 4), 1)
	assert_eq(_damage_on(Terrain.Type.HILLS, 4), 1)


func test_compute_damage_attack_seven_by_terrain() -> void:
	assert_eq(_damage_on(Terrain.Type.PLAINS, 7), 5)
	assert_eq(_damage_on(Terrain.Type.FOREST, 7), 4)
	assert_eq(_damage_on(Terrain.Type.HILLS, 7), 3)


func test_attacker_tile_is_ignored() -> void:
	assert_eq(_damage_on(Terrain.Type.PLAINS, 7, Terrain.Type.HILLS), 5)


func test_attack_applies_terrain_defense() -> void:
	state.map.grid().set_terrain(Fixtures.hex(enemy.position), Terrain.Type.HILLS)
	assert_eq(AttackCommand.hit_on(state, unit, enemy), 1)  # max(1, 4 - (2 + 2))
	var replay := RandomNumberGenerator.new()
	replay.seed = state.rng.seed
	replay.state = state.rng.state
	var hits := 0
	for i in 10:
		if replay.randi_range(1, 10) <= 1:
			hits += 1
	assert_true(sim.execute(AttackCommand.new(unit.id, enemy.id)))
	assert_eq(events[0]["damage"], hits)
	assert_eq(enemy.hp, 10 - hits)


func test_tiles_in_range_one_in_the_middle_is_six_tiles() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	var unit := state.add_unit(0, Fixtures.fighter(4, 2, 10, 1), Fixtures.at(Vector2i(0, 0)))
	var tiles := Tiles.tiles_in_range(state, unit)
	assert_eq(tiles.size(), 6)
	assert_false(tiles.has(Fixtures.hex(unit.position)))


func test_tiles_in_range_two_in_the_middle_is_eighteen_tiles() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	var unit := state.add_unit(0, Fixtures.fighter(4, 2, 10, 2), Fixtures.at(Vector2i(0, 0)))
	assert_eq(Tiles.tiles_in_range(state, unit).size(), 18)


func test_tiles_in_range_near_the_edge_only_contains_grid_tiles() -> void:
	var grid := Fixtures.plains_grid(3)
	var state := Fixtures.battle(grid, 2, 1)
	var unit := state.add_unit(0, Fixtures.fighter(4, 2, 10, 5), Fixtures.at(Vector2i(3, 0)))
	var tiles := Tiles.tiles_in_range(state, unit)
	# Radius-3 grid has 37 tiles; all except the unit's own are within distance 5 of (3, 0).
	var expected := 0
	for c in grid.coords():
		var d := Hex.distance(c, Fixtures.hex(unit.position))
		if d >= 1 and d <= 5:
			expected += 1
	assert_eq(tiles.size(), expected)
	for c in tiles:
		assert_true(grid.has_tile(c))
		assert_true(Hex.distance(c, Fixtures.hex(unit.position)) <= 5)
