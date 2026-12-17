class_name RoadRibbonField
extends Node3D
## The real-road ribbon as a ChunkLayer "road_ribbons" (TASK-275b): instead of one `Roads` mesh of
## the whole cut built before the first frame, `Roads_<x>_<z>_<k>` MeshInstance3Ds per chunk, one
## per part with roads (a dense chunk is planned in parts). A part is planned on a worker
## (RoadRibbonChunks.plan of a sub-cell, the exact LatticeDrape of its points, its ArrayMesh), so
## the main thread only adds the nodes. Behind the loading screen only the chunks the start camera
## sees within the start radius are built (`loading_filter`, ChunkRings.start_reach_m); the rest of
## the ring follows in play (the usual cores - 2 planning threads) and fades in
## (GeometryInstance3D.transparency 1 -> 0 over FADE_SECONDS: the road shader is in the
## transparent pass already, so no new pipeline); chunks built at once (loading screen,
## finish_chunks) show at once. Far chunks are freed like every other layer's (ChunkRings
## `road_ribbons`). The union of the chunks is the whole-cut ribbon triangle for triangle
## (RoadRibbonChunks).

const LAYER := &"road_ribbons"
## Chunk side in world units (two tree chunks, ~2.3 km): one draw per chunk.
const CHUNK_UNITS := 16.0
## A chunk is planned in n x n parts (n = 1, 2, 4), each at most this much road course (metres):
## a dense town part stays a worker job of a few seconds (smaller parts cost more: each plans the
## junctions around it).
const PART_LENGTH_M := 50000.0
const MAX_PART_SIDE := 4
## Fade-in of a chunk built in the background, seconds.
const FADE_SECONDS := 0.6
## Height band (world units) around the sampled terrain heights in which the start camera's
## frustum is tested.
const VIEW_HEIGHT_MARGIN := 1.0
## Step (world units) of the terrain height sample for that band.
const HEIGHT_SAMPLE_STEP := 2.0

var _planner: RoadRibbonChunks
## Callable(points: PackedVector2Array) -> PackedVector3Array: the exact drape (thread-safe).
var _drape := Callable()
var _material: Material
var _area := Rect2()
var _origin := Vector2.ZERO
var _manager: ChunkManager
var _height_range := Vector2(-INF, INF)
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


## Sets the layer up for `grid`'s real roads; `bridge_sites` cut the bridge runs (as the whole-cut
## ribbon), `drape` as above, `road_material` the real-road material, `area` / `origin` the
## chunked area and the chunk grid origin (world units), `height` = Callable(x, z) -> float of the
## drawn ground (the start view's frustum test), `manager` the ChunkManager it registers with.
## False when there is nothing to draw.
func setup(
	grid: HexGrid,
	bridge_sites: Array[Dictionary],
	drape: Callable,
	road_material: Material,
	area: Rect2,
	origin: Vector2,
	height: Callable,
	manager: ChunkManager,
	threads := false
) -> bool:
	if not RoadRibbons.active(grid):
		return false
	_planner = RoadRibbonChunks.new(grid, bridge_sites, threads)
	if _planner.is_empty():
		return false
	_drape = drape
	_material = road_material
	_area = area
	_origin = origin
	_manager = manager
	if height.is_valid():
		_height_range = _heights(area, height)
	return true


func chunk_layer() -> ChunkLayer:
	var layer := ChunkLayer.new(
		LAYER, CHUNK_UNITS, _area, build_chunk, free_chunk, Callable(), _origin
	)
	layer.parts = parts
	layer.plan_part = plan_part
	layer.loading_filter = in_start_view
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


## Part `part` of `count` of `chunk` (worker): the ArrayMesh of its ribbon, draped (the class lift
## added); null without road.
func plan_part(chunk: Vector2i, part: int, count: int) -> ArrayMesh:
	var side := roundi(sqrt(count))
	var cell := chunk * side + Vector2i(part % side, part / side)
	var data := _planner.plan(_origin, CHUNK_UNITS / side, cell)
	var points: PackedVector2Array = data["points"]
	if points.is_empty():
		return null
	var vertices: PackedVector3Array = _drape.call(points)
	var lifts: PackedFloat32Array = data["lift"]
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
	for mesh: ArrayMesh in meshes as Array:
		if mesh == null:
			continue
		var node := MeshInstance3D.new()
		node.name = "Roads_%d_%d_%d" % [chunk.x, chunk.y, nodes.size()]
		node.mesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if _manager != null and not _manager.building_at_once():
			node.transparency = 1.0
			_fading[node] = 0.0
		add_child(node)
		nodes.append(node)
	if not nodes.is_empty():
		_nodes[chunk] = nodes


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


## Whether `chunk` lies in the view of the viewport's camera (the start camera behind the loading
## screen): its rectangle over the terrain's height band touches the frustum. True without a camera.
func in_start_view(chunk: Vector2i) -> bool:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return true
	var rect := Rect2(_origin + Vector2(chunk) * CHUNK_UNITS, Vector2.ONE * CHUNK_UNITS)
	return box_in_frustum(rect, _height_range, camera.get_frustum())


## Whether the box over `rect` (XZ) from y = `heights`.x to .y touches the frustum `planes`
## (Camera3D.get_frustum: normals point out of the frustum); no planes: true.
static func box_in_frustum(rect: Rect2, heights: Vector2, planes: Array[Plane]) -> bool:
	if planes.size() < 6:
		return true
	for plane in planes:
		# The box corner farthest inside the plane (against its normal).
		var corner := Vector3(
			rect.position.x if plane.normal.x > 0.0 else rect.end.x,
			heights.x if plane.normal.y > 0.0 else heights.y,
			rect.position.y if plane.normal.z > 0.0 else rect.end.y
		)
		if plane.distance_to(corner) > 0.0:
			return false
	return true


## The road chunk nodes (tests, statistics).
func chunk_nodes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for nodes: Array[MeshInstance3D] in _nodes.values():
		result.append_array(nodes)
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


## The terrain's height band over `area` (sampled every HEIGHT_SAMPLE_STEP), with a margin.
static func _heights(area: Rect2, height: Callable) -> Vector2:
	var lo := INF
	var hi := -INF
	var x := area.position.x
	while x <= area.end.x:
		var z := area.position.y
		while z <= area.end.y:
			var h: float = height.call(x, z)
			lo = minf(lo, h)
			hi = maxf(hi, h)
			z += HEIGHT_SAMPLE_STEP
		x += HEIGHT_SAMPLE_STEP
	if lo > hi:
		return Vector2(-INF, INF)
	return Vector2(lo - VIEW_HEIGHT_MARGIN, hi + VIEW_HEIGHT_MARGIN)
