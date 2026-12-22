class_name Unit
extends RefCounted
## State of a single unit on the map.

var id: int
var owner_id: int
var definition: UnitDefinition
var coord: Vector2i
var hp: int
var moves_left: int
var has_attacked: bool = false
## Whether the unit has moved or attacked this turn (its owner's command point is spent, TASK-091).
## Reset at the start of the owner's turn; counterattacks do not set it.
var activated: bool = false
## Order state (TASK-081a, GDD "Unit orders"): `dug` lasts until the unit moves; `ambush`,
## `scoot_used` and `slot_order` (the order that used the action slot this turn) are cleared at
## the start of the owner's turn.
var dug: bool = false
var ambush: bool = false
var scoot_used: bool = false
var slot_order: StringName = &""
## Vehicle-level battles (TASK-281, ADR 0046): the BattleSetup company the unit expanded from
## (setup index, -1 = a company-level unit), its key (`ref`, or `s<player>c<n>` in scenario
## battles) and its platoon id (`<company key>/p<n>`); empty with the flag off.
var company_index: int = -1
var company_key := ""
var platoon := ""


func _init(p_id: int, p_owner_id: int, p_definition: UnitDefinition, p_coord: Vector2i) -> void:
	id = p_id
	owner_id = p_owner_id
	definition = p_definition
	coord = p_coord
	hp = p_definition.max_hp
	moves_left = p_definition.move_points


func is_alive() -> bool:
	return hp > 0
