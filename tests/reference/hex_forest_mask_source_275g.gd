extends ForestMaskSource
## Frozen copy of the file of the same name in src/presentation/ at TASK-275g (before the GPU
## ribbon pass and the cheaper forest loops): the byte-equality reference of
## tests/unit/test_mask_segment_painter.gd. Do not edit; not used by the game.
## The transitional ForestMaskSource (TASK-189): forest where the hex tile is FOREST (so forests
## are hex-edged until TASK-108g's land-cover raster replaces this source), the tile-centre
## clearing (`clearing`, world units; where a unit stands) and the road and river ribbons widened
## by FeatureRibbonPlanner's clearance kept off. Hexes are filled row by row (Image.fill_rect),
## ribbons rasterised segment by segment near forest only: Suwałki takes ~0.1 s.
## With real water (`water`, a WaterNetwork in metres, ADR 0034) its rivers and lakes, widened by
## `water_margin` (world units), are kept off too: the hex river ribbons are only a rough line and
## the forest would otherwise stand in the real channels and lakes.

var clearing := 0.0
var water: WaterNetwork
var water_margin := 0.0


func _init(
	clearing_units: float = 0.0, water_network: WaterNetwork = null, margin_units: float = 0.0
) -> void:
	clearing = clearing_units
	water = water_network
	water_margin = margin_units


func build(map: TacticalMap, area: Rect2, per_unit: float) -> Dictionary:
	var grid := map.grid()
	var size := ForestMaskSource.mask_size(area, per_unit)
	var forest := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	var keep_off := PackedByteArray()
	keep_off.resize(size.x * size.y)
	var r := Hex.SIZE
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.FOREST:
			continue
		var w := Hex.to_world(c, r)
		_fill_hex(forest, Vector2(w.x, w.z), r, area, per_unit)
		if clearing > 0.0:
			_disc(keep_off, size, Vector2(w.x, w.z), clearing, area, per_unit)
	if FeatureRibbonPlanner.has_features(grid):
		for kind: FeatureRibbonPlanner.Kind in [
			FeatureRibbonPlanner.Kind.ROAD, FeatureRibbonPlanner.Kind.RIVER
		]:
			var lines := FeatureRibbonPlanner.lines(grid, kind)
			var halves := FeatureRibbonPlanner.half_widths(grid, kind)
			var reach_extra := FeatureRibbonPlanner.clearance(kind)
			for n in lines.size():
				var line: PackedVector2Array = lines[n]
				var widths: PackedFloat32Array = halves[n]
				for k in line.size() - 1:
					if not _near_forest(grid, (line[k] + line[k + 1]) * 0.5):
						continue
					var reach := maxf(widths[k], widths[k + 1]) + reach_extra
					_segment(keep_off, size, line[k], line[k + 1], reach, area, per_unit)
	_keep_off_water(keep_off, size, area, per_unit)
	return {
		"forest": forest,
		"keep_off": Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, keep_off),
	}


## Marks the texels over the real water (`water`): every reach segment out to its half width plus
## `water_margin`, the inside of every water polygon (even-odd, so islands keep their trees) and a
## `water_margin` band along its shores. Only the water over `area` is visited.
func _keep_off_water(
	keep_off: PackedByteArray, size: Vector2i, area: Rect2, per_unit: float
) -> void:
	if water == null:
		return
	var mpu := MapScale.metres_per_unit
	for reach in water.reaches:
		for i in reach.points.size() - 1:
			var a := reach.points[i] / mpu
			var b := reach.points[i + 1] / mpu
			var reach_units := maxf(reach.width[i], reach.width[i + 1]) * 0.5 / mpu + water_margin
			if area.grow(reach_units).intersects(Rect2(a, Vector2.ZERO).expand(b), true):
				_segment(keep_off, size, a, b, reach_units, area, per_unit)
	for body in water.bodies:
		var box := Rect2(body.box.position / mpu, body.box.size / mpu)
		if not area.grow(water_margin).intersects(box, true):
			continue
		var rings: Array[PackedVector2Array] = []
		for ring in body.rings:
			var scaled := PackedVector2Array()
			for p in ring:
				scaled.append(p / mpu)
			rings.append(scaled)
		_fill_rings(keep_off, size, rings, area, per_unit)
		if water_margin > 0.0:
			for ring in rings:
				var n := ring.size()
				for i in n:
					_segment(
						keep_off, size, ring[i], ring[(i + 1) % n], water_margin, area, per_unit
					)

	for mouth in water.mouths:
		_keep_off_marsh(keep_off, size, mouth, area, per_unit)


## Marks the texels of the open marsh round a mouth (WaterMouths.OPEN_MARSH, TASK-229): reeds and
## marsh ground, no trees.
func _keep_off_marsh(
	keep_off: PackedByteArray,
	size: Vector2i,
	mouth: WaterNetwork.Mouth,
	area: Rect2,
	per_unit: float
) -> void:
	var mpu := MapScale.metres_per_unit
	var radius := mouth.marsh_m * (1.0 + WaterMouths.MARSH_NOISE_SHARE) / mpu
	var centre := mouth.marsh_centre / mpu
	var lo := ((centre - Vector2.ONE * radius - area.position) * per_unit).floor()
	var hi := ((centre + Vector2.ONE * radius - area.position) * per_unit).ceil()
	for pz in range(maxi(int(lo.y), 0), mini(int(hi.y), size.y - 1) + 1):
		for px in range(maxi(int(lo.x), 0), mini(int(hi.x), size.x - 1) + 1):
			var c := area.position + (Vector2(px, pz) + Vector2(0.5, 0.5)) / per_unit
			if WaterMouths.marsh_of(mouth, c * mpu) >= WaterMouths.OPEN_MARSH:
				keep_off[pz * size.x + px] = 255


## Marks the texels whose centre lies inside `rings` (even-odd), scan line by scan line.
static func _fill_rings(
	bytes: PackedByteArray,
	size: Vector2i,
	rings: Array[PackedVector2Array],
	area: Rect2,
	per_unit: float
) -> void:
	var rows: Dictionary = {}
	for ring in rings:
		var count := ring.size()
		for i in count:
			var a := ring[i]
			var b := ring[(i + 1) % count]
			if a.y == b.y:
				continue
			var first := maxi(0, floori((minf(a.y, b.y) - area.position.y) * per_unit - 0.5))
			var last := mini(size.y - 1, ceili((maxf(a.y, b.y) - area.position.y) * per_unit))
			for pz in range(first, last + 1):
				var cz := area.position.y + (pz + 0.5) / per_unit
				if (a.y > cz) != (b.y > cz):
					if not rows.has(pz):
						rows[pz] = PackedFloat32Array()
					var xs: PackedFloat32Array = rows[pz]
					xs.append(a.x + (cz - a.y) / (b.y - a.y) * (b.x - a.x))
					rows[pz] = xs
	for pz: int in rows:
		var xs: PackedFloat32Array = rows[pz]
		xs.sort()
		for k in range(0, xs.size() - 1, 2):
			var x0 := maxi(0, ceili((xs[k] - area.position.x) * per_unit - 0.5))
			var x1 := mini(size.x - 1, ceili((xs[k + 1] - area.position.x) * per_unit - 0.5) - 1)
			for px in range(x0, x1 + 1):
				bytes[pz * size.x + px] = 255


## Marks the texels whose centre lies in the pointy-top hex at `centre` (size `r`).
static func _fill_hex(
	image: Image, centre: Vector2, r: float, area: Rect2, per_unit: float
) -> void:
	var size := image.get_size()
	var z0 := maxi(0, ceili((centre.y - r - area.position.y) * per_unit - 0.5))
	var z1 := mini(size.y - 1, floori((centre.y + r - area.position.y) * per_unit - 0.5))
	for pz in range(z0, z1 + 1):
		var dz := absf(area.position.y + (pz + 0.5) / per_unit - centre.y)
		var half := Hex.SQRT3 * 0.5 * r if dz <= r * 0.5 else Hex.SQRT3 * (r - dz)
		var x0 := maxi(0, ceili((centre.x - half - area.position.x) * per_unit - 0.5))
		var x1 := mini(size.x - 1, floori((centre.x + half - area.position.x) * per_unit - 0.5))
		if x1 >= x0:
			image.fill_rect(Rect2i(x0, pz, x1 - x0 + 1, 1), Color.WHITE)


static func _disc(
	bytes: PackedByteArray,
	size: Vector2i,
	centre: Vector2,
	radius: float,
	area: Rect2,
	per_unit: float
) -> void:
	_segment(bytes, size, centre, centre, radius, area, per_unit)


## Marks the texels whose centre lies within `reach` of segment a-b.
static func _segment(
	bytes: PackedByteArray,
	size: Vector2i,
	a: Vector2,
	b: Vector2,
	reach: float,
	area: Rect2,
	per_unit: float
) -> void:
	var lo := ((a.min(b) - Vector2.ONE * reach - area.position) * per_unit).floor()
	var hi := ((a.max(b) + Vector2.ONE * reach - area.position) * per_unit).ceil()
	var x0 := maxi(int(lo.x), 0)
	var z0 := maxi(int(lo.y), 0)
	var x1 := mini(int(hi.x), size.x - 1)
	var z1 := mini(int(hi.y), size.y - 1)
	var ab := b - a
	var length_squared := ab.length_squared()
	var reach_squared := reach * reach
	for pz in range(z0, z1 + 1):
		var cz := area.position.y + (pz + 0.5) / per_unit
		for px in range(x0, x1 + 1):
			var c := Vector2(area.position.x + (px + 0.5) / per_unit, cz)
			var t := 0.0
			if length_squared > 0.0:
				t = clampf((c - a).dot(ab) / length_squared, 0.0, 1.0)
			if c.distance_squared_to(a + ab * t) < reach_squared:
				bytes[pz * size.x + px] = 255


## Whether the tile at `p` or a neighbour is forest (only there the ribbons matter).
static func _near_forest(grid: HexGrid, p: Vector2) -> bool:
	var coord := Hex.from_world(Vector3(p.x, 0.0, p.y), Hex.SIZE)
	if grid.has_tile(coord) and grid.get_terrain(coord) == Terrain.Type.FOREST:
		return true
	for n in Hex.neighbors(coord):
		if grid.has_tile(n) and grid.get_terrain(n) == Terrain.Type.FOREST:
			return true
	return false
