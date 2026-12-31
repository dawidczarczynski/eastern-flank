class_name Brigade
extends RefCounted
## A player-built brigade (TASK-345a, GDD "Brigades"): a faction and rows of slots, each empty or
## holding one detachment. Pure: prices it, checks it against BrigadeRules and turns it into the
## companies of a BattleSetup. The place inside a row has no effect. `rules` = the shipped
## BrigadeRules when null.

## An empty slot.
const EMPTY := &""
## Problem codes in the order `validate` reports them.
const CODES: Array[String] = [
	"unknown_faction",
	"bad_slot_count",
	"unknown_detachment",
	"wrong_faction",
	"wrong_row",
	"empty_brigade",
	"too_many_units",
	"over_budget",
]

var faction: StringName
## Slots of each row in the order of BrigadeRules.rows; a slot holds a BrigadeDetachment id or
## EMPTY.
var rows: Array[Array] = []


## A brigade of `p_faction` with every slot of `rules` empty.
static func create(p_faction: StringName, rules: BrigadeRules = null) -> Brigade:
	var brigade := Brigade.new()
	brigade.faction = p_faction
	for row in _or_shipped(rules).rows:
		var slots: Array[StringName] = []
		slots.resize(row.slots)
		slots.fill(EMPTY)
		brigade.rows.append(slots)
	return brigade


## Price of the detachments; an unknown one costs nothing.
func points(rules: BrigadeRules = null) -> int:
	var total := 0
	for detachment in _detachments(_or_shipped(rules)):
		total += detachment.points
	return total


## Units (vehicles + squads) it fields at full strength; an unknown detachment has none.
func units(rules: BrigadeRules = null) -> int:
	var total := 0
	for detachment in _detachments(_or_shipped(rules)):
		total += detachment.units()
	return total


## "" when the brigade may fight at `budget` points, otherwise the first of `problems`' codes.
func validate(rules: BrigadeRules, budget: int) -> String:
	var found := problems(rules, budget)
	return "" if found.is_empty() else String(found[0]["code"])


## Every broken rule as {"code": String, "row": int, "slot": int}, in the order of CODES, then row,
## then slot; -1 = the whole row / brigade. Without a known faction nothing is `wrong_faction`.
func problems(rules: BrigadeRules, budget: int) -> Array[Dictionary]:
	var by_code := {}
	for code in CODES:
		by_code[code] = [] as Array[Dictionary]
	var add := func(code: String, row := -1, slot := -1) -> void:
		by_code[code].append({"code": code, "row": row, "slot": slot})
	var known_faction := not rules.detachments_of(faction).is_empty()
	if not known_faction:
		add.call("unknown_faction")
	if rows.size() != rules.rows.size():
		add.call("bad_slot_count")
	var filled := 0
	for row in rows.size():
		var row_known := row < rules.rows.size()
		if row_known and rows[row].size() != rules.rows[row].slots:
			add.call("bad_slot_count", row)
		for slot in rows[row].size():
			var id: StringName = rows[row][slot]
			if id == EMPTY:
				continue
			filled += 1
			var detachment := rules.find(id)
			if detachment == null:
				add.call("unknown_detachment", row, slot)
				continue
			if known_faction and detachment.faction != faction:
				add.call("wrong_faction", row, slot)
			if rules.row_index(detachment.row) != row:
				add.call("wrong_row", row, slot)
	if filled == 0:
		add.call("empty_brigade")
	if units(rules) > rules.unit_limit:
		add.call("too_many_units")
	if points(rules) > budget:
		add.call("over_budget")
	var result: Array[Dictionary] = []
	for code in CODES:
		result.append_array(by_code[code])
	return result


## The brigade in a battle: one BattleSetup.Company of `player` per filled slot, marked as a
## detachment, at full strength, ref `<ref_prefix>/<n>` (n from 1), in the order of
## BrigadeRules.detachments. The caller sets the positions, and the setup's `vehicle_level` and
## `unit_cap`. Call it on a valid brigade; unknown detachments are left out.
func battle_companies(
	player: int, ref_prefix: String, rules: BrigadeRules = null
) -> Array[BattleSetup.Company]:
	var result: Array[BattleSetup.Company] = []
	for detachment in _detachments(_or_shipped(rules)):
		var company := BattleSetup.Company.new()
		company.player = player
		company.unit_type = detachment.unit_type
		company.strength = detachment.max_strength()
		company.detachment = true
		company.ref = "%s/%d" % [ref_prefix, result.size() + 1]
		result.append(company)
	return result


static func _or_shipped(rules: BrigadeRules) -> BrigadeRules:
	return rules if rules != null else BrigadeRules.shipped()


## The known detachment of every filled slot, in the order of BrigadeRules.detachments.
func _detachments(rules: BrigadeRules) -> Array[BrigadeDetachment]:
	var result: Array[BrigadeDetachment] = []
	for detachment in rules.detachments:
		for slots in rows:
			for i in slots.count(detachment.id):
				result.append(detachment)
	return result
