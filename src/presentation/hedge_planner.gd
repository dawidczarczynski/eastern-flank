class_name HedgePlanner
extends RefCounted
## The hedgerows of the CPU foliage plan (TASK-108f, TASK-215b; moved out of ScatterPlanner with
## TASK-275k, ScatterPlanner.plan_hedges delegates here): trees and shrubs on the balks of some
## farmland strips and along the real parcels' hedges, by position hash (no RNG stream). Pure.


## Tree lines along the real parcels' hedges (TASK-215b, ParcelMap.hedge_lines): an item every
## RealParcelLook.hedge_step_m on the hedge balk (none where the land cover masks it), by hash of
## the line and step; appended to `trees` / `shrubs` in plan's format.
static func _parcel_hedges(
	surface: TerrainSurface,
	parcels: ParcelMap,
	area: Rect2,
	within: Rect2,
	trees: Array[Dictionary],
	shrubs: Array[Dictionary]
) -> void:
	var lines := parcels.hedge_lines()
	if lines.is_empty():
		return
	var settings := RealParcelLook.load_default()
	var scale_m := MapScale.metres_per_unit
	var limited := within.has_area()
	var reach := area.grow(FieldParcels.BALK_M)
	for j in lines.size():
		var line := lines[j]
		for k in line.size() - 1:
			var a := line[k]
			var b := line[k + 1]
			if not reach.intersects(Rect2(a, Vector2.ZERO).expand(b)):
				continue
			var length := a.distance_to(b)
			var dir := (b - a) / maxf(length, 1e-6)
			var side := Vector2(-dir.y, dir.x)
			var steps := floori(length / settings.hedge_step_m)
			for i in steps:
				var h1 := FieldParcels.unit_hash(j, k, i, 21)
				var h2 := FieldParcels.unit_hash(j, k, i, 22)
				var h3 := FieldParcels.unit_hash(j, k, i, 23)
				if h3 < settings.hedge_gap_chance:
					continue
				var p := (
					a
					+ dir * (i + 0.3 + 0.4 * h1) * settings.hedge_step_m
					+ side * (h2 - 0.5) * 0.4 * FieldParcels.BALK_M
				)
				if not area.has_point(p):
					continue
				if parcels.kind_at_metres(p.x, p.y) != FieldParcels.Kind.BALK:
					continue
				var x := p.x / scale_m
				var z := p.y / scale_m
				if limited and not ScatterPlanner.in_rect(Vector3(x, 0.0, z), within):
					continue
				var y := surface.ground_height(x, z)
				if y < ScatterPlanner.MIN_TREE_GROUND:
					continue
				var h4 := FieldParcels.unit_hash(j, k, i, 24)
				var is_tree := h4 < settings.hedge_tree_chance
				var s := (0.55 + 0.4 * h1) if is_tree else (0.8 + 0.5 * h2)
				var item := {
					"position": Vector3(x, y - ScatterPlanner.TREE_SINK, z),
					"scale": s,
					"height_scale": s * (0.9 + h2 * 0.3),
					"yaw": h1 * 6.0,
					"conifer": false,
					"k": h4,
				}
				if is_tree:
					trees.append(item)
				else:
					item["species"] = ScatterPlanner.SHRUB
					shrubs.append(item)


## Hedgerow trees and shrubs on the balks of some farmland strips (TASK-108f) and, with
## `real_hedges` (off where the GPU tree lines draw them, TASK-253b), on the real parcels' hedge
## balks (_parcel_hedges), by position hash (no RNG stream): {"trees": [...], "edge_shrubs":
## [...]} in the formats of ScatterPlanner.plan(), for the playable map only (the planned ring
## around it has no parcels of its own).
## `within` (world units, optional) keeps only the items in that rectangle (in_rect) and visits only
## the parcels that touch it: the chunked world's share of the eager result.
static func plan(
	grid: HexGrid,
	surface: TerrainSurface,
	parcels: ParcelMap,
	within := Rect2(),
	real_hedges := true
) -> Dictionary:
	var trees: Array[Dictionary] = []
	var shrubs: Array[Dictionary] = []
	if parcels == null:
		return {"trees": trees, "edge_shrubs": shrubs}
	var scale_m := MapScale.metres_per_unit
	var size_m := Vector2(parcels.size_px()) * parcels.metres_per_pixel
	var area := Rect2(parcels.origin_m, size_m)
	var limited := within.has_area()
	if limited:
		var within_m := Rect2(within.position * scale_m, within.size * scale_m)
		if not area.intersects(within_m):
			return {"trees": trees, "edge_shrubs": shrubs}
		area = area.intersection(within_m)
	var first := Vector2i((area.position / FieldParcels.BLOCK_M).floor())
	var last := Vector2i((area.end / FieldParcels.BLOCK_M).floor())
	for bx in range(first.x, last.x + 1):
		for bz in range(first.y, last.y + 1):
			for parcel: Dictionary in FieldParcels.parcels_of_block(bx, bz):
				var key: int = parcel["key"]
				var rect: Rect2 = parcel["rect"]
				if (
					not rect.intersects(area)
					or FieldParcels.unit_hash(key, 11, 0, 0) >= ScatterPlanner.HEDGE_CHANCE
				):
					continue
				var along_x: bool = parcel["along_x"]
				var v0 := rect.position.x if along_x else rect.position.y
				var v1 := rect.end.x if along_x else rect.end.y
				var line := (
					(rect.position.y if along_x else rect.position.x) + 0.5 * FieldParcels.BALK_M
				)
				var steps := floori((v1 - v0) / ScatterPlanner.HEDGE_STEP_M)
				for i in steps:
					var h1 := FieldParcels.unit_hash(key, 12, i, 1)
					var h2 := FieldParcels.unit_hash(key, 12, i, 2)
					var h3 := FieldParcels.unit_hash(key, 12, i, 3)
					var h4 := FieldParcels.unit_hash(key, 12, i, 4)
					if h3 < ScatterPlanner.HEDGE_GAP_CHANCE:
						continue
					var along := v0 + (i + 0.3 + 0.4 * h1) * ScatterPlanner.HEDGE_STEP_M
					var across := line + (h2 - 0.5) * 0.6 * FieldParcels.BALK_M
					var x_m := along if along_x else across
					var z_m := across if along_x else along
					if (
						parcels.kind_at_metres(x_m, z_m) != FieldParcels.Kind.BALK
						or parcels.is_real_at_metres(x_m, z_m)
					):
						# Only a strip's balk (a real parcel's hedge balk is TASK-199's).
						continue
					var x := x_m / scale_m
					var z := z_m / scale_m
					if limited and not ScatterPlanner.in_rect(Vector3(x, 0.0, z), within):
						continue
					var y := surface.ground_height(x, z)
					if y < ScatterPlanner.MIN_TREE_GROUND:
						continue
					var is_tree := h4 < ScatterPlanner.HEDGE_TREE_CHANCE
					var s := (0.5 + 0.4 * h1) if is_tree else (0.8 + 0.5 * h2)
					var tree := {
						"position": Vector3(x, y - ScatterPlanner.TREE_SINK, z),
						"scale": s,
						"height_scale": s * (0.9 + h2 * 0.3),
						"yaw": h1 * 6.0,
						"conifer": false,
						"k": h4,
					}
					if is_tree:
						trees.append(tree)
					else:
						tree["species"] = ScatterPlanner.SHRUB
						shrubs.append(tree)
	if real_hedges:
		_parcel_hedges(surface, parcels, area, within, trees, shrubs)
	if FeatureRibbonPlanner.has_features(grid):
		var kept_trees: Array[Dictionary] = []
		kept_trees.assign(FeatureRibbonPlanner.without_ribbons(grid, trees))
		var kept_shrubs: Array[Dictionary] = []
		kept_shrubs.assign(FeatureRibbonPlanner.without_ribbons(grid, shrubs))
		return {"trees": kept_trees, "edge_shrubs": kept_shrubs}
	return {"trees": trees, "edge_shrubs": shrubs}
