class_name BrigadeDetachment
extends Resource
## One detachment a brigade can buy (TASK-345a, GDD "Brigades"): a platoon of one unit type, bought
## whole into one slot of its row. Part of BrigadeRules.

## What a slot holds and a template stores.
@export var id: StringName
## Faction that can buy it.
@export var faction: StringName
## BrigadeRow id it fits.
@export var row: StringName
## Company unit (UnitDefinition id with a CompanyToe) whose platoon it is; the squad for a
## mechanised platoon.
@export var unit_type: StringName
## Vehicles, or squad + carrier pairs: the platoon size of the unit's TO&E.
@export var size: int = 1
@export var points: int = 1


## Units it fields at full strength: `size`, doubled for squad + carrier pairs.
func units() -> int:
	return CompanyExpansion.detachment_units(CompanyToe.for_company(unit_type), size)


## Strength at which it is complete: its share of the company's max_hp.
func max_strength() -> int:
	var definition := FactionRegistry.get_faction(faction).find_unit(unit_type)
	return CompanyExpansion.detachment_strength(
		CompanyToe.for_company(unit_type), definition.max_hp
	)


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if id == &"":
		return "a detachment has no id"
	if points < 1:
		return "price of '%s' must be at least 1" % id
	if size < 1:
		return "size of '%s' must be at least 1" % id
	var owner := FactionRegistry.get_faction(faction)
	if owner == null or owner.find_unit(unit_type) == null:
		return "'%s' is no unit of faction '%s'" % [unit_type, faction]
	var toe := CompanyToe.for_company(unit_type)
	if toe == null or toe.platoon_size != size:
		return "size of '%s' is not the platoon size of its TO&E" % id
	return ""
