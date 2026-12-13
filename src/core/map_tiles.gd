class_name MapTiles
extends RefCounted
## Tile helpers of a rectangular hex map: offset (column, row) <-> axial coordinates and forcing a
## tile's terrain with its elevation kept consistent.

const DEFAULT_BANDS := preload("res://data/map/elevation_bands.tres")


## Sets the tile's terrain and clamps its elevation into the type's band, so the 3D
## surface never shows water under a land tile (e.g. spawn tiles forced to plains).
## On a grid with authored elevation (real terrain) a land tile that stays land keeps its
## elevation; only changes between land and water are clamped.
static func force_terrain(
	grid: HexGrid, c: Vector2i, t: Terrain.Type, bands: ElevationBands = DEFAULT_BANDS
) -> void:
	var e := grid.elevation(c)
	var was_water := grid.get_terrain(c) == Terrain.Type.WATER
	grid.set_terrain(c, t)
	if grid.authored_elevation and not was_water and t != Terrain.Type.WATER:
		return
	match t:
		Terrain.Type.HILLS:
			e = clampf(e, bands.hills_min, bands.hills_max)
		Terrain.Type.WATER:
			e = clampf(e, bands.water_min, bands.water_max)
		_:
			e = clampf(e, bands.land_min, bands.land_max)
	grid.set_elevation(c, e)


## Converts from "offset" layout (rectangular map: column, row) to axial coordinates.
static func offset_to_axial(col: int, row: int) -> Vector2i:
	return Vector2i(col - floori(row / 2.0), row)


## Inverse of `offset_to_axial`: axial coordinates to (column, row) offset.
static func axial_to_offset(c: Vector2i) -> Vector2i:
	return Vector2i(c.x + floori(c.y / 2.0), c.y)
