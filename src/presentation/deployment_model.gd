class_name DeploymentModel
extends RefCounted
## Pure model of the deployment screen (TASK-210, docs/design/hud_v3/README.md §10): what the turn
## bar, the unit counter and the tag at the cursor say. Rules come from Deployment.check. Never
## tells anything about the enemy, who stays hidden until the start.

## Deployment problem -> tag title (translation key).
const TITLES := {
	"": "CLEAR",
	"outside_area": "OUTSIDE THE AREA",
	"off_map": "OFF THE MAP",
	"blocked_ground": "BLOCKED GROUND",
	"too_close": "TOO CLOSE",
}
## Detail of a legal place: the ground and its elevation.
const _GROUND := "%s · %d m"
## Looks this far around a refused point for the ground that blocks it (metres).
const _BLOCKER_SEARCH_M := 20.0


## The units `player` places, in the order of the counter and of Tab.
static func units(state: GameState, player: int) -> Array[Unit]:
	return state.units_of(player)


## The unit after `current_id` (-1 = none yet) in units(), round again after the last; null when the
## player has none.
static func next_unit(state: GameState, player: int, current_id: int) -> Unit:
	var own := units(state, player)
	if own.is_empty():
		return null
	for i in own.size():
		if own[i].id == current_id:
			return own[(i + 1) % own.size()]
	return own[0]


## What BattleHud.set_deployment shows: {"player", "units", "picked" (index in units(), -1),
## "picked_id",
## "turn", "colour"}.
static func hud_view(state: GameState, player: int, picked_id: int) -> Dictionary:
	var own := units(state, player)
	var picked := -1
	for i in own.size():
		if own[i].id == picked_id:
			picked = i
	return {
		"player": player,
		"units": own.size(),
		"picked": picked,
		"picked_id": picked_id if picked >= 0 else -1,
		"turn": state.turn,
		"colour": UiPalette.faction_color(state, player),
	}


## The verdict on placing `unit` at metre point `point`: {"ok", "title" (key), "detail" (key, ""
## without one), "args" (for the detail; strings are keys), "position"}.
static func tag(state: GameState, unit: Unit, point: Vector2) -> Dictionary:
	var check := Deployment.check(state, unit, point)
	var problem: String = check["problem"]
	var result := {
		"ok": problem == "",
		"title": TITLES.get(problem, problem),
		"detail": "",
		"args": [],
		"position": check["position"],
	}
	match problem:
		"":
			result["detail"] = _GROUND
			result["args"] = [ground_name(state, point), metres(state, point)]
		"outside_area":
			result["detail"] = "%d m from the edge"
			result["args"] = [ceili(check["distance_m"])]
		"blocked_ground":
			result["detail"] = _blocker_name(state, point)
		"too_close":
			var other := state.get_unit(check["unit_id"])
			if other == null or other.owner_id != unit.owner_id:
				# The area keeps clear of the enemy (DeploymentArea); should that ever fail, the tag
				# must not give a hidden unit away.
				result["title"] = TITLES["blocked_ground"]
			else:
				result["detail"] = "%d m to %s, needs %d m"
				result["args"] = [
					floori(check["distance_m"]),
					other.definition.short_name,
					ceili(check["needed_m"]),
				]
	return result


## The detail line of a tag() with every word through `translate` (String -> String).
static func detail_text(model: Dictionary, translate: Callable) -> String:
	var detail: String = model["detail"]
	if detail == "":
		return ""
	var args: Array = []
	for value: Variant in model["args"]:
		args.append(translate.call(value) if value is String else value)
	if detail == _GROUND:
		args[0] = (args[0] as String).to_upper()
		return detail % args
	var text: String = translate.call(detail)
	return text % args if not args.is_empty() else text


## Terrain name (key) at `point`.
static func ground_name(state: GameState, point: Vector2) -> String:
	return Terrain.definition(state.map.terrain_at(point)).display_name


## Elevation at `point` in whole metres, as the terrain strip shows it for the tile.
static func metres(state: GameState, point: Vector2) -> int:
	return TerrainPanelModel.elevation_metres(state.map.grid(), state.map.hex_at(point))


static func _blocker_name(state: GameState, point: Vector2) -> String:
	if state.map.passable_at(point):
		if state.map.river_at(point):
			return "River"
		for i in 8:
			var near := point + Vector2.from_angle(TAU * i / 8.0) * _BLOCKER_SEARCH_M
			if state.map.in_bounds(near) and not state.map.passable_at(near):
				return ground_name(state, near)
	return ground_name(state, point)
