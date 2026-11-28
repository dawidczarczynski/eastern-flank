class_name WaterSampleAdapter
extends RefCounted
## Fills a WaterSample (TASK-223a) for the water report and the devtools overlay: since TASK-223d
## the WaterNetwork of the surface's real water over the ground it shapes (WaterTerrain.to_sample);
## an empty sample for a surface without real water (generated and hand-made maps).


## The sample of the water drawn over `surface` (`grid` is the surface's grid).
static func build(_grid: HexGrid, surface: TerrainSurface) -> WaterSample:
	if surface == null or surface.water == null:
		return WaterSample.new()
	return surface.water.to_sample()


## WaterValidator's violations of the water on the map drawn over `surface` (WaterTerrain.validate:
## the whole network is checked, what lies off the map is dropped); none without real water.
static func check(_grid: HexGrid, surface: TerrainSurface) -> Array[Dictionary]:
	if surface == null or surface.water == null:
		return []
	return surface.water.validate()
