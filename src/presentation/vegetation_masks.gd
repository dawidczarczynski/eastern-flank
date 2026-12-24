class_name VegetationMasks
extends RefCounted
## The map as textures for the GPU-placed vegetation layers (TASK-217a, ADR 0033): built once per
## map, at TEXEL_M metres per texel (converted with MapScale), over one world rectangle. Two L8
## images of the same layout:
##   habitat   a code per texel (Habitat): the land the plants grow on, and KEEP_OFF (255) where
##             nothing may stand – road and river ribbons with their clearance (bridges lie on
##             them), built-up land and open water. Painted in rising code order with max(), so
##             the stronger code wins where two overlap (keep-off over everything).
##   forest    the forest stand (ForestFill's mask: forest minus its clearings and ribbons),
##             box-blurred over ~FOREST_BLUR texels: 255 deep inside a forest, 0 far outside it,
##             in between within ~10 m of a forest edge or clearing.
## The shaders read the same texels as the GDScript references (ShrubRules), nearest filtering.
## The farmland parcels stay ParcelMap's own texture (the layers read it directly).
##
## Usage: VegetationMasks.from_map(grid, area, forest_fill, land_cover, parcels), or build(area,
## inputs) with synthetic inputs (tests). Pure and deterministic: the same inputs give the same
## bytes.

## RIPARIAN_* are the zones of the belt along real water (RiparianBelt, TASK-223g), the nearest to
## the water the largest code so that it wins where two belts overlap.
enum Habitat {
	MEADOW = 0,
	FIELD_EDGE = 1,
	HEATH = 2,
	BANK = 3,
	HEDGE = 4,
	RIPARIAN_OUTER = 5,
	RIPARIAN_MID = 6,
	RIPARIAN_NEAR = 7,
	KEEP_OFF = 255
}

## Flags on a habitat code (not on KEEP_OFF) from the land-cover raster: no real parcel
## (RealParcels, the parcel texel's blue > 0) lies here (CoverLook.allows_parcel: forest, water,
## villages, marsh), and no procedural strip parcel (only the FIELD cover carries them). The
## ParcelMap image itself is not clipped by the cover (ParcelMap.kind_at_metres does that per
## query), so the shrub rules read a crop texel only where the flag allows it.
## Marsh strength (WaterMouths.marsh_of) from which the land round a mouth is BANK (TASK-229).
const MARSH_BANK := 0.45
const NO_REAL_PARCEL := 128
const NO_STRIP_PARCEL := 64
const CODE_MASK := 63

## Texel size in metres (the task's limit is 4.5 m).
const TEXEL_M := 4.0
## The forest stand is averaged over blocks of this many texels (mipmapped, then bilinear): the
## edge band reaches ~1-2 blocks' half width (8-16 m) to both sides of a forest edge.
const FOREST_BLUR := 4
## Bands beyond a ribbon's clearance: the roadside scrub strip and the river bank.
const ROADSIDE_M := 6.0
const BANK_M := 15.0
## Belt blocks (texels per side) the parcel clipping visits.
const BELT_BLOCK := 16
## Keep-off radius around a data bridge beyond half its length (metres).
const BRIDGE_MARGIN_M := 3.0
## Half a texel's diagonal, in texels: how far from the water a texel centre may be and the
## texel still touch it.
const WATER_PAD_TEXELS := 0.71
## The belt margin's range beyond the belt's edge (metres) and the code of "no water near".
const MARGIN_RANGE_M := 8.0
const MARGIN_FAR := 255
## A parcel pixel is erased when its centre lies half its diagonal (this factor x the pixel size
## / 2) inside the belt: no part of it is left outside the shader's own cut.
const CLEAR_PIXEL_DIAGONAL := 1.41421356

var area := Rect2()
## Texels per world unit.
var per_unit := 1.0
var size := Vector2i.ONE
## The lake shores (ShoreField, TASK-223k): reeds in the shallows, lilies and alder carr in the
## shaders. Null without lakes.
var shore: ShoreField
var _habitat := PackedByteArray()
var _forest := PackedByteArray()
var _habitat_image: Image
var _forest_image: Image
var _textures: Array[ImageTexture] = []
var _shore_texture: ImageTexture
## 1 per BELT_BLOCK block that holds a belt texel (clear_parcels visits only those).
var _belt_blocks := PackedByteArray()
var _belt_stride := 0
## Per texel the signed distance to the riparian belt's outer edge (RiparianBelt, TASK-223g
## playtest fix): negative inside the belt and the water, 255 where no water lies within
## MARGIN_RANGE_M beyond the belt. Code = 127.5 + margin_m / MARGIN_RANGE_M x 127.5. The terrain
## shader reads it bilinearly to end the fields on a smooth line; clear_parcels erases the
## parcel pixels by it.
var _margin := PackedByteArray()
var _margin_image: Image
var _margin_texture: ImageTexture


## The masks of a map over `rect` (world units): ribbons from `grid`'s links, the forest stand of
## `fill` (or none), land cover from `land_cover` (a raster, or the hex types), hedges from
## `parcels` (the hedged balks of the strip parcels and the real parcels' hedge lines).
static func from_map(
	grid: HexGrid,
	rect: Rect2,
	fill: ForestFill,
	land_cover: LandCover,
	parcels: ParcelMap,
	water: WaterNetwork = null,
	shore_field: ShoreField = null,
	extra_hedges: Array[PackedVector2Array] = [],
	town: TownGroundMap = null
) -> VegetationMasks:
	var inputs := {"grid": grid, "cover": land_cover, "town": town}
	if water != null:
		inputs["water"] = water
	if shore_field != null:
		inputs["shore"] = shore_field
	if fill != null:
		inputs["forest"] = fill.mask_image()
		inputs["forest_area"] = fill.area
	inputs.merge(_ribbon_inputs(grid, town))
	inputs["hedges"] = _hedges(parcels, rect, extra_hedges)
	if grid != null:
		inputs["footprints"] = FeatureRibbonPlanner.footprints(grid)
	return build(rect, inputs)


## The masks of from_map when a worker thread painted the land cover and ribbons (`base`, make_base
## of the same grid, rect and cover) and the forest stand mask is known (`stand`, with `blurred`:
## blur_forest of it over `rect`): adds the hedges of `parcels` (and `extra_hedges`, world units:
## the tree lines of TASK-253b), the forest and the `footprints` of the embankments (TASK-301,
## FeatureRibbonPlanner.footprints: known only after the base was started). Painting is
## order-independent, so the bytes are those of from_map. Pure: safe on a worker thread.
## **Mutates `base` and returns that same object.**
static func complete(
	base: VegetationMasks,
	rect: Rect2,
	parcels: ParcelMap,
	stand: Image,
	blurred: Image,
	extra_hedges: Array[PackedVector2Array] = [],
	footprints := {}
) -> VegetationMasks:
	var inputs := {"forest": stand, "forest_area": rect, "forest_blurred": blurred}
	inputs["footprints"] = footprints
	inputs["hedges"] = _hedges(parcels, rect, extra_hedges)
	base._finish(inputs)
	return base


## The hedge lines of `parcels` over `rect` (none without parcels) and `extra` (world units).
static func _hedges(
	parcels: ParcelMap, rect: Rect2, extra: Array[PackedVector2Array]
) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if parcels != null:
		result = hedge_lines(parcels, rect)
	result.append_array(extra)
	return result


## The land cover and the ribbons of a map painted into a masks object (no forest, no hedges yet);
## pass it to `complete`. Pure, safe on a worker thread once the ribbon caches are filled.
static func make_base(
	grid: HexGrid,
	rect: Rect2,
	land_cover: LandCover,
	water: WaterNetwork = null,
	shore_field: ShoreField = null,
	gpu := false,
	town: TownGroundMap = null
) -> VegetationMasks:
	var inputs := {"grid": grid, "cover": land_cover, "gpu": gpu, "town": town}
	if water != null:
		inputs["water"] = water
	if shore_field != null:
		inputs["shore"] = shore_field
	inputs.merge(_ribbon_inputs(grid, town))
	var masks := VegetationMasks.new()
	masks._paint_base(rect, inputs)
	return masks


static func _ribbon_inputs(grid: HexGrid, town: TownGroundMap = null) -> Dictionary:
	var inputs := {}
	if grid != null and FeatureRibbonPlanner.has_features(grid):
		for kind: FeatureRibbonPlanner.Kind in [
			FeatureRibbonPlanner.Kind.ROAD, FeatureRibbonPlanner.Kind.RIVER
		]:
			var lines := FeatureRibbonPlanner.lines(grid, kind)
			var halves := FeatureRibbonPlanner.half_widths(grid, kind)
			var classes := PackedInt32Array()
			if town != null and kind == FeatureRibbonPlanner.Kind.ROAD:
				classes = FeatureRibbonPlanner.road_classes(grid)
			var list: Array = []
			for n in lines.size():
				if classes.is_empty():
					list.append([lines[n], halves[n]])
				else:
					list.append([lines[n], paved_halves(lines[n], halves[n], classes[n], town)])
			inputs["roads" if kind == FeatureRibbonPlanner.Kind.ROAD else "rivers"] = list
		# Railways keep plants off and have a herb verge like the roads (TASK-219b).
		var rails := FeatureRibbonPlanner.lines(grid, FeatureRibbonPlanner.Kind.RAIL)
		var rail_halves := FeatureRibbonPlanner.half_widths(grid, FeatureRibbonPlanner.Kind.RAIL)
		for n in rails.size():
			(inputs["roads"] as Array).append([rails[n], rail_halves[n]])
	return inputs


## `halves` of a road of `class_id` grown by the sidewalk, green strip and bays it may have in the
## town zone of each vertex of `line` (TASK-274b, TownPavingRules.reach_m): no plant grows on them.
static func paved_halves(
	line: PackedVector2Array, halves: PackedFloat32Array, class_id: int, town: TownGroundMap
) -> PackedFloat32Array:
	if town.ground == null or class_id < TownPavingRules.FIRST_CLASS:
		return halves
	if class_id > TownPavingRules.LAST_CLASS:
		return halves
	var rules := TownPavingRules.shipped()
	var out := halves.duplicate()
	for k in out.size():
		var zone := town.ground.zone_at(line[k] * town.metres_per_unit)
		out[k] += rules.reach_m(zone, class_id) / town.metres_per_unit
	return out


## The masks over `rect` from raw inputs (all optional):
##   "forest": Image (L8, 255 = forest stands) over "forest_area": Rect2;
##   "cover": LandCover (a raster; without one, "grid"'s hex types: URBAN / WATER keep-off,
##            MARSH bank);
##   "roads", "rivers": Array of [PackedVector2Array line, PackedFloat32Array half widths]
##            (world units, FeatureRibbonPlanner.lines / half_widths);
##   "hedges": Array[PackedVector2Array] (world units);
##   "footprints": {"lines", "half_widths"} (world units): keep-off under embankments;
##   "clearance": world units kept off beyond a ribbon's half width (FeatureRibbonPlanner);
##   "water": a WaterNetwork (metres): its water is keep-off, the riparian belt (RiparianBelt) is
##            painted along it and the hex-line "rivers" are dropped;
##   "shore": a ShoreField (the lake shores for the reed, lily and carr rules; kept, bound);
##   "town": a TownGroundMap: its hard ground (setts, slabs, asphalt, gravel) is keep-off.
static func build(rect: Rect2, inputs: Dictionary) -> VegetationMasks:
	var masks := VegetationMasks.new()
	masks._build(rect, inputs)
	return masks


func _build(rect: Rect2, inputs: Dictionary) -> void:
	_paint_base(rect, inputs)
	_finish(inputs)


## The land cover and the roads and rivers (the parts that need no parcels).
func _paint_base(rect: Rect2, inputs: Dictionary) -> void:
	area = rect
	per_unit = MapScale.metres_per_unit / TEXEL_M
	size = ForestMaskSource.mask_size(area, per_unit)
	shore = inputs.get("shore")
	_habitat = _cover_codes(inputs.get("cover"), inputs.get("grid"))
	_paint_town(inputs.get("town"))
	var clearance: float = inputs.get(
		"clearance", FeatureRibbonPlanner.clearance(FeatureRibbonPlanner.Kind.ROAD)
	)
	var roadside := MapScale.to_units(ROADSIDE_M)
	var bank := MapScale.to_units(BANK_M)
	var water: WaterNetwork = inputs.get("water")
	if inputs.get("gpu", false):
		# TASK-275g: the ribbons in one compute pass (MaskSegmentPainter: the same bytes).
		var painter := MaskSegmentPainter.new(area, per_unit, size)
		for entry: Array in inputs.get("roads", []):
			painter.add_line(
				entry[0],
				entry[1],
				clearance,
				Habitat.KEEP_OFF,
				clearance + roadside,
				Habitat.FIELD_EDGE
			)
		if water == null:
			for entry: Array in inputs.get("rivers", []):
				painter.add_line(
					entry[0], entry[1], clearance, Habitat.KEEP_OFF, clearance + bank, Habitat.BANK
				)
		_habitat = painter.paint(_habitat)
		if water != null:
			_paint_water(water)
		return
	for entry: Array in inputs.get("roads", []):
		_paint_line(
			entry[0],
			entry[1],
			clearance,
			Habitat.KEEP_OFF,
			clearance + roadside,
			Habitat.FIELD_EDGE
		)
	if water != null:
		_paint_water(water)
	else:
		for entry: Array in inputs.get("rivers", []):
			_paint_line(
				entry[0], entry[1], clearance, Habitat.KEEP_OFF, clearance + bank, Habitat.BANK
			)


## The hedges, the images and the forest stand (what is left once the base is painted).
func _finish(inputs: Dictionary) -> void:
	var half_texel := 0.5 / per_unit
	# A hedge is one texel wide on average (texel centres within half a texel of the line); the
	# line moves by a small odd fraction of a texel so that a line on a texel border never ties.
	var tie_break := Vector2(0.0131, 0.0173) / per_unit
	for line: PackedVector2Array in inputs.get("hedges", []):
		var moved := PackedVector2Array()
		for p in line:
			moved.append(p + tie_break)
		var widths := PackedFloat32Array()
		widths.resize(line.size())
		_paint_line(moved, widths, half_texel, Habitat.HEDGE, 0.0, Habitat.MEADOW)
	var footprints: Dictionary = inputs.get("footprints", {})
	if not footprints.is_empty():
		var room := FeatureRibbonPlanner.clearance(FeatureRibbonPlanner.Kind.EARTHWORK)
		for n in (footprints["lines"] as Array).size():
			_paint_line(
				footprints["lines"][n],
				footprints["half_widths"][n],
				room,
				Habitat.KEEP_OFF,
				room,
				Habitat.KEEP_OFF
			)
	_habitat_image = Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, _habitat)
	_forest_image = inputs.get("forest_blurred")
	if _forest_image == null:
		_forest_image = blur_forest(area, inputs.get("forest"), inputs.get("forest_area", Rect2()))
	_forest = _forest_image.get_data()


## The land-cover codes of every texel: URBAN / WATER keep-off, MARSH bank, SCRUB / BARE heath,
## the rest meadow. A raster is resized (nearest) onto the texels; without one, the hex types.
func _cover_codes(cover: LandCover, grid: HexGrid) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size.x * size.y)
	if cover != null and cover.has_raster():
		var cells := cover.cells()
		var codes := PackedByteArray()
		codes.resize(cells.size())
		var table := _cover_table()
		for k in cells.size():
			codes[k] = table[cells[k]]
		var raster := Image.create_from_data(
			cover.width, cover.height, false, Image.FORMAT_L8, codes
		)
		var world := cover.world_rect()
		var target := Vector2i(
			maxi(1, roundi(world.size.x * per_unit)), maxi(1, roundi(world.size.y * per_unit))
		)
		raster.resize(target.x, target.y, Image.INTERPOLATE_NEAREST)
		var base := Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, bytes)
		var at := Vector2i(((world.position - area.position) * per_unit).round())
		base.blit_rect(raster, Rect2i(Vector2i.ZERO, target), at)
		return base.get_data()
	if grid == null:
		return bytes
	var r := Hex.SIZE
	for c in grid.coords():
		var code := 0
		match grid.get_terrain(c):
			Terrain.Type.URBAN, Terrain.Type.WATER:
				code = Habitat.KEEP_OFF
			Terrain.Type.MARSH:
				code = Habitat.BANK
		if code != 0:
			var w := Hex.to_world(c, r)
			_fill_hex(bytes, Vector2(w.x, w.z), r, code)
	return bytes


## Keep-off over every texel the hard ground of `town` touches (TASK-274e): eight cells at a time.
func _paint_town(town: TownGroundMap) -> void:
	if town == null:
		return
	# Cell (0, 0)'s corner in texels: a cell reaches over two texels each way unless they align.
	var at := (town.origin - area.position) * per_unit
	var first := Vector2i((at + Vector2.ONE * 0.01).floor())
	var spread := Vector2i(1 if at.x - first.x > 0.01 else 0, 1 if at.y - first.y > 0.01 else 0)
	var cells := town.bytes()
	var town_size := town.size()
	@warning_ignore("integer_division")
	var words := town_size.x / 8
	# Whole words only: up to 7 texels at the masks' west and east edges stay as they were.
	var from := clampi(ceili(-first.x / 8.0), 0, words)
	@warning_ignore("integer_division")
	var to := clampi((size.x - first.x - 9) / 8 + 1, from, words)
	for cz in range(maxi(-first.y - spread.y, 0), mini(town_size.y, size.y - first.y)):
		var row := cz * town_size.x
		var target := (first.y + cz) * size.x + first.x
		for word in range(from, to):
			var hard := TownGroundMap.hard_bytes(cells.decode_u64(row + word * 8))
			if hard == 0:
				continue
			for dz in range(maxi(-first.y - cz, 0), mini(spread.y, size.y - 1 - first.y - cz) + 1):
				for dx in spread.x + 1:
					_pave(target + dz * size.x + word * 8 + dx, hard)


## Keep-off on the texels `at` + k where byte k of `hard` is 1.
func _pave(at: int, hard: int) -> void:
	_habitat.encode_u64(at, _habitat.decode_u64(at) | (hard * 255))


## `code` painted over the texel byte `old`: KEEP_OFF wins, else the larger code, the flags kept.
static func paint(old: int, code: int) -> int:
	if old == Habitat.KEEP_OFF or code == Habitat.KEEP_OFF:
		return Habitat.KEEP_OFF
	return (old & ~CODE_MASK) | maxi(old & CODE_MASK, code)


## The habitat code of a texel byte (without its flags).
static func code_of(value: int) -> int:
	return value if value == Habitat.KEEP_OFF else value & CODE_MASK


## LandCover.Kind -> habitat code and parcel flags (256 entries, unknown kinds meadow).
static func _cover_table() -> PackedByteArray:
	var table := PackedByteArray()
	table.resize(256)
	for kind in LandCover.KIND_COUNT:
		var flags := 0
		if (CoverLook.PARCEL_KINDS_MASK & (1 << kind)) == 0:
			flags |= NO_REAL_PARCEL
		if kind != LandCover.Kind.FIELD:
			flags |= NO_STRIP_PARCEL
		table[kind] = flags
	table[LandCover.Kind.URBAN] = Habitat.KEEP_OFF
	table[LandCover.Kind.WATER] = Habitat.KEEP_OFF
	table[LandCover.Kind.MARSH] |= Habitat.BANK
	table[LandCover.Kind.SCRUB] |= Habitat.HEATH
	table[LandCover.Kind.BARE] |= Habitat.HEATH
	return table


## Writes `code` into the texels whose centre lies in the pointy-top hex at `centre` (size r).
func _fill_hex(bytes: PackedByteArray, centre: Vector2, r: float, code: int) -> void:
	var z0 := maxi(0, ceili((centre.y - r - area.position.y) * per_unit - 0.5))
	var z1 := mini(size.y - 1, floori((centre.y + r - area.position.y) * per_unit - 0.5))
	for pz in range(z0, z1 + 1):
		var dz := absf(area.position.y + (pz + 0.5) / per_unit - centre.y)
		var half := Hex.SQRT3 * 0.5 * r if dz <= r * 0.5 else Hex.SQRT3 * (r - dz)
		var x0 := maxi(0, ceili((centre.x - half - area.position.x) * per_unit - 0.5))
		var x1 := mini(size.x - 1, floori((centre.x + half - area.position.x) * per_unit - 0.5))
		for px in range(x0, x1 + 1):
			bytes[pz * size.x + px] = paint(bytes[pz * size.x + px], code)


## Paints a polyline with per-point half widths: texels whose centre lies within half width +
## `inner` of it get `inner_code`, within half width + `outer` (if larger) `outer_code` (max()).
func _paint_line(
	line: PackedVector2Array,
	halves: PackedFloat32Array,
	inner: float,
	inner_code: int,
	outer: float,
	outer_code: int
) -> void:
	for k in line.size() - 1:
		var half := maxf(halves[k], halves[k + 1]) if halves.size() > k + 1 else 0.0
		var near := half + inner
		var far := maxf(near, half + outer)
		_paint_segment(line[k], line[k + 1], near, inner_code, far, outer_code)


func _paint_segment(
	a: Vector2, b: Vector2, near: float, near_code: int, far: float, far_code: int
) -> void:
	var lo := ((a.min(b) - Vector2.ONE * far - area.position) * per_unit).floor()
	var hi := ((a.max(b) + Vector2.ONE * far - area.position) * per_unit).ceil()
	var x0 := maxi(int(lo.x), 0)
	var z0 := maxi(int(lo.y), 0)
	var x1 := mini(int(hi.x), size.x - 1)
	var z1 := mini(int(hi.y), size.y - 1)
	var ab := b - a
	var length_squared := ab.length_squared()
	var near_squared := near * near
	var far_squared := far * far
	for pz in range(z0, z1 + 1):
		var cz := area.position.y + (pz + 0.5) / per_unit
		var row := pz * size.x
		for px in range(x0, x1 + 1):
			var c := Vector2(area.position.x + (px + 0.5) / per_unit, cz)
			var t := 0.0
			if length_squared > 0.0:
				t = clampf((c - a).dot(ab) / length_squared, 0.0, 1.0)
			var d := c.distance_squared_to(a + ab * t)
			if d < near_squared:
				_habitat[row + px] = paint(_habitat[row + px], near_code)
			elif d < far_squared:
				_habitat[row + px] = paint(_habitat[row + px], far_code)


## The water of `net` (metres): keep-off over the channels, the water polygons and the data
## bridges, and the riparian belt (RiparianBelt) round the channels and shores.
func _paint_water(net: WaterNetwork) -> void:
	_belt_stride = ceili(float(size.x) / BELT_BLOCK)
	_belt_blocks.resize(_belt_stride * ceili(float(size.y) / BELT_BLOCK))
	_margin.resize(size.x * size.y)
	_margin.fill(MARGIN_FAR)
	var mpu := MapScale.metres_per_unit
	var inside := area.grow(MapScale.to_units(RiparianBelt.RIVER_M.y + 100.0))
	for reach in net.reaches:
		var kind := RiparianBelt.kind_of_reach(reach.reach_class)
		for i in reach.points.size() - 1:
			var a := reach.points[i] / mpu
			var b := reach.points[i + 1] / mpu
			if not inside.has_point((a + b) * 0.5):
				continue
			var half_a := reach.width[i] * 0.5 / mpu
			var half_b := reach.width[i + 1] * 0.5 / mpu
			var width_m := maxf(reach.width[i], reach.width[i + 1])
			_paint_water_segment(a, b, half_a, half_b, kind, width_m)
	for body in net.bodies:
		var kind := (
			RiparianBelt.Kind.LAKE
			if body.kind == WaterGeometry.PolygonKind.STILL
			else RiparianBelt.Kind.RIVER
		)
		_fill_body(body, mpu)
		for ring in body.rings:
			var n := ring.size()
			for i in n:
				var a := ring[i] / mpu
				var b := ring[(i + 1) % n] / mpu
				if inside.has_point((a + b) * 0.5):
					_paint_water_segment(a, b, 0.0, 0.0, kind, RiparianBelt.AREA_WIDTH_M)
	for mouth in net.mouths:
		_paint_marsh(mouth, mpu)
	for crossing in net.crossings:
		if crossing.kind == WaterNetwork.CrossingKind.BRIDGE:
			var r := MapScale.to_units(maxf(crossing.length_m * 0.5, 6.0) + BRIDGE_MARGIN_M)
			var c: Vector2 = crossing.position / mpu
			_paint_segment(c, c, r, Habitat.KEEP_OFF, r, Habitat.KEEP_OFF)


## The marsh round a mouth (WaterMouths, TASK-229): the land where its strength reaches
## MARSH_BANK becomes BANK (reeds on any slope, bank scrub), over the riparian zones.
func _paint_marsh(mouth: WaterNetwork.Mouth, mpu: float) -> void:
	var radius := mouth.marsh_m * (1.0 + WaterMouths.MARSH_NOISE_SHARE) / mpu
	var centre := mouth.marsh_centre / mpu
	var lo := ((centre - Vector2.ONE * radius - area.position) * per_unit).floor()
	var hi := ((centre + Vector2.ONE * radius - area.position) * per_unit).ceil()
	for pz in range(maxi(int(lo.y), 0), mini(int(hi.y), size.y - 1) + 1):
		var row := pz * size.x
		for px in range(maxi(int(lo.x), 0), mini(int(hi.x), size.x - 1) + 1):
			var old := _habitat[row + px]
			if old == Habitat.KEEP_OFF:
				continue
			var c := area.position + (Vector2(px, pz) + Vector2(0.5, 0.5)) / per_unit
			if WaterMouths.marsh_of(mouth, c * mpu) >= MARSH_BANK:
				_habitat[row + px] = (old & ~CODE_MASK) | Habitat.BANK


## One piece of water (a reach segment with half widths `half_a` / `half_b` world units, or a
## shore edge with 0): keep-off inside the half width, the belt zones beyond it.
func _paint_water_segment(
	a: Vector2, b: Vector2, half_a: float, half_b: float, kind: RiparianBelt.Kind, width_m: float
) -> void:
	var mpu := MapScale.metres_per_unit
	var mid := (a + b) * 0.5 * mpu
	var n := RiparianBelt.noise(mid.x, mid.y)
	var belt_m := RiparianBelt.width_m(kind, width_m, n)
	var belt_field_m := RiparianBelt.width_m(kind, width_m, n, true)
	var belt := belt_m / mpu
	var margin_range := MARGIN_RANGE_M / mpu
	var far := maxf(half_a, half_b) + belt + margin_range + WATER_PAD_TEXELS / per_unit
	var lo := ((a.min(b) - Vector2.ONE * far - area.position) * per_unit).floor()
	var hi := ((a.max(b) + Vector2.ONE * far - area.position) * per_unit).ceil()
	var x0 := maxi(int(lo.x), 0)
	var z0 := maxi(int(lo.y), 0)
	var x1 := mini(int(hi.x), size.x - 1)
	var z1 := mini(int(hi.y), size.y - 1)
	var ab := b - a
	var length_squared := ab.length_squared()
	var half_diff := half_b - half_a
	# A texel is keep-off when its centre is within half its diagonal of the water, so that no
	# point of a texel that touches the water is left to the plants; the belt starts there.
	var pad := WATER_PAD_TEXELS / per_unit
	for pz in range(z0, z1 + 1):
		var cz := area.position.y + (pz + 0.5) / per_unit
		var row := pz * size.x
		for px in range(x0, x1 + 1):
			var c := Vector2(area.position.x + (px + 0.5) / per_unit, cz)
			var t := 0.0
			if length_squared > 0.0:
				t = clampf((c - a).dot(ab) / length_squared, 0.0, 1.0)
			var edge := c.distance_to(a + ab * t) - (half_a + half_diff * t) - pad
			if edge < 0.0:
				_habitat[row + px] = Habitat.KEEP_OFF
				_margin[row + px] = 0
				_belt_blocks[(pz / BELT_BLOCK) * _belt_stride + px / BELT_BLOCK] = 1
				continue
			if edge >= belt + margin_range:
				continue
			var old := _habitat[row + px]
			if old == Habitat.KEEP_OFF:
				continue
			var width := belt_field_m if (old & NO_STRIP_PARCEL) == 0 else belt_m
			var margin_m := edge * mpu - width
			var code := clampi(roundi(127.5 + margin_m / MARGIN_RANGE_M * 127.5), 0, MARGIN_FAR)
			if code < _margin[row + px]:
				_margin[row + px] = code
			if margin_m < 0.0:
				var zone := RiparianBelt.zone_of(edge * mpu, width)
				if zone != RiparianBelt.Zone.NONE:
					_habitat[row + px] = paint(old, Habitat.RIPARIAN_OUTER - 1 + zone)
				_belt_blocks[(pz / BELT_BLOCK) * _belt_stride + px / BELT_BLOCK] = 1


## Keep-off over the texels inside a water polygon (even-odd over its rings, so islands stay),
## scan line by scan line.
func _fill_body(body: WaterNetwork.Body, mpu: float) -> void:
	var rows: Array[PackedFloat32Array] = []
	rows.resize(size.y)
	for ring in body.rings:
		var count := ring.size()
		for i in count:
			var a := ring[i] / mpu
			var b := ring[(i + 1) % count] / mpu
			if a.y == b.y:
				continue
			var first := maxi(0, floori((minf(a.y, b.y) - area.position.y) * per_unit - 0.5))
			var last := mini(size.y - 1, ceili((maxf(a.y, b.y) - area.position.y) * per_unit))
			for pz in range(first, last + 1):
				var cz := area.position.y + (pz + 0.5) / per_unit
				if (a.y > cz) != (b.y > cz):
					rows[pz].append(a.x + (cz - a.y) / (b.y - a.y) * (b.x - a.x))
	for pz in size.y:
		var xs := rows[pz]
		if xs.size() < 2:
			continue
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var x0 := maxi(0, ceili((xs[k] - area.position.x) * per_unit - 0.5))
			var x1 := mini(size.x - 1, ceili((xs[k + 1] - area.position.x) * per_unit - 0.5) - 1)
			for px in range(x0, x1 + 1):
				_habitat[pz * size.x + px] = Habitat.KEEP_OFF
				_margin[pz * size.x + px] = 0


## Erases the parcels (`parcels`, ParcelMap) under the riparian belt: fields end at its outer edge.
## A parcel pixel goes when the belt margin (bilinear, like the terrain shader reads it) at its
## centre is below minus half the pixel's diagonal (all of it lies inside the belt); the shader
## cuts the rest of the way along the jittered line (RiparianBelt.cuts_field, never inside the
## belt's edge), so no stair step of pixels or texels is left. Only blocks that hold
## belt or water texels are visited. Call once after the parcels are baked, before they are drawn.
## `split` (TASK-303) shares the blocks between threads: the parts find the pixels, this thread
## erases them. Returns how many held a parcel.
func clear_parcels(parcels: ParcelMap, split: WorkSplit = null) -> int:
	if parcels == null or _belt_blocks.is_empty():
		return 0
	var parts := split if split != null else WorkSplit.new()
	var image := parcels.image
	var width := parcels.size_px().x
	var cleared := 0
	for part: PackedInt32Array in parts.bands(
		_belt_pixels.bind(parcels.origin_m, parcels.metres_per_pixel, parcels.size_px()),
		_belt_blocks.size(),
		_belt_stride
	):
		for i in part:
			var px := i % width
			var py := i / width
			if image.get_pixel(px, py).r > 0.0:
				cleared += 1
			image.set_pixel(px, py, Color(0.0, 0.0, 0.0))
	return cleared


## The pixels (y * width + x) of a parcel image (`origin` metres, `mpp` metres a pixel, `size_px`)
## that lie inside the belt in the blocks `from` .. `to` - 1; reads only. Blocks overlap by a pixel.
func _belt_pixels(
	from: int, to: int, origin: Vector2, mpp: float, size_px: Vector2i
) -> PackedInt32Array:
	var found := PackedInt32Array()
	var scale_m := MapScale.metres_per_unit
	var whole := Rect2i(Vector2i.ZERO, size_px)
	var block_units := float(BELT_BLOCK) / per_unit
	var slack := -CLEAR_PIXEL_DIAGONAL * mpp * 0.5
	for block in range(from, to):
		if _belt_blocks[block] == 0:
			continue
		var corner := (
			area.position
			+ (
				Vector2((block % _belt_stride) * BELT_BLOCK, (block / _belt_stride) * BELT_BLOCK)
				/ per_unit
			)
		)
		var first := Vector2i((((corner * scale_m) - origin) / mpp).floor())
		var end := Vector2i(
			((((corner + Vector2.ONE * block_units) * scale_m) - origin) / mpp).ceil()
		)
		var rect := Rect2i(first, end - first).intersection(whole)
		for py in range(rect.position.y, rect.end.y):
			for px in range(rect.position.x, rect.end.x):
				var at := (origin + (Vector2(px, py) + Vector2(0.5, 0.5)) * mpp) / scale_m
				if margin_at(at) < slack:
					found.append(py * size_px.x + px)
	return found


## The belt margin in metres at world (x, z) units: negative inside the belt and the water,
## MARGIN_RANGE_M and more where no water is near; bilinear over the texel centres (the GPU's
## linear filter with clamp-to-edge).
func margin_at(p: Vector2) -> float:
	if _margin.is_empty():
		return MARGIN_RANGE_M
	var f := (p - area.position) * per_unit - Vector2(0.5, 0.5)
	var x0 := floori(f.x)
	var y0 := floori(f.y)
	var u := f.x - x0
	var v := f.y - y0
	var top := lerpf(_margin_code(x0, y0), _margin_code(x0 + 1, y0), u)
	var bottom := lerpf(_margin_code(x0, y0 + 1), _margin_code(x0 + 1, y0 + 1), u)
	return (lerpf(top, bottom, v) - 127.5) / 127.5 * MARGIN_RANGE_M


func _margin_code(x: int, y: int) -> int:
	return _margin[clampi(y, 0, size.y - 1) * size.x + clampi(x, 0, size.x - 1)]


## The belt margin as an L8 image (one texel per habitat texel); null without water.
func margin_image() -> Image:
	if _margin.is_empty():
		return null
	if _margin_image == null:
		_margin_image = Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, _margin)
	return _margin_image


## Gives the terrain material the belt margin so that its fields end on a smooth line: the
## texture, its rect (x, z, 1 / width, 1 / height in world units) and the shader range. Main thread.
func bind_belt(material: ShaderMaterial) -> void:
	var image := margin_image()
	if image == null:
		return
	if _margin_texture == null:
		_margin_texture = ImageTexture.create_from_image(image)
	material.set_shader_parameter(&"belt_margin", _margin_texture)
	material.set_shader_parameter(
		&"belt_rect",
		Vector4(area.position.x, area.position.y, 1.0 / area.size.x, 1.0 / area.size.y)
	)
	material.set_shader_parameter(&"belt_range_m", MARGIN_RANGE_M)
	material.set_shader_parameter(&"belt_jitter_m", RiparianBelt.FIELD_JITTER_M)
	material.set_shader_parameter(
		&"belt_noise_freq", MapScale.metres_per_unit / RiparianBelt.FIELD_JITTER_WAVELENGTH_M
	)
	material.set_shader_parameter(&"belt_on", true)


## The forest stand on the texels (nearest), averaged over FOREST_BLUR-texel blocks and
## stretched back bilinearly; all 0 without a forest image.
static func blur_forest(rect: Rect2, forest: Image, forest_area: Rect2) -> Image:
	var texels_per_unit := MapScale.metres_per_unit / TEXEL_M
	var full := ForestMaskSource.mask_size(rect, texels_per_unit)
	var image := Image.create(full.x, full.y, false, Image.FORMAT_L8)
	if forest == null or not forest_area.has_area():
		return image
	var target := Vector2i(
		maxi(1, roundi(forest_area.size.x * texels_per_unit)),
		maxi(1, roundi(forest_area.size.y * texels_per_unit))
	)
	var stand := forest.duplicate() as Image
	if stand.get_format() != Image.FORMAT_L8:
		stand.convert(Image.FORMAT_L8)
	stand.resize(target.x, target.y, Image.INTERPOLATE_NEAREST)
	var at := Vector2i(((forest_area.position - rect.position) * texels_per_unit).round())
	image.blit_rect(stand, Rect2i(Vector2i.ZERO, target), at)
	var coarse := Vector2i(maxi(1, full.x / FOREST_BLUR), maxi(1, full.y / FOREST_BLUR))
	image.resize(coarse.x, coarse.y, Image.INTERPOLATE_TRILINEAR)
	image.resize(full.x, full.y, Image.INTERPOLATE_BILINEAR)
	return image


## The procedural strip parcels' hedges over `rect` (world units) as 40 m pieces at the balk
## centre line, where ScatterPlanner.plan_hedges planted its hedge items (same parcel and gap
## hashes: a hedge stands where the CPU hedge stood), plus the real parcels' hedge lines.
static func hedge_lines(parcels: ParcelMap, rect: Rect2) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	var scale_m := MapScale.metres_per_unit
	for line: PackedVector2Array in parcels.hedge_lines():
		var units := PackedVector2Array()
		for p in line:
			units.append(p / scale_m)
		result.append(units)
	var size_m := Vector2(parcels.size_px()) * parcels.metres_per_pixel
	var bounds := Rect2(parcels.origin_m, size_m)
	var within := Rect2(rect.position * scale_m, rect.size * scale_m)
	if not bounds.intersects(within):
		return result
	bounds = bounds.intersection(within)
	var step := ScatterPlanner.HEDGE_STEP_M
	var first := Vector2i((bounds.position / FieldParcels.BLOCK_M).floor())
	var last := Vector2i((bounds.end / FieldParcels.BLOCK_M).floor())
	for bx in range(first.x, last.x + 1):
		for bz in range(first.y, last.y + 1):
			for parcel: Dictionary in FieldParcels.parcels_of_block(bx, bz):
				var key: int = parcel["key"]
				var box: Rect2 = parcel["rect"]
				if (
					not box.intersects(bounds)
					or FieldParcels.unit_hash(key, 11, 0, 0) >= ScatterPlanner.HEDGE_CHANCE
				):
					continue
				var along_x: bool = parcel["along_x"]
				var v0 := box.position.x if along_x else box.position.y
				var v1 := box.end.x if along_x else box.end.y
				var across := (
					(box.position.y if along_x else box.position.x) + 0.5 * FieldParcels.BALK_M
				)
				for i in floori((v1 - v0) / step):
					if FieldParcels.unit_hash(key, 12, i, 3) < ScatterPlanner.HEDGE_GAP_CHANCE:
						continue
					var mid := v0 + (i + 0.5) * step
					var mx := mid if along_x else across
					var mz := across if along_x else mid
					if (
						parcels.kind_at_metres(mx, mz) != FieldParcels.Kind.BALK
						or parcels.is_real_at_metres(mx, mz)
					):
						continue
					var a := v0 + i * step
					var b := a + step
					var piece := PackedVector2Array()
					if along_x:
						piece.append(Vector2(a, across) / scale_m)
						piece.append(Vector2(b, across) / scale_m)
					else:
						piece.append(Vector2(across, a) / scale_m)
						piece.append(Vector2(across, b) / scale_m)
					result.append(piece)
	return result


## Habitat code at world (x, z) (KEEP_OFF outside the area), without the parcel flags.
func habitat_at(x: float, z: float) -> int:
	return code_of(texel_byte(x, z))


## The texel byte at world (x, z): habitat code and parcel flags (KEEP_OFF outside the area).
func texel_byte(x: float, z: float) -> int:
	var t := texel(x, z)
	if t.x < 0:
		return Habitat.KEEP_OFF
	return _habitat[t.y * size.x + t.x]


## Blurred forest stand (0-255) at world (x, z) (0 outside the area).
func forest_at(x: float, z: float) -> int:
	var t := texel(x, z)
	if t.x < 0:
		return 0
	return _forest[t.y * size.x + t.x]


## The texel of world (x, z), or (-1, -1) outside the area (as the shaders floor it).
func texel(x: float, z: float) -> Vector2i:
	var px := floori((x - area.position.x) * per_unit)
	var pz := floori((z - area.position.y) * per_unit)
	if px < 0 or pz < 0 or px >= size.x or pz >= size.y:
		return Vector2i(-1, -1)
	return Vector2i(px, pz)


## The world position (units) of the centre of `texel`.
func texel_centre(texel_index: Vector2i) -> Vector2:
	return area.position + (Vector2(texel_index) + Vector2(0.5, 0.5)) / per_unit


## Whether any texel over `rect` (world units) carries habitat `code`.
func has_code(rect: Rect2, code: int) -> bool:
	var lo := Vector2i(((rect.position - area.position) * per_unit).floor()).max(Vector2i.ZERO)
	var hi := Vector2i(((rect.end - area.position) * per_unit).ceil()).min(size)
	if hi.x <= lo.x or hi.y <= lo.y:
		return false
	var bytes := _habitat_image.get_region(Rect2i(lo, hi - lo)).get_data()
	for flags: int in [0, NO_STRIP_PARCEL, NO_REAL_PARCEL, NO_STRIP_PARCEL | NO_REAL_PARCEL]:
		if bytes.has(code | flags):
			return true
	return false


## Metres per texel at the current MapScale.
func texel_m() -> float:
	return MapScale.metres_per_unit / per_unit


func habitat_image() -> Image:
	return _habitat_image


func forest_image() -> Image:
	return _forest_image


## The shader inputs: both textures, the area and the texel scale (main thread).
func bind(material: ShaderMaterial) -> void:
	if _textures.is_empty():
		_textures = [
			ImageTexture.create_from_image(_habitat_image),
			ImageTexture.create_from_image(_forest_image)
		]
	material.set_shader_parameter(&"habitat", _textures[0])
	material.set_shader_parameter(&"forest_edge", _textures[1])
	material.set_shader_parameter(
		&"mask_area", Vector4(area.position.x, area.position.y, area.end.x, area.end.y)
	)
	material.set_shader_parameter(&"mask_per_unit", per_unit)
	if shore != null and shore.stamped > 0:
		var mpu := MapScale.metres_per_unit
		if _shore_texture == null:
			_shore_texture = ImageTexture.create_from_image(shore.image())
		material.set_shader_parameter(&"shore_map", _shore_texture)
		material.set_shader_parameter(
			&"shore_rect",
			Vector4(
				shore.rect_m.position.x / mpu,
				shore.rect_m.position.y / mpu,
				shore.rect_m.end.x / mpu,
				shore.rect_m.end.y / mpu
			)
		)
		material.set_shader_parameter(&"shore_texel", shore.texel_m / mpu)
		material.set_shader_parameter(&"shore_y_per_m", shore.y_per_m)
		material.set_shader_parameter(&"shore_on", true)
