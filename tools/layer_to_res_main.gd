extends SceneTree
## tools/layer_to_res.sh: turns the text chunk_<cx>_<cy>.tres of a tactical layer folder
## (tools/import_map.py --profile=layer) into binary chunk_<cx>_<cy>.res and removes the .tres, so
## the shipped layer carries no text / base64 overhead. Each converted chunk is loaded back and its
## planes, roads, water and buildings compared with the source before the .tres is deleted.
## Then every rails_<cx>_<cy>.tres (tools/import_map.py --rail-lines-only, TASK-305) becomes the
## `rails` of the binary chunk (`merge_rails`), and every town_<cx>_<cy>.tres (--town-ground-only,
## TASK-274a) its `town` (`merge_town`); all other properties of the chunk are read back and must be
## as they were.
## Arguments after "--": <folder> (res:// path or a path inside the project).
## Exit 0, or 2 on bad arguments / a chunk that does not load, save or compare equal.


static func convert_folder(folder: String) -> int:
	if not folder.ends_with("/"):
		folder += "/"
	var converted := 0
	for file: String in DirAccess.get_files_at(folder):
		if not (file.begins_with("chunk_") and file.ends_with(".tres")):
			continue
		var source := folder + file
		var target := source.get_basename() + ".res"
		var chunk := (
			ResourceLoader.load(source, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
		)
		if chunk == null:
			printerr("Could not load %s" % source)
			return -1
		if ResourceSaver.save(chunk, target) != OK:
			printerr("Could not save %s" % target)
			return -1
		var back := (
			ResourceLoader.load(target, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
		)
		if back == null or not same(chunk, back):
			printerr("%s does not read back equal to %s" % [target, source])
			DirAccess.remove_absolute(ProjectSettings.globalize_path(target))
			return -1
		DirAccess.remove_absolute(ProjectSettings.globalize_path(source))
		converted += 1
	return converted


## Puts each rails_<cx>_<cy>.tres of `folder` into its chunk and removes it. When there is one, the
## chunks without a file lose their lines (no railway there). Returns the number of changed chunks,
## -1 on a failure.
static func merge_rails(folder: String) -> int:
	return _merge(folder, "rails")


## The same for the town ground of town_<cx>_<cy>.tres.
static func merge_town(folder: String) -> int:
	return _merge(folder, "town")


## `property`: the TacticalChunk property and the prefix of the files.
static func _merge(folder: String, property: String) -> int:
	if not folder.ends_with("/"):
		folder += "/"
	var files := DirAccess.get_files_at(folder)
	var is_part := func(file: String) -> bool:
		return file.begins_with(property + "_") and file.ends_with(".tres")
	if not Array(files).any(is_part):
		return 0
	var changed := 0
	for file: String in files:
		if not (file.begins_with("chunk_") and file.ends_with(".res")):
			continue
		var target := folder + file
		var source := folder + file.replace("chunk_", property + "_").get_basename() + ".tres"
		var chunk := _fresh(target) as TacticalChunk
		if chunk == null:
			printerr("Could not load %s" % target)
			return -1
		var part: Resource = null
		if FileAccess.file_exists(source):
			part = _own_copy(_fresh(source), property)
			if part == null:
				printerr("Bad %s data in %s" % [property, source])
				return -1
		var before: Resource = chunk.get(property)
		if before == part or (before != null and part != null and _same_values(before, part)):
			continue
		chunk.set(property, part)
		var made := folder + "merged_" + file
		if ResourceSaver.save(chunk, made) != OK:
			printerr("Could not save %s" % made)
			return -1
		var back := _fresh(made) as TacticalChunk
		if (
			back == null
			or not same(chunk, back)
			or not _same_values(_fresh(target), back, property)
		):
			printerr("%s does not read back equal" % made)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(made))
			return -1
		if DirAccess.rename_absolute(
			ProjectSettings.globalize_path(made), ProjectSettings.globalize_path(target)
		):
			printerr("Could not replace %s" % target)
			return -1
		changed += 1
	for file: String in files:
		if is_part.call(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(folder + file))
	return changed


## The part as a resource without the path of its file, so that it is stored inside the chunk; null
## when it is not sound.
static func _own_copy(source: Resource, property: String) -> Resource:
	if property == "rails":
		var rails := source as RailGeometry
		if rails == null or not rails.has_data() or rails.problem() != "":
			return null
		var own := RailGeometry.new()
		own.packed = rails.packed
		return own
	var town := source as TownData
	return town.duplicate() if town != null and town.check_all() == "" else null


static func _fresh(path: String) -> Resource:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)


## Whether every value except `skip` is the same: the plain ones by value, the roads, water and
## buildings by their fields.
static func _same_values(a: Resource, b: Resource, skip: String = "") -> bool:
	for info: Dictionary in a.get_property_list():
		if info["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0 or info["name"] == skip:
			continue
		var left: Variant = a.get(info["name"])
		var right: Variant = b.get(info["name"])
		if left is Resource and right is Resource:
			if not _same_values(left, right):
				return false
		elif not String(info["name"]).begins_with("_") and left != right:
			return false
	return true


## Whether two chunks hold the same planes, roads, water and buildings.
static func same(a: TacticalChunk, b: TacticalChunk) -> bool:
	if (
		a.column != b.column
		or a.row != b.row
		or a.width != b.width
		or a.height != b.height
		or a.decode() != b.decode()
	):
		return false
	for property: String in ["roads", "rails", "water", "buildings", "town"]:
		var left: Resource = a.get(property)
		var right: Resource = b.get(property)
		if (left == null) != (right == null):
			return false
		if left == null:
			continue
		for info: Dictionary in left.get_property_list():
			if (
				info["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0
				or String(info["name"]).begins_with("_")
			):
				continue
			if left.get(info["name"]) != right.get(info["name"]):
				return false
	return true


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Usage: tools/layer_to_res.sh <layer folder>")
		quit(2)
		return
	var folder := args[0]
	if not folder.begins_with("res://"):
		folder = ProjectSettings.localize_path(folder)
	if not DirAccess.dir_exists_absolute(folder):
		printerr("No folder %s" % folder)
		quit(2)
		return
	var converted := convert_folder(folder)
	if converted < 0:
		quit(2)
		return
	print("%d chunks converted to .res in %s" % [converted, folder])
	var merged := merge_rails(folder)
	if merged < 0:
		quit(2)
		return
	if merged > 0:
		print("Railway lines of %d chunks replaced" % merged)
	merged = merge_town(folder)
	if merged < 0:
		quit(2)
		return
	if merged > 0:
		print("Town ground of %d chunks replaced" % merged)
	quit(0)
