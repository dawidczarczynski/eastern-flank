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
## Metres between two units deployed around their company's position (TASK-208).
@export var deploy_spacing_m: int = 100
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
	if deploy_spacing_m < 1:
		return "deploy_spacing_m must be at least 1"
	if squad_weight < 1 or carrier_weight < 1 or other_weight < 1:
		return "weights must be at least 1"
	return ""
