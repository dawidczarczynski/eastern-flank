class_name FarShadowMap
extends RefCounted
## The GDScript reference of the baked far sun shadow (TASK-234, ADR 0036 decision 4): the same
## casters and march as assets/shaders/far_shadow_bake.glsl (which FarSunShadow runs on the GPU
## once per battle), for the tests and the GPU check (FAR_SHADOW_VERIFY=1). Pure data, no nodes.
##
## Casters: the lattice ground as drawn (TerrainLattice.mesh_height_at: two triangles a cell, no
## lower than the water surface) plus the canopy `lift` where the stand mask holds forest (nearest
## texel, as ForestFill._stands), and the buildings' roof tops (TASK-195a, nearest texel of the roof
## image) where they rise higher. A texel's light height is the height above which a point there
## sees the sun: max over the march towards the sun of (caster - distance x tan(elevation)), less
## the level's bias (one march step of rise plus BIAS_M, so a canopy top or a sun-facing slope does
## not shade itself); never lower than the level's floor (floor_height: FLOOR_M under the lowest
## caster), so a texel where nothing up-sun rises above the ray stays a finite height and the linear
## filter between it and a shading neighbour gives a one-texel ramp, not a lit fringe.

## The unbaked value (the shaders' dummy texture while the bake is off).
const NONE := -1.0e6
## How far under the lowest caster (metres) a texel with no caster up-sun sits.
const FLOOR_M := 10.0
## Extra height allowance of a receiver (metres) on top of one march step's rise.
const BIAS_M := 0.5
## Height ramp (metres) over which a receiver goes from the baked shadow to the sun.
const SOFT_M := 3.0
## The largest level side (texels): a wider area takes coarser texels.
const MAX_SIDE := 4096
## Most steps of one march.
const MAX_STEPS := 2048

## Lattice vertex heights (row-major, (cells + 1) per row), as ForestGround.image.
var heights := PackedFloat32Array()
var height_origin := Vector2.ZERO
var height_step := 1.0
var height_cells := Vector2i.ONE
var water_surface := -1.0e6
## The stand mask (L8, row-major) from `mask_origin`, `mask_per_unit` texels a unit; lift 0 = none.
var mask := PackedByteArray()
var mask_size := Vector2i.ZERO
var mask_origin := Vector2.ZERO
var mask_per_unit := 1.0
var lift := 0.0
## The source images (FarSunShadow uploads them for the GPU bake); mask_image null = no forest.
var height_image: Image
var mask_image: Image
## The buildings (TASK-195a): the top height (world units, NONE where none) per texel of an RF
## image from `roofs_origin`, `roofs_per_unit` texels a unit (nearest texel); null: no buildings.
var roofs := PackedFloat32Array()
var roofs_size := Vector2i.ZERO
var roofs_origin := Vector2.ZERO
var roofs_per_unit := 1.0
var roofs_image: Image
## Toward the sun, horizontal (unit) and tan(elevation).
var sun_xz := Vector2(1.0, 0.0)
var tan_elevation := 1.0


## The casters of a ForestGround-like height image (RF, `cells` + 1 vertices a side) and an L8
## stand mask (null: no forest), with the sun `toward_sun` (world, any length, above the horizon).
static func of(
	height_image: Image,
	origin: Vector2,
	step: float,
	cells: Vector2i,
	water: float,
	mask_image: Image,
	mask_from: Vector2,
	per_unit: float,
	canopy_lift: float,
	toward_sun: Vector3
) -> FarShadowMap:
	var map := FarShadowMap.new()
	map.height_image = height_image
	map.heights = height_image.get_data().to_float32_array()
	map.height_origin = origin
	map.height_step = step
	map.height_cells = cells
	map.water_surface = water
	if mask_image != null and canopy_lift > 0.0:
		map.mask_image = mask_image
		map.mask = mask_image.get_data()
		map.mask_size = mask_image.get_size()
		map.mask_origin = mask_from
		map.mask_per_unit = per_unit
		map.lift = canopy_lift
	map.set_sun(toward_sun)
	return map


## Adds the buildings' tops (an RF image, NONE where no building stands) as casters.
func set_roofs(image: Image, origin: Vector2, per_unit: float) -> void:
	roofs_image = image
	roofs = image.get_data().to_float32_array() if image != null else PackedFloat32Array()
	roofs_size = image.get_size() if image != null else Vector2i.ZERO
	roofs_origin = origin
	roofs_per_unit = per_unit


## The roof top at (x, z): the image's nearest texel, NONE off it or without buildings.
func roof(x: float, z: float) -> float:
	if roofs.is_empty():
		return NONE
	var tx := floori((x - roofs_origin.x) * roofs_per_unit)
	var tz := floori((z - roofs_origin.y) * roofs_per_unit)
	if tx < 0 or tz < 0 or tx >= roofs_size.x or tz >= roofs_size.y:
		return NONE
	return roofs[tz * roofs_size.x + tx]


## The roof image of buildings given as boxes (`corners`: 4 world XZ points each, counter- or
## clockwise; `tops`: top height, world units) over `rect` at `texel` (world units): each texel
## whose centre lies in a box holds its highest top, NONE elsewhere.
static func roof_image(
	rect: Rect2, texel: float, corners: PackedVector2Array, tops: PackedFloat32Array
) -> Image:
	var size := Vector2i((rect.size / texel).ceil()).max(Vector2i.ONE)
	var data := PackedFloat32Array()
	data.resize(size.x * size.y)
	data.fill(NONE)
	for b in tops.size():
		var box := corners.slice(b * 4, b * 4 + 4)
		var lo := box[0]
		var hi := box[0]
		for p in box:
			lo = lo.min(p)
			hi = hi.max(p)
		var first := Vector2i(((lo - rect.position) / texel - Vector2(0.5, 0.5)).ceil()).max(
			Vector2i.ZERO
		)
		var last := Vector2i(((hi - rect.position) / texel - Vector2(0.5, 0.5)).floor()).min(
			size - Vector2i.ONE
		)
		for j in range(first.y, last.y + 1):
			for i in range(first.x, last.x + 1):
				var c := rect.position + (Vector2(i, j) + Vector2(0.5, 0.5)) * texel
				if Geometry2D.is_point_in_polygon(c, box):
					var k := j * size.x + i
					data[k] = maxf(data[k], tops[b])
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RF, data.to_byte_array())


func set_sun(toward_sun: Vector3) -> void:
	var flat := Vector2(toward_sun.x, toward_sun.z)
	sun_xz = flat.normalized()
	tan_elevation = toward_sun.y / maxf(flat.length(), 1e-6)


## TerrainLattice.mesh_height_at (the bake shader's lattice_height).
func lattice_height(x: float, z: float) -> float:
	var fx := clampf((x - height_origin.x) / height_step, 0.0, float(height_cells.x))
	var fz := clampf((z - height_origin.y) / height_step, 0.0, float(height_cells.y))
	var i := mini(floori(fx), height_cells.x - 1)
	var j := mini(floori(fz), height_cells.y - 1)
	var u := fx - i
	var v := fz - j
	var row := height_cells.x + 1
	var ha := heights[j * row + i]
	var hb := heights[j * row + i + 1]
	var hc := heights[(j + 1) * row + i]
	var h: float
	if u + v <= 1.0:
		h = ha + u * (hb - ha) + v * (hc - ha)
	else:
		var hd := heights[(j + 1) * row + i + 1]
		h = hd + (1.0 - u) * (hc - hd) + (1.0 - v) * (hb - hd)
	return maxf(h, water_surface)


## The canopy lift at (x, z): `lift` on a forest texel of the stand mask, else 0.
func canopy(x: float, z: float) -> float:
	if lift <= 0.0:
		return 0.0
	var tx := floori((x - mask_origin.x) * mask_per_unit)
	var tz := floori((z - mask_origin.y) * mask_per_unit)
	if tx < 0 or tz < 0 or tx >= mask_size.x or tz >= mask_size.y:
		return 0.0
	return lift if mask[tz * mask_size.x + tx] >= 128 else 0.0


func caster(x: float, z: float) -> float:
	return maxf(lattice_height(x, z) + canopy(x, z), roof(x, z))


## The lowest and highest caster (lattice and water, plus the canopy on top).
func caster_span() -> Vector2:
	var low := INF
	var high := -INF
	for h in heights:
		low = minf(low, maxf(h, water_surface))
		high = maxf(high, maxf(h, water_surface))
	high += lift
	for top in roofs:
		high = maxf(high, top)
	return Vector2(low, high)


## The lowest light height a level bakes (world units): FLOOR_M under the lowest caster.
func floor_height(metres_per_unit: float) -> float:
	return caster_span().x - FLOOR_M / metres_per_unit


## March steps of `step` that cover the longest shadow the casters can throw.
func march_steps(step: float) -> int:
	var span := caster_span()
	var reach := (span.y - span.x) / maxf(tan_elevation, 0.05)
	return clampi(ceili(reach / step) + 1, 1, MAX_STEPS)


## The level's bias (world units): one step's rise plus BIAS_M.
func bias(step: float, metres_per_unit: float) -> float:
	return step * tan_elevation + BIAS_M / metres_per_unit


## The light height at (x, z): march of `steps` steps of `step`, less `level_bias`, at least
## `floor_y` (floor_height()).
func light_height(
	x: float, z: float, step: float, steps: int, level_bias: float, floor_y: float
) -> float:
	var result := floor_y
	for k in range(1, steps + 1):
		var d := k * step
		result = maxf(
			result, caster(x + sun_xz.x * d, z + sun_xz.y * d) - d * tan_elevation - level_bias
		)
	return result


## The level over `rect`: texels of `texel` (grown so a side has at most MAX_SIDE).
## {"origin": Vector2, "size": Vector2i, "texel": float}
static func level_of(rect: Rect2, texel: float) -> Dictionary:
	var size_texel := maxf(texel, maxf(rect.size.x, rect.size.y) / MAX_SIDE)
	var size := Vector2i((rect.size / size_texel).ceil()).max(Vector2i.ONE)
	return {"origin": rect.position, "size": size, "texel": size_texel}


## The light heights of a level (row-major), the march the shader runs.
func bake(level: Dictionary, metres_per_unit: float) -> PackedFloat32Array:
	var size: Vector2i = level["size"]
	var texel: float = level["texel"]
	var origin: Vector2 = level["origin"]
	var steps := march_steps(texel)
	var level_bias := bias(texel, metres_per_unit)
	var level_floor := floor_height(metres_per_unit)
	var out := PackedFloat32Array()
	out.resize(size.x * size.y)
	for j in size.y:
		for i in size.x:
			out[j * size.x + i] = light_height(
				origin.x + (i + 0.5) * texel,
				origin.y + (j + 0.5) * texel,
				texel,
				steps,
				level_bias,
				level_floor
			)
	return out


## far_shadow.gdshaderinc far_shadow_visibility for a receiver at `y` under `light_height`
## (`soft` the ramp, world units): 1 sees the sun.
static func visibility(y: float, light: float, soft: float) -> float:
	return smoothstep(0.0, 1.0, (y - light) / soft)


## far_shadow.gdshaderinc far_shadow_weight: the baked share at view depth `depth` over the
## hand-over band [from, to] (Godot's directional shadow fade: fade_start x max .. max).
static func band_weight(depth: float, from: float, to: float) -> float:
	return smoothstep(from, to, depth)
