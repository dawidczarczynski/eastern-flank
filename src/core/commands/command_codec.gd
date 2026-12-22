class_name CommandCodec
extends RefCounted
## Rebuilds commands from their `to_dict()` form (also after a JSON round trip).
## Formats:
##   MoveUnitCommand → {"type": "move", "unit_id": 3, "target": [q, r]}
##   AttackCommand   → {"type": "attack", "attacker_id": 1, "target_id": 5}
##   FireSupportCommand → {"type": "fire_support", "player": 0, "target_id": 5}
##   DigInCommand    → {"type": "order_dig_in", "unit_id": 3}
##   SmokeCommand    → {"type": "order_smoke", "unit_id": 3, "target": [q, r]}
##   BlindFireCommand → {"type": "order_blind_fire", "unit_id": 3, "target": [q, r]}
##   AmbushCommand   → {"type": "order_ambush", "unit_id": 3}
##   ScootCommand    → {"type": "order_scoot", "unit_id": 3, "target": [q, r]}
##   EndTurnCommand  → {"type": "end_turn"}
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
	return null


static func _move(d: Dictionary) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	var target: Variant = d.get("target")
	if unit_id == null or not target is Array or target.size() != 2:
		return null
	var q: Variant = to_int_or_null(target[0])
	var r: Variant = to_int_or_null(target[1])
	if q == null or r == null:
		return null
	return MoveUnitCommand.new(unit_id, Vector2i(q, r))


static func _attack(d: Dictionary) -> Command:
	var attacker_id: Variant = to_int_or_null(d.get("attacker_id"))
	var target_id: Variant = to_int_or_null(d.get("target_id"))
	if attacker_id == null or target_id == null:
		return null
	return AttackCommand.new(attacker_id, target_id)


static func _fire_support(d: Dictionary) -> Command:
	var player: Variant = to_int_or_null(d.get("player"))
	var target_id: Variant = to_int_or_null(d.get("target_id"))
	if player == null or target_id == null:
		return null
	return FireSupportCommand.new(player, target_id)


static func _targeted_order(d: Dictionary, smoke: bool) -> Command:
	var unit_id: Variant = to_int_or_null(d.get("unit_id"))
	var target: Variant = d.get("target")
	if unit_id == null or not target is Array or target.size() != 2:
		return null
	var q: Variant = to_int_or_null(target[0])
	var r: Variant = to_int_or_null(target[1])
	if q == null or r == null:
		return null
	if smoke:
		return SmokeCommand.new(unit_id, Vector2i(q, r))
	return BlindFireCommand.new(unit_id, Vector2i(q, r))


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
