class_name BrigadeBuilderText
extends RefCounted
## The words of the brigade builder that depend on numbers or on data (TASK-345c): Polish needs
## three forms of a counted noun.


## "ONE", "FEW" or "MANY" for `count` things in `locale`: English has ONE and MANY, Polish also
## FEW (2-4, 22-24, ... but not 12-14).
static func form(count: int, locale := TranslationServer.get_locale()) -> String:
	var n := absi(count)
	if n == 1:
		return "ONE"
	if not locale.begins_with("pl"):
		return "MANY"
	var few := n % 10 >= 2 and n % 10 <= 4 and (n % 100 < 12 or n % 100 > 14)
	return "FEW" if few else "MANY"


## The text `<key>_<form>` with `count` in its %d.
static func counted(key: String, count: int) -> String:
	return String(TranslationServer.translate("%s_%s %%d" % [key, form(count)])) % count


static func units(count: int) -> String:
	return counted("BRIGADE_UNITS", count)


static func points(count: int) -> String:
	return counted("BRIGADE_POINTS", count)


## A refusal of BrigadeBuilderModel as a sentence.
static func refusal(why: Dictionary, rules: BrigadeRules) -> String:
	match why.get("code", ""):
		"over_budget":
			return counted("BRIGADE_OVER", why["over"])
		"too_many_units":
			return _say("BRIGADE_TOO_MANY_UNITS %d") % rules.unit_limit
		"row_full":
			var row := rules.rows[why["row"]]
			return _say("BRIGADE_ROW_FULL_%s %%d" % String(row.id).to_upper()) % row.slots
		"":
			return ""
	return _say("BRIGADE_PROBLEM_VERSION")


## One broken rule (Brigade.problems) as a sentence.
static func problem(
	found: Dictionary, brigade: Brigade, rules: BrigadeRules, budget: int
) -> String:
	match found["code"]:
		"over_budget":
			return counted("BRIGADE_OVER", brigade.points(rules) - budget)
		"too_many_units":
			return _say("BRIGADE_TOO_MANY_UNITS %d") % rules.unit_limit
		"empty_brigade":
			return _say("BRIGADE_PROBLEM_EMPTY")
		"unknown_detachment":
			return _say("BRIGADE_PROBLEM_UNKNOWN")
		"wrong_faction":
			return _say("BRIGADE_PROBLEM_SIDE")
		"wrong_row":
			return _say("BRIGADE_PROBLEM_ROW")
	return _say("BRIGADE_PROBLEM_VERSION")


## The problems as distinct sentences, in the order of Brigade.problems; `empty_brigade` only when
## `with_empty` (the builder starts empty).
static func problem_lines(
	model: BrigadeBuilderModel, brigade: Brigade, with_empty := false
) -> Array[String]:
	var lines: Array[String] = []
	for found in brigade.problems(model.rules, model.budget):
		if found["code"] == "empty_brigade" and not with_empty:
			continue
		var line := problem(found, brigade, model.rules, model.budget)
		if not line in lines:
			lines.append(line)
	return lines


## The short name of a detachment ("Abrams").
static func unit_name(id: StringName) -> String:
	return UnitDrawings.short_name(id)


## The unit data a detachment is drawn and described by: the carrier of a mechanised platoon, else
## the unit itself (a detachment's id is that unit's id).
static func definition(id: StringName) -> UnitDefinition:
	var path := UnitDrawings.UNITS_DIR + id + ".tres"
	return load(path) as UnitDefinition if ResourceLoader.exists(path) else null


static func _say(key: String) -> String:
	return TranslationServer.translate(key)
