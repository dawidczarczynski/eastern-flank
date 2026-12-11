extends SceneTree
## tools/layer_to_res.sh: turns the text chunk_<cx>_<cy>.tres of a tactical layer folder
## (tools/import_map.py --profile=layer) into binary chunk_<cx>_<cy>.res and removes the .tres, so
## the shipped layer carries no text / base64 overhead. Each converted chunk is loaded back and its
## planes, roads, water and buildings compared with the source before the .tres is deleted.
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
	for property: String in ["roads", "water", "buildings"]:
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
	quit(0)
