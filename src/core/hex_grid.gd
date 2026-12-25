# gdlint: disable=max-public-methods
class_name HexGrid
extends RefCounted
## Map: a set of hex tiles with a terrain type and an elevation.

const _INF := 1 << 30
## River water width in metres where a map stores none (a lowland river, TASK-108c).
const RIVER_WIDTH_DEFAULT_M := 8.0

## True when tile elevations are authored data – a map imported from real terrain (ImportedMap,
## ADR 0018) – rather than hand-made: TerrainSurface then interpolates smoothly between tile
## centres instead of drawing flat tiles, and MapTiles.force_terrain keeps a land tile's elevation
## when it stays land (the elevation bands don't apply).
var authored_elevation := false

var _terrain: Dictionary = {}  # Vector2i -> Terrain.Type
var _elevation: Dictionary = {}  # Vector2i -> float
var _elevation_m: Dictionary = {}  # Vector2i -> float, real height in metres (imported maps)
## Road / river link masks (TASK-108): bit i = a link towards c + Hex.DIRECTIONS[i]. Only imported
## maps have them; a missing entry is 0.
var _road_links: Dictionary = {}  # Vector2i -> int
var _river_links: Dictionary = {}  # Vector2i -> int
## Rail link masks (same encoding) and style bytes (RailStyle) per tile, and the station / halt /
## level-crossing points of the map (TASK-219a). No game rule reads them yet; a missing entry is 0.
var _rail_links: Dictionary = {}  # Vector2i -> int
var _rail_style: Dictionary = {}  # Vector2i -> int
var _rail_points: Array[RailPoint] = []
## River water width in metres per river tile (TASK-216); a tile without an entry has the default.
var _river_widths: Dictionary = {}  # Vector2i -> float
var _links_version := 0
var _rail_version := 0
## Real water geometry of the map (TASK-223d, ADR 0034): set, or built on first use by a source.
var _water: WaterGeometry
var _water_source := Callable()
## Real road geometry of the map (TASK-202), set, or built on first use by a source. Null = none:
## the views draw the hex road links.
var _roads: RoadGeometry
var _roads_source := Callable()
var _roads_version := 0
## Real railway lines of the map (TASK-305), set, or built on first use by a source. Null = none:
## RailLines rebuilds the course from the hex rail links.
var _rails: RailGeometry
var _rails_source := Callable()
## Real buildings of the map (TASK-195a, ADR 0043), set, or gathered on first use by a source.
## Null = none: the views draw no building.
var _buildings: BuildingGeometry
var _buildings_source := Callable()
var _buildings_opener := Callable()
## The real land and water around the map (TASK-226a, MapRing), built on first use by a source.
## Null = none (generated maps): the water model covers the map only.
var _ring: MapRing
var _ring_source := Callable()


func set_terrain(c: Vector2i, t: Terrain.Type) -> void:
	_terrain[c] = t


func has_tile(c: Vector2i) -> bool:
	return _terrain.has(c)


func get_terrain(c: Vector2i) -> Terrain.Type:
	return _terrain.get(c, Terrain.Type.WATER)


func set_elevation(c: Vector2i, e: float) -> void:
	_elevation[c] = e


## Stored elevation of the tile; if never set, the terrain type's default; 0 off the map.
func elevation(c: Vector2i) -> float:
	if not has_tile(c):
		return 0.0
	if _elevation.has(c):
		return _elevation[c]
	return Terrain.default_elevation(get_terrain(c))


## The real water of the map (WaterGeometry, metres in this grid's world frame), null without.
## A source set by `set_water_source` is called once, on the first ask.
func water() -> WaterGeometry:
	if _water == null and _water_source.is_valid():
		_water = _water_source.call()
		_water_source = Callable()
	return _water


func set_water(water: WaterGeometry) -> void:
	_water = water
	_water_source = Callable()


## `source` = Callable() -> WaterGeometry, for water that is costly to gather (a theatre cut).
func set_water_source(source: Callable) -> void:
	_water = null
	_water_source = source


## The real land and water around the map (MapRing), null without. A source set by
## `set_ring_source` is called once, on the first ask; it reads the theatre layer, so ask before a
## worker starts reading the same layer (its chunk caches take no lock).
func ring() -> MapRing:
	if _ring == null and _ring_source.is_valid():
		_ring = _ring_source.call()
		_ring_source = Callable()
	return _ring


## `source` = Callable() -> MapRing (null when no theatre layer holds the map and its ring).
func set_ring_source(source: Callable) -> void:
	_ring = null
	_ring_source = source


## Whether the map may have a ring (without building it).
func may_have_ring() -> bool:
	return _ring != null or _ring_source.is_valid()


## Whether `ring()` is already made (asking it then reads no layer; TASK-226b).
func ring_made() -> bool:
	return not _ring_source.is_valid()


## The real roads of the map (RoadGeometry, metres in this grid's world frame), null without. A
## source set by `set_roads_source` is called once, on the first ask.
func roads() -> RoadGeometry:
	if _roads == null and _roads_source.is_valid():
		_roads = _roads_source.call()
		_roads_source = Callable()
	return _roads


## Grows with every set_roads / set_roads_source, so views can cache what they derive from
## the roads.
func roads_version() -> int:
	return _roads_version


func set_roads(roads: RoadGeometry) -> void:
	_roads_version += 1
	_roads = roads
	_roads_source = Callable()


## `source` = Callable() -> RoadGeometry, for roads that are costly to gather (a theatre cut).
func set_roads_source(source: Callable) -> void:
	_roads_version += 1
	_roads = null
	_roads_source = source


## Whether the map has real roads (without building a source's geometry): a set geometry with
## runs, or a source.
func may_have_roads() -> bool:
	return (_roads != null and _roads.has_data()) or _roads_source.is_valid()


## The real buildings of the map (BuildingGeometry, metres in this grid's world frame), null
## without. A source set by `set_buildings_source` is called once, on the first ask (a theatre cut
## decodes its chunks there: call it off the main thread).
func buildings() -> BuildingGeometry:
	if _buildings == null and _buildings_source.is_valid():
		_buildings = _buildings_source.call()
		_buildings_source = Callable()
	return _buildings


func set_buildings(buildings: BuildingGeometry) -> void:
	_buildings = buildings
	_buildings_source = Callable()
	_buildings_opener = Callable()


## `source` = Callable() -> BuildingGeometry, for buildings that are costly to gather (a cut).
## `opener` (optional) = Callable() -> a source with the same result that reads no layer any more.
func set_buildings_source(source: Callable, opener := Callable()) -> void:
	_buildings = null
	_buildings_source = source
	_buildings_opener = opener


## Looks up what the buildings' source reads (cheap), so that `buildings()` may then run on a worker
## while another thread reads the layer. Main thread, while no worker reads the layer.
func open_buildings() -> void:
	if _buildings == null and _buildings_source.is_valid() and _buildings_opener.is_valid():
		_buildings_source = _buildings_opener.call()
	_buildings_opener = Callable()


## Whether the map may have real buildings (without gathering a source's): a set geometry with
## buildings, or a source.
func may_have_buildings() -> bool:
	return (_buildings != null and _buildings.has_data()) or _buildings_source.is_valid()


## Real height of the tile in metres (DEM mean of an imported map, ImportedMap.elevation_m).
## Display only – rules and the 3D surface use `elevation`.
func set_elevation_m(c: Vector2i, metres: float) -> void:
	_elevation_m[c] = metres


func has_elevation_m(c: Vector2i) -> bool:
	return _elevation_m.has(c)


## The tile's real height in metres; 0 when unknown (see has_elevation_m).
func elevation_m(c: Vector2i) -> float:
	return _elevation_m.get(c, 0.0)


func coords() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(_terrain.keys())
	return result


## Defense bonus of the tile's terrain; 0 off the map.
func defense_bonus(c: Vector2i) -> int:
	if not has_tile(c):
		return 0
	return Terrain.definition(get_terrain(c)).defense_bonus


func move_cost(c: Vector2i) -> int:
	if not has_tile(c):
		return Terrain.IMPASSABLE
	return Terrain.move_cost(get_terrain(c))


## Whether any tile has a road or river link (only imported maps do).
func has_links() -> bool:
	return not (_road_links.is_empty() and _river_links.is_empty())


## Grows with every set_road_links / set_river_links call, so views can cache what they derive
## from the links.
func links_version() -> int:
	return _links_version


## Road links of the tile (6-bit mask, bit i towards c + Hex.DIRECTIONS[i]); see ImportedMap for
## the storage rule (land–land links on both tiles, none on water).
func set_road_links(c: Vector2i, mask: int) -> void:
	_links_version += 1
	if mask == 0:
		_road_links.erase(c)
	else:
		_road_links[c] = mask


func road_links(c: Vector2i) -> int:
	return _road_links.get(c, 0)


## Whether `a` has a road link towards its neighbour `b` (false when they are not neighbours).
func has_road(a: Vector2i, b: Vector2i) -> bool:
	var dir := Hex.DIRECTIONS.find(b - a)
	return dir >= 0 and (road_links(a) & (1 << dir)) != 0


## Rail links of the tile (same encoding and storage rule as road links, TASK-219a). Changes bump
## `rail_version`, never `links_version`; `has_links` and the step cost ignore them.
func set_rail_links(c: Vector2i, mask: int) -> void:
	_rail_version += 1
	if mask == 0:
		_rail_links.erase(c)
	else:
		_rail_links[c] = mask


func rail_links(c: Vector2i) -> int:
	return _rail_links.get(c, 0)


## Rail style byte of the tile (RailStyle: class and flags); 0 = none.
func set_rail_style(c: Vector2i, style: int) -> void:
	_rail_version += 1
	if style == 0:
		_rail_style.erase(c)
	else:
		_rail_style[c] = style


func rail_style(c: Vector2i) -> int:
	return _rail_style.get(c, 0)


## Whether any tile has a rail link.
func has_rail() -> bool:
	return not _rail_links.is_empty()


## Grows with every rail setter call (not `links_version`, so road / river caches stay valid).
func rail_version() -> int:
	return _rail_version


func set_rail_points(points: Array[RailPoint]) -> void:
	_rail_version += 1
	_rail_points = points


## Stations, halts and level crossings of the map, in the importer's deterministic order.
func rail_points() -> Array[RailPoint]:
	return _rail_points


## The real railway lines of the map (RailGeometry, metres in this grid's world frame), null
## without: only for drawing, no rule reads them. A source is called once, on the first ask.
func rails() -> RailGeometry:
	if _rails == null and _rails_source.is_valid():
		_rails = _rails_source.call()
		_rails_source = Callable()
	return _rails


func set_rails(rails: RailGeometry) -> void:
	_rail_version += 1
	_rails = rails
	_rails_source = Callable()


## `source` = Callable() -> RailGeometry, for lines that are costly to gather (a theatre cut).
func set_rails_source(source: Callable) -> void:
	_rail_version += 1
	_rails = null
	_rails_source = source


## River links of the tile (same encoding as road links).
func set_river_links(c: Vector2i, mask: int) -> void:
	_links_version += 1
	if mask == 0:
		_river_links.erase(c)
	else:
		_river_links[c] = mask


func river_links(c: Vector2i) -> int:
	return _river_links.get(c, 0)


## Water width in metres of the river through `c` (TASK-216, from the OSM width tag or class);
## RIVER_WIDTH_DEFAULT_M for a tile without stored data (older maps). A width <= 0 clears it.
func set_river_width_m(c: Vector2i, metres: float) -> void:
	_links_version += 1
	if metres <= 0.0:
		_river_widths.erase(c)
	else:
		_river_widths[c] = metres


func river_width_m(c: Vector2i) -> float:
	return _river_widths.get(c, RIVER_WIDTH_DEFAULT_M)


## A river hex: a tile with at least one river link (entering it costs extra, TerrainFeatures).
func is_river(c: Vector2i) -> bool:
	return river_links(c) != 0


## Movement points of one step from `from` into its neighbour `to` (TASK-108):
## IMPASSABLE when `to` is off the map or impassable; the road cost when `from` has a road link
## towards `to`; otherwise the terrain cost of `to`, plus the river cost when `to` is a river hex.
## Every search (reachable, path_to – and so moves, the AI and the path preview) uses it;
## move_cost stays the bare terrain cost (terrain panel).
func step_cost(from: Vector2i, to: Vector2i) -> int:
	var cost := move_cost(to)
	if cost == Terrain.IMPASSABLE:
		return cost
	# Perf shortcut: same result as below on a grid without road/river links.
	if not has_links():
		return cost
	if has_road(from, to):
		return Terrain.features().road_move_cost
	if is_river(to):
		return cost + Terrain.features().river_extra_cost
	return cost


## Tiles reachable from `origin` with `budget` movement points (Dijkstra).
## Returns a Vector2i -> path cost dictionary (also contains `origin` with cost 0).
## `blocked` – tiles that can't be entered (e.g. occupied by units).
func reachable(origin: Vector2i, budget: int, blocked: Dictionary = {}) -> Dictionary:
	return _search(origin, budget, blocked)["costs"]


## Cheapest path from `origin` to `target` within `budget` (same search as `reachable`).
## The result excludes `origin` and ends with `target`. Empty when `target == origin`
## or `target` is off the map, impassable, blocked or not reachable within `budget`.
## Ties are broken deterministically by discovery order (`Hex.DIRECTIONS`).
func path_to(
	origin: Vector2i, target: Vector2i, budget: int, blocked: Dictionary = {}
) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if target == origin:
		return path
	var parents: Dictionary = _search(origin, budget, blocked)["parents"]
	if not parents.has(target):
		return path
	var current := target
	while current != origin:
		path.append(current)
		current = parents[current]
	path.reverse()
	return path


## Shared Dijkstra. Returns {"costs": Vector2i -> int, "parents": Vector2i -> Vector2i}.
## A parent is replaced only on a strictly lower cost, so the first discovery wins.
func _search(origin: Vector2i, budget: int, blocked: Dictionary) -> Dictionary:
	var costs := {origin: 0}
	var parents := {}
	var frontier: Array[Vector2i] = [origin]
	while not frontier.is_empty():
		# Maps are small – linear minimum search instead of a heap.
		# The first minimum by index is taken, which keeps the search deterministic.
		var best_i := 0
		for i in range(1, frontier.size()):
			if costs[frontier[i]] < costs[frontier[best_i]]:
				best_i = i
		var current: Vector2i = frontier[best_i]
		frontier.remove_at(best_i)
		for n in Hex.neighbors(current):
			var step := step_cost(current, n)
			if step == Terrain.IMPASSABLE or blocked.has(n):
				continue
			var new_cost: int = costs[current] + step
			if new_cost <= budget and new_cost < costs.get(n, _INF):
				costs[n] = new_cost
				parents[n] = current
				frontier.append(n)
	return {"costs": costs, "parents": parents}
