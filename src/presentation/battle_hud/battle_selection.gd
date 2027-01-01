class_name BattleSelection
extends RefCounted
## Who takes the player's orders (TASK-361): a whole group (BattleGroups: a platoon or a single
## unit), vehicles of one platoon picked on the map, or those of several out of a box (TASK-290).
## Also the queue of "Next" and the groups the player leaves where they are this turn. Only a matter
## of the view: the rules know none of it. Pure.

var groups: BattleGroups
## Key of the chosen group, "" = nothing.
var key := ""
var _state: GameState
var _picked: Array[int] = []  # empty = all of the group; of several groups `key` is the first
var _left := {}  # key -> the turn it was left in


func _init(state: GameState) -> void:
	_state = state
	groups = BattleGroups.new(state)


func state() -> GameState:
	return _state


func group() -> BattleGroups.Group:
	return groups.by_key(key)


## The living units that take the orders, ascending; empty when nothing is chosen.
func ids() -> Array[int]:
	if _picked.is_empty():
		return groups.living(group())
	return _picked.filter(_is_alive)


## The first of them, -1 = none.
func lead() -> int:
	var chosen := ids()
	return chosen[0] if not chosen.is_empty() else -1


## Vehicles of the platoon are picked, not all of it.
func is_picked() -> bool:
	return not _picked.is_empty()


## Units of more than one group are chosen.
func is_mixed() -> bool:
	return keys().size() > 1


## The groups the chosen units belong to, in the order of their units.
func keys() -> Array[String]:
	var found: Array[String] = []
	for id in ids():
		var of := groups.of_unit(id).key
		if not found.has(of):
			found.append(of)
	return found


## Those of them that are chosen with all their living units.
func whole_keys() -> Array[String]:
	var chosen := ids()
	return keys().filter(
		func(of: String) -> bool:
			return groups.living(groups.by_key(of)).all(
				func(id: int) -> bool: return chosen.has(id)
			)
	)


## Takes the units `p_ids` of a box, of any groups; none = nothing changes. All of one group is the
## group itself.
func gather(p_ids: Array[int]) -> void:
	var found := p_ids.filter(_is_alive)
	if found.is_empty():
		return
	found.sort()
	_picked = found.duplicate()
	var touched := keys()
	var whole := whole_keys()
	take(touched[0])
	if touched.size() > 1 or whole.is_empty():
		_picked = found
	for of in touched:
		_left.erase(of)


## Takes the whole group `p_key` ("" = nothing).
func take(p_key: String) -> void:
	var found := groups.by_key(p_key)
	key = "" if groups.living(found).is_empty() else p_key
	_picked.clear()
	_left.erase(key)


## Takes the unit alone; a single unit is a whole group.
func pick(id: int) -> void:
	var found := groups.of_unit(id)
	take(found.key if found != null else "")
	if key != "" and found.ids.size() > 1:
		_picked = [id]


## Adds the unit to the picked ones or takes it out; one of another platoon, or the first one after
## a whole platoon, is picked alone. With the last one gone the platoon is chosen again. Units of
## several platoons take one of any platoon.
func toggle(id: int) -> void:
	if is_mixed():
		var chosen := ids()
		if chosen.has(id):
			chosen.erase(id)
		else:
			chosen.append(id)
		gather(chosen)
		return
	var found := groups.of_unit(id)
	if found == null or found.key != key or _picked.is_empty():
		pick(id)
	elif _picked.has(id):
		_picked.erase(id)
	else:
		_picked.append(id)
		_picked.sort()


## One step back: from picked vehicles to their platoon, then to nothing; from several platoons to
## nothing. False when nothing was chosen.
func back() -> bool:
	if key == "":
		return false
	if _picked.is_empty() or is_mixed():
		key = ""
	_picked.clear()
	return true


## Drops the lost units.
func prune() -> void:
	var was_mixed := not _picked.is_empty() and groups.of_unit(_picked[-1]).key != key
	_picked = _picked.filter(_is_alive)
	if was_mixed and not _picked.is_empty():
		gather(_picked)
	if groups.living(group()).is_empty():
		take("")


# --- the queue ------------------------------------------------------------------------------------


## The chosen group stays where it is: out of the queue until the turn ends or it is taken again.
func leave() -> bool:
	if key == "":
		return false
	for of in keys():
		_left[of] = _state.turn
	if is_mixed():
		key = ""
	_picked.clear()
	return true


## The chosen groups got an order: they are in the queue again while they can act.
func put_back() -> void:
	for of in keys():
		_left.erase(of)


func is_left(p_key: String) -> bool:
	return _left.get(p_key, -1) == _state.turn


## The groups of `player` that can still act and are not left: first those that can fire.
func queue(player: int, readiness: BattleReadiness) -> Array[String]:
	var firing: Array[String] = []
	var others: Array[String] = []
	for found in groups.of_player(player):
		if is_left(found.key):
			continue
		if found.ids.any(readiness.can_fire):
			firing.append(found.key)
		elif found.ids.any(readiness.can_act):
			others.append(found.key)
	return firing + others


## The one "Next" takes: after the chosen one in the queue, round to its start; "" = no other.
func next(player: int, readiness: BattleReadiness) -> String:
	var waiting := queue(player, readiness)
	if waiting.is_empty():
		return ""
	var found: String = waiting[(waiting.find(key) + 1) % waiting.size()]
	return "" if found == key else found


func _is_alive(id: int) -> bool:
	var unit := _state.get_unit(id)
	return unit != null and unit.is_alive()
