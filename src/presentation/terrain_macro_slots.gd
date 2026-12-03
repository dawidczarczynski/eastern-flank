class_name TerrainMacroSlots
extends RefCounted
## The bookkeeping of the far macro texture (TASK-235, TerrainMacro): which terrain chunks hold a
## slot of the two texture arrays, which are being baked, which wait for one, and what the slots
## cost. Pure (no GPU, no nodes), so the rules are tested headless.
##
## A chunk is `live` while it is inside the macro ring (ChunkManager built it; its plan is the
## bake mesh). A live chunk gets a free slot, nearest to the camera target first; when every slot
## is taken, a nearer chunk takes the slot of the farthest baked one if that is more than the
## hysteresis farther (the camera moved across the map). A chunk is drawn from its slot only once
## its bake finished (`finish`); until then the terrain shader runs the full material there.

## Bytes per texel of one slot: two RGBA8 arrays (albedo + cover, normal + roughness / AO).
const BYTES_PER_TEXEL := 8
## The slot table is an R8 texture holding slot + 1 (0 = none).
const MAX_SLOTS := 254

var capacity := 0
## Vector2i chunk -> slot of every chunk with a slot (baking or baked).
var _slot: Dictionary = {}
## Vector2i chunk -> true once its bake finished.
var _baked: Dictionary = {}
## Vector2i chunk -> its plan, while it is in the ring.
var _live: Dictionary = {}
var _free: Array[int] = []


func _init(slot_count: int) -> void:
	capacity = clampi(slot_count, 0, MAX_SLOTS)
	for slot in range(capacity - 1, -1, -1):
		_free.append(slot)


## Texels of a chunk side (`inner`) and of a slot side (`size`: the chunk and `border` texels
## around it) for a chunk of `chunk_m` metres at about `texel_m` metres per texel.
static func slot_texels(chunk_m: float, texel_m: float, border: int) -> Vector2i:
	var inner := maxi(roundi(chunk_m / maxf(texel_m, 1e-3)), 1)
	return Vector2i(inner, inner + 2 * border)


## Mip levels of a `size` x `size` texture down to 1 x 1.
static func mip_count(size: int) -> int:
	var count := 1
	while size > 1:
		size = maxi(size / 2, 1)
		count += 1
	return count


## VRAM of one slot of `size` texels a side: both arrays with their mipmaps.
static func slot_bytes(size: int) -> int:
	var total := 0
	var side := size
	for _level in mip_count(size):
		total += side * side
		side = maxi(side / 2, 1)
	return total * BYTES_PER_TEXEL


## Slots that fit `budget_bytes` after `reserved_bytes` (the bake viewports), at most MAX_SLOTS.
static func capacity_for(budget_bytes: float, size: int, reserved_bytes: float) -> int:
	var room := budget_bytes - reserved_bytes
	if room <= 0.0:
		return 0
	return mini(floori(room / slot_bytes(size)), MAX_SLOTS)


## A chunk came into the macro ring with its bake `plan`.
func add(chunk: Vector2i, plan: Variant) -> void:
	_live[chunk] = plan


## A chunk left the ring: its slot is free again. True when it was drawn from a slot (the slot
## table changes).
func remove(chunk: Vector2i) -> bool:
	_live.erase(chunk)
	return _release(chunk)


func _release(chunk: Vector2i) -> bool:
	var was_baked := _baked.has(chunk)
	if _slot.has(chunk):
		_free.append(_slot[chunk])
		_slot.erase(chunk)
	_baked.erase(chunk)
	return was_baked


## `chunk` gives up its slot but stays live: it is baked again (TERRAIN_MACRO_REBAKE, the cost of
## one bake in play). True when it was drawn from the slot.
func forget(chunk: Vector2i) -> bool:
	return _release(chunk)


func is_live(chunk: Vector2i) -> bool:
	return _live.has(chunk)


func plan_of(chunk: Vector2i) -> Variant:
	return _live.get(chunk)


## The next bakes, at most `count`: [{"chunk", "slot", "evicted": Vector2i or null}], nearest
## first by `distance` (Callable(chunk: Vector2i) -> float). A chunk taken from a slot
## (`evicted`) stays live and waits for a slot again.
func next(distance: Callable, count: int, hysteresis: float) -> Array[Dictionary]:
	var jobs: Array[Dictionary] = []
	if count <= 0 or capacity == 0:
		return jobs
	var waiting: Array = []
	for chunk: Vector2i in _live:
		if not _slot.has(chunk):
			waiting.append([float(distance.call(chunk)), chunk])
	if waiting.is_empty():
		return jobs
	waiting.sort_custom(_nearer)
	for entry: Array in waiting:
		if jobs.size() >= count:
			break
		var chunk: Vector2i = entry[1]
		var evicted: Variant = null
		if _free.is_empty():
			var farthest: Variant = _farthest_baked(distance)
			if farthest == null:
				break
			if float(distance.call(farthest)) <= float(entry[0]) + hysteresis:
				break
			evicted = farthest
			_release(farthest)
		var slot: int = _free.pop_back()
		_slot[chunk] = slot
		jobs.append({"chunk": chunk, "slot": slot, "evicted": evicted})
	return jobs


static func _nearer(a: Array, b: Array) -> bool:
	if a[0] != b[0]:
		return a[0] < b[0]
	var ca: Vector2i = a[1]
	var cb: Vector2i = b[1]
	return ca.y < cb.y or (ca.y == cb.y and ca.x < cb.x)


func _farthest_baked(distance: Callable) -> Variant:
	var best: Variant = null
	var best_distance := -1.0
	for chunk: Vector2i in _baked:
		var d := float(distance.call(chunk))
		if d > best_distance:
			best_distance = d
			best = chunk
	return best


## The bake of `chunk` into `slot` finished: drawn from the slot from now on. False when the
## chunk lost that slot meanwhile (left the ring or was evicted): the result is dropped.
func finish(chunk: Vector2i, slot: int) -> bool:
	if _slot.get(chunk, -1) != slot or _baked.has(chunk):
		return false
	_baked[chunk] = true
	return true


## Whether `chunk` still owns `slot` (its bake is wanted).
func owns(chunk: Vector2i, slot: int) -> bool:
	return _slot.get(chunk, -1) == slot


## The slot `chunk` is drawn from (-1: none yet, the full material).
func slot_of(chunk: Vector2i) -> int:
	return _slot[chunk] if _baked.has(chunk) else -1


func baked_count() -> int:
	return _baked.size()


## Live chunks not drawn from a slot yet (baking or waiting).
func pending_count() -> int:
	return _live.size() - _baked.size()


## VRAM of the slots in use (baked or baking) for slots of `size` texels.
func used_bytes(size: int) -> int:
	return _slot.size() * slot_bytes(size)


## The slot table of a `counts` chunk grid: per chunk (row-major) its slot + 1, 0 when it is not
## drawn from a slot.
func table(counts: Vector2i) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(counts.x * counts.y)
	for chunk: Vector2i in _baked:
		if chunk.x >= 0 and chunk.y >= 0 and chunk.x < counts.x and chunk.y < counts.y:
			bytes[chunk.y * counts.x + chunk.x] = _slot[chunk] + 1
	return bytes
