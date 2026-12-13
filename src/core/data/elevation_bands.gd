class_name ElevationBands
extends Resource
## Elevation bands (world units) that MapTiles.force_terrain clamps a forced tile into when it
## changes between land and water (data/map/elevation_bands.tres), so the 3D surface never shows
## water under a land tile.

@export var land_min: float = 0.12
@export var land_max: float = 0.7
@export var hills_min: float = 0.71
@export var hills_max: float = 2.2
@export var water_min: float = -0.75
@export var water_max: float = -0.2
