class_name BuildingDefaults
extends Resource
## Defaults of the building masses (TASK-194a, ADR 0043 decision 6): what a building from the layer
## chunks gets where OSM is silent (73 % of the Suwałki buildings are an untagged `building=yes`).
## data/buildings/building_defaults.tres. Metres and degrees unless stated otherwise.
##
## A building's type id (BuildingTags) picks a **class** (`class_types`); a vague type (untagged,
## `residential`, ... in `vague_types`) is classed by the footprint heuristic instead (`classify`):
## area and aspect ratio of the minimal-area bounding rectangle against the thresholds below.
## Each class carries the floors, floor heights, roof shapes (one picked by a hash of the building
## id when several are listed), pitch range and eaves overhang of its buildings. The class arrays
## are parallel (one entry per class). `class_regions` is unused for now ("" = the whole theatre):
## a later per-region table appends entries with a region key.

const PATH := "res://data/buildings/building_defaults.tres"
## Classes the footprint heuristic gives; each must be in `class_names`.
const SHED := "shed"
const HOUSE := "house"
const BARN := "barn"
const HALL := "hall"
const BLOCK := "apartments"
const HEURISTIC_CLASSES: Array[String] = [SHED, HOUSE, BARN, HALL, BLOCK]

static var _shipped: BuildingDefaults
static var _load_mutex := Mutex.new()

## Class names (one entry per class; the arrays below are parallel to it).
@export var class_names: PackedStringArray
## OSM `building=*` values (BuildingTags canonical names, "|"-separated) that use the class; the
## first one is the type id a heuristic building of the class resolves to.
@export var class_types: PackedStringArray
## Region key of the class entry ("" = everywhere; unused before per-region tables).
@export var class_regions: PackedStringArray
## Floors of a building without `building:levels`.
@export var floors: PackedInt32Array
## Height of each floor above the ground floor.
@export var floor_heights_m: PackedFloat32Array
## Height of the ground floor (3.8 m for apartments and shops).
@export var ground_floor_heights_m: PackedFloat32Array
## Ground floor height of a building tagged with `building:levels` (each level is otherwise one
## `floor_heights_m`): 3.8 m for apartments and shops, a plain floor for the rest (a tagged
## one-level barn is 3 m, not the 6 m of an untagged one).
@export var level_ground_floor_heights_m: PackedFloat32Array
## Eaves height added by footprint area for an untagged building: `area_heights_m` at
## `area_height_full_m2` and above, linear from 0 m2 (halls 7-9 m by area).
@export var area_heights_m: PackedFloat32Array
@export var area_height_full_m2: PackedFloat32Array
## Default roof shapes (BuildingTags roof shape names, "|"-separated; one picked by hash).
@export var roof_shapes: PackedStringArray
## Roof pitch range; the pitch is picked inside it by hash.
@export var pitch_min_deg: PackedFloat32Array
@export var pitch_max_deg: PackedFloat32Array
## Eaves overhang of pitched roofs (every side).
@export var overhangs_m: PackedFloat32Array

## Class of a type id that no class lists.
@export var fallback_class := "house"
## Types classed by the footprint heuristic ("" = untagged / unknown, type id 0).
@export var vague_types := PackedStringArray(["", "residential"])

@export_group("Heuristic")
## Below this footprint area a vague building is a shed.
@export var shed_max_area_m2 := 40.0
## From this area on a vague building is a hall.
@export var hall_min_area_m2 := 1500.0
## From this area and aspect ratio (long / short side of the minimal rectangle) on: a barn.
@export var barn_min_area_m2 := 120.0
@export var barn_min_aspect := 2.2
## From this area on (and not a barn): an apartment block.
@export var block_min_area_m2 := 400.0
## A vague footprint at most this wide and at least this long for its width (a garage row, a
## lean-to strip along a wall, a covered walkway) is a low `strip_class` building, not a barn.
@export var strip_max_width_m := 5.0
@export var strip_min_aspect := 8.0
@export var strip_class := "shed"

@export_group("Shape")
## Lowest eaves height (a tagged total height below roof rise + this keeps this eaves height).
@export var min_eaves_m := 2.2
## Overhang of a flat roof on a rectangle (no parapet).
@export var flat_overhang_m := 0.1

## Class index by type id, built on first use (thread-safe like BuildingGeometry's decode).
var _class_of_type := PackedInt32Array()
var _vague := PackedByteArray()
var _class_type_ids := PackedInt32Array()
var _class_roofs: Array[PackedStringArray] = []
var _roof_ids := {}
var _indexed := false
var _mutex := Mutex.new()


## The shipped table; the first call may come from several worker threads at once (locked).
static func shipped() -> BuildingDefaults:
	if _shipped == null:
		_load_mutex.lock()
		if _shipped == null:
			_shipped = load(PATH) as BuildingDefaults
		_load_mutex.unlock()
	return _shipped


func class_index(name: String) -> int:
	return class_names.find(name)


## Class index of type id `type_id` (BuildingTags), or -1 when the type is vague (use `classify`).
func class_of_type(type_id: int) -> int:
	_ensure_index()
	if type_id >= 0 and type_id < _vague.size() and _vague[type_id] != 0:
		return -1
	if type_id <= 0 or type_id >= _class_of_type.size():
		return class_index(fallback_class)
	return _class_of_type[type_id]


## Heuristic class index of a vague building from its footprint area (m2) and the aspect ratio of
## its minimal-area rectangle (long / short, >= 1) and short side `width_m`.
func classify(area_m2: float, aspect: float, width_m := INF) -> int:
	var name := HOUSE
	if width_m <= strip_max_width_m and aspect >= strip_min_aspect:
		name = strip_class
	elif area_m2 < shed_max_area_m2:
		name = SHED
	elif area_m2 >= hall_min_area_m2:
		name = HALL
	elif area_m2 >= barn_min_area_m2 and aspect >= barn_min_aspect:
		name = BARN
	elif area_m2 >= block_min_area_m2:
		name = BLOCK
	return class_index(name)


## Type id (BuildingTags) a building of class `index` resolves to: the first type it lists.
func class_type_id(index: int) -> int:
	_ensure_index()
	return _class_type_ids[index]


## Default roof shape names of class `index` (split `roof_shapes` entry).
func class_roof_shapes(index: int) -> PackedStringArray:
	_ensure_index()
	return _class_roofs[index]


## BuildingTags roof shape id of canonical name `name` (0 when it is not in the table).
func roof_shape_id(name: String) -> int:
	_ensure_index()
	return _roof_ids.get(name, 0)


## Eaves height of class `index` with `levels` floors (0 = the class default) and `area_m2`.
func eaves_height(index: int, levels: int, area_m2: float) -> float:
	if levels > 0:
		return level_ground_floor_heights_m[index] + (levels - 1) * floor_heights_m[index]
	var height := (
		ground_floor_heights_m[index] + maxi(floors[index] - 1, 0) * floor_heights_m[index]
	)
	if area_height_full_m2[index] > 0.0:
		height += area_heights_m[index] * clampf(area_m2 / area_height_full_m2[index], 0.0, 1.0)
	return height


## "" when the tables are well formed, else what is wrong.
func problem() -> String:
	var n := class_names.size()
	if n == 0:
		return "no classes"
	for column: Variant in [
		class_types,
		class_regions,
		floors,
		floor_heights_m,
		ground_floor_heights_m,
		level_ground_floor_heights_m,
		area_heights_m,
		area_height_full_m2,
		roof_shapes,
		pitch_min_deg,
		pitch_max_deg,
		overhangs_m,
	]:
		if column.size() != n:
			return "class arrays differ in length"
	for name in HEURISTIC_CLASSES + [fallback_class, strip_class]:
		if class_index(name) < 0:
			return "class '%s' is missing" % name
	for i in n:
		var wrong := _class_problem(i)
		if wrong != "":
			return wrong
	return ""


func _class_problem(i: int) -> String:
	var tags := BuildingTags.shipped()
	for type in class_types[i].split("|"):
		if tags.type_id(type) == 0:
			return "class %s lists unknown type '%s'" % [class_names[i], type]
	for shape in roof_shapes[i].split("|"):
		if tags.roof_shape_id(shape) == 0:
			return "class %s lists unknown roof shape '%s'" % [class_names[i], shape]
	if pitch_min_deg[i] > pitch_max_deg[i] or floors[i] < 1:
		return "class %s has a bad pitch range or floor count" % class_names[i]
	return ""


func _ensure_index() -> void:
	if _indexed:
		return
	_mutex.lock()
	if not _indexed:
		var tags := BuildingTags.shipped()
		var by_type := PackedInt32Array()
		by_type.resize(tags.types.size())
		by_type.fill(class_index(fallback_class))
		for i in class_names.size():
			for type in class_types[i].split("|"):
				var id := tags.type_id(type)
				if id > 0:
					by_type[id] = i
		var vague := PackedByteArray()
		vague.resize(tags.types.size())
		for type in vague_types:
			if type == "":
				vague[0] = 1
			elif tags.type_id(type) > 0:
				vague[tags.type_id(type)] = 1
		var type_ids := PackedInt32Array()
		var roofs: Array[PackedStringArray] = []
		for i in class_names.size():
			type_ids.append(tags.type_id(class_types[i].split("|")[0]))
			roofs.append(roof_shapes[i].split("|"))
		var roof_ids := {}
		for id in range(1, tags.roof_shapes.size()):
			roof_ids[BuildingTags.name_in(tags.roof_shapes, id)] = id
		_class_type_ids = type_ids
		_class_roofs = roofs
		_roof_ids = roof_ids
		_class_of_type = by_type
		_vague = vague
		_indexed = true
	_mutex.unlock()


## Drops the type index (after a table was changed in code, tests).
func reindex() -> void:
	_mutex.lock()
	_indexed = false
	_mutex.unlock()
