extends SceneTree
## tools/layer_dump.sh: writes the parts of a tactical layer's chunks that the Python importer reads
## back (tools/import_map_town.py, TASK-274a) into a folder: `index.txt` (one line per chunk:
## cx cy cover_column cover_row cover_width cover_height) and per chunk `chunk_<cx>_<cy>` +
## `.cover` (zlib of the window), `.buildings` (BuildingGeometry.packed), `.roads` (int64 OSM way
## ids), `.town` (TownData.raster) and `.areas` (TownData.areas); a missing part has no file.
## Arguments after "--": <layer folder> <output folder>. Exit 0, or 2 on a failure.


static func dump(folder: String, out: String) -> int:
	if not folder.ends_with("/"):
		folder += "/"
	var layer := TacticalLayer.from_folder(folder)
	if layer == null or layer.chunk_size <= 0:
		printerr("No tactical layer in %s" % folder)
		return -1
	var index := PackedStringArray()
	for cy in ceili(float(layer.height) / layer.chunk_size):
		for cx in ceili(float(layer.width) / layer.chunk_size):
			var path := TacticalLayer.chunk_path(folder, Vector2i(cx, cy))
			var chunk: TacticalChunk = null
			if path != "":
				chunk = (
					ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as TacticalChunk
				)
			if chunk == null or chunk.cover.is_empty():
				printerr("Chunk %d %d of %s is missing or has no land cover" % [cx, cy, folder])
				return -1
			var name := "%s/chunk_%d_%d" % [out, cx, cy]
			var parts := {"cover": chunk.cover}
			if chunk.buildings != null:
				parts["buildings"] = chunk.buildings.packed
			if chunk.roads != null:
				parts["roads"] = chunk.roads.run_way_ids.to_byte_array()
			if chunk.town != null:
				parts["town"] = chunk.town.raster
				parts["areas"] = chunk.town.areas
			for part: String in ["cover", "buildings", "roads", "town", "areas"]:
				if FileAccess.file_exists(name + "." + part):
					DirAccess.remove_absolute(name + "." + part)
				if parts.get(part, PackedByteArray()).is_empty():
					continue
				if not _write(name + "." + part, parts[part]):
					return -1
			index.append(
				(
					"%d %d %d %d %d %d"
					% [
						cx,
						cy,
						chunk.cover_column,
						chunk.cover_row,
						chunk.cover_width,
						chunk.cover_height
					]
				)
			)
	if not _write(out + "/index.txt", ("\n".join(index) + "\n").to_utf8_buffer()):
		return -1
	return index.size()


static func _write(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null or not file.store_buffer(bytes):
		printerr("Could not write %s" % path)
		return false
	return true


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("Usage: tools/layer_dump.sh <layer folder> <output folder>")
		quit(2)
		return
	var folder := args[0]
	if not folder.begins_with("res://"):
		folder = ProjectSettings.localize_path(folder)
	var count := dump(folder, args[1])
	if count > 0:
		print("%d chunks written to %s" % [count, args[1]])
	quit(0 if count > 0 else 2)
