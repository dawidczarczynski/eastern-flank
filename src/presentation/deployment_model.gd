class_name DeploymentModel
extends RefCounted
## Pure model of the deployment screen (TASK-210, TASK-346f, docs/design/hud_v4/screens.html): the
## order of Tab and of the unit taken next, how many are still to place and the words at the cursor.
## Rules come from Deployment.check. Never tells anything about the enemy, who stays hidden until
## the start.

## Translation keys of the words at the cursor.
const CLEAR := "%s, light area is what it sees"
const OUTSIDE := "Outside your zone"
const OFF_MAP := "Off the map"
const WATER := "Water"
const TREES := "Too many trees"
const BUILDINGS := "Buildings"
const BLOCKED := "Blocked ground"
const TOO_CLOSE := "Too close to %s"
## Looks this far around a refused point for the ground that blocks it (metres).
const _BLOCKER_SEARCH_M := 20.0


## The units `player` places, in the order of the ribbon and of Tab.
static func units(state: GameState, player: int) -> Array[Unit]:
	return state.units_of(player)


## The unit Tab takes after `current_id` (-1 = none yet): the next one still to place, round again
## after the last; with all placed simply the next one. Null when the player has none.
static func next_unit(state: GameState, player: int, current_id: int) -> Unit:
	var own := units(state, player)
	if own.is_empty():
		return null
	var at := -1
	for i in own.size():
		if own[i].id == current_id:
			at = i
	for step in range(1, own.size() + 1):
		var unit := own[(at + step) % own.size()]
		if not state.is_placed(unit.id):
			return unit
	return own[(at + 1) % own.size()]


## The unit still to place that is taken by itself after `current_id` was put down; null when all
## are placed.
static func next_unplaced(state: GameState, player: int, current_id: int) -> Unit:
	var next := next_unit(state, player, current_id)
	return next if next != null and not state.is_placed(next.id) else null


## What BattleHud.set_deployment shows: {"player", "units", "left" (still to place), "picked_id"
## (-1 = none), "turn"}.
static func hud_view(state: GameState, player: int, picked_id: int) -> Dictionary:
	var own := units(state, player)
	var known := own.any(func(u: Unit) -> bool: return u.id == picked_id)
	return {
		"player": player,
		"units": own.size(),
		"left": state.unplaced_units(player).size(),
		"picked_id": picked_id if known else -1,
		"turn": state.turn,
	}


## The verdict on placing `unit` at metre point `point`: {"ok", "key" (translation key), "args"
## (for the key; strings are translation keys or unit names), "position"}.
static func tag(state: GameState, unit: Unit, point: Vector2) -> Dictionary:
	var check := Deployment.check(state, unit, point)
	var result := {
		"ok": check["problem"] == "", "key": "", "args": [], "position": check["position"]
	}
	match check["problem"]:
		"":
			if _looks_out(unit.definition):
				result["key"] = CLEAR
				result["args"] = [ground_name(state, point)]
			else:
				result["key"] = ground_name(state, point)
		"outside_area":
			result["key"] = OUTSIDE
		"off_map":
			result["key"] = OFF_MAP
		"blocked_ground":
			result["key"] = _blocker(state, point)
		"water":
			result["key"] = WATER
		"trees":
			result["key"] = TREES
		"buildings":
			result["key"] = BUILDINGS
		"too_close":
			var other := state.get_unit(check["unit_id"])
			if other == null or other.owner_id != unit.owner_id:
				# The area keeps clear of the enemy (DeploymentArea); should that ever fail, the
				# words must not give a hidden unit away.
				result["key"] = BLOCKED
			else:
				result["key"] = TOO_CLOSE
				result["args"] = ["UNIT_SHORT_" + String(other.definition.id).to_upper()]
	return result


## The words of a tag() with every part through `translate` (String -> String).
static func words(model: Dictionary, translate: Callable) -> String:
	var args: Array = []
	for value: Variant in model["args"]:
		args.append(translate.call(value))
	var text: String = translate.call(model["key"])
	return text % args if not args.is_empty() else text


## Terrain name (key) at `point`.
static func ground_name(state: GameState, point: Vector2) -> String:
	return Terrain.definition(state.map.terrain_at(point)).display_name


## Whether the light area under its ghost shows what the unit sees: a direct-fire weapon.
static func _looks_out(definition: UnitDefinition) -> bool:
	return RangeOverlayModel.shown(definition) and not definition.is_indirect()


static func _blocker(state: GameState, point: Vector2) -> String:
	var at := point
	if state.map.passable_at(point):
		if state.map.river_at(point):
			return WATER
		for i in 8:
			var near := point + Vector2.from_angle(TAU * i / 8.0) * _BLOCKER_SEARCH_M
			if state.map.in_bounds(near) and not state.map.passable_at(near):
				at = near
				break
	match state.map.terrain_at(at):
		Terrain.Type.WATER:
			return WATER
		Terrain.Type.FOREST:
			return TREES
	return BLOCKED
