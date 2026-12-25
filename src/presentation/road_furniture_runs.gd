class_name RoadFurnitureRuns
extends RefCounted
## The roads of a grid as the furniture planner reads them (TASK-218a).


## Roads of `grid` (RoadRibbons courses) as the planner's `runs`: metres, tunnels left out: "half_m"
## is the widest place of the carriageway, "stations" its widths along a tapered road
## (RoadDrawnWidths).
static func runs_of(grid: HexGrid) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var roads := grid.roads()
	var widths := RoadDrawnWidths.of(grid)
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
					"half_m": widths.half(i),
					"stations": widths.stations(i),
					"verge_m": RoadRibbons.verge_m(roads.run_style(i)),
					"bridge": roads.run_has_flag(i, RoadGeometry.FLAG_BRIDGE),
				}
			)
		)
	return result
