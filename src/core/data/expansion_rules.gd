class_name ExpansionRules
extends Resource
## Numbers of the company -> vehicles / squads expansion and of the losses back (TASK-281,
## ADR 0046, GDD "Units" → "Vehicle-level battle units"), kept in data/battle/expansion.tres;
## read by CompanyExpansion and BattleSetup.

const PATH := "res://data/battle/expansion.tres"
## One cap factor per side: k = min(1, unit_cap / the side's real total).
const K_PER_SIDE := &"per_side"
## One cap factor for both sides: k = min(1, unit_cap / the larger side's real total).
const K_PER_BATTLE := &"per_battle"

static var _default: ExpansionRules

## K_PER_SIDE (default) or K_PER_BATTLE – kept switchable until TASK-295 picks one by simulation.
@export var k_mode: StringName = K_PER_SIDE
## BattleSetup.unit_cap of scenario battles (default battle, Suwalki) and of contact battles.
@export var scenario_unit_cap: int = 32
@export var contact_unit_cap: int = 60
## The formation a platoon starts in (PlatoonFormation, TASK-291), metres: a tank wedge (each step
## to the side and back), a line of carriers with their squads behind, a column of launchers or
## guns; and the distance between the platoons of a company, side by side.
@export var wedge_side_m: int = 50
@export var wedge_back_m: int = 30
@export var line_side_m: int = 60
@export var squad_back_m: int = 20
@export var column_step_m: int = 40
@export var platoon_spacing_m: int = 200
## A place that is not free is looked for on rings this far apart, up to slot_search_m away.
@export var slot_ring_m: int = 10
@export var slot_search_m: int = 100
## Losses-back weights: a squad (class infantry), an IFV / APC (class ifv, also the command
## vehicle) and every other unit.
@export var squad_weight: int = 2
@export var carrier_weight: int = 1
@export var other_weight: int = 1


## The shipped data/battle/expansion.tres, loaded once.
static func shipped() -> ExpansionRules:
	if _default == null:
		_default = load(PATH) as ExpansionRules
	return _default


## Losses-back weight of a unit of `definition`.
func weight_of(definition: UnitDefinition) -> int:
	match definition.unit_class:
		&"infantry":
			return squad_weight
		&"ifv":
			return carrier_weight
	return other_weight


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if k_mode != K_PER_SIDE and k_mode != K_PER_BATTLE:
		return "k_mode must be per_side or per_battle"
	if scenario_unit_cap < 1 or contact_unit_cap < 1:
		return "unit caps must be at least 1"
	for metres: int in [
		wedge_side_m, line_side_m, column_step_m, platoon_spacing_m, slot_ring_m, slot_search_m
	]:
		if metres < 1:
			return "the distances of the formations must be at least 1"
	if wedge_back_m < 0 or squad_back_m < 0:
		return "wedge_back_m and squad_back_m must not be negative"
	if squad_weight < 1 or carrier_weight < 1 or other_weight < 1:
		return "weights must be at least 1"
	return ""
