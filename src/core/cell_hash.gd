class_name CellHash
extends RefCounted
## The integer hash behind everything that stands on a jittered grid (TASK-291: moved here from the
## vegetation code, which delegates to it): 32-bit unsigned arithmetic only, masked after every
## multiply, so assets/shaders/forest_hash.gdshaderinc gives the same bits on the GPU. The rules
## read it to know where the drawn trees stand (TreeTrunks). Change both together
## (tests/unit/test_forest_fill.gd fixes the values).

const MIX_MULTIPLIER := 0x45D9F3B
## Offset per independent value of one hash (golden ratio).
const UNIT_MULTIPLIER := 0x9E3779B1


## The hash of grid cell `c`: seed and salt, then x, then y.
static func of(seed_value: int, c: Vector2i, salt: int) -> int:
	var h := mix((seed_value ^ salt) & 0xFFFFFFFF)
	h = mix(h ^ (c.x & 0xFFFFFFFF))
	return mix(h ^ (c.y & 0xFFFFFFFF))


## 32-bit integer finaliser (the operands stay below 2^59, no overflow).
static func mix(h: int) -> int:
	h = ((h ^ (h >> 16)) * MIX_MULTIPLIER) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * MIX_MULTIPLIER) & 0xFFFFFFFF
	return h ^ (h >> 16)


## A value in [0, 1) from the 32-bit hash `h` (`part` picks one of a few independent ones).
static func unit(h: int, part: int) -> float:
	var x := mix((h ^ ((part + 1) * UNIT_MULTIPLIER)) & 0xFFFFFFFF)
	return float(x & 0xFFFFFF) / float(0x1000000)


## The jittered point of `cell` on a grid of `spacing` from its point hash `h`: the cell centre
## moved by up to +-jitter / 2 of a cell on each axis.
static func point(h: int, cell: Vector2i, spacing: float, jitter: float) -> Vector2:
	return Vector2(
		(cell.x + 0.5 + jitter * (float(h & 0xFFFF) / 65536.0 - 0.5)) * spacing,
		(cell.y + 0.5 + jitter * (float((h >> 16) & 0xFFFF) / 65536.0 - 0.5)) * spacing
	)
