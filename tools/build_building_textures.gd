extends SceneTree
## Packs the building style layers (TASK-196a, BuildingStyleData.layer_names) into two
## compressed, mipmapped image sets in assets/textures/buildings/building_textures.res:
## `albedo_rough` (RGB sRGB albedo, A roughness; DXT5) and
## `normal` (RG of the OpenGL normal map; RGTC) as the images of a BuildingTextures
## resource. Sources:
## assets/third_party/textures/buildings/<layer>/{albedo,normal_gl,roughness}.jpg.
## Run through tools/build_building_textures.sh.

const SOURCE := "res://assets/third_party/textures/buildings/"
const SIZE := 1024


func _init() -> void:
	var names := BuildingStyleData.shipped().layer_names
	var albedo: Array[Image] = []
	var normal: Array[Image] = []
	for n in names:
		albedo.append(_albedo_rough(n))
		normal.append(_normal(n))
	var packed := BuildingTextures.new()
	packed.albedo_rough_images = albedo
	packed.normal_images = normal
	var err := ResourceSaver.save(packed, BuildingTextures.PATH)
	var total := BuildingTextures.memory_bytes(albedo) + BuildingTextures.memory_bytes(normal)
	print(
		(
			"%s (%d): %d layers, %d mips, %.1f MB of video memory"
			% [
				BuildingTextures.PATH,
				err,
				names.size(),
				albedo[0].get_mipmap_count() + 1,
				total / 1048576.0
			]
		)
	)
	if err != OK:
		quit(1)
		return
	quit()


func _load(layer: String, file: String) -> Image:
	var image := Image.load_from_file(ProjectSettings.globalize_path(SOURCE + layer + "/" + file))
	if image == null:
		push_error("cannot load %s/%s" % [layer, file])
		quit(1)
	if image.get_width() != SIZE or image.get_height() != SIZE:
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return image


func _albedo_rough(layer: String) -> Image:
	var image := _load(layer, "albedo.jpg")
	var rough := _load(layer, "roughness.jpg")
	image.convert(Image.FORMAT_RGBA8)
	rough.convert(Image.FORMAT_L8)
	var data := image.get_data()
	var rdata := rough.get_data()
	for i in SIZE * SIZE:
		data[i * 4 + 3] = rdata[i]
	var packed := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, data)
	packed.generate_mipmaps()
	packed.compress(Image.COMPRESS_S3TC, Image.COMPRESS_SOURCE_SRGB)
	return packed


func _normal(layer: String) -> Image:
	var image := _load(layer, "normal_gl.jpg")
	image.convert(Image.FORMAT_RGB8)
	image.generate_mipmaps(true)
	image.compress_from_channels(Image.COMPRESS_S3TC, Image.USED_CHANNELS_RG)
	return image
