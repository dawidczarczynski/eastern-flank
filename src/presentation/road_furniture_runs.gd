class_name RoadFurnitureRuns
extends RefCounted
## The roads of a grid as the furniture planner reads them (TASK-218a).


## Roads of `grid` (RoadRibbons courses) as the planner's `runs`: metres, tunnels left out.
static func runs_of(grid: HexGrid) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var roads := grid.roads()
	var styles := RoadRibbons.styles()
	var courses := RoadRibbons.courses(grid)
	for i in roads.run_count():
		var line := courses[i]
		var skip := roads.run_has_flag(i, RoadGeometry.FLAG_TUNNEL) or line.size() < 2
		(
			result
			. append(
				{
					"line": line if not skip else PackedVector2Array([Vector2.ZERO, Vector2.RIGHT]),
					"class": 0 if skip else roads.run_classes[i],
					"half_m": roads.run_width_m(i, styles) * 0.5,
					"verge_m": RoadRibbons.verge_m(roads.run_style(i)),
					"bridge": roads.run_has_flag(i, RoadGeometry.FLAG_BRIDGE),
				}
			)
		)
	return result
