class_name BattleTurnLog
extends RefCounted
## What happened in the enemy's turn, in words (TASK-346d): a line per event for the corner of the
## screen and the map, and at most two lines that sum the turn up. Reads the simulation's event
## dictionaries only (the state may be further ahead); a unit the player may not know of gives
## neither its name nor its place. Pure.

const LINES := 2
## Units named in one line of the summary.
const NAMED := 3

var _state: GameState
var _knowledge: BattleKnowledge
var _names: BattleNames
var _lines: Array[Dictionary] = []
var _hit := {}  # own unit id -> hits
var _lost: Array[int] = []
var _enemy_lost := 0
var _goals: Array[int] = []


func _init(state: GameState, knowledge: BattleKnowledge, names: BattleNames) -> void:
	_state = state
	_knowledge = knowledge
	_names = names


## A new turn of the enemy: nothing happened yet.
func clear() -> void:
	_lines.clear()
	_hit.clear()
	_lost.clear()
	_goals.clear()
	_enemy_lost = 0


## Takes one event. Returns its line, {} when there is nothing the player may read: {"name" (who
## acts, "" when unknown), "nato" (their side), "words" (the rest of the
## sentence, after a space), "map_words" (the
## same beside the place), "kind" (&"attack" / &"stop" / &"goal"), "from" and "to" (unit ids, -1 =
## none or unknown), "at" (metres, null = where the units stand)}.
func add(event: Dictionary) -> Dictionary:
	var line := {}
	match event["type"]:
		&"unit_attacked":
			line = _attack(event)
		&"fire_support_used":
			line = _fire_support(event["target_id"], event["hits"], event["target_hp"])
		&"fire_support_hit":
			line = _fire_support(event["unit_id"], event["hits"], event["hp"])
		&"move_interrupted":
			line = _stop(event)
		&"objective_captured":
			line = _goal(event)
	if not line.is_empty():
		_lines.append(line)
		if _lines.size() > LINES:
			_lines.pop_front()
	return line


## The last lines, oldest first.
func lines() -> Array[Dictionary]:
	return _lines.duplicate()


## The turn in at most two lines: what was lost and hit, and what the enemy lost or took.
func summary() -> Array[Dictionary]:
	var own := PackedStringArray()
	if not _lost.is_empty():
		own.append(_t("Destroyed: %s") % _listed(_lost))
	var damaged: Array[int] = []
	for id: int in _hit:
		if not _lost.has(id):
			damaged.append(id)
	if not damaged.is_empty():
		own.append(_t("Hit: %s") % _listed(damaged))
	var rest := PackedStringArray()
	for index in _goals:
		rest.append(_t("Goal %d taken by the enemy") % (index + 1))
	if _enemy_lost > 0:
		rest.append(_t("Enemy units destroyed: %d") % _enemy_lost)
	var out: Array[Dictionary] = []
	if own.is_empty():
		own.append(_t("No unit of ours was hit"))
	out.append(_plain("%s: %s" % [_t("Enemy turn"), ". ".join(own)]))
	if not rest.is_empty():
		out.append(_plain(". ".join(rest)))
	return out


func _attack(event: Dictionary) -> Dictionary:
	var shooter := _state.get_unit(event["attacker_id"])
	var target := _state.get_unit(event["target_id"])
	if not _knowledge.knows(target):
		return {}
	var effect := _effect(target, event["damage"], event["target_hp"])
	var words := _t("fires at %s, %s") % [_names.unit_name(target), effect]
	if event.get("counter", false):
		words = _t("fires back at %s, %s") % [_names.unit_name(target), effect]
	return _strike(shooter, target, words, effect)


func _fire_support(id: int, hits: int, hp: int) -> Dictionary:
	var target := _state.get_unit(id)
	if not _knowledge.knows(target):
		return {}
	var effect := _effect(target, hits, hp)
	return _strike(null, target, "", effect)


func _strike(shooter: Unit, target: Unit, words: String, effect: String) -> Dictionary:
	var known := _knowledge.knows(shooter)
	return {
		"name": _names.unit_name(shooter) if known else "",
		"nato": known and BattleKnowledge.is_nato(_state, shooter.owner_id),
		"words": words if known else _t("%s under fire, %s") % [_names.unit_name(target), effect],
		"map_words": "%s: %s" % [_names.unit_name(target), effect],
		"kind": &"attack",
		"from": shooter.id if known else -1,
		"to": target.id,
		"at": null,
	}


## "2 hits, 5 of 10 left", "no hit" or "destroyed"; counted for the summary as well.
func _effect(target: Unit, hits: int, hp_left: int) -> String:
	var own := target.owner_id == _knowledge.viewer
	if hp_left <= 0:
		if own and not _lost.has(target.id):
			_lost.append(target.id)
		elif not own:
			_enemy_lost += 1
		return _t("destroyed")
	if hits <= 0:
		return _t("no hit")
	if own:
		_hit[target.id] = int(_hit.get(target.id, 0)) + hits
	return (
		_t("hits: %d, strength %d of %d") % [hits, hp_left, BattleKnowledge.max_hp(_state, target)]
	)


func _stop(event: Dictionary) -> Dictionary:
	var mover := _state.get_unit(event["unit_id"])
	if not _knowledge.knows(mover) or mover.owner_id == _knowledge.viewer:
		return {}
	var words := _t("stopped, in range of our fire")
	if event["reason"] == &"sight":
		words = _t("stopped, spotted by us")
		for id: int in event.get("enemy_ids", []):
			var seen := _state.get_unit(id)
			if seen != null and seen.owner_id == _knowledge.viewer:
				words = _t("stopped, spotted by %s") % _names.unit_name(seen)
				break
	return {
		"name": _names.unit_name(mover),
		"nato": BattleKnowledge.is_nato(_state, mover.owner_id),
		"words": words,
		"map_words": "%s %s" % [_names.unit_name(mover), words],
		"kind": &"stop",
		"from": mover.id,
		"to": -1,
		"at": event["at"],
	}


func _goal(event: Dictionary) -> Dictionary:
	var player: int = event["player"]
	if player == _knowledge.viewer or not _knowledge.knows_owner(player):
		return {}
	var index: int = event["index"]
	if not _goals.has(index):
		_goals.append(index)
	var nato := BattleKnowledge.is_nato(_state, player)
	var side := _t(FactionLook.name_of(_state, player))
	var words := _t("takes goal %d") % (index + 1)
	return {
		"name": side,
		"nato": nato,
		"words": words,
		"map_words": "%s %s" % [side, words],
		"kind": &"goal",
		"from": -1,
		"to": -1,
		"at": event["position"],
	}


func _listed(ids: Array[int]) -> String:
	var words := PackedStringArray()
	for id in ids.slice(0, NAMED):
		words.append(_names.unit_name(_state.get_unit(id)))
	var text := ", ".join(words)
	if ids.size() > NAMED:
		text += " " + _t("and %d more") % (ids.size() - NAMED)
	return text


static func _plain(words: String) -> Dictionary:
	return {"name": "", "nato": false, "words": words}


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
