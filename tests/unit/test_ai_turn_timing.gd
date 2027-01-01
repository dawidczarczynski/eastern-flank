extends TestCase
## Time of the AI's turn in a vehicle-level contact battle of about 60 units per side (TASK-292;
## listed in tests/timing_tests.txt). Prints the shares of its three steps.

const BUDGET_MS := 2000.0
## Player turns measured: the approach and the first two rounds of fire, when most units are left.
const TURNS := 5


## Measures the steps of AiPlayer from outside, so the AI itself reads no clock.
class TimedAi:
	extends AiPlayer
	## Microseconds of the platoons' goals, the units' places (moving there included) and the targets
	## (firing included).
	var spent: Array[int] = [0, 0, 0]
	var _mark := 0

	func _plan_platoons(state: GameState, goals: Array[Vector2]) -> void:
		var started := Time.get_ticks_usec()
		super(state, goals)
		_mark = Time.get_ticks_usec()
		spent[0] += _mark - started

	func _move(sim: GameSimulation, unit: Unit, goals: Array[Vector2]) -> bool:
		var started := Time.get_ticks_usec()
		spent[2] += started - _mark
		var acted := super(sim, unit, goals)
		_mark = Time.get_ticks_usec()
		spent[1] += _mark - started
		return acted


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


## The slowest turn of the quicker of two runs of the same battle: another program that took the
## processor for a moment does not count.
func test_an_ai_turn_of_60_vehicles_takes_at_most_2_s() -> void:
	BattleSetup.vehicle_level_default = true
	var slowest := INF
	for run in 2:
		var state := Scenario.build("contact_battle", 1, FactionRegistry.DEFAULT_IDS)
		for player in 2:
			assert_true(state.units_of(player).size() >= 55, "player %d" % player)
		state.map.nav()
		state.map.prime()
		var sim := GameSimulation.new(state)
		var ai := TimedAi.new()
		var longest := 0.0
		for turn in TURNS:
			var started := Time.get_ticks_usec()
			ai.take_turn(sim)
			longest = maxf(longest, (Time.get_ticks_usec() - started) / 1000.0)
		slowest = minf(slowest, longest)
		var total := maxi(1, ai.spent[0] + ai.spent[1] + ai.spent[2])
		print(
			(
				"AI turn: slowest %.0f ms; platoons %.1f %%, places %.1f %%, targets %.1f %%"
				% [
					longest,
					100.0 * ai.spent[0] / total,
					100.0 * ai.spent[1] / total,
					100.0 * ai.spent[2] / total,
				]
			)
		)
	assert_true(slowest <= BUDGET_MS, "slowest turn %.0f ms" % slowest)
