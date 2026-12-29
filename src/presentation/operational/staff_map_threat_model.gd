class_name StaffMapThreatModel
extends RefCounted
## The likely attack on an own formation as words for the HUD v4 staff map (TASK-346g): who can come
## next, when, and the formation's odds (AttackForecast). Pure; reads the OperationalState.

const GRADES := {&"good": "Good", &"even": "Even", &"poor": "Poor"}


## Changes whenever `build` could answer differently.
static func key(state: OperationalState, formation: Formation) -> Array:
	var parts := [formation.id, state.turn, state.current_player, state.escalation_level]
	if formation.order != null:
		parts.append(formation.order.destination)
	for other in state.formations:
		parts.append_array([other.coord, other.strength(), other.posture, other.readiness])
	for country in state.countries:
		parts.append(country.stance)
	return parts


## Where `formation` stands at the end of this turn: the first stop of its order, else its place.
static func place_after_turn(state: OperationalState, formation: Formation) -> Vector2i:
	if formation.order == null:
		return formation.coord
	var preview := StaffMapRoute.preview_in_posture(
		state, formation, formation.order.destination, formation.posture
	)
	var stops: Array = preview.get("stops", [])
	return stops[0] if not stops.is_empty() else formation.coord


## {enemy (id), at (hex), title, rows} for StaffMapNotes; {} when no attack is likely.
static func build(state: OperationalState, formation: Formation) -> Dictionary:
	var at := place_after_turn(state, formation)
	var enemy := AttackForecast.attacker(state, formation, at)
	if enemy == null:
		return {}
	var rows: Array = [
		[
			StaffMapForcesModel.short_name(enemy),
			StaffMapForcesModel.enemy_time_text(state, formation.owner_id)
		]
	]
	var share := AttackForecast.hold_share(state, enemy, formation, at)
	if share >= 0.0:
		var odds := AttackForecast.ratio(share)
		var grade: String = GRADES[AttackForecast.grade(share)]
		rows.append([_t("Your odds"), _t("%s, %d to %d") % [_t(grade), odds.x, odds.y]])
	return {"enemy": enemy.id, "at": at, "title": _t("Attack likely here"), "rows": rows}


static func _t(text: String) -> String:
	return TranslationServer.translate(text)
