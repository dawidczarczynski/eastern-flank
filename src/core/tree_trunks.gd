class_name TreeTrunks
extends RefCounted
## Where the drawn trees stand, for the rules (TASK-291, GDD "Placement and deployment"): the pure
## part of the GPU placement – the numbers and the hash of the forest fill (ForestFill), of the
## scattered trees (AreaTreeRules) and the outline of a wood (CoverNoise) – over the land cover of
## the battle map. The vegetation code takes its numbers from here, so both agree on every trunk.
##
## Kept on the safe side: every drawn tree of these layers has a trunk here
## (tests/unit/test_tree_trunks.gd), but a few trunks have no tree, because the view also keeps
## trees off crops, buildings and water. The trees along single lines (OSM tree rows) count as a
## strip. Not known here, because only the view works them out: hedges and belts between the
## fields, trees along roads, the greenery of the towns, orchards and copses.

## Seed of all scatter of the battle map (MapView.SCATTER_SEED).
const SEED := 20240518
## Trees per hectare of forest and the open spot at a tile's centre (LookPreset.vegetation).
const TREES_PER_HA := 370.0
const CLEARING_M := 15.0
## Trees of a forest tile the fill leaves to the scattered trees (ScatterPlanner.FOREST_TREES).
const PLANNED_FOREST_TREES := 30
const JITTER := 0.8
const FOREST_SALT := 0xF0E5
## The scattered trees (AreaTreeRules).
const AREA_SALT := 0x7B01
const AREA_VALUE_SALT := 0x7B02
const PART_ROLE := 0
const PART_KEEP := 1
const AREA_TREE_DRAWS := 40
const AREA_EDGE_DRAWS := 32
const AREA_TREE_SHARE := 40.0 / 72.0
const AREA_OPEN_KEEP := 4.0 / 30.0 * 0.5
const AREA_EDGE_SHARE := 0.25
## World units.
const AREA_CLEARING := 0.3
const TRUNK_RADIUS_M := 0.3
## Half width of the strip of an OSM tree row: LookPreset's tree_line_width_m of rows / 2.
const ROW_HALF_WIDTH_M := 0.6
## The forest stops this far beside a road's carriageway: the view's clearance (3 m) less what the
## drawn road and the raster may differ from the data.
const ROAD_CLEARANCE_M := 1.0
## The view cuts the wood and the clearing on a raster of ~4.5 m: the outline within this far of a
## point (metres, both axes) may be the one it reads.
const _RASTER_M := 2.5
## The forest weight (with the edge noise) from which a tree may be drawn: the view cuts at 0.5
## between its samples, so a little earlier.
const _FOREST_FROM := 0.4
## A scattered tree reads a blurred outline of the wood: forest anywhere this near counts (metres).
const _BLUR_M := 16.0
const _NONE := Vector2(INF, INF)

## Not the map itself: it keeps these trunks (TacticalMap.standing), so that would be a cycle.
var _grid: HexGrid
var _cover: LandCover
var _metres := 1.0
## Grid spacings in world units.
var _forest_spacing := 1.0
var _area_spacing := 1.0
var _roads: SegmentCells
var _rows := SegmentCells.new(TacticalSpace.TILE_PITCH_M)
var _points := PackedVector2Array()
## Grid cell -> its trunk in metres, _NONE without one.
var _forest_cells := {}
## The scattered trees in and at the edge of a wood, and those on open land.
var _wood_cells := {}
var _open_cells := {}


## The trunks of `map`; `points` and `rows` are the single trees and tree rows of its data (metres).
func _init(
	map: TacticalMap, points := PackedVector2Array(), rows: Array[PackedVector2Array] = []
) -> void:
	_grid = map.grid()
	_cover = map.cover()
	_metres = map.metres_per_unit
	_forest_spacing = forest_spacing_m(_metres) / _metres
	_area_spacing = area_spacing()
	_points = points
	for row in rows:
		_rows.add_line(row, ROW_HALF_WIDTH_M)


## Metres between the trees of a wood on a map of `metres_per_unit`: TREES_PER_HA together with the
## PLANNED_FOREST_TREES, with the share of the clearing made up for.
static func forest_spacing_m(metres_per_unit: float) -> float:
	var hex_m2 := 1.5 * Hex.SQRT3 * metres_per_unit * metres_per_unit
	var open_share := 1.0 - PI * CLEARING_M * CLEARING_M / hex_m2
	var fill := maxf(TREES_PER_HA * hex_m2 / 10000.0 - PLANNED_FOREST_TREES, 1.0)
	return sqrt(hex_m2 * open_share / fill)


## World units between the candidates of the scattered trees.
static func area_spacing() -> float:
	var box := Hex.SQRT3 * Hex.SIZE * 2.0 * Hex.SIZE
	return sqrt(box / float(AREA_TREE_DRAWS + AREA_EDGE_DRAWS))


## Whether a circle of `radius` metres at `p` touches a trunk; the trunks of the dense forest only
## within `forest_radius` (the strict query passes the same).
func touches(p: Vector2, radius: float, forest_radius: float) -> bool:
	if _touches_lattice(p, forest_radius, _forest_spacing, _forest_cells, _forest_trunk):
		return true
	if _touches_lattice(p, forest_radius, _area_spacing, _wood_cells, _wood_trunk):
		return true
	if _touches_lattice(p, radius, _area_spacing, _open_cells, _open_trunk):
		return true
	for tree in _points:
		if tree.distance_to(p) < radius + TRUNK_RADIUS_M:
			return true
	return _rows.near(p, radius + TRUNK_RADIUS_M)


## The trunks of the grids inside `rect` (metres), for tests.
func trunks_in(rect: Rect2) -> PackedVector2Array:
	var result := PackedVector2Array()
	for layer: Array in [
		[_forest_spacing, _forest_cells, _forest_trunk],
		[_area_spacing, _wood_cells, _wood_trunk],
		[_area_spacing, _open_cells, _open_trunk],
	]:
		var side: float = layer[0] * _metres
		var lo := Vector2i((rect.position / side).floor())
		var hi := Vector2i((rect.end / side).floor())
		for y in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var trunk := _trunk(Vector2i(x, y), layer[1], layer[2])
				if rect.has_point(trunk):
					result.append(trunk)
	return result


func _touches_lattice(
	p: Vector2, radius: float, spacing: float, cells: Dictionary, make: Callable
) -> bool:
	var side := spacing * _metres
	var reach := radius + TRUNK_RADIUS_M
	var lo := Vector2i(((p - Vector2(reach, reach)) / side).floor())
	var hi := Vector2i(((p + Vector2(reach, reach)) / side).floor())
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			if _trunk(Vector2i(x, y), cells, make).distance_to(p) < reach:
				return true
	return false


static func _trunk(cell: Vector2i, cells: Dictionary, make: Callable) -> Vector2:
	var known: Variant = cells.get(cell)
	if known == null:
		known = make.call(cell)
		cells[cell] = known
	return known


func _forest_trunk(cell: Vector2i) -> Vector2:
	var p := CellHash.point(CellHash.of(SEED, cell, FOREST_SALT), cell, _forest_spacing, JITTER)
	var clearing := CLEARING_M - _RASTER_M
	if not _is_forest(p) or _centre_distance(p) * _metres < clearing or _on_road(p):
		return _NONE
	return p * _metres


func _wood_trunk(cell: Vector2i) -> Vector2:
	var p := _area_point(cell)
	var h := CellHash.of(SEED, cell, AREA_VALUE_SALT)
	var stands := false
	if CellHash.unit(h, PART_ROLE) >= AREA_TREE_SHARE:
		stands = CellHash.unit(h, PART_KEEP) < AREA_EDGE_SHARE
	else:
		stands = _centre_distance(p) >= AREA_CLEARING
	return p * _metres if stands and _forest_near(p) and not _on_road(p) else _NONE


func _open_trunk(cell: Vector2i) -> Vector2:
	var p := _area_point(cell)
	var h := CellHash.of(SEED, cell, AREA_VALUE_SALT)
	if CellHash.unit(h, PART_ROLE) >= AREA_TREE_SHARE:
		return _NONE
	if CellHash.unit(h, PART_KEEP) >= AREA_OPEN_KEEP or _centre_distance(p) < AREA_CLEARING:
		return _NONE
	var kind := _cover.class_at(p.x, p.y)
	if kind == LandCover.Kind.WATER or kind == LandCover.Kind.URBAN or _forest_near(p):
		return _NONE
	return p * _metres if not _on_road(p) else _NONE


func _area_point(cell: Vector2i) -> Vector2:
	return CellHash.point(CellHash.of(SEED, cell, AREA_SALT), cell, _area_spacing, JITTER)


## Whether the wood's ragged outline (CoverLook.forest_value), as the view's raster may read it,
## holds world point `p`.
func _is_forest(p: Vector2) -> bool:
	if _forest_value(p) > _FOREST_FROM:
		return true
	var r := _RASTER_M / _metres
	return (
		_forest_value(p + Vector2(r, r)) > _FOREST_FROM
		or _forest_value(p + Vector2(r, -r)) > _FOREST_FROM
		or _forest_value(p + Vector2(-r, r)) > _FOREST_FROM
		or _forest_value(p + Vector2(-r, -r)) > _FOREST_FROM
	)


func _forest_value(p: Vector2) -> float:
	var w := _cover.weight(LandCover.Kind.FOREST, p.x, p.y)
	return w + CoverNoise.at(p.x, p.y, _cover.cell_size) if w > 0.0 and w < 1.0 else w


func _forest_near(p: Vector2) -> bool:
	var r := _BLUR_M / _metres
	for step: Vector2 in [
		Vector2.ZERO, Vector2(r, r), Vector2(r, -r), Vector2(-r, r), Vector2(-r, -r)
	]:
		if _cover.weight(LandCover.Kind.FOREST, p.x + step.x, p.y + step.y) > 0.0:
			return true
	return false


## World units from `p` to the centre of its tile.
static func _centre_distance(p: Vector2) -> float:
	var c := Hex.to_world(Hex.from_world(Vector3(p.x, 0.0, p.y), Hex.SIZE), Hex.SIZE)
	return p.distance_to(Vector2(c.x, c.z))


## Whether a road keeps the trees off world point `p`; the index is made on the first ask.
func _on_road(p: Vector2) -> bool:
	if _roads == null:
		_roads = SegmentCells.new(ROAD_CLEARANCE_M)
		var roads := _grid.roads()
		for i in roads.run_count() if roads != null else 0:
			if not roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL):
				_roads.add_line(roads.run_polyline(i), roads.run_widths[i] * 0.5)
	return _roads.near(p * _metres, ROAD_CLEARANCE_M)
