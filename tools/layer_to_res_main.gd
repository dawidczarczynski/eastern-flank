extends SceneTree
## tools/layer_to_res.sh: turns the text chunk_<cx>_<cy>.tres of a tactical layer folder
## (tools/import_map.py --profile=layer) into binary chunk_<cx>_<cy>.res and removes the .tres, so
## the shipped layer carries no text / base64 overhead. Each converted chunk is loaded back and its
## planes, roads, water and buildings compared with the source before the .tres is deleted.
## Then every rails_<cx>_<cy>.tres (tools/import_map.py --rail-lines-only, TASK-305) becomes the
## `rails` of the binary chunk (`merge_rails`); all other properties of the chunk are read back and
## must be as they were.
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
	if not folder.ends_with("/"):
		folder += "/"
	var files := DirAccess.get_files_at(folder)
	if not Array(files).any(_is_rails):
		return 0
	var changed := 0
	for file: String in files:
		if not (file.begins_with("chunk_") and file.ends_with(".res")):
			continue
		var target := folder + file
		var source := folder + file.replace("chunk_", "rails_").get_basename() + ".tres"
		var chunk := _fresh(target) as TacticalChunk
		var rails: RailGeometry = null
		if FileAccess.file_exists(source):
			rails = _fresh(source) as RailGeometry
			if rails == null or not rails.has_data() or rails.problem() != "":
				printerr("Bad railway lines in %s" % source)
				return -1
		if chunk == null:
			printerr("Could not load %s" % target)
			return -1
		var before := PackedByteArray() if chunk.rails == null else chunk.rails.packed
		if before == (PackedByteArray() if rails == null else rails.packed):
			continue
		if rails != null:
			var own := RailGeometry.new()  # one without the path of its file: stored in the chunk
			own.packed = rails.packed
			rails = own
		chunk.rails = rails
		var made := folder + "merged_" + file
		if ResourceSaver.save(chunk, made) != OK:
			printerr("Could not save %s" % made)
			return -1
		var back := _fresh(made) as TacticalChunk
		if back == null or not same(chunk, back) or not _same_values(_fresh(target), back):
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
		if _is_rails(file):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(folder + file))
	return changed


static func _is_rails(file: String) -> bool:
	return file.begins_with("rails_") and file.ends_with(".tres")


static func _fresh(path: String) -> Resource:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)


## Whether every stored value except the railway lines is the same: the plain ones by value, the
## roads, water and buildings by their fields.
static func _same_values(a: Resource, b: Resource) -> bool:
	for info: Dictionary in a.get_property_list():
		if info["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE == 0 or info["name"] == "rails":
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
	for property: String in ["roads", "rails", "water", "buildings"]:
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
	quit(0)
