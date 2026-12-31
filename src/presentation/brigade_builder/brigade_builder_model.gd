# gdlint: disable=max-public-methods
class_name BrigadeBuilderModel
extends RefCounted
## Pure view model of the brigade builder (TASK-345c, docs/design/hud_v4/brigade-builder.html):
## the brigade on the screen, its name, the file it is saved in, the undo steps and what a drop
## would do. Every rule comes from Brigade and BrigadeRules (TASK-345a); saving goes through
## BrigadeStore (TASK-345b). A slot is Vector2i(row, slot); NOWHERE = no slot.

const UNDO_STEPS := 50
const NOWHERE := Vector2i(-1, -1)

var rules: BrigadeRules
var faction: StringName
var budget: int
var store_dir: String
var brigade: Brigade
## As typed; BrigadeTemplate trims it.
var name := ""
## The detachment the right side shows.
var selected: StringName

## Undo steps: {"rows", "name", "doc"}.
var _undo: Array[Dictionary] = []
## One document per brigade started or loaded, so undo returns to the right file: its path, ""
## while it has never been saved.
var _paths: Array[String] = [""]
## What each document held when it was started, loaded or last saved: {"rows", "name"}.
var _clean: Array[Dictionary] = []
var _doc := 0


## `p_budget` < 0 = the budget of the rules.
func _init(
	p_faction: StringName,
	p_budget := -1,
	p_store_dir := BrigadeStore.DIR,
	p_rules: BrigadeRules = null
) -> void:
	rules = p_rules if p_rules != null else BrigadeRules.shipped()
	faction = p_faction
	budget = rules.budget if p_budget < 0 else p_budget
	store_dir = p_store_dir
	brigade = Brigade.create(faction, rules)
	_clean.append(_now())
	var own := detachments()
	if not own.is_empty():
		selected = own[0].id


## A brigade that can be edited without touching `source`.
static func copy(source: Brigade) -> Brigade:
	var result := Brigade.new()
	result.faction = source.faction
	for slots: Array in source.rows:
		result.rows.append(slots.duplicate())
	return result


# --- what there is ------------------------------------------------------------------------------


## What the faction can buy, in the order of the rules.
func detachments() -> Array[BrigadeDetachment]:
	return rules.detachments_of(faction)


## The ready-made brigades of the faction for this budget.
func ready_brigades() -> Array[ReadyBrigade]:
	return ReadyBrigades.shipped().of_limit(faction, budget, rules)


func points() -> int:
	return brigade.points(rules)


func units() -> int:
	return brigade.units(rules)


func id_at(at: Vector2i) -> StringName:
	if at.x < 0 or at.x >= brigade.rows.size() or at.y < 0 or at.y >= brigade.rows[at.x].size():
		return Brigade.EMPTY
	return brigade.rows[at.x][at.y]


## Row of the rules the detachment belongs in; -1 for an unknown one.
func row_of(id: StringName) -> int:
	var detachment := rules.find(id)
	return rules.row_index(detachment.row) if detachment != null else -1


## Filled slots of a row.
func filled(row: int) -> int:
	return brigade.rows[row].size() - brigade.rows[row].count(Brigade.EMPTY)


## The first empty slot of a row; NOWHERE when it is full.
func first_free(row: int) -> Vector2i:
	if row < 0 or row >= brigade.rows.size():
		return NOWHERE
	var slot: int = brigade.rows[row].find(Brigade.EMPTY)
	return Vector2i(row, slot) if slot >= 0 else NOWHERE


func problems() -> Array[Dictionary]:
	return brigade.problems(rules, budget)


func can_fight() -> bool:
	return problems().is_empty()


## Why `id` may not come in while `out` leaves its slot: {} when it may, else {"code":
## "over_budget", "over": points too many} or {"code": "too_many_units", "over": units too many}.
## A change that takes nothing further over a limit is allowed, so a broken brigade can be fixed.
func refusal(id: StringName, out: StringName = Brigade.EMPTY) -> Dictionary:
	var coming := rules.find(id)
	if coming == null:
		return {"code": "unknown_detachment", "over": 0}
	var going := rules.find(out)
	var new_points := points() + coming.points - (going.points if going != null else 0)
	if new_points > budget and new_points > points():
		return {"code": "over_budget", "over": new_points - budget}
	var new_units := units() + coming.units() - (going.units() if going != null else 0)
	if new_units > rules.unit_limit and new_units > units():
		return {"code": "too_many_units", "over": new_units - rules.unit_limit}
	return {}


## Whether a click would add it: a free slot in its row and within the limits.
func fits(id: StringName) -> bool:
	return first_free(row_of(id)) != NOWHERE and refusal(id).is_empty()


## Whether the brigade holds exactly the detachments of this ready-made one.
func matches(ready: ReadyBrigade) -> bool:
	var counts := {}
	for slots in brigade.rows:
		for id: StringName in slots:
			if id != Brigade.EMPTY:
				counts[id] = counts.get(id, 0) + 1
	if counts.size() != ready.counts.size():
		return false
	for id: StringName in counts:
		if ready.counts.get(id, 0) != counts[id]:
			return false
	return true


# --- changes ------------------------------------------------------------------------------------


## Puts `id` into the slot `at` of its own row (replacing what is there), or into the first free
## slot of that row. {} when done, else why not (`refusal`, or {"code": "row_full", "row": n}).
func add(id: StringName, at := NOWHERE) -> Dictionary:
	var row := row_of(id)
	if row < 0:
		return {"code": "unknown_detachment", "over": 0}
	var target := at if at.x == row else first_free(row)
	if target == NOWHERE:
		return {"code": "row_full", "row": row, "over": 0}
	var out := id_at(target)
	var why := refusal(id, out)
	if not why.is_empty():
		return why
	selected = id
	if out != id:
		_keep()
		brigade.rows[target.x][target.y] = id
	return {}


func remove(at: Vector2i) -> bool:
	if id_at(at) == Brigade.EMPTY:
		return false
	_keep()
	brigade.rows[at.x][at.y] = Brigade.EMPTY
	return true


## What letting go of `id` would do. `from` = the slot it is dragged out of (NOWHERE = from the
## list), `over` = the slot under the pointer, `in_slots` = the pointer is over the rows of slots.
## {"action": &"add" / &"replace" / &"move" / &"swap" / &"remove" / &"refused" / &"none",
## "target": Vector2i, "replaced": StringName, "delta": points, "refusal": Dictionary}.
func preview(id: StringName, from: Vector2i, over: Vector2i, in_slots: bool) -> Dictionary:
	var detachment := rules.find(id)
	var price := detachment.points if detachment != null else 0
	var row := row_of(id)
	if from != NOWHERE:
		return _preview_move(from, over, in_slots, row, price)
	var target := NOWHERE
	if over != NOWHERE and over.x == row:
		target = over
	elif in_slots:
		target = first_free(row)
	var out := id_at(target)
	var replaced_price := rules.find(out).points if rules.find(out) != null else 0
	var why := refusal(id, out)
	if not why.is_empty():
		return _result(&"refused", target, out, price - replaced_price, why)
	if target == NOWHERE:
		return _result(&"none", NOWHERE)
	var action := &"add" if out == Brigade.EMPTY else &"replace"
	return _result(action, target, out, price - replaced_price)


## Does what `preview` of the same arguments says and returns it.
func drop(id: StringName, from: Vector2i, over: Vector2i, in_slots: bool) -> Dictionary:
	var result := preview(id, from, over, in_slots)
	var target: Vector2i = result["target"]
	match result["action"]:
		&"add", &"replace":
			add(id, target)
		&"remove":
			remove(from)
		&"move", &"swap":
			_keep()
			var other := id_at(target)
			brigade.rows[target.x][target.y] = id
			brigade.rows[from.x][from.y] = other
	if rules.find(id) != null:
		selected = id
	return result


func clear() -> bool:
	if points() == 0 and _is_empty():
		return false
	_keep()
	brigade = Brigade.create(faction, rules)
	return true


## Loads a ready-made brigade of this faction as a new, unsaved one.
func start_from(ready: ReadyBrigade) -> void:
	_keep()
	brigade = ready.brigade(rules)
	name = TranslationServer.translate(ready.display_name)
	_new_document("")
	_select_first()


func can_undo() -> bool:
	return not _undo.is_empty()


func undo() -> bool:
	if _undo.is_empty():
		return false
	var step: Dictionary = _undo.pop_back()
	brigade.rows.assign(step["rows"])
	# Within one brigade the name stays: it may have been saved under it since that step.
	if step["doc"] != _doc:
		name = step["name"]
		_doc = step["doc"]
	return true


# --- the store ----------------------------------------------------------------------------------


## The file the brigade on the screen is saved in; "" while it has none.
func path() -> String:
	return _paths[_doc]


## Whether leaving now would lose something: units, or the new name of a saved brigade, that are
## in no file. An empty brigade and an untouched ready-made one lose nothing.
func has_unsaved_changes() -> bool:
	if _is_empty():
		return false
	var clean := _clean[_doc]
	return brigade.rows != clean["rows"] or (path() != "" and name.strip_edges() != clean["name"])


## Writes over the brigade's own file: "saved", "ask_name" (it has none yet: ask, then `save_as`),
## "taken" (ask, then `replace_taken`), "bad_name" or "write_failed".
func save() -> String:
	return "ask_name" if path() == "" else _write()


func save_as(new_name: String) -> String:
	name = new_name.strip_edges()
	return _write()


## Saves over the other brigade of this faction that has this name.
func replace_taken() -> String:
	var wanted := name.strip_edges().to_lower()
	for entry in saved():
		var template: BrigadeTemplate = entry["template"]
		if template == null or entry["path"] == path() or template.name.to_lower() != wanted:
			continue
		var error := BrigadeStore.overwrite(entry["path"], _template())
		if error != "":
			return error
		_paths[_doc] = entry["path"]
		_clean[_doc] = _now()
		return "saved"
	return _write()


## The saved brigades of this faction and the files that can not be read, as BrigadeStore lists
## them.
func saved() -> Array[Dictionary]:
	return BrigadeStore.list_all(store_dir).filter(
		func(entry: Dictionary) -> bool:
			var template: BrigadeTemplate = entry["template"]
			return template == null or template.brigade.faction == faction
	)


func load_saved(file: String) -> bool:
	for entry in saved():
		var template: BrigadeTemplate = entry["template"]
		if entry["path"] != file or template == null:
			continue
		_keep()
		brigade = copy(template.brigade)
		name = template.name
		_new_document(file)
		_select_first()
		return true
	return false


func delete_saved(file: String) -> bool:
	if BrigadeStore.delete(file) != OK:
		return false
	# Numbers of files are used again: no document may remember a deleted one.
	for i in _paths.size():
		if _paths[i] == file:
			_paths[i] = ""
			_clean[i] = {"rows": [], "name": ""}
	return true


# --- private ------------------------------------------------------------------------------------


func _template() -> BrigadeTemplate:
	return BrigadeTemplate.create(name, copy(brigade))


func _write() -> String:
	if BrigadeTemplate.name_problem(name) != "":
		return "bad_name"
	var error := "missing"
	if path() != "":
		error = BrigadeStore.overwrite(path(), _template())
	if error == "missing":
		var result := BrigadeStore.save(_template(), store_dir)
		error = result["error"]
		if error == "":
			_paths[_doc] = result["path"]
	if error == "name_taken":
		return "taken"
	if error != "":
		return error
	_clean[_doc] = _now()
	return "saved"


func _preview_move(
	from: Vector2i, over: Vector2i, in_slots: bool, row: int, price: int
) -> Dictionary:
	if not in_slots:
		return _result(&"remove", NOWHERE, Brigade.EMPTY, -price)
	var target := NOWHERE
	if over != NOWHERE:
		target = over if over.x == row else first_free(row)
	# Swapping out of a wrong row would put the other unit into a wrong row.
	if target != NOWHERE and from.x != row and id_at(target) != Brigade.EMPTY:
		target = first_free(row)
	if target == NOWHERE or target == from:
		return _result(&"none", target)
	var other := id_at(target)
	return _result(&"move" if other == Brigade.EMPTY else &"swap", target, other)


func _result(
	action: StringName,
	target: Vector2i,
	replaced: StringName = Brigade.EMPTY,
	delta := 0,
	why := {}
) -> Dictionary:
	return {
		"action": action, "target": target, "replaced": replaced, "delta": delta, "refusal": why
	}


func _is_empty() -> bool:
	for row in brigade.rows.size():
		if filled(row) > 0:
			return false
	return true


func _keep() -> void:
	_undo.append({"rows": copy(brigade).rows, "name": name, "doc": _doc})
	if _undo.size() > UNDO_STEPS:
		_undo.pop_front()


func _new_document(file: String) -> void:
	_paths.append(file)
	_clean.append(_now())
	_doc = _paths.size() - 1


func _now() -> Dictionary:
	return {"rows": copy(brigade).rows, "name": name.strip_edges()}


func _select_first() -> void:
	for slots in brigade.rows:
		for id: StringName in slots:
			if rules.find(id) != null:
				selected = id
				return
