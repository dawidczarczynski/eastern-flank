class_name OrderIcons
extends RefCounted
## The order icons of the radial menu (TASK-082), path data copied from
## docs/design/hud_v3/icons.svg (24 x 24, stroke 1.8, square caps). Rasterised once per icon at
## runtime (Image.load_svg_from_string, no import step) in white, so the ring tints them with the
## slot's ink colour.

## Raster scale: 2 x the 24 px box, drawn into the ring's 20 px icon box (a 2:1 linear downsample
## smooths the strokes).
const RASTER_SCALE := 2.0
const PATHS := {
	&"move": "M3 12h15M12 5l7 7-7 7",
	&"blind":
	(
		"M12 2v5M12 17v5M2 12h5M17 12h5M18 12a6 6 0 1 1-12 0a6 6 0 1 1 12 0"
		+ "M10.5 10.2a1.6 1.6 0 1 1 2.2 1.6c-.6.3-.7.6-.7 1.2M12 14.8v.6"
	),
	&"smoke": "M5 16a3.5 3.5 0 0 1 .8-6.9A5 5 0 0 1 15.5 8 3.8 3.8 0 0 1 19 16ZM3 20h7M13 20h8",
	&"ambush":
	(
		"M2 12s4-6 10-6 10 6 10 6-4 6-10 6S2 12 2 12Z"
		+ "M14.5 12a2.5 2.5 0 1 1-5 0a2.5 2.5 0 1 1 5 0M3 21L21 3"
	),
	&"scoot": "M3 8h15l-4-4M21 16H6l4 4",
	&"supply": "M3 7.5 12 3l9 4.5v9L12 21l-9-4.5ZM3 7.5 12 12l9-4.5M12 12v9",
	&"dig": "M2 20h20M4 20v-4h5v4M9.5 20v-4h5v4M15 20v-4h5v4M6.5 16v-4h5v4M12.5 16v-4h5v4",
	&"camo": "M4 20C4 10 10 4 20 4c0 10-6 16-16 16ZM4 20 14 10M9 15H5.5M14 10h-3.5M14 10V6.5",
}

static var _textures: Dictionary = {}


static func has_icon(id: StringName) -> bool:
	return PATHS.has(id)


## The SVG document of an icon (white stroke).
static func svg(id: StringName) -> String:
	return (
		(
			'<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">'
			+ '<path d="%s" fill="none" stroke="#ffffff" stroke-width="1.8" '
			+ 'stroke-linecap="square"/></svg>'
		)
		% PATHS[id]
	)


## The icon rasterised at RASTER_SCALE, or null for an unknown id or a failed raster.
static func image(id: StringName) -> Image:
	if not PATHS.has(id):
		return null
	var result := Image.new()
	if result.load_svg_from_string(svg(id), RASTER_SCALE) != OK:
		return null
	return result


## Cached white texture of an icon, or null.
static func texture(id: StringName) -> Texture2D:
	if not _textures.has(id):
		var raster := image(id)
		_textures[id] = ImageTexture.create_from_image(raster) if raster != null else null
	return _textures[id]
