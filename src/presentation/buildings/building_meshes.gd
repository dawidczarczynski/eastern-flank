class_name BuildingMeshes
extends RefCounted
## The meshes of the building tiles (TASK-195a, BuildingField), planned on the worker threads.
## Every vertex is tile-local (the node sits at the tile's corner: no float32 loss tens of km from
## the origin) and carries its building's data for building_body.gdshaderinc: COLOR the flat
## colour (BuildingStyle target colour, linear; alpha the material layer, TASK-196a; BuildingPalette
## without style data), CUSTOM0 (anchor x, base y, anchor z, phase), UV2 (small, top
## height), UV the BuildingMass uvs (TASK-196), and at LOD0 / LOD1 CUSTOM1 the facade data of
## TASK-196b (BuildingFacadeLayout.wall_custom: wall length, eaves, role and floors, style and wall
## id); the silhouette's wall colour holds the average tone of its windows (TASK-316, `far_wall`).
## LOD0 / LOD1 meshes of a building are cached per
## building id (MeshCache, least recently used dropped beyond CACHE_ENTRIES), so a tile built again
## after a free costs no BuildingMass.build. The silhouette is the building's box with a flat top
## at its mean roof height: 8 vertices, 10 triangles (the shader shades it flat), on the lattice
## ground (what is drawn that far out).

## Buildings per worker job: a dense town tile (~400 buildings at ~0.3 ms each; the draped-ground
## raw heights of TASK-195b add ~15 %) is sliced so a job stays within ~50 ms.
const PART_BUILDINGS := 40
## The same with the battle look, whose facades cost more to plan (TASK-317d).
const SCENE_PART_BUILDINGS := 24
const FAR_PART_BUILDINGS := 400
const CACHE_ENTRIES := 20000
## A neighbour's centre may be this far beyond the own box (metres, _close_by).
const CLOSE_TILE_M := 25.0


## A bounded per-id cache, least recently used dropped first (Dictionary order: a hit is moved to
## the end). Thread-safe.
class MeshCache:
	extends RefCounted
	var limit := 20000
	var _entries := {}
	var _lock := Mutex.new()

	func _init(max_entries: int) -> void:
		limit = max_entries

	func take(id: int) -> Variant:
		_lock.lock()
		var found: Variant = _entries.get(id)
		if found != null:
			_entries.erase(id)
			_entries[id] = found
		_lock.unlock()
		return found

	func put(id: int, value: Dictionary) -> void:
		_lock.lock()
		_entries.erase(id)
		_entries[id] = value
		while _entries.size() > limit:
			for oldest: int in _entries:
				_entries.erase(oldest)
				break
		_lock.unlock()

	func size() -> int:
		_lock.lock()
		var n := _entries.size()
		_lock.unlock()
		return n

	func clear() -> void:
		_lock.lock()
		_entries.clear()
		_lock.unlock()


var bset: BuildingSet
var ground: BuildingGround
## BuildingMass.build calls so far (tests: a warm rebuild makes none).
var mass_builds := 0
var _builds_lock := Mutex.new()
var _caches: Array[MeshCache] = [MeshCache.new(CACHE_ENTRIES), MeshCache.new(CACHE_ENTRIES)]
var _defaults := BuildingDefaults.shipped()
var _palette := BuildingPalette.shipped()
## The style rules (BuildingStyle); null without them: the palette colours alone.
var _style := BuildingStyleData.shipped()
var _type_names := _canonical(BuildingTags.shipped().types)
var _material_names := _canonical(BuildingTags.shipped().materials)
var _roof_material_names := _canonical(BuildingTags.shipped().roof_materials)
## Per building: its style colours (_style_pair) at 2 i, 2 i + 1, once _pairs_known[i] is 1.
var _pairs := PackedColorArray()
var _pairs_known := PackedByteArray()
var _pairs_lock := Mutex.new()
## Per building: its facade style + 1 (0: not resolved yet).
var _styles := PackedByteArray()
var _styles_lock := Mutex.new()
## The style's facade rows and mean window colours (the silhouettes' tone).
var _facade_rows := {}
var _window_tones := PackedColorArray()
## The battle look (TASK-317d); null: LOW's facades and colours.
var _scene: SceneBuildings


func _init(buildings: BuildingSet, fit: BuildingGround, scene: SceneBuildings = null) -> void:
	bset = buildings
	ground = fit
	_scene = scene
	if scene != null:
		_style = scene.style(_style)
	_pairs.resize(2 * bset.count())
	_pairs_known.resize(bset.count())
	_styles.resize(bset.count())
	if _style != null:
		_facade_rows = BuildingFacadeLayout.style_rows(_style)
		_window_tones = BuildingFacadeLayout.window_tones(_style)


func cache_size(lod: int) -> int:
	return _caches[lod].size()


## Worker jobs of tile `tile` of LOD `lod`.
## Drops the cached meshes of every LOD (a cold start, as after a long camera jump).
func clear_caches() -> void:
	for cache in _caches:
		cache.clear()


func parts_of(tile: Vector2i, lod: int) -> int:
	var per := PART_BUILDINGS if _scene == null else SCENE_PART_BUILDINGS
	if lod == 2:
		per = FAR_PART_BUILDINGS
	return maxi(1, ceili(bset.in_tile(tile, lod).size() / float(per)))


## Buildings of part `part` of `count` of a list.
static func part_of(indices: PackedInt32Array, part: int, count: int) -> PackedInt32Array:
	@warning_ignore("integer_division")
	return indices.slice(indices.size() * part / count, indices.size() * (part + 1) / count)


## Part `part` of `count` of tile `tile` of LOD `lod` (0, 1): {"arrays": mesh arrays (null when
## empty), "patch": the flattening patch (LOD0), "buildings": count}. Pure, worker threads.
func plan_tile(tile: Vector2i, lod: int, part: int, count: int) -> Dictionary:
	var indices := part_of(bset.in_tile(tile, lod), part, count)
	var corner := bset.tile_rect(tile, lod).position
	var merged := Arrays.new()
	# The part's neighbouring buildings share near vertices: one height memo for their fits.
	var memo := {}
	for i in indices:
		merged.add(mesh_of(i, lod, corner, memo))
	var result := {"arrays": merged.to_mesh_arrays(), "buildings": indices.size()}
	if lod == 0:
		result["patch"] = ground.patch_of(indices)
	return result


## Part `part` of `count` of silhouette tile `tile` (same keys, no patch).
func plan_far(tile: Vector2i, part: int, count: int) -> Dictionary:
	var indices := part_of(bset.in_tile(tile, 2), part, count)
	var corner := bset.tile_rect(tile, 2).position
	var merged := Arrays.new()
	for i in indices:
		merged.add(silhouette_of(i, corner))
	return {"arrays": merged.to_mesh_arrays(), "buildings": indices.size()}


## The LOD0 / LOD1 arrays of building `i` relative to `corner` (cached per building id; a building
## is always in the same tile, so the cached arrays are its tile's); `memo` the near vertex heights
## shared with the caller's other fits (BuildingGround.fit).
func mesh_of(i: int, lod: int, corner: Vector2, memo: Dictionary = {}) -> Dictionary:
	var id := bset.geometry.ids[i]
	var cached: Variant = _caches[lod].take(id)
	if cached != null:
		return cached
	var fit := ground.fit(i, memo)
	var u := bset.units_per_m
	var skirt_m := (fit.x - fit.y) / u
	var flat_from := _scene.flat_from_storeys if _scene != null else 0
	var mass := BuildingMass.build(bset.geometry, i, _defaults, lod, skirt_m, flat_from)
	_builds_lock.lock()
	mass_builds += 1
	_builds_lock.unlock()
	var out := Arrays.new()
	var plan: Dictionary = mass["plan"]
	var data := _vertex_data(i, fit, corner)
	var colours := _colours(i)
	var walls: Dictionary = mass["walls"]
	if _style != null:
		out.with_facade = true
		var style := _facade_style(i)
		var info: PackedFloat32Array = walls.get("wall_info", PackedFloat32Array())
		var roles := BuildingFacadeLayout.wall_roles(
			info,
			style / BuildingStyleData.ERAS,
			bset.box_axis[i],
			bset.street_dir[i] if i < bset.street_dir.size() else Vector2.ZERO,
			_style
		)
		var eaves: float = plan.get("wall_height", 0.0)
		data["wall_facade"] = BuildingFacadeLayout.wall_custom(info, roles, eaves, style)
		data["roof_facade"] = BuildingFacadeLayout.surface_custom(
			BuildingFacadeLayout.ROLE_ROOF, style
		)
		data["none_facade"] = BuildingFacadeLayout.surface_custom(
			BuildingFacadeLayout.ROLE_NONE, style
		)
		if _scene != null:
			roles = scene_roles(i, walls, roles)
			var plans := scene_plans(i, walls, roles, facade_set(i, plan))
			data["wall_facade"] = SceneFacade.wall_custom(info, plans, roles, eaves, style)
			data["roof_facade"] = SceneFacade.surface_custom(
				BuildingFacadeLayout.ROLE_ROOF, bset.box_axis[i], style
			)
			data["none_facade"] = SceneFacade.surface_custom(
				BuildingFacadeLayout.ROLE_NONE, Vector2.ZERO, style
			)
	out.add_surface(walls, colours["wall"], data, corner, fit.x, u, "wall_facade")
	out.add_surface(mass["roof"], colours["roof"], data, corner, fit.x, u, "roof_facade")
	# The ridge cap: with the battle look in the roof's own colour.
	var ridge := BuildingPalette.linear(_palette.details)
	if _scene != null:
		ridge = (colours["roof"] as Color).darkened(0.2)
		ridge.a = 1.0
	out.add_surface(mass["details"], ridge, data, corner, fit.x, u, "none_facade")
	# the battle look has a paved strip along the walls instead (SceneParts).
	if lod == 0 and _scene == null and ground.has_plate(i):
		_add_plate(out, i, fit, data, corner)
	var result := out.to_dict()
	_caches[lod].put(id, result)
	return result


## `roles` (BuildingFacadeLayout.wall_roles) of building `i` with the door off a wall that stands
## against a neighbour (TASK-317e): the houses of a row have it on a free wall, the one that faces
## the street most, of equal ones the southern one. LOD0, LOD1 and SceneParts ask here.
func scene_roles(i: int, walls: Dictionary, roles: Dictionary) -> Dictionary:
	var door := -1
	for wall: int in roles:
		if roles[wall] == BuildingFacadeLayout.ROLE_DOOR:
			door = wall
	if door < 0:
		return roles
	var near := _close_by(i)
	if near.is_empty():
		return roles
	var free := {}
	var info: PackedFloat32Array = walls["wall_info"]
	var points: PackedVector3Array = walls["vertices"]
	for v in range(0, points.size() - 3, 4):
		if points[v].y >= 0.0:
			break  # the gable pieces stand on the eaves
		var a := Vector2(points[v].x, points[v].z)
		var b := Vector2(points[v + 1].x, points[v + 1].z)
		if not SceneFacade.is_party(a, b, near):
			free[int(info[4 * v])] = true
	if free.has(door) or free.is_empty():
		return roles
	var by_id := BuildingFacadeLayout.walls_of(info)
	var street := bset.street_dir[i] if i < bset.street_dir.size() else Vector2.ZERO
	var best := -1
	var best_score := -INF
	for wall: int in free:
		if roles.get(wall, 0) == BuildingFacadeLayout.ROLE_BLANK:
			continue
		if float(by_id[wall][1]) < SceneFacade.DOOR_WALL_M:
			continue
		var n: Vector2 = by_id[wall][0]
		var score := snappedf(n.dot(street), 0.5) + 0.1 * n.dot(BuildingFacadeLayout.NO_ROAD_SIDE)
		if score > best_score + 1e-6:
			best_score = score
			best = wall
	if best < 0:
		return roles
	var out := roles.duplicate()
	out[door] = BuildingFacadeLayout.ROLE_PLAIN
	out[best] = BuildingFacadeLayout.ROLE_DOOR
	return out


## The outlines (metres) of the buildings that touch the box of building `i` or nearly do.
func _close_by(i: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var half := bset.box_half[i].length() + SceneFacade.PARTY_M
	var own := bset.box_centre[i]
	var grow := Vector2.ONE * (half + CLOSE_TILE_M) * bset.units_per_m
	var from := bset.tile_at(bset.centroid[i] - grow)
	var to := bset.tile_at(bset.centroid[i] + grow)
	for y in range(from.y, to.y + 1):
		for x in range(from.x, to.x + 1):
			for k in bset.in_tile(Vector2i(x, y)):
				var far := half + bset.box_half[k].length()
				if k != i and own.distance_squared_to(bset.box_centre[k]) < far * far:
					out.append(bset.footprint_points(k))
	return out


## The patterns of the walls (BuildingMass "walls") of building `i` of the battle look:
## SceneFacade.plan, with loggias where a balcony would reach into a neighbour. LOD0, LOD1 and
## SceneParts ask here, so the painted wall and the built balconies agree.
func scene_plans(i: int, walls: Dictionary, roles: Dictionary, set_name: StringName) -> Dictionary:
	var info: PackedFloat32Array = walls["wall_info"]
	var plans := SceneFacade.plan(
		BuildingFacadeLayout.walls_of(info), roles, set_name, bset.geometry.ids[i], _scene
	)
	var near: Variant = null
	var points: PackedVector3Array = walls["vertices"]
	var seen := {}
	for v in range(0, points.size() - 3, 4):
		if points[v].y >= 0.0:
			break  # the gable pieces stand on the eaves
		var wall := int(info[4 * v])
		var chosen: Vector2i = plans.get(wall, Vector2i.ZERO)
		var recessed := int(_scene.patterns[chosen.x]["recessed"])
		if recessed == 0 or seen.has(wall):
			continue
		seen[wall] = true
		if near == null:
			near = _neighbours(i)
		var a := Vector2(points[v].x, points[v].z)
		var b := Vector2(points[v + 1].x, points[v + 1].z)
		if SceneFacade.balcony_hits(a, b, chosen, _scene, near):
			plans[wall] = Vector2i(recessed, chosen.y)
	return plans


## The outlines (metres) of the buildings whose box comes within a balcony's reach of the box of
## building `i`, those of the tiles around included.
func _neighbours(i: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var reach := bset.box_half[i].length() + _scene.balcony_depth_m + 1.0
	var own := bset.box_centre[i]
	var tile := bset.tile_of(i)
	for y in 3:
		for x in 3:
			for k in bset.in_tile(tile + Vector2i(x - 1, y - 1)):
				var far := reach + bset.box_half[k].length()
				if k != i and own.distance_squared_to(bset.box_centre[k]) < far * far:
					out.append(bset.footprint_points(k))
	return out


## The SceneBuildings set of building `i` with the mass `plan`.
func facade_set(i: int, plan: Dictionary) -> StringName:
	if plan.get("round", false) or plan.is_empty():
		return &""
	return SceneFacade.set_of(
		_names(_type_names, int(bset.geometry.types[i])),
		plan["class"],
		_style.type_names[_facade_style(i) / BuildingStyleData.ERAS],
		int(plan["floors"])
	)


## The silhouette of building `i` relative to `corner`: the box on the lattice ground.
func silhouette_of(i: int, corner: Vector2) -> Dictionary:
	var u := bset.units_per_m
	var points := bset.box_corners(i)
	var high := -INF
	var low := INF
	var local: Array[Vector2] = []
	for p in points:
		var w := p * u
		var h := ground.lattice_height(w.x, w.y)
		high = maxf(high, h)
		low = minf(low, h)
		local.append(w - corner)
	var fit := Vector2(high, low - BuildingGround.SKIRT_BELOW_M * u)
	var top := high + silhouette_m(i) * u
	var data := _vertex_data(i, fit, corner)
	var id := bset.geometry.ids[i]
	var out := Arrays.new()
	var colours := _colours(i, true)
	var wall := far_wall(i, colours["wall"])
	var roof: Color = colours["roof"]
	var centre := Vector3.ZERO
	for p in local:
		centre += Vector3(p.x, 0.0, p.y) / 4.0
	var verts := PackedVector3Array()
	for p in local:
		verts.append(Vector3(p.x, fit.y, p.y))
	for p in local:
		verts.append(Vector3(p.x, top, p.y))
	var indices := PackedInt32Array()
	for k in 4:
		var n := k + 1 if k < 3 else 0
		var mid := (verts[k] + verts[n]) * 0.5
		var out_dir := Vector3(mid.x - centre.x, 0.0, mid.z - centre.z)
		Arrays.tri(indices, verts, k, n, n + 4, out_dir)
		Arrays.tri(indices, verts, k, n + 4, k + 4, out_dir)
	Arrays.tri(indices, verts, 4, 5, 6, Vector3.UP)
	Arrays.tri(indices, verts, 4, 6, 7, Vector3.UP)
	out.add_raw(verts, indices, wall, data, false, roof)
	return out.to_dict()


## Whether building `i` has a flat roof only with the battle look (BuildingMass.made_flat).
func made_flat(i: int) -> bool:
	if _scene == null or int(bset.geometry.levels[i]) < _scene.flat_from_storeys:
		return false
	return BuildingMass.made_flat(
		bset.geometry, i, _defaults.class_names[_class_of(i)], _scene.flat_from_storeys
	)


## Height of the silhouette's flat top above the base, metres: half way up a pitched roof, the roof
## itself of a flat one.
func silhouette_m(i: int) -> float:
	if made_flat(i):
		return BuildingMass.flat_height(bset.geometry, i, _defaults, _class_of(i), bset.area_m2[i])
	return bset.mean_m[i]


## The BuildingDefaults class of building `i`: its type's, else from its size.
func _class_of(i: int) -> int:
	var cls := _defaults.class_of_type(int(bset.geometry.types[i]))
	if cls >= 0:
		return cls
	var half := bset.box_half[i]
	return _defaults.classify(bset.area_m2[i], half.x / maxf(half.y, 0.01), 2.0 * half.y)


## The silhouette's wall colour of building `i`: `wall` with the windows' share of their mean
## colour, as LOD1 shows it beyond the facade's fade (no jump in brightness at the hand-over).
func far_wall(i: int, wall: Color) -> Color:
	if _style == null:
		return wall
	var style := _facade_style(i)
	if _scene != null:
		return _far_scene_wall(i, wall, style)
	var half := bset.box_half[i]
	var share := BuildingFacadeLayout.window_share(
		Vector2(2.0 * half.x, 2.0 * half.y),
		bset.mean_m[i],
		2.0 * bset.mean_m[i] - bset.top_m[i],
		int(bset.geometry.levels[i]),
		_facade_rows["a"][style],
		_facade_rows["b"][style],
		_style.facade_gable_blank[style / BuildingStyleData.ERAS] != 0
	)
	var tone := wall.lerp(_window_tones[style], share)
	tone.a = wall.a
	return tone


## far_wall with the battle look: the mean of the first front and side pattern of the building's set
## (the walls are planned with the finer LODs only).
func _far_scene_wall(i: int, wall: Color, style: int) -> Color:
	var type_id := int(bset.geometry.types[i])
	var cls := _class_of(i)
	var half := bset.box_half[i]
	var eaves := silhouette_m(i) if made_flat(i) else 2.0 * bset.mean_m[i] - bset.top_m[i]
	var floors := int(bset.geometry.levels[i])
	if floors <= 0:
		floors = maxi(1, roundi(eaves / 3.0))
	var set_name := SceneFacade.set_of(
		_names(_type_names, type_id),
		_defaults.class_names[cls],
		_style.type_names[style / BuildingStyleData.ERAS],
		floors
	)
	if set_name == &"":
		return wall
	var entry := _scene.sets[set_name]
	var front := SceneFacade.mean_of(_scene.pattern_of(set_name, entry["front"][0]), 2.9, _scene)
	var side := SceneFacade.mean_of(_scene.pattern_of(set_name, entry["side"][0]), 2.9, _scene)
	var mean := front.lerp(side, half.y / maxf(half.x + half.y, 0.1))
	var rail := _scene.rail_colours[0].srgb_to_linear()
	var tone := wall * (1.0 - mean.x - mean.z) + Color(mean.y, mean.y, mean.y) * mean.x
	tone += rail * mean.z
	tone.a = wall.a
	return tone


## The vertex colours of building `i`: {"wall", "roof"} (linear). RGB is the style's target colour
## (what the building reads as from afar: the far silhouette uses it as is), alpha the texture
## layer of the material (`BuildingStyle.NO_LAYER`, 255, = flat: no style, the palette colour, or
## `flat_only` for the silhouette).
func _colours(i: int, flat_only := false) -> Dictionary:
	var id := bset.geometry.ids[i]
	var flat_roof := bset.mean_m[i] >= bset.top_m[i] - 0.01 or made_flat(i)
	if _style != null:
		var pair := _style_pair(i, flat_roof)
		var wall := pair[0]
		var roof := pair[1]
		if flat_only:
			# BuildingStyle.vertex_colours' flat_only: the same RGB, alpha left at 1 (NO_LAYER).
			wall.a = 1.0
			roof.a = 1.0
		return {"wall": wall, "roof": roof}
	var roof_material := BuildingTags.name_in(
		BuildingTags.shipped().roof_materials, int(bset.geometry.roof_materials[i])
	)
	return {
		"wall": BuildingPalette.linear(_palette.wall(id)),
		"roof":
		BuildingPalette.linear(
			_palette.roof(id, bset.geometry.roof_colours[i], roof_material, flat_roof)
		),
	}


## The [wall, roof] style colours of building `i` (layer alphas), resolved once per building and
## shared by its LOD1, LOD0 and silhouette plans (TASK-275f). Thread-safe.
func _style_pair(i: int, flat_roof: bool) -> PackedColorArray:
	_pairs_lock.lock()
	var known := _pairs_known[i] == 1
	var pair := PackedColorArray()
	if known:
		pair.append(_pairs[2 * i])
		pair.append(_pairs[2 * i + 1])
	_pairs_lock.unlock()
	if known:
		return pair
	pair = _style_colours(i, flat_roof, false)
	_pairs_lock.lock()
	_pairs[2 * i] = pair[0]
	_pairs[2 * i + 1] = pair[1]
	_pairs_known[i] = 1
	_pairs_lock.unlock()
	return pair


## [wall, roof] vertex colours of building `i` from BuildingStyle (canonical tag names from tables
## built once, no per-building Dictionary).
func _style_colours(i: int, flat_roof: bool, flat_only: bool) -> PackedColorArray:
	var geometry := bset.geometry
	var type_id := int(geometry.types[i])
	var cls := _class_of(i)
	var tagged := geometry.roof_colours[i]
	if _scene != null:
		tagged = muted(tagged, _scene.roof_limit)
	return BuildingStyle.vertex_colours(
		_names(_type_names, type_id),
		_defaults.class_names[cls],
		_names(_material_names, int(geometry.materials[i])),
		_names(_roof_material_names, int(geometry.roof_materials[i])),
		tagged,
		flat_roof,
		BuildingStyle.cell_of(bset.box_centre[i], _style),
		geometry.ids[i],
		_style,
		flat_only
	)


## The tagged colour 0xRRGGBB (0: none) with its HSV saturation and value held to `limit`.
static func muted(colour: int, limit: Vector2) -> int:
	if colour <= 0:
		return colour
	var c := Color.hex((colour << 8) | 0xFF)
	c = Color.from_hsv(c.h, minf(c.s, limit.x), minf(c.v, limit.y))
	return maxi(c.to_rgba32() >> 8, 1)


## The facade style (BuildingStyle.facade_style) of building `i`, resolved once per building and
## shared by its LODs; without style data the house of the pre-war era. Thread-safe.
func _facade_style(i: int) -> int:
	if _style == null:
		return 0
	_styles_lock.lock()
	var known := _styles[i]
	_styles_lock.unlock()
	if known > 0:
		return known - 1
	var style := _resolve_facade_style(i)
	_styles_lock.lock()
	_styles[i] = style + 1
	_styles_lock.unlock()
	return style


func _resolve_facade_style(i: int) -> int:
	var geometry := bset.geometry
	var type_id := int(geometry.types[i])
	var cls := _class_of(i)
	return BuildingStyle.facade_style(
		_names(_type_names, type_id),
		_defaults.class_names[cls],
		BuildingStyle.cell_of(bset.box_centre[i], _style),
		geometry.ids[i],
		_style
	)


static func _canonical(table: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	for id in table.size():
		out.append(BuildingTags.name_in(table, id))
	return out


static func _names(table: PackedStringArray, id: int) -> String:
	return table[id] if id > 0 and id < table.size() else ""


## The point (world) every LOD of building `i` measures the camera distance to: its anchor on the
## lattice ground (the same value in all three LODs, so exactly one draws it).
func anchor_of(i: int) -> Vector3:
	var a := bset.anchor[i]
	return Vector3(a.x, ground.lattice_height(a.x, a.y), a.y)


## Per-building vertex data: anchor (tile-local), phase, small, top height.
func _vertex_data(i: int, fit: Vector2, corner: Vector2) -> Dictionary:
	var a := anchor_of(i) - Vector3(corner.x, 0.0, corner.y)
	return {
		"custom": Color(a.x, a.y, a.z, bset.phase[i]),
		"uv2":
		Vector2(
			1.0 if BuildingLod.is_small(bset.area_m2[i]) else 0.0,
			fit.x + bset.top_m[i] * bset.units_per_m
		),
	}


## The ground plate of a large footprint: its box grown by PLATE_GROW_M, a flat top just above the
## floor and a skirt to the bottom.
func _add_plate(out: Arrays, i: int, fit: Vector2, data: Dictionary, corner: Vector2) -> void:
	var u := bset.units_per_m
	var top := fit.x + BuildingGround.PLATE_LIFT_M * u
	var verts := PackedVector3Array()
	var centre := Vector3.ZERO
	for p in bset.box_corners(i, BuildingGround.PLATE_GROW_M):
		var w := p * u - corner
		verts.append(Vector3(w.x, fit.y, w.y))
		centre += Vector3(w.x, 0.0, w.y) / 4.0
	for k in 4:
		verts.append(Vector3(verts[k].x, top, verts[k].z))
	var indices := PackedInt32Array()
	for k in 4:
		var n := k + 1 if k < 3 else 0
		var mid := (verts[k] + verts[n]) * 0.5
		var out_dir := Vector3(mid.x - centre.x, 0.0, mid.z - centre.z)
		Arrays.tri(indices, verts, k, n, n + 4, out_dir)
		Arrays.tri(indices, verts, k, n + 4, k + 4, out_dir)
	Arrays.tri(indices, verts, 4, 5, 6, Vector3.UP)
	Arrays.tri(indices, verts, 4, 6, 7, Vector3.UP)
	out.add_raw(verts, indices, BuildingPalette.linear(_palette.plate), data, true)


## Mesh arrays being merged (members appended here: appending to another object's packed array
## from outside would append to a copy).
class Arrays:
	extends RefCounted
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colours := PackedColorArray()
	var custom := PackedFloat32Array()
	## CUSTOM1 (LOD0 / LOD1, `with_facade`): the facade data of BuildingFacadeLayout.
	var custom1 := PackedFloat32Array()
	var with_facade := false
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var indices := PackedInt32Array()

	## Triangle (a, b, c) of `verts`, wound clockwise seen from the side `n` points to (Godot's
	## front face).
	func _push_custom(value: Color) -> void:
		custom.append(value.r)
		custom.append(value.g)
		custom.append(value.b)
		custom.append(value.a)

	func _push_facade(value: Color) -> void:
		custom1.append(value.r)
		custom1.append(value.g)
		custom1.append(value.b)
		custom1.append(value.a)

	static func tri(
		into: PackedInt32Array, verts: PackedVector3Array, a: int, b: int, c: int, n: Vector3
	) -> void:
		var cross := (verts[b] - verts[a]).cross(verts[c] - verts[a])
		into.append(a)
		if cross.dot(n) > 0.0:
			into.append(c)
			into.append(b)
		else:
			into.append(b)
			into.append(c)

	## A BuildingMass surface (metres, layer frame, ground y = 0) placed on `base` and made
	## tile-local to `corner`; with `with_facade` its CUSTOM1 is `data[facade_key]` (per-vertex
	## floats or one Color).
	func add_surface(
		surface: Dictionary,
		colour: Color,
		data: Dictionary,
		corner: Vector2,
		base: float,
		u: float,
		facade_key := ""
	) -> void:
		var src: PackedVector3Array = surface["vertices"]
		if src.is_empty():
			return
		var first := vertices.size()
		var custom_value: Color = data["custom"]
		var uv2: Vector2 = data["uv2"]
		for p in src:
			vertices.append(Vector3(p.x * u - corner.x, p.y * u + base, p.z * u - corner.y))
			colours.append(colour)
			_push_custom(custom_value)
			uv2s.append(uv2)
		if with_facade:
			var facade: Variant = data.get(facade_key)
			if (
				facade is PackedFloat32Array
				and (facade as PackedFloat32Array).size() == src.size() * 4
			):
				custom1.append_array(facade)
			else:
				var value: Color = (
					facade
					if facade is Color
					else BuildingFacadeLayout.surface_custom(BuildingFacadeLayout.ROLE_NONE, 0)
				)
				for p in src:
					_push_facade(value)
		normals.append_array(surface["normals"])
		uvs.append_array(surface["uvs"])
		for k: int in surface["indices"]:
			indices.append(first + k)

	## Tile-local vertices with flat normals derived per triangle when `flat_normals`, else the
	## silhouette's shared corners (normals up; the shader shades them flat; vertices 4.. take
	## `top_colour` when it is given).
	func add_raw(
		verts: PackedVector3Array,
		tris: PackedInt32Array,
		colour: Color,
		data: Dictionary,
		flat_normals := false,
		top_colour := Color(-1, 0, 0)
	) -> void:
		var custom_value: Color = data["custom"]
		var uv2: Vector2 = data["uv2"]
		if flat_normals:
			for t in range(0, tris.size(), 3):
				var a := verts[tris[t]]
				var b := verts[tris[t + 1]]
				var c := verts[tris[t + 2]]
				var n := (c - a).cross(b - a).normalized()
				for v: Vector3 in [a, b, c]:
					indices.append(vertices.size())
					vertices.append(v)
					normals.append(n)
					colours.append(colour)
					_push_custom(custom_value)
					uvs.append(Vector2.ZERO)
					uv2s.append(uv2)
					if with_facade:
						_push_facade(data.get("none_facade", Color()))
			return
		var first := vertices.size()
		for k in verts.size():
			vertices.append(verts[k])
			normals.append(Vector3.UP)
			colours.append(top_colour if k >= 4 and top_colour.r >= 0.0 else colour)
			_push_custom(custom_value)
			uvs.append(Vector2.ZERO)
			uv2s.append(uv2)
			if with_facade:
				_push_facade(data.get("none_facade", Color()))
		for k in tris:
			indices.append(first + k)

	## Appends another building's arrays (to_dict form).
	func add(other: Dictionary) -> void:
		var first := vertices.size()
		vertices.append_array(other["vertices"])
		normals.append_array(other["normals"])
		colours.append_array(other["colours"])
		custom.append_array(other["custom"])
		if other.has("custom1"):
			with_facade = true
			custom1.append_array(other["custom1"])
		uvs.append_array(other["uvs"])
		uv2s.append_array(other["uv2s"])
		var src: PackedInt32Array = other["indices"]
		if first == 0:
			indices.append_array(src)
		else:
			for k in src:
				indices.append(first + k)

	func to_dict() -> Dictionary:
		var out := {
			"vertices": vertices,
			"normals": normals,
			"colours": colours,
			"custom": custom,
			"uvs": uvs,
			"uv2s": uv2s,
			"indices": indices,
		}
		if with_facade:
			out["custom1"] = custom1
		return out

	## The ArrayMesh arrays (null when empty).
	func to_mesh_arrays() -> Variant:
		if indices.is_empty():
			return null
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colours
		arrays[Mesh.ARRAY_CUSTOM0] = custom
		if with_facade:
			arrays[Mesh.ARRAY_CUSTOM1] = custom1
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays
