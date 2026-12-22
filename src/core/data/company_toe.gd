class_name CompanyToe
extends Resource
## Real TO&E of one company type (TASK-281, GDD "Units" → "Vehicle-level battle units" →
## "Expansion"), kept in data/toe/<company unit id>.tres: what an operational company of
## `company_unit` expands into when a battle starts with the vehicle-level flag
## (CompanyExpansion). Parts are expanded in order; the command unit (HQ) only exists at
## k = 1 and full strength, alone in the last platoon.

const DIR := "res://data/toe/"

static var _cache: Dictionary = {}  # StringName -> CompanyToe (null = no file)

## UnitDefinition id of the company (BattleSetup.Company.unit_type).
@export var company_unit: StringName
@export var parts: Array[ToePart] = []
## Slots per platoon (a squad + carrier pair is one slot).
@export var platoon_size: int = 3
## UnitDefinition id of the command vehicle; &"" = none.
@export var command_unit: StringName = &""


## The TO&E data/toe/<unit_id>.tres, loaded once; null when there is none.
static func find(unit_id: StringName) -> CompanyToe:
	if not _cache.has(unit_id):
		var path := DIR + String(unit_id) + ".tres"
		_cache[unit_id] = load(path) as CompanyToe if ResourceLoader.exists(path) else null
	return _cache[unit_id]


## Real units of a full company: every part (pairs twice) plus the command unit.
func real_total() -> int:
	var total := 1 if command_unit != &"" else 0
	for part in parts:
		total += part.real_total()
	return total


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if company_unit == &"":
		return "company_unit is empty"
	if parts.is_empty():
		return "no parts"
	if platoon_size < 1:
		return "platoon_size must be at least 1"
	for part in parts:
		if part == null or part.unit == &"" or part.count < 1:
			return "a part needs a unit and a count of at least 1"
	return ""
