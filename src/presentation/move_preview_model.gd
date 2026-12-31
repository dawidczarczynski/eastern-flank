class_name MovePreviewModel
extends RefCounted
## Pure model of the move preview (TASK-210, 346e): what a click at a point would do to the selected
## unit – its track and cost in metres of open ground, or in words why not. Rules come from Movement
## and GameState; the preview is ok exactly when MoveUnitCommand.validate (with `scoot`:
## ScootCommand.validate) accepts the order on the owner's turn.

## Refusal code -> player text (translation key). The codes are Movement.refusal's and
## `no_command_points` of the command. `own_place` has none: there is nothing to show.
const TEXTS := {
	&"off_map": "Off the map",
	&"water": "Water, no way across",
	&"blocked_ground": "No way through",
	&"too_close": "Too close to another unit",
	&"no_movement": "No movement left",
	&"out_of_reach": "Too far for this turn",
	&"no_command_points": "No commands left",
}
## Land cover -> its word (translation key); anything else is open field.
const GROUNDS := {
	LandCover.Kind.FOREST: "Forest",
	LandCover.Kind.URBAN: "Buildings",
	LandCover.Kind.MARSH: "Marsh",
}
## Corner of the drawn track: rounded over at most this far before and after it (metres). The unit
## drives the corner itself; a longer curve would show ground it does not touch.
const CORNER_M := 20.0
const _CORNER_STEPS := 4
## Longest straight piece of the drawn track (metres), so it follows the ground.
const TRACK_STEP_M := 15.0


## {"ok", "reason" (code, &"" when ok), "text" (key, "" when nothing is to be said), "target"
## (snapped; when ok, where the unit really ends), "path" (metres, from the unit), "cost_m" and
## "left_m" (metres of open ground, as the ribbon counts them)}. `scoot` = the move of a Scoot,
## which has a budget of its own.
static func build(state: GameState, unit: Unit, point: Vector2, scoot := false) -> Dictionary:
	var target := TacticalSpace.snap(point)
	var budget := ScootCommand.budget() if scoot else unit.move_budget_left
	var result := {
		"ok": false,
		"reason": &"",
		"text": "",
		"target": target,
		"path": PackedVector2Array(),
		"cost_m": 0,
		"left_m": metres(budget),
	}
	if not scoot and not state.can_move(unit):
		result["reason"] = &"no_command_points"
	else:
		var found := Movement.route(state, unit, target, budget)
		if found["problem"] == "":
			result["ok"] = true
			result["path"] = found["path"]
			# Beside an obstacle the unit ends at the free point next to it (TASK-291).
			result["target"] = result["path"][-1]
			result["cost_m"] = metres(found["cost"])
			return result
		result["reason"] = Movement.refusal(state, unit, target, budget)
	result["text"] = TEXTS.get(result["reason"], "")
	return result


## Cost units of the movement rules in metres of open ground.
static func metres(cost: int) -> int:
	return roundi(float(cost) / NavGrid.COST_PER_M)


## The ground at metre point `p` in words, with the cover the rules give there: "Open field",
## "Forest, cover +1". Translated.
static func ground_text(map: TacticalMap, p: Vector2) -> String:
	var kind := LandCover.PARENT[map.cover_at(p)]
	var words := "Road" if map.road_at(p) else String(GROUNDS.get(kind, "Open field"))
	var text := String(TranslationServer.translate(words))
	var bonus := map.defense_bonus_at(p)
	if bonus > 0:
		text += ", " + TranslationServer.translate("cover +%d") % bonus
	return text


## Movement points as the HUD writes them: one decimal, none for a whole number.
static func points_text(points: float) -> String:
	var rounded := snappedf(points, 0.1)
	if is_equal_approx(rounded, roundf(rounded)):
		return str(roundi(rounded))
	return "%.1f" % rounded


## The line to draw for `path`: its corners rounded (CORNER_M) and no piece longer than
## TRACK_STEP_M. Starts and ends where the path does.
static func track(path: PackedVector2Array) -> PackedVector2Array:
	if path.size() < 2:
		return path
	var round_line := PackedVector2Array([path[0]])
	for i in range(1, path.size() - 1):
		var before := path[i - 1] - path[i]
		var after := path[i + 1] - path[i]
		var reach := minf(CORNER_M, minf(before.length(), after.length()) / 2.0)
		var from := path[i] + before.normalized() * reach
		var to := path[i] + after.normalized() * reach
		for k in _CORNER_STEPS + 1:
			var t := float(k) / _CORNER_STEPS
			round_line.append(from.lerp(path[i], t).lerp(path[i].lerp(to, t), t))
	round_line.append(path[path.size() - 1])
	var line := PackedVector2Array([path[0]])
	for i in range(1, round_line.size()):
		var length := round_line[i - 1].distance_to(round_line[i])
		if length < 0.01:
			continue
		var pieces := ceili(length / TRACK_STEP_M)
		for k in range(1, pieces + 1):
			line.append(round_line[i - 1].lerp(round_line[i], float(k) / pieces))
	return line
