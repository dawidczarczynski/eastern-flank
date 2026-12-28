class_name AmbushRules
extends RefCounted
## Reaction strikes of the Ambush order (TASK-081c, GDD "Unit orders"): when a unit ends a move
## (a move or a Scoot, also an interrupted one) within the order's radius_m
## (data/orders/ambush.tres) of enemy units in ambush, each of them – ascending id –
## strikes it once: a normal strike (AttackCommand.strike, one die per HP on GameState.rng), no
## counter, `unit_attacked {reaction: true}`, then its ambush is spent
## (`unit_order_cleared {reason: spent}` right after `unit_attacked`, before `unit_died` /
## `game_over`). A strike that kills the mover or ends the battle stops
## the remaining ambushers. Reactions cost no command point and leave the ambusher's
## has_attacked / activated untouched. Only the end point counts (passing by does not trigger).


## Reaction strikes on `mover` standing where it stopped; [] when no enemy ambusher is near.
static func react(state: GameState, mover: Unit) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for ambusher in _ambushers(state, mover):
		if not mover.is_alive() or state.is_over():
			break
		var strike := AttackCommand.strike(state, ambusher, mover, false, false, true)
		ambusher.ambush = false
		# unit_order_cleared {spent} follows unit_attacked directly, before unit_died / game_over.
		(
			strike
			. insert(
				1,
				{
					"type": &"unit_order_cleared",
					"unit_id": ambusher.id,
					"order": OrderRules.AMBUSH,
					"reason": &"spent",
				}
			)
		)
		events.append_array(strike)
	return events


## Living enemy ambushers within the ambush radius of `mover` that see it, ascending id.
static func _ambushers(state: GameState, mover: Unit) -> Array[Unit]:
	var radius := float(OrderRules.definition(OrderRules.AMBUSH).radius_m)
	var result: Array[Unit] = []
	for unit: Unit in state.units.values():
		if (
			unit.ambush
			and unit.is_alive()
			and unit.owner_id != mover.owner_id
			and unit.position.distance_to(mover.position) <= radius
			and state.has_line_of_sight(unit.position, mover.position)
		):
			result.append(unit)
	result.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	return result
