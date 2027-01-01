class_name SkirmishBrigadeList
extends RefCounted
## What the brigade picker of the Skirmish page lists: the saved brigades, then the ready-made
## ones, filtered by kind and name and sorted within each group. Pure: entries are those of
## SkirmishModel.

enum Filter { ALL, SAVED, READY }
enum Sort { NEWEST, NAME, POINTS }


## The entries of `choices` that `filter` and the typed `search` let through, as
## {"saved": Array[Dictionary], "ready": Array[Dictionary]}. NEWEST goes by the time the file was
## written; the ready-made ones then keep their shipped order.
static func build(
	choices: Array[Dictionary], filter: Filter, sort: Sort, search: String, rules: BrigadeRules
) -> Dictionary:
	var groups := {"saved": [] as Array[Dictionary], "ready": [] as Array[Dictionary]}
	var wanted := search.strip_edges().to_lower()
	for entry in choices:
		var saved: bool = entry["path"] != ""
		if filter == (Filter.READY if saved else Filter.SAVED):
			continue
		if wanted == "" or wanted in name_of(entry).to_lower():
			(groups["saved" if saved else "ready"] as Array[Dictionary]).append(entry)
	for group: String in groups:
		_sort(groups[group], sort, rules)
	return groups


## The name as shown: a ready-made brigade's is a translation key, a saved one's the player's own.
static func name_of(entry: Dictionary) -> String:
	if entry["path"] != "":
		return entry["name"]
	return TranslationServer.translate(entry["name"])


## Units of each detachment type of `brigade`, in the order of the rules: {detachment id: units}.
static func counts(brigade: Brigade, rules: BrigadeRules) -> Dictionary:
	var result := {}
	for detachment in rules.detachments:
		var held := 0
		for slots in brigade.rows:
			held += slots.count(detachment.id)
		if held > 0:
			result[detachment.id] = held * detachment.units()
	return result


## Equal ones keep their order.
static func _sort(entries: Array[Dictionary], sort: Sort, rules: BrigadeRules) -> void:
	var before := entries.duplicate()
	var order := range(entries.size())
	var less := func(a: int, b: int) -> bool:
		var compared := _compare(before[a], before[b], sort, rules)
		return compared < 0 if compared != 0 else a < b
	order.sort_custom(less)
	for i in order.size():
		entries[i] = before[order[i]]


## Below 0 when `a` stands before `b`.
static func _compare(a: Dictionary, b: Dictionary, sort: Sort, rules: BrigadeRules) -> int:
	match sort:
		Sort.NAME:
			return name_of(a).naturalnocasecmp_to(name_of(b))
		Sort.POINTS:
			var cost := (a["brigade"] as Brigade).points(rules)
			return (b["brigade"] as Brigade).points(rules) - cost
	if a["path"] == "" or b["path"] == "":
		return 0
	return FileAccess.get_modified_time(b["path"]) - FileAccess.get_modified_time(a["path"])
