class_name TerrainPanelModel
extends RefCounted
## Pure model of the bottom-left terrain panel. Returns untranslated English strings;
## the view translates them. No nodes, no tr().

const DASH := "—"
const _ELEVATION_BASE_M := 12.0
const _ELEVATION_SCALE_M := 420.0
## Words of the rail point kinds (TASK-299; translation keys).
const RAIL_POINT_KINDS := {
	RailPoint.Kind.STATION: "Station",
	RailPoint.Kind.HALT: "Halt",
	RailPoint.Kind.LEVEL_CROSSING: "Level crossing",
}
const RAIL_SEPARATOR := " · "


## Keys: name, hex, move, defense, elevation, tags (PackedStringArray), path
## ("2 / 3 MP" or ""), city ("" unless the tile is a named city),
## plus the raw path_cost and moves_left (movement points, one decimal shown) for the view, and the
## railway (TASK-299): rail (`RailStyle.describe` of the tile's style when it has rail links, else
## "") and rail_points ([{kind, name, count}] of the stations / halts / level crossings in the tile;
## equal ones are counted once). `path_cost` is -1 when the tile is not a valid move target;
## `metres_per_unit` (rail point metres -> world units) defaults to MapScale.metres_per_unit.
static func build(
	grid: HexGrid,
	coord: Vector2i,
	path_cost: float,
	moves_left: float,
	city_name := "",
	metres_per_unit := 0.0
) -> Dictionary:
	var offset := MapTiles.axial_to_offset(coord)
	var terrain := grid.get_terrain(coord)
	var impassable := grid.move_cost(coord) == Terrain.IMPASSABLE
	var tags := PackedStringArray()
	if impassable:
		tags.append("Impassable")
	# Roads and rivers (TASK-108, imported maps only). The "+1" is TerrainFeatures.river_extra_cost
	# (a fixed UI string so it can be translated).
	if grid.road_links(coord) != 0:
		tags.append("Road")
	if grid.is_river(coord):
		tags.append("River +1")
	var path := ""
	if path_cost >= 0.0:
		var shown := [
			MovePreviewModel.points_text(path_cost), MovePreviewModel.points_text(moves_left)
		]
		path = "%s / %s MP" % shown
	return {
		"name": Terrain.definition(terrain).display_name,
		"hex": "%02d·%02d" % [offset.x + 1, offset.y + 1],
		"move": DASH if impassable else str(grid.move_cost(coord)),
		"defense": DASH if impassable else "+%d" % grid.defense_bonus(coord),
		"elevation": "%d m" % elevation_metres(grid, coord),
		"tags": tags,
		"path": path,
		"city": city_name,
		"path_cost": path_cost,
		"moves_left": moves_left,
		"rail": RailStyle.describe(grid.rail_style(coord)) if grid.rail_links(coord) != 0 else "",
		"rail_points": _rail_points(grid, coord, metres_per_unit),
	}


## Elevation of tile `coord` in whole metres: real terrain gives its DEM metres, hand-made grids an
## illustrative height from the game elevation.
static func elevation_metres(grid: HexGrid, coord: Vector2i) -> int:
	if grid.has_elevation_m(coord):
		return roundi(grid.elevation_m(coord))
	return roundi(maxf(grid.elevation(coord), 0.0) * _ELEVATION_SCALE_M + _ELEVATION_BASE_M)


## The railway line of a build() result, every word through `translate` (String -> String): the
## style's words, then each point as "<kind> <name>" ("×n" for a repeated one), joined by " · ";
## "" without a railway.
static func rail_text(model: Dictionary, translate: Callable) -> String:
	var parts := PackedStringArray()
	var rail: String = model.get("rail", "")
	if rail != "":
		var words := PackedStringArray()
		for word in rail.split(", "):
			words.append(translate.call(word))
		parts.append(", ".join(words))
	for point: Dictionary in model.get("rail_points", []):
		var text: String = translate.call(point["kind"])
		if point["name"] != "":
			text += " " + point["name"]
		if point["count"] > 1:
			text += " ×%d" % point["count"]
		parts.append(text)
	return RAIL_SEPARATOR.join(parts)


static func _rail_points(grid: HexGrid, coord: Vector2i, metres_per_unit: float) -> Array:
	var out: Array = []
	var points := grid.rail_points()
	if points.is_empty():
		return out
	var mpu := metres_per_unit if metres_per_unit > 0.0 else MapScale.metres_per_unit
	for point in points:
		var world := Vector3(point.position.x, 0.0, point.position.y) / mpu
		if Hex.from_world(world, Hex.SIZE) != coord or not RAIL_POINT_KINDS.has(point.kind):
			continue
		var kind: String = RAIL_POINT_KINDS[point.kind]
		var found := false
		for entry: Dictionary in out:
			if entry["kind"] == kind and entry["name"] == point.display_name:
				entry["count"] += 1
				found = true
		if not found:
			out.append({"kind": kind, "name": point.display_name, "count": 1})
	return out
