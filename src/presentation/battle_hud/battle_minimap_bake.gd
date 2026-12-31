class_name BattleMinimapBake
extends RefCounted
## The picture of roads, rivers and buildings over the minimap's land cover (TASK-346d), drawn once
## on a worker thread. The land cover itself is coloured by assets/shaders/minimap_cover.gdshader.
## Pure: no nodes; feature points are metres of the map, `bounds` is its rectangle in world units.

## Longest side of the picture: about twice the big map, so that thin lines survive being made
## smaller.
const LONGEST := 1056.0
const BUILDING := Color("#8aa3b5")
const ROAD := Color("#e4f1fb")
const WATER := Color("#0a2038")
## Opacity by road class (RoadClassStyle.class_id): main roads stand out, tracks and paths are left
## out.
const ROAD_ALPHA: Array[float] = [0.6, 1.0, 1.0, 0.85, 0.6, 0.0, 0.0]
## Pixels across: main roads (the classes in WIDE_CLASSES), other roads, the smallest building.
const WIDE := 3
const NARROW := 2
const WIDE_CLASSES: Array[int] = [1, 2]
const SMALLEST_HOUSE := 2


static func size_for(bounds: Rect2) -> Vector2i:
	var k := LONGEST / maxf(maxf(bounds.size.x, bounds.size.y), 0.001)
	return Vector2i((bounds.size * k).round()).max(Vector2i.ONE)


## RGBA8 pixels of `size`; any of the three sources may be null.
static func draw(
	roads: RoadGeometry,
	buildings: BuildingGeometry,
	water: WaterGeometry,
	bounds: Rect2,
	size: Vector2i
) -> PackedByteArray:
	var pixels := PackedByteArray()
	pixels.resize(size.x * size.y * 4)
	var per_metre := size.x / maxf(bounds.size.x, 0.001) / MapScale.metres_per_unit
	var frame := Transform2D(
		Vector2(per_metre, 0.0),
		Vector2(0.0, per_metre),
		-bounds.position * MapScale.metres_per_unit * per_metre
	)
	if water != null:
		_rivers(pixels, size, frame, per_metre, water)
	if buildings != null and buildings.has_data():
		_houses(pixels, size, frame, buildings)
	if roads != null and roads.has_data():
		_roads(pixels, size, frame, roads)
	return pixels


static func _rivers(
	pixels: PackedByteArray,
	size: Vector2i,
	frame: Transform2D,
	per_metre: float,
	water: WaterGeometry
) -> void:
	var points := frame * water.reach_points
	var first := 0
	for i in water.reach_sizes.size():
		var count := water.reach_sizes[i]
		var kind := water.reach_classes[i]
		var big := kind == WaterGeometry.ReachClass.RIVER or kind == WaterGeometry.ReachClass.CANAL
		if big:
			for k in range(first + 1, first + count):
				var width := maxi(1, roundi(water.reach_widths[k] * per_metre))
				_line(pixels, size, points[k - 1], points[k], WATER, width)
		first += count


static func _roads(
	pixels: PackedByteArray, size: Vector2i, frame: Transform2D, roads: RoadGeometry
) -> void:
	var points := frame * roads.run_points
	var first := 0
	for run in roads.run_count():
		var count := roads.run_sizes[run]
		var kind := clampi(roads.run_classes[run], 0, ROAD_ALPHA.size() - 1)
		if ROAD_ALPHA[kind] > 0.0:
			var ink := Color(ROAD, ROAD_ALPHA[kind])
			var width := WIDE if kind in WIDE_CLASSES else NARROW
			for k in range(first + 1, first + count):
				_line(pixels, size, points[k - 1], points[k], ink, width)
		first += count


## Each building as the box of its outer ring, at least SMALLEST_HOUSE wide.
static func _houses(
	pixels: PackedByteArray, size: Vector2i, frame: Transform2D, buildings: BuildingGeometry
) -> void:
	var points := frame * buildings.points
	var ring_counts := buildings.ring_counts
	var ring_sizes := buildings.ring_sizes
	var ring := 0
	var first := 0
	for i in ring_counts.size():
		var low := Vector2.INF
		var high := -Vector2.INF
		for k in range(first, first + ring_sizes[ring]):
			low = low.min(points[k])
			high = high.max(points[k])
		for r in ring_counts[i]:
			first += ring_sizes[ring]
			ring += 1
		var from := Vector2i(low.floor())
		var to := Vector2i(high.floor()).max(from + Vector2i.ONE * (SMALLEST_HOUSE - 1))
		for y in range(maxi(from.y, 0), mini(to.y, size.y - 1) + 1):
			for x in range(maxi(from.x, 0), mini(to.x, size.x - 1) + 1):
				_put(pixels, (y * size.x + x) * 4, BUILDING)


static func _line(
	pixels: PackedByteArray, size: Vector2i, from: Vector2, to: Vector2, ink: Color, width: int
) -> void:
	var view := Rect2(Vector2.ZERO, size).grow(width)
	if not view.has_point(from) and not view.has_point(to):
		return
	var steps := maxi(1, ceili(maxf(absf(to.x - from.x), absf(to.y - from.y))))
	var half := (width - 1) * 0.5
	for s in steps:
		var at := from.lerp(to, float(s) / steps) - Vector2(half, half)
		for dy in width:
			for dx in width:
				var x := floori(at.x) + dx
				var y := floori(at.y) + dy
				if x >= 0 and y >= 0 and x < size.x and y < size.y:
					_put(pixels, (y * size.x + x) * 4, ink)


## A stronger road or an opaque colour wins; pixels are not blended.
static func _put(pixels: PackedByteArray, at: int, ink: Color) -> void:
	if ink.a >= 1.0 or pixels[at + 3] <= ink.a8 or pixels[at + 3] == 255:
		pixels[at] = ink.r8
		pixels[at + 1] = ink.g8
		pixels[at + 2] = ink.b8
		pixels[at + 3] = ink.a8
