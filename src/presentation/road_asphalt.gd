class_name RoadAsphalt
extends RefCounted
## The asphalt albedo of the real-scale roads (TASK-202; Poly Haven asphalt_04, CC0, credited in
## assets/third_party/credits.json): one mipmapped RGB texture of `REPEAT_M` metres a repeat,
## sampled in world space by road.gdshader at the ground layers' scale (MapScale) and cross-faded to
## a flat tone like the terrain layers. The shader divides it by `mean_linear` and multiplies the
## RoadStyles asphalt colour, so the data colour stays the tint. Decoded once (like TerrainTextures,
## from the jpg, no import needed).

const PATH := "res://assets/third_party/textures/ground/asphalt/albedo.jpg"
## Real size of one repeat in metres (the 4 x 4 m scan).
const REPEAT_M := 4.0

const ROUGHNESS_PATH := "res://assets/third_party/textures/ground/asphalt/roughness.jpg"

static var _texture: ImageTexture
static var _roughness: ImageTexture
static var _mean := Color(0.5, 0.5, 0.5)


## The albedo texture (sRGB, mipmaps), null when the file is missing.
static func texture() -> ImageTexture:
	if _texture == null and FileAccess.file_exists(PATH):
		var image := Image.new()
		if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(PATH)) == OK:
			image.convert(Image.FORMAT_RGB8)
			var small := image.duplicate() as Image
			small.resize(1, 1, Image.INTERPOLATE_BILINEAR)
			_mean = small.get_pixel(0, 0).srgb_to_linear()
			image.generate_mipmaps()
			_texture = ImageTexture.create_from_image(image)
	return _texture


## Average colour of the texture in linear space (the shader normalises by it).
static func mean_linear() -> Color:
	texture()
	return _mean


## The roughness scan (RGB8, mipmaps; the green channel is read), null when the file is missing.
static func roughness_texture() -> ImageTexture:
	if _roughness == null and FileAccess.file_exists(ROUGHNESS_PATH):
		var image := Image.new()
		if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(ROUGHNESS_PATH)) == OK:
			image.convert(Image.FORMAT_RGB8)
			image.generate_mipmaps()
			_roughness = ImageTexture.create_from_image(image)
	return _roughness
