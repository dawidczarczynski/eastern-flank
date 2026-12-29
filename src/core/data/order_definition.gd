class_name OrderDefinition
extends Resource
## Numbers and class availability of one unit order (TASK-081a, GDD "Unit orders"), kept in
## data/orders/<id>.tres and read through OrderRules.

@export var id: StringName
## Unit classes (UnitDefinition.unit_class) that have this order.
@export var allowed_classes: Array[StringName] = []
## Defence added to a unit while the order lasts (Dig in).
@export var defence_bonus: int = 0
## Attack modifier of the order (Blind fire -1; Ambush +1, on counterattacks only).
@export var attack_modifier: int = 0
## Movement points of the move the order makes (Scoot 2); 0 = the order does not move the unit.
@export var move_budget: int = 0
## Range in metres of ordered fire (Blind fire, Smoke); 0 = not used.
@export var min_range_m: int = 0
@export var max_range_m: int = 0
## Per-class override: unit class -> Vector2i(min_m, max_m) (Blind fire of the MLRS: 750-1500).
@export var class_ranges_m: Dictionary = {}
## Radius in metres of the area the order affects (the Smoke screen cloud, a circle around the
## target point; TASK-207); 0 = not used.
@export var radius_m: int = 0


## {min, max} range in metres for a unit class: the class override or min_range_m / max_range_m.
func range_m_for(unit_class: StringName) -> Vector2i:
	if class_ranges_m.has(unit_class):
		return class_ranges_m[unit_class]
	return Vector2i(min_range_m, max_range_m)
