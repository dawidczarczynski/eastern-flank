class_name BuildingMask
extends RefCounted
## Where no vegetation may stand because a building is there (TASK-195b, ADR 0043 amendment): the
## footprints (BuildingFootprints) grown by MARGIN_M, rasterised into bit tiles, read by every
## placing layer of the real scale – the GPU layers through two window textures that follow the
## camera (assets/shaders/building_mask.gdshaderinc, the text of SHADER_FUNCTIONS), the CPU
## planners and the GDScript references through `blocked` (the same bits).
##
## Two levels on one lattice of TILE_M x TILE_M tiles anchored at the grid frame's origin (metres):
## NEAR, 0.5 m cells (512 a tile), and FAR, 2 m cells (128 a tile). A cell is blocked when its
## centre lies inside a footprint (holes free: even-odd over all rings) or within MARGIN_M + half
## the cell's diagonal of a ring (a point structure: of its disc), so every point within MARGIN_M
## of a footprint falls in a blocked cell and no blocked cell reaches farther than MARGIN_M + a
## cell's diagonal (1.71 m near). The FAR level is then dilated by one cell (8 neighbours) so the
## coarse level never lets an item into a footprint where the fine one would not. Courtyards are
## free again MARGIN_M (plus at most a diagonal) inside the hole's ring.
##
## Bits: one byte holds 8 cells along x (bit k = cell 8 * byte + k), TILE_CELLS / 8 bytes a row,
## rows along z. A tile is a PackedByteArray of tile_bytes(level), empty when no building reaches
## it.
## Tiles are rasterised on worker threads, on demand: by the plans of the 195a building tiles
## (`ensure_buildings`: a LOD1 tile makes the FAR tiles of its buildings, a LOD0 tile the NEAR
## ones, so a building is in the mask before its tile is drawn), by the window for the tiles it
## shows, and synchronously by `blocked` (the CPU planners, tests). Thread-safe (a Mutex around the
## cache; a tile computed twice by two threads is the same bits).
##
## Windows (`start_window`, only with a RenderingDevice): per level WINDOW_TILES x WINDOW_TILES
## tiles centred on the tile corner nearest to the camera (NEAR: >= 384 m around it, grass, crops,
## shrubs, full trees; FAR: >= 1408 m, the forest impostors' reach), one R8 texture each of the
## window's tiles as blocks of bytes in window order (tile tx + tz * WINDOW_TILES), read WIDTH
## bytes a texel row, plus one presence row (texel tx + tz * WINDOW_TILES of the last row is 255
## when that tile is in the window): composing is a few memory copies, not a blit per texel. A
## layer reads NEAR where the NEAR window has the tile, else FAR, else nothing is blocked. The
## textures and their rects are global shader uniforms
## (building_mask_near / _far, building_mask_near_rect / _far_rect: corner xz in world units,
## cells per world unit, on) and the compute passes get them through CompactedScatterLayer
## (`compute_textures`, `compute_rects`). Recomposed and uploaded only when the window moved or a
## tile arrived, one window a frame.

enum Level { NEAR, FAR }

const MARGIN_M := 1.0
const TILE_M := 256.0
## Per level: cell size (metres), cells along a tile side, window side in tiles, dilation (cells).
const CELL_M: Array[float] = [0.5, 2.0]
const TILE_CELLS: Array[int] = [512, 128]
const WINDOW_TILES: Array[int] = [4, 12]
const DILATE: Array[int] = [0, 1]
## Bytes a texel row of a window texture.
const WIDTH := 256
## Span sort key of `_merge_spans`: start << MERGE_SHIFT | end (a tile's cells stay below 1 << it:
## every TILE_CELLS entry must be <= 1 << MERGE_SHIFT, checked in test_building_mask.gd).
const MERGE_SHIFT := 10
const MERGE_MASK := (1 << MERGE_SHIFT) - 1
## Metres the rows an edge is tested on reach past its capsule (`_polygon_rows`).
const ROW_SLACK_M := 0.01
const INCLUDE := "res://assets/shaders/building_mask.gdshaderinc"
## Global uniform names.
const MAPS: Array[StringName] = [&"building_mask_near", &"building_mask_far"]
const RECTS: Array[StringName] = [&"building_mask_near_rect", &"building_mask_far_rect"]

## The shader functions (assets/shaders/building_mask.gdshaderinc holds this very text).
const SHADER_FUNCTIONS := """const int BUILDING_MASK_NEAR_TILES = 4;
const int BUILDING_MASK_NEAR_CELLS = 512;
const int BUILDING_MASK_FAR_TILES = 12;
const int BUILDING_MASK_FAR_CELLS = 128;
const int BUILDING_MASK_WIDTH = 256;

// BuildingMask.window_bit, first part: the cell of p in a window (xy) and its tile's index in the
// window (z), or z = -1 when the window is off or does not cover p.
ivec3 building_mask_cell(vec4 rect, int tiles, int tile_cells, vec2 p) {
	if (rect.w < 0.5) {
		return ivec3(0, 0, -1);
	}
	ivec2 c = ivec2(floor((p - rect.xy) * rect.z));
	int side = tiles * tile_cells;
	if (c.x < 0 || c.y < 0 || c.x >= side || c.y >= side) {
		return ivec3(0, 0, -1);
	}
	ivec2 t = c / tile_cells;
	return ivec3(c, t.x + t.y * tiles);
}

// BuildingMask.window_texel: the texel of the cell's byte - the tiles are blocks of
// tile_cells * tile_cells / 8 bytes in window order, rows of tile_cells / 8 bytes, read
// BUILDING_MASK_WIDTH bytes a texel row.
ivec2 building_mask_texel(ivec3 c, int tile_cells) {
	ivec2 local = c.xy - (c.xy / tile_cells) * tile_cells;
	int row_bytes = tile_cells / 8;
	int at = c.z * row_bytes * tile_cells + local.y * row_bytes + local.x / 8;
	return ivec2(at % BUILDING_MASK_WIDTH, at / BUILDING_MASK_WIDTH);
}

// BuildingMask.window_size: the presence row follows the tiles' rows (texel = tile index).
ivec2 building_mask_presence(ivec3 c, int tiles, int tile_cells) {
	return ivec2(c.z, tiles * tiles * tile_cells * (tile_cells / 8) / BUILDING_MASK_WIDTH);
}

// BuildingMask.window_bit, second part: 1 blocked, 0 free, -1 the window lacks the tile.
int building_mask_bit(ivec3 c, float presence, float bits) {
	if (c.z < 0 || presence < 0.5) {
		return -1;
	}
	return (int(round(bits * 255.0)) >> (c.x % 8)) & 1;
}

// BuildingMask.window_blocked: no item stands here (a building's footprint + 1 m).
bool building_blocked(vec2 p) {
	const int NT = BUILDING_MASK_NEAR_TILES;
	const int NC = BUILDING_MASK_NEAR_CELLS;
	const int FT = BUILDING_MASK_FAR_TILES;
	const int FC = BUILDING_MASK_FAR_CELLS;
	ivec3 c = building_mask_cell(building_mask_near_rect, NT, NC, p);
	if (c.z >= 0) {
		float presence = texelFetch(building_mask_near, building_mask_presence(c, NT, NC), 0).r;
		float bits = texelFetch(building_mask_near, building_mask_texel(c, NC), 0).r;
		int bit = building_mask_bit(c, presence, bits);
		if (bit >= 0) {
			return bit == 1;
		}
	}
	c = building_mask_cell(building_mask_far_rect, FT, FC, p);
	if (c.z < 0) {
		return false;
	}
	float presence = texelFetch(building_mask_far, building_mask_presence(c, FT, FC), 0).r;
	float bits = texelFetch(building_mask_far, building_mask_texel(c, FC), 0).r;
	return building_mask_bit(c, presence, bits) == 1;
}"""

## The mask of the battle being drawn (BuildingField.setup; null when none): what the GDScript
## twins of the GPU layers and the CPU planners read through `blocks`.
static var active: BuildingMask
static var _added: Dictionary = {}
## The window textures (fixed size, created once: the compute passes keep their RIDs) and rects.
static var _maps: Array[ImageTexture] = []
static var _rects: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO]

var footprints: BuildingFootprints
## World units of one metre.
var units_per_m := 1.0
## Wall time of the last update (µs), for the frame budget test and stats.
var last_update_usec := 0

var _lock := Mutex.new()
## Per level: Vector2i tile -> PackedByteArray (empty: nothing blocked).
var _tiles: Array[Dictionary] = [{}, {}]
## Per level: tiles a worker is rasterising.
var _pending: Array[Dictionary] = [{}, {}]
var _tasks: Array[int] = []
var _window_on := false
var _window_first: Array[Vector2i] = [Vector2i(1 << 20, 0), Vector2i(1 << 20, 0)]
var _window_images: Array[Image] = [null, null]
## Per level: the window's bytes (the texture's data; window_bit reads it).
var _window_data: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
## Per level: an empty tile's bytes.
var _zeros: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
## Per level: a tile arrived since the last composition (set by workers under the lock).
var _arrived: Array[bool] = [false, false]
## Per level: the window moved and must be recomposed (main thread only).
var _stale: Array[bool] = [false, false]
## The level composed first in the next update (the two take turns, so a near window that gets
## a tile every frame while panning does not starve the far one).
var _next_level := 0


func _init(source: BuildingFootprints, world_units_per_m: float) -> void:
	footprints = source
	units_per_m = world_units_per_m


## Whether world point (x, z) is blocked by the active mask (false without one): the call every
## GDScript twin of a placing layer and every CPU planner makes where its shader calls
## building_blocked. Thread-safe.
static func blocks(x: float, z: float) -> bool:
	var mask := active
	return mask != null and mask.blocked(x, z)


## Registers the global uniforms with the mask off (before any world material; MapView.build); no
## mask is active.
static func register_off() -> void:
	active = null
	_make_maps()
	for level in 2:
		_rects[level] = Vector4.ZERO
		_global(MAPS[level], RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, _maps[level])
		_global(RECTS[level], RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)


static func _make_maps() -> void:
	if not _maps.is_empty():
		return
	for level in 2:
		var size := window_size(level)
		var image := Image.create(size.x, size.y, false, Image.FORMAT_R8)
		_maps.append(ImageTexture.create_from_image(image))


static func _global(param: StringName, type_id: int, value: Variant) -> void:
	if _added.has(param):
		RenderingServer.global_shader_parameter_set(param, value)
	else:
		RenderingServer.global_shader_parameter_add(param, type_id, value)
		_added[param] = true


## Texels of level `level`'s window texture: the tiles' blocks, WIDTH bytes a row, plus the
## presence row.
static func window_size(level: int) -> Vector2i:
	var k := WINDOW_TILES[level]
	@warning_ignore("integer_division")
	return Vector2i(WIDTH, k * k * tile_bytes(level) / WIDTH + 1)


## Bytes of one tile at `level`.
static func tile_bytes(level: int) -> int:
	@warning_ignore("integer_division")
	return TILE_CELLS[level] * TILE_CELLS[level] / 8


## The compute passes' mask textures (CompactedScatterLayer, bindings MASK_BINDING..), render
## thread: the fixed window textures.
static func compute_textures() -> Array[Texture2D]:
	_make_maps()
	var result: Array[Texture2D] = []
	result.assign(_maps)
	return result


## The compute passes' mask rects (near, far): what the global uniforms hold.
static func compute_rects() -> Array[Vector4]:
	return _rects.duplicate()


## The test radius of a cell's centre at `level` (metres): MARGIN_M plus half the cell diagonal.
static func reach_m(level: int) -> float:
	return MARGIN_M + CELL_M[level] * sqrt(2.0) * 0.5


## The tile of metre point `p`.
static func tile_of(p: Vector2) -> Vector2i:
	return Vector2i((p / TILE_M).floor())


# --- Reference (CPU) ----------------------------------------------------------------------------


## Whether world point (x, z) is blocked at the NEAR level: the reference every CPU planner and
## every GDScript twin of a GPU layer reads (rasterises the tile on first use). Thread-safe.
func blocked(x: float, z: float) -> bool:
	return level_blocked(Level.NEAR, Vector2(x, z) / units_per_m)


## Whether metre point `p` is blocked at `level`.
func level_blocked(level: int, p: Vector2) -> bool:
	var cell := Vector2i((p / CELL_M[level]).floor())
	var n := TILE_CELLS[level]
	var tile := Vector2i(floori(float(cell.x) / n), floori(float(cell.y) / n))
	var bits := tile_bits(level, tile)
	if bits.is_empty():
		return false
	var local := cell - tile * n
	return bits[(local.y * n + local.x) >> 3] >> (local.x & 7) & 1 == 1


## The raster of `tile` at `level` (empty: nothing blocked), rasterised now if not cached.
func tile_bits(level: int, tile: Vector2i) -> PackedByteArray:
	_lock.lock()
	var known := _tiles[level].has(tile)
	var bits: PackedByteArray = _tiles[level].get(tile, PackedByteArray())
	_lock.unlock()
	if known:
		return bits
	bits = raster(level, tile)
	_store(level, tile, bits)
	return bits


func has_tile(level: int, tile: Vector2i) -> bool:
	_lock.lock()
	var known := _tiles[level].has(tile)
	_lock.unlock()
	return known


func _store(level: int, tile: Vector2i, bits: PackedByteArray) -> void:
	_lock.lock()
	if not _tiles[level].has(tile):
		_tiles[level][tile] = bits
		_arrived[level] = true
	_pending[level].erase(tile)
	_lock.unlock()


## Rasterises the tiles of `level` the footprints of `indices` (with the cell reach and the
## dilation) touch; worker threads (the 195a tile plans). Returns the tiles.
func ensure_buildings(level: int, indices: PackedInt32Array) -> Array[Vector2i]:
	var grow := reach_m(level) + CELL_M[level] * (DILATE[level] + 1)
	var tiles := {}
	for i in indices:
		var box := footprints.bounds(i).grow(grow)
		var a := tile_of(box.position)
		var b := tile_of(box.end)
		for tz in range(a.y, b.y + 1):
			for tx in range(a.x, b.x + 1):
				tiles[Vector2i(tx, tz)] = true
	var result: Array[Vector2i] = []
	for tile: Vector2i in tiles:
		tile_bits(level, tile)
		result.append(tile)
	return result


## The bits of `tile` at `level` (empty when no building reaches it). Pure, any thread.
func raster(level: int, tile: Vector2i) -> PackedByteArray:
	var cell := CELL_M[level]
	var n := TILE_CELLS[level]
	var apron := DILATE[level]
	var reach := reach_m(level)
	var x0 := tile.x * TILE_M
	var z0 := tile.y * TILE_M
	var area := Rect2(
		x0 - apron * cell, z0 - apron * cell, (n + 2 * apron) * cell, (n + 2 * apron) * cell
	)
	var found := footprints.candidates(area.grow(reach))
	if found.is_empty():
		return PackedByteArray()
	# Per row (apron rows included) the cell intervals [a, b] as pairs.
	var rows: Array[PackedInt32Array] = []
	rows.resize(n + 2 * apron)
	for r in rows.size():
		rows[r] = PackedInt32Array()
	var lo_cell := -apron
	var hi_cell := n - 1 + apron
	for i in found:
		if footprints.is_point(i):
			_disc_rows(
				rows,
				footprints.anchor(i) - Vector2(x0, z0),
				footprints.point_radius_m(i) + reach,
				cell,
				lo_cell,
				hi_cell
			)
		else:
			_polygon_rows(rows, footprints.rings(i), Vector2(x0, z0), reach, cell, lo_cell, hi_cell)
	var bytes := PackedByteArray()
	@warning_ignore("integer_division")
	var row_bytes := n / 8
	bytes.resize(row_bytes * n)
	var any := false
	# Each row's spans grown by the dilation, clipped to the tile and merged (TASK-275f: the
	# footprints' edges give many overlapping spans a row; painting is an OR, so the union paints
	# the same bits).
	var merged: Array[PackedInt32Array] = []
	merged.resize(rows.size())
	for r in rows.size():
		merged[r] = _merge_spans(rows[r], apron, n)
	for j in n:
		var offset := j * row_bytes
		for dj in range(-apron, apron + 1):
			var spans := merged[j + dj + apron]
			for k in range(0, spans.size(), 2):
				_paint(bytes, offset, spans[k], spans[k + 1])
				any = true
	if not any:
		return PackedByteArray()
	return bytes


## The union of the cell intervals `spans` (pairs a, b) each grown by `apron` cells and clipped to
## [0, n - 1] (an interval wholly outside dropped), as sorted disjoint pairs.
static func _merge_spans(spans: PackedInt32Array, apron: int, n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if spans.is_empty():
		return out
	# One key a span: clipped start << MERGE_SHIFT | clipped end, sorted natively.
	var keys := PackedInt32Array()
	for k in range(0, spans.size(), 2):
		if spans[k + 1] + apron < 0 or spans[k] - apron > n - 1:
			continue
		var a := clampi(spans[k] - apron, 0, n - 1)
		var b := clampi(spans[k + 1] + apron, 0, n - 1)
		keys.append(a << MERGE_SHIFT | b)
	if keys.is_empty():
		return out
	keys.sort()
	var lo := keys[0] >> MERGE_SHIFT
	var hi := keys[0] & MERGE_MASK
	for k in range(1, keys.size()):
		var a := keys[k] >> MERGE_SHIFT
		var b := keys[k] & MERGE_MASK
		if a > hi + 1:
			out.append(lo)
			out.append(hi)
			lo = a
			hi = b
		elif b > hi:
			hi = b
	out.append(lo)
	out.append(hi)
	return out


## Cell interval of centres x0 + (i + 0.5) * cell within [lo, hi] (tile-local metres) appended to
## `spans`, clamped to [lo_cell, hi_cell].
static func _push(
	spans: PackedInt32Array, lo: float, hi: float, cell: float, lo_cell: int, hi_cell: int
) -> void:
	var a := maxi(ceili(lo / cell - 0.5), lo_cell)
	var b := mini(floori(hi / cell - 0.5), hi_cell)
	if a <= b:
		spans.append(a)
		spans.append(b)


static func _disc_rows(
	rows: Array[PackedInt32Array],
	c: Vector2,
	radius: float,
	cell: float,
	lo_cell: int,
	hi_cell: int
) -> void:
	var j0 := maxi(ceili((c.y - radius) / cell - 0.5), lo_cell)
	var j1 := mini(floori((c.y + radius) / cell - 0.5), hi_cell)
	for j in range(j0, j1 + 1):
		var dz := (j + 0.5) * cell - c.y
		var h2 := radius * radius - dz * dz
		if h2 < 0.0:
			continue
		var h := sqrt(h2)
		_push(rows[j - lo_cell], c.x - h, c.x + h, cell, lo_cell, hi_cell)


## The rows of a footprint (rings in metres, `origin` the tile corner): the even-odd interior of all
## rings plus every edge's capsule of radius `reach`.
static func _polygon_rows(
	rows: Array[PackedInt32Array],
	rings: Array[PackedVector2Array],
	origin: Vector2,
	reach: float,
	cell: float,
	lo_cell: int,
	hi_cell: int
) -> void:
	var ax := PackedFloat32Array()
	var az := PackedFloat32Array()
	var bx := PackedFloat32Array()
	var bz := PackedFloat32Array()
	var top := INF
	var bottom := -INF
	for ring in rings:
		var m := ring.size()
		for k in m:
			var a := ring[k] - origin
			var b := ring[(k + 1) % m] - origin
			ax.append(a.x)
			az.append(a.y)
			bx.append(b.x)
			bz.append(b.y)
			top = minf(top, a.y)
			bottom = maxf(bottom, a.y)
	var j0 := maxi(ceili((top - reach) / cell - 0.5), lo_cell)
	var j1 := mini(floori((bottom + reach) / cell - 0.5), hi_cell)
	if j1 < j0:
		return
	var edges := ax.size()
	var r2 := reach * reach
	# Per row of [j0, j1]: the even-odd crossings of the rings (TASK-275f: edge by edge, each over
	# the rows its capsule can reach, not every edge on every row).
	var crossings: Array[PackedFloat32Array] = []
	crossings.resize(j1 - j0 + 1)
	for k in crossings.size():
		crossings[k] = PackedFloat32Array()
	for e in edges:
		var x_a := ax[e]
		var z_a := az[e]
		var x_b := bx[e]
		var z_b := bz[e]
		var dx := x_b - x_a
		var dzz := z_b - z_a
		var l2 := dx * dx + dzz * dzz
		var band := reach * sqrt(l2)
		# The rows the edge's capsule can reach, grown by ROW_SLACK_M (a superset: a row beyond it
		# misses the capsule by more than any rounding); the exact tests below decide, as they
		# did on every row.
		var e0 := maxi(ceili((minf(z_a, z_b) - reach - ROW_SLACK_M) / cell - 0.5), j0)
		var e1 := mini(floori((maxf(z_a, z_b) + reach + ROW_SLACK_M) / cell - 0.5), j1)
		for j in range(e0, e1 + 1):
			var zc := (j + 0.5) * cell
			# The interior: even-odd crossings of the row.
			if (z_a <= zc) != (z_b <= zc):
				var xs := crossings[j - j0]
				xs.append(x_a + (zc - z_a) * (x_b - x_a) / (z_b - z_a))
			# The capsule: discs at both ends and the slab along the edge (one convex piece, so
			# the union of the three pieces' intervals is their hull).
			var lo := INF
			var hi := -INF
			var dz := zc - z_a
			if dz * dz <= r2:
				var h := sqrt(r2 - dz * dz)
				lo = x_a - h
				hi = x_a + h
			dz = zc - z_b
			if dz * dz <= r2:
				var h := sqrt(r2 - dz * dz)
				lo = minf(lo, x_b - h)
				hi = maxf(hi, x_b + h)
			if l2 > 0.0:
				var s_lo := -INF
				var s_hi := INF
				var w := (zc - z_a) * dzz
				# 0 <= ((x - x_a) dx + (zc - z_a) dzz) <= l2
				if dx != 0.0:
					var t0 := x_a - w / dx
					var t1 := x_a + (l2 - w) / dx
					s_lo = minf(t0, t1)
					s_hi = maxf(t0, t1)
				elif w < 0.0 or w > l2:
					s_lo = INF
				# |dx (zc - z_a) - dzz (x - x_a)| <= reach * |d|
				var cross := dx * (zc - z_a)
				if dzz != 0.0:
					var u0 := x_a + (cross - band) / dzz
					var u1 := x_a + (cross + band) / dzz
					s_lo = maxf(s_lo, minf(u0, u1))
					s_hi = minf(s_hi, maxf(u0, u1))
				elif absf(cross) > band:
					s_lo = INF
				if s_lo <= s_hi:
					lo = minf(lo, s_lo)
					hi = maxf(hi, s_hi)
			if lo <= hi:
				_push(rows[j - lo_cell], lo, hi, cell, lo_cell, hi_cell)
	for j in range(j0, j1 + 1):
		var xs := crossings[j - j0]
		if xs.size() >= 2:
			xs.sort()
			for k in range(0, xs.size() - 1, 2):
				_push(rows[j - lo_cell], xs[k], xs[k + 1], cell, lo_cell, hi_cell)


## Sets bits a..b of the row at byte `offset`.
static func _paint(bytes: PackedByteArray, offset: int, a: int, b: int) -> void:
	var ka := a >> 3
	var kb := b >> 3
	if ka == kb:
		bytes[offset + ka] |= (0xFF << (a & 7)) & (0xFF >> (7 - (b & 7)))
		return
	bytes[offset + ka] |= (0xFF << (a & 7)) & 0xFF
	for k in range(ka + 1, kb):
		bytes[offset + k] = 0xFF
	bytes[offset + kb] |= 0xFF >> (7 - (b & 7))


# --- Windows (GPU) ------------------------------------------------------------------------------


## Builds the windows from now on (MapView, only with a RenderingDevice).
func start_window() -> void:
	_make_maps()
	_window_on = true
	for level in 2:
		var size := window_size(level)
		_window_images[level] = Image.create(size.x, size.y, false, Image.FORMAT_R8)
		_window_data[level] = _window_images[level].get_data()
		_zeros[level] = PackedByteArray()
		_zeros[level].resize(tile_bytes(level))
		_window_first[level] = Vector2i(1 << 20, 0)
		_stale[level] = true


func window_on() -> bool:
	return _window_on


## Turns the windows off (the layers read nothing blocked) and joins the workers.
func stop() -> void:
	wait()
	if active == self:
		active = null
	if _window_on:
		_window_on = false
		register_off()


## Joins the rasterising workers.
func wait() -> void:
	for task in _tasks:
		WorkerThreadPool.wait_for_task_completion(task)
	_tasks.clear()


## Recentres the windows on `camera` (world XZ), starts workers for their missing tiles and
## recomposes / uploads a window that moved or got a tile, one window a frame (the levels take
## turns; the other keeps its stale flag for the next frame). Main thread, once a frame.
func update(camera: Vector2) -> void:
	if not _window_on:
		return
	var started := Time.get_ticks_usec()
	var corner := ((camera / units_per_m) / TILE_M).round()
	for level in 2:
		var half := WINDOW_TILES[level] / 2.0
		var first := Vector2i(corner - Vector2.ONE * half)
		# Its tiles are requested once, when the window moves onto them.
		if first != _window_first[level]:
			_window_first[level] = first
			_stale[level] = true
			_request(level, first)
	for k in 2:
		var level := (_next_level + k) % 2
		_lock.lock()
		var arrived := _arrived[level]
		_arrived[level] = false
		_lock.unlock()
		if _stale[level] or arrived:
			_stale[level] = false
			_compose(level)
			_next_level = 1 - level
			break
	_finish_tasks()
	last_update_usec = Time.get_ticks_usec() - started


## Starts a worker per tile of the window at `first` not rasterised or pending yet.
func _request(level: int, first: Vector2i) -> void:
	var k := WINDOW_TILES[level]
	_lock.lock()
	var missing: Array[Vector2i] = []
	for tz in k:
		for tx in k:
			var tile := first + Vector2i(tx, tz)
			if not _tiles[level].has(tile) and not _pending[level].has(tile):
				_pending[level][tile] = true
				missing.append(tile)
	_lock.unlock()
	for tile in missing:
		_tasks.append(
			WorkerThreadPool.add_task(
				LoadJobs.wrap(
					func() -> void: _store(level, tile, raster(level, tile)), "Building mask"
				),
				false,
				"Building mask"
			)
		)


func _finish_tasks() -> void:
	var running: Array[int] = []
	for task in _tasks:
		if WorkerThreadPool.is_task_completed(task):
			WorkerThreadPool.wait_for_task_completion(task)
		else:
			running.append(task)
	_tasks = running


## Concatenates the window's rasterised tiles (an empty block for the others) and its presence
## row, uploads it and publishes its rect.
func _compose(level: int) -> void:
	var k := WINDOW_TILES[level]
	var first := _window_first[level]
	# StreamPeerBuffer.put_data is one memory copy a tile (PackedByteArray.append_array costs ~10x).
	var out := StreamPeerBuffer.new()
	var presence := PackedByteArray()
	presence.resize(WIDTH)
	_lock.lock()
	var tiles := _tiles[level]
	for tz in k:
		for tx in k:
			var tile := first + Vector2i(tx, tz)
			if not tiles.has(tile):
				out.put_data(_zeros[level])
				continue
			presence[tx + tz * k] = 255
			var bits: PackedByteArray = tiles[tile]
			out.put_data(_zeros[level] if bits.is_empty() else bits)
	_lock.unlock()
	out.put_data(presence)
	var data := out.data_array
	_window_data[level] = data
	var size := window_size(level)
	var image := _window_images[level]
	image.set_data(size.x, size.y, false, Image.FORMAT_R8, data)
	_maps[level].update(image)
	var corner := Vector2(first) * TILE_M * units_per_m
	var rect := Vector4(corner.x, corner.y, 1.0 / (CELL_M[level] * units_per_m), 1.0)
	_rects[level] = rect
	_global(RECTS[level], RenderingServer.GLOBAL_VAR_TYPE_VEC4, rect)


## The window's answer at `level` for world point (x, z) (the shader's building_mask_bit): 1
## blocked, 0 free, -1 the window does not hold the tile.
func window_bit(level: int, x: float, z: float) -> int:
	var rect := _rects[level]
	if not _window_on or rect.w < 0.5:
		return -1
	var c := Vector2i(((Vector2(x, z) - Vector2(rect.x, rect.y)) * rect.z).floor())
	var k := WINDOW_TILES[level]
	var n := TILE_CELLS[level]
	var side := k * n
	if c.x < 0 or c.y < 0 or c.x >= side or c.y >= side:
		return -1
	@warning_ignore("integer_division")
	var t := c / n
	var index := t.x + t.y * k
	var data := _window_data[level]
	if data[k * k * tile_bytes(level) + index] < 128:
		return -1
	var local := c - t * n
	var at := index * tile_bytes(level) + ((local.y * n + local.x) >> 3)
	return data[at] >> (c.x & 7) & 1


## The shader's building_blocked at world point (x, z) with the current windows.
func window_blocked(x: float, z: float) -> bool:
	var near_bit := window_bit(Level.NEAR, x, z)
	if near_bit >= 0:
		return near_bit == 1
	return window_bit(Level.FAR, x, z) == 1


## Rasterised tiles per level (stats, tests).
func tile_counts() -> Vector2i:
	_lock.lock()
	var result := Vector2i(_tiles[0].size(), _tiles[1].size())
	_lock.unlock()
	return result
