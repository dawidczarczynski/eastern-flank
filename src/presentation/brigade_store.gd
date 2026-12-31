class_name BrigadeStore
extends RefCounted
## Brigade templates on disk (TASK-345b): one BrigadeTemplate JSON per file
## `user://brigades/brigade_<n>.json`, n the lowest free number. Names are unique within a faction,
## whatever their case. Writes are atomic (a temp file, then a rename, as in CampaignSaver); a file
## that does not load is listed with its code and left on disk.

const DIR := "user://brigades"
const _TEMP_SUFFIX := ".tmp"


## Every template file of `dir` as {"path", "template": BrigadeTemplate or null, "error"}: the
## loaded ones sorted by name (any case), then the broken ones ("unreadable" or a code of
## BrigadeTemplate.from_dict) by path. A leftover temp file is not listed.
static func list_all(dir: String = DIR) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var access := DirAccess.open(dir)
	if access == null:
		return result
	for file_name in access.get_files():
		if file_name.get_extension() == "json":
			result.append(_load("%s/%s" % [dir, file_name]))
	result.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return _sort_key(a) < _sort_key(b)
	)
	return result


## Writes `template` to a new file: {"error": "", "path": the file}, or an empty path and
## "bad_name", "name_taken" or "write_failed".
static func save(template: BrigadeTemplate, dir: String = DIR) -> Dictionary:
	var error := _name_error(template, dir, "")
	if error == "":
		var n := 1
		while _exists("%s/brigade_%d.json" % [dir, n]):
			n += 1
		var path := "%s/brigade_%d.json" % [dir, n]
		error = _write(template, path)
		if error == "":
			return {"error": "", "path": path}
	return {"error": error, "path": ""}


## Writes `template` over the file at `path`: "" or "missing", "bad_name", "name_taken" (by
## another file of the same folder) or "write_failed".
static func overwrite(path: String, template: BrigadeTemplate) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	var error := _name_error(template, path.get_base_dir(), path)
	if error == "name_taken":
		# Two files can hold one name (copied by hand): each may still be saved under its own.
		var old: BrigadeTemplate = _load(path)["template"]
		if old != null and old.name.to_lower() == template.name.to_lower():
			error = ""
	return error if error != "" else _write(template, path)


static func delete(path: String) -> Error:
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


## Whether a template of `faction` in `dir` other than the file `except_path` has this name (any
## case). &"" = of any faction.
static func name_taken(
	name: String, dir: String = DIR, except_path: String = "", faction: StringName = &""
) -> bool:
	var wanted := name.strip_edges().to_lower()
	for entry in list_all(dir):
		var template: BrigadeTemplate = entry["template"]
		if template == null or entry["path"] == except_path:
			continue
		if faction != &"" and template.brigade.faction != faction:
			continue
		if template.name.to_lower() == wanted:
			return true
	return false


static func _exists(path: String) -> bool:
	return (
		FileAccess.file_exists(path)
		or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path))
	)


static func _name_error(template: BrigadeTemplate, dir: String, except_path: String) -> String:
	if BrigadeTemplate.name_problem(template.name) != "":
		return "bad_name"
	var faction := template.brigade.faction
	return "name_taken" if name_taken(template.name, dir, except_path, faction) else ""


static func _load(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"path": path, "template": null, "error": "unreadable"}
	var json := JSON.new()
	var data: Variant = json.data if json.parse(file.get_as_text()) == OK else null
	var loaded := BrigadeTemplate.from_dict(data)
	return {"path": path, "template": loaded["template"], "error": loaded["error"]}


static func _sort_key(entry: Dictionary) -> Array:
	var template: BrigadeTemplate = entry["template"]
	if template == null:
		return [1, "", entry["path"]]
	return [0, template.name.to_lower(), entry["path"]]


static func _write(template: BrigadeTemplate, path: String) -> String:
	var dir := ProjectSettings.globalize_path(path.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		return "write_failed"
	var temp := path + _TEMP_SUFFIX
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		push_warning("Cannot write %s: %s" % [temp, error_string(FileAccess.get_open_error())])
		return "write_failed"
	var written := file.store_string(JSON.stringify(template.to_dict(), "\t", false))
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	if not written:  # e.g. the disk is full: the old file must stay
		push_warning("Cannot write %s" % temp)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
		return "write_failed"
	var err := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temp), ProjectSettings.globalize_path(path)
	)
	if err != OK:
		push_warning("Cannot rename %s to %s: %s" % [temp, path, error_string(err)])
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
		return "write_failed"
	return ""
