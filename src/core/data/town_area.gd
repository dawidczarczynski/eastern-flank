class_name TownArea
extends RefCounted
## One OSM area polygon of a TownGround (TASK-274a, ADR 0048): a car park, a park, a square, an
## industrial estate ...

## Stable over the whole layer (as BuildingGeometry's ids).
var id: int
## Indices into TownGroundRules.area_tags / surfaces (surface 0 = untagged).
var kind: int
var surface: int
## Metres in the frame of the TownGround: the outer ring (counter-clockwise seen from above with
## north up), then its holes.
var rings: Array[PackedVector2Array] = []


func bounds() -> Rect2:
	var box := Rect2(rings[0][0], Vector2.ZERO)
	for p in rings[0]:
		box = box.expand(p)
	return box
