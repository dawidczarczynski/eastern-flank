class_name MatchRunner
extends RefCounted
## Plays whole AI-vs-AI matches headless and aggregates the results (balancing tool, TASK-012).
## `max_turns` is a harness limit only; the battle's own turn limit (BattleObjectives, TASK-088)
## is a rule and ends a match as a "victory" or "draw".

## Keys of a `play` result measured on the wall clock (not deterministic): AI turns taken, total
## and slowest AI turn in microseconds (TASK-170b turn-time budget).
const TIMING_KEYS: Array[String] = ["ai_turns", "ai_usec", "ai_usec_max"]


## Plays the scenario `scenario` (Scenario.NAMES or Scenario.SIMULATION_NAMES) with an
## `AiPlayer` on every side until the battle is over or `max_turns` is exceeded. `factions` =
## faction id of player 0 and player 1. `fire_support` = fire support missions of each side
## (-1 = as the scenario sets them).
## Result keys: seed, scenario, factions, winner, turns, commands, reason (GameState.end_reason as
## a String, "" when the rules did not end the match), rejected (AI commands the rules refused),
## the TIMING_KEYS and result:
##   "victory"       – the rules ended the battle with a winner;
##   "draw"          – the rules ended it without one (e.g. the turn limit);
##   "harness_limit" – `max_turns` ran out first (turns = max_turns);
##   "error"         – unknown scenario or the AI stopped issuing turns.
static func play(
	seed_value: int,
	max_turns: int,
	factions: Array[StringName] = FactionRegistry.DEFAULT_IDS,
	scenario: String = "suwalki_battle",
	fire_support: int = -1
) -> Dictionary:
	var result := {
		"seed": seed_value,
		"scenario": scenario,
		"factions": factions.duplicate(),
		"winner": -1,
		"turns": 0,
		"result": "error",
		"reason": "",
		"commands": 0,
		"rejected": 0,
		"ai_turns": 0,
		"ai_usec": 0,
		"ai_usec_max": 0,
	}
	var setup := Scenario.setup_of(scenario, seed_value, factions)
	if setup == null:
		return result
	if fire_support >= 0:
		for side in setup.conditions:
			side.fire_support = fire_support
	var start := Scenario.from_setup(setup)
	if start == null:
		return result
	var sim := GameSimulation.new(start)
	var state := sim.state
	var stats := {}
	var errored := not run(sim, max_turns, stats)
	var turns := state.turn
	if errored:
		result["result"] = "error"
	elif not state.is_over():
		result["result"] = "harness_limit"
		turns = max_turns
	elif state.winner == -1:
		result["result"] = "draw"
	else:
		result["result"] = "victory"
	result["winner"] = state.winner
	result["turns"] = turns
	result["reason"] = String(state.end_reason)
	result["commands"] = sim.history.size()
	for key: String in stats:
		result[key] = stats[key]
	return result


## Lets an `AiPlayer` play every side of `sim` until the battle is over or `max_turns` is
## exceeded (also a battle started from a BattleSetup, TASK-094c). False when the AI stopped
## issuing turns (the guard fired). `stats` receives "rejected" (commands the rules refused) and
## the TIMING_KEYS.
static func run(sim: GameSimulation, max_turns: int, stats: Dictionary = {}) -> bool:
	var state := sim.state
	# A battle builds these behind its loading screen; they are not part of the first AI turn.
	state.map.nav()
	state.map.prime()
	var ai := AiPlayer.new()
	var max_iterations := max_turns * state.player_count + 1
	var iterations := 0
	var rejected: Array[int] = [0]
	var on_rejected := func(_command: Command, _reason: String) -> void: rejected[0] += 1
	sim.command_rejected.connect(on_rejected)
	var total := 0
	var slowest := 0
	var ok := true
	while not state.is_over() and state.turn <= max_turns:
		iterations += 1
		if iterations > max_iterations:
			ok = false
			break
		var started := Time.get_ticks_usec()
		ai.take_turn(sim)
		var spent := Time.get_ticks_usec() - started
		total += spent
		slowest = maxi(slowest, spent)
	sim.command_rejected.disconnect(on_rejected)
	stats["rejected"] = rejected[0]
	stats["ai_turns"] = iterations if ok else iterations - 1
	stats["ai_usec"] = total
	stats["ai_usec_max"] = slowest
	return ok


## Operational AI match (TASK-102c): lets OperationalAiTurn play every side in `ai_sides` until
## `rounds` rounds are done (state.turn > rounds), the operation has a result or the guard fires.
## A contact battle waiting between two AI sides is auto-resolved (AutoResolve,
## ResolveBattleCommand);
## a pending battle of a human side is left untouched, and then the run stops (nobody can act).
## Result: {"rejected": commands refused, "commands": executed, "battles": auto-resolved,
## "stalled": true when it stopped on a human's battle or the guard, "hash": state hash}.
static func play_operational(
	sim: OperationalSimulation, rounds: int, ai_sides: Array[int] = [0, 1]
) -> Dictionary:
	var state := sim.state
	var out := {"rejected": 0, "commands": 0, "battles": 0, "stalled": false, "hash": ""}
	var max_iterations := (rounds + 1) * 2 * 4 + 8
	var iterations := 0
	while state.result.is_empty() and state.turn <= rounds:
		iterations += 1
		if iterations > max_iterations or not ai_sides.has(state.current_player):
			out["stalled"] = true
			break
		if not state.pending_battles.is_empty():
			if not _auto_resolve_pending(sim, ai_sides):
				out["stalled"] = true
				break
			out["battles"] = int(out["battles"]) + 1
			continue
		var turn := OperationalAiTurn.play(sim, state.current_player)
		var results: Array[bool] = turn["results"]
		out["commands"] = int(out["commands"]) + results.size()
		out["rejected"] = int(out["rejected"]) + results.count(false)
	out["hash"] = state.snapshot().hash()
	return out


## Resolves the first pending battle when both its sides are AI sides; false otherwise.
static func _auto_resolve_pending(sim: OperationalSimulation, ai_sides: Array[int]) -> bool:
	var setup := sim.state.pending_battles[0]
	if not (ai_sides.has(setup.attacker) and ai_sides.has(1 - setup.attacker)):
		return false
	var result := AutoResolve.resolve(setup)
	return result != null and sim.execute(ResolveBattleCommand.new(result))


## Aggregates `play` results: per-player wins, draws by the rules, harness limits, errors and
## average match length (`avg_turns_decided` over victories only, `avg_turns_all` over every
## match – error matches count with the turn the guard fired at).
static func summarize(results: Array[Dictionary]) -> Dictionary:
	var wins: Array[int] = [0, 0]
	var draws := 0
	var harness_limits := 0
	var errors := 0
	var decided_turns := 0
	var decided := 0
	var all_turns := 0
	var longest := 0
	var rejected := 0
	var ai_turns := 0
	var ai_usec := 0
	var ai_usec_max := 0
	for r in results:
		all_turns += r["turns"] as int
		longest = maxi(longest, r["turns"] as int)
		rejected += r.get("rejected", 0) as int
		ai_turns += r.get("ai_turns", 0) as int
		ai_usec += r.get("ai_usec", 0) as int
		ai_usec_max = maxi(ai_usec_max, r.get("ai_usec_max", 0) as int)
		match r["result"]:
			"victory":
				var winner := r["winner"] as int
				while wins.size() <= winner:
					wins.append(0)
				wins[winner] += 1
				decided += 1
				decided_turns += r["turns"] as int
			"draw":
				draws += 1
			"harness_limit":
				harness_limits += 1
			_:
				errors += 1
	return {
		"matches": results.size(),
		"wins": wins,
		"draws": draws,
		"harness_limits": harness_limits,
		"errors": errors,
		"avg_turns_decided": float(decided_turns) / decided if decided > 0 else 0.0,
		"avg_turns_all": float(all_turns) / results.size() if not results.is_empty() else 0.0,
		"max_turns": longest,
		"rejected": rejected,
		"avg_ai_turn_ms": ai_usec / 1000.0 / ai_turns if ai_turns > 0 else 0.0,
		"max_ai_turn_ms": ai_usec_max / 1000.0,
	}
