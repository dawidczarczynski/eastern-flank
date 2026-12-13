extends TestCase
## The building style texture arrays and their credits (TASK-196a).


func _sets() -> Array:
	var packed := BuildingTextures.shipped()
	return [packed.albedo_rough_images, packed.normal_images]


func test_arrays_have_the_layers_of_the_style_data() -> void:
	var layers := BuildingStyleData.shipped().layer_names.size()
	assert_true(layers >= BuildingTextures.MIN_LAYERS and layers <= BuildingTextures.MAX_LAYERS)
	for images: Array[Image] in _sets():
		assert_eq(images.size(), layers)
		for image in images:
			assert_eq(image.get_width(), BuildingTextures.SIZE)
			assert_eq(image.get_height(), BuildingTextures.SIZE)
	for array: Texture2DArray in [BuildingTextures.albedo_rough(), BuildingTextures.normal()]:
		assert_eq(array.get_layers(), layers)
		assert_true(array.has_mipmaps())


func test_layers_are_mipmapped_and_compressed() -> void:
	for images: Array[Image] in _sets():
		for image in images:
			assert_true(image.is_compressed())
			assert_eq(image.get_mipmap_count() + 1, 11, "1024 px down to 1 px")
	var packed := BuildingTextures.shipped()
	assert_eq(packed.albedo_rough_images[0].get_format(), Image.FORMAT_DXT5)
	assert_eq(packed.normal_images[0].get_format(), Image.FORMAT_RGTC_RG)


func test_memory_is_recorded_and_modest() -> void:
	var mb := 0.0
	for images: Array[Image] in _sets():
		mb += BuildingTextures.memory_bytes(images) / 1048576.0
	print("building style textures: %.1f MB" % mb)
	assert_true(mb < 64.0, "%.1f MB" % mb)


func test_every_layer_has_a_credit() -> void:
	var credits: Array = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/third_party/credits.json")
	)
	var listed := {}
	for entry: Dictionary in credits:
		for file: String in entry["files"]:
			listed[file] = entry
	for layer in BuildingStyleData.shipped().layer_names:
		for map_name in ["albedo", "normal_gl", "roughness"]:
			var path := "textures/buildings/%s/%s.jpg" % [layer, map_name]
			assert_true(listed.has(path), "no credit for " + path)
			if listed.has(path):
				var entry: Dictionary = listed[path]
				assert_true(str(entry["license"]).begins_with("CC"), path)
				assert_true(str(entry["source_url"]).begins_with("https://"), path)
