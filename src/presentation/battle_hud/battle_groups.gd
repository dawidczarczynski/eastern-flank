class_name BattleGroups
extends RefCounted
## What the player commands as one in the battle (TASK-361): a platoon, or a single unit when the
## side has few (SINGLE_MAX) or the unit has no platoon. The ribbon's tiles, the symbols on the map
## and the selection all read them here. Lost units keep their place, so nothing changes its group
## during a battle. Pure.

## Up to this many units of a side, the lost ones counted, each is a group of its own.
const SINGLE_MAX := 10

var _state: GameState
var _counted := -1  # units in the state when the groups were made
var _groups := {}  # key -> Group
var _keys := {}  # unit id -> key


class Group:
	extends RefCounted
	var key := ""
	var owner := 0
	var platoon := ""  # "" = a single unit
	var type: StringName  # what it is drawn and sorted as
	var unit_class: StringName  # of that type
	var ids: Array[int] = []  # ascending, the lost ones too
	var full_hp := 0


func _init(state: GameState) -> void:
	_state = state


## Of unit `id`; null when there is no such unit.
func of_unit(id: int) -> Group:
	_make()
	return _groups.get(_keys.get(id, ""))


func by_key(key: String) -> Group:
	_make()
	return _groups.get(key)


## The groups of `player` as the ribbon shows them: by type in the order of the first unit of each,
## then by their first unit; also those that are lost.
func of_player(player: int) -> Array[Group]:
	_make()
	var types: Array[StringName] = []
	var found: Array[Group] = []
	for group: Group in _groups.values():
		if group.owner == player:
			found.append(group)
			if not types.has(group.type):
				types.append(group.type)
	found.sort_custom(
		func(a: Group, b: Group) -> bool:
			var type_a := types.find(a.type)
			var type_b := types.find(b.type)
			return type_a < type_b if type_a != type_b else a.ids[0] < b.ids[0]
	)
	return found


func all() -> Array[Group]:
	_make()
	var found: Array[Group] = []
	found.assign(_groups.values())
	return found


## The units of `group` still in the battle.
func living(group: Group) -> Array[int]:
	var ids: Array[int] = []
	if group != null:
		for id in group.ids:
			if _state.get_unit(id).is_alive():
				ids.append(id)
	return ids


func _make() -> void:
	if _counted == _state.units.size():
		return
	_counted = _state.units.size()
	_groups.clear()
	_keys.clear()
	var counts := {}  # player -> units
	for unit: Unit in _state.units.values():
		counts[unit.owner_id] = counts.get(unit.owner_id, 0) + 1
	var ids := _state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = _state.units[id]
		var single: bool = unit.platoon == "" or counts[unit.owner_id] <= SINGLE_MAX
		var key := "%d:%s" % [unit.owner_id, "#%d" % id if single else unit.platoon]
		if not _groups.has(key):
			var made := Group.new()
			made.key = key
			made.owner = unit.owner_id
			made.platoon = "" if single else unit.platoon
			_groups[key] = made
		(_groups[key] as Group).ids.append(id)
		_keys[id] = key
	for group: Group in _groups.values():
		var members: Array[Unit] = []
		for id in group.ids:
			members.append(_state.units[id])
			group.full_hp += BattleKnowledge.max_hp(_state, _state.units[id])
		group.type = BattleNames.type_of(members)
		for unit in members:
			if unit.definition.id == group.type:
				group.unit_class = unit.definition.unit_class
