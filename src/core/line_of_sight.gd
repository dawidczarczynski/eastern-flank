class_name LineOfSight
extends RefCounted
## Heights of the terrain lattice for the line of sight (TacticalLineOfSight, TacticalMap): the
## ground of a tile is its real height in metres (imported maps, HexGrid.elevation_m) or elevation x
## ELEVATION_METRES, the obstacle on it the terrain's los_obstacle_m (forest, urban).

## Eye (and sight) height above the ground in metres [ASSUMPTION].
const EYE_HEIGHT_M := 2.0
## Metres per unit of HexGrid.elevation on maps without real heights.
const ELEVATION_METRES := 1000.0


## The tile's ground height in metres (see the class comment).
static func ground_m(grid: HexGrid, c: Vector2i) -> float:
	if grid.has_elevation_m(c):
		return grid.elevation_m(c)
	return grid.elevation(c) * ELEVATION_METRES


## Height of the tile's trees or buildings in metres (TerrainDefinition.los_obstacle_m).
static func obstacle_m(grid: HexGrid, c: Vector2i) -> float:
	return Terrain.definition(grid.get_terrain(c)).los_obstacle_m
