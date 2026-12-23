extends TestCase
## Game data (data/units/*.tres) agrees with the unit catalog (docs/design/units/units/<id>/
## unit.json, TASK-037). Test-only read of the catalog: the game itself never reads docs/.

const UNITS_DIR := "res://data/units"
const CATALOG := "res://docs/design/units/units/%s/unit.json"
## The catalog names the real vehicle's class; the game has one class for every squad carrier with
## an autocannon (GDD "IFV derivation"), so an armoured personnel carrier plays as `ifv`.
const GAME_CLASS_OF_CATALOG_CLASS := {"apc": "ifv"}


func _catalog_entry(unit_id: StringName) -> Dictionary:
	var path := CATALOG % unit_id
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		return {}
	return json.data


func test_every_unit_matches_its_catalog_entry() -> void:
	var checked := 0
	for file in DirAccess.get_files_at(UNITS_DIR):
		if not file.ends_with(".tres"):
			continue
		var definition := load(UNITS_DIR.path_join(file)) as UnitDefinition
		var entry := _catalog_entry(definition.id)
		assert_false(entry.is_empty(), "%s has a readable catalog entry" % definition.id)
		if entry.is_empty():
			continue
		checked += 1
		assert_eq(entry.get("real_name"), definition.display_name, "%s real_name" % definition.id)
		var catalog_class := String(entry.get("class"))
		assert_eq(
			GAME_CLASS_OF_CATALOG_CLASS.get(catalog_class, catalog_class),
			String(definition.unit_class),
			"%s class" % definition.id
		)
		assert_eq(entry.get("mobility"), String(definition.mobility), "%s mobility" % definition.id)
		var operators: Array = entry.get("operators", [])
		for faction in FactionRegistry.all():
			if faction.has_unit(definition):
				assert_true(
					String(faction.id) in operators,
					"%s: %s is not among the catalog operators" % [definition.id, faction.id]
				)
	assert_true(checked > 0, "at least one unit checked")


## Weapon ranges in metres (TASK-131a): the catalog's effective / maximum / minimum range, each
## with a provenance source, are the game data's.
func test_every_unit_range_matches_its_catalog_entry() -> void:
	var checked := 0
	for file in DirAccess.get_files_at(UNITS_DIR):
		if not file.ends_with(".tres"):
			continue
		var definition := load(UNITS_DIR.path_join(file)) as UnitDefinition
		var entry := _catalog_entry(definition.id)
		if entry.is_empty():
			continue
		checked += 1
		var provenance: Dictionary = entry.get("provenance", {})
		var expected := {
			"effective_range_m": definition.effective_range_m,
			"max_range_m": definition.max_range_m,
			"min_range_m": definition.min_range_m,
		}
		for key: String in expected:
			var value := int(entry.get(key, 0))
			assert_eq(value, expected[key], "%s %s" % [definition.id, key])
			if value != 0:
				var source: Dictionary = provenance.get(key, {})
				assert_false(
					String(source.get("source", "")).is_empty(),
					"%s %s source" % [definition.id, key]
				)
				assert_true(source.has("verified"), "%s %s verified" % [definition.id, key])
	assert_true(checked > 0, "at least one unit checked")


## Faction colours and camouflage palettes (data/factions/*.tres) are the catalog's
## (docs/design/units/factions/<id>.json).
func test_every_faction_matches_its_catalog_palette() -> void:
	var checked := 0
	for faction in FactionRegistry.all():
		var path := "res://docs/design/units/factions/%s.json" % faction.id
		assert_true(FileAccess.file_exists(path), "%s has a catalog entry" % faction.id)
		if not FileAccess.file_exists(path):
			continue
		var entry: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		checked += 1
		assert_eq(faction.color.to_html(false), String(entry["color"]).trim_prefix("#"), "color")
		assert_eq(
			faction.vest_color.to_html(false), String(entry["vest_color"]).trim_prefix("#"), "vest"
		)
		var camo: Array = entry["camo"]
		assert_eq(faction.camo.size(), camo.size(), "%s camo size" % faction.id)
		for i in mini(faction.camo.size(), camo.size()):
			assert_eq(
				faction.camo[i].to_html(false),
				String(camo[i]).trim_prefix("#"),
				"%s camo %d" % [faction.id, i]
			)
	assert_true(checked > 0, "at least one faction checked")


func test_catalog_lists_the_msta() -> void:
	var ids: Array[StringName] = []
	for definition in CatalogUnits.definitions():
		ids.append(definition.id)
	assert_true(ids.has(&"2s19_msta_s"), "2S19 Msta-S in the catalog")


func test_class_order_lists_the_howitzer_after_the_rocket_artillery() -> void:
	assert_eq(CatalogUnits.CLASS_ORDER, [&"infantry", &"ifv", &"tank", &"mlrs", &"sp_artillery"])
