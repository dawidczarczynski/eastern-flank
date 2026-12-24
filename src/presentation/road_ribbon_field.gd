class_name RoadRibbonField
extends Node3D
## The real-road ribbon as a ChunkLayer "road_ribbons" (TASK-275b): instead of one `Roads` mesh of
## the whole cut built before the first frame, `Roads_<x>_<z>_<k>` MeshInstance3Ds per chunk, one
## per part with roads (a dense chunk is planned in parts). A part is planned on a worker
## (RoadRibbonChunks.plan of a sub-cell, the exact LatticeDrape of its points, its ArrayMesh), so
## the main thread only adds the nodes. Behind the loading screen only the chunks that touch the
## start view within the start radius are built (ChunkManager start rules, ChunkRings
## start_reach_m, measured to a chunk's nearest point); the rest of the ring follows in play in a
## worker batch of its own (`own_batch`: its multi-second plans never hold back the trees, grid or
## furniture) and fades in
## (GeometryInstance3D.transparency 1 -> 0 over FADE_SECONDS: the road shader is in the
## transparent pass already, so no new pipeline); chunks built at once (loading screen,
## finish_chunks) show at once. Far chunks are freed like every other layer's (ChunkRings
## `road_ribbons`). The union of the chunks is the whole-cut ribbon triangle for triangle
## (RoadRibbonChunks).
## TASK-275h: with real water the bridge sites come per chunk too (BridgeSiteLookup): the first
## part of a chunk also makes the deck mesh of the sites whose point lies in the chunk, added as
## `Bridges_<x>_<z>` next to the chunk's roads, fading in and out with them.

const LAYER := &"road_ribbons"
## Chunk side in world units (one tree chunk, ~1.15 km; TASK-275m: the 2.3 km chunks made the
## Vilnius start view four multi-km road plans): one draw per chunk part.
const CHUNK_UNITS := 8.0
## A chunk is planned in n x n parts (n = 1, 2, 4), each at most this much road course (metres):
## a dense town part stays a worker job of a few seconds (smaller parts cost more: each plans the
## junctions around it).
const PART_LENGTH_M := 50000.0
const MAX_PART_SIDE := 4
## Fade-in of a chunk built in the background, seconds.
const FADE_SECONDS := 0.6
const BANK_SHADER := preload("res://assets/shaders/road_bank.gdshader")

## Callable(x, z world units) -> sRGB Color of the satellite layer (TASK-255 embankments; invalid:
## none), set before `setup`. Thread-safe.
var ground_colour := Callable()
## The terrain material (null in tests), set before `setup`: the embankments take its colours.
var ground_material: ShaderMaterial
## The railways under the road bridges, as RoadRibbonChunks takes them (set before `setup`).
var rails := Callable()
## What is paved in the towns (TASK-274b; null: nothing), set before `setup`.
var paving: TownPaving
var _planner: RoadRibbonChunks
## Callable(points: PackedVector2Array) -> PackedVector3Array: the exact drape (thread-safe).
var _drape := Callable()
var _material: Material
## The bridge decks of the chunks (TASK-275h; invalid: the whole-cut `Bridges` node stays).
## Callable(points: PackedVector2Array, lift: float) -> PackedVector3Array, the exact drape.
var _bridge_drape := Callable()
var _bridge_material: Material
var _bridge_shadows := true
## The embankments (Railways.bank_material: the colour of the ground they stand on).
var _bank_material: ShaderMaterial
var _area := Rect2()
var _origin := Vector2.ZERO
var _manager: ChunkManager
## Vector2i chunk -> Array[MeshInstance3D] of its parts with roads.
var _nodes := {}
## MeshInstance3D -> fade 0..1 while it fades in.
var _fading := {}
## MeshInstance3D -> fade 1..0 while it fades out before it is freed; Vector2i chunk ->
## Array[MeshInstance3D] of a freed chunk's nodes still fading out (built again: they fade back in).
var _fading_out := {}
var _dying := {}
## When this layer first streamed after the loading screen's prebuild (usec ticks, 0: not yet):
## the first processed frame after it (in the game the frames of the terrain macro wait, in a
## screenshot run the first frame of the scene).
var _streaming_since := 0
## Ms from then until the start radius / the whole ring was complete (-1: not yet).
var _radius_done_ms := -1.0
var _ring_done_ms := -1.0


## Sets the layer up for `grid`'s real roads; `sites` cut the bridge runs (as the whole-cut
## ribbon; null: none), `drape` as above, `road_material` the real-road material, `area` /
## `origin` the chunked area and the chunk grid origin (world units), `manager` the ChunkManager
## it registers with. `bridge_drape` (TASK-275h, thread-safe, as Bridges.build's): when valid and
## the sites are searched per chunk (`sites.per_chunk()`), each chunk gets the decks of its sites
## (`bridge_shadows`: they cast shadows). False when there is nothing to draw.
func setup(
	grid: HexGrid,
	sites: BridgeSiteLookup,
	drape: Callable,
	road_material: Material,
	area: Rect2,
	origin: Vector2,
	manager: ChunkManager,
	threads := false,
	bridge_drape := Callable(),
	bridge_shadows := true
) -> bool:
	if not RoadRibbons.active(grid):
		return false
	var lookup := sites if sites != null else BridgeSiteLookup.fixed([])
	var exact := bridge_drape.bind(0.0) if bridge_drape.is_valid() else Callable()
	_planner = RoadRibbonChunks.new(grid, [], threads, lookup, drape, exact, rails)
	if _planner.is_empty():
		return false
	_planner.paving = paving
	_drape = drape
	_material = road_material
	if not threads:
		finish_elevation()
	if bridge_drape.is_valid() and lookup.per_chunk():
		_bridge_drape = bridge_drape
		_bridge_material = Bridges.material()
		_bridge_shadows = bridge_shadows
	_area = area
	_origin = origin
	_manager = manager
	return true


## Takes over the height profile solved on a worker (`setup` with threads); before the first chunk
## is planned. Main thread: makes the structures' materials.
func finish_elevation() -> void:
	_planner.finish_elevation()
	if _planner.elevation() != null and _bank_material == null:
		RoadStructures.concrete_material()
		_bank_material = Railways.bank_material(ground_material, BANK_SHADER)


## The materials that take the colour of the baked ground (TerrainMacro.follow).
func ground_readers() -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	if _bank_material != null:
		result.append(_bank_material)
	return result


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _planner != null:
		_planner.discard_elevation()


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(
		LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, Callable(), _origin
	)
	layer.parts = parts
	layer.plan_part = plan_part
	layer.own_batch = true
	layer.extra_stats = stats
	return layer


## Worker jobs of `chunk`: n x n parts by its road length.
func parts(chunk: Vector2i) -> int:
	var rect := Rect2(_origin + Vector2(chunk) * CHUNK_UNITS, Vector2.ONE * CHUNK_UNITS)
	var length := _planner.length_in(rect)
	var side := 1
	while side < MAX_PART_SIDE and length / (side * side) > PART_LENGTH_M:
		side *= 2
	return side * side


## The planner (tests: its bridge sites).
func planner() -> RoadRibbonChunks:
	return _planner


## Part `part` of `count` of `chunk` (worker): [the ArrayMesh of its ribbon, draped (the class
## lift added; null without road), the deck ArrayMesh of the chunk's bridge sites (part 0 only;
## null without), the concrete and the embankment ArrayMesh of the chunk's raised roads
## (TASK-255, RoadStructures; part 0 only, null without)].
func plan_part(chunk: Vector2i, part: int, count: int) -> Array:
	var bridges: ArrayMesh = null
	if part == 0 and _bridge_drape.is_valid():
		bridges = Bridges.mesh(chunk_sites(chunk), _bridge_drape, _bridge_material)
	var structures: Array = [null, null]
	if part == 0:
		structures = _structures(chunk)
	return [_road_part(chunk, part, count), bridges, structures[0], structures[1]]


## The raised roads' structures of `chunk` (TASK-255): [concrete ArrayMesh, embankment ArrayMesh],
## null where there is none.
func _structures(chunk: Vector2i) -> Array:
	var elevation := _planner.elevation()
	if elevation == null:
		return [null, null]
	var mpu := MapScale.metres_per_unit
	var rect := Rect2(_origin + Vector2(chunk) * CHUNK_UNITS, Vector2.ONE * CHUNK_UNITS)
	var metres := Rect2(rect.position * mpu, rect.size * mpu)
	var drape := _drape
	var ground := func(points: PackedVector2Array) -> PackedFloat32Array:
		var units := PackedVector2Array()
		units.resize(points.size())
		for k in points.size():
			units[k] = points[k] / mpu
		var draped: PackedVector3Array = drape.call(units)
		var out := PackedFloat32Array()
		out.resize(draped.size())
		for k in draped.size():
			out[k] = draped[k].y * mpu
		return out
	var made := RoadStructures.build(
		elevation,
		metres,
		ground,
		_planner.half_widths(),
		_planner.verges(),
		mpu,
		ground_colour,
		_planner.earthworks()
	)
	return [
		RoadStructures.mesh(made["concrete"], RoadStructures.concrete_material()),
		RoadStructures.mesh(made["bank"], _bank_material),
	]


## The bridge sites whose point lies in `chunk` (by its cell index: every site in one chunk).
func chunk_sites(chunk: Vector2i) -> Array[Dictionary]:
	var rect := Rect2(_origin + Vector2(chunk) * CHUNK_UNITS, Vector2.ONE * CHUNK_UNITS)
	var result: Array[Dictionary] = []
	for site in _planner.sites_in(rect.grow(1e-3)):
		var at: Vector2 = site["position"]
		if Vector2i(((at - _origin) / CHUNK_UNITS).floor()) == chunk:
			result.append(site)
	return result


func _road_part(chunk: Vector2i, part: int, count: int) -> ArrayMesh:
	var side := roundi(sqrt(count))
	var cell := chunk * side + Vector2i(part % side, part / side)
	var data := _planner.plan(_origin, CHUNK_UNITS / side, cell)
	var points: PackedVector2Array = data["points"]
	if points.is_empty():
		return null
	var vertices: PackedVector3Array = _drape.call(points)
	var lifts: PackedFloat32Array = data["lift"]
	var raise: PackedFloat32Array = data.get("raise", PackedFloat32Array())
	if raise.size() == vertices.size():
		# TASK-255: a raised road lies on its deck / embankment, never under the ground.
		for i in vertices.size():
			vertices[i].y = maxf(vertices[i].y, raise[i])
	for i in vertices.size():
		vertices[i].y += lifts[i]
	data["vertices"] = vertices
	# Made here, on the worker: its GPU upload goes out with the next frame, and in play the parts
	# of a chunk finish one after another, so a dense chunk's megabytes do not land in one frame.
	return FeatureRibbons.real_road_mesh(data, _material)


## Adds the chunk's part nodes (main thread); in play they fade in, built at once they show at once.
func build_chunk(chunk: Vector2i, meshes: Variant) -> void:
	if _dying.has(chunk):
		# Built again while it fades out (the camera came back): the same meshes fade back in.
		var kept: Array[MeshInstance3D] = _dying[chunk]
		_dying.erase(chunk)
		for node in kept:
			_fading[node] = float(_fading_out.get(node, 1.0))
			_fading_out.erase(node)
		_nodes[chunk] = kept
		return
	var nodes: Array[MeshInstance3D] = []
	var fade := _manager != null and not _manager.building_at_once()
	var roads := 0
	for plan: Array in meshes as Array:
		var mesh: ArrayMesh = plan[0]
		if mesh != null:
			var node := MeshInstance3D.new()
			node.name = "Roads_%d_%d_%d" % [chunk.x, chunk.y, roads]
			node.mesh = mesh
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_add_node(node, nodes, fade)
			roads += 1
		var decks: ArrayMesh = plan[1]
		if decks != null:
			var node := Bridges.node(decks, _bridge_shadows)
			node.name = "Bridges_%d_%d" % [chunk.x, chunk.y]
			_add_node(node, nodes, fade)
		var concrete: ArrayMesh = plan[2] if plan.size() > 2 else null
		if concrete != null:
			var node := Bridges.node(concrete, _bridge_shadows)
			node.name = "Overpasses_%d_%d" % [chunk.x, chunk.y]
			_add_node(node, nodes, fade)
		var bank: ArrayMesh = plan[3] if plan.size() > 3 else null
		if bank != null:
			var node := Bridges.node(bank, false)
			node.name = "Embankments_%d_%d" % [chunk.x, chunk.y]
			_add_node(node, nodes, fade)
	if not nodes.is_empty():
		_nodes[chunk] = nodes


func _add_node(node: MeshInstance3D, nodes: Array[MeshInstance3D], fade: bool) -> void:
	if fade:
		node.transparency = 1.0
		_fading[node] = 0.0
	add_child(node)
	nodes.append(node)


## Frees the chunk's nodes: in play they fade out over FADE_SECONDS first (a road never vanishes
## at once); at once when the manager builds at once (a rebuild, finish_chunks) or is gone.
func free_chunk(chunk: Vector2i) -> void:
	var nodes: Array[MeshInstance3D] = []
	nodes.assign(_nodes.get(chunk, []))
	_nodes.erase(chunk)
	if nodes.is_empty():
		return
	if _manager == null or _manager.building_at_once():
		for node in nodes:
			_fading.erase(node)
			node.queue_free()
		return
	for node in nodes:
		_fading_out[node] = float(_fading.get(node, 1.0))
		_fading.erase(node)
	_dying[chunk] = nodes


## The road chunk nodes (tests, statistics).
func chunk_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for nodes: Array[MeshInstance3D] in _nodes.values():
		result.append_array(nodes)
	return result


## The `Bridges_<x>_<z>` deck nodes of the built chunks (tests).
func bridge_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for node in chunk_nodes():
		if String(node.name).begins_with("Bridges_"):
			result.append(node)
	return result


## The fade 0..1 of `chunk`: its least faded part (1 when nothing fades); a freed chunk still
## fading out: its fade (down to 0); -1 when it is not built or has no road.
func fade_of(chunk: Vector2i) -> float:
	if _dying.has(chunk):
		var out := 0.0
		for node: MeshInstance3D in _dying[chunk]:
			out = maxf(out, float(_fading_out.get(node, 0.0)))
		return out
	if not _nodes.has(chunk):
		return -1.0
	var fade := 1.0
	for node: MeshInstance3D in _nodes[chunk]:
		fade = minf(fade, float(_fading.get(node, 1.0)))
	return fade


## ChunkManager.stats() extras: part nodes, nodes still fading, ms from the end of loading to the
## complete start radius and view ring (-1: not yet).
func stats() -> Dictionary:
	return {
		"nodes": chunk_nodes().size(),
		"fading": _fading.size(),
		"radius_done_ms": _radius_done_ms,
		"ring_done_ms": _ring_done_ms
	}


func _process(delta: float) -> void:
	advance_fades(delta)
	_watch_ring()


## Moves every fading node on by `delta` seconds (monotonic: in to 1, out to 0 and freed, within
## FADE_SECONDS).
func advance_fades(delta: float) -> void:
	for node: MeshInstance3D in _fading.keys():
		var fade := minf(float(_fading[node]) + delta / FADE_SECONDS, 1.0)
		node.transparency = 1.0 - fade
		if fade >= 1.0:
			_fading.erase(node)
		else:
			_fading[node] = fade
	for node: MeshInstance3D in _fading_out.keys():
		var fade := maxf(float(_fading_out[node]) - delta / FADE_SECONDS, 0.0)
		node.transparency = 1.0 - fade
		if fade > 0.0:
			_fading_out[node] = fade
			continue
		_fading_out.erase(node)
		node.queue_free()
	for chunk: Vector2i in _dying.keys():
		var alive := false
		for node: MeshInstance3D in _dying[chunk]:
			alive = alive or _fading_out.has(node)
		if not alive:
			_dying.erase(chunk)


## Prints once each how long after streaming began (see _streaming_since) the chunks within the
## start radius (ChunkRings.start_reach_m) and the whole ring were complete (TASK-275b
## timing; only this layer's numbers: ChunkManager.stats() asks every layer for its extras, a
## frame's worth of work in a town).
func _watch_ring() -> void:
	if _ring_done_ms >= 0.0 or _manager == null or _manager.loading_ended_usec == 0:
		return
	if _streaming_since == 0:
		_streaming_since = Time.get_ticks_usec()
	var since := (Time.get_ticks_usec() - _streaming_since) / 1000.0
	if _radius_done_ms < 0.0:
		var radius := _manager.start_radius(LAYER)
		if _manager.queued_count(LAYER, radius if radius > 0.0 else INF) > 0:
			return
		_radius_done_ms = since
		print(
			(
				"Road ribbons: start radius done %.0f ms after streaming began; %d chunks"
				% [since, _nodes.size()]
			)
		)
	if _manager.queued_count(LAYER) > 0:
		return
	_ring_done_ms = since
	print(
		(
			"Road ribbons: view ring done %.0f ms after streaming began; %d chunks"
			% [since, _nodes.size()]
		)
	)
