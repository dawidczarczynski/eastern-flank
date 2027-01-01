class_name StaffMapHexText
extends RefCounted
## One line about a hex over the ribbon of the staff map (TASK-346g):
## "Suwałki, 5 km east · Forest, 143 m, road · Poland, own country". Pure.

const RELATIONS := {
	&"own": "own country",
	&"enemy": "enemy country",
	&"hostile": "hostile country",
	&"neutral": "neutral country"
}


## Untranslated facts about hex `c`: name, hex ("col·row", 1-based), elevation ("143 m"), road and
## river flags, `country` (ISO code or "", from ImportedMap.country_at).
static func info(grid: HexGrid, c: Vector2i, country := "") -> Dictionary:
	var offset := MapTiles.axial_to_offset(c)
	var metres := grid.elevation_m(c) if grid.has_elevation_m(c) else grid.elevation(c) * 1000.0
	return {
		"name": Terrain.definition(grid.get_terrain(c)).display_name,
		"hex": "%02d·%02d" % [offset.x + 1, offset.y + 1],
		"coord": c,
		"elevation": "%d m" % roundi(metres),
		"road": grid.road_links(c) != 0,
		"river": grid.river_links(c) != 0,
		"country": country,
	}


## `facts` = `info` with "relation" and "control"; `place` = its place name or "".
static func line(facts: Dictionary, place: String) -> String:
	var ground := PackedStringArray([_t(facts["name"]), facts["elevation"]])
	if facts["road"]:
		ground.append(_t("road"))
	if facts["river"]:
		ground.append(_t("river"))
	var parts := PackedStringArray()
	parts.append(place if place != "" else String(facts["hex"]))
	parts.append(", ".join(ground))
	var country: String = facts["country"]
	if country != "":
		var words := _t(StaffMapCountries.NAMES.get(country, country))
		if RELATIONS.has(facts["relation"]):
			words += ", " + _t(RELATIONS[facts["relation"]])
		parts.append(words)
	if String(facts["control"]) != "":
		parts.append(facts["control"])
	return " · ".join(parts)


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
