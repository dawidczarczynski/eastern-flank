class_name BattleNames
extends RefCounted
## What the units are called in the battle HUD (TASK-346d): the viewer's own ones get numbers
## ("Rosomak 2", in a platoon "Rosomak 2.3"; the platoon itself "Rosomak, 2nd platoon") that stay
## the same when others are lost; a type the side has once has none, and the enemy's units are only
## named by type. Pure.

var _state: GameState
var _viewer: int
var _counted := -1  # units in the state when the numbers were given
var _numbers := {}  # unit id -> String
var _groups := {}  # platoon -> {"type": StringName, "number": String}


func _init(state: GameState, viewer: int) -> void:
	_state = state
	_viewer = viewer


## "Rosomak 2"; "" for null.
func unit_name(unit: Unit) -> String:
	if unit == null:
		return ""
	_number()
	return _named(unit.definition.id, _numbers.get(unit.id, ""))


## The number of `unit` alone ("3" of "Rosomak 2.3"), "1" for the only one of its type.
func short_number(unit: Unit) -> String:
	_number()
	var number: String = _numbers.get(unit.id, "")
	return "1" if number == "" else number.get_slice(".", number.count("."))


## "Rosomak, 2nd platoon" for the platoon as a whole.
func platoon_name(platoon: String) -> String:
	var ordinal := platoon_ordinal(platoon)
	if ordinal == "":
		return ""
	var type := UnitDrawings.short_name(platoon_type(platoon))
	return String(TranslationServer.translate("PLATOON_OF %s %s")) % [type, ordinal]


## "2nd platoon": its place among the platoons of its type.
func platoon_ordinal(platoon: String) -> String:
	_number()
	var group: Dictionary = _groups.get(platoon, {})
	if group.is_empty():
		return ""
	return String(TranslationServer.translate("PLATOON %s")) % _ordinal(int(group["number"]))


## Its number among the platoons of its type, 0 = there is no such platoon.
func platoon_number(platoon: String) -> int:
	_number()
	return int((_groups.get(platoon, {}) as Dictionary).get("number", "0"))


## "2nd", in Polish "2.".
static func _ordinal(n: int) -> String:
	if TranslationServer.get_locale().begins_with("pl"):
		return "%d." % n
	if n % 100 >= 11 and n % 100 <= 13:
		return "%dth" % n
	return "%d%s" % [n, {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")]


## The type a platoon is drawn as: its first vehicle, else its first unit.
func platoon_type(platoon: String) -> StringName:
	_number()
	return (_groups.get(platoon, {}) as Dictionary).get("type", &"")


static func _named(type: StringName, number: String) -> String:
	var words := UnitDrawings.short_name(type)
	return words if number == "" else "%s %s" % [words, number]


func _number() -> void:
	if _counted == _state.units.size():
		return
	_counted = _state.units.size()
	_numbers.clear()
	_groups.clear()
	var platoons := {}  # platoon -> Array[Unit]
	var singles := {}  # type -> Array[Unit]
	var ids := _state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = _state.units[id]
		if unit.owner_id != _viewer:
			continue
		var lists := singles if unit.platoon == "" else platoons
		var key: Variant = unit.definition.id if unit.platoon == "" else unit.platoon
		if not lists.has(key):
			lists[key] = [] as Array[Unit]
		(lists[key] as Array[Unit]).append(unit)
	for type: StringName in singles:
		var list: Array[Unit] = singles[type]
		for i in list.size():
			_numbers[list[i].id] = "" if list.size() == 1 else str(i + 1)
	var by_type := {}  # type -> Array[String] of platoons
	for platoon: String in platoons:
		var type := type_of(platoons[platoon])
		if not by_type.has(type):
			by_type[type] = [] as Array[String]
		(by_type[type] as Array[String]).append(platoon)
	for type: StringName in by_type:
		var list: Array[String] = by_type[type]
		for i in list.size():
			_groups[list[i]] = {"type": type, "number": str(i + 1)}
			var members: Array[Unit] = platoons[list[i]]
			for m in members.size():
				_numbers[members[m].id] = "%d.%d" % [i + 1, m + 1]


## The type a group of units is drawn as: its first vehicle, else its first unit.
static func type_of(members: Array[Unit]) -> StringName:
	for unit in members:
		if unit.definition.unit_class != &"infantry":
			return unit.definition.id
	return members[0].definition.id
