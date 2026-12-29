class_name ReachField
extends RefCounted
## The reach of a unit (NavArea) as the ground shader draws it (TASK-211,
## assets/shaders/reach_area.gdshader): a mask of the reached navigation cells, smoothed with a
## quadratic B-spline over 3 x 3 cells and cut at one half. A straight edge stays on the cell edge,
## corners are rounded (convex ones inwards, so no ground beyond about a quarter cell is claimed)
## and holes of one cell stay open. `coverage` is the GDScript reference of the shader. Pure.

## The value of the mask's edge.
const EDGE := 0.5


## The mask the shader reads: 0 on a reached cell of `area.rect`, 1 elsewhere, with mipmaps for the
## view from afar. The engine converts it (a cost read as a float is next to 0, NavArea.UNREACHED
## reads 2): no per-cell work in GDScript.
static func image(area: NavArea) -> Image:
	var size := area.rect.size
	var mask := Image.create_from_data(
		size.x, size.y, false, Image.FORMAT_RF, area.dist.to_byte_array()
	)
	mask.convert(Image.FORMAT_R8)
	mask.generate_mipmaps()
	return mask


## Metre position of the north-west corner of the first cell of `area.rect`.
static func origin_m(area: NavArea) -> Vector2:
	return area.origin_m + Vector2(area.rect.position) * area.cell_size_m


## Metre rectangle holding everything drawn (the outline's extent and one cell round it); no size
## when nothing is reached.
static func bounds_m(area: NavArea) -> Rect2:
	if area.boundary.is_empty():
		return Rect2()
	var out := Rect2(area.boundary[0][0], Vector2.ZERO)
	for loop in area.boundary:
		for p in loop:
			out = out.expand(p)
	return out.grow(area.cell_size_m)


## Smoothed share 0..1 of reached ground at metre point `p`; the drawn area is `>= EDGE`.
static func coverage(area: NavArea, p: Vector2) -> float:
	var u := (p - origin_m(area)) / area.cell_size_m - Vector2(0.5, 0.5)
	var cell := Vector2i(roundi(u.x), roundi(u.y))
	var f := u - Vector2(cell)
	var wx := _weights(f.x)
	var wy := _weights(f.y)
	var sum := 0.0
	for j in 3:
		for i in 3:
			if _reached(area, cell + Vector2i(i - 1, j - 1)):
				sum += wx[i] * wy[j]
	return sum


static func _weights(f: float) -> Vector3:
	return Vector3(0.5 * (0.5 - f) * (0.5 - f), 0.75 - f * f, 0.5 * (0.5 + f) * (0.5 + f))


## Whether cell `c` of `area.rect` was reached.
static func _reached(area: NavArea, c: Vector2i) -> bool:
	if c.x < 0 or c.y < 0 or c.x >= area.rect.size.x or c.y >= area.rect.size.y:
		return false
	return area.dist[c.y * area.rect.size.x + c.x] != NavArea.UNREACHED
