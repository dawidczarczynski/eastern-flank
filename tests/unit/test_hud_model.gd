# gdlint: disable=max-public-methods
extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")
const Tiles := preload("res://tests/battle_tiles.gd")
const ABRAMS := preload("res://data/units/m1a2_sepv3.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")
const HOMAR := preload("res://data/units/homar_k.tres")
const URAGAN := preload("res://data/units/bm27_uragan.tres")

var state: GameState
var sim: GameSimulation
var attacker: Unit
var victim: Unit


func before_each() -> void:
	state = Fixtures.battle(Fixtures.plains_grid(3), 2, 1)
	attacker = state.add_unit(0, Fixtures.fighter(20, 2), Fixtures.at(Vector2i(0, 0)))
	state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(-3, 0)))
	state.add_unit(0, Fixtures.infantry(), Fixtures.at(Vector2i(-3, 1)))
	victim = state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(1, 0)))
	state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(3, 0)))
	state.add_unit(1, Fixtures.infantry(), Fixtures.at(Vector2i(3, -1)))
	sim = GameSimulation.new(state)


func test_result_banner() -> void:
	assert_eq(HudModel.result_banner(state, 0), "")
	state.finish(0, &"eliminated")
	assert_eq(HudModel.result_banner(state, 0), "VICTORY")
	state.finish(1, &"eliminated")
	assert_eq(HudModel.result_banner(state, 0), "DEFEAT")


func test_result_banner_for_a_draw() -> void:
	state.finish(-1, &"turn_limit")
	assert_eq(HudModel.result_banner(state, 0), "DRAW")


func test_turn_text_shows_the_turn_limit() -> void:
	assert_eq(HudModel.turn_text(3, 0), "03")
	assert_eq(HudModel.turn_text(3, 8), "03 / 08")
	assert_eq(HudModel.turn_text(12, 15), "12 / 15")


func test_result_reason_follows_the_end_reason_and_the_side() -> void:
	assert_eq(HudModel.result_reason(state, 0), "")
	state.finish(0, &"objective_taken")
	assert_eq(HudModel.result_reason(state, 0), "OBJECTIVES TAKEN")
	assert_eq(HudModel.result_reason(state, 1), "OBJECTIVES LOST")
	state.finish(1, &"eliminated")
	assert_eq(HudModel.result_reason(state, 0), "OUR FORCES ELIMINATED")
	assert_eq(HudModel.result_reason(state, 1), "ENEMY ELIMINATED")
	state.finish(0, &"enemy_destroyed")
	assert_eq(HudModel.result_reason(state, 0), "ENEMY DESTROYED")
	state.finish(-1, &"turn_limit")
	assert_eq(HudModel.result_reason(state, 0), "TURN LIMIT REACHED")
	state.finish(-1, &"no_such_reason")
	assert_eq(HudModel.result_reason(state, 0), "")
