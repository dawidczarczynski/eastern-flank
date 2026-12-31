class_name VictoryCondition
extends Resource
## One way a battle can be won (BattleObjectives.conditions, TASK-088); BattleRules checks them.
##   ELIMINATE     – no other player has living units → immediate win (checked after a death).
##   TAKE_HEXES    – a living own unit and no enemy inside the circle of every objective in `points`
##                   at the end of an own turn → immediate win.
##   HOLD_HEXES    – owns every objective in `points` (GameState.objective_owners) when the turn
##                   limit ends the battle → win (draw when several or no players qualify).
##   HOLD_MOST     – when the turn limit ends the battle, owns strictly more of the objectives in
##                   `points` than every other player → win (draw on a tie).
##   DESTROY_SHARE – the enemies have lost >= `share_percent` % of their starting total HP →
##                   immediate win (checked after every strike, incl. counters).
## JSON form (`to_dict`): {"kind": "eliminate" | "take_hexes" | "hold_hexes" | "destroy_share" |
## "hold_most",
## "player": int, "points": [[x_cm, y_cm], ...], "share_percent": int}; all keys required.

enum Kind { ELIMINATE, TAKE_HEXES, HOLD_HEXES, DESTROY_SHARE, HOLD_MOST }

## JSON names of the kinds, indexed by Kind.
const KIND_NAMES: Array[String] = [
	"eliminate", "take_hexes", "hold_hexes", "destroy_share", "hold_most"
]

@export var kind: Kind = Kind.ELIMINATE
## The player the condition is for; -1 = every player.
@export var player: int = -1
## TAKE_HEXES / HOLD_HEXES / HOLD_MOST: the objectives (each one of BattleObjectives.points).
@export var points: Array[Vector2] = []
## DESTROY_SHARE: 1 … 100.
@export var share_percent: int = 0


static func make(
	p_kind: Kind, p_player: int, p_points: Array[Vector2] = [], p_share_percent: int = 0
) -> VictoryCondition:
	var condition := VictoryCondition.new()
	condition.kind = p_kind
	condition.player = p_player
	condition.points = p_points.duplicate()
	condition.share_percent = p_share_percent
	return condition


func applies_to(player_id: int) -> bool:
	return player == -1 or player == player_id


func uses_points() -> bool:
	return kind != Kind.ELIMINATE and kind != Kind.DESTROY_SHARE


func to_dict() -> Dictionary:
	var point_list: Array = []
	for p in points:
		point_list.append(TacticalSpace.to_cm(p))
	return {
		"kind": KIND_NAMES[kind],
		"player": player,
		"points": point_list,
		"share_percent": share_percent,
	}


## null when a key is missing or has the wrong type, or the kind is unknown. Consistency with the
## objectives is checked by BattleObjectives.problem().
static func from_dict(d: Variant) -> VictoryCondition:
	if not d is Dictionary:
		return null
	var kind_value: Variant = d.get("kind")
	var player_value: Variant = CommandCodec.to_int_or_null(d.get("player"))
	var share_value: Variant = CommandCodec.to_int_or_null(d.get("share_percent"))
	var point_list: Variant = d.get("points")
	if not kind_value is String or not KIND_NAMES.has(kind_value):
		return null
	if player_value == null or share_value == null or not point_list is Array:
		return null
	var condition := VictoryCondition.new()
	condition.kind = KIND_NAMES.find(kind_value) as Kind
	condition.player = player_value
	condition.share_percent = share_value
	for entry: Variant in point_list:
		var p: Variant = TacticalSpace.from_cm_or_null(entry)
		if p == null:
			return null
		condition.points.append(p)
	return condition
