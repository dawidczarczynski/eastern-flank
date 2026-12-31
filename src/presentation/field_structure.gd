class_name FieldStructure
extends RefCounted
## The structure inside a field on ULTRA (TASK-350): moist hollows and dry knolls of the soil,
## uneven passes along the rows and spots of lodged grain, gaps or tussocks. The GDScript twin of
## assets/shaders/field_structure.gdshaderinc and the binding of its values (CropKind, group
## Structure) to the terrain and the standing crops.

const ZONE_SALT := 1.0
const BAND_SALT := 11.0
const SPOT_SALT := 301.0
const SALT_STEP := Vector2(17.0, 41.0)
## Cells of the noise table along a side, and what its values are drawn from.
const TABLE := 256
const TABLE_SEED := 350
const FADE := Vector2(0.25, 0.5)
const TURN := Vector2(0.8192, 0.5736)
const ZONE_OCTAVE := 0.37
const WIDE := 2.7
const ZONE_GAIN := 2.8
const PASS_GAIN := 1.7
const SPOT_EDGE := 0.07

static var _bytes: PackedByteArray
static var _texture: ImageTexture


## Hands the values of every kind to `material`.
static func bind(material: ShaderMaterial, catalog: CropCatalog) -> void:
	var zones := PackedVector4Array()
	var spots := PackedVector4Array()
	var moist := PackedVector3Array()
	var dry := PackedVector3Array()
	for k in FieldParcels.CROPS.size():
		var kind := catalog.get_kind(FieldParcels.CROPS[k])
		if kind == null or k == FieldParcels.Kind.BALK:
			zones.append(Vector4(0.0, 1.0, 0.0, 1.0))
			spots.append(Vector4(1.0, 1.0, 1.0, 1.0))
			moist.append(Vector3.ONE)
			dry.append(Vector3.ONE)
			continue
		zones.append(Vector4(kind.soil_strength, kind.soil_m, kind.pass_contrast, kind.pass_m))
		spots.append(Vector4(kind.pass_length_m, kind.spot_from, kind.spot_m, kind.spot_tone))
		moist.append(Vector3(kind.moist_tone.r, kind.moist_tone.g, kind.moist_tone.b))
		dry.append(Vector3(kind.dry_tone.r, kind.dry_tone.g, kind.dry_tone.b))
	material.set_shader_parameter(&"fs_zone", zones)
	material.set_shader_parameter(&"fs_spot", spots)
	material.set_shader_parameter(&"fs_moist", moist)
	material.set_shader_parameter(&"fs_dry", dry)
	material.set_shader_parameter(&"fs_table", table())


## The lattice values of the noises (red and green, two noises), wrapping around.
static func table() -> ImageTexture:
	if _texture == null:
		_texture = ImageTexture.create_from_image(
			Image.create_from_data(TABLE, TABLE, false, Image.FORMAT_RG8, _values())
		)
	return _texture


static func _values() -> PackedByteArray:
	if _bytes.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = TABLE_SEED
		var bytes := PackedByteArray()
		bytes.resize(TABLE * TABLE * 2)
		for at in range(0, bytes.size(), 4):
			bytes.encode_u32(at, rng.randi())
		_bytes = bytes
	return _bytes


## fs_keep: how much of a pattern of `period_m` a pixel `foot_m` metres wide still shows.
static func keep(foot_m: float, period_m: float) -> float:
	return 1.0 - smoothstep(FADE.x, FADE.y, foot_m / period_m)


## fs_soil: -1 (moist) to 1 (dry) at `p_m` (metres).
static func soil(p_m: Vector2, size_m: float, foot_m: float) -> float:
	var bend := Vector2(
		_noise(p_m, 0.8 * size_m, ZONE_SALT), _noise(p_m, 0.8 * size_m, ZONE_SALT, 1)
	)
	var q := p_m + 0.4 * size_m * bend
	q = Vector2(TURN.x * q.x - TURN.y * q.y, TURN.y * q.x + TURN.x * q.y)
	var fine_m := ZONE_OCTAVE * size_m
	var z := 0.65 * _noise(q, size_m, ZONE_SALT + 2.0) * keep(foot_m, size_m)
	z += 0.35 * _noise(Vector2(q.y, q.x), fine_m, ZONE_SALT + 3.0) * keep(foot_m, fine_m)
	return clampf(ZONE_GAIN * z, -1.0, 1.0)


## fs_factor: the colour factor (linear) of the parcel `id` of `kind` at `p_m` (metres), its rows
## along `dir` (either way), for a pixel `foot_m` metres wide.
static func factor(p_m: Vector2, dir: Vector2, kind: CropKind, id: int, foot_m: float) -> Vector3:
	var k := Vector3.ONE
	if kind.soil_strength > 0.0:
		var z := soil(p_m, kind.soil_m, foot_m) * kind.soil_strength
		var tone := kind.moist_tone if z < 0.0 else kind.dry_tone
		k = k.lerp(Vector3(tone.r, tone.g, tone.b), absf(z))
	if kind.pass_contrast > 0.0:
		if dir.y < -1e-4 or (absf(dir.y) <= 1e-4 and dir.x < 0.0):
			dir = -dir
		var along := p_m.dot(dir) / kind.pass_length_m
		var across := p_m.dot(Vector2(-dir.y, dir.x))
		var salt := BAND_SALT + id * 2.0
		var wide_m := WIDE * kind.pass_m
		var narrow := _noise(Vector2(along, across / kind.pass_m), 1.0, salt)
		var wide := _noise(Vector2(along, across / wide_m), 1.0, salt + 1.0)
		var b := 0.5 * narrow * keep(foot_m, kind.pass_m) + 0.5 * wide * keep(foot_m, wide_m)
		k *= 1.0 + kind.pass_contrast * clampf(PASS_GAIN * b, -1.0, 1.0)
	if kind.spot_from < 1.0:
		var s := 0.5 + 0.5 * _noise(p_m, kind.spot_m, SPOT_SALT + id)
		var in_spot := smoothstep(kind.spot_from - SPOT_EDGE, kind.spot_from + SPOT_EDGE, s)
		k *= lerpf(1.0, kind.spot_tone, in_spot * keep(foot_m, kind.spot_m))
	return k


## fs_noise: smooth value noise in [-1, 1] from `channel` of the table.
static func _noise(p_m: Vector2, period_m: float, salt: float, channel := 0) -> float:
	var q := p_m / period_m
	var i := q.floor()
	var f := q - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	i += salt * SALT_STEP
	var x := int(i.x)
	var y := int(i.y)
	var a := lerpf(_cell(x, y, channel), _cell(x + 1, y, channel), f.x)
	var b := lerpf(_cell(x, y + 1, channel), _cell(x + 1, y + 1, channel), f.x)
	return 2.0 * lerpf(a, b, f.y) - 1.0


static func _cell(x: int, y: int, channel: int) -> float:
	return _values()[(posmod(y, TABLE) * TABLE + posmod(x, TABLE)) * 2 + channel] / 255.0
