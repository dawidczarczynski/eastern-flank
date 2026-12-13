class_name BuildingTextures
extends Resource
## The two texture arrays of the building style layers (TASK-196a): `albedo_rough` (RGB albedo,
## A roughness) and `normal` (RG of the OpenGL normal map; the shader rebuilds z), one layer per
## BuildingStyleData.layer_names entry, 1024 px, mipmaps, VRAM compressed (DXT5 / RGTC), ~37 MB of
## video memory in all. The packed images are this resource (assets/textures/buildings/
## building_textures.res, written by tools/build_building_textures.sh: a Texture2DArray built
## headless cannot be saved, so the compressed images are and the arrays are created from them).

const PATH := "res://assets/textures/buildings/building_textures.res"
const SIZE := 1024
const MIN_LAYERS := 12
const MAX_LAYERS := 16

static var _shipped: BuildingTextures
static var _albedo_rough: Texture2DArray
static var _normal: Texture2DArray

## One image per layer: RGBA DXT5 (RGB sRGB albedo, A roughness) / RG RGTC, mipmapped.
@export var albedo_rough_images: Array[Image] = []
@export var normal_images: Array[Image] = []


static func shipped() -> BuildingTextures:
	if _shipped == null:
		_shipped = load(PATH) as BuildingTextures
	return _shipped


static func albedo_rough() -> Texture2DArray:
	if _albedo_rough == null:
		_albedo_rough = _array(shipped().albedo_rough_images)
	return _albedo_rough


static func normal() -> Texture2DArray:
	if _normal == null:
		_normal = _array(shipped().normal_images)
	return _normal


static func _array(images: Array[Image]) -> Texture2DArray:
	var array := Texture2DArray.new()
	array.create_from_images(images)
	return array


## Video memory of a set of layer images (bytes, mipmaps included, compressed as stored).
static func memory_bytes(images: Array[Image]) -> int:
	var total := 0
	for image in images:
		total += image.get_data().size()
	return total
