class_name WaterBridges
extends RefCounted
## Bridge sites over the real water (TASK-223e, ADR 0034 decisions 1, 4), for Bridges.build:
## the bridges of the data (WaterNetwork crossings, TASK-223b; the OSM deck length is the span, at
## least the water they cross plus an abutment each side) and every drawn road centreline that
## crosses a reach without one (span = the water along the road + abutments, as BridgeSites).
## A fixed deck clearance above the reach's surface is Bridges' job. Pure and static.

## Road tiles of the clearance index per worker block of `_road_sites`.
const TILE_BLOCK := 64


## Site dictionaries as BridgeSites.find: {position (world XZ), direction (unit, along the road),
## span_m, water_m, width_m}. `threads`: the road crossings are searched on the WorkerThreadPool.
static func sites(grid: HexGrid, water: WaterTerrain, threads := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if water == null:
		return result
	var net := water.network
	var mpu := water.metres_per_unit
	var real_roads := RoadRibbons.active(grid)
	result = data_sites(net, mpu)
	for site in _road_sites(grid, net, mpu, threads):
		if not BridgeSites.overlaps(result, site):
			result.append(site)
	if real_roads:
		# The deck ends meet the real-road ribbon height (RoadRibbons), not the hex ribbon's.
		for site in result:
			site["road_lift_m"] = RoadRibbons.BASE_LIFT_M
	return result


## The sites of the data bridges (WaterNetwork crossings), in crossing order, a deck that would
## overlap one kept before dropped (the first step of `sites`; BridgeSiteLookup keeps them whole).
static func data_sites(net: WaterNetwork, mpu: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for crossing in net.crossings:
		if crossing.kind != WaterNetwork.CrossingKind.BRIDGE:
			continue
		var site := _data_site(net, crossing, mpu)
		if not site.is_empty() and not BridgeSites.overlaps(result, site):
			result.append(site)
	return result


## The site of a data bridge: across the nearest reach, the deck at least `water + 2 abutments`.
static func _data_site(
	net: WaterNetwork, crossing: WaterNetwork.Crossing, mpu: float
) -> Dictionary:
	var near := net.nearest_reach(crossing.position, maxf(crossing.length_m, 30.0))
	var direction := Vector2.RIGHT
	var water_m := crossing.length_m
	var sin_angle := 1.0
	# The deck sits on the smoothed reach line (the network's line), not the data point beside it.
	var at := crossing.position
	if not near.is_empty():
		at = near["point"]
		var reach := net.reaches[int(near["reach"])]
		var seg := int(near["segment"])
		var flow := (reach.points[seg + 1] - reach.points[seg]).normalized()
		direction = Vector2(-flow.y, flow.x)
		water_m = float(near["width"])
	var span := maxf(
		crossing.length_m, water_m / sin_angle + 2.0 * FeatureRibbonPlanner.BRIDGE_ABUTMENT_M
	)
	return {
		"position": at / mpu,
		"direction": direction,
		"span_m": minf(span, maxf(FeatureRibbonPlanner.BRIDGE_MAX_SPAN_M, crossing.length_m)),
		"water_m": water_m,
		"width_m": FeatureRibbonPlanner.BRIDGE_WIDTH_M,
	}


## Drawn road centrelines crossing a reach's centre line, steepest crossings first. The road tiles
## are tested in blocks on the WorkerThreadPool (TASK-266: a town cut has ~0.5 M indexed road
## segments), joined in tile order: the same sites as one pass.
static func _road_sites(
	grid: HexGrid, net: WaterNetwork, mpu: float, threads := false
) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if not FeatureRibbonPlanner.has_features(grid):
		return found
	var index := FeatureRibbonPlanner.clearance_index(grid)
	var roads: Dictionary = index[FeatureRibbonPlanner.Kind.ROAD]
	var tiles: Array = roads.keys()
	tiles.sort()
	var blocks := ceili(tiles.size() / float(TILE_BLOCK))
	var parts := WorkerBlocks.run(
		blocks,
		func(b: int) -> Array[Dictionary]:
			var part: Array[Dictionary] = []
			for k in range(b * TILE_BLOCK, mini(tiles.size(), (b + 1) * TILE_BLOCK)):
				tile_sites(tiles[k], roads[tiles[k]], net, mpu, part)
			return part,
		threads,
		"Bridge sites"
	)
	for part: Array[Dictionary] in parts:
		found.append_array(part)
	found.sort_custom(BridgeSites.steeper_first)
	for site in found:
		site.erase("sin")
	return found


## The crossings of the road segments indexed in tile `coord` (`entry`: the clearance index entry)
## with the reaches, appended to `found` (only those that lie in the tile itself), each with its
## "sin" (the order key of BridgeSites.steeper_first). Pure: BridgeSiteLookup calls it per tile on
## the chunk workers (TASK-275h).
static func tile_sites(
	coord: Vector2i, entry: Array, net: WaterNetwork, mpu: float, found: Array[Dictionary]
) -> void:
	var pairs: PackedVector2Array = entry[0]
	if pairs.is_empty():
		return
	# TASK-275i: the water segments near the tile's roads, once (the cells of the roads' box, grown
	# a metre more than a road segment's, hold the cells of every road segment's query): none, no
	# crossing; a road segment whose query box meets none of their boxes (grown a metre) crosses
	# none, so its own query is skipped. The same crossings in the same order.
	var near := net.segments_in(_pairs_box(pairs, mpu).grow(31.0))
	if near.is_empty():
		return
	var water_boxes: Array[Rect2] = []
	for k in range(0, near.size(), 2):
		var points := net.reaches[near[k]].points
		var s := near[k + 1]
		water_boxes.append(Rect2(points[s], Vector2.ZERO).expand(points[s + 1]).grow(1.0))
	for i in pairs.size() / 2:
		var ra := pairs[2 * i]
		var rb := pairs[2 * i + 1]
		if ra == rb:
			continue
		var box := Rect2(ra * mpu, Vector2.ZERO).expand(rb * mpu).grow(30.0)
		var close := false
		for water_box in water_boxes:
			if water_box.intersects(box, true):
				close = true
				break
		if not close:
			continue
		var segments := net.segments_in(box)
		for k in range(0, segments.size(), 2):
			var reach := net.reaches[segments[k]]
			var s := segments[k + 1]
			var wa := reach.points[s] / mpu
			var wb := reach.points[s + 1] / mpu
			var hit: Variant = Geometry2D.segment_intersects_segment(ra, rb, wa, wb)
			if hit == null:
				continue
			var at: Vector2 = hit
			var tile := Hex.from_world(Vector3(at.x, 0.0, at.y), Hex.SIZE)
			if tile != coord:
				continue
			var direction := (rb - ra).normalized()
			var sin_angle := absf(direction.cross((wb - wa).normalized()))
			var water_m := lerpf(reach.width[s], reach.width[s + 1], 0.5)
			(
				found
				. append(
					{
						"position": at,
						"direction": direction,
						"span_m": BridgeSites.span_m(water_m, sin_angle),
						"water_m": water_m,
						"width_m": FeatureRibbonPlanner.BRIDGE_WIDTH_M,
						"sin": sin_angle,
					}
				)
			)


## The box of the road segment ends `pairs` (world units) in metres.
static func _pairs_box(pairs: PackedVector2Array, mpu: float) -> Rect2:
	var lo := pairs[0]
	var hi := pairs[0]
	for p in pairs:
		lo = lo.min(p)
		hi = hi.max(p)
	return Rect2(lo * mpu, Vector2.ZERO).expand(hi * mpu)
