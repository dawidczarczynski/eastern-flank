extends SceneTree
## Draws the picture of every skirmish place as the page's map shows its land: the land cover in the
## minimap's colours, roads and rivers over it. Run by tools/skirmish_places.sh.

## Twice the card's picture at 100 %, so it stays sharp at every HUD size.
const SIZE := Vector2i(224, 146)
## Drawn this many times larger (a power of two), then halved down.
const SUPERSAMPLE := 4


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var settings := SkirmishSettings.shipped()
	MapScale.apply_map_id(ContactSettings.shipped().layer_for(settings.theatre))
	var failed := 0
	for place in settings.places:
		var data := SkirmishMapData.of(place, settings)
		if data == null:
			printerr("%s: no map data" % place.id)
			failed += 1
			continue
		var path := SkirmishPlaceCard.picture_path(place.id)
		var bytes := _picture(data).save_webp_to_buffer()
		if FileAccess.file_exists(path) and FileAccess.get_file_as_bytes(path) == bytes:
			print("%s unchanged" % path)
			continue
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			printerr("%s: %s" % [path, error_string(FileAccess.get_open_error())])
			failed += 1
			continue
		file.store_buffer(bytes)
		file.close()
		print("%s written, %d bytes" % [path, bytes.size()])
	quit(1 if failed > 0 else 0)


func _picture(data: SkirmishMapData) -> Image:
	var large := SIZE * SUPERSAMPLE
	var picture := _coloured(data.cover)
	picture.resize(large.x, large.y, Image.INTERPOLATE_BILINEAR)
	var features := data.features.duplicate() as Image
	features.clear_mipmaps()
	features.resize(large.x, large.y, Image.INTERPOLATE_BILINEAR)
	picture.blend_rect(features, Rect2i(Vector2i.ZERO, large), Vector2i.ZERO)
	var step := SUPERSAMPLE
	while step > 1:
		picture.shrink_x2()
		step /= 2
	picture.convert(Image.FORMAT_RGB8)
	return picture


func _coloured(cover: Image) -> Image:
	var image := Image.create(cover.get_width(), cover.get_height(), false, Image.FORMAT_RGBA8)
	for y in cover.get_height():
		for x in cover.get_width():
			image.set_pixel(x, y, BattleMinimap.COVER_COLORS[cover.get_pixel(x, y).r8])
	return image
