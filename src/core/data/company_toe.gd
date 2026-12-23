class_name CompanyToe
extends Resource
## Real TO&E of one company type (TASK-281, GDD "Units" → "Vehicle-level battle units" →
## "Expansion"), kept in data/toe/<id>.tres: what an operational company of `company_unit`
## expands into when a battle starts with the vehicle-level flag (CompanyExpansion). The file
## named after the company unit is its default TO&E; any other file is a variant a formation may
## choose (FormationPlacement.toe, TASK-285: ru_motor_rifle_bmp_3). Parts are expanded in order;
## the command unit (HQ) only exists at k = 1 and full strength, alone in the last platoon.

const DIR := "res://data/toe/"

static var _cache: Dictionary = {}  # StringName -> CompanyToe (null = no file)

## UnitDefinition id of the company (BattleSetup.Company.unit_type).
@export var company_unit: StringName
@export var parts: Array[ToePart] = []
## Slots per platoon (a squad + carrier pair is one slot).
@export var platoon_size: int = 3
## UnitDefinition id of the command vehicle; &"" = none.
@export var command_unit: StringName = &""


## The TO&E data/toe/<toe_id>.tres (a company unit id = its default), loaded once; null when there
## is none.
static func find(toe_id: StringName) -> CompanyToe:
	if not _cache.has(toe_id):
		var path := DIR + String(toe_id) + ".tres"
		_cache[toe_id] = load(path) as CompanyToe if ResourceLoader.exists(path) else null
	return _cache[toe_id]


## The TO&E a company of `unit_type` expands by: the variant `toe_id`, or its default when that is
## &"". Null when it is unknown, invalid or made for another company unit.
static func for_company(unit_type: StringName, toe_id: StringName = &"") -> CompanyToe:
	var toe := find(unit_type if toe_id == &"" else toe_id)
	if toe == null or toe.problem() != "" or toe.company_unit != unit_type:
		return null
	return toe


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
