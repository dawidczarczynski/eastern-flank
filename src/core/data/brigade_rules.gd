class_name BrigadeRules
extends Resource
## Rules of the brigade builder (TASK-345a, GDD "Brigades"), kept in data/brigade/rules.tres: the
## rows of slots, the point budget, the unit limit and the detachments with their prices. Read by
## Brigade.

const PATH := "res://data/brigade/rules.tres"

static var _shipped: BrigadeRules

## Default point budget of a brigade.
@export var budget: int
## Most units (vehicles + squads) of a brigade.
@export var unit_limit: int
## A ready-made brigade serves a point limit only within this many points below it.
@export var ready_window: int = 30
@export var rows: Array[BrigadeRow] = []
## Every detachment of every faction; Brigade.battle_companies fields them in this order.
@export var detachments: Array[BrigadeDetachment] = []


## The shipped data/brigade/rules.tres, loaded once.
static func shipped() -> BrigadeRules:
	if _shipped == null:
		_shipped = load(PATH) as BrigadeRules
	return _shipped


## The detachment with this id; null if there is none.
func find(id: StringName) -> BrigadeDetachment:
	for detachment in detachments:
		if detachment.id == id:
			return detachment
	return null


## The detachments `faction` can buy; a faction without any has no brigades.
func detachments_of(faction: StringName) -> Array[BrigadeDetachment]:
	var result: Array[BrigadeDetachment] = []
	for detachment in detachments:
		if detachment.faction == faction:
			result.append(detachment)
	return result


## Index in `rows` of the row with this id; -1 if there is none.
func row_index(id: StringName) -> int:
	for i in rows.size():
		if rows[i].id == id:
			return i
	return -1


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if budget < 1 or unit_limit < 1:
		return "budget and unit_limit must be at least 1"
	if rows.is_empty() or detachments.is_empty():
		return "no rows or no detachments"
	for i in rows.size():
		if rows[i] == null or rows[i].id == &"" or rows[i].slots < 1:
			return "a row needs an id and at least one slot"
		if row_index(rows[i].id) != i:
			return "row '%s' is there twice" % rows[i].id
	return _detachment_problem()


func _detachment_problem() -> String:
	for detachment in detachments:
		if detachment == null:
			return "an empty detachment"
		var found := detachment.problem()
		if found != "":
			return found
		if row_index(detachment.row) < 0:
			return "detachment '%s' has no row" % detachment.id
		if find(detachment.id) != detachment:
			return "detachment '%s' is there twice" % detachment.id
	return ""
