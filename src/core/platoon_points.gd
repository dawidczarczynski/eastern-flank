class_name PlatoonPoints
extends RefCounted
## Command points per platoon (TASK-288, GDD "Command points per platoon"): the scaling of a
## setup's company-level N to a vehicle-level battle.


## `round_half_up(n * platoons / companies)` for a limited side (n > 0), at least 1; 0 (unlimited)
## stays 0, and a side without companies keeps n.
static func scaled(n: int, platoons: int, companies: int) -> int:
	if n <= 0 or companies <= 0:
		return maxi(n, 0)
	return maxi(1, (2 * n * platoons + companies) / (2 * companies))


## Scales every side's N of `setup`'s battle in `state` (platoons = distinct platoons of the side's
## living units, a unit without a platoon is its own).
static func scaled_for_state(
	state: GameState, setup: BattleSetup, points: Array[int]
) -> Array[int]:
	var result: Array[int] = []
	for player in points.size():
		var companies := 0
		for company in setup.companies:
			if company.player == player:
				companies += 1
		var ids: Array[int] = []
		for unit in state.units_of(player):
			ids.append(unit.id)
		result.append(scaled(points[player], state.platoon_cost(ids), companies))
	return result
