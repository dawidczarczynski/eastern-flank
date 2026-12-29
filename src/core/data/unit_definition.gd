class_name UnitDefinition
extends Resource
## Static data for a unit type. Instances are kept as .tres files in data/units/.

const FIRE_DIRECT := &"direct"
const FIRE_INDIRECT := &"indirect"
## Damage-state effects (`damaged_effect`) of a vehicle-level unit at HP <= half its element HP.
const EFFECT_SHOTS_HALVED := &"shots_halved"
const EFFECT_MOVE_MINUS_1 := &"move_minus_1"

@export var id: StringName
@export var display_name: String
## Label above the unit (translation key, at most 6 characters): a short real designation
## (M1A2, T-72B3); units without one (squads) use their class abbreviation (INF).
@export var short_name: String
## Unit class id from docs/design/units/classes.json: infantry, tank, ifv, mlrs or
## sp_artillery.
@export var unit_class: StringName
## How the unit moves (catalog `mobility`): foot, wheeled or tracked.
@export var mobility: StringName = &"foot"
@export var max_hp: int = 10
## Single-unit values of the vehicle-level battle (TASK-283, GDD "Single-unit stats"); the company
## fields above stay for the operational layer. Element HP is round_half_up(0.4 x max_hp), 2 - 4.
@export var element_hp: int = 3
## Shots per attack of one unit.
@export var element_shots: int = 2
## Cost of the damaged state (HP <= half element HP): EFFECT_SHOTS_HALVED or EFFECT_MOVE_MINUS_1.
@export var damaged_effect: StringName = EFFECT_SHOTS_HALVED
## Radius in metres of the ground the unit covers (vehicle length / squad spread).
@export var footprint_radius_m: int = 6
## Radius in metres of the ground a whole company covers (company-level battles, TASK-208), well
## below 125 m so two companies can stand 250 m apart.
@export var company_footprint_radius_m: int = 60
@export var move_points: int = 3
@export var attack: int = 4
@export var defense: int = 2
## Weapon reach in real metres (TASK-131a, GDD "Stat derivation rules" → "Attack range"). Up to
## the effective range a shot has its full hit chance, falling linearly to 50 % at the maximum
## range (the farthest the unit may fire); targets closer than the minimum cannot be hit
## (0 = none).
@export var effective_range_m: int = 250
@export var max_range_m: int = 250
@export var min_range_m: int = 0
## FIRE_DIRECT (needs line of sight, LineOfSight) or FIRE_INDIRECT (ignores it).
@export var fire_mode: StringName = FIRE_DIRECT
## Sound ids (TASK-123) looked up in data/audio/sound_bank.tres by the view: the shot, the engine
## loop while the unit moves (`none` = silent) and the running-gear loop (`tracks`, `wheels`;
## `none` for infantry).
@export var fire_sound: StringName = &"rifle"
@export var engine_sound: StringName = &"none"
@export var move_sound: StringName = &"none"


## Footprint radius in metres of one battle unit: a single vehicle / squad in a vehicle-level
## battle, else a company. GameState.radius_of picks the mode.
func footprint_m(vehicle_level: bool) -> int:
	return footprint_radius_m if vehicle_level else company_footprint_radius_m


## True for indirect fire (artillery): it ignores line of sight.
func is_indirect() -> bool:
	return fire_mode == FIRE_INDIRECT
