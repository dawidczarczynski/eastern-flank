class_name TacticalChunk
extends Resource
## One square of a TacticalLayer (TASK-094b, ADR 0018 "Tactical layer"): data/maps/<layer>/
## chunk_<cx>_<cy>.res (binary, tools/layer_to_res.sh) or .tres, written by tools/import_map.py
## --profile=layer. `data` is zlib (Godot COMPRESSION_DEFLATE) of five planes of `width` x
## `height` bytes each, row-major, row 0 north: terrain (Terrain.Type), road link mask, river
## link mask (bit i = towards Hex.DIRECTIONS[i]), then the DEM height as uint16
## (TacticalLayer.elevation_offset_m / elevation_step_m) low bytes and high bytes.
## `cover` (TASK-108g, ADR 0028) is zlib of this chunk's window of the layer's land-cover raster:
## cells `cover_column` .. + `cover_width` - 1 x north rows `cover_row` .. + `cover_height` - 1
## of the whole raster, one LandCover.Kind byte each, row-major, row 0 north. The windows of all
## chunks tile the raster without overlap. Empty in layers imported before the raster.
## `river_width` (TASK-216) is zlib of one more `width` x `height` plane: the water width in whole
## metres of the river through each tile (0 = none / unknown). Empty in layers imported before
## river widths and in chunks without a river: every river is then 8 m wide.
## `colour_jpg` (TASK-192a, ADR 0031) is a baseline JPEG of this chunk's window of the layer's
## satellite colour raster: pixels `colour_column` .. + `colour_width` - 1 x rows `colour_row` ..
## + `colour_height` - 1 of the whole raster (TacticalLayer.colour_*). Each window also holds the
## first pixel column / row of its east / south neighbour, so a bilinear sample needs one window.
## Empty in layers imported without colour.
## `roads` (TASK-202) is the real road geometry that touches this chunk (RoadGeometry: runs of
## OSM way points with class, surface, width and flags, each with its start index in the whole
## way); null in layers imported before roads and in chunks without roads.
## `rails` (TASK-305) is the real railway lines that touch this chunk (RailGeometry); null in layers
## imported before them and in chunks without railways. The hex planes above keep the rail links.
## `water` (TASK-223b, ADR 0034) is the real water geometry that touches this chunk (WaterGeometry:
## reach runs, polygons, and the bridges and fords inside it); null in layers imported without
## `--water` and in chunks without water.
## `buildings` (TASK-193, ADR 0043) is the real buildings that touch this chunk (BuildingGeometry,
## packed; a building on a chunk border is in each chunk with the same id); null in layers imported
## without `--buildings` and in chunks without buildings.
## `town` (TASK-274a, ADR 0048) is the town ground of this chunk's blocks (TownData: ground classes,
## zones, area polygons, cycle paths, settlements; look only); null in layers imported before it and
## in chunks without a settlement.

## Planes of the decoded data; a chunk stored with `BASE_PLANES` gets the rest as zeros.
const PLANES := 7
const BASE_PLANES := 5

## First column and row of the chunk in the layer (offset layout).
@export var column: int
@export var row: int
@export var width: int
@export var height: int
@export var data: PackedByteArray
@export var river_width: PackedByteArray
@export var cover_column: int
@export var cover_row: int
@export var cover_width: int
@export var cover_height: int
@export var cover: PackedByteArray
@export var colour_column: int
@export var colour_row: int
@export var colour_width: int
@export var colour_height: int
@export var colour_jpg: PackedByteArray
@export var water: WaterGeometry
@export var roads: RoadGeometry
@export var rails: RailGeometry
@export var buildings: BuildingGeometry
@export var town: TownData
@export var rail_point_kinds: PackedInt32Array
@export var rail_point_names: PackedStringArray
@export var rail_point_positions: PackedVector2Array


## "" when the sub-resources are consistent, else what is wrong (the hex planes are checked by
## `decode`).
func problem() -> String:
	if buildings != null and buildings.problem() != "":
		return "buildings: " + buildings.problem()
	if roads != null and roads.problem() != "":
		return "roads: " + roads.problem()
	if rails != null and rails.problem() != "":
		return "rails: " + rails.problem()
	if water != null and water.problem() != "":
		return "water: " + water.problem()
	if town != null and town.problem() != "":
		return "town: " + town.problem()
	return ""


## The decoded planes (PLANES * width * height bytes, the rail planes zero in a chunk stored
## without them); empty when `data` is malformed.
func decode() -> PackedByteArray:
	var area := width * height
	if area <= 0 or data.is_empty():
		return PackedByteArray()
	var planes := data.decompress_dynamic(PLANES * area, FileAccess.COMPRESSION_DEFLATE)
	if planes.size() == BASE_PLANES * area:
		planes.resize(PLANES * area)  # the new bytes are zero
	return planes if planes.size() == PLANES * area else PackedByteArray()


## The rail points of this chunk (empty when it has none or the arrays disagree).
func rail_points() -> Array[RailPoint]:
	return RailPoint.from_arrays(rail_point_kinds, rail_point_names, rail_point_positions)


## The decoded river width plane (width * height bytes, metres); empty when there is none or it is
## malformed.
func decode_river_width() -> PackedByteArray:
	var size := width * height
	if size <= 0 or river_width.is_empty():
		return PackedByteArray()
	var metres := river_width.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	return metres if metres.size() == size else PackedByteArray()


## Raster cells of this chunk's cover window (cover_width x cover_height, global cells).
func cover_rect() -> Rect2i:
	return Rect2i(cover_column, cover_row, cover_width, cover_height)


## The decoded cover window (cover_width * cover_height bytes); empty when there is none or it is
## malformed.
func decode_cover() -> PackedByteArray:
	var size := cover_width * cover_height
	if size <= 0 or cover.is_empty():
		return PackedByteArray()
	var cells := cover.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	return cells if cells.size() == size else PackedByteArray()


## Pixels of the whole colour raster in this chunk's window.
func colour_rect() -> Rect2i:
	return Rect2i(colour_column, colour_row, colour_width, colour_height)
