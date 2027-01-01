class_name TerrainGround
extends RefCounted
## The terrain ground of MapView (TASK-055): the ShaderMaterial on assets/shaders/terrain.gdshader
## with the TerrainTextures arrays, and how the per-vertex TerrainSplat weights are stored in a
## mesh surface. Shared by the playable terrain mesh and the backdrop ring.

const SHADER := preload("res://assets/shaders/terrain.gdshader")
## Ground texture repeat (TASK-134): one repeat of a layer covers its scanned real size
## (TerrainTextures.SOURCE_METRES, 1.3-3 m), in world units through MapScale – real metres, not the
## former 7.7 m / unit x 4: close up it is real grass, gravel, soil.
## Farther than SCALE_FADE (view distance, world units: from x to y) the layers cross-fade to a
## pattern FAR_PATTERN_FACTOR x their real size (~100 m for grass, the former look), which still
## reads from the default zoom, where a real-size repeat is under a pixel.
const FAR_PATTERN_FACTOR := 75.0
const SCALE_FADE := Vector2(2.5, 6.0)
## The ground detail texture: a tileable procedural height / normal map (DetailTexture) repeating
## every DETAIL_METRES (a second, rotated sample at DETAIL_SECOND x that size), which brightens /
## darkens the albedo and tilts the normal between the scanned texel scale and the mesh – faded in
## by view distance (world units): none beyond DETAIL_FADE.y, full below DETAIL_FADE.x.
const DETAIL_METRES := 24.0
const DETAIL_SECOND := 0.3
const DETAIL_FADE := Vector2(4.0, 6.0)
const DETAIL_SIZE := 128
const DETAIL_PERIODS: Array[int] = [4, 8, 16, 32]
const DETAIL_SEED := 1341
const DETAIL_NORMAL_STRENGTH := 3.0
## Texture array size when no quality switches are set (GraphicsQuality "terrain_texture_size").
const DEFAULT_TEXTURE_SIZE := 1024
## Linear albedo tint per ground layer (TerrainSplat order) towards the game's olive palette:
## a touch greener grass, olive instead of beige dry grass, darker forest-floor dirt, slightly
## greyer gravel and rock (the sources are warm brown).
## The far grass tone (TASK-217b, terrain_material.gdshaderinc grass_tone_*): the colour factor it
## pulls the grass ground towards, and by how much.
const GRASS_TONE_COLOUR := Vector3(0.9, 1.06, 0.86)
const GRASS_TONE_MIX := 0.5
const LAYER_TINTS: Array[Vector3] = [
	Vector3(1.0, 1.15, 1.0),
	Vector3(0.8, 1.0, 0.5),
	Vector3(0.42, 0.46, 0.4),
	Vector3(1.0, 1.0, 1.0),
	Vector3(0.9, 0.97, 1.05),
	Vector3(1.0, 1.15, 1.3),
	Vector3(0.85, 0.85, 0.8),
]
## Added to each 8-bit colour level so the truncating conversion keeps the intended level.
const COLOR_QUANT_BIAS := 0.25

## Generated once per run: the ground detail texture.
static var _detail: ImageTexture


## Adds the triangle surface of `arrays` with the per-vertex ground weights `weights`
## (TerrainSplat.LAYER_COUNT per vertex): layers 0-3 in ARRAY_COLOR, 4-6 in ARRAY_CUSTOM0
## (RGBA float: x = layer 4, y = layer 5, z = layer 6 soil; w stays free for TASK-035).
static func add_surface(mesh: ArrayMesh, arrays: Array, weights: PackedFloat32Array) -> void:
	var packed := pack_weights(weights)
	arrays[Mesh.ARRAY_COLOR] = packed[0]
	arrays[Mesh.ARRAY_CUSTOM0] = packed[1]
	var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)


## The ground weights as add_surface stores them: [PackedColorArray (layers 0-3),
## PackedFloat32Array (custom0, 4 floats per vertex)]. Pure, so chunk plans run it on the worker
## threads (TerrainChunks).
static func pack_weights(weights: PackedFloat32Array) -> Array:
	var layers := TerrainSplat.LAYER_COUNT
	var count := weights.size() / layers
	var colors := PackedColorArray()
	colors.resize(count)
	var custom := PackedFloat32Array()
	custom.resize(count * 4)
	for v in count:
		var o := v * layers
		# Vertex colours are stored as 8-bit unorm (truncated): quantise the running sum so the
		# four channels together stay within half a step of their true sum.
		var q := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		var exact := 0.0
		var stored := 0.0
		for c in 4:
			exact += weights[o + c]
			var level := roundf(exact * 255.0)
			q[c] = (level - stored + COLOR_QUANT_BIAS) / 255.0
			stored = level
		colors[v] = Color(q[0], q[1], q[2], q[3])
		custom[v * 4] = weights[o + 4]
		custom[v * 4 + 1] = weights[o + 5]
		custom[v * 4 + 2] = weights[o + TerrainSplat.SOIL]
	return [colors, custom]


## Texture array size for the graphics quality switches `quality` (GraphicsQuality.features).
static func texture_size(quality: Dictionary) -> int:
	return quality.get("terrain_texture_size", DEFAULT_TEXTURE_SIZE)


## terrain.gdshader with the TerrainTextures arrays; anti-tiling and triplanar rock follow
## `quality` (GraphicsQuality.features).
static func material(quality: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	var started := Time.get_ticks_usec()
	material.shader = SceneGround.shader_of(SHADER)
	LoadTimeline.span("ground_shader", started, Time.get_ticks_usec())
	var maps := TerrainTextures.arrays(texture_size(quality))
	started = Time.get_ticks_usec()
	material.set_shader_parameter(&"albedo_height", maps["albedo_height"])
	material.set_shader_parameter(&"normal_rough_ao", maps["normal_rough_ao"])
	material.set_shader_parameter(&"layer_repeat", layer_repeats())
	material.set_shader_parameter(&"layer_repeat_far", layer_repeats(FAR_PATTERN_FACTOR))
	material.set_shader_parameter(&"scale_fade", SCALE_FADE)
	material.set_shader_parameter(&"detail_on", quality.get("terrain_detail", true))
	material.set_shader_parameter(&"detail_map", detail_texture())
	material.set_shader_parameter(&"detail_repeat", MapScale.to_units(DETAIL_METRES))
	material.set_shader_parameter(&"detail_second", DETAIL_SECOND)
	material.set_shader_parameter(&"detail_fade", DETAIL_FADE)
	material.set_shader_parameter(
		&"layer_tint", PackedVector3Array(LookPreset.layer_tints(LAYER_TINTS))
	)
	var anti_tiling: bool = quality.get("terrain_anti_tiling", true)
	material.set_shader_parameter(&"anti_tiling", anti_tiling)
	# The ground variants (TASK-250c) take the anti-tiling's second sample: the layer's second
	# photoscan at the old sample's far_scale x its real size (the same coarse mip, the same
	# cost), mixed by CropMaterial.variant_weights.
	material.set_shader_parameter(&"ground_variants", anti_tiling)
	material.set_shader_parameter(&"variant_repeat", variant_repeats())
	material.set_shader_parameter(&"variant_repeat_far", variant_repeats(FAR_PATTERN_FACTOR))
	LoadTimeline.span("ground_parameters", started, Time.get_ticks_usec())
	started = Time.get_ticks_usec()
	CropMaterial.bind_variants(material, CropCatalog.load_default(), maps["average_colors"])
	material.set_shader_parameter(&"triplanar", quality.get("terrain_triplanar", true))
	material.set_shader_parameter(&"water_level", TerrainSurface.WATER_SURFACE)
	LoadTimeline.span("crop_variants", started, Time.get_ticks_usec())
	return material


## Real water (TASK-223e): the beds darken under the water surface shader, not by their height
## over y = 0, so the ground shader's own bed darkening is switched off. The WaterField (built
## here once from the network) lets the ground draw the rivers its coarse mesh buries and the
## wet band along every shore.
static func set_water(material: ShaderMaterial, water: WaterTerrain) -> void:
	if water == null:
		return
	material.set_shader_parameter(&"water_level", -1000.0)
	var field := WaterField.shared(water)
	var textures := WaterField.shared_textures()
	var mpu := water.metres_per_unit
	material.set_shader_parameter(&"water_river", textures[0])
	material.set_shader_parameter(&"water_lake", textures[1])
	material.set_shader_parameter(&"water_levels", textures[2])
	material.set_shader_parameter(&"water_mouths", textures[3])
	material.set_shader_parameter(
		&"water_mouth_rect",
		Vector4(
			field.rect_m.position.x / mpu,
			field.rect_m.position.y / mpu,
			field.level_size.x * WaterField.LEVEL_TEXEL_M / mpu,
			field.level_size.y * WaterField.LEVEL_TEXEL_M / mpu
		)
	)
	material.set_shader_parameter(
		&"water_field_rect",
		Vector4(
			field.rect_m.position.x / mpu,
			field.rect_m.position.y / mpu,
			field.size.x * field.texel_m / mpu,
			field.size.y * field.texel_m / mpu
		)
	)
	material.set_shader_parameter(&"water_field_range", WaterField.RANGE_M)
	material.set_shader_parameter(&"water_units_per_m", 1.0 / mpu)
	material.set_shader_parameter(&"water_vertical", water.vertical)
	var banks := WaterBankSettings.shipped()
	material.set_shader_parameter(
		&"water_tol", Vector2(banks.ground_tol_m, banks.ground_tol_per_px_m)
	)
	var look := WaterLookSettings.shipped()
	material.set_shader_parameter(&"water_deep_color", look.river_deep)
	material.set_shader_parameter(&"water_shallow_color", look.river_shallow)
	material.set_shader_parameter(&"water_lake_color", look.lake_shallow)
	material.set_shader_parameter(&"water_reach_sky_share", look.reach_sky_share)
	var sky := LookPreset.water_sky()
	if not sky.is_empty():
		material.set_shader_parameter(&"water_sky_color", sky["color"])
		material.set_shader_parameter(&"water_sky_strength", sky["strength"])
	var scene := SceneGround.water()
	if scene != null:
		material.set_shader_parameter(&"scene_shore", WaterSurfaces.shore_values(scene))
		material.set_shader_parameter(&"scene_mud", scene.mud_color)
		material.set_shader_parameter(&"scene_sand", scene.sand_color)
		material.set_shader_parameter(&"scene_lake_water", scene.deep_color)
		material.set_shader_parameter(
			&"scene_lake_sky", WaterSurfaces.mean_sky(MoodAir.current(), scene)
		)
	material.set_shader_parameter(&"water_marsh_color", look.marsh_color)
	material.set_shader_parameter(&"water_marsh_strength", look.marsh_strength)
	material.set_shader_parameter(&"water_field_on", true)


## The cheaper paths of the ground where they do not show (TASK-242, LOW keeps the
## full material): the lake bed inset (`terrain_bed_inset_m`).
## TERRAIN_CHEAP_OFF=bed (tools/terrain_macro_debug.gd) switches it off for before / after runs.
static func set_cheap_ground(material: ShaderMaterial, quality: Dictionary) -> void:
	var inset := float(quality.get("terrain_bed_inset_m", -1.0))
	material.set_shader_parameter(&"bed_inset_m", inset)
	set_water_footprint_cap(material, quality)


## Keeps the water paint off the far land (GraphicsQuality "water_footprint_cap": share of the water
## field's range a pixel's footprint counts up to). Without the key the shader's own value stays.
static func set_water_footprint_cap(material: ShaderMaterial, quality: Dictionary) -> void:
	if quality.has("water_footprint_cap"):
		material.set_shader_parameter(
			&"water_footprint_cap_m", float(quality["water_footprint_cap"]) * WaterField.RANGE_M
		)


## The ground of the towns and villages (TASK-274e, TownGroundMap) of a terrain material at the
## texture size of `quality`; off for null.
static func set_town_ground(
	material: ShaderMaterial, map: TownGroundMap, quality: Dictionary
) -> void:
	var averages: Array[Color] = []
	if map != null:
		averages.assign(TerrainTextures.arrays(texture_size(quality))["average_colors"])
	TownGroundMap.apply(material, map, averages)


## The mean linear colour of every packed ground texture (TerrainTextures.FOLDERS) of the terrain
## material `ground`; empty for a material without them.
static func average_colors(ground: ShaderMaterial) -> Array[Color]:
	var averages: Array[Color] = []
	var maps := ground.get_shader_parameter(&"albedo_height") as Texture2DArray
	if maps != null and maps.get_layers() == TerrainTextures.FOLDERS.size():
		averages.assign(TerrainTextures.arrays(maps.get_width())["average_colors"])
	return averages


## World units per texture repeat of each ground layer: its real size (x `factor`) through
## MapScale.
static func layer_repeats(factor := 1.0) -> PackedFloat32Array:
	var repeats := PackedFloat32Array()
	for metres in TerrainTextures.SOURCE_METRES:
		repeats.append(MapScale.to_units(metres * factor))
	return repeats


## World units per texture repeat of each ground layer's second variant (TerrainTextures.VARIANTS):
## its real size (x `factor`) through MapScale.
static func variant_repeats(factor := 1.0) -> PackedFloat32Array:
	var repeats := PackedFloat32Array()
	for metres in TerrainTextures.VARIANT_METRES:
		repeats.append(MapScale.to_units(metres * factor))
	return repeats


## The ground detail texture (RGBA8, mipmapped): tangent-space normal (OpenGL) in RGB, height in A.
static func detail_texture() -> ImageTexture:
	if _detail == null:
		var heights := DetailTexture.height_map(DETAIL_SIZE, DETAIL_PERIODS, DETAIL_SEED)
		# The octave sum clusters around 0.5: stretch it to the full range (contrast).
		var low := 1.0
		var high := 0.0
		for h in heights:
			low = minf(low, h)
			high = maxf(high, h)
		for i in heights.size():
			heights[i] = (heights[i] - low) / maxf(high - low, 1e-6)
		var image := DetailTexture.normal_image(heights, DETAIL_SIZE, DETAIL_NORMAL_STRENGTH)
		image.clear_mipmaps()
		image.convert(Image.FORMAT_RGBA8)
		for y in DETAIL_SIZE:
			for x in DETAIL_SIZE:
				var c := image.get_pixel(x, y)
				c.a = heights[y * DETAIL_SIZE + x]
				image.set_pixel(x, y, c)
		image.generate_mipmaps()
		_detail = ImageTexture.create_from_image(image)
	return _detail


## Turns the farmland parcels of the shader on with the baked `parcels` (FieldParcels.bake) and
## the crop colours of LookPreset.fields(), or off for null (a map without fields).
## `quality` (GraphicsQuality.features): "crop_rows_max_m" (0 = none) caps how far the crop rows
## reach. The plant planners read the parcels' crop keep-off mask (TASK-217c) instead of
## resolving a kind per plant. "gpu_crops" (TASK-217d) also darkens
## the tramline strips of the crops (CropKind.tramline_m), the same ones the standing plants leave
## empty.
static func set_parcels(
	material: ShaderMaterial, parcels: ParcelMap, quality: Dictionary = {}
) -> void:
	var row_cap_m := float(quality.get("crop_rows_max_m", 0.0))
	material.set_shader_parameter(&"parcels_on", parcels != null)
	var edges := parcels.edges_texture() if parcels != null else null
	material.set_shader_parameter(&"parcel_edges_on", edges != null)
	material.set_shader_parameter(&"parcel_real", edges != null)
	if edges != null:
		material.set_shader_parameter(&"parcel_edges", edges)
		material.set_shader_parameter(&"parcel_mpp", parcels.metres_per_pixel)
		material.set_shader_parameter(
			&"parcel_balk_half_m",
			Vector4(
				0.0,
				RealParcels.balk_half_m(1),
				RealParcels.balk_half_m(2),
				RealParcels.balk_half_m(3)
			)
		)
	material.set_shader_parameter(&"cover_on", parcels != null and parcels.look != null)
	if parcels == null:
		return
	if parcels.look != null:
		var cover := parcels.look.cover
		var codes := Image.create_from_data(
			cover.width, cover.height, false, Image.FORMAT_R8, cover.cells()
		)
		material.set_shader_parameter(&"land_cover", ImageTexture.create_from_image(codes))
		material.set_shader_parameter(
			&"cover_frame", Vector4(cover.origin.x, cover.origin.y, cover.cell_size, 0.0)
		)
	var look := LookPreset.fields()
	var tables := crop_tables()
	var plant: PackedVector3Array = tables["plant"]
	var furrow: PackedVector3Array = tables["furrow"]
	var rows: PackedVector2Array = tables["rows"]
	var harvest: PackedVector3Array = tables["harvest"]
	var ground := PackedFloat32Array()
	var stripes := PackedVector2Array()
	var trams := PackedFloat32Array()
	var tram_on := bool(quality.get("gpu_crops", false))
	for k in FieldParcels.CROPS.size():
		var entry: Dictionary = look["balk"]
		if k in FieldParcels.CROP_KINDS:
			entry = look["crops"][FieldParcels.CROPS[k]]
		ground.append(1.0 if entry.get("ground_look", false) else 0.0)
		stripes.append(Vector2(entry.get("stripe_m", 0.0), entry.get("stripe_contrast", 0.0)))
		trams.append(float(entry.get("tramline_m", 0.0)) if tram_on else 0.0)
	# TASK-249: the ground under the standing crops takes their canopy's tone near the camera.
	material.set_shader_parameter(&"crop_canopy_on", tram_on)
	material.set_shader_parameter(&"crop_canopy", tables["canopy"])
	if tram_on:
		material.set_shader_parameter(&"crop_canopy_ramp", canopy_ramp_m(quality))
	material.set_shader_parameter(&"parcel_map", parcels.texture())
	var rect := parcels.rect_units()
	material.set_shader_parameter(
		&"parcel_rect",
		Vector4(rect.position.x, rect.position.y, 1.0 / rect.size.x, 1.0 / rect.size.y)
	)
	material.set_shader_parameter(&"metres_per_unit", MapScale.metres_per_unit)
	material.set_shader_parameter(&"crop_plant", plant)
	material.set_shader_parameter(&"crop_furrow", furrow)
	material.set_shader_parameter(&"crop_row", rows)
	material.set_shader_parameter(&"crop_stripe", stripes)
	material.set_shader_parameter(&"crop_tram", trams)
	if tram_on:
		var values := LookPreset.vegetation()
		material.set_shader_parameter(
			&"crop_tram_geometry", Vector2(values["crop_gauge_m"], values["crop_track_m"])
		)
		material.set_shader_parameter(&"crop_tram_dark", float(values["crop_tram_dark"]))
	_set_true_look(material, look, rect, harvest, ground, row_cap_m)
	material.set_shader_parameter(&"parcel_brightness", look["parcel_brightness"])
	material.set_shader_parameter(&"parcel_hue", look["parcel_hue"])
	material.set_shader_parameter(&"row_fade", Vector2(look["row_fade_from"], look["row_fade_to"]))
	# Same limit as the grass: ground steeper than GrassPlanner.MAX_SLOPE stays bare.
	var steep := 1.0 - 1.0 / sqrt(1.0 + GrassPlanner.MAX_SLOPE * GrassPlanner.MAX_SLOPE)
	material.set_shader_parameter(&"parcel_slope", Vector2(steep * 0.75, steep * 1.3))
	# the battle look: the fields' structure, readable from afar (TASK-350).
	var structure: bool = quality.get("scene_look", false)
	material.set_shader_parameter(&"fs_on", structure)
	material.set_shader_parameter(&"fs_grass_balk", structure and RealParcels.is_open_land(parcels))
	if structure:
		var catalog := CropCatalog.load_default()
		FieldStructure.bind(material, catalog)
		material.set_shader_parameter(
			&"fs_ground", Vector2(catalog.meadow_own_colour, catalog.field_detail_share)
		)
	if edges != null:
		# Real parcels (TASK-215b): strong own colours, only a little of the satellite's hue.
		var real_look := RealParcelLook.load_default()
		material.set_shader_parameter(&"crop_tint", real_look.crop_tint)
		material.set_shader_parameter(&"crop_saturation", real_look.crop_saturation)
		material.set_shader_parameter(&"parcel_satellite_hue", real_look.satellite_hue)


## The per-kind crop colours the terrain shader reads (FieldParcels.CROPS order, linear; a kind
## that is no crop takes the balk's): plant, furrow, harvest tone, rows (spacing m, plant share) and
## the canopy tone (TASK-249, CropKind.canopy_tone; white for a kind without plants). The standing
## crops read the same (CropPlantField: their blend target, CropPlantRules.ground_colour).
static func crop_tables() -> Dictionary:
	var look := LookPreset.fields()
	var catalog := CropCatalog.load_default()
	var plant := PackedVector3Array()
	var furrow := PackedVector3Array()
	var rows := PackedVector2Array()
	var harvest := PackedVector3Array()
	var canopy := PackedVector3Array()
	for k in FieldParcels.CROPS.size():
		var entry: Dictionary = look["balk"]
		if k in FieldParcels.CROP_KINDS:
			entry = look["crops"][FieldParcels.CROPS[k]]
		plant.append(_linear(entry["plant"]))
		furrow.append(_linear(entry["furrow"]))
		rows.append(Vector2(entry.get("spacing_m", 1000.0), entry.get("plant_frac", 1.0)))
		harvest.append(_linear(entry.get("harvest", entry["plant"])))
		var kind := catalog.get_kind(FieldParcels.CROPS[k])
		var tone := kind.canopy_tone if kind != null else Color.WHITE
		canopy.append(Vector3(tone.r, tone.g, tone.b))
	return {"plant": plant, "furrow": furrow, "rows": rows, "harvest": harvest, "canopy": canopy}


## Where the canopy tone of the ground under the crops ends (view distance in metres: full up to
## x, none from y on): beyond the crops' whole ring (its end and noise, VegetationRing), out to
## 2.5 x the ring end, so the plants always stand on the full tone. With the crops' mid band
## (TASK-251, "gpu_crops_far") full up to the band's reach, where its cards blend into the toned
## ground, and fading out by crop_far_tone_end_k x the reach (before the far macro texture's band,
## which bakes the ground without the tone).
static func canopy_ramp_m(quality: Dictionary) -> Vector2:
	var values := LookPreset.vegetation()
	var ring := VegetationRing.of("crop", values, quality, 0)
	var ramp := Vector2(ring.reach_m(), 2.5 * ring.to_m)
	if bool(quality.get("gpu_crops_far", false)):
		var reach := float(values["crop_far_range_m"])
		ramp = Vector2(
			maxf(ramp.x, reach), maxf(ramp.y, reach * float(values["crop_far_tone_end_k"]))
		)
	return ramp


## The real-scale farmland look of TASK-200 (CropLook twins). Distances in metres through
## MapScale.
static func _set_true_look(
	material: ShaderMaterial,
	look: Dictionary,
	rect: Rect2,
	harvest: PackedVector3Array,
	ground: PackedFloat32Array,
	row_cap_m := 0.0
) -> void:
	material.set_shader_parameter(&"crop_true", true)
	material.set_shader_parameter(&"crop_harvest", harvest)
	material.set_shader_parameter(&"crop_ground", ground)
	material.set_shader_parameter(&"crop_tint", look["tint"])
	material.set_shader_parameter(&"crop_saturation", look["saturation"])
	material.set_shader_parameter(&"harvest_share", look["harvest_share"])
	material.set_shader_parameter(&"row_distance_m", CropLook.row_distances(look, row_cap_m))
	# Per-parcel variation, headland, grass margin and entrance gaps (TASK-250b, CropCatalog).
	var catalog := CropCatalog.load_default()
	CropLook.bind_variation(material, catalog)
	# The per-crop materials (TASK-250c): surfaces, relief, irregularity, meadow tufts and flowers.
	CropMaterial.bind(material, catalog)
	var headland := MapScale.to_units(catalog.headland_m)
	material.set_shader_parameter(
		&"headland_uv", Vector2(headland / rect.size.x, headland / rect.size.y)
	)
	material.set_shader_parameter(&"headland_m", catalog.headland_m)
	material.set_shader_parameter(&"headland_tone", catalog.headland_tone)
	material.set_shader_parameter(&"headland_margin_m", catalog.margin_m)
	material.set_shader_parameter(&"margin_colour", _linear(catalog.margin_colour))
	material.set_shader_parameter(&"entrance_colour", _linear(catalog.entrance_colour))


static func _linear(color: Color) -> Vector3:
	var c := color.srgb_to_linear()
	return Vector3(c.r, c.g, c.b)


## Turns the far grass tone of a terrain material on (TASK-217b; every quality level, the GPU grass
## beyond its ring) with LookPreset.vegetation()'s ring. The tone ramps in from half the grass ring
## to beyond it.
static func set_grass_tone(material: ShaderMaterial) -> void:
	material.set_shader_parameter(&"grass_tone_on", true)
	var ramp := grass_tone_ramp_m()
	material.set_shader_parameter(
		&"grass_tone_ramp", Vector2(MapScale.to_units(ramp.x), MapScale.to_units(ramp.y))
	)
	material.set_shader_parameter(&"grass_tone_colour", GRASS_TONE_COLOUR)
	material.set_shader_parameter(&"grass_tone_mix", GRASS_TONE_MIX)
	material.set_shader_parameter(&"metres_per_unit", MapScale.metres_per_unit)


## Where the far grass tone ramps in (view distance in metres: none below x, full beyond y): from
## half the GPU grass ring to beyond it. The grass clumps blend into the same tone (TASK-249,
## grass_card.gdshaderinc grass_ground_colour).
static func grass_tone_ramp_m() -> Vector2:
	var ring := float(LookPreset.vegetation()["grass_range_m"])
	return Vector2(ring * 0.5, ring * 1.5)
