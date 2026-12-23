class_name CasualtyPlan
extends RefCounted
## Pure numbers of the damage look of a vehicle-level battle (TASK-293, GDD "Damage states"): how
## many soldiers a squad shows at its HP, which of them fall, and which vehicles smoke. All of it
## is view-only and applies only with GameState.vehicle_level (company-level units look as before).

## Opacity of a damaged vehicle's smoke column against a wreck's column (1.0): a lighter trail.
const SMOKE_FACTOR := 0.8
## Puff size and height of a damaged vehicle's smoke column against a wreck's (a low trail of a
## few puffs, not a 70 m column).
const SMOKE_SCALE := 0.6
const SMOKE_RISE := 0.2


## Soldiers shown by a squad of `hp` against `element_hp`: the share of the full squad, rounded
## half up, at least 1 while it lives, 0 when dead (4 of 4 HP: 5, 1 of 4: 1).
static func figures(hp: int, element_hp: int, squad_size := UnitModels.SQUAD_SIZE) -> int:
	if hp <= 0 or element_hp <= 0:
		return 0
	var share := clampf(float(hp) / float(element_hp), 0.0, 1.0)
	return clampi(int(floor(share * float(squad_size) + 0.5)), 1, squad_size)


## Soldier slots that fall when a squad drops from `from_figures` to `to_figures`: the highest
## slots first, so the first rifleman and the anti-tank gunner (slots 0, 1) are the last to go.
static func fallen_slots(from_figures: int, to_figures: int) -> Array[int]:
	var slots: Array[int] = []
	for slot in range(from_figures - 1, maxi(to_figures, 0) - 1, -1):
		slots.append(slot)
	return slots


## Whether a unit of `definition` shows its losses as fewer soldiers (a squad of a vehicle-level
## battle).
static func shows_losses(definition: UnitDefinition, vehicle_level: bool) -> bool:
	return vehicle_level and definition != null and not UnitModels.is_vehicle(definition)


## Whether a vehicle of `definition` at `hp` smokes: damaged (VehicleCombat) and alive, in a
## vehicle-level battle.
static func smokes(definition: UnitDefinition, hp: int, vehicle_level: bool) -> bool:
	return (
		vehicle_level
		and hp > 0
		and UnitModels.is_vehicle(definition)
		and VehicleCombat.is_damaged_at(definition, hp)
	)
