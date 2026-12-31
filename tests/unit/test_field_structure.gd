extends TestCase
## The structure inside the fields on ULTRA (TASK-350): FieldStructure, the GDScript twin of
## assets/shaders/field_structure.gdshaderinc, and its values in data/fields/crops.tres.

const INCLUDE := "res://assets/shaders/field_structure.gdshaderinc"
## Texel sizes of the far macro bake (TerrainMacro), which draws the fields beyond 600 m.
const BAKE_FOOT_M: Array[float] = [2.0, 4.0]
const ROWS := Vector2(0.8, 0.6)

static var _catalog: CropCatalog


func before_all() -> void:
	_catalog = CropCatalog.load_default()


func after_all() -> void:
	_catalog = null


func test_the_twin_has_the_constants_of_the_shader() -> void:
	var text := FileAccess.get_file_as_string(INCLUDE)
	var values := {
		"FS_ZONE_SALT": FieldStructure.ZONE_SALT,
		"FS_BAND_SALT": FieldStructure.BAND_SALT,
		"FS_SPOT_SALT": FieldStructure.SPOT_SALT,
		"FS_ZONE_OCTAVE": FieldStructure.ZONE_OCTAVE,
		"FS_WIDE": FieldStructure.WIDE,
		"FS_ZONE_GAIN": FieldStructure.ZONE_GAIN,
		"FS_PASS_GAIN": FieldStructure.PASS_GAIN,
		"FS_SPOT_EDGE": FieldStructure.SPOT_EDGE,
		"FS_FADE_FROM": FieldStructure.FADE.x,
		"FS_FADE_TO": FieldStructure.FADE.y,
		"FS_TABLE": FieldStructure.TABLE,
	}
	for name: String in values:
		var at := text.find("const float %s = " % name)
		assert_true(at >= 0, name)
		var shader := text.substr(at).get_slice("= ", 1).to_float()
		assert_true(absf(shader - float(values[name])) < 1e-6, name)


func test_every_crop_is_readable_in_the_far_bake() -> void:
	for kind in _catalog.kinds:
		for foot_m in BAKE_FOOT_M:
			var spread := _spread(kind, foot_m)
			assert_true(
				spread >= 0.06, "%s at %.0f m texels: %.3f" % [kind.kind_name, foot_m, spread]
			)


func test_a_field_keeps_its_mean_brightness() -> void:
	for kind in _catalog.kinds:
		var mean := 0.0
		# Over 4 km: a 400 m square may lie in one hollow.
		var values := _samples(kind, 2.0, 173.0)
		for v in values:
			mean += v / values.size()
		assert_true(absf(mean - 1.0) < 0.12, "%s: %.3f" % [kind.kind_name, mean])


func test_the_near_ground_and_the_bake_agree() -> void:
	for kind in _catalog.kinds:
		var near := _samples(kind, 0.1)
		var far := _samples(kind, 2.0)
		var worst := 0.0
		for i in near.size():
			worst = maxf(worst, absf(near[i] - far[i]))
		assert_true(worst < 0.03, "%s: %.3f" % [kind.kind_name, worst])


func test_nothing_is_left_where_a_pixel_covers_the_pattern() -> void:
	for kind in _catalog.kinds:
		var k := FieldStructure.factor(Vector2(321.0, 77.0), ROWS, kind, 5, 400.0)
		assert_true(k.is_equal_approx(Vector3.ONE), String(kind.kind_name))


func test_a_hollow_runs_on_through_the_neighbouring_field() -> void:
	# The soil takes no parcel: only the passes and the spots tell two fields of a kind apart.
	var kind := _catalog.get_kind(&"ploughed").duplicate() as CropKind
	kind.pass_contrast = 0.0
	kind.spot_from = 1.0
	for i in 20:
		var p := Vector2(37.0 * i, 91.0)
		assert_eq(
			FieldStructure.factor(p, ROWS, kind, 3, 0.1),
			FieldStructure.factor(p, ROWS, kind, 90, 0.1)
		)


func test_the_rows_may_point_either_way() -> void:
	# The terrain and the standing crops give the row direction with their own sign.
	for kind in _catalog.kinds:
		for dir: Vector2 in [ROWS, Vector2.RIGHT, Vector2.DOWN]:
			var a := FieldStructure.factor(Vector2(512.0, 240.0), dir, kind, 7, 0.1)
			var b := FieldStructure.factor(Vector2(512.0, 240.0), -dir, kind, 7, 0.1)
			assert_true(a.is_equal_approx(b), String(kind.kind_name))


func test_only_ultra_draws_the_structure() -> void:
	var parcels := ParcelMap.new()
	parcels.image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	for level: int in [GraphicsQuality.Level.HIGH, GraphicsQuality.Level.ULTRA]:
		var material := ShaderMaterial.new()
		material.shader = load("res://assets/shaders/terrain.gdshader")
		TerrainGround.set_parcels(material, parcels, GraphicsQuality.features(level))
		assert_eq(
			material.get_shader_parameter(&"fs_on"),
			level == GraphicsQuality.Level.ULTRA,
			str(level)
		)


func test_the_material_gets_the_soil_tones_of_every_kind() -> void:
	var material := ShaderMaterial.new()
	FieldStructure.bind(material, _catalog)
	var texture: Texture2D = material.get_shader_parameter(&"fs_tones")
	var image := texture.get_image()
	for kind in _catalog.kinds:
		var column := FieldParcels.CROPS.find(kind.kind_name)
		assert_true(image.get_pixel(column, 0).is_equal_approx(kind.moist_tone), "moist")
		assert_true(image.get_pixel(column, 1).is_equal_approx(kind.dry_tone), "dry")


func test_the_table_has_every_value_about_equally_often() -> void:
	var image := FieldStructure.table().get_image()
	assert_eq(image.get_size(), Vector2i(FieldStructure.TABLE, FieldStructure.TABLE))
	var low := 0
	for y in FieldStructure.TABLE:
		for x in FieldStructure.TABLE:
			low += int(image.get_pixel(x, y).g < 0.25)
	assert_true(absf(float(low) / (FieldStructure.TABLE * FieldStructure.TABLE) - 0.25) < 0.02)


## The luminance factors of a field of `kind` on a square of 24 x 24 points `step_m` apart.
func _samples(kind: CropKind, foot_m: float, step_m := 17.0) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for y in 24:
		for x in 24:
			var p := Vector2(x, y) * step_m + Vector2(1500.0, 800.0)
			var k := FieldStructure.factor(p, ROWS, kind, 41, foot_m)
			values.append(k.dot(Vector3(0.2126, 0.7152, 0.0722)))
	return values


## Standard deviation of the luminance factor in a field.
func _spread(kind: CropKind, foot_m: float) -> float:
	var values := _samples(kind, foot_m)
	var mean := 0.0
	for v in values:
		mean += v / values.size()
	var sum := 0.0
	for v in values:
		sum += (v - mean) * (v - mean) / values.size()
	return sqrt(sum)
