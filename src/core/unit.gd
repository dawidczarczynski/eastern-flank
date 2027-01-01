class_name Unit
extends RefCounted
## State of a single unit on the map.

var id: int
var owner_id: int
var definition: UnitDefinition
## Metres on the battle map (TacticalSpace's frame); every write is snapped to 1 cm.
var position: Vector2:
	set(value):
		position = TacticalSpace.snap(value)
## Compass bearing in radians (TacticalSpace.facing_of) the unit looks along: towards the enemy at
## the start, then the direction it last moved in.
var facing: float = 0.0
var hp: int
## Movement left this turn in navigation cost units (NavGrid.COST_PER_M per metre of cost-1 ground;
## MovementRules.point_cost of them = one movement point, see `move_points_left`).
var move_budget_left: int
## The last move was interrupted (move_interrupted) and may be continued without another command
## point; ends with the next move, any other order and the owner's next turn.
var move_interrupted: bool = false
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


func _init(p_id: int, p_owner_id: int, p_definition: UnitDefinition, p_position: Vector2) -> void:
	id = p_id
	owner_id = p_owner_id
	definition = p_definition
	position = p_position
	hp = p_definition.max_hp
	move_budget_left = MovementRules.shipped().budget_of(p_definition.move_points)


## Movement points left, fractional (the HUD shows it).
func move_points_left() -> float:
	return float(move_budget_left) / MovementRules.shipped().point_cost()


## Ends the unit's movement this turn (an attack or order was given), an interrupted move included.
func end_movement() -> void:
	move_budget_left = 0
	move_interrupted = false


func is_alive() -> bool:
	return hp > 0


## What matters to the movement of this unit and of the others (GameState.movement_copy).
func movement_copy() -> Unit:
	var copy := Unit.new(id, owner_id, definition, position)
	copy.facing = facing
	copy.hp = hp
	copy.move_budget_left = move_budget_left
	copy.platoon = platoon
	return copy
