class_name GroupOrderModel
extends RefCounted
## What an order to several units would do, in words and numbers (TASK-361): the move from the plan
## of MoveGroupCommand (GroupMovePlan), the fire from AttackGroupCommand. Pure; texts are
## translated.

const MOVE_PROBLEMS := {
	"blocked_destination": "No room here", "unreachable": "Too far for this turn"
}
## Why a unit does not fire -> words with their number; any other reason reads as the order's.
const SKIPPED := {
	"already_attacked": "Already fired: %d",
	"out_of_range": "Out of range: %d",
	"too_close": "Too close: %d",
	"no_line_of_sight": "No line of sight: %d",
}


## {"ok", "title", "detail" (words, "" = none), "steps" ([{"path" (metres, empty: it
## stays), "place", "radius_m"}])} of `ids` sent by `plan`.
static func move(state: GameState, ids: Array[int], plan: GroupMovePlan) -> Dictionary:
	var result := {"ok": false, "title": "", "detail": "", "steps": [] as Array[Dictionary]}
	if GroupOrders.problem(state, ids, true) == "no_command_points":
		result["title"] = _t("No commands left")
		return result
	if plan.steps.is_empty():
		result["title"] = _t("No movement left")
		return result
	if plan.problem != "":
		result["title"] = _t(MOVE_PROBLEMS[plan.problem])
		return result
	var short := 0
	var aside := 0
	var going := 0
	for step in plan.steps:
		if not step.route.is_empty():
			going += 1
			short += 1 if step.short else 0
			aside += 1 if step.aside else 0
		(
			(result["steps"] as Array[Dictionary])
			. append(
				{
					"path": step.route.get("path", PackedVector2Array()),
					"place": step.place,
					"radius_m": state.radius_of(step.unit),
				}
			)
		)
	var parts := PackedStringArray()
	if short > 0:
		parts.append(_t("Stop on the way: %d") % short)
	if aside > 0:
		parts.append(_t("Step aside: %d") % aside)
	if going < ids.size():
		parts.append(_t("Stay: %d") % (ids.size() - going))
	if parts.is_empty():
		parts.append(_t("Same layout"))
	_add_cost(state, ids, parts)
	result["ok"] = true
	result["title"] = _t("Move here: %d") % going
	result["detail"] = ", ".join(parts)
	return result


## {"ok", "title", "detail", "shooters" (ids)} of `ids` at `target`.
static func fire(state: GameState, ids: Array[int], target: Unit) -> Dictionary:
	var problem := AttackGroupCommand.new(ids, target.id).validate(state)
	if problem == "no_command_points":
		return {"ok": false, "title": _t("No commands left"), "detail": "", "shooters": []}
	var skipped := AttackGroupCommand.skipped_units(state, ids, target)
	var shooters := ids.filter(func(id: int) -> bool: return not skipped.has(id))
	var counts := {}
	for id: int in skipped:
		counts[skipped[id]] = counts.get(skipped[id], 0) + 1
	var parts := PackedStringArray()
	for reason: String in counts:
		if SKIPPED.has(reason):
			parts.append(_t(SKIPPED[reason]) % counts[reason])
		else:
			var words := BattleOrdersModel.reason_text(reason, BattleOrdersModel.FIRE)
			parts.append("%s: %d" % [_t(words), counts[reason]])
	if shooters.is_empty():
		return {
			"ok": false,
			"title": _t("No one can fire"),
			"detail": ", ".join(parts),
			"shooters": shooters,
		}
	if parts.is_empty():
		parts.append(_t("All in range"))
	_add_cost(state, ids, parts)
	return {
		"ok": true,
		"title":
		_t("%d of %d fire, %s each") % [shooters.size(), ids.size(), _hit(state, shooters, target)],
		"detail": ", ".join(parts),
		"shooters": shooters,
	}


## "62 %", or "55–62 %" when they do not all hit alike.
static func _hit(state: GameState, shooters: Array, target: Unit) -> String:
	var low := 1.0
	var high := 0.0
	for id: int in shooters:
		var share := BattleFireModel.hit_share(
			state, BattleOrdersModel.FIRE, state.get_unit(id), target
		)
		low = minf(low, share)
		high = maxf(high, share)
	var most := BattleFireModel.percent(high)
	var least := BattleFireModel.percent(low)
	return most if least == most else "%s–%s" % [least.trim_suffix(" %"), most]


## More than one command: the units of several platoons.
static func _add_cost(state: GameState, ids: Array[int], parts: PackedStringArray) -> void:
	var cost := state.platoon_cost(ids)
	if state.is_command_limited(state.current_player) and cost > 1:
		parts.append(_t("Commands: %d") % cost)


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
