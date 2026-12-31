class_name StaffMapStrikeAim
extends RefCounted
## Pure model of the words beside a target in the strike mode (HUD v4, TASK-346h,
## docs/design/hud_v4/hud_and_map.html "strike"): the chance to hit or why the target can not be
## struck, then target, weapon, air defence, salvo, likely damage and the price in levels.
## Reads the OperationalState only.

## Reason code -> the short words over the target ("%s" = the level it needs).
const REASONS := {
	"own_soil": "Your own soil",
	"out_of_range": "Out of range",
	"target_destroyed": "Already destroyed",
	"unknown_target": "Unknown target",
	"no_strikes_left": "No strikes left this turn",
	"out_of_stock": "None left",
}


## Facts of `target_id` for the weapon: {ok (a strike can be launched), raise (only after the
## Escalate decision), code, reason (long, for a message), title, rows [[words, value]],
## warnings [words], percent (chance of at least one hit, -1 = no strike possible)}.
static func build(
	state: OperationalState, player: int, target_id: StringName, means_id: StringName, salvo: int
) -> Dictionary:
	var view := StaffMapStrike.target_view(state, player, target_id, means_id)
	var code: String = view["reason_code"]
	var reason: String = view["reason_text"]
	var ok: bool = view["legal"] or view["conditional"]
	if ok and StrikeRules.stock(state, player, means_id) < 1:
		ok = false
		code = "out_of_stock"
		reason = StaffMapStrike.problem_text(code)
	elif ok and state.strikes_left < 1:
		ok = false
		code = "no_strikes_left"
		reason = StaffMapStrike.problem_text(code)
	var raised: bool = ok and view["conditional"]
	var means: StrikeMeansDefinition = state.strike_means.get(means_id)
	var rows: Array[Array] = [
		[_t("Target"), StaffMapStrike.target_name(state, target_id)],
		[_t("Weapon"), _t(means.display_name) if means != null else ""],
	]
	var model := {
		"ok": ok,
		"raise": raised,
		"code": code,
		"reason": reason,
		"title": _reason_title(state, player, target_id, code),
		"rows": rows,
		"warnings": [] as Array[String],
		"percent": -1,
	}
	if not ok:
		return model
	var percent := hit_percent(state, player, target_id, means_id, salvo)
	model["percent"] = percent
	model["title"] = _t("%d %% hit") % percent
	var odds := StaffMapAirDefence.odds_for_target(state, player, means_id, target_id)
	rows.append([_t("Shot down"), _odds_text(odds)])
	rows.append([_t("Salvo"), _t("%d of %d") % [salvo, StrikeRules.stock(state, player, means_id)]])
	rows.append_array(damage_rows(StrikeRules.forecast(state, player, means_id, salvo, target_id)))
	var steps := (
		StaffMapStrike.level_after(state, player, target_id, raised) - state.escalation_level
	)
	rows.append([_t("Price"), _t("Level +%d") % steps if steps > 0 else _t("No cost")])
	var warnings: Array[String] = model["warnings"]
	if raised:
		warnings.append(StaffMapStrike.raise_text(state))
	for line in StaffMapStrike.escalation_lines(state, player, target_id, raised):
		warnings.append(line["text"])
	return model


## Chance (whole percent) that at least one of `salvo` missiles hits. Also for a target that opens
## only after the Escalate decision, which StrikeRules.forecast does not answer.
static func hit_percent(
	state: OperationalState, player: int, target_id: StringName, means_id: StringName, salvo: int
) -> int:
	var target := StrikeRules.find_target(state, player, target_id)
	var means: StrikeMeansDefinition = state.strike_means.get(means_id)
	if target.is_empty() or means == null:
		return 0
	var down := StrikeRules.interception_chance(state, player, means_id, target["coord"]) / 100.0
	var hit := StrikeRules.hit_chance(state, player, means, target) / 100.0
	return StaffMapStrikeText.forecast_percent(1.0 - pow(1.0 - (1.0 - down) * hit, salvo))


## What a StrikeRules.forecast expects of the target: [[words, value]]; [] for an empty forecast.
static func damage_rows(forecast: Dictionary) -> Array[Array]:
	var rows: Array[Array] = []
	if forecast.is_empty():
		return rows
	if int(forecast["count"]) > 1:
		rows.append([_t("Likely hits"), "%.1f" % float(forecast["expected_hits"])])
	if forecast["kind"] == &"installation":
		var after := roundi(float(forecast["expected_integrity_after"]))
		rows.append([_t("Condition"), "%d → %d" % [int(forecast["integrity_before"]), after]])
	else:
		var lost := roundi(float(forecast["expected_strength_lost"]))
		rows.append([_t("Strength"), "−%d" % lost if lost > 0 else "0"])
	var destroyed := StaffMapStrikeText.forecast_percent(float(forecast["p_destroyed"]))
	if destroyed > 0:
		rows.append([_t("Destroyed"), "%d %%" % destroyed])
	return rows


static func _odds_text(odds: Dictionary) -> String:
	match odds.get("kind"):
		StaffMapAirDefence.ODDS_SOME:
			return "%d %%" % odds["percent"]
		StaffMapAirDefence.ODDS_SUPPRESSED:
			return _t("Air defence is silent")
	return _t("No air defence")


static func _reason_title(
	state: OperationalState, player: int, target_id: StringName, code: String
) -> String:
	if code == "roe_class" or code == "closed_country":
		var level := StaffMapStrike.level_needed(state, player, target_id, code)
		if level < 0:
			return _t("Closed country")
		return _t("Needs level: %s") % StaffMapEscalation.level_name(state, level)
	return _t(REASONS.get(code, code))


static func _t(key: String) -> String:
	return String(TranslationServer.translate(key))
