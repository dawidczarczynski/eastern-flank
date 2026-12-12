class_name RoadFurnitureItems
extends RefCounted
## The GDScript reference of the road furniture the GPU places (TASK-218a, ADR 0042): the twin of
## assets/shaders/road_furniture.gdshader. A stretch ("slice") of one kind on one road gives item
## `k` the distance `s_first + k * step` along the road plus a hashed jitter, the point of the
## road there, and everything else (sign picture, side) from the slice. Everything is a pure
## function of (seed, road id, cell, salt) - uint32 arithmetic through VegetationHash, as the other
## GPU layers - and of the polyline, so the planner (which has to know where an item stands to test
## the ground there) and the shader agree.
##
## A slice is a Dictionary: `kind` (RoadFurnitureRules.Kind), `run` (road id), `cell0` (cell of item
## 0, item k is cell cell0 + k), `s_first` and `step` (metres), `count`, `jitter_m`, `side` (+1
## left, -1 right of the direction of travel), `offset_m` (from the centreline), `param` (a mask of
## sign ids for SIGN, half the carriageway width for ZEBRA), `lift_m`, and `verts` (the road
## polyline around it, vec4 x, z, distance, 0 in metres, ScatterPolyline.packed).

## unit() part of the jitter hash and of the sign pick.
const PART_JITTER := 0
const PART_SIGN := 1


## Salt of a kind's hash.
static func salt_of(rules: RoadFurnitureRules, kind: int) -> int:
	return rules.salt + kind


static func cell_hash(seed_value: int, run: int, cell: int, salt: int) -> int:
	return VegetationHash.cell_hash(seed_value, Vector2i(run, cell), salt)


## Distance along the road of item `k` of `slice`.
static func item_s(slice: Dictionary, k: int, seed_value: int, salt: int) -> float:
	var s: float = slice["s_first"] + k * float(slice["step"])
	var jitter: float = slice["jitter_m"]
	if jitter > 0.0:
		var h := cell_hash(seed_value, slice["run"], slice["cell0"] + k, salt)
		s += (VegetationHash.unit(h, PART_JITTER) - 0.5) * jitter
	return s


## Item `k` of `slice` on its road `line` (ScatterPolyline.packed): {"position": Vector2 (x, z of
## the item, metres), "road": Vector2 (the point of the road), "u": Vector2 (unit direction of the
## item's local +X: the direction of travel, or against it for a left side item, so the local frame
## is right-handed with +Z outward), "s": float, "blocked": bool (the item stands on a building's
## footprint mask and the shader drops it, TASK-195b)}.
static func item(
	slice: Dictionary, line: PackedVector4Array, k: int, seed_value: int, salt: int
) -> Dictionary:
	var s := item_s(slice, k, seed_value, salt)
	var at := ScatterPolyline.point_at(line, s)
	var tangent := Vector2(at.z, at.w)
	var side: int = slice["side"]
	var left := Vector2(tangent.y, -tangent.x)
	var road := Vector2(at.x, at.y)
	var position := road + left * (float(side) * float(slice["offset_m"]))
	var world := position / MapScale.metres_per_unit
	return {
		"position": position,
		"road": road,
		"u": tangent if side < 0 else -tangent,
		"s": s,
		"blocked": BuildingMask.blocks(world.x, world.y),
	}


## The sign id of item `k` of a SIGN slice: the (hash x popcount)-th set bit of its mask.
static func sign_type(slice: Dictionary, k: int, seed_value: int, salt: int) -> int:
	var mask: int = slice["param"]
	var bits := PackedInt32Array()
	for b in 16:
		if (mask >> b) & 1 == 1:
			bits.append(b)
	if bits.is_empty():
		return -1
	var h := cell_hash(seed_value, slice["run"], slice["cell0"] + k, salt)
	return bits[mini(int(VegetationHash.unit(h, PART_SIGN) * bits.size()), bits.size() - 1)]
