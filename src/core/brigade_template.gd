class_name BrigadeTemplate
extends RefCounted
## A saved brigade (TASK-345b, GDD "Brigades"): a name, a faction and the slots, as JSON
## {"version": 1, "name", "faction", "rows": {"<row id>": [null or detachment id, …]}}. Loading
## refuses only a broken structure; a brigade that breaks today's rules (unknown detachment or
## faction, over budget) is kept as it is, lists its `problems` and is not `playable`. Pure;
## `rules` = the shipped BrigadeRules when null.

const VERSION := 1
const MAX_NAME := 40

var name: String
var brigade: Brigade


## A template of `p_brigade` under `p_name`, trimmed (check it with `name_problem`).
static func create(p_name: String, p_brigade: Brigade) -> BrigadeTemplate:
	var template := BrigadeTemplate.new()
	template.name = p_name.strip_edges()
	template.brigade = p_brigade
	return template


## "" for 1 to MAX_NAME characters after trimming, else "bad_name".
static func name_problem(p_name: String) -> String:
	var length := p_name.strip_edges().length()
	return "" if length >= 1 and length <= MAX_NAME else "bad_name"


## {"template": BrigadeTemplate, "error": ""}, or a null template and "corrupt" (a missing or
## wrong-typed field, wrong rows or number of slots), "unsupported_version" or "bad_name".
static func from_dict(data: Variant, rules: BrigadeRules = null) -> Dictionary:
	if rules == null:
		rules = BrigadeRules.shipped()
	if not data is Dictionary:
		return _failure("corrupt")
	var d := data as Dictionary
	var version: Variant = d.get("version")
	if not (version is int or version is float):
		return _failure("corrupt")
	if version != VERSION:
		return _failure("unsupported_version")
	var name_value: Variant = d.get("name")
	var faction_value: Variant = d.get("faction")
	var rows_value: Variant = d.get("rows")
	if not (name_value is String and faction_value is String and rows_value is Dictionary):
		return _failure("corrupt")
	var rows := rows_value as Dictionary
	if rows.size() != rules.rows.size():
		return _failure("corrupt")
	var loaded := Brigade.create(StringName(faction_value as String), rules)
	for i in rules.rows.size():
		var slots: Variant = rows.get(String(rules.rows[i].id))
		if not slots is Array or (slots as Array).size() != rules.rows[i].slots:
			return _failure("corrupt")
		for slot in rules.rows[i].slots:
			var id: Variant = (slots as Array)[slot]
			if id == null:
				continue
			# "" is not an empty slot: reading it as one would rewrite the file.
			if not id is String or (id as String).is_empty():
				return _failure("corrupt")
			loaded.rows[i][slot] = StringName(id as String)
	if name_problem(name_value as String) != "":
		return _failure("bad_name")
	return {"template": create(name_value as String, loaded), "error": ""}


func to_dict(rules: BrigadeRules = null) -> Dictionary:
	if rules == null:
		rules = BrigadeRules.shipped()
	var rows := {}
	for i in mini(rules.rows.size(), brigade.rows.size()):
		rows[String(rules.rows[i].id)] = brigade.rows[i].map(
			func(id: StringName) -> Variant: return null if id == Brigade.EMPTY else String(id)
		)
	return {"version": VERSION, "name": name, "faction": String(brigade.faction), "rows": rows}


## Brigade.problems at `budget` points (-1 = the budget of the rules).
func problems(rules: BrigadeRules = null, budget := -1) -> Array[Dictionary]:
	if rules == null:
		rules = BrigadeRules.shipped()
	return brigade.problems(rules, rules.budget if budget < 0 else budget)


## Whether it may fight at `budget` points (-1 = the budget of the rules).
func playable(rules: BrigadeRules = null, budget := -1) -> bool:
	return problems(rules, budget).is_empty()


static func _failure(error: String) -> Dictionary:
	return {"template": null, "error": error}
