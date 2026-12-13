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
## and a colour jitter.
##
## Facade grammar (TASK-196b, BuildingFacadeLayout, building_facade.gdshaderinc): per type and era
## (`facade_*` arrays of 3 entries per type, index type * 3 + era) the window size, the bay spacing
## (window centre to centre), the sill height, the share of the bays that carry a window and the
## plinth height; per type the door rule (DOOR_*), door / gate size and colour, whether the gable
## walls stay blank and whether the windows are one continuous strip; per era the weathering
## strengths (`weather_*`) and the window frame colour. Floors of the grammar are
## `type_floor_heights_m` high.
##
## Variety per building (TASK-196b playtest 1; hashed in the shader from the building's seed, no
## per-building data): the window size jitters within `facade_window_jitter` /
## `facade_window_h_jitter` (share, +-; mirrored by BuildingFacadeLayout), the plinth height within
## `facade_plinth_jitter_m`; the frame colour is one of FRAME_VARIANTS per era, the glass one of
## PALETTE_N tints; windows get curtains, old houses shutters and lighter surrounds, plinths a
## paint colour, each by a per-era / per-style share; walls a small tint and a macro noise around
## their colour (mean 1: nothing darker on average). `layer_lattice` is the cell grid of each
## texture layer the shader's anti-tiling may shift a repeat by without breaking its pattern.

const PATH := "res://data/buildings/building_styles.tres"
const ERAS := 3
const ERA_PRE_WAR := 0
const ERA_SOCIALIST := 1
const ERA_MODERN := 2
## Door rules of a type: none, one door on the street-side wall, one gate on the long wall that
## faces the street.
const DOOR_NONE := 0
const DOOR_STREET := 1
const DOOR_GATE := 2
## Frame colours per era and colours per variety palette (curtains, shutters, plinths, glass).
const FRAME_VARIANTS := 4
const PALETTE_N := 4

static var _shipped: BuildingStyleData
static var _load_mutex := Mutex.new()

## Texture array layers: folder name, real size of one repeat (metres).
@export var layer_names: PackedStringArray
@export var layer_repeat_m: PackedFloat32Array
## Per layer: the pattern cells of one repeat (x across, y down; 0 = no pattern on that axis, any
## shift) and the shift of a row of cells per row down (share of a cell: 0.5 = running bond). The
## anti-tiling of the shader shifts each patch of a wall by whole cells only.
@export var layer_lattice: PackedVector3Array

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

## Facade grammar per type and era (index type * 3 + era): window width / height, bay spacing
## (centre to centre), sill height above the floor (metres), the share of the bays with a window
## (spread evenly) and the darker plinth's height.
@export var facade_window_w_m: PackedFloat32Array
@export var facade_window_h_m: PackedFloat32Array
@export var facade_spacing_m: PackedFloat32Array
@export var facade_sill_m: PackedFloat32Array
@export var facade_window_share: PackedFloat32Array
@export var facade_plinth_m: PackedFloat32Array
## Share of the buildings of a type and era with shutters beside their windows.
@export var facade_shutter_share: PackedFloat32Array
## Per type: the per-building jitter of the window width / height (share, +-) and of the plinth
## height (metres, +-).
@export var facade_window_jitter: PackedFloat32Array
@export var facade_window_h_jitter: PackedFloat32Array
@export var facade_plinth_jitter_m: PackedFloat32Array
## Per type: door rule (DOOR_*), door or gate width / height (metres) and its sRGB colour; 1 when
## the gable walls (the ends of the long axis) carry no window; 1 when the windows of a wall are
## one continuous strip (window height and sill of the facade arrays).
@export var facade_door_rule: PackedInt32Array
@export var facade_door_w_m: PackedFloat32Array
@export var facade_door_h_m: PackedFloat32Array
@export var facade_door_colours: PackedColorArray
@export var facade_gable_blank: PackedInt32Array
@export var facade_strip: PackedInt32Array
## Per era: FRAME_VARIANTS sRGB window frame colours (era major, one per building); how much
## the plinth darkens (share of the albedo), the strength of the stains under the sills, of the
## moss / dirt on the roofs and the lift of new plaster (share of the albedo).
@export var facade_frame_colours: PackedColorArray
@export var weather_plinth_dark: PackedFloat32Array
@export var weather_stain: PackedFloat32Array
@export var weather_roof_moss: PackedFloat32Array
@export var weather_new_plaster: PackedFloat32Array
## Per era: the share of the windows with a curtain, of the buildings whose windows have a
## transom, whose plinth is painted and whose windows have a lighter surround.
@export var facade_curtain_share: PackedFloat32Array
@export var facade_transom_share: PackedFloat32Array
@export var facade_plinth_paint_share: PackedFloat32Array
@export var facade_surround_share: PackedFloat32Array
## PALETTE_N sRGB colours each: curtains, shutters, painted plinths, glass.
@export var facade_curtain_colours: PackedColorArray
@export var facade_shutter_colours: PackedColorArray
@export var facade_plinth_colours: PackedColorArray
@export var facade_glass_colours: PackedColorArray
## Per wall tint and macro noise of the walls (share of the albedo, +-, mean 1).
@export var weather_wall_tint := 0.05
@export var weather_wall_macro := 0.08
## Length range of a stain under a sill (metres; hashed per window).
@export var weather_stain_min_m := 0.5
@export var weather_stain_max_m := 1.5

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
	if (
		layer_names.is_empty()
		or layer_names.size() != layer_repeat_m.size()
		or layer_names.size() != layer_lattice.size()
	):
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
	var facade := _facade_problem(n)
	if facade != "":
		return facade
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


func _facade_problem(n: int) -> String:
	var per_era: Array[PackedFloat32Array] = [
		facade_window_w_m,
		facade_window_h_m,
		facade_spacing_m,
		facade_sill_m,
		facade_window_share,
		facade_plinth_m,
		facade_shutter_share,
	]
	for values in per_era:
		if values.size() != n * ERAS:
			return "facade arrays need %d entries (type x era)" % (n * ERAS)
	var per_type := [
		facade_door_rule.size(),
		facade_door_w_m.size(),
		facade_door_h_m.size(),
		facade_door_colours.size(),
		facade_gable_blank.size(),
		facade_strip.size(),
		facade_window_jitter.size(),
		facade_window_h_jitter.size(),
		facade_plinth_jitter_m.size(),
	]
	if per_type.any(func(size: int) -> bool: return size != n):
		return "facade type arrays differ in length"
	var eras := [
		weather_plinth_dark.size(),
		weather_stain.size(),
		weather_roof_moss.size(),
		weather_new_plaster.size(),
		facade_curtain_share.size(),
		facade_transom_share.size(),
		facade_plinth_paint_share.size(),
		facade_surround_share.size(),
	]
	if eras.any(func(size: int) -> bool: return size != ERAS):
		return "weathering arrays need %d entries (era)" % ERAS
	var variety := _variety_problem(n)
	if variety != "":
		return variety
	if type_floor_heights_m.size() == n:
		for t in n:
			if type_floor_heights_m[t] <= 0.0:
				return "%s: floor height must be positive" % type_names[t]
	return ""


## The per-building variety data (TASK-196b playtest 1): palette sizes and the window / plinth
## jitter within the sizes; "" when well formed.
func _variety_problem(n: int) -> String:
	if facade_frame_colours.size() != ERAS * FRAME_VARIANTS:
		return "frame colours need %d entries (era x variant)" % (ERAS * FRAME_VARIANTS)
	for palette in [
		facade_curtain_colours, facade_shutter_colours, facade_plinth_colours, facade_glass_colours
	]:
		if (palette as PackedColorArray).size() != PALETTE_N:
			return "variety palettes need %d colours" % PALETTE_N
	for k in n * ERAS:
		var size := _window_problem(k)
		if size != "":
			return size
	return ""


## The window size and plinth jitter of style `k` (type x era); "" when they fit.
func _window_problem(k: int) -> String:
	@warning_ignore("integer_division")
	var t := k / ERAS
	if facade_spacing_m[k] <= 0.0 or facade_window_w_m[k] <= 0.0:
		return "%s: facade spacing and window width must be positive" % type_names[t]
	var jitter_w := facade_window_jitter[t]
	var jitter_h := facade_window_h_jitter[t]
	if jitter_w < 0.0 or jitter_w > 0.3 or jitter_h < 0.0 or jitter_h > 0.3:
		return "%s: window jitter must be within 0..0.3" % type_names[t]
	if facade_strip[t] == 0 and facade_window_w_m[k] * (1.0 + jitter_w) >= facade_spacing_m[k]:
		return "%s: the widest jittered window must fit its bay" % type_names[t]
	if facade_plinth_m[k] - facade_plinth_jitter_m[t] < 0.0:
		return "%s: the plinth jitter is larger than the plinth" % type_names[t]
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
