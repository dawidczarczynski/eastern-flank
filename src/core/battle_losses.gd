class_name BattleLosses
extends RefCounted
## Strength each side lost in each turn of a battle, for the result screen (TASK-346f). A turn is
## GameState.turn: the halves of all players with one number; the unfinished last turn counts.
## Strength is what BattleResult counts (company strength of the setup, BattleResult
## .company_strengths; without a setup the units' HP), taken at the start and after every change,
## so a side's turns add up to its losses in BattleResult.from_battle by construction. Reads the
## state only. A loss is put on the turn `record` sees: it must run before the turn changes, which
## `follow` does.

var _setup: BattleSetup = null
var _strength_start: Array[int] = []
var _strength_left: Array[int] = []
## Per player: element i = strength lost in turn i + 1.
var _lost: Array[PackedInt32Array] = []


## A tracker of the battle `sim` plays, recording at every event. Call it before the first command
## (and before other listeners connect, so they read up-to-date numbers). `setup`: the one the
## state was built from, or null. The caller keeps the returned object alive.
static func follow(sim: GameSimulation, setup: BattleSetup = null) -> BattleLosses:
	var losses := BattleLosses.new()
	losses._begin(sim.state, setup)
	sim.event_emitted.connect(losses._on_event.bind(sim.state))
	return losses


## Books what was lost since the last call on `state.turn`.
func record(state: GameState) -> void:
	var now := _strengths(state)
	for player in _lost.size():
		var turns_so_far := _lost[player]
		if turns_so_far.size() < state.turn:
			turns_so_far.resize(state.turn)
		turns_so_far[state.turn - 1] += _strength_left[player] - now[player]
		_lost[player] = turns_so_far
		_strength_left[player] = now[player]


## Number of turns of the battle so far, the unfinished one included.
func turns() -> int:
	return _lost[0].size() if not _lost.is_empty() else 0


## Strength `player` lost in each turn (index 0 = turn 1), `turns()` long.
func per_turn(player: int) -> PackedInt32Array:
	return _lost[player].duplicate()


## Strength `player` lost in turn `turn` (from 1); 0 for a turn not played.
func lost(player: int, turn: int) -> int:
	return _lost[player][turn - 1] if turn >= 1 and turn <= _lost[player].size() else 0


## Strength `player` lost in all turns.
func total(player: int) -> int:
	return _strength_start[player] - _strength_left[player]


func strength_start(player: int) -> int:
	return _strength_start[player]


func strength_left(player: int) -> int:
	return _strength_left[player]


func _begin(state: GameState, setup: BattleSetup) -> void:
	_setup = setup
	if setup == null:
		_strength_start = _strengths(state)
	else:
		# The planned strength, as BattleResult.from_battle has it: a company that fielded less
		# shows the difference in the first turn.
		_strength_start.resize(state.player_count)
		_strength_start.fill(0)
		for company in setup.companies:
			_strength_start[company.player] += company.strength
	_strength_left = _strength_start.duplicate()
	_lost.resize(state.player_count)
	for player in state.player_count:
		_lost[player] = PackedInt32Array()
	record(state)


## Current strength of each player.
func _strengths(state: GameState) -> Array[int]:
	var result: Array[int] = []
	result.resize(state.player_count)
	result.fill(0)
	if _setup == null:
		for unit: Unit in state.units.values():
			result[unit.owner_id] += maxi(unit.hp, 0)
		return result
	var strengths := BattleResult.company_strengths(_setup, state)
	for i in _setup.companies.size():
		result[_setup.companies[i].player] += strengths[i]
	return result


func _on_event(_event: Dictionary, state: GameState) -> void:
	record(state)
