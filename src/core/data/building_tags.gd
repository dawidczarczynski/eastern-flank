class_name BuildingTags
extends Resource
## The tag tables of the real buildings (TASK-193, ADR 0043): data/map/building_tags.tres. A
## BuildingGeometry stores its OSM tags as ids into these tables; id 0 is always "untagged or
## unknown" (`building=yes`, a value missing from the table, no tag). One source of truth: the
## importer (tools/import_map_buildings.py `read_tag_tables`) parses this file, so a new value is
## appended here (never inserted: the ids are baked into the layer chunks) and the layer
## re-imported.
## Each entry is a canonical OSM value, optionally followed by aliases after "|"
## ("wood|timber"); values are matched lower-case with spaces and "-" read as "_".
## `colour_names` / `colour_values` map the named `roof:colour` values to 0xRRGGBB; a hex value
## ("#a32", "#aa3322") is read directly. A stored colour of 0 is untagged (black is stored as
## 0x010101).

const PATH := "res://data/map/building_tags.tres"

static var _shipped: BuildingTags
static var _load_mutex := Mutex.new()

## `building=*` values (and the `man_made` structures, which take their type from `man_made`
## when `building` is missing or "yes"). Entry 0 is "".
@export var types: PackedStringArray
## `building:material=*` values. Entry 0 is "".
@export var materials: PackedStringArray
## `roof:shape=*` values. Entry 0 is "".
@export var roof_shapes: PackedStringArray
## `roof:material=*` values. Entry 0 is "".
@export var roof_materials: PackedStringArray
## Named `roof:colour` values and their 0xRRGGBB colours (same length).
@export var colour_names: PackedStringArray
@export var colour_values: PackedInt32Array


## The shipped tables; the first call may come from several worker threads at once (locked,
## TASK-194a builds off the main thread).
static func shipped() -> BuildingTags:
	if _shipped == null:
		_load_mutex.lock()
		if _shipped == null:
			_shipped = load(PATH) as BuildingTags
		_load_mutex.unlock()
	return _shipped


## Id of `value` in `table` (one of the arrays above): the entry whose canonical name or an alias
## equals the normalised value; 0 when there is none.
static func id_in(table: PackedStringArray, value: String) -> int:
	var key := normalise(value)
	if key == "":
		return 0
	for i in range(1, table.size()):
		if key in table[i].split("|"):
			return i
	return 0


## Canonical name of id `id` in `table` ("" for 0 or an unknown id).
static func name_in(table: PackedStringArray, id: int) -> String:
	if id <= 0 or id >= table.size():
		return ""
	return table[id].split("|")[0]


## Lower case, trimmed, spaces and "-" as "_".
static func normalise(value: String) -> String:
	return value.strip_edges().to_lower().replace(" ", "_").replace("-", "_")


func type_id(value: String) -> int:
	return id_in(types, value)


func type_name(id: int) -> String:
	return name_in(types, id)


func material_id(value: String) -> int:
	return id_in(materials, value)


func roof_shape_id(value: String) -> int:
	return id_in(roof_shapes, value)


func roof_material_id(value: String) -> int:
	return id_in(roof_materials, value)


## "" when the tables are well formed, else what is wrong.
func problem() -> String:
	for table: PackedStringArray in [types, materials, roof_shapes, roof_materials]:
		if table.is_empty() or table[0] != "":
			return "a table does not start with the untagged entry"
		var seen := {}
		for i in range(1, table.size()):
			for name in table[i].split("|"):
				if name == "" or name != normalise(name) or seen.has(name):
					return "bad or repeated value '%s'" % name
				seen[name] = true
	if colour_names.size() != colour_values.size():
		return "colour names and values differ in length"
	return ""
