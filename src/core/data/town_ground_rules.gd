class_name TownGroundRules
extends Resource
## The numbers of the town ground bake (TASK-274a, ADR 0048): data/map/town_ground.tres. One source
## of truth: the importer (tools/import_map_town.py `read_rules`) parses this file, so a changed
## number needs `tools/import_map.py --profile=layer --town-ground-only`. The game reads only the
## tag tables, whose indices are baked into the layer chunks (append-only).
## Arrays named `apron_*` / `fill_*` have one entry per Zone; `*_tags` are "key=value|value".

## Ground class of a 4 m cell (append-only, baked).
enum Ground {
	NONE,
	SETTS,
	SLABS,
	ASPHALT,
	GRAVEL,
	LAWN,
	ROUGH_GRASS,
	SCRUB,
	TRODDEN,
}
## Zone of a 32 m cell (append-only, baked).
enum Zone {
	NONE,
	OLD_TOWN,
	INNER_CITY,
	BLOCK_ESTATE,
	DETACHED_HOUSES,
	OUTSKIRTS,
	WASTELAND,
	VILLAGE,
	LARGE_VILLAGE,
}

const PATH := "res://data/map/town_ground.tres"

static var _shipped: TownGroundRules
static var _load_mutex := Mutex.new()

## Kinds of area polygons (TownData.area_kinds); entry 0 is "". The first match wins for one
## element; `highway` values need `area=yes`.
@export var area_tags: PackedStringArray
## Ground class of each kind; 0 = the area only feeds the zones.
@export var area_classes: PackedByteArray
## Kinds that are setts instead of slabs in the old town.
@export var square_tags: PackedStringArray
## Kinds whose largest polygon near the place node is the centre of a town.
@export var centre_tags: PackedStringArray
@export var residential_tags: PackedStringArray
@export var outskirts_tags: PackedStringArray
@export var wasteland_tags: PackedStringArray
## `surface=*` values (TownData.area_surfaces), "canonical|alias"; entry 0 is untagged / unknown.
@export var surfaces: PackedStringArray
## Ground class that a surface gives an area polygon.
@export var surface_classes: PackedByteArray
## Surfaces (canonical) on which a path or footway is trodden earth.
@export var unpaved_surfaces: PackedStringArray
@export var settlement_min_buildings: int
@export var town_min_ha: float
@export var large_village_min_ha: float
## A place node this far from a settlement still belongs to it.
@export var place_snap_m: float
@export var centre_square_m: float
@export var reach_city_m: float
@export var reach_town_m: float
@export var old_town_city_m: float
@export var old_town_town_m: float
@export var old_town_coverage: float
@export var inner_city_m: float
@export var inner_town_m: float
@export var inner_coverage: float
@export var wasteland_free_m: float
@export var block_share: float
@export var block_types: PackedStringArray
@export var block_min_levels: int
@export var block_min_height_m: float
@export var block_min_area_m2: float
## Width of the strip around the footprints, metres (0 = none), and its ground.
@export var apron_m: PackedInt32Array
@export var apron_class: PackedByteArray
@export var apron_gravel_percent: PackedByteArray
@export var apron_trodden_percent: PackedByteArray
## The other ground of a zone: `fill_class`, or `fill_other_class` in that share of 16 m patches.
@export var fill_class: PackedByteArray
@export var fill_other_class: PackedByteArray
@export var fill_other_percent: PackedByteArray


## The shipped rules; the first call may come from several worker threads at once.
static func shipped() -> TownGroundRules:
	if _shipped == null:
		# Loaded outside the lock: a load on a worker may wait for the main thread.
		var made := load(PATH) as TownGroundRules
		_load_mutex.lock()
		if _shipped == null:
			_shipped = made
		_load_mutex.unlock()
	return _shipped


## Area kind of a "key=value" tag; 0 when there is none.
func area_kind(tag: String) -> int:
	var key := tag.get_slice("=", 0)
	var value := tag.get_slice("=", 1)
	for i in range(1, area_tags.size()):
		if area_tags[i].get_slice("=", 0) != key:
			continue
		if value in area_tags[i].get_slice("=", 1).split("|"):
			return i
	return 0


## "" when the tables agree in length, else what is wrong.
func problem() -> String:
	if area_classes.size() != area_tags.size():
		return "%d area kinds but %d classes" % [area_tags.size(), area_classes.size()]
	if surface_classes.size() != surfaces.size():
		return "%d surfaces but %d classes" % [surfaces.size(), surface_classes.size()]
	for column: Variant in [
		apron_m,
		apron_class,
		apron_gravel_percent,
		apron_trodden_percent,
		fill_class,
		fill_other_class,
		fill_other_percent
	]:
		if column.size() != Zone.size():
			return "a zone table without one entry per zone"
	return ""
