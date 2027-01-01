class_name CommandCodec
extends RefCounted
## Rebuilds commands from their `to_dict()` form (also after a JSON round trip).
## Formats:
##   MoveUnitCommand → {"type": "move", "unit_id": 3, "target": [x_cm, y_cm]}
##   AttackCommand   → {"type": "attack", "attacker_id": 1, "target_id": 5}
##   MoveGroupCommand → {"type": "move_group", "unit_ids": [3, 4], "target": [x_cm, y_cm]}
##   AttackGroupCommand → {"type": "attack_group", "unit_ids": [3, 4], "target_id": 5}
##   FireSupportCommand → {"type": "fire_support", "player": 0, "target_id": 5}
##   DigInCommand    → {"type": "order_dig_in", "unit_id": 3}
##   SmokeCommand    → {"type": "order_smoke", "unit_id": 3, "target": [x_cm, y_cm]}
##   BlindFireCommand → {"type": "order_blind_fire", "unit_id": 3, "target": [x_cm, y_cm]}
##   AmbushCommand   → {"type": "order_ambush", "unit_id": 3}
##   ScootCommand    → {"type": "order_scoot", "unit_id": 3, "target": [x_cm, y_cm]}
##   BeginDeploymentCommand → {"type": "deploy_begin", "players": [0]}, placing by hand also
##                            "by_hand": true (left out when off)
##   DeployUnitCommand → {"type": "deploy_unit", "unit_id": 3, "position": [x_cm, y_cm],
##                        "facing": <milliradians>}
##   DeployPlatoonCommand → {"type": "deploy_platoon", "platoon": "<id>", "position": [x_cm, y_cm],
##                           "facing": <milliradians>}
##   ResetDeploymentCommand → {"type": "deploy_reset"}
##   PlaceRemainingCommand → {"type": "deploy_rest"}
##   EndDeploymentCommand → {"type": "deploy_end"}
##   EndTurnCommand  → {"type": "end_turn"}
## A target is a point in whole centimetres (TacticalSpace.to_cm).
## Validation is strict: unknown "type", missing fields or non-numeric values give null.
## Numbers may be ints or integral floats (JSON parses every number as a float); anything else
## (bools, strings, 1.5, INF, NAN, values beyond +-2^53) is rejected. Extra keys are ignored.

## Largest magnitude a double holds exactly as an integer.
const _MAX_EXACT_INT := 9007199254740992.0


static func from_dict(d: Dictionary) -> Command:
	var type: Variant = d.get("type")
	if not (type is String or type is StringName):
		return null
	match String(type):
		"move":
			return _move(d)
		"attack":
			return _attack(d)
		"move_group", "attack_group":
			return _group(d, String(type) == "move_group")
		"fire_support":
			return _fire_support(d)
		"order_dig_in":
			return _dig_in(d)
		"order_ambush":
			return _ambush(d)
		"order_scoot":
			return _scoot(d)
		"order_smoke":
			return _targeted_order(d, true)
		"order_blind_fire":
			return _targeted_order(d, false)
		"end_turn":
			return EndTurnCommand.new()
	return _deployment(String(type), d)


static func _deployment(type: String, d: Dictionary) -> Command:
	match type:
		"deploy_begin":
			return _deploy_begin(d)
		"deploy_unit":
			return _deploy_unit(d)
		"deploy_platoon":
			return _deploy_platoon(d)
		"deploy_reset":
			return ResetDeploymentCommand.new()
		"deploy_rest":
			return PlaceRemainingCommand.new()
		"deploy_end":
			return EndDeploymentCommand.new()
	return null


static func _deploy_begin(d: Dictionary) -> Command:
	var list: Variant = d.get("players")
	if not list is Array:
		return null
	var players: Array[int] = []
	for entry: Variant in list:
		var player: Variant = to_int_or_null(entry)
		if player == null:
			return null
		players.append(player)
	var by_hand: Variant = d.get("by_hand", false)
	if not by_hand is bool:
		return null
	return BeginDeploymentCommand.new(players, by_hand)


static func _deploy_unit(d: Dictionary) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	var position: Variant = TacticalSpace.from_cm_or_null(d.get("position"))
	var facing: Variant = to_int_or_null(d.get("facing"))
	if unit_id == null or position == null or facing == null:
		return null
	return DeployUnitCommand.new(unit_id, position, (facing as int) / 1000.0)


static func _deploy_platoon(d: Dictionary) -> Command:
	var platoon: Variant = d.get("platoon")
	var position: Variant = TacticalSpace.from_cm_or_null(d.get("position"))
	var facing: Variant = to_int_or_null(d.get("facing"))
	if not platoon is String or position == null or facing == null:
		return null
	return DeployPlatoonCommand.new(platoon, position, (facing as int) / 1000.0)


static func _move(d: Dictionary) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	var target: Variant = TacticalSpace.from_cm_or_null(d.get("target"))
	if unit_id == null or target == null:
		return null
	return MoveUnitCommand.new(unit_id, target)


static func _attack(d: Dictionary) -> Command:
	var attacker_id: Variant = to_int_or_null(d.get("attacker_id"))
	var target_id: Variant = to_int_or_null(d.get("target_id"))
	if attacker_id == null or target_id == null:
		return null
	return AttackCommand.new(attacker_id, target_id)


static func _group(d: Dictionary, move: bool) -> Command:
	var list: Variant = d.get("unit_ids")
	if not list is Array:
		return null
	var ids: Array[int] = []
	for entry: Variant in list:
		var id: Variant = to_int_or_null(entry)
		if id == null:
			return null
		ids.append(id)
	if move:
		var target: Variant = TacticalSpace.from_cm_or_null(d.get("target"))
		return null if target == null else MoveGroupCommand.new(ids, target)
	var target_id: Variant = to_int_or_null(d.get("target_id"))
	return null if target_id == null else AttackGroupCommand.new(ids, target_id)


static func _fire_support(d: Dictionary) -> Command:
	var player: Variant = to_int_or_null(d.get("player"))
	var target_id: Variant = to_int_or_null(d.get("target_id"))
	if player == null or target_id == null:
		return null
	return FireSupportCommand.new(player, target_id)


static func _targeted_order(d: Dictionary, smoke: bool) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	var target: Variant = TacticalSpace.from_cm_or_null(d.get("target"))
	if unit_id == null or target == null:
		return null
	if smoke:
		return SmokeCommand.new(unit_id, target)
	return BlindFireCommand.new(unit_id, target)


static func _dig_in(d: Dictionary) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	if unit_id == null:
		return null
	return DigInCommand.new(unit_id)


static func _ambush(d: Dictionary) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	if unit_id == null:
		return null
	return AmbushCommand.new(unit_id)


static func _scoot(d: Dictionary) -> Command:
	var move := _move(d)
	if move == null:
		return null
	return ScootCommand.new((move as MoveUnitCommand).unit_id, (move as MoveUnitCommand).target)


## `value` as an int when it is an int or an integral, exactly representable float; else null.
static func to_int_or_null(value: Variant) -> Variant:
	if value is int:
		return value
	if not value is float:
		return null
	var f: float = value
	if is_nan(f) or is_inf(f) or f != floorf(f) or absf(f) > _MAX_EXACT_INT:
		return null
	return int(f)
