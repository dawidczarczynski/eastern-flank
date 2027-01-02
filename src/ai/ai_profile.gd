class_name AiProfile
extends Resource
## Tuning of the operational AI (TASK-102a, GDD "Operational AI"): every number OperationalAi
## reads, and of the battle AI's choice of positions (TASK-209, AiPlayer). One level in v1
## (data/ai/default.tres); further profiles are possible later.

const DEFAULT_TIERS := {&"air_defence": 0, &"airfield": 1, &"c2": 1, &"formation": 2}
const DEFAULT_PATH := "res://data/ai/default.tres"

static var _default: AiProfile

## Score of a destination: goal weight x this, minus distance x `distance_weight`, minus the
## enemy formations near the goal x `threat_weight` x (1 - aggression).
@export var goal_weight: float = 10.0
@export var distance_weight: float = 1.0
@export var threat_weight: float = 3.0
## 0 - 1: the bolder the AI, the farther from an enemy it already moves in the advance posture
## (within ceil(1 / aggression) hexes) and the less it fears threats.
@export_range(0.0, 1.0) var aggression: float = 0.5
## Salvos' worth of stock (of one weapon) the AI never spends: stock must exceed
## `strike_reserve` x the weapon's max salvo.
@export var strike_reserve: int = 1
## A strike with an expected value (hits x damage x target weight) below this is skipped.
@export var min_strike_value: float = 10.0
## Most commands one plan holds.
@export var max_commands: int = 40
## Rings around a goal hex searched for a reachable destination when the goal hex itself is not.
@export var destination_search_radius: int = 3
## A formation target counts as "about to make contact" with an enemy this close (hexes).
@export var contact_range: int = 2
## Strike target class (installation class or &"formation") -> tier; lower tiers first.
@export var target_tiers: Dictionary = DEFAULT_TIERS.duplicate()
## Strike target class -> weight in the expected value. Classes not listed are not targeted.
@export var target_weights: Dictionary = {
	&"air_defence": 3.0, &"airfield": 2.0, &"c2": 2.0, &"formation": 5.0
}
## Political rules (TASK-102b). Escalate only while at least this many `take` goals are untaken.
@export var escalate_min_goal_gap: int = 2
## The AI stops taking *Escalate* once its net escalation steps (caused - de-escalated) reach
## this: every step costs victory points, and the enemy may stand down again and again.
@export var escalate_max_net_steps: int = 4
## Declare hostilities without a casus belli only when own present strength is at least this
## multiple of the enemy's.
@export var declare_min_strength_ratio: float = 1.5
## Whether the AI may demand neutrality of an enemy-aligned country.
@export var ultimatum_enabled: bool = true
## Outside support (TASK-121 / 122, not planned yet): the margin level + cost must leave below
## the cap.
@export var support_min_affordable_level_margin: int = 1
## At this level or higher the AI stands down when no `take` goal is untaken.
@export var stand_down_level: int = 4
## The AI never stands down while an own formation is this close to an untaken `take` goal.
@export var stand_down_goal_range: int = 2
## An order whose route raises the level to the cap is issued only at this aggression or more.
@export_range(0.0, 1.0) var cap_incident_aggression: float = 0.8

@export_group("Battle positions")
## Rings of candidate positions are laid around this many nearest enemies, each ring (one per useful
## distance) with `ring_points` points `ring_spacing_m` apart along it, the first one on the line to
## the unit.
@export var ring_targets: int = 3
@export var ring_points: int = 5
@export var ring_spacing_m: float = 250.0
## Pitch of the fixed lattice that samples the reachable ground; of its points the `cover_points`
## with the best cover (defence bonus, then woods or buildings, then height) and `open_points`
## spread over the others are candidates.
@export var sample_pitch_m: float = 200.0
@export var cover_points: int = 6
@export var open_points: int = 6
## Points on each of the two circles inside an objective, besides its centre.
@export var goal_points: int = 8
## Most positions weighed in one decision of one unit.
@export var max_candidates: int = 64
## Points of the rim of the reachable area tried when closing in on something out of reach, and for
## a Scoot.
@export var rim_points: int = 32
## Possible firing positions out of reach checked with a ray, nearest first, to close in on.
@export var approach_rays: int = 12
## Cell of the coarse map on which the way to a distant goal is measured.
@export var approach_cell_m: float = 125.0
## Hit points one point of terrain defence bonus is worth at a firing position.
@export var cover_weight: float = 0.5
## Distances to the enemy count in steps this long when positions are compared, so a unit does not
## shift for a few metres.
@export var distance_step_m: float = 250.0
## A unit does not move for less than this when it only closes in or falls back.
@export var min_gain_m: float = 25.0
## How far rocket artillery stays behind the front-most own direct-fire unit.
@export var artillery_standoff_m: float = 500.0
## How often one unit's move is planned again after an interruption in one turn.
@export var max_replans: int = 4
## Vehicle-level battles (TASK-292). A unit keeps to the target its platoon fires at unless another
## one scores better by more than this share of the better score.
@export_range(0.0, 1.0) var focus_share: float = 0.5
## A platoon with at most this share of its hit points left falls back, and a unit with at most this
## share of its own is pulled back out of the enemy's fire.
@export_range(0.0, 1.0) var fall_back_share: float = 0.3
@export_range(0.0, 1.0) var pull_back_share: float = 0.35
## How much a point of an own unit's HP lost to its own fire support counts against an enemy's
## (TASK-297).
@export var support_own_weight := 2.0


## The shipped data/ai/default.tres, loaded once.
static func shipped() -> AiProfile:
	if _default == null:
		_default = load(DEFAULT_PATH) as AiProfile
	return _default


## "" when the numbers are usable, otherwise the first problem.
func problem() -> String:
	if aggression < 0.0 or aggression > 1.0:
		return "aggression %s outside 0 .. 1" % aggression
	if strike_reserve < 0 or max_commands < 0 or destination_search_radius < 0 or contact_range < 0:
		return "strike_reserve, max_commands, destination_search_radius, contact_range must be >= 0"
	if goal_weight < 0.0 or distance_weight < 0.0 or threat_weight < 0.0 or min_strike_value < 0.0:
		return "weights and min_strike_value must be >= 0"
	var battle := _battle_problem()
	return battle if battle != "" else _political_problem()


func _battle_problem() -> String:
	var counts: Array[int] = [
		ring_targets, ring_points, cover_points, open_points, goal_points, rim_points, approach_rays
	]
	if counts.min() < 0 or max_replans < 0 or max_candidates < 1:
		return "counts of battle positions must be >= 0, max_candidates >= 1"
	if ring_spacing_m <= 0.0 or sample_pitch_m <= 0.0 or distance_step_m <= 0.0:
		return "ring_spacing_m, sample_pitch_m and distance_step_m must be > 0"
	if approach_cell_m < 8.0:
		return "approach_cell_m must be at least 8"
	if minf(cover_weight, support_own_weight) < 0.0 or minf(min_gain_m, artillery_standoff_m) < 0.0:
		return "cover_weight, support_own_weight, min_gain_m, artillery_standoff_m must be >= 0"
	var shares: Array[float] = [focus_share, fall_back_share, pull_back_share]
	if shares.min() < 0.0 or shares.max() > 1.0:
		return "focus_share, fall_back_share and pull_back_share must be 0 .. 1"
	return ""


func _political_problem() -> String:
	if escalate_min_goal_gap < 0 or support_min_affordable_level_margin < 0:
		return "escalate_min_goal_gap and support_min_affordable_level_margin must be >= 0"
	if escalate_max_net_steps < 0:
		return "escalate_max_net_steps must be >= 0"
	if stand_down_level < 0 or stand_down_goal_range < 0 or declare_min_strength_ratio < 0.0:
		return "stand_down_level, stand_down_goal_range, declare_min_strength_ratio must be >= 0"
	if cap_incident_aggression < 0.0 or cap_incident_aggression > 1.0:
		return "cap_incident_aggression outside 0 .. 1"
	return ""
