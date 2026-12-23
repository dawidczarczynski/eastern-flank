class_name BridgeSiteLookup
extends RefCounted
## The bridge sites of a rectangle (TASK-275h): the road ribbon chunks (RoadRibbonField: the decks
## and the FLAG_BRIDGE cuts) and the road furniture chunks ask for the sites near them instead of
## one whole-cut WaterBridges.sites search before the first frame. Pure, cached and thread-safe:
## any chunk worker may ask, in any order, and gets exactly the sites the whole-cut search keeps.
##
## Two modes:
## - `fixed(sites)`: a list made beforehand (the hex-ribbon maps without real water, tests);
## - `of_water(grid, water)` (main thread): the data bridges are made at once (WaterBridges.
##   data_sites: few, cheap), the drawn road crossings per hex tile on demand
##   (WaterBridges.tile_sites on the clearance index, cached under a mutex). Which crossings
##   survive the merge is the whole-cut greedy (data sites first, then the steepest crossing,
##   BridgeSites.steeper_first, a deck overlapping a kept one dropped): two road sites can only
##   decide each other when they lie within LINK_M, so the greedy is run on the cluster of
##   crossings linked by that distance – closed, so its outcome is the whole-cut one – and each
##   crossing's fate is cached. A crossing belongs to the rectangle its point lies in (half-open,
##   Rect2.has_point), so the cells of a grid share no site.

## Two road sites closer than this (metres) may merge: half of two maximum spans
## (BridgeSites.overlaps), never less than the merge distance.
const LINK_M := 40.0
## Side of a bucket of the road tiles (world units).
const BUCKET_UNITS := 4.0
## A crossing lies within this of its hex tile's centre (world units: Hex.SIZE and some slack).
const TILE_REACH := Hex.SIZE * 1.01

var _per_chunk := false
## Fixed mode: every site; water mode: the kept data sites (they take part in every merge).
var _sites: Array[Dictionary] = []
## Largest half span (world units) of any site.
var _max_half := 0.0
var _net: WaterNetwork
var _mpu := 1.0
var _lift := false
## Hex tile -> clearance index entry of the road segments (water mode).
var _roads := {}
## Vector2i bucket -> Array[Vector2i] of the road tiles whose centre lies in it.
var _buckets := {}
## The box of every road tile centre and site (world units).
var _bounds := Rect2()
var _mutex := Mutex.new()
## Hex tile -> Array[Dictionary] of its crossings (with "sin"), made on demand.
var _candidates := {}
## Vector3i(tile.x, tile.y, index) -> the kept site dictionary, or {} when the merge dropped it.
var _fate := {}


## A lookup over the given `sites` (world units, {position, span_m, ...}); no search.
static func fixed(sites: Array[Dictionary]) -> BridgeSiteLookup:
	var lookup := BridgeSiteLookup.new()
	lookup._sites = sites
	lookup._note_sites(sites)
	return lookup


## The lookup of the real water `water` and the drawn roads of `grid` (main thread: reads the
## clearance index, which must be joined). The data bridges are made here, the road crossings on
## demand.
static func of_water(grid: HexGrid, water: WaterTerrain) -> BridgeSiteLookup:
	var lookup := BridgeSiteLookup.new()
	lookup._per_chunk = true
	lookup._net = water.network
	lookup._mpu = water.metres_per_unit
	lookup._lift = RoadRibbons.active(grid)
	lookup._sites = WaterBridges.data_sites(lookup._net, lookup._mpu)
	if lookup._lift:
		for site in lookup._sites:
			site["road_lift_m"] = RoadRibbons.BASE_LIFT_M
	lookup._note_sites(lookup._sites)
	lookup._max_half = maxf(
		lookup._max_half, MapScale.to_units(FeatureRibbonPlanner.BRIDGE_MAX_SPAN_M) * 0.5
	)
	if FeatureRibbonPlanner.has_features(grid):
		var index := FeatureRibbonPlanner.clearance_index(grid)
		lookup._roads = index[FeatureRibbonPlanner.Kind.ROAD]
		for tile: Vector2i in lookup._roads:
			var at := Hex.to_world(tile, Hex.SIZE)
			var centre := Vector2(at.x, at.z)
			(lookup._buckets.get_or_add(_bucket(centre), []) as Array).append(tile)
			lookup._bounds = lookup._bounds.expand(centre)
	return lookup


func _note_sites(sites: Array[Dictionary]) -> void:
	for site in sites:
		var at: Vector2 = site["position"]
		_bounds = Rect2(at, Vector2.ZERO) if _bounds == Rect2() else _bounds.expand(at)
		_max_half = maxf(_max_half, MapScale.to_units(float(site["span_m"])) * 0.5)


## Whether the sites are searched per chunk (real water): the road ribbon layer then builds the
## bridges of its chunks; otherwise the whole-cut `Bridges` node stays (FeatureRibbons.add_to).
func per_chunk() -> bool:
	return _per_chunk


## The largest half deck length of any site (world units): a site farther than this from a
## rectangle never covers it.
func max_half_span() -> float:
	return _max_half


## The sites whose point lies in `rect` (world units, half-open), data sites first, then the road
## crossings steepest first – the order of the whole-cut WaterBridges.sites. The dictionaries are
## shared: read only.
func sites_in(rect: Rect2) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for site in _sites:
		if rect.has_point(site["position"]):
			result.append(site)
	if _roads.is_empty():
		return result
	var members: Array[Vector3i] = []
	for tile in _tiles_near(rect):
		var found := _candidates_of(tile)
		for i in found.size():
			if rect.has_point(found[i]["position"]):
				members.append(Vector3i(tile.x, tile.y, i))
	_resolve(members)
	members.sort_custom(_steeper_key)
	_mutex.lock()
	for key in members:
		var site: Dictionary = _fate[key]
		if not site.is_empty():
			result.append(site)
	_mutex.unlock()
	return result


## The sites whose deck may reach into `rect` (world units): `sites_in` of the rectangle grown by
## the largest half span (a few more than needed; never one too few).
func sites_near(rect: Rect2) -> Array[Dictionary]:
	return sites_in(rect.grow(_max_half + 1e-4))


## Whether `sites_near(rect)` can hold a site at all: false (exact) where no data site and no water
## lies near, without searching the roads' crossings (TASK-301: RoadElevation asks for every bridge
## of a cut, most of them over roads).
func may_reach(rect: Rect2) -> bool:
	var area := rect.grow(_max_half + 1e-4)
	for site in _sites:
		if area.has_point(site["position"]):
			return true
	if _roads.is_empty():
		return false
	var metres := Rect2(area.position * _mpu, area.size * _mpu)
	return not _net.segments_in(metres.grow(1.0)).is_empty()


## Every site (the whole-cut list, as a set).
func all_sites() -> Array[Dictionary]:
	return sites_in(_bounds.grow(TILE_REACH + 1.0))


static func _bucket(p: Vector2) -> Vector2i:
	return Vector2i((p / BUCKET_UNITS).floor())


## The road tiles whose hex may hold a point of `rect`, in a fixed order.
func _tiles_near(rect: Rect2) -> Array[Vector2i]:
	var area := rect.grow(TILE_REACH)
	var first := _bucket(area.position)
	var last := _bucket(area.end)
	var tiles: Array[Vector2i] = []
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			for tile: Vector2i in _buckets.get(Vector2i(x, y), []):
				var at := Hex.to_world(tile, Hex.SIZE)
				if area.has_point(Vector2(at.x, at.z)):
					tiles.append(tile)
	return tiles


## The crossings of `tile` (made once; two threads may make the same list, either is kept).
func _candidates_of(tile: Vector2i) -> Array[Dictionary]:
	_mutex.lock()
	var cached: Variant = _candidates.get(tile)
	_mutex.unlock()
	if cached != null:
		return cached
	var found: Array[Dictionary] = []
	if _roads.has(tile):
		WaterBridges.tile_sites(tile, _roads[tile], _net, _mpu, found)
	_mutex.lock()
	if not _candidates.has(tile):
		_candidates[tile] = found
	found = _candidates[tile]
	_mutex.unlock()
	return found


## Decides the fate of every crossing in `members` not decided yet: the cluster of crossings
## linked to them within LINK_M (closed: every crossing that may drop a member is in it) is
## merged as the whole-cut greedy does.
func _resolve(members: Array[Vector3i]) -> void:
	var open: Array[Vector3i] = []
	_mutex.lock()
	for key in members:
		if not _fate.has(key):
			open.append(key)
	_mutex.unlock()
	if open.is_empty():
		return
	var cluster := {}
	for key in open:
		cluster[key] = true
	var link := LINK_M / MapScale.metres_per_unit
	var queue := open.duplicate()
	while not queue.is_empty():
		var key: Vector3i = queue.pop_back()
		var at: Vector2 = _candidate(key)["position"]
		var box := Rect2(at, Vector2.ZERO).grow(link + 1e-4)
		for tile in _tiles_near(box):
			var found := _candidates_of(tile)
			for i in found.size():
				var other := Vector3i(tile.x, tile.y, i)
				if cluster.has(other):
					continue
				var p: Vector2 = found[i]["position"]
				if p.distance_to(at) * MapScale.metres_per_unit <= LINK_M + 1e-3:
					cluster[other] = true
					queue.append(other)
	var keys: Array = cluster.keys()
	keys.sort_custom(_steeper_key)
	var kept: Array[Dictionary] = _sites.duplicate()
	var fate := {}
	for key: Vector3i in keys:
		var candidate := _candidate(key)
		if BridgeSites.overlaps(kept, candidate):
			fate[key] = {}
			continue
		kept.append(candidate)
		var site := candidate.duplicate()
		site.erase("sin")
		if _lift:
			site["road_lift_m"] = RoadRibbons.BASE_LIFT_M
		fate[key] = site
	_mutex.lock()
	for key: Vector3i in fate:
		if not _fate.has(key):
			_fate[key] = fate[key]
	_mutex.unlock()


func _candidate(key: Vector3i) -> Dictionary:
	return _candidates_of(Vector2i(key.x, key.y))[key.z]


## BridgeSites.steeper_first on the crossings of two keys.
func _steeper_key(a: Vector3i, b: Vector3i) -> bool:
	return BridgeSites.steeper_first(_candidate(a), _candidate(b))
