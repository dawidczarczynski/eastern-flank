# gdlint: disable=max-public-methods
class_name TacticalMap
extends RefCounted
## The battle map queried at any metre point (TASK-205, ADR 0029): terrain, height, land cover,
## roads and rivers. GameState.map; the HexGrid under it (`grid()`) stays for the operational layer
## and the not yet converted view.
##
## Points are in TacticalSpace's metre frame (metres east / south of tile (0, 0)'s centre).
## Terrain rules still come from the hex that contains the point (ADR 0028: the hex type is
## derived from the land cover); the land cover itself is the sub-hex raster (16 m on imported
## maps) or the hex-type fallback. A road / river link of a hex is a strip from the hex centre to
## the midpoint of its edge towards the linked neighbour: roads TerrainFeatures.road_half_width_m
## to each side, rivers half the hex's river water width.
##
## Every query is defined off the map: terrain WATER, cost IMPASSABLE, height 0, cover WATER,
## no road, no river. Pure and read-only; no randomness.

## Metres of one world unit (Hex.SIZE).
var metres_per_unit := TacticalSpace.DEFAULT_METRES_PER_UNIT
## Rectangle (metres) around every hex of the map, corner to corner; empty for an empty grid.
var bounds_m := Rect2()
## Size of `bounds_m` in metres.
var size_m := Vector2.ZERO

var _grid: HexGrid
var _cover: LandCover
var _surface: TerrainSurface
## The height surface in metres (ground_m_at), built on first use: a copy of the grid whose
## elevations are LineOfSight.ground_m, under a plain TerrainSurface (same blend as _surface).
var _surface_m: TerrainSurface
## Ground height bounds for rays (sight_bounds), built with _surface_m on a map with a raster cover.
var _sight_bounds: SightBounds
## Navigation grid (nav), built on first use.
var _nav: NavGrid
## What stands on the ground (standing), built on first use, and the single trees and tree rows of
## the map data for it (metres).
var _standing: StandingGround
var _tree_points := PackedVector2Array()
var _tree_rows: Array[PackedVector2Array] = []
## River half widths (metres) of the hexes with a river link, taken when the map is made: the view
## widens the rivers of the grid later (RiverWidths) and a rule must not depend on that.
var _river_half_widths := {}


## A map over `grid` with land cover `cover` (the hex-type fallback when null), `metres_per_unit`
## and the height surface `surface` (a plain TerrainSurface over the grid when null); `tree_points`
## and `tree_rows`: the single trees and tree rows of its data (metres).
static func from_grid(
	grid: HexGrid,
	cover: LandCover = null,
	metres_per_unit := TacticalSpace.DEFAULT_METRES_PER_UNIT,
	surface: TerrainSurface = null,
	tree_points := PackedVector2Array(),
	tree_rows: Array[PackedVector2Array] = []
) -> TacticalMap:
	var map := TacticalMap.new()
	map._grid = grid
	map._cover = cover if cover != null else LandCover.from_grid(grid)
	map._surface = surface if surface != null else TerrainSurface.new(grid)
	map.metres_per_unit = metres_per_unit
	map._tree_points = tree_points
	map._tree_rows = tree_rows
	for c in grid.coords():
		if grid.river_links(c) != 0:
			map._river_half_widths[c] = grid.river_width_m(c) * 0.5
	map._compute_bounds()
	return map


## A map of an imported map: its grid, land-cover raster (fallback without one) and scale; null
## when the map data is malformed (ImportedMap.to_grid). The surface is the tile blend, without
## the river channels of the WaterNetwork.
static func from_imported(imported: ImportedMap) -> TacticalMap:
	var grid := imported.to_grid()
	if grid == null:
		return null
	var points := PackedVector2Array()
	for i in imported.tree_point_count():
		points.append(imported.tree_point(i))
	var rows: Array[PackedVector2Array] = []
	for i in imported.tree_row_count():
		rows.append(imported.tree_row_polyline(i))
	return from_grid(
		grid,
		LandCover.from_imported(imported),
		imported.metres_per_world_unit(),
		null,
		points,
		rows
	)


## The rules grid under the map.
func grid() -> HexGrid:
	return _grid


## The navigation grid of the map, built on the first call (~0.3-0.5 s on a battle map) and kept:
## the terrain must not change afterwards (Scenario forces spawn terrain before).
func nav() -> NavGrid:
	if _nav == null:
		_nav = NavGrid.build(self)
	return _nav


## Whether the navigation grid is already built.
func has_nav() -> bool:
	return _nav != null


## The land cover under the map.
func cover() -> LandCover:
	return _cover


## The trees, water and buildings of the map as obstacles to stand on (TASK-291), built on the first
## call and kept: only vehicle-level battles ask.
func standing() -> StandingGround:
	if _standing == null:
		_standing = StandingGround.new(self, _tree_points, _tree_rows)
	return _standing


## Metre position of the centre of hex `c`.
func hex_centre(c: Vector2i) -> Vector2:
	var w := Hex.to_world(c, Hex.SIZE)
	return Vector2(w.x, w.z) * metres_per_unit


## Hex containing metre point `p` (whether or not it is on the map).
func hex_at(p: Vector2) -> Vector2i:
	return Hex.from_world(Vector3(p.x, 0.0, p.y) / metres_per_unit, Hex.SIZE)


## Whether `p` lies in a hex of the map.
func in_bounds(p: Vector2) -> bool:
	return _grid.has_tile(hex_at(p))


## Terrain type of the hex containing `p`; WATER off the map.
func terrain_at(p: Vector2) -> Terrain.Type:
	var c := hex_at(p)
	return _grid.get_terrain(c) if _grid.has_tile(c) else Terrain.Type.WATER


## Bare terrain movement cost of the hex containing `p` (HexGrid.move_cost); IMPASSABLE off the
## map.
func move_cost_at(p: Vector2) -> int:
	return _grid.move_cost(hex_at(p))


func passable_at(p: Vector2) -> bool:
	return move_cost_at(p) != Terrain.IMPASSABLE


## Defence bonus of the terrain at `p` (HexGrid.defense_bonus of its hex); 0 off the map.
func defense_bonus_at(p: Vector2) -> int:
	return _grid.defense_bonus(hex_at(p))


## Ground height at `p` in game elevation units (TerrainSurface.height_at); 0 off the map.
func height_at(p: Vector2) -> float:
	if not in_bounds(p):
		return 0.0
	return _surface.height_at(p.x / metres_per_unit, p.y / metres_per_unit)


## Builds the metre surface ground_m_at otherwise builds on its first call. Call it once before
## querying the map from several threads; the grid must not change afterwards (edits need a new
## TacticalMap).
func prime() -> void:
	if _surface_m != null:
		return
	var copy := HexGrid.new()
	copy.authored_elevation = _grid.authored_elevation
	for c in _grid.coords():
		copy.set_terrain(c, _grid.get_terrain(c))
		copy.set_elevation(c, LineOfSight.ground_m(_grid, c))
	var surface := TerrainSurface.new(copy)
	surface.prime()
	if _cover.has_raster():
		_sight_bounds = SightBounds.build(copy, surface, _cover, metres_per_unit)
	_surface_m = surface


## Bounds of the ground height for line-of-sight rays (TASK-209); null on a map without a
## land-cover raster (hand-made grids: every sample is then exact). Primes the map.
func sight_bounds() -> SightBounds:
	if _surface_m == null:
		prime()
	return _sight_bounds


## A map for line-of-sight questions from ONE other thread (TASK-211): it shares the primed ground
## and cover, which only answer, and has its own SightBounds, which learn while they answer.
func sight_copy() -> TacticalMap:
	prime()
	var map := TacticalMap.new()
	map._grid = _grid
	map._cover = _cover
	map._surface = _surface
	map._surface_m = _surface_m
	map._river_half_widths = _river_half_widths
	map.metres_per_unit = metres_per_unit
	map.bounds_m = bounds_m
	map.size_m = size_m
	if _sight_bounds != null:
		map._sight_bounds = _sight_bounds.copy()
	return map


## Ground height at `p` in metres (TASK-207, line of sight): the metre height of each hex
## (LineOfSight.ground_m: HexGrid.elevation_m, or elevation x ELEVATION_METRES) blended between
## hex centres like height_at (TerrainSurface: flat per hex on hand-made grids, the smoothstep
## blend on authored-elevation maps), without the river channels; equals LineOfSight.ground_m at
## every hex centre. 0 off the map. The first call builds the surface (see prime).
func ground_m_at(p: Vector2) -> float:
	if _sight_bounds != null and SightBounds.use_native and _sight_bounds.native != null:
		return _sight_bounds.native.call(&"ground_m", p)
	if not in_bounds(p):
		return 0.0
	if _surface_m == null:
		prime()
	return _surface_m.base_height_at(p.x / metres_per_unit, p.y / metres_per_unit)


## Height in metres of the trees or buildings standing at `p` (TASK-207): the los_obstacle_m of
## the terrain matching the land-cover class there (FOREST -> forest, URBAN -> urban; every
## other class 0), so a wood of the sub-hex raster blocks inside a plains hex. 0 off the map.
func obstacle_m_at(p: Vector2) -> float:
	return obstacle_m_of(cover_at(p))


## Height in metres of what stands on land cover `cover` (obstacle_m_at).
static func obstacle_m_of(cover: LandCover.Kind) -> float:
	var kind := LandCover.PARENT[cover]
	if kind == LandCover.Kind.FOREST:
		return Terrain.definition(Terrain.Type.FOREST).los_obstacle_m
	if kind == LandCover.Kind.URBAN:
		return Terrain.definition(Terrain.Type.URBAN).los_obstacle_m
	return 0.0


## Ground plus what stands on it at `p` in metres: ground_m_at + obstacle_m_at in one look-up; -INF
## off the map (nothing there blocks a ray).
func top_m_at(p: Vector2) -> float:
	if not in_bounds(p):
		return -INF
	if _surface_m == null:
		prime()
	var x := p.x / metres_per_unit
	var z := p.y / metres_per_unit
	return _surface_m.base_height_at(x, z) + obstacle_m_of(_cover.class_at(x, z))


## Land-cover kind at `p` (LandCover.class_at); WATER off the map.
func cover_at(p: Vector2) -> LandCover.Kind:
	if not in_bounds(p):
		return LandCover.Kind.WATER
	return _cover.class_at(p.x / metres_per_unit, p.y / metres_per_unit)


## Whether `p` lies on a road strip (see the class comment); false off the map.
func road_at(p: Vector2) -> bool:
	if not in_bounds(p):
		return false
	return _on_strip(p, true)


## Whether `p` lies on a river strip (see the class comment); false off the map.
func river_at(p: Vector2) -> bool:
	if not in_bounds(p):
		return false
	return _on_strip(p, false)


## Every road (`road` true) or river link strip of the map (TASK-206, NavGrid rasterises them),
## each as [start: Vector2, end: Vector2, half_width: float]: the segment from a hex centre to
## the midpoint of its edge towards the linked neighbour; road_at / river_at are true exactly
## within half_width of one of them (on the map). Hexes in HexGrid.coords() order, directions in
## Hex.DIRECTIONS order.
func link_strips(road: bool) -> Array[Array]:
	var strips: Array[Array] = []
	for c in _grid.coords():
		var mask := _links(c, road)
		if mask == 0:
			continue
		var a := hex_centre(c)
		for d in 6:
			if mask & (1 << d) != 0:
				var b := (a + hex_centre(c + Hex.DIRECTIONS[d])) * 0.5
				strips.append([a, b, _half_width(c, road)])
	return strips


## Whether `p` is within the strip of a road / river link of its own hex, or of a neighbour's
## link pointing back at it (the strip of such a link ends on the shared edge, so it can reach
## a few metres into this hex).
func _on_strip(p: Vector2, road: bool) -> bool:
	var c := hex_at(p)
	var mask := _links(c, road)
	for d in 6:
		if mask & (1 << d) != 0 and _near_link(p, c, d, _half_width(c, road)):
			return true
	for d in 6:
		var n := c + Hex.DIRECTIONS[d]
		var back := (d + 3) % 6
		if _links(n, road) & (1 << back) != 0 and _near_link(p, n, back, _half_width(n, road)):
			return true
	return false


func _links(c: Vector2i, road: bool) -> int:
	return _grid.road_links(c) if road else _grid.river_links(c)


func _half_width(c: Vector2i, road: bool) -> float:
	if road:
		return Terrain.features().road_half_width_m
	return _river_half_widths.get(c, 0.0)


## Whether `p` is within `half_width` metres of the segment from the centre of `c` to the
## midpoint of its edge towards direction `d`.
func _near_link(p: Vector2, c: Vector2i, d: int, half_width: float) -> bool:
	var a := hex_centre(c)
	var b := (a + hex_centre(c + Hex.DIRECTIONS[d])) * 0.5
	return Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) <= half_width


func _compute_bounds() -> void:
	var coords := _grid.coords()
	if coords.is_empty():
		bounds_m = Rect2()
		size_m = Vector2.ZERO
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in coords:
		var w := Hex.to_world(c, Hex.SIZE)
		lo = lo.min(Vector2(w.x, w.z))
		hi = hi.max(Vector2(w.x, w.z))
	# Pointy-top hex: half a column (sqrt(3) / 2) to each side, one size to the corners.
	var half := Vector2(Hex.SQRT3 * 0.5, 1.0) * Hex.SIZE
	bounds_m = Rect2((lo - half) * metres_per_unit, (hi - lo + half * 2.0) * metres_per_unit)
	size_m = bounds_m.size
