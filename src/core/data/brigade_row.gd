class_name BrigadeRow
extends Resource
## One row of slots of a brigade (TASK-345a, GDD "Brigades"): a slot holds one detachment of this
## row or stays empty. Part of BrigadeRules.

## &"front", &"artillery"; also the row's key in saved templates (TASK-345b).
@export var id: StringName
@export var slots: int = 1
