class_name TerrainMacroSlots
extends RefCounted
## The bookkeeping of the far macro texture (TASK-235, TerrainMacro): which terrain chunks hold a
## slot of the texture arrays, which are being baked, which wait for one, and what the slots
## cost. Pure (no GPU, no nodes), so the rules are tested headless.
##
## Texel tiers (TASK-242): the slots come in tiers, nearest first (tier 0: the finest texels, e.g.
## 2 m; the last tier: coarser, e.g. 4 m), each tier its own pair of arrays. Slot numbers are
## global (tier 0's slots first), so the R8 slot table holds one number per chunk.
##
## A chunk is `live` while it is inside the macro ring (ChunkManager built it; its plan is the
## bake mesh). Live chunks get slots nearest to the camera target first, the nearest tier first:
## a chunk takes a free slot of the nearest tier it is not in yet, or, when that tier is full, the
## slot of the farthest chunk baked in it if that one is more than the hysteresis farther (the
## camera moved across the map; the evicted chunk waits for a slot again). A chunk moving to a
## nearer tier keeps drawing from its old slot until its new bake finished; then the old slot is
## free. A chunk is drawn from a slot only once a bake into it finished (`finish`); until then the
## terrain shader runs the full material there.

## Bytes per texel of one slot: two RGBA8 arrays (albedo + cover, normal + roughness / AO).
const BYTES_PER_TEXEL := 8
## The slot table is an R8 texture holding slot + 1 (0 = none).
const MAX_SLOTS := 254

## Slots of all tiers together.
var capacity := 0
## Slots per tier, nearest tier first.
var tier_capacity: Array[int] = []
## The global number of each tier's first slot.
var _tier_first: Array[int] = []
## Vector2i chunk -> slot of every chunk with a current slot (baked or baking).
var _slot: Dictionary = {}
## Vector2i chunk -> true once the bake into its current slot finished.
var _baked: Dictionary = {}
## Vector2i chunk -> the slot it is still drawn from while it bakes into a nearer tier.
var _old: Dictionary = {}
## Vector2i chunk -> its plan, while it is in the ring.
var _live: Dictionary = {}
## Per tier its free global slot numbers (popped from the back: lowest first).
var _free: Array = []


## `capacities`: the slot count of one tier (int) or of each tier, nearest first (Array[int]);
## at most MAX_SLOTS together.
func _init(capacities: Variant) -> void:
	var counts: Array = capacities if capacities is Array else [capacities]
	var first := 0
	for count: int in counts:
		var n := clampi(count, 0, MAX_SLOTS - first)
		tier_capacity.append(n)
		_tier_first.append(first)
		var free: Array[int] = []
		for slot in range(first + n - 1, first - 1, -1):
			free.append(slot)
		_free.append(free)
		first += n
	capacity = first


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


## Slots per tier (nearest first) for slots of `sizes` texels a side: every tier but the last
## wants `near_slots[t]` slots, the last tier the rest of the map's `chunks`. When that does not
## fit `budget_bytes` after `reserved_bytes`, the nearest tier gives up slots first, each one
## handed to the last (coarsest) tier; only when no nearer tier has a slot left does the last tier
## shrink. Never more than the budget, at most MAX_SLOTS together.
static func tier_capacities(
	budget_bytes: float,
	sizes: Array[int],
	near_slots: Array[int],
	chunks: int,
	reserved_bytes: float
) -> Array[int]:
	var caps: Array[int] = []
	var left := mini(chunks, MAX_SLOTS)
	for t in sizes.size() - 1:
		var wanted: int = near_slots[t] if t < near_slots.size() else 0
		var n := clampi(wanted, 0, left)
		caps.append(n)
		left -= n
	caps.append(left)
	var room := budget_bytes - reserved_bytes
	while tiers_bytes(sizes, caps) > room:
		var moved := false
		for t in sizes.size() - 1:
			if caps[t] > 0:
				caps[t] -= 1
				if slot_bytes(sizes[-1]) < slot_bytes(sizes[t]):
					caps[-1] += 1
				moved = true
				break
		if not moved:
			if caps[-1] == 0:
				break
			caps[-1] -= 1
	return caps


## VRAM of `caps[t]` slots of `sizes[t]` texels per tier.
static func tiers_bytes(sizes: Array[int], caps: Array[int]) -> int:
	var total := 0
	for t in sizes.size():
		total += slot_bytes(sizes[t]) * caps[t]
	return total


## The tier of global slot `slot` (-1 for none).
func tier_of(slot: int) -> int:
	if slot < 0:
		return -1
	for t in range(_tier_first.size() - 1, -1, -1):
		if slot >= _tier_first[t]:
			return t
	return -1


## The layer of global slot `slot` in its tier's arrays.
func layer_of(slot: int) -> int:
	return slot - _tier_first[tier_of(slot)]


## A chunk came into the macro ring with its bake `plan`.
func add(chunk: Vector2i, plan: Variant) -> void:
	_live[chunk] = plan


## A chunk left the ring: its slots are free again. True when it was drawn from a slot (the slot
## table changes).
func remove(chunk: Vector2i) -> bool:
	_live.erase(chunk)
	return _release(chunk)


func _release(chunk: Vector2i) -> bool:
	var was_drawn := slot_of(chunk) >= 0
	if _slot.has(chunk):
		_give_back(_slot[chunk])
		_slot.erase(chunk)
	if _old.has(chunk):
		_give_back(_old[chunk])
		_old.erase(chunk)
	_baked.erase(chunk)
	return was_drawn


func _give_back(slot: int) -> void:
	(_free[tier_of(slot)] as Array).append(slot)


## `chunk` gives up its slots but stays live: it is baked again (TERRAIN_MACRO_REBAKE, the cost
## of one bake in play). True when it was drawn from a slot.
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
		# Not while a bake into its current slot runs; a baked chunk may move to a nearer tier.
		var tier := _tier_count()
		if _slot.has(chunk):
			if not _baked.has(chunk):
				continue
			tier = tier_of(_slot[chunk])
		if tier > 0:
			waiting.append([float(distance.call(chunk)), chunk, tier])
	if waiting.is_empty():
		return jobs
	waiting.sort_custom(_nearer)
	# A tier a nearer chunk could not get is out of reach of every farther one too.
	var blocked: Array[bool] = []
	blocked.resize(_tier_count())
	for entry: Array in waiting:
		if jobs.size() >= count:
			break
		var chunk: Vector2i = entry[1]
		var d: float = entry[0]
		for t in int(entry[2]):
			if blocked[t] or tier_capacity[t] == 0:
				continue
			var evicted: Variant = null
			if (_free[t] as Array).is_empty():
				var farthest: Variant = _farthest_baked(distance, t)
				if farthest == null or float(distance.call(farthest)) <= d + hysteresis:
					blocked[t] = true
					continue
				evicted = farthest
				_release(farthest)
			var slot: int = (_free[t] as Array).pop_back()
			if _slot.has(chunk):
				# Drawn from the farther slot until the new bake finished.
				_old[chunk] = _slot[chunk]
				_baked.erase(chunk)
			_slot[chunk] = slot
			jobs.append({"chunk": chunk, "slot": slot, "evicted": evicted})
			break
	return jobs


func _tier_count() -> int:
	return tier_capacity.size()


static func _nearer(a: Array, b: Array) -> bool:
	if a[0] != b[0]:
		return a[0] < b[0]
	var ca: Vector2i = a[1]
	var cb: Vector2i = b[1]
	return ca.y < cb.y or (ca.y == cb.y and ca.x < cb.x)


## The farthest chunk whose finished bake is in tier `tier`.
func _farthest_baked(distance: Callable, tier: int) -> Variant:
	var best: Variant = null
	var best_distance := -1.0
	for chunk: Vector2i in _baked:
		if tier_of(_slot[chunk]) != tier:
			continue
		var d := float(distance.call(chunk))
		if d > best_distance:
			best_distance = d
			best = chunk
	return best


## The bake of `chunk` into `slot` finished: drawn from the slot from now on, its old slot (a
## farther tier) is free. False when the chunk lost that slot meanwhile (left the ring or was
## evicted): the result is dropped.
func finish(chunk: Vector2i, slot: int) -> bool:
	if _slot.get(chunk, -1) != slot or _baked.has(chunk):
		return false
	_baked[chunk] = true
	if _old.has(chunk):
		_give_back(_old[chunk])
		_old.erase(chunk)
	return true


## Whether `chunk` still owns `slot` (its bake is wanted).
func owns(chunk: Vector2i, slot: int) -> bool:
	return _slot.get(chunk, -1) == slot


## The slot `chunk` is drawn from (-1: none yet, the full material).
func slot_of(chunk: Vector2i) -> int:
	if _baked.has(chunk):
		return _slot[chunk]
	return _old.get(chunk, -1)


## Chunks drawn from a slot.
func baked_count() -> int:
	return _baked.size() + _old.size()


## Live chunks not drawn from a slot yet (baking or waiting).
func pending_count() -> int:
	return _live.size() - baked_count()


## Chunks drawn from a slot of tier `tier`.
func drawn_in_tier(tier: int) -> int:
	var n := 0
	for chunk: Vector2i in _live:
		if tier_of(slot_of(chunk)) == tier:
			n += 1
	return n


## VRAM of the slots in use (baked, baking or still drawn) for slots of `sizes[t]` texels per tier
## (an int: one size for every tier).
func used_bytes(sizes: Variant) -> int:
	var total := 0
	for slot: int in _slot.values() + _old.values():
		var size: int = sizes[tier_of(slot)] if sizes is Array else sizes
		total += slot_bytes(size)
	return total


## The slot table of a `counts` chunk grid: per chunk (row-major) its slot + 1, 0 when it is not
## drawn from a slot.
func table(counts: Vector2i) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(counts.x * counts.y)
	for chunk: Vector2i in _live:
		var slot := slot_of(chunk)
		if slot < 0:
			continue
		if chunk.x >= 0 and chunk.y >= 0 and chunk.x < counts.x and chunk.y < counts.y:
			bytes[chunk.y * counts.x + chunk.x] = slot + 1
	return bytes
