class_name ReadyBrigade
extends Resource
## One ready-made brigade (TASK-345b, GDD "Brigades"): how many of each detachment it holds, for
## the AI and as a starting point. Part of ReadyBrigades.

@export var id: StringName
## Name shown to the player.
@export var display_name: String
@export var faction: StringName
## BrigadeDetachment id -> how many.
@export var counts: Dictionary[StringName, int] = {}


## A new Brigade, the slots of each row filled in the order of BrigadeRules.detachments. Nothing is
## left out: one too many for its row or an unknown detachment shows in Brigade.problems.
func brigade(rules: BrigadeRules = null) -> Brigade:
	if rules == null:
		rules = BrigadeRules.shipped()
	var result := Brigade.create(faction, rules)
	var ids: Array[StringName] = []
	for detachment in rules.detachments:
		if counts.has(detachment.id):
			ids.append(detachment.id)
	for key: StringName in counts:
		if not ids.has(key):
			ids.append(key)
	for key in ids:
		var bought := rules.find(key)
		var row := rules.row_index(bought.row) if bought != null else 0
		for i in counts[key]:
			var slot := result.rows[row].find(Brigade.EMPTY)
			if slot < 0:
				result.rows[row].append(key)
			else:
				result.rows[row][slot] = key
	return result
