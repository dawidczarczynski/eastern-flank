class_name HitTable
extends Resource
## Hit chance per shot of a vehicle-level battle (TASK-282, GDD "Stat derivation rules" →
## "Single-unit rules"), kept in data/battle/hit_table.tres: percent by attack margin, index 0 =
## margin <= 0 … last index = the last margin and every margin above it.

const PATH := "res://data/battle/hit_table.tres"

static var _default: HitTable

## Percent per margin: [<= 0, 1, 2, 3, 4, >= 5].
@export var chances: PackedInt32Array = PackedInt32Array([19, 20, 40, 55, 75, 85])


## The shipped data/battle/hit_table.tres, loaded once.
static func shipped() -> HitTable:
	if _default == null:
		_default = load(PATH) as HitTable
	return _default


## Hit chance in percent at attack margin `margin` (clamped to the table).
func chance(margin: int) -> int:
	return chances[clampi(margin, 0, chances.size() - 1)]


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if chances.is_empty():
		return "the hit table is empty"
	for i in chances.size():
		if chances[i] < 0 or chances[i] > 100:
			return "hit chances must be 0 … 100"
		if i > 0 and chances[i] < chances[i - 1]:
			return "hit chances must not fall with the margin"
	return ""
