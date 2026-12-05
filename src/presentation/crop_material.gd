class_name CropMaterial
extends RefCounted
## The per-crop materials and the ground variants of TASK-250c as GDScript twins of
## assets/shaders/crop_material.gdshaderinc (tested in tests/unit/test_crop_material.gd), values
## from the CropCatalog (CropKind material fields). All distances in metres, rows along +x unless a
## function takes along / across coordinates.
## - Ground variants: the two photoscans of each ground layer (TerrainTextures.VARIANTS) mix by a
##   value noise of CropCatalog.variant_period_m (variant_weights; the weights sum to 1).
## - Crop surfaces: a photoscan per kind (TerrainTextures.CROP_SURFACES) modulates the crop colour
##   by its albedo over its mean (near and far keep the same mean), fading out by camera distance.
## - Irregularity: the rows wander across (row_jitter) and clods / straw / tufts vary the brightness
##   (clod_factor), both faded where a pixel covers them.
## - Relief: an asymmetric row profile (row_slope) tilts the normal, so a low sun lights one face of
##   a ridge and shades the other (lambert).
## - Meadow: olive / ochre tufts with darker hollows (tuft_factor) and white / pink flower specks
##   (flower_weight) that fade to their mean share.

## Hash salts (crop_material.gdshaderinc CM_*).
const VARIANT_SALT := 0x250C1
const SURFACE_SALT := 0x250C2
const JITTER_SALT := 0x250C3
const CLOD_SALT := 0x250C4
const TUFT_SALT := 0x250C5
const FLOWER_SALT := 0x250C6
## The lattice point is moved by this offset per salt unit (salt & 1023) before the float hash
## (CM_SALT_OFFSET).
const SALT_OFFSET := Vector2(41.3, 17.9)
## Shape constants, not balance (CM_* twins): the rows wander over this length along them; a
## clod / tuft octave fades between these footprint / cell ratios and the second octave is this
## share of the cell; tufts turn ochre between these noise values by this factor (and OCHRE_MEAN is
## the share of the ground they cover on average: the far value); flower specks sit one per
## FLOWER_CELL_M cell at most, FLOWER_RADIUS_M in radius, and fade between these footprint /
## diameter ratios.
const JITTER_ALONG_M := 1.6
const AA_GRAIN_FADE := Vector2(0.25, 0.5)
const GRAIN_FINE := 0.43
const OCHRE_BAND := Vector2(0.55, 0.8)
const OCHRE := Vector3(1.12, 1.0, 0.72)
const OCHRE_MEAN := 0.237
const FLOWER_CELL_M := 0.45
const FLOWER_RADIUS_M := 0.09
const AA_FLOWER_FADE := Vector2(0.5, 1.0)
## The sampled band of a crop surface scan along the rows (u start, width; mirrored back and forth
## when narrower than 1: the farm_furrows scan ends its furrows at a path across them), per
## TerrainTextures.CROP_SURFACES entry.
const SURFACE_BANDS: Array[Vector2] = [Vector2(0.2, 0.58), Vector2(0.0, 1.0), Vector2(0.0, 1.0)]

## One float32 slot: _f32 rounds through it.
static var _f32_buffer := PackedFloat32Array([0.0])


## cm_hash01: a lattice point's value in [0, 1) for `salt`: the float hash12 of the point moved by
## the salt (the shader's float32 maths gives the same values to float precision, not bit for bit:
## integer multiplies cost the target GPU four times a float one on every terrain pixel).
## Every step is rounded to float32 (_f32), as the shader computes.
static func hash01(c: Vector2i, salt: int) -> float:
	var s := float(salt & 1023)
	var px := _f32(_f32(c.x) + _f32(s * _f32(SALT_OFFSET.x)))
	var py := _f32(_f32(c.y) + _f32(s * _f32(SALT_OFFSET.y)))
	var k := _f32(0.1031)
	var a := _fract32(_f32(px * k))
	var b := _fract32(_f32(py * k))
	var e := a
	var add := _f32(33.33)
	var d := _f32(_f32(_f32(a * _f32(b + add)) + _f32(b * _f32(e + add))) + _f32(e * _f32(a + add)))
	a = _f32(a + d)
	b = _f32(b + d)
	e = _f32(e + d)
	return _fract32(_f32(_f32(a + b) * e))


## `x` rounded to float32.
static func _f32(x: float) -> float:
	_f32_buffer[0] = x
	return _f32_buffer[0]


static func _fract32(x: float) -> float:
	return _f32(x - floorf(x))


## cm_value_noise: smooth value noise of period `period_m` at `p_m`, in [0, 1].
static func value_noise(p_m: Vector2, period_m: float, salt: int) -> float:
	var q := p_m / period_m
	var i := q.floor()
	var f := q - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	var c := Vector2i(i)
	var a := lerpf(hash01(c, salt), hash01(c + Vector2i(1, 0), salt), f.x)
	var b := lerpf(hash01(c + Vector2i(0, 1), salt), hash01(c + Vector2i(1, 1), salt), f.x)
	return lerpf(a, b, f.y)


## cm_detail_keep: how much of the fine detail (row wander, clods, tufts, flowers) shows at camera
## distance `view_m`: 1 below CropCatalog.detail_fade_m.x, 0 (the shader skips the work, the mean
## stays) from .y on.
static func detail_keep(view_m: float, catalog: CropCatalog) -> float:
	return 1.0 - smoothstep(catalog.detail_fade_m.x, catalog.detail_fade_m.y, view_m)


## cm_variant_weight: the weight of the second variant at `p_m`: a value noise of `period_m`
## crossing over between the noise values `band`.
static func variant_weight(
	p_m: Vector2, period_m: float, band: Vector2, salt := VARIANT_SALT
) -> float:
	return smoothstep(band.x, band.y, value_noise(p_m, period_m, salt))


## The (first, second) variant weights of a ground layer at `p_m`; they sum to 1.
static func variant_weights(p_m: Vector2, catalog: CropCatalog) -> Vector2:
	var b := variant_weight(p_m, catalog.variant_period_m, catalog.variant_band)
	return Vector2(1.0 - b, b)


## cm_row_jitter: how far (metres, across) the rows wander at (`along_m`, `across_m`): a value noise
## stretched along the rows (JITTER_ALONG_M) over about three rows across, +- half `irregularity`
## of the row spacing.
static func row_jitter(
	along_m: float, across_m: float, spacing_m: float, irregularity: float
) -> float:
	var p := Vector2(along_m, across_m * JITTER_ALONG_M / (3.0 * spacing_m))
	return (
		(2.0 * value_noise(p, JITTER_ALONG_M, JITTER_SALT) - 1.0) * 0.5 * irregularity * spacing_m
	)


## cm_grain: two value-noise octaves (cell_m and GRAIN_FINE x cell_m) in [-1, 1], each faded out
## once the footprint `foot_m` covers a quarter of its cell (mean 0 far away).
static func grain(p_m: Vector2, cell_m: float, foot_m: float, salt: int) -> float:
	var fine_m := cell_m * GRAIN_FINE
	var coarse := 2.0 * value_noise(p_m, cell_m, salt) - 1.0
	var fine := 2.0 * value_noise(p_m, fine_m, salt + 1) - 1.0
	coarse *= 1.0 - smoothstep(AA_GRAIN_FADE.x, AA_GRAIN_FADE.y, foot_m / cell_m)
	fine *= 1.0 - smoothstep(AA_GRAIN_FADE.x, AA_GRAIN_FADE.y, foot_m / fine_m)
	return 0.6 * coarse + 0.4 * fine


## cm_clod_factor: the brightness factor of clods / straw / tufts, 1 +- `amplitude`.
static func clod_factor(p_m: Vector2, cell_m: float, amplitude: float, foot_m: float) -> float:
	return 1.0 + amplitude * grain(p_m, cell_m, foot_m, CLOD_SALT)


## The terrain material's plant share of the rows at `across_m` (rows `spacing_m` apart, plants
## `frac` of it wide) for a footprint of `foot_m`: 1 on a plant row, 0 in a furrow, faded to `frac`
## as a row spans under a pixel (row_fade: footprint / spacing ratios).
static func plant_share(
	across_m: float, spacing_m: float, frac: float, foot_m: float, row_fade := Vector2(0.3, 0.8)
) -> float:
	var ft := foot_m / spacing_m
	var dist := absf(fposmod(across_m / spacing_m, 1.0) - 0.5) * 2.0
	var edge := clampf(ft * 2.0, 0.03, 0.5)
	var plant := 1.0 - smoothstep(frac - edge, frac + edge, dist)
	return lerpf(plant, frac, smoothstep(row_fade.x, row_fade.y, ft))


## cm_row_slope: the slope (height per metre across) of the row ridges at `across_m`: ridges
## `relief` x the spacing high whose crest sits at 0.5 (1 + `asym`) of the period, so a larger
## asymmetry gives one long gentle face and one short steep one; faded like the rows.
static func row_slope(
	across_m: float,
	spacing_m: float,
	relief: float,
	asym: float,
	foot_m: float,
	row_fade := Vector2(0.3, 0.8)
) -> float:
	var t := fposmod(across_m / spacing_m, 1.0)
	var crest := 0.5 * (1.0 + asym)
	var slope := relief / crest if t < crest else -relief / (1.0 - crest)
	return slope * (1.0 - smoothstep(row_fade.x, row_fade.y, foot_m / spacing_m))


## Lambert shading of ground with the cross-row `slope` (height per metre across, the normal leans
## against it) under the unit `sun` direction (x across the rows, y up).
static func lambert(slope: float, sun: Vector2) -> float:
	var n := Vector2(-slope, 1.0).normalized()
	return maxf(n.dot(sun), 0.0)


## cm_sheen: the plant rows' crests gain `sheen` brightness against the mean plant share `frac`
## (zero mean over the rows).
static func sheen_factor(plant: float, frac: float, sheen: float) -> float:
	return 1.0 + sheen * (plant - frac)


## cm_tuft: the meadow's tuft colour factor at `p_m`: brightness 1 +- `amplitude` (darker hollows),
## ochre (OCHRE) where the coarse tuft noise is high; far away the ochre takes its mean share.
static func tuft_factor(p_m: Vector2, cell_m: float, amplitude: float, foot_m: float) -> Vector3:
	var g := grain(p_m, cell_m, foot_m, TUFT_SALT)
	var keep := 1.0 - smoothstep(AA_GRAIN_FADE.x, AA_GRAIN_FADE.y, foot_m / cell_m)
	var ochre_k := smoothstep(OCHRE_BAND.x, OCHRE_BAND.y, value_noise(p_m, cell_m, TUFT_SALT))
	ochre_k = lerpf(OCHRE_MEAN, ochre_k, keep)
	var tint := Vector3.ONE.lerp(OCHRE, ochre_k)
	return tint * (1.0 + amplitude * g)


## cm_flower: (weight, which colour 0 / 1) of the flower specks at `p_m`: one speck of
## FLOWER_RADIUS_M at a hashed place in each FLOWER_CELL_M cell the hash keeps (chance `share`);
## where a pixel covers half a speck it fades to the mean covered share.
static func flower_weight(p_m: Vector2, share: float, foot_m: float) -> Vector2:
	if share <= 0.0:
		return Vector2.ZERO
	var q := p_m / FLOWER_CELL_M
	var cell := Vector2i(q.floor())
	var mean := share * PI * FLOWER_RADIUS_M * FLOWER_RADIUS_M / (FLOWER_CELL_M * FLOWER_CELL_M)
	var visible := (
		1.0 - smoothstep(AA_FLOWER_FADE.x, AA_FLOWER_FADE.y, foot_m / (2.0 * FLOWER_RADIUS_M))
	)
	var pick := 1.0 if hash01(cell, FLOWER_SALT + 3) >= 0.5 else 0.0
	var speck := 0.0
	if hash01(cell, FLOWER_SALT) < share:
		var r := FLOWER_RADIUS_M / FLOWER_CELL_M
		var centre := (
			Vector2(cell)
			+ Vector2(r, r)
			+ (
				(1.0 - 2.0 * r)
				* Vector2(hash01(cell, FLOWER_SALT + 1), hash01(cell, FLOWER_SALT + 2))
			)
		)
		var d := (q - centre).length() * FLOWER_CELL_M
		var aa := 0.5 * foot_m
		speck = 1.0 - smoothstep(FLOWER_RADIUS_M - aa, FLOWER_RADIUS_M + aa, d)
	return Vector2(lerpf(mean, speck, visible), lerpf(0.5, pick, visible))


## The procedural part of a crop kind's material (what the shader adds besides the scan) as a
## linear luminance at `p_m` (rows along x) for a footprint of `foot_m`: the rows with their
## wander, the sheen of the crests, the clods / straw; for the meadow the tufts and flowers over a
## ground of the kind's colour. `rows_on`: the rows show (false: the plough's scan carries them).
static func luminance(kind: CropKind, p_m: Vector2, foot_m: float, rows_on := true) -> float:
	var plant_lum := SatelliteColour.luma(kind.colour.srgb_to_linear())
	if kind.ground_look:
		var tuft := tuft_factor(p_m, kind.irregularity_m, kind.irregularity, foot_m)
		var flower := flower_weight(p_m, kind.flower_share, foot_m)
		var c := kind.colour.srgb_to_linear()
		var ground := Vector3(c.r, c.g, c.b) * tuft
		var fa := kind.flower_colour.srgb_to_linear()
		var fb := kind.flower_colour_2.srgb_to_linear()
		var f := Vector3(fa.r, fa.g, fa.b).lerp(Vector3(fb.r, fb.g, fb.b), flower.y)
		var out := ground.lerp(f, flower.x)
		return SatelliteColour.luma(Color(out.x, out.y, out.z))
	var furrow_lum := SatelliteColour.luma(kind.furrow.srgb_to_linear())
	var across := p_m.y + row_jitter(p_m.x, p_m.y, kind.row_spacing_m, kind.irregularity)
	var plant := kind.plant_frac
	if rows_on:
		plant = plant_share(across, kind.row_spacing_m, kind.plant_frac, foot_m)
	var lum := (
		lerpf(furrow_lum, plant_lum, plant) * sheen_factor(plant, kind.plant_frac, kind.sheen)
	)
	return lum * clod_factor(p_m, kind.irregularity_m, kind.irregularity, foot_m)


## Binds the catalog's materials to a terrain material (terrain_material.gdshaderinc with
## crop_material.gdshaderinc), the per-kind arrays in FieldParcels.CROPS order (kinds the catalog
## lacks and the balk: no material). The scans' means come with bind_variants.
static func bind(material: ShaderMaterial, catalog: CropCatalog) -> void:
	var surface := PackedVector4Array()
	var relief := PackedVector4Array()
	var grain_data := PackedVector4Array()
	var flowers := PackedVector3Array()
	var flowers_2 := PackedVector3Array()
	var scan_rows := PackedFloat32Array()
	for k in FieldParcels.CROPS.size():
		var kind := catalog.get_kind(FieldParcels.CROPS[k])
		if kind == null or k == FieldParcels.Kind.BALK:
			surface.append(Vector4(-1.0, 1.0, 0.0, 0.0))
			relief.append(Vector4.ZERO)
			grain_data.append(Vector4(0.9, 0.0, 1.0, 0.0))
			flowers.append(Vector3.ONE)
			flowers_2.append(Vector3.ONE)
			scan_rows.append(0.0)
			continue
		var layer := -1.0
		if kind.surface != CropKind.Surface.NONE:
			layer = float(TerrainTextures.crop_surface_layer(kind.surface - 1))
		surface.append(Vector4(layer, kind.surface_m, kind.surface_strength, kind.surface_on_rows))
		relief.append(Vector4(kind.normal_strength, kind.relief, kind.shade_side, kind.sheen))
		grain_data.append(
			Vector4(kind.roughness, kind.irregularity, kind.irregularity_m, kind.flower_share)
		)
		flowers.append(_linear(kind.flower_colour))
		flowers_2.append(_linear(kind.flower_colour_2))
		scan_rows.append(1.0 if kind.scan_rows else 0.0)
	material.set_shader_parameter(&"crop_material_on", true)
	material.set_shader_parameter(&"crop_surface", surface)
	material.set_shader_parameter(&"crop_relief", relief)
	material.set_shader_parameter(&"crop_grain", grain_data)
	material.set_shader_parameter(&"crop_flower", flowers)
	material.set_shader_parameter(&"crop_flower_2", flowers_2)
	material.set_shader_parameter(&"crop_scan_rows", scan_rows)
	material.set_shader_parameter(&"crop_surface_fade_m", catalog.surface_fade_m)
	material.set_shader_parameter(&"crop_detail_fade_m", catalog.detail_fade_m)


## Binds the ground variants (all looks): the variants' noise, the gains that bring each variant's
## mean albedo to its base layer's (so the mix changes the structure, not the colour), and the crop
## surface scans' means and bands. `averages`: TerrainTextures.arrays()["average_colors"].
static func bind_variants(material: ShaderMaterial, catalog: CropCatalog, averages: Array) -> void:
	material.set_shader_parameter(&"cm_variant_period_m", catalog.variant_period_m)
	material.set_shader_parameter(&"cm_variant_band", catalog.variant_band)
	material.set_shader_parameter(&"variant_gain", PackedVector3Array(variant_gains(averages)))
	var means := PackedVector3Array()
	var bands := PackedVector2Array()
	for s in TerrainTextures.CROP_SURFACES.size():
		var layer := TerrainTextures.crop_surface_layer(s)
		var mean := Vector3(0.5, 0.5, 0.5)
		if layer < averages.size():
			var c: Color = averages[layer]
			mean = Vector3(maxf(c.r, 1e-3), maxf(c.g, 1e-3), maxf(c.b, 1e-3))
		means.append(mean)
		bands.append(SURFACE_BANDS[s])
	material.set_shader_parameter(&"crop_surface_mean", means)
	material.set_shader_parameter(&"crop_surface_band", bands)


## The per-channel gain of each ground layer's variant: base mean / variant mean, within
## [0.25, 4]; 1 where the averages are missing.
static func variant_gains(averages: Array) -> Array[Vector3]:
	var gains: Array[Vector3] = []
	for i in TerrainTextures.LAYERS.size():
		var v := TerrainTextures.variant_layer(i)
		if v >= averages.size():
			gains.append(Vector3.ONE)
			continue
		var base: Color = averages[i]
		var other: Color = averages[v]
		gains.append(
			Vector3(
				clampf(base.r / maxf(other.r, 1e-4), 0.25, 4.0),
				clampf(base.g / maxf(other.g, 1e-4), 0.25, 4.0),
				clampf(base.b / maxf(other.b, 1e-4), 0.25, 4.0)
			)
		)
	return gains


static func _linear(color: Color) -> Vector3:
	var c := color.srgb_to_linear()
	return Vector3(c.r, c.g, c.b)
