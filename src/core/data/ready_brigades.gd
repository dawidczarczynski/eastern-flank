class_name ReadyBrigades
extends Resource
## The ready-made brigades (TASK-345b), shipped in data/brigades/ready.tres.

const PATH := "res://data/brigades/ready.tres"

static var _shipped: ReadyBrigades

@export var brigades: Array[ReadyBrigade] = []


## The shipped data/brigades/ready.tres, loaded once.
static func shipped() -> ReadyBrigades:
	if _shipped == null:
		_shipped = load(PATH) as ReadyBrigades
	return _shipped


## The brigade with this id; null if there is none.
func find(id: StringName) -> ReadyBrigade:
	for ready in brigades:
		if ready.id == id:
			return ready
	return null


func of_faction(faction: StringName) -> Array[ReadyBrigade]:
	var result: Array[ReadyBrigade] = []
	for ready in brigades:
		if ready.faction == faction:
			result.append(ready)
	return result


## `faction`'s brigades for the point limit `limit`: valid at it and at most
## BrigadeRules.ready_window points below, so a brigade made for one limit does not serve another.
## The AI's draw and the Enemy list of a skirmish (TASK-345d).
func of_limit(faction: StringName, limit: int, rules: BrigadeRules) -> Array[ReadyBrigade]:
	var result: Array[ReadyBrigade] = []
	for ready in of_faction(faction):
		var brigade := ready.brigade(rules)
		if (
			brigade.validate(rules, limit) == ""
			and brigade.points(rules) >= limit - rules.ready_window
		):
			result.append(ready)
	return result


## "" when every brigade has its own id and is valid at the budget of `rules`.
func problem(rules: BrigadeRules) -> String:
	for ready in brigades:
		if ready == null or ready.id == &"" or find(ready.id) != ready:
			return "a brigade without an id of its own"
		var code := ready.brigade(rules).validate(rules, rules.budget)
		if code != "":
			return "brigade '%s': %s" % [ready.id, code]
	return ""
