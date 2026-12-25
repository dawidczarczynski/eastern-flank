class_name BuildingStyle
extends RefCounted
## Which wall and roof material a real building gets (TASK-196a, ADR 0043 decision 6): a pure
## function of its tags and a footprint hash (no Node, no state: the planning workers call it per
## building, a few hash lookups). The rules are BuildingStyleData
## (data/buildings/building_styles.tres).
##
## `pick(tags, footprint_hash)` -> params Dictionary:
##   type, era, wall_kind, wall_layer, wall_colour, wall_repeat_m, roof_kind, roof_layer,
##   roof_colour, roof_repeat_m, floor_height_m (colours sRGB target averages).
## `tags` keys (all optional): "type" (BuildingTags type name), "class" (BuildingDefaults class
## name), "material" (building:material name), "roof_material" (roof:material name),
## "roof_colour" (0xRRGGBB, 0 = untagged), "flat_roof" (bool: only `flat_roof_kinds` unless
## tagged), "start_year" (0 = untagged), "cell" (settlement cell,
## `cell_of`, -1 = none).
## Order: an OSM tag first (material, roof material, roof colour, start year), then the hashed
## weighted pick of the type's table for the era. The era of a building without a start year is
## drawn from its type's era weights with its settlement cell's dominant era boosted, so a village
## reads as one period.
##
## The material detail fades in with distance (the shaders): full below FADE_START_M, the average
## colour beyond FADE_END_M. building_body.gdshaderinc holds the same two numbers; a test compares.
## The facade grammar has its own distances (TASK-316, FACADE_*; the same test).

## Material detail fade (metres of camera distance).
const FADE_START_M := 100.0
const FADE_END_M := 200.0
## What tells one window from the next (curtains, shutters, sills, glass tint) eases into its mean:
## done before the nearest LOD0 -> LOD1 hand-over (LOD1 does not draw it).
const FACADE_SMALL_START_M := 200.0
const FACADE_SMALL_END_M := 340.0
## The window grid is whole to the first distance and the even tone of its band beyond the second.
const FACADE_FADE_START_M := 600.0
const FACADE_FADE_END_M := 1000.0
## Vertex alpha of a vertex without a style layer (flat palette colour; 8-bit unorm 1.0).
const NO_LAYER := 255
## Hash salts (BuildingMass.hash01; 20 / 30-32 are taken by BuildingLod / BuildingPalette).
const SALT_DRAW_A := 49
const SALT_DRAW_B := 50
const SALT_DRAW_C := 51
## Indices of `_resolve`'s result.
const R_TYPE := 0
const R_ERA := 1
const R_WALL := 2
const R_WALL_LAYER := 3
const R_WALL_COLOUR := 4
const R_ROOF := 5
const R_ROOF_LAYER := 6
const R_ROOF_COLOUR := 7
## The brightness draw, 0..255.
const R_SHADE := 8


## The params of a building with `tags` and `footprint_hash` (its id).
static func pick(
	tags: Dictionary, footprint_hash: int, data: BuildingStyleData = null
) -> Dictionary:
	if data == null:
		data = BuildingStyleData.shipped()
	var r := _resolve(
		_value(tags, "type"),
		str(tags.get("class", "")),
		_value(tags, "material"),
		_value(tags, "roof_material"),
		int(tags.get("roof_colour", 0)),
		bool(tags.get("flat_roof", false)),
		int(tags.get("cell", -1)),
		int(tags.get("start_year", 0)),
		footprint_hash,
		data
	)
	var tagged := int(tags.get("roof_colour", 0)) > 0
	var shade := _shade(r[R_SHADE], data.type_colour_jitter[r[R_TYPE]])
	var wall_layer := r[R_WALL_LAYER]
	var roof_layer := r[R_ROOF_LAYER]
	var roof_colour: Color = data.roof_kind_colours[r[R_ROOF]][r[R_ROOF_COLOUR]]
	if tagged:
		roof_colour = Color.hex((int(tags["roof_colour"]) << 8) | 0xFF)
	return {
		"type": data.type_names[r[R_TYPE]],
		"era": r[R_ERA],
		"wall_kind": data.wall_kinds[r[R_WALL]],
		"wall_layer": wall_layer,
		"wall_colour": _shaded(data.wall_kind_colours[r[R_WALL]][r[R_WALL_COLOUR]], shade),
		"wall_repeat_m": data.layer_repeat_m[wall_layer],
		"roof_kind": data.roof_kinds[r[R_ROOF]],
		"roof_layer": roof_layer,
		"roof_colour": roof_colour if tagged else _shaded(roof_colour, shade),
		"roof_repeat_m": data.layer_repeat_m[roof_layer],
		"floor_height_m": data.type_floor_heights_m[r[R_TYPE]],
	}


## The vertex colours of a building for BuildingMeshes (the hot path of the planning workers: no
## Dictionary, no string work; names are canonical BuildingTags names): [wall, roof] in linear
## colour, alpha the texture layer (`layer_alpha`) or opaque for `flat_only` (the far silhouette).
static func vertex_colours(
	type_name: String,
	class_key: String,
	material: String,
	roof_material: String,
	roof_colour: int,
	flat_roof: bool,
	cell: int,
	footprint_hash: int,
	data: BuildingStyleData,
	flat_only: bool
) -> PackedColorArray:
	var r := _resolve(
		type_name,
		class_key,
		material,
		roof_material,
		roof_colour,
		flat_roof,
		cell,
		0,
		footprint_hash,
		data
	)
	var shade := _shade(r[R_SHADE], data.type_colour_jitter[r[R_TYPE]])
	var wc: Color = data.wall_lin[r[R_WALL]][r[R_WALL_COLOUR]]
	var wall := Color(wc.r * shade, wc.g * shade, wc.b * shade)
	var roof: Color
	if roof_colour > 0:
		roof = Color.hex((roof_colour << 8) | 0xFF).srgb_to_linear()
	else:
		var rc: Color = data.roof_lin[r[R_ROOF]][r[R_ROOF_COLOUR]]
		roof = Color(rc.r * shade, rc.g * shade, rc.b * shade)
	if not flat_only:
		wall.a = r[R_WALL_LAYER] / 255.0
		roof.a = r[R_ROOF_LAYER] / 255.0
	return PackedColorArray([wall, roof])


## The resolved indices of a building (see the R_ constants); the two pick paths share it. Two
## hashes of the footprint hash give the eight draws (16 bits each); everything else is a table
## lookup (BuildingStyleData.prepare).
static func _resolve(
	type_name: String,
	class_key: String,
	material: String,
	roof_material: String,
	roof_colour: int,
	flat_roof: bool,
	cell: int,
	year: int,
	h: int,
	data: BuildingStyleData
) -> PackedInt32Array:
	var t: int = data.type_by_osm.get(type_name, -1)
	if t < 0:
		t = data.type_by_class.get(class_key, data.fallback_index)
	var h1 := _hash32(h, SALT_DRAW_A)
	var h2 := _hash32(h, SALT_DRAW_B)
	var h3 := _hash32(h, SALT_DRAW_C)
	var era := _era(t, cell, year, h1, data)

	var wall: int = data.wall_by_alias.get(material, -1)
	if wall < 0:
		wall = _pick(data.wall_cum[t][era], ((h1 >> 16) & 0xFFFF) / 65536.0)
	var wall_layers: PackedInt32Array = data.wall_kind_layers[wall]
	var wall_layer := wall_layers[(h2 & 0xFF) * wall_layers.size() >> 8]

	var roof: int = data.roof_by_alias.get(roof_material, -1)
	if roof < 0 and roof_colour > 0:
		roof = _nearest_roof(data, Color.hex((roof_colour << 8) | 0xFF))
	if roof < 0:
		var table: Array = data.flat_roof_cum if flat_roof else data.roof_cum
		roof = _pick(table[t][era], (h2 >> 24) / 256.0)
	var roof_layers: PackedInt32Array = data.roof_kind_layers[roof]
	var roof_layer := roof_layers[((h2 >> 8) & 0xFF) * roof_layers.size() >> 8]
	return PackedInt32Array(
		[
			t,
			era,
			wall,
			wall_layer,
			((h3 & 0xFF) * data.wall_pal_n[wall]) >> 8,
			roof,
			roof_layer,
			((h2 >> 16) & 0xFF) * data.roof_pal_n[roof] >> 8,
			(h3 >> 8) & 0xFF,
		]
	)


## The era of type `t` (a start year, else the hash draw `h1` with the cell's dominant era).
static func _era(t: int, cell: int, year: int, h1: int, data: BuildingStyleData) -> int:
	if year > 0:
		return era_of_year(year, data)
	var dominant := 0
	if cell >= 0:
		dominant = 1 + ((cell * 2654435761) & 0xFFFFFFFF) % 3
	var cum: PackedFloat32Array = data.era_cum[t][dominant]
	var u := (h1 & 0xFFFF) / 65536.0
	return 0 if u < cum[0] else (1 if u < cum[1] else 2)


## The facade style of a building (TASK-196b, BuildingFacadeLayout): type index * ERAS + era,
## resolved as `vertex_colours` resolves them (the same hashes).
static func facade_style(
	type_name: String, class_key: String, cell: int, footprint_hash: int, data: BuildingStyleData
) -> int:
	var t: int = data.type_by_osm.get(type_name, -1)
	if t < 0:
		t = data.type_by_class.get(class_key, data.fallback_index)
	var era := _era(t, cell, 0, _hash32(footprint_hash, SALT_DRAW_A), data)
	return t * BuildingStyleData.ERAS + era


## Index drawn by `u` (0..1) from cumulative shares.
static func _pick(cum: PackedFloat32Array, u: float) -> int:
	for k in cum.size():
		if u < cum[k]:
			return k
	return cum.size() - 1


## A 32-bit hash of `id` and `salt` (the integer of BuildingMass.hash01).
static func _hash32(id: int, salt: int) -> int:
	var h := (id ^ (id >> 32)) & 0xFFFFFFFF
	h = (h ^ (salt * 0x9E3779B1)) & 0xFFFFFFFF
	h = (((h >> 16) ^ h) * 0x45D9F3B) & 0xFFFFFFFF
	h = (((h >> 16) ^ h) * 0x45D9F3B) & 0xFFFFFFFF
	return (h >> 16) ^ h


static func _shade(draw: int, jitter: float) -> float:
	return 1.0 + (draw / 127.5 - 1.0) * jitter


## Index of the style type of a building: its OSM type name, else its class, else the fallback.
static func type_of(tags: Dictionary, data: BuildingStyleData) -> int:
	var t: int = data.type_by_osm.get(_value(tags, "type"), -1)
	if t < 0:
		t = data.type_by_class.get(str(tags.get("class", "")), data.fallback_index)
	return t


## The normalised tag value `key` of `tags` ("" when missing).
static func _value(tags: Dictionary, key: String) -> String:
	var value: Variant = tags.get(key)
	return "" if value == null else BuildingTags.normalise(str(value))


static func era_of_year(year: int, data: BuildingStyleData) -> int:
	for e in data.era_starts.size():
		if year < data.era_starts[e]:
			return e
	return data.era_starts.size()


## The settlement cell id of a point (metres): a non-negative hash of its cell coordinates.
static func cell_of(point_m: Vector2, data: BuildingStyleData = null) -> int:
	if data == null:
		data = BuildingStyleData.shipped()
	var cx := floori(point_m.x / data.cell_m)
	var cz := floori(point_m.y / data.cell_m)
	return ((cx * 73856093) ^ (cz * 19349663)) & 0x7FFFFFFF


## The roof kind whose palette holds the colour nearest to `colour` (sRGB distance).
static func _nearest_roof(data: BuildingStyleData, colour: Color) -> int:
	var best := 0
	var best_d := INF
	for k in data.roof_kinds.size():
		for c: Color in data.roof_kind_colours[k]:
			var d := Vector3(c.r - colour.r, c.g - colour.g, c.b - colour.b).length_squared()
			if d < best_d:
				best_d = d
				best = k
	return best


static func _shaded(c: Color, shade: float) -> Color:
	return Color(minf(c.r * shade, 1.0), minf(c.g * shade, 1.0), minf(c.b * shade, 1.0))


## The vertex alpha that carries texture layer `layer` (8-bit unorm).
static func layer_alpha(layer: int) -> float:
	return layer / 255.0
