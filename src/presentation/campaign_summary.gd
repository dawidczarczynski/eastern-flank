class_name CampaignSummary
extends RefCounted
## What the main menu shows of a saved campaign: turn, date, side, road and where the formations
## stand. A save itself holds only commands (CampaignRecord), so finding this out from it means
## replaying the whole operation, too slow for the menu. It is written beside the save, in
## `<save>.summary` (JSON); a save without one (made before TASK-346c) still gives turn and side.

const EXTENSION := "summary"
const SAVED_FIELDS: Array[String] = [
	"operation", "side", "turn", "road_open", "formations", "units"
]

var operation_id: StringName = &""
## The player's index into OperationDefinition.sides.
var side := 0
var turn := 1
## NATO's road (OperationVictory.gap_status).
var road_open := true
## False when only the save itself could be read: `road_open` and the lists below are not known.
var complete := false
## One per formation: name, class, player, q, r, strength (0-5).
var formations: Array[Dictionary] = []
## The player's units: {unit id: count}, in the order of the formations.
var units: Dictionary = {}
## When the save was written (Unix time, UTC).
var saved_at := 0


static func of(state: OperationalState, player: int) -> CampaignSummary:
	var summary := CampaignSummary.new()
	summary.operation_id = state.operation_id
	summary.side = player
	summary.turn = state.turn
	summary.complete = true
	if state.definition != null:
		summary.road_open = (
			OperationVictory.gap_status(state, state.definition) == OperationVictory.OPEN
		)
	for formation in state.formations:
		(
			summary
			. formations
			. append(
				{
					"name":
					StaffMapFormations.designation(formation.display_name, formation.parent),
					"class": String(formation.definition.formation_class),
					"player": formation.owner_id,
					"q": formation.coord.x,
					"r": formation.coord.y,
					"strength":
					StaffMapFormations.lit_segments(formation.strength(), formation.max_strength()),
				}
			)
		)
		if formation.owner_id != player:
			continue
		for company in formation.companies:
			var count: int = summary.units.get(company.unit_type, 0)
			summary.units[company.unit_type] = count + 1
	return summary


static func path_for(save_path: String) -> String:
	return "%s.%s" % [save_path.get_basename(), EXTENSION]


## Writes the summary beside the save at `save_path`; false when the file cannot be written.
func write(save_path: String) -> bool:
	var file := FileAccess.open(path_for(save_path), FileAccess.WRITE)
	if file == null:
		return false
	var saved := {
		"operation": String(operation_id),
		"side": side,
		"turn": turn,
		"road_open": road_open,
		"formations": formations,
		"units": units,
	}
	file.store_string(JSON.stringify(saved))
	return true


## Removes the summary of an earlier save at `save_path`.
static func remove(save_path: String) -> void:
	if FileAccess.file_exists(path_for(save_path)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path_for(save_path)))


## The summary of the save at `save_path`; null when neither file can be read.
static func read(save_path: String) -> CampaignSummary:
	var summary := _from_saved(_json(path_for(save_path)))
	if summary == null:
		summary = _from_record(_json(save_path))
	if summary != null:
		summary.saved_at = FileAccess.get_modified_time(save_path)
	return summary


## The player's formations.
func own_formations() -> int:
	var count := 0
	for formation in formations:
		if formation["player"] == side:
			count += 1
	return count


func own_units() -> int:
	var count := 0
	for unit_id: StringName in units:
		count += units[unit_id]
	return count


static func _from_saved(saved: Dictionary) -> CampaignSummary:
	if not saved.has_all(SAVED_FIELDS):
		return null
	if not (saved["formations"] is Array and saved["units"] is Dictionary):
		return null
	var summary := CampaignSummary.new()
	summary.operation_id = StringName(str(saved["operation"]))
	summary.side = int(saved["side"])
	summary.turn = int(saved["turn"])
	summary.road_open = bool(saved["road_open"])
	summary.complete = true
	for entry: Variant in saved["formations"]:
		if not entry is Dictionary:
			return null
		if not (entry as Dictionary).has_all(["name", "class", "player", "q", "r", "strength"]):
			return null
		var formation: Dictionary = entry
		for number: String in ["player", "q", "r", "strength"]:
			formation[number] = int(formation[number])
		summary.formations.append(formation)
	for unit_id: String in saved["units"]:
		summary.units[StringName(unit_id)] = int(saved["units"][unit_id])
	return summary


## Turn and side from the save itself: both sides end their turn once per turn.
static func _from_record(record: Dictionary) -> CampaignSummary:
	if not (record.get("operation") is String and record.get("commands") is Array):
		return null
	var summary := CampaignSummary.new()
	summary.operation_id = StringName(record["operation"] as String)
	var definition := OperationDefinition.find(summary.operation_id)
	if definition == null:
		return null
	for i in definition.sides.size():
		if String(definition.sides[i].id) == str(record.get("human_side")):
			summary.side = i
	var ended := 0
	for command: Variant in record["commands"]:
		if command is Dictionary and command.get("type") == EndOperationalTurnCommand.TYPE:
			ended += 1
	summary.turn = 1 + ended / 2
	return summary


static func _json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()  # parse(): no engine error for a damaged file
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data
