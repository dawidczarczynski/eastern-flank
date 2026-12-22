class_name ToePart
extends Resource
## One part of a company's TO&E (TASK-281, GDD "Units" → "Vehicle-level battle units"): `count`
## real units of type `unit`, each paired with one `pair_with` unit (a squad with its IFV / APC;
## &"" = unpaired). A pair is one slot: it counts once for the cap factor's unit count n, twice
## for the real total and the units on the map.

## UnitDefinition id of the part (a vehicle or a squad).
@export var unit: StringName
## Real number of `unit` in a full company (k = 1).
@export var count: int = 1
## UnitDefinition id of the carrier each unit is paired with; &"" = none.
@export var pair_with: StringName = &""


## Real units of the part: `count`, doubled for pairs.
func real_total() -> int:
	return count * (2 if pair_with != &"" else 1)
