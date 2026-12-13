class_name BuildingStyleData
extends Resource
## The style rules of the real buildings (TASK-196a, ADR 0043 decision 6): which wall and roof
## material a building gets from its type, era and a footprint hash (BuildingStyle.pick). Data in
## data/buildings/building_styles.tres. Colours are sRGB target average colours: the shader
## multiplies a texture layer's detail by target / layer average, so a colour is what the building
## reads as from afar and the texture only adds structure.
##
## Texture layers (`layer_names`, one folder each under assets/third_party/textures/buildings/,
## packed into the texture array by tools/build_building_textures.sh): `layer_repeat_m` is the real
## size of one texture repeat. A wall / roof **kind** (`wall_kinds`, `roof_kinds`) owns one or more
## layers (variants, picked by hash) and a palette of target colours. A **type** (`type_names`) has
## a wall and a roof weight table per era (3 eras x kinds, era major), per-era weights of its own
## and a colour jitter. The era-dependent window grid, door rule and plinth are TASK-196b.

const PATH := "res://data/buildings/building_styles.tres"
const ERAS := 3
const ERA_PRE_WAR := 0
const ERA_SOCIALIST := 1
const ERA_MODERN := 2

static var _shipped: BuildingStyleData
static var _load_mutex := Mutex.new()

## Texture array layers: folder name, real size of one repeat (metres).
@export var layer_names: PackedStringArray
@export var layer_repeat_m: PackedFloat32Array

## Wall kinds, the layers of each (Array of PackedInt32Array) and its target colours
## (Array of PackedColorArray; plaster: the regional palette).
@export var wall_kinds: PackedStringArray
@export var wall_kind_layers: Array
@export var wall_kind_colours: Array
## `building:material` values (BuildingTags names) a wall kind overrides the hash for
## ("kind=value|value").
@export var wall_aliases: PackedStringArray

## Roof kinds, layers and colours as for the walls.
@export var roof_kinds: PackedStringArray
@export var roof_kind_layers: Array
@export var roof_kind_colours: Array
## `roof:material` values a roof kind overrides the hash for ("kind=value|value").
@export var roof_aliases: PackedStringArray
## The roof kinds a flat roof may get without a tag (the others are pitched).
@export var flat_roof_kinds: PackedStringArray

## Era starts (years): below the first is pre-war, below the second 1960-89, then modern.
@export var era_starts := PackedInt32Array([1960, 1990])
## Without `start_date`: a coarse cell (settlement) gets one dominant era, its weight multiplied
## by `cell_era_boost`.
@export var cell_m := 500.0
@export var cell_era_boost := 10.0

## Types (one entry per type; the arrays below are parallel to it): the OSM `building=*` names
## (BuildingTags) and BuildingDefaults classes ("|"-separated) a type covers.
@export var type_names: PackedStringArray
@export var type_osm: PackedStringArray
@export var type_classes: PackedStringArray
## Type of a building neither lists.
@export var fallback_type := "house"
@export var type_floor_heights_m: PackedFloat32Array
## Brightness jitter of the target colours (share, +-).
@export var type_colour_jitter: PackedFloat32Array
## Share of each era without `start_date` (3 entries per type).
@export var type_era_weights: Array
## Wall / roof kind weights, era major (3 x kinds entries per type).
@export var type_wall_weights: Array
@export var type_roof_weights: Array

## Hot-path tables of BuildingStyle._resolve, built by `prepare` (read only afterwards, so safe from
## several threads): OSM type / class name -> type index, alias value -> kind index, cumulative
## shares (era per type and dominant era; wall / roof / flat-roof kinds per type and era), linear
## palette colours per kind.
var type_by_osm := {}
var type_by_class := {}
var wall_by_alias := {}
var roof_by_alias := {}
var fallback_index := 0
var era_cum: Array = []
var wall_cum: Array = []
var roof_cum: Array = []
var flat_roof_cum: Array = []
var wall_pal_n := PackedInt32Array()
var roof_pal_n := PackedInt32Array()
var wall_lin: Array = []
var roof_lin: Array = []


static func shipped() -> BuildingStyleData:
	if _shipped == null:
		_load_mutex.lock()
		if _shipped == null:
			var loaded := load(PATH) as BuildingStyleData
			loaded.prepare()
			_shipped = loaded
		_load_mutex.unlock()
	return _shipped


## Builds the hot-path tables (call once before sharing the resource between threads; `shipped`
## does).
func prepare() -> void:
	type_by_osm = {}
	type_by_class = {}
	for t in type_names.size():
		for value in type_osm[t].split("|"):
			if value != "" and not type_by_osm.has(value):
				type_by_osm[value] = t
		for value in type_classes[t].split("|"):
			if value != "" and not type_by_class.has(value):
				type_by_class[value] = t
	wall_by_alias = _alias_index(wall_aliases, wall_kinds)
	roof_by_alias = _alias_index(roof_aliases, roof_kinds)
	fallback_index = type_names.find(fallback_type)
	var wall_w := []
	var roof_w := []
	var flat_w := []
	for t in type_names.size():
		var walls := []
		var roofs := []
		var flats := []
		for era in ERAS:
			walls.append(era_weights(type_wall_weights, t, era, wall_kinds.size()))
			var roof := era_weights(type_roof_weights, t, era, roof_kinds.size())
			roofs.append(roof)
			flats.append(_restricted(roof, roof_kinds, flat_roof_kinds))
		wall_w.append(walls)
		roof_w.append(roofs)
		flat_w.append(flats)
	wall_cum = _cumulative_tables(wall_w)
	roof_cum = _cumulative_tables(roof_w)
	flat_roof_cum = _cumulative_tables(flat_w)
	wall_pal_n = PackedInt32Array()
	for colours: PackedColorArray in wall_kind_colours:
		wall_pal_n.append(colours.size())
	roof_pal_n = PackedInt32Array()
	for colours: PackedColorArray in roof_kind_colours:
		roof_pal_n.append(colours.size())
	wall_lin = _linear_palettes(wall_kind_colours)
	roof_lin = _linear_palettes(roof_kind_colours)
	era_cum = []
	for t in type_names.size():
		var base: PackedFloat32Array = type_era_weights[t]
		var variants := []
		for dominant in range(-1, ERAS):
			var w := Array(base)
			if dominant >= 0:
				w[dominant] *= cell_era_boost
			var sum: float = w[0] + w[1] + w[2]
			variants.append(PackedFloat32Array([w[0] / sum, (w[0] + w[1]) / sum]))
		era_cum.append(variants)


func _alias_index(aliases: PackedStringArray, kinds: PackedStringArray) -> Dictionary:
	var index := {}
	for entry in aliases:
		var parts := entry.split("=")
		if parts.size() == 2 and kinds.has(parts[0]):
			for value in parts[1].split("|"):
				index[value] = kinds.find(parts[0])
	return index


## Normalised weights of one era of a type's table (`kinds` entries; sums to 1, even).
func era_weights(table: Array, type_index: int, era: int, kinds: int) -> PackedFloat32Array:
	var all: PackedFloat32Array = table[type_index]
	var out := PackedFloat32Array()
	var sum := 0.0
	for k in kinds:
		var w := all[era * kinds + k]
		out.append(w)
		sum += w
	if sum <= 0.0:
		out.fill(1.0 / kinds)
		return out
	for k in kinds:
		out[k] /= sum
	return out


## "" when the tables are well formed, else what is wrong.
func problem() -> String:
	if layer_names.is_empty() or layer_names.size() != layer_repeat_m.size():
		return "layer arrays differ in length"
	var kinds := _kind_problem(wall_kinds, wall_kind_layers, wall_kind_colours)
	if kinds == "":
		kinds = _kind_problem(roof_kinds, roof_kind_layers, roof_kind_colours)
	if kinds != "":
		return kinds
	return _type_problem()


func _kind_problem(kinds: PackedStringArray, layers: Array, colours: Array) -> String:
	if kinds.is_empty() or layers.size() != kinds.size() or colours.size() != kinds.size():
		return "kind arrays differ in length"
	for kind_layers: PackedInt32Array in layers:
		if kind_layers.is_empty():
			return "a kind has no layer"
		for layer in kind_layers:
			if layer < 0 or layer >= layer_names.size():
				return "layer %d out of range" % layer
	for kind_colours: PackedColorArray in colours:
		if kind_colours.is_empty():
			return "a kind has no colour"
	return ""


func _type_problem() -> String:
	var n := type_names.size()
	var sizes := [
		type_osm.size(),
		type_classes.size(),
		type_floor_heights_m.size(),
		type_colour_jitter.size(),
		type_era_weights.size(),
		type_wall_weights.size(),
		type_roof_weights.size()
	]
	if sizes.any(func(size: int) -> bool: return size != n):
		return "type arrays differ in length"
	if not fallback_type in type_names:
		return "fallback type is not a type"
	for t in n:
		var counts := [
			[type_era_weights[t], ERAS, "era"],
			[type_wall_weights[t], ERAS * wall_kinds.size(), "wall"],
			[type_roof_weights[t], ERAS * roof_kinds.size(), "roof"],
		]
		for entry: Array in counts:
			if (entry[0] as PackedFloat32Array).size() != entry[1]:
				return "%s: %s weights need %d entries" % [type_names[t], entry[2], entry[1]]
	return ""


static func _linear_palettes(palettes: Array) -> Array:
	var out := []
	for palette: PackedColorArray in palettes:
		var colours := PackedColorArray()
		for c in palette:
			colours.append(c.srgb_to_linear())
		out.append(colours)
	return out


## `weights` kept only for the kinds in `allowed`, normalised (the allowed kinds equally when none
## of them has weight).
static func _restricted(
	weights: PackedFloat32Array, kinds: PackedStringArray, allowed: PackedStringArray
) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var sum := 0.0
	for k in kinds.size():
		var w := weights[k] if kinds[k] in allowed else 0.0
		out.append(w)
		sum += w
	for k in kinds.size():
		if sum > 0.0:
			out[k] /= sum
		else:
			out[k] = 1.0 / allowed.size() if kinds[k] in allowed else 0.0
	return out


static func _cumulative_tables(tables: Array) -> Array:
	var out := []
	for per_era: Array in tables:
		var eras := []
		for w: PackedFloat32Array in per_era:
			var cum := PackedFloat32Array()
			var acc := 0.0
			for x in w:
				acc += x
				cum.append(acc)
			eras.append(cum)
		out.append(eras)
	return out
