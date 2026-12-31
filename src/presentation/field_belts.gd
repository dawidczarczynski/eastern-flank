class_name FieldBelts
extends RefCounted
## The green between the fields of the operational map's battles (TASK-350): a border of the fill
## fields (ParcelFill) is cut into stretches of unequal length, each with a cover of its own – old
## wide trees apart, a mixed belt, a low thicket, bushes only, or bare grass. RealParcels paints the
## whole border as a balk; TreeLines plants the trees, the shrub masks the bushes. Pure, integer
## hashes. The shares and lengths are RealParcelLook's.

enum Cover { OLD_TREES, MIXED, THICKET, BUSHES, GRASS }

const COVER_COUNT := 5
const SALT := 0x3501
## A stretch shorter than this joins the one before it (metres).
const SHORTEST_M := 20.0

## Bushes grow along these lines (metres).
var bushes: Array[PackedVector2Array] = []
## Trees stand along these, with their TreeLines.Kind.
var trees: Array[PackedVector2Array] = []
var tree_kinds := PackedInt32Array()


## Adds the border `line` (metres) with the hash key `key`: `shares` per Cover, stretches of
## `length_m` (shortest, longest).
func add(line: PackedVector2Array, key: int, shares: PackedFloat32Array, length_m: Vector2) -> void:
	for stretch: Array in split(line, key, shares, length_m):
		var part: PackedVector2Array = stretch[0]
		var cover: Cover = stretch[1]
		if cover != Cover.GRASS and cover != Cover.OLD_TREES:
			bushes.append(part)
		if cover <= Cover.THICKET:
			trees.append(part)
			tree_kinds.append(tree_kind(cover))


static func tree_kind(cover: Cover) -> TreeLines.Kind:
	match cover:
		Cover.OLD_TREES:
			return TreeLines.Kind.OLD_TREES
		Cover.MIXED:
			return TreeLines.Kind.MIXED
	return TreeLines.Kind.THICKET


## [[part of `line`, Cover], ...] in order along the line, without a gap; two neighbours never have
## the same cover while another one has a share.
static func split(
	line: PackedVector2Array, key: int, shares: PackedFloat32Array, length_m: Vector2
) -> Array:
	var result: Array = []
	if line.size() < 2:
		return result
	var along := ScatterPolyline.cumulative(line)
	var total := along[along.size() - 1]
	var from := 0.0
	var before := -1
	var n := 0
	while from < total - 1.0e-6:
		var to := from + lerpf(length_m.x, length_m.y, FieldParcels.unit_hash(key, n, 0, SALT))
		if total - to < SHORTEST_M:
			to = total
		var cover := pick(shares, FieldParcels.unit_hash(key, n, 1, SALT), before)
		result.append([TreeLines.sub_line(line, along, from, to), cover])
		before = cover
		from = to
		n += 1
	return result


## The cover of `roll` (0..1) by `shares`, never `before` (-1: any) unless nothing else has a share.
static func pick(shares: PackedFloat32Array, roll: float, before := -1) -> Cover:
	var sum := 0.0
	for k in shares.size():
		sum += shares[k] if k != before else 0.0
	if sum <= 0.0:
		return maxi(before, 0) as Cover
	var at := roll * sum
	var last := 0
	for k in shares.size():
		if k == before or shares[k] <= 0.0:
			continue
		last = k
		at -= shares[k]
		if at < 0.0:
			break
	return last as Cover
