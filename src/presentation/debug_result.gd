class_name DebugResult
extends RefCounted
## Screenshot aid (tools/screenshot.gd, SCREENSHOT_SHOTS=result:<kind>): a throwaway, already
## ended copy of a scenario's starting state with made-up losses, so the result screen can be
## rendered without playing a battle. Never fed to the simulation the game runs.

const SHOWN_TURNS := 8

## kind -> [winner (relative to player 0 = the human), GameState.end_reason]
const OUTCOMES := {
	"victory": [0, &"objective_taken"],
	"defeat": [1, &"eliminated"],
	"draw": [-1, &"turn_limit"],
}


## The starting state of `scenario_name` (or of `setup` when given, TASK-094b) ended as `kind`
## (OUTCOMES) on its last turn (the turn limit, else turn 1); null with an error for an unknown
## kind.
static func ended_state(
	scenario_name: String, seed_value: int, kind: String, setup: BattleSetup = null
) -> GameState:
	if not OUTCOMES.has(kind):
		push_error("DebugResult: unknown kind '%s' (%s)" % [kind, ", ".join(OUTCOMES.keys())])
		return null
	var state := (
		Scenario.from_setup(setup)
		if setup != null
		else Scenario.build(scenario_name, seed_value, FactionRegistry.DEFAULT_IDS)
	)
	if state == null:
		return null
	state.turn = maxi(HudModel.turn_limit_of(state), 1)
	state.finish(OUTCOMES[kind][0], OUTCOMES[kind][1])
	return state


## Made-up losses of an ended state from ended_state: in each turn some units of both sides are hit,
## the loser's (on a draw neither side's) twice as often; a side that was eliminated has nothing
## left by the last turn (at least SHOWN_TURNS, so the chart has something to show). Changes the
## units' HP and the state's turn.
static func fight(state: GameState, seed_value: int) -> BattleLosses:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var losses := BattleLosses.follow(GameSimulation.new(state))
	var last := maxi(state.turn, SHOWN_TURNS)
	var wiped := state.end_reason == &"eliminated" and state.winner >= 0
	for turn in range(1, last + 1):
		state.turn = turn
		for player in state.player_count:
			var hits := rng.randi_range(0, 3 if state.winner == 1 - player else 2)
			for i in hits:
				var units := state.units_of(player)
				if units.size() <= 2:
					break
				var unit := units[rng.randi_range(0, units.size() - 1)]
				unit.hp = maxi(unit.hp - rng.randi_range(2, 10), 0)
			if wiped and turn == last and player != state.winner:
				for unit in state.units_of(player):
					unit.hp = 0
		losses.record(state)
	return losses
