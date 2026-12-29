class_name StaffMapHexText
extends RefCounted
## One line about a hex for the HUD v4 staff map (TASK-346g), instead of the old hex strip:
## "Suwałki, 5 km east · Forest, 143 m, road · Poland, own country". Pure.

const RELATIONS := {
	&"own": "own country",
	&"enemy": "enemy country",
	&"hostile": "hostile country",
	&"neutral": "neutral country"
}


## `info` = StaffMapCard.info() with "relation" and "control"; `place` = its place name or "".
static func line(info: Dictionary, place: String) -> String:
	var ground := PackedStringArray([_t(info["name"]), info["elevation"]])
	if info["road"]:
		ground.append(_t("road"))
	if info["river"]:
		ground.append(_t("river"))
	var parts := PackedStringArray()
	parts.append(place if place != "" else String(info["hex"]))
	parts.append(", ".join(ground))
	var country: String = info["country"]
	if country != "":
		var words := _t(StaffMapCountries.NAMES.get(country, country))
		if RELATIONS.has(info["relation"]):
			words += ", " + _t(RELATIONS[info["relation"]])
		parts.append(words)
	if String(info["control"]) != "":
		parts.append(info["control"])
	return " · ".join(parts)


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
