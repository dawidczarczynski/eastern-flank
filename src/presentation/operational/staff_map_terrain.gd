class_name StaffMapTerrain
extends RefCounted
## The staff map's terrain from real geography (TASK-126, ADR 0018 "Graphic layers"): the map's
## water / cover / relief layers as GPU textures, built once at load, and the material that turns
## them into the living land of ADR 0058 (assets/shaders/staff_map_terrain.gdshader). Nothing here
## reads the hex terrain. `mask_at` is the CPU mirror of the shader's bilinear mask (tests sample
## the drawn coast with it).

const SHADER := preload("res://assets/shaders/staff_map_terrain.gdshader")
## Side of the random texture (NOISE_SIZE of the shader) and its fixed seed.
const NOISE_SIZE := 256
const NOISE_SEED := 349
## Rows of the mask one worker task fills.
const BAND_ROWS := 140

var water_texture: ImageTexture
var mask_texture: ImageTexture
var relief_texture: ImageTexture
var material: ShaderMaterial
## World rectangles (x east, y = world z south) of the water / cover and of the relief pixels.
var layer_rect := Rect2()
var relief_rect := Rect2()
var _water: Image


## Null when the map has no graphic layers or one does not decode (the caller falls back to the
## v0 hex look).
static func from_map(map: ImportedMap) -> StaffMapTerrain:
	if map == null or not map.has_graphic_layers():
		return null
	var water := map.layer_image(ImportedMap.LAYER_WATER)
	var cover := map.layer_image(ImportedMap.LAYER_COVER)
	var relief := map.layer_image(ImportedMap.LAYER_RELIEF)
	if water == null or cover == null or relief == null:
		return null
	var terrain := StaffMapTerrain.new()
	terrain._water = water
	terrain.layer_rect = map.layer_world_rect(ImportedMap.LAYER_WATER)
	terrain.relief_rect = map.layer_world_rect(ImportedMap.LAYER_RELIEF)
	terrain.water_texture = ImageTexture.create_from_image(water)
	terrain.mask_texture = ImageTexture.create_from_image(build_mask(cover, water))
	terrain.relief_texture = ImageTexture.create_from_image(relief)
	terrain.material = terrain._material()
	return terrain


## Woods (r), towns (g), marsh (b) and water (a) as one image with mipmaps, so the shader reads all
## four at once and any level of blur for free. Filled in bands on the worker threads.
static func build_mask(cover: Image, water: Image) -> Image:
	var size := cover.get_size()
	var classes := _bytes(cover, size)
	var wet := _bytes(water, size)
	var bands := ceili(float(size.y) / BAND_ROWS)
	var parts: Array[PackedByteArray] = []
	parts.resize(bands)
	var fill := func(band: int) -> void:
		var from := band * BAND_ROWS * size.x
		var to := mini((band + 1) * BAND_ROWS, size.y) * size.x
		parts[band] = _mask_band(classes.slice(from, to), wet.slice(from, to))
	var group := WorkerThreadPool.add_group_task(fill, bands, -1, true)
	WorkerThreadPool.wait_for_group_task_completion(group)
	var pixels := PackedByteArray()
	for part in parts:
		pixels.append_array(part)
	var image := Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBA8, pixels)
	image.generate_mipmaps()
	return image


## A square of random bytes, the same in every run.
static func build_noise() -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = NOISE_SEED
	var pixels := PackedByteArray()
	pixels.resize(NOISE_SIZE * NOISE_SIZE)
	for i in range(0, pixels.size(), 4):
		pixels.encode_u32(i, rng.randi())
	return Image.create_from_data(NOISE_SIZE, NOISE_SIZE, false, Image.FORMAT_R8, pixels)


static func _bytes(layer: Image, size: Vector2i) -> PackedByteArray:
	var image := layer.duplicate() as Image
	image.convert(Image.FORMAT_R8)
	if image.get_size() != size:
		image.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	return image.get_data()


static func _mask_band(classes: PackedByteArray, wet: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(classes.size() * 4)
	for i in classes.size():
		match classes[i]:
			ImportedMap.COVER_FOREST:
				out[i * 4] = 255
			ImportedMap.COVER_URBAN:
				out[i * 4 + 1] = 255
			ImportedMap.COVER_MARSH:
				out[i * 4 + 2] = 255
		out[i * 4 + 3] = wet[i]
	return out


## The water mask at a world point as the shader samples it (four bilinear taps half a pixel
## apart, 0 land .. 1 water); the drawn shoreline is its 0.5 contour.
func water_at(world: Vector2) -> float:
	var o := layer_rect.size / Vector2(_water.get_width(), _water.get_height()) * 0.5
	var sum := 0.0
	for offset in [Vector2(-o.x, -o.y), Vector2(o.x, -o.y), Vector2(-o.x, o.y), o]:
		sum += mask_at(_water, layer_rect, world + offset)
	return sum * 0.25


## Bilinear value (0..1) of an L8 `image` covering world rectangle `rect` at `world`, clamped to
## the edge pixels like the shader's repeat_disable sampler.
static func mask_at(image: Image, rect: Rect2, world: Vector2) -> float:
	var size := Vector2(image.get_width(), image.get_height())
	var p := (world - rect.position) / rect.size * size - Vector2(0.5, 0.5)
	var i := Vector2i(floori(p.x), floori(p.y))
	var f := p - Vector2(i)
	var top := lerpf(_texel(image, i), _texel(image, i + Vector2i(1, 0)), f.x)
	var bottom := lerpf(_texel(image, i + Vector2i(0, 1)), _texel(image, i + Vector2i(1, 1)), f.x)
	return lerpf(top, bottom, f.y)


static func _texel(image: Image, at: Vector2i) -> float:
	var x := clampi(at.x, 0, image.get_width() - 1)
	var y := clampi(at.y, 0, image.get_height() - 1)
	return image.get_pixel(x, y).r


func _material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter(&"water_tex", water_texture)
	m.set_shader_parameter(&"mask_tex", mask_texture)
	m.set_shader_parameter(&"noise_tex", ImageTexture.create_from_image(build_noise()))
	m.set_shader_parameter(&"relief_tex", relief_texture)
	m.set_shader_parameter(
		&"layer_rect",
		Vector4(layer_rect.position.x, layer_rect.position.y, layer_rect.size.x, layer_rect.size.y)
	)
	m.set_shader_parameter(
		&"relief_rect",
		Vector4(
			relief_rect.position.x, relief_rect.position.y, relief_rect.size.x, relief_rect.size.y
		)
	)
	m.set_shader_parameter(&"relief_flat", ImportedMap.RELIEF_FLAT / 255.0)
	return m
