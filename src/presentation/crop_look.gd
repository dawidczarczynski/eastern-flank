class_name CropLook
extends RefCounted
## The real-scale farmland look of TASK-200 as GDScript twins of what
## assets/shaders/terrain.gdshader does per pixel (tested in tests/unit/test_crop_look.gd): the crop
## colour tinted towards the satellite colour layer, the row strength by camera distance, the
## headland strip. All distances in metres, values from LookPreset.fields(); colours linear unless
## noted.
## The per-parcel variation of TASK-250b (assets/shaders/parcel_variation.gdshaderinc, tested in
## tests/unit/test_parcel_variation.gd) uses the same 32-bit integer hash as the shader, values from
## the CropCatalog: tone / saturation shift, soil patches, tramlines, headland and entrance gaps.

## Where a point of a real parcel lies relative to its edge (edge_zone).
enum Zone { MARGIN, HEADLAND, FIELD }

## Hash salts and constants (parcel_variation.gdshaderinc PV_*).
const TONE_SALT := 0x2651
const SATURATION_SALT := 0x2652
const PATCH_SALT := 0x2653
const ENTRANCE_SALT := 0x2654
const MUL_A := 2654435761
const MUL_B := 2246822519
const ADD_B := 2135587861
const MIX_A := 739982445
const MIX_B := 695872825
const MASK := 0xFFFFFFFF
## Anti-aliasing tuning, not balance (parcel_variation.gdshaderinc PV_* twins): fade ratios of a
## patch octave (footprint / period), a tramline (footprint / track width), the grass margin
## (multiples of its width), the headland and entrance gaps (multiples of their size), and the
## share of the footprint a zone step is smoothed over on each side.
const AA_PATCH_FADE := Vector2(0.25, 0.5)
const AA_TRAM_FADE := Vector2(0.35, 0.7)
const AA_MARGIN_FADE := Vector2(2.0, 4.0)
const AA_STRIP_FADE := Vector2(0.5, 1.0)
const AA_EDGE := 0.5
## The edge kind code of a track edge (1 + ImportedMap.PARCEL_EDGE_TRACK), the only one with gaps.
const EDGE_TRACK := 2
## The real parcel's variation id is 7 bits (RealParcels.paint: green = id * 2 + osm bit).
const PARCEL_IDS := 128


## `crop` taken `strength` of the way towards `layer`'s hue at the crop's own luminance.
static func tinted(crop: Color, layer: Color, strength: float) -> Color:
	var target := SatelliteColour.hue(crop, layer)
	return Color(crop.r, crop.g, crop.b).lerp(target, strength)


## Row strength at a camera distance of `distance_m`: 1 below row_full_m, 0 from row_zero_m on
## (smooth between), so no row pattern is left to alias in the distance.
static func row_strength(distance_m: float, values: Dictionary) -> float:
	return 1.0 - smoothstep(values["row_full_m"], values["row_zero_m"], distance_m)


## The (full, zero) camera distances in metres of the crop rows: the preset's row_full_m /
## row_zero_m, with the zero distance capped at `cap_m` when that is > 0 (GraphicsQuality
## "crop_rows_max_m": LOW draws no rows beyond it, only the plain parcel colour). The full distance
## stays below the zero one so the shader's smoothstep keeps a ramp.
static func row_distances(values: Dictionary, cap_m := 0.0) -> Vector2:
	var zero := float(values["row_zero_m"])
	var full := float(values["row_full_m"])
	if cap_m > 0.0 and cap_m < zero:
		zero = cap_m
		full = minf(full, 0.5 * cap_m)
	return Vector2(full, zero)


## The headland brightness factor at `edge_distance_m` from a parcel edge (beyond its balk) for a
## pixel footprint of `foot_m` metres: the catalog's headland_tone inside the strip (headland_m
## wide), 1 outside; it fades out only where a pixel covers more than half the strip (no shimmer),
## not by camera distance, so the far macro bake (2 m texels) keeps it like the near ground.
static func headland_factor(edge_distance_m: float, foot_m: float, catalog: CropCatalog) -> float:
	if edge_distance_m >= catalog.headland_m:
		return 1.0
	return lerpf(1.0, catalog.headland_tone, headland_keep(foot_m, catalog))


## pv_headland_keep: the headland shows while a pixel covers under half the strip.
static func headland_keep(foot_m: float, catalog: CropCatalog) -> float:
	var h := catalog.headland_m
	return 1.0 - smoothstep(AA_STRIP_FADE.x * h, AA_STRIP_FADE.y * h, foot_m)


## pv_headland_weight: inside the headland strip, an anti-aliased step of the footprint's width.
static func headland_weight(edge_distance_m: float, foot_m: float, catalog: CropCatalog) -> float:
	var aa := AA_EDGE * foot_m
	var h := catalog.headland_m
	return 1.0 - smoothstep(h - aa, h + aa, edge_distance_m)


## The weight of the grass margin at `edge_distance_m` from a parcel edge for a pixel footprint of
## `foot_m` (the shader's margin_k): 1 inside margin_m, an anti-aliased step of the footprint's
## width, faded out where a pixel covers more than twice the margin.
static func margin_weight(edge_distance_m: float, foot_m: float, catalog: CropCatalog) -> float:
	var aa := AA_EDGE * foot_m
	var m := catalog.margin_m
	return (
		(1.0 - smoothstep(m - aa, m + aa, edge_distance_m))
		* (1.0 - smoothstep(AA_MARGIN_FADE.x * m, AA_MARGIN_FADE.y * m, foot_m))
	)


## The zone of a real parcel point `edge_distance_m` from its edge (beyond the balk): the grass
## margin, the headland with the turned rows, or the field.
static func edge_zone(edge_distance_m: float, catalog: CropCatalog) -> Zone:
	if edge_distance_m < catalog.margin_m:
		return Zone.MARGIN
	if edge_distance_m < catalog.headland_m:
		return Zone.HEADLAND
	return Zone.FIELD


## The coordinate (metres) the rows are measured across: in the headland the distance from the
## edge (rows along the edge, turned 90 degrees to those that end on it), else `across_m`.
static func row_across(across_m: float, edge_distance_m: float, catalog: CropCatalog) -> float:
	return edge_distance_m if edge_zone(edge_distance_m, catalog) == Zone.HEADLAND else across_m


## parcel_variation.gdshaderinc pv_hash: a 32-bit integer hash of (a, b) (both taken as uint32).
static func parcel_hash(a: int, b: int) -> int:
	var h := ((a & MASK) * MUL_A & MASK) ^ (((b & MASK) + ADD_B & MASK) * MUL_B & MASK)
	h ^= h >> 15
	h = h * MIX_A & MASK
	h ^= h >> 12
	h = h * MIX_B & MASK
	h ^= h >> 15
	return h


## pv_hash01: the hash as a float in [0, 1).
static func hash01(a: int, b: int) -> float:
	return float(parcel_hash(a, b) >> 8) / 16777216.0


## pv_parcel_shift: the (tone, saturation) shift of parcel `id`, each within the catalog's bound.
static func parcel_shift(id: int, catalog: CropCatalog) -> Vector2:
	return Vector2(
		(2.0 * hash01(id, TONE_SALT) - 1.0) * catalog.tone_shift,
		(2.0 * hash01(id, SATURATION_SALT) - 1.0) * catalog.saturation_shift
	)


## pv_apply_shift: linear colour `c` brightened by the tone shift, its saturation scaled by
## `saturation` x (1 + saturation shift).
static func apply_shift(c: Color, shift: Vector2, saturation := 1.0) -> Color:
	var v := Vector3(c.r, c.g, c.b) * (1.0 + shift.x)
	var lum := v.dot(Vector3(0.2126, 0.7152, 0.0722))
	var out := Vector3(lum, lum, lum).lerp(v, saturation * (1.0 + shift.y))
	return Color(out.x, out.y, out.z)


## pv_lattice: the value of lattice point `c` for `salt`, in [0, 1).
static func lattice(c: Vector2i, salt: int) -> float:
	return hash01(parcel_hash(c.x, c.y), salt)


## pv_value_noise: smooth value noise of period `period_m` at `p_m` (metres), in [0, 1].
static func value_noise(p_m: Vector2, period_m: float, salt: int) -> float:
	var q := p_m / period_m
	var i := q.floor()
	var f := q - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	var c := Vector2i(i)
	var a := lerpf(lattice(c, salt), lattice(c + Vector2i(1, 0), salt), f.x)
	var b := lerpf(lattice(c + Vector2i(0, 1), salt), lattice(c + Vector2i(1, 1), salt), f.x)
	return lerpf(a, b, f.y)


## pv_patch_factor: the brightness factor of the soil / moisture patches of parcel `id` at `p_m`
## (metres) for a pixel footprint of `foot_m`: 1 +- patch_amplitude, each octave faded out once the
## footprint covers a quarter of its period.
static func patch_factor(p_m: Vector2, id: int, foot_m: float, catalog: CropCatalog) -> float:
	var salt := PATCH_SALT + id * 2
	var periods := catalog.patch_periods_m
	var fine := 2.0 * value_noise(p_m, periods.x, salt) - 1.0
	var coarse := 2.0 * value_noise(p_m, periods.y, salt + 1) - 1.0
	fine *= 1.0 - smoothstep(AA_PATCH_FADE.x, AA_PATCH_FADE.y, foot_m / periods.x)
	coarse *= 1.0 - smoothstep(AA_PATCH_FADE.x, AA_PATCH_FADE.y, foot_m / periods.y)
	return 1.0 + catalog.patch_amplitude * lerpf(fine, coarse, catalog.patch_coarse_share)


## pv_tram_factor: the tramlines' brightness factor at `across_m` metres across the rows: a pair of
## tracks (`gauge_m` apart, `track_m` wide, plus a quarter of the row spacing `row_m` the plants
## leave empty) every `tram_m` metres at factor `dark`; where a track spans under ~2 px (`foot_m`)
## it fades to the tracks' mean. 1 everywhere when `tram_m` is 0 (no tramlines, e.g. meadow).
static func tram_factor(
	across_m: float,
	tram_m: float,
	row_m: float,
	gauge_m: float,
	track_m: float,
	dark: float,
	foot_m: float
) -> float:
	if tram_m <= 0.0:
		return 1.0
	var half_track := 0.5 * track_m + 0.25 * row_m
	var track_d := absf(fposmod(across_m + 0.5 * tram_m, tram_m) - 0.5 * tram_m)
	var in_track := (
		1.0 - smoothstep(half_track - foot_m, half_track + foot_m, absf(track_d - 0.5 * gauge_m))
	)
	var visible := 1.0 - smoothstep(AA_TRAM_FADE.x, AA_TRAM_FADE.y, foot_m / (2.0 * half_track))
	var mean := 1.0 - (1.0 - dark) * minf(4.0 * half_track / tram_m, 1.0)
	return lerpf(mean, lerpf(1.0, dark, in_track), visible)


## pv_entrance_offset: the distance (metres along a track edge with direction code `angle_code`)
## from `along_m` to the centre of parcel `id`'s entrance gap in its stretch, or 1e6 when the
## stretch has none.
static func entrance_offset(
	id: int, angle_code: int, along_m: float, catalog: CropCatalog
) -> float:
	var cell_m := catalog.entrance_cell_m
	var cell := floorf(along_m / cell_m)
	var key := parcel_hash(parcel_hash(id, angle_code), int(cell))
	if hash01(key, ENTRANCE_SALT) >= catalog.entrance_chance:
		return 1.0e6
	var centre := (cell + 0.25 + 0.5 * hash01(key, ENTRANCE_SALT + 1)) * cell_m
	return absf(along_m - centre)


## Whether `along_m` lies in a tractor entrance gap of parcel `id` (the gap's hard extent).
static func in_entrance(id: int, angle_code: int, along_m: float, catalog: CropCatalog) -> bool:
	return entrance_offset(id, angle_code, along_m, catalog) < 0.5 * catalog.entrance_m


## pv_entrance_weight: how much of an entrance gap's bare soil shows at `along_m` / `edge_m`
## metres along / from an edge of kind code `edge_kind` (only EDGE_TRACK has gaps) for a pixel
## footprint of `foot_m`: soft ends along the edge and at the headland depth, faded where a pixel
## covers half the smaller of the gap's width and depth.
static func entrance_weight(
	id: int,
	angle_code: int,
	along_m: float,
	edge_kind: int,
	edge_m: float,
	foot_m: float,
	catalog: CropCatalog
) -> float:
	if edge_kind != EDGE_TRACK:
		return 0.0
	var aa := AA_EDGE * foot_m
	var half_w := 0.5 * catalog.entrance_m
	var h := catalog.headland_m
	var size := minf(catalog.entrance_m, h)
	var offset := entrance_offset(id, angle_code, along_m, catalog)
	return (
		(1.0 - smoothstep(half_w - aa, half_w + aa, offset))
		* (1.0 - smoothstep(h - aa, h + aa, edge_m))
		* (1.0 - smoothstep(AA_STRIP_FADE.x * size, AA_STRIP_FADE.y * size, foot_m))
	)


## The centres (metres along the edge) of the entrance gaps of parcel `id` on a track edge with
## direction code `angle_code` running from `from_m` to `to_m` (gap centres inside it).
static func entrance_centres(
	id: int, angle_code: int, from_m: float, to_m: float, catalog: CropCatalog
) -> PackedFloat32Array:
	var centres := PackedFloat32Array()
	var cell_m := catalog.entrance_cell_m
	for cell in range(floori(from_m / cell_m), floori(to_m / cell_m) + 1):
		var key := parcel_hash(parcel_hash(id, angle_code), cell)
		if hash01(key, ENTRANCE_SALT) >= catalog.entrance_chance:
			continue
		var centre := (cell + 0.25 + 0.5 * hash01(key, ENTRANCE_SALT + 1)) * cell_m
		if centre >= from_m and centre <= to_m:
			centres.append(centre)
	return centres


## Binds the catalog's per-parcel variation to a material that includes
## parcel_variation.gdshaderinc (the terrain ground and the standing crops).
static func bind_variation(material: ShaderMaterial, catalog: CropCatalog) -> void:
	material.set_shader_parameter(
		&"pv_shift", Vector2(catalog.tone_shift, catalog.saturation_shift)
	)
	material.set_shader_parameter(&"pv_patch", catalog.patch_amplitude)
	material.set_shader_parameter(&"pv_patch_periods_m", catalog.patch_periods_m)
	material.set_shader_parameter(&"pv_patch_coarse", catalog.patch_coarse_share)
	material.set_shader_parameter(
		&"pv_entrance",
		Vector3(catalog.entrance_m, catalog.entrance_cell_m, catalog.entrance_chance)
	)


## The albedo of a parcel of the crop `kind_name` over the ground colour `ground`: the ground
## itself for the grass-look kinds (meadow, fallow), else the crop colour `crop`.
static func parcel_albedo(kind_name: StringName, ground: Color, crop: Color) -> Color:
	var entry: CropKind = CropCatalog.load_default().get_kind(kind_name)
	if entry != null and entry.ground_look:
		return ground
	return crop


## Linear luminance of an sRGB colour.
static func luminance(srgb: Color) -> float:
	return SatelliteColour.luma(srgb.srgb_to_linear())
