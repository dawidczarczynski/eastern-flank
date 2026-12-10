class_name ForestMantle
extends RefCounted
## The ragged, lighter mantle of a forest edge (TASK-253c; `true` VisualScale preset only).
##
## The outer band of a forest (LookPreset `mantle_band_m`, ~12 m) is not one dark wall: its inner
## boundary wanders by +- `mantle_jitter_m` along the edge (a value noise), and the trees in it
## are lighter, yellower and a little smaller, with fewer conifers and more birch. Everything is a
## pure function of the tree's own point and one map texture, so the same cell formulas as the
## forest fill (ForestFill, forest_cells.glsl, forest_impostor.gdshader) apply it on the GPU with
## no new draw:
##   cover  the stand mask averaged over COVER_BLOCK x COVER_BLOCK texels (three shrink_x2), read
##          bilinearly: at the edge of a straight forest it is 0.5 and rises to 1 at half a block
##          (~18 m) inside, so (cover - 0.5) x 2 x half a block is the depth below the edge;
##   depth  that value in world units (a solid cover = deeper than any band);
##   weight 1 on the edge, 0 inside the noisy boundary, blended over `mantle_soft_m`.
## The GLSL twin is forest_mantle.gdshaderinc (constants checked by tests/unit/test_forest_mantle).
## Change both together.

## Mask texels per cover texel side (3 x shrink_x2).
const COVER_BLOCK := 8
const COVER_SHRINKS := 3
## A cover at or above this is forest interior (no depth estimate).
const SOLID := 0.998
## Salt of the boundary noise (a stream of VegetationHash.value_noise of its own).
const NOISE_SALT := 0x4D41


## The mantle values of `v` (LookPreset.vegetation()) in world units, {} when there is none: any
## preset but `true`. Keys: band, jitter, soft, wavelength, value, hue, scale, conifer_cut, birch,
## half_box (the depth a solid cover stands for), margin.
static func settings(v: Dictionary) -> Dictionary:
	if not VisualScale.is_true_size() or float(v.get("mantle_band_m", 0.0)) <= 0.0:
		return {}
	return {
		"band": MapScale.to_units(float(v["mantle_band_m"])),
		"jitter": MapScale.to_units(float(v["mantle_jitter_m"])),
		"soft": MapScale.to_units(float(v["mantle_soft_m"])),
		"wavelength": MapScale.to_units(float(v["mantle_noise_m"])),
		"value": float(v["mantle_value"]),
		"hue": float(v["mantle_hue"]),
		"scale": float(v["mantle_scale"]),
		"conifer_cut": float(v["mantle_conifer_cut"]),
		"birch": float(v["mantle_birch"]),
		"half_box": 0.5 * float(COVER_BLOCK) / ForestFill.MASK_PER_UNIT,
		"margin": MapScale.to_units(float(v["mantle_margin_m"])),
	}


## The cover image of a stand mask (L8): the mask shrunk COVER_SHRINKS times (box averages).
static func cover_of(mask: Image) -> Image:
	var cover := mask.duplicate() as Image
	if cover.get_format() != Image.FORMAT_L8:
		cover.convert(Image.FORMAT_L8)
	for n in COVER_SHRINKS:
		cover.shrink_x2()
	return cover


## The bilinear cover at `p` (world XZ) of `cover` (texels per unit: MASK_PER_UNIT / COVER_BLOCK
## from `origin`, the fill area's corner), 0..1; the border texels repeat. Texel centres sit at
## (i + 0.5) / per_unit.
static func cover_at(cover: Image, origin: Vector2, p: Vector2, per_unit: float) -> float:
	var size := cover.get_size()
	var f := (p - origin) * per_unit - Vector2(0.5, 0.5)
	var i0 := Vector2i(f.floor())
	var t := f - f.floor()
	var x0 := clampi(i0.x, 0, size.x - 1)
	var x1 := clampi(i0.x + 1, 0, size.x - 1)
	var z0 := clampi(i0.y, 0, size.y - 1)
	var z1 := clampi(i0.y + 1, 0, size.y - 1)
	var a := cover.get_pixel(x0, z0).r
	var b := cover.get_pixel(x1, z0).r
	var c := cover.get_pixel(x0, z1).r
	var d := cover.get_pixel(x1, z1).r
	return lerpf(lerpf(a, b, t.x), lerpf(c, d, t.x), t.y)


## The depth below the forest edge (world units) a cover stands for.
static func depth_of(cover: float, half_box: float) -> float:
	if cover >= SOLID:
		return INF
	return maxf(cover - 0.5, 0.0) * 2.0 * half_box


## The depth of the band's inner boundary at a noise value in 0..1: band +- jitter.
static func boundary(noise: float, band: float, jitter: float) -> float:
	return band + jitter * (2.0 * noise - 1.0)


## The boundary noise (0..1) at (x, z).
static func noise(seed_value: int, x: float, z: float, wavelength: float) -> float:
	return VegetationHash.value_noise(seed_value, x, z, wavelength, NOISE_SALT)


## The weight 0..1 of the band at `depth` below the edge and boundary at `edge` (blended `soft`).
static func weight_of(depth: float, edge: float, soft: float) -> float:
	return 1.0 - smoothstep(edge - soft, edge + soft, depth)
