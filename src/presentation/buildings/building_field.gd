# gdlint: disable=max-public-methods
class_name BuildingField
extends Node3D
## The real buildings in the battle scene (TASK-195a, ADR 0043):
## three chunk layers of tiles, each tile and LOD one MeshInstance3D (BuildingMeshes) –
## `buildings_near` (LOD0, the full masses, 3 x 3-unit tiles, not on LOW), `buildings` (LOD1, box
## and roof, 6 x 6-unit tiles) and `buildings_far` (the merged silhouettes, 12 x 12-unit tiles) –
## with reaches in data/visuals/chunk_rings.tres. Plans run on the worker threads, sliced into
## jobs of BuildingMeshes.PART_BUILDINGS buildings (ChunkLayer.parts); LOD1 and the silhouettes
## plan before LOD0 (priority). Every building hands over per building in the vertex shaders
## (BuildingLod, building_lod.gdshaderinc) and a finer LOD only draws it where its tile is built
## (the tile mask texture, updated when a tile is built or freed). Ground fit and the near terrain
## flattening: BuildingGround (its window follows the camera target while the near terrain is on).
## Tiles whose LOD cannot draw anything from the current camera are hidden (no draw call).
## The footprint mask the vegetation keeps off (TASK-195b): BuildingMask, its tiles rasterised by
## the tile plans (LOD1: the far level of its buildings, LOD0: the near level) before the tile is
## built, its windows following the camera (with a RenderingDevice only).
## A tile built after the first frame fades in (TASK-275n, ChunkFade): what is left of its fade is
## in the tile mask (G / B / A for LOD0 / LOD1 / silhouette), and the shaders let a building that
## no coarser LOD drew rise from its base over the fade (one a coarser LOD drew hands over at once,
## as at a LOD change).

const NEAR_LAYER := &"buildings_near"
const MID_LAYER := &"buildings"
const FAR_LAYER := &"buildings_far"
const LAYERS: Array[StringName] = [NEAR_LAYER, MID_LAYER, FAR_LAYER]
const SHADERS: Array[Shader] = [
	preload("res://assets/shaders/building_lod0.gdshader"),
	preload("res://assets/shaders/building_lod1.gdshader"),
	preload("res://assets/shaders/building_far.gdshader"),
]
## Planning order: LOD1 and the silhouettes before LOD0 (a missing LOD0 tile is drawn by LOD1).
const MID_PRIORITY := 1
const NEAR_PRIORITY := 0
## Mask texels around the layer area.
const MASK_MARGIN := 2
const WARM_UP_BOUNDS := 10000.0

## Whether tiles are built at once now (ChunkManager.building_at_once: loading screen,
## finish_chunks): then a new tile shows solid at once. Not set: never fades (tests, tools).
var at_once := Callable()
## The look of the ULTRA level (TASK-317d), set before `setup`: its facades, colours and the parts
## on roofs and walls (SceneParts). Null: HIGH and LOW.
var scene: SceneBuildings
## What stands on the ULTRA buildings (null on HIGH and LOW).
var parts: SceneParts

var _set: BuildingSet
var _ground: BuildingGround
var _meshes: BuildingMeshes
var _low := false
var _near_on := false
var _area := Rect2()
var _ranges := Vector4.ZERO
var _materials: Array[ShaderMaterial] = []
## Per LOD (0, 1, 2): Vector2i tile -> MeshInstance3D.
var _nodes: Array[Dictionary] = [{}, {}, {}]
var _mask: Image
var _mask_texture: ImageTexture
var _mask_first := Vector2i.ZERO
var _mask_dirty := false
var _terrain_near: TerrainNear
var _warm_up: MeshInstance3D
var _building_mask: BuildingMask
## Per LOD (0, 1, 2): Vector2i tile -> its fade 0..1 while it fades in.
var _fading: Array[Dictionary] = [{}, {}, {}]


## Whether a battle on `grid` draws buildings: a map with buildings.
static func active(grid: HexGrid) -> bool:
	return grid != null and grid.may_have_buildings()


## Gathers the grid's buildings (the lazy source decodes chunks: ~0.2 s) on a worker thread.
static func gather(grid: HexGrid, threaded := true) -> WorkerJob:
	return WorkerJob.start(
		func() -> BuildingGeometry: return grid.buildings(), threaded, "Buildings"
	)


## Prepares the field over `area` (the terrain lattice rectangle; tiles from `tile_origin`, the
## lattice origin): `lattice_ground` the lattice mesh height, `near` the near terrain whose drawn
## surface the buildings stand on (null on LOW: the lattice; no LOD0, no flattening); `roads` the
## grid's roads (the facades' street side, TASK-196b). False when there is nothing to draw.
func setup(
	buildings: BuildingGeometry,
	area: Rect2,
	tile_origin: Vector2,
	lattice_ground: Callable,
	low: bool,
	near: TerrainNear,
	threads := true,
	roads: RoadGeometry = null
) -> bool:
	_set = BuildingSet.make(buildings, tile_origin, threads, roads)
	if _set.is_empty():
		return false
	_area = area
	_low = low
	_terrain_near = near
	_ground = BuildingGround.new(_set, near if not low else null, lattice_ground, tile_origin)
	_building_mask = BuildingMask.new(BuildingFootprints.new(_set.geometry), _set.units_per_m)
	BuildingMask.active = _building_mask
	if RenderingServer.get_rendering_device() != null:
		_building_mask.start_window()
	_meshes = BuildingMeshes.new(_set, _ground, scene)
	if near != null and not low:
		near.flatten = _ground
	_ranges = BuildingLod.ranges(low)
	var first := _set.tile_at(area.position) - Vector2i.ONE * MASK_MARGIN
	var last := _set.tile_at(area.end) + Vector2i.ONE * MASK_MARGIN
	_mask_first = first
	_mask = Image.create(last.x - first.x + 1, last.y - first.y + 1, false, Image.FORMAT_RGBA8)
	_mask_texture = ImageTexture.create_from_image(_mask)
	var corner := _set.origin + Vector2(first) * BuildingLod.TILE_UNITS
	for lod in 3:
		var material := ShaderMaterial.new()
		material.shader = SHADERS[lod] if scene == null else SceneGround.variant_of(SHADERS[lod])
		material.set_shader_parameter(&"building_lod_ranges", _ranges)
		material.set_shader_parameter(&"building_band_share", BuildingLod.BAND_SHARE)
		if lod < 2:
			_set_material_layers(material)
			_set_facade(material)
			if scene != null:
				_set_scene(material)
		material.set_shader_parameter(&"building_mask", _mask_texture)
		material.set_shader_parameter(
			&"building_mask_rect", Vector3(corner.x, corner.y, 1.0 / BuildingLod.TILE_UNITS)
		)
		_materials.append(material)
	if scene != null:
		parts = SceneParts.new()
		parts.name = "Parts"
		parts.setup(scene, _meshes)
		add_child(parts)
	if not low and near != null:
		_add_warm_up()
	return true


## One collapsed building of the full masses (LOD0), in every view while the battle loads: they are
## first built when the camera comes close, and their pipelines compiled then, in play (TASK-328).
func _add_warm_up() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.BLACK, Color.BLACK, Color.BLACK])
	var custom := PackedFloat32Array()
	custom.resize(12)
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	if parts != null:  # as BuildingMeshes: the facades of the ULTRA level
		arrays[Mesh.ARRAY_CUSTOM1] = custom
	var uvs := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uvs
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	_warm_up = MeshInstance3D.new()
	_warm_up.name = "WarmUp"
	_warm_up.mesh = assemble(0, [{"arrays": arrays}])["mesh"]
	_warm_up.layers |= WaterMirror.seen_layers()
	_warm_up.custom_aabb = AABB(Vector3.ONE * -WARM_UP_BOUNDS, Vector3.ONE * 2.0 * WARM_UP_BOUNDS)
	add_child(_warm_up)


func end_warm_up() -> void:
	if _warm_up != null:
		_warm_up.queue_free()
		_warm_up = null
	if parts != null:
		parts.end_warm_up()


## The facades of the ULTRA level (building_scene.gdshaderinc).
func _set_scene(material: ShaderMaterial) -> void:
	var rows := SceneFacade.uniforms(scene)
	for key: StringName in rows:
		material.set_shader_parameter(key, rows[key])
	material.set_shader_parameter(&"scene_wear_map", SceneParts.wear_map())
	var style := BuildingStyleData.shipped()
	material.set_shader_parameter(&"scene_plaster_layer", float(style.layer_names.find("plaster")))


## The style material layers of a LOD0 / LOD1 material (TASK-196a): the texture arrays, the metres
## of one repeat of each layer, the scale of the world. Without the shipped textures the vertex
## colours (flat style colours) draw alone.
func _set_material_layers(material: ShaderMaterial) -> void:
	var style := BuildingStyleData.shipped()
	var textures := BuildingTextures.shipped()
	if style == null or textures == null:
		return
	var metres := PackedFloat32Array(style.layer_repeat_m)
	metres.resize(BuildingTextures.MAX_LAYERS)
	material.set_shader_parameter(&"building_albedo_rough", BuildingTextures.albedo_rough())
	material.set_shader_parameter(&"building_normal", BuildingTextures.normal())
	material.set_shader_parameter(&"building_layer_metres", metres)
	var lattice := PackedVector3Array(style.layer_lattice)
	lattice.resize(BuildingTextures.MAX_LAYERS)
	material.set_shader_parameter(&"building_layer_lattice", lattice)
	material.set_shader_parameter(&"building_units_per_m", _set.units_per_m)


## The facade grammar of a LOD0 / LOD1 material (TASK-196b, BuildingFacadeLayout.style_rows).
static func _set_facade(material: ShaderMaterial) -> void:
	var style := BuildingStyleData.shipped()
	if style == null:
		return
	var rows := BuildingFacadeLayout.style_rows(style)
	material.set_shader_parameter(&"building_facade_a", rows["a"])
	material.set_shader_parameter(&"building_facade_b", rows["b"])
	material.set_shader_parameter(&"building_facade_c", rows["c"])
	material.set_shader_parameter(&"building_facade_d", rows["d"])
	material.set_shader_parameter(&"building_facade_e", rows["e"])
	material.set_shader_parameter(&"building_frame_colours", rows["frames"])
	material.set_shader_parameter(&"building_weathering", rows["weather"])
	material.set_shader_parameter(&"building_era_variety", rows["variety"])
	material.set_shader_parameter(&"building_palettes", rows["palettes"])
	material.set_shader_parameter(&"building_stain_m", rows["stain_m"])
	material.set_shader_parameter(&"building_wall_variety", rows["wall_variety"])
	material.set_shader_parameter(
		&"building_plaster_layer", float(style.layer_names.find("plaster"))
	)


## The mask's rasterising workers finish before the field goes (MapView stops its windows).
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _building_mask != null:
		_building_mask.wait()


## The chunk layers to register (LOD0 only with near terrain and not on LOW).
func layers() -> Array[ChunkLayer]:
	var result: Array[ChunkLayer] = []
	if not _low and _terrain_near != null:
		result.append(_tile_layer(NEAR_LAYER, 0))
	result.append(_tile_layer(MID_LAYER, 1))
	result.append(_tile_layer(FAR_LAYER, 2))
	if parts != null:
		result.append(parts.layer(_area))
	return result


func _tile_layer(id: StringName, lod: int) -> ChunkLayer:
	var layer := ChunkLayer.new(
		id,
		BuildingLod.tile_units(lod),
		_area,
		func(chunk: Vector2i, plan: Variant) -> void: _build(lod, chunk, plan),
		func(chunk: Vector2i) -> void: _free(lod, chunk),
		Callable(),
		_set.origin
	)
	layer.parts = func(chunk: Vector2i) -> int: return _meshes.parts_of(chunk, lod)
	if lod == 2:
		layer.plan_part = _meshes.plan_far
		layer.extra_stats = func() -> Dictionary: return {"buildings": _set.count()}
	else:
		layer.plan_part = func(chunk: Vector2i, part: int, count: int) -> Variant:
			return _meshes.plan_tile(chunk, lod, part, count)
		layer.extra_stats = func() -> Dictionary: return {"cache": _meshes.cache_size(lod)}
	layer.assemble = func(chunk: Vector2i, parts: Array) -> Variant:
		return assemble(lod, parts, chunk)
	layer.priority = NEAR_PRIORITY if lod == 0 else MID_PRIORITY
	return layer


## Merges a tile's part plans into its one mesh (on the worker that planned the last part: the
## index shift and the vertex format conversion of a town tile cost ~6 ms, over the main thread's
## frame budget): {"mesh": ArrayMesh or null, "patches": the ground patches (LOD0)}. The mesh is
## created on the worker (RenderingServer calls from a thread are queued to the render thread).
## With `tile` the footprint mask of the tile's buildings is rasterised first (LOD1: far level,
## LOD0: near level), so they are in the mask before the tile draws them.
func assemble(lod: int, parts: Array, tile := Vector2i(1 << 30, 0)) -> Dictionary:
	if tile.x != 1 << 30 and lod < 2:
		var level := BuildingMask.Level.NEAR if lod == 0 else BuildingMask.Level.FAR
		_building_mask.ensure_buildings(level, _set.in_tile(tile, lod))
	var merged: Array = []
	var patches: Array = []
	for part: Dictionary in parts:
		if part.get("arrays") != null:
			merged.append(part["arrays"])
		if part.has("patch"):
			patches.append(part["patch"])
	var mesh: ArrayMesh = null
	if not merged.is_empty():
		mesh = ArrayMesh.new()
		var format := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		var arrays := _concat(merged)
		if arrays[Mesh.ARRAY_CUSTOM1] != null:
			format |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
		mesh.surface_set_material(0, _materials[lod])
	return {"mesh": mesh, "patches": patches}


## The buildings as casters of the baked far sun shadow (TASK-234, FarSunShadow.start_for): each
## building's box at its top (lattice ground at the box centre + its top height) in an RF image of
## `texel_m` texels over the field's area, max per texel ({"image", "origin", "per_unit"}), as a
## WorkerJob (TASK-275e: the map build makes it on a worker while it sets up the grass and crops;
## `threads` false: made at once, `.result()`). Nothing it reads changes until the job is joined.
func far_shadow_roofs(texel_m: float, threads := false) -> WorkerJob:
	var buildings := _set
	var ground := _ground
	var area := _area
	return WorkerJob.start(
		func() -> Dictionary: return _roofs_of(buildings, ground, area, texel_m),
		threads,
		"Far shadow roofs"
	)


## far_shadow_roofs of `buildings` standing on `ground` over `area` (pure: reads the set and the
## ground's lattice heights only, so the map build makes it on a worker, TASK-275e).
static func _roofs_of(
	buildings: BuildingSet, ground: BuildingGround, area: Rect2, texel_m: float
) -> Dictionary:
	var u := buildings.units_per_m
	var corners := PackedVector2Array()
	var tops := PackedFloat32Array()
	for i in buildings.count():
		if buildings.drawable[i] == 0:
			continue
		for p in buildings.box_corners(i):
			corners.append(p * u)
		var c := buildings.box_centre[i] * u
		tops.append(ground.lattice_height(c.x, c.y) + buildings.top_m[i] * u)
	var texel := texel_m * u
	var image := FarShadowMap.roof_image(area, texel, corners, tops)
	return {"image": image, "origin": area.position, "per_unit": 1.0 / texel}


func buildings() -> BuildingSet:
	return _set


func ground() -> BuildingGround:
	return _ground


## The footprint mask of the buildings (TASK-195b): what the vegetation keeps off.
func mask() -> BuildingMask:
	return _building_mask


func meshes() -> BuildingMeshes:
	return _meshes


## The built tiles of LOD `lod` (0, 1, 2).
func built(lod: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(_nodes[lod].keys())
	return result


func node_of(lod: int, tile: Vector2i) -> MeshInstance3D:
	return _nodes[lod].get(tile)


func material(lod: int) -> ShaderMaterial:
	return _materials[lod]


## The LOD ranges the shaders use (world units: near, mid, far from, far to).
func lod_ranges() -> Vector4:
	return _ranges


## MASK_* bits of LOD0 tile `tile` (what the shaders read).
func mask_at(tile: Vector2i) -> int:
	var t := tile - _mask_first
	if t.x < 0 or t.y < 0 or t.x >= _mask.get_width() or t.y >= _mask.get_height():
		return 0
	return roundi(_mask.get_pixel(t.x, t.y).r * 255.0)


## The LOD that draws building `i` from camera position `camera` (the shaders' decision with the
## current tile mask).
func drawn_by(i: int, camera: Vector3) -> int:
	var d := camera.distance_to(_meshes.anchor_of(i))
	var small := BuildingLod.is_small(_set.area_m2[i])
	return BuildingLod.drawn(d, _set.phase[i], mask_at(_set.tile_of(i)), small, _ranges)


## The near terrain is on (the flattening follows its window) or off.
func set_near_on(on: bool) -> void:
	_near_on = on and not _low and _terrain_near != null
	if not _near_on:
		_ground.switch_off()


## Once a frame: moves the footprint mask's windows with the camera, uploads the tile mask, moves
## the flattening window, hides tiles that cannot draw.
func update(target: Vector2, camera: Vector3) -> void:
	_building_mask.update(Vector2(camera.x, camera.z))
	if _mask_dirty:
		_mask_dirty = false
		_mask_texture.update(_mask)
	if _near_on:
		for rect in _ground.update(target):
			_terrain_near.heights_changed(rect)
	_cull(camera)


## Hides the tiles no building of which their LOD can draw from `camera`: beyond the LOD's far end,
## or (LOD1 / silhouette) nearer than the finer LOD's band while the finer tiles are built.
func _cull(camera: Vector3) -> void:
	var share := 1.0 + BuildingLod.BAND_SHARE
	var keep := 1.0 - BuildingLod.BAND_SHARE
	var c2 := Vector2(camera.x, camera.z)
	var ends := [_ranges.x * share, _ranges.y * share, _ranges.w]
	for lod in 3:
		for tile: Vector2i in _nodes[lod]:
			var node: MeshInstance3D = _nodes[lod][tile]
			var rect := _set.tile_rect(tile, lod)
			var near_d := c2.distance_to(c2.clamp(rect.position, rect.end))
			var visible: bool = near_d <= ends[lod]
			if visible and lod > 0:
				var far_d := 0.0
				for corner in [
					rect.position,
					rect.end,
					Vector2(rect.position.x, rect.end.y),
					Vector2(rect.end.x, rect.position.y)
				]:
					far_d = maxf(far_d, c2.distance_to(corner))
				var finer := _ranges.x if lod == 1 else _ranges.y
				if far_d < finer * keep and _finer_built(lod, tile):
					visible = false
			node.visible = visible


## Whether every tile of the next finer LOD under `tile` of `lod` that holds buildings is built.
func _finer_built(lod: int, tile: Vector2i) -> bool:
	var per := roundi(BuildingLod.tile_units(lod) / BuildingLod.tile_units(lod - 1))
	for z in per:
		for x in per:
			var t := tile * per + Vector2i(x, z)
			if not _nodes[lod - 1].has(t) and not _set.in_tile(t, lod - 1).is_empty():
				return false
	return true


## Whether tiles built now fade in (built in play, not behind the loading screen).
func fades_in() -> bool:
	return at_once.is_valid() and not bool(at_once.call())


## The fade 0..1 of tile `tile` of `lod` (1: solid or never faded; -1: not built).
func fade_of(lod: int, tile: Vector2i) -> float:
	if not _nodes[lod].has(tile) and not _fading[lod].has(tile):
		return -1.0
	return float(_fading[lod].get(tile, 1.0))


## What is left of the fade-in of `lod`'s tile at LOD0 tile `tile` as the shaders read it (0..1).
func mask_fade_at(lod: int, tile: Vector2i) -> float:
	var t := tile - _mask_first
	if t.x < 0 or t.y < 0 or t.x >= _mask.get_width() or t.y >= _mask.get_height():
		return 0.0
	var texel := _mask.get_pixel(t.x, t.y)
	return [texel.g, texel.b, texel.a][lod]


## Moves the fading tiles on by `delta` seconds (MapView, once a frame).
func advance_fades(delta: float) -> void:
	for lod in 3:
		if _fading[lod].is_empty():
			continue
		for tile: Vector2i in _fading[lod].keys():
			var fade := minf(float(_fading[lod][tile]) + delta / ChunkFade.SECONDS, 1.0)
			if fade >= 1.0:
				_fading[lod].erase(tile)
			else:
				_fading[lod][tile] = fade
			_set_mask_fade(lod, tile, 1.0 - fade)


func _build(lod: int, tile: Vector2i, plan: Variant) -> void:
	_free(lod, tile)
	var tile_plan: Dictionary = plan if plan is Dictionary else assemble(lod, plan, tile)
	if lod == 0:
		_ground.add_tile(tile, tile_plan["patches"])
	_set_mask(lod, tile, true)
	if fades_in():
		_fading[lod][tile] = 0.0
		_set_mask_fade(lod, tile, 1.0)
	var mesh: ArrayMesh = tile_plan["mesh"]
	if mesh == null:
		return
	var node := MeshInstance3D.new()
	node.name = "Buildings%d_%d_%d" % [lod, tile.x, tile.y]
	node.mesh = mesh
	if lod < 2:  # the silhouettes stand beyond the mirror's reach
		node.layers |= WaterMirror.seen_layers()
	var rect := _set.tile_rect(tile, lod)
	node.position = Vector3(rect.position.x, 0.0, rect.position.y)
	node.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if lod == 2
		else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)
	node.set_meta(&"chunk", tile)
	add_child(node)
	_nodes[lod][tile] = node


func _free(lod: int, tile: Vector2i) -> void:
	_set_mask(lod, tile, false)
	if _fading[lod].has(tile):
		_fading[lod].erase(tile)
		_set_mask_fade(lod, tile, 0.0)
	if lod == 0:
		_ground.remove_tile(tile)
	var node: MeshInstance3D = _nodes[lod].get(tile)
	_nodes[lod].erase(tile)
	if node != null:
		remove_child(node)
		node.queue_free()


func _set_mask(lod: int, tile: Vector2i, on: bool) -> void:
	var bit: int = [BuildingLod.MASK_NEAR, BuildingLod.MASK_MID, BuildingLod.MASK_FAR][lod]
	var per := roundi(BuildingLod.tile_units(lod) / BuildingLod.TILE_UNITS)
	for z in per:
		for x in per:
			var t := tile * per + Vector2i(x, z) - _mask_first
			if t.x < 0 or t.y < 0 or t.x >= _mask.get_width() or t.y >= _mask.get_height():
				continue
			var texel := _mask.get_pixel(t.x, t.y)
			var value := roundi(texel.r * 255.0)
			value = (value | bit) if on else (value & ~bit)
			texel.r = value / 255.0
			_mask.set_pixel(t.x, t.y, texel)
	_mask_dirty = true


## Writes what is left of the fade of `lod`'s tile `tile` (0 solid .. 1 just built) into the mask
## texels of its LOD0 tiles (G / B / A).
func _set_mask_fade(lod: int, tile: Vector2i, left: float) -> void:
	var per := roundi(BuildingLod.tile_units(lod) / BuildingLod.TILE_UNITS)
	for z in per:
		for x in per:
			var t := tile * per + Vector2i(x, z) - _mask_first
			if t.x < 0 or t.y < 0 or t.x >= _mask.get_width() or t.y >= _mask.get_height():
				continue
			var texel := _mask.get_pixel(t.x, t.y)
			texel[lod + 1] = left
			_mask.set_pixel(t.x, t.y, texel)
	_mask_dirty = true


## The ArrayMesh arrays of several parts in order.
static func _concat(parts: Array) -> Array:
	if parts.size() == 1:
		return parts[0]
	var result: Array = (parts[0] as Array).duplicate()
	var vertices: PackedVector3Array = result[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = result[Mesh.ARRAY_NORMAL]
	var colours: PackedColorArray = result[Mesh.ARRAY_COLOR]
	var custom: PackedFloat32Array = result[Mesh.ARRAY_CUSTOM0]
	var facade: Variant = result[Mesh.ARRAY_CUSTOM1]
	var custom1 := PackedFloat32Array() if facade == null else (facade as PackedFloat32Array)
	var uvs: PackedVector2Array = result[Mesh.ARRAY_TEX_UV]
	var uv2s: PackedVector2Array = result[Mesh.ARRAY_TEX_UV2]
	var indices: PackedInt32Array = result[Mesh.ARRAY_INDEX]
	vertices = vertices.duplicate()
	indices = indices.duplicate()
	for k in range(1, parts.size()):
		var part: Array = parts[k]
		var first := vertices.size()
		vertices.append_array(part[Mesh.ARRAY_VERTEX])
		normals.append_array(part[Mesh.ARRAY_NORMAL])
		colours.append_array(part[Mesh.ARRAY_COLOR])
		custom.append_array(part[Mesh.ARRAY_CUSTOM0])
		if facade != null:
			custom1.append_array(part[Mesh.ARRAY_CUSTOM1])
		uvs.append_array(part[Mesh.ARRAY_TEX_UV])
		uv2s.append_array(part[Mesh.ARRAY_TEX_UV2])
		var src: PackedInt32Array = part[Mesh.ARRAY_INDEX]
		var shifted := PackedInt32Array()
		shifted.resize(src.size())
		for n in src.size():
			shifted[n] = src[n] + first
		indices.append_array(shifted)
	result[Mesh.ARRAY_VERTEX] = vertices
	result[Mesh.ARRAY_NORMAL] = normals
	result[Mesh.ARRAY_COLOR] = colours
	result[Mesh.ARRAY_CUSTOM0] = custom
	if facade != null:
		result[Mesh.ARRAY_CUSTOM1] = custom1
	result[Mesh.ARRAY_TEX_UV] = uvs
	result[Mesh.ARRAY_TEX_UV2] = uv2s
	result[Mesh.ARRAY_INDEX] = indices
	return result
