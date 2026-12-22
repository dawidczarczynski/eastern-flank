class_name NavArea
extends RefCounted
## The area a unit can reach (TASK-206, ADR 0029 decision 3): every navigation cell whose optimal
## grid cost from the start fits the budget. NavGrid.find_path walks the search tree kept here,
## so `contains(p)` is true exactly when find_path(from, p, budget, obstacles) finds a path, at
## cost `cost_at(p)` – except a point in the start cell itself whose straight segment from
## `from` crosses an obstacle circle (find_path rejects it; the area is shared by every start
## point of the cell, so it cannot tell). Built by NavGrid.reachable_area; read-only (shared
## through its cache).

## `dist` of a cell that is not reached.
const UNREACHED := 1 << 30

## The geometry of the grid it was computed on (plain values, no reference back to the grid, so
## a grid caching its areas is still freed): cells per row, cell side and corner of cell 0.
var grid_width := 0
var grid_height := 0
var cell_size_m := 8.0
var origin_m := Vector2.ZERO
## Obstacle circles of the query (x, y, radius).
var obstacles := PackedVector3Array()
## Reached cells in the order the search settled them (cheapest first), and their costs.
var cells := PackedInt32Array()
var costs := PackedInt32Array()
## The outline the view draws: closed loops in metres (see NavGrid._outline); even-odd over all
## loops gives the area (holes run the other way).
var boundary: Array[PackedVector2Array] = []
## The block of grid cells (x, y, width, height) the arrays below cover: every cell the budget
## could reach.
var rect := Rect2i()
## Per cell of `rect`, row by row: the cost (UNREACHED when not reached) and the previous cell on
## the cheapest path (a grid index, -1 at the start).
var dist := PackedInt32Array()
var parent := PackedInt32Array()


## Whether metre point `p` is reachable (its cell reached and `p` outside every obstacle).
func contains(p: Vector2) -> bool:
	var k := _local(_cell_of(p))
	if k < 0 or dist[k] == UNREACHED:
		return false
	for circle in obstacles:
		if p.distance_to(Vector2(circle.x, circle.y)) < circle.z:
			return false
	return true


## Cost units of reaching `p` (find_path's cost); -1 when it is not reachable.
func cost_at(p: Vector2) -> int:
	return dist[_local(_cell_of(p))] if contains(p) else -1


## Cost units of reaching grid cell `i`; -1 when it is not reached.
func cost_of_cell(i: int) -> int:
	var k := _local(i)
	return dist[k] if k >= 0 and dist[k] != UNREACHED else -1


## The grid cells of the cheapest path from the start cell to reached cell `i`, both included.
func chain_to(i: int) -> PackedInt32Array:
	var chain := PackedInt32Array()
	var c := i
	while c >= 0:
		chain.append(c)
		c = parent[_local(c)]
	chain.reverse()
	return chain


## Index into the arrays of grid cell `i`; -1 outside `rect` (or for -1).
func _local(i: int) -> int:
	if i < 0 or dist.is_empty():
		return -1
	@warning_ignore("integer_division")
	var y := i / grid_width
	var x := i - y * grid_width - rect.position.x
	y -= rect.position.y
	if x < 0 or y < 0 or x >= rect.size.x or y >= rect.size.y:
		return -1
	return y * rect.size.x + x


## NavGrid.cell_of over the stored geometry.
func _cell_of(p: Vector2) -> int:
	var x := floori((p.x - origin_m.x) / cell_size_m)
	var y := floori((p.y - origin_m.y) / cell_size_m)
	if x < 0 or y < 0 or x >= grid_width or y >= grid_height:
		return -1
	return y * grid_width + x
