class_name BuildingGround
extends RefCounted
## How the buildings sit on the drawn ground (TASK-195a). Simulation heights never change.
##
## Fit: a building's base is the highest drawn ground (the near terrain surface, the lattice
## without near terrain) under its footprint's outer vertices; its walls skirt down to the
## lowest drawn ground there (the lattice too, which is what is drawn beyond the near ring) less
## SKIRT_BELOW_M; a footprint of PLATE_MIN_M2 or more sits on a flat plate PLATE_GROW_M wider
## than its box (LOD0 only), whose skirt reaches the ground too.
##
## Flattening (near ring only): the near terrain's vertices are pulled to a building's floor (its
## base) by a weight, 1 inside the footprint, falling linearly to 0 RAMP_M outside it
## (`flatten(height, x, z)`, the reference: the expression FLATTEN_EXPRESSION, shared with the
## terrain shader's building_flatten.gdshaderinc). The LOD0 tile plans rasterise their buildings'
## (floor, weight) at the near terrain's vertices (`patch_of`, on the worker threads); the built
## tiles' patches are blitted into one window texture around the camera target (`update`, at most
## once a frame when something changed), which the terrain shader reads per near vertex
## (texelFetch: exact at the vertices the mesh has) through the global uniforms; TerrainNear's
## drawn heights read the same window (`vertex_flatten`). Without near terrain (LOW, far camera)
## nothing is flattened.

const SKIRT_BELOW_M := 0.3
const PLATE_MIN_M2 := 1000.0
const PLATE_GROW_M := 1.5
## The plate's top lies this far above the floor (the flattened ground under it is the floor).
const PLATE_LIFT_M := 0.05
const RAMP_M := 1.5
## The shader expression (building_flatten.gdshaderinc): `flatten` = (floor, weight).
const FLATTEN_EXPRESSION := "mix(height, flatten.x, flatten.y)"
## Window of WINDOW_TILES x WINDOW_TILES LOD0 tiles centred on the camera target's tile.
const WINDOW_TILES := 5
const INCLUDE := "res://assets/shaders/building_flatten.gdshaderinc"

static var _added: Dictionary = {}
static var _dummy: ImageTexture

var _set: BuildingSet
var _near: TerrainNear
var _lattice_ground: Callable
var _fits := {}
var _fits_lock := Mutex.new()
## Near vertex grid: origin (world) and spacing.
var _origin := Vector2.ZERO
var _step := TerrainNear.STEP
## Vector2i LOD0 tile -> Array of patches ({"at": Vector2i first vertex, "image": RGBAF Image}).
var _patches := {}
var _window: Image
## The window's texels (RGBA floats), read by vertex_flatten / flatten_block.
var _window_data := PackedFloat32Array()
var _window_first := Vector2i.ZERO
## World rectangles whose flattening changed since the last update (tiles added / removed).
var _changed: Array[Rect2] = []
var _texture: ImageTexture
var _window_tile := Vector2i(1 << 20, 1 << 20)
var _dirty := false
var _bound := false


## The fit of the buildings of `set` on the drawn near surface of `near` (null: the lattice
## everywhere) and `lattice_ground` (Callable(x, z) -> float, thread-safe: the lattice mesh), near
## vertices from `vertex_origin` (the lattice origin).
func _init(
	buildings: BuildingSet,
	near: TerrainNear,
	lattice_ground: Callable,
	vertex_origin := Vector2.ZERO
) -> void:
	_set = buildings
	_near = near
	_lattice_ground = lattice_ground
	_origin = vertex_origin


## Registers the terrain shader's globals with the flattening off (before any world material).
static func register_off() -> void:
	if _dummy == null:
		var image := Image.create(1, 1, false, Image.FORMAT_RGBAF)
		_dummy = ImageTexture.create_from_image(image)
	_global(&"building_flatten_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _dummy)
	_global(&"building_flatten_rect", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)


## Registers the globals (off) unless something did already: the shaders that read them (roads,
## ground overlays) may be made before MapView.build.
static func ensure_globals() -> void:
	if not _added.has(&"building_flatten_rect"):
		register_off()


static func _global(param: StringName, type_id: int, value: Variant) -> void:
	if _added.has(param):
		RenderingServer.global_shader_parameter_set(param, value)
	else:
		RenderingServer.global_shader_parameter_add(param, type_id, value)
		_added[param] = true


## (base, bottom) of building `i` in world units: the highest drawn ground under its footprint and
## the lowest drawn or lattice ground under it (and under its plate) less SKIRT_BELOW_M. Cached per
## building; thread-safe. `memo` (Vector2i -> float) keeps the near vertex heights across the fits
## of one caller (a tile part's neighbouring buildings share vertices, TASK-275f); a vertex height
## does not depend on who asks, so the fit is the same with or without it.
func fit(i: int, memo: Dictionary = {}) -> Vector2:
	_fits_lock.lock()
	var known: Variant = _fits.get(i)
	_fits_lock.unlock()
	if known != null:
		return known
	var u := _set.units_per_m
	var points := _set.footprint_points(i)
	var plate := has_plate(i)
	var corners := _set.box_corners(i, PLATE_GROW_M) if plate else PackedVector2Array()
	var near := PackedFloat64Array()
	if _near != null:
		# The near surface at every point, its vertices read as one batch (TASK-278): the same
		# heights as surface_height_memo one point at a time.
		near = _near.surface_heights_memo(points + corners, u, memo)
	var high := -INF
	var low := INF
	for k in points.size():
		var x := points[k].x * u
		var z := points[k].y * u
		var h: float = near[k] if _near != null else _lattice_ground.call(x, z)
		high = maxf(high, h)
		low = minf(low, minf(h, _lattice_ground.call(x, z)))
	for k in corners.size():
		var x := corners[k].x * u
		var z := corners[k].y * u
		var h: float = near[points.size() + k] if _near != null else _lattice_ground.call(x, z)
		low = minf(low, minf(h, _lattice_ground.call(x, z)))
	var result := Vector2(high, low - SKIRT_BELOW_M * u)
	_fits_lock.lock()
	_fits[i] = result
	_fits_lock.unlock()
	return result


## The drawn near surface at (x, z) (TerrainNear.surface_height_at; the lattice without near
## terrain), its vertex heights shared through `memo`.
func near_height(x: float, z: float, memo: Dictionary = {}) -> float:
	if _near == null:
		return _lattice_ground.call(x, z)
	return _near.surface_height_memo(x, z, memo)


## The lattice mesh height at (x, z) (world units): what is drawn beyond the near ring.
func lattice_height(x: float, z: float) -> float:
	return _lattice_ground.call(x, z)


func has_plate(i: int) -> bool:
	return _set.area_m2[i] >= PLATE_MIN_M2 and _set.geometry.is_point(i) == false


## The flattening weight of a footprint `points` (world units) at `p`: 1 inside, linear to 0 at
## RAMP_M outside.
func weight_of(points: PackedVector2Array, p: Vector2) -> float:
	if Geometry2D.is_point_in_polygon(p, points):
		return 1.0
	var best := INF
	var n := points.size()
	for k in n:
		var q := Geometry2D.get_closest_point_to_segment(p, points[k], points[(k + 1) % n])
		best = minf(best, p.distance_squared_to(q))
	var ramp := RAMP_M * _set.units_per_m
	return clampf(1.0 - sqrt(best) / ramp, 0.0, 1.0)


## The (floor, weight) of the buildings at world point `p` (the strongest one wins); the reference
## of what the patches rasterise.
func sample(p: Vector2) -> Vector2:
	var best := Vector2.ZERO
	var tile := _set.tile_at(p)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for i in _set.in_tile(tile + Vector2i(dx, dz)):
				var w := weight_of(_footprint_units(i), p)
				if w > best.y:
					best = Vector2(fit(i).x, w)
	return best


## The flattened height at (x, z) of a ground `height` (reference of FLATTEN_EXPRESSION).
func flatten(height: float, x: float, z: float) -> float:
	var flat := sample(Vector2(x, z))
	return lerpf(height, flat.x, flat.y)


func _footprint_units(i: int) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in _set.footprint_points(i):
		result.append(p * _set.units_per_m)
	return result


## The near vertices (floor, weight, raw height) of `indices` (buildings): one RGBAF image over the
## vertices their ramps touch (alpha 1 where a building pulls the vertex), from vertex `at`; {}
## when none. The raw height lets what is draped on the ground follow the flattening
## (`flatten_delta`, TASK-195b). Pure, worker threads.
func patch_of(indices: PackedInt32Array) -> Dictionary:
	var ramp := RAMP_M * _set.units_per_m
	var shapes: Array[PackedVector2Array] = []
	var floors := PackedFloat32Array()
	var first := Vector2i(1 << 30, 1 << 30)
	var last := -first
	for i in indices:
		var points := _footprint_units(i)
		if points.size() < 3:
			continue
		var lo := points[0]
		var hi := points[0]
		for p in points:
			lo = lo.min(p)
			hi = hi.max(p)
		first = first.min(Vector2i(((lo - Vector2(ramp, ramp) - _origin) / _step).ceil()))
		last = last.max(Vector2i(((hi + Vector2(ramp, ramp) - _origin) / _step).floor()))
		shapes.append(points)
		floors.append(fit(i).x)
	if shapes.is_empty() or last.x < first.x or last.y < first.y:
		return {}
	var size := last - first + Vector2i.ONE
	var data := PackedFloat32Array()
	data.resize(size.x * size.y * 4)
	var core := PackedByteArray()
	core.resize(size.x * size.y * 2)
	for s in shapes.size():
		var points := shapes[s]
		var lo := points[0]
		var hi := points[0]
		for p in points:
			lo = lo.min(p)
			hi = hi.max(p)
		var a := Vector2i(((lo - Vector2(ramp, ramp) - _origin) / _step).ceil()) - first
		var b := Vector2i(((hi + Vector2(ramp, ramp) - _origin) / _step).floor()) - first
		for j in range(maxi(a.y, 0), mini(b.y, size.y - 1) + 1):
			for i in range(maxi(a.x, 0), mini(b.x, size.x - 1) + 1):
				var p := _origin + Vector2(first + Vector2i(i, j)) * _step
				var w := weight_of(points, p)
				var k := (j * size.x + i) * 4
				if w > 0.0 and w > data[k + 1]:
					data[k] = floors[s]
					data[k + 1] = w
					data[k + 2] = _raw_height(first + Vector2i(i, j))
					data[k + 3] = 1.0
					if w >= 1.0:
						core[(j * size.x + i) * 2 + 1] = 255
	var image := Image.create_from_data(
		size.x, size.y, false, Image.FORMAT_RGBAF, data.to_byte_array()
	)
	var core_mask := Image.create_from_data(size.x, size.y, false, Image.FORMAT_LA8, core)
	return {"at": first, "image": image, "core": core_mask}


## The patches of a built LOD0 tile (its parts' patch_of results) are drawn from now on.
func add_tile(tile: Vector2i, patches: Array) -> void:
	var kept: Array = []
	for patch: Dictionary in patches:
		if not patch.is_empty():
			kept.append(patch)
			_changed.append(_patch_rect(patch))
	_patches[tile] = kept
	_dirty = true


func remove_tile(tile: Vector2i) -> void:
	if not _patches.has(tile):
		return
	for patch: Dictionary in _patches[tile]:
		_changed.append(_patch_rect(patch))
	_patches.erase(tile)
	_dirty = true


## World rectangle of a patch's vertices.
func _patch_rect(patch: Dictionary) -> Rect2:
	var at: Vector2i = patch["at"]
	var size: Vector2i = (patch["image"] as Image).get_size()
	return Rect2(_origin + Vector2(at) * _step, Vector2(size - Vector2i.ONE) * _step)


func has_tile(tile: Vector2i) -> bool:
	return _patches.has(tile)


## Recentres the window on `target` (world XZ) and re-blits it when anything changed; binds the
## globals on the first call. Main thread, once a frame. Returns the world rectangles whose
## flattening changed (the near chunks there re-read their drawn heights); a recentred window
## keeps the values of every vertex near the target (it spans WINDOW_TILES tiles, the LOD0 ring
## fewer), so it adds none.
func update(target: Vector2) -> Array[Rect2]:
	var tile := _set.tile_at(target)
	if tile != _window_tile:
		_window_tile = tile
		_dirty = true
	var changed: Array[Rect2] = []
	if not _dirty:
		return changed
	_dirty = false
	var side := window_side()
	if _window == null:
		_window = Image.create(side, side, false, Image.FORMAT_RGBAF)
	_window.fill(Color(0.0, 0.0, 0.0, 0.0))
	_window_first = window_first_vertex()
	# Two passes: every patch's ramps and floors, then the footprint interiors again on top, so a
	# vertex inside a footprint always keeps its own floor whatever part or tile came later (the
	# ramps of two buildings of different parts that meet at one vertex: the later one wins).
	for pass_mask in ["image", "core"]:
		for patches: Array in _patches.values():
			for patch: Dictionary in patches:
				var image: Image = patch["image"]
				var at: Vector2i = patch["at"]
				_window.blit_rect_mask(
					image,
					patch[pass_mask],
					Rect2i(Vector2i.ZERO, image.get_size()),
					at - _window_first
				)
	_window_data = _window.get_data().to_float32_array()
	if _texture == null:
		_texture = ImageTexture.create_from_image(_window)
	else:
		_texture.update(_window)
	var corner := _origin + Vector2(_window_first) * _step
	_global(&"building_flatten_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _texture)
	_global(
		&"building_flatten_rect",
		RenderingServer.GLOBAL_VAR_TYPE_VEC4,
		Vector4(corner.x, corner.y, 1.0 / _step, 1.0)
	)
	_bound = true
	changed = _changed
	_changed = []
	return changed


## Turns the flattening off (no near terrain).
func switch_off() -> void:
	if _bound:
		register_off()
		_bound = false
		_window_tile = Vector2i(1 << 20, 1 << 20)


func window_side() -> int:
	return roundi(WINDOW_TILES * BuildingLod.TILE_UNITS / _step) + 1


## Global near vertex index of the window's first texel.
func window_first_vertex() -> Vector2i:
	var corner := (
		_set.origin
		+ Vector2(_window_tile - Vector2i.ONE * (WINDOW_TILES / 2)) * BuildingLod.TILE_UNITS
	)
	return Vector2i(((corner - _origin) / _step).round())


## (floor, weight) of global near vertex (gi, gj) in the window (zero outside it or before the
## first update): what the terrain shader applies there.
func vertex_flatten(gi: int, gj: int) -> Vector2:
	if _window_data.is_empty():
		return Vector2.ZERO
	var side := _window.get_width()
	var t := Vector2i(gi, gj) - _window_first
	if t.x < 0 or t.y < 0 or t.x >= side or t.y >= side:
		return Vector2.ZERO
	var k := (t.y * side + t.x) * 4
	return Vector2(_window_data[k], _window_data[k + 1])


## The unflattened height of global near vertex `g` (the near mesh's; the lattice without one).
func _raw_height(g: Vector2i) -> float:
	if _near != null:
		return _near.raw_height(g.x, g.y)
	var p := _origin + Vector2(g) * _step
	return _lattice_ground.call(p.x, p.y)


## How far the flattening moves the drawn near ground at world (x, z) (TASK-195b; the reference of
## building_flatten_delta): the near mesh's triangle there, each vertex moved by weight * (floor -
## raw height), interpolated as TerrainNear.drawn_height_at does. 0 outside the window.
func flatten_delta(x: float, z: float) -> float:
	if _window_data.is_empty():
		return 0.0
	var f := (Vector2(x, z) - _origin) / _step - Vector2(_window_first)
	var g := Vector2i(f.floor())
	var u := f.x - g.x
	var v := f.y - g.y
	var side := _window.get_width()
	if g.x < 0 or g.y < 0 or g.x + 1 >= side or g.y + 1 >= side:
		return 0.0
	var pb := _pull(g + Vector2i(1, 0), side)
	var pc := _pull(g + Vector2i(0, 1), side)
	if u + v <= 1.0:
		var pa := _pull(g, side)
		return pa + u * (pb - pa) + v * (pc - pa)
	var pd := _pull(g + Vector2i(1, 1), side)
	return pd + (1.0 - u) * (pc - pd) + (1.0 - v) * (pb - pd)


## weight * (floor - raw height) of window texel `t`.
func _pull(t: Vector2i, side: int) -> float:
	var k := (t.y * side + t.x) * 4
	return _window_data[k + 1] * (_window_data[k] - _window_data[k + 2])


## A near vertex height after the flattening at global vertex (gi, gj).
func flatten_vertex(height: float, gi: int, gj: int) -> float:
	var flat := vertex_flatten(gi, gj)
	return lerpf(height, flat.x, flat.y)


## Flattens a row-major block of `row` x `row` vertex heights whose first vertex is global vertex
## `first` (TerrainNear.chunk_heights), in place; whether any of them lies on a floor or its ramp.
func flatten_block(heights: PackedFloat32Array, first: Vector2i, row: int) -> bool:
	if _window_data.is_empty():
		return false
	var any := false
	var side := _window.get_width()
	var t0 := first - _window_first
	for b in row:
		var tj := t0.y + b
		if tj < 0 or tj >= side:
			continue
		for a in row:
			var ti := t0.x + a
			if ti < 0 or ti >= side:
				continue
			var k := (tj * side + ti) * 4
			var w := _window_data[k + 1]
			if w > 0.0:
				heights[b * row + a] = lerpf(heights[b * row + a], _window_data[k], w)
				any = true
	return any


## The world rectangle the window covers (empty before the first update).
func window_rect() -> Rect2:
	if _window == null:
		return Rect2()
	var corner := _origin + Vector2(_window_first) * _step
	return Rect2(corner, Vector2.ONE * (window_side() - 1) * _step)
