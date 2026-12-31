class_name WeaponBlueprint
extends RefCounted
## Side drawing of a strike weapon (TASK-146) in the HUD v4 look (docs/design/hud_v4/common.js,
## `msl`): body, wings and fins as glassy outlines, true to scale along the weapon, and its real
## length, diameter and wingspan. Pure drawing helper: no nodes.
##
## Dimensions in metres (length, body diameter, wingspan; span 0 = no wings). Sources: manufacturer
## and public references. [ASSUMPTION] = approximate, to be confirmed: Kinzhal (Iskander-derived
## airframe), Kh-101 span, JASSM-ER span (some sources 2.7), PrSM, Homar-K rocket, Warmate.

enum Kind { BALLISTIC, CRUISE, DELTA, TUBE, ROCKET }

const TABLE := {
	&"iskander_m": {"kind": Kind.BALLISTIC, "length": 7.2, "diameter": 0.92, "span": 0.0},
	# [ASSUMPTION]
	&"kinzhal": {"kind": Kind.BALLISTIC, "length": 8.0, "diameter": 1.0, "span": 0.0},
	&"kalibr": {"kind": Kind.CRUISE, "length": 6.2, "diameter": 0.53, "span": 3.3},
	# [ASSUMPTION span]
	&"kh101": {"kind": Kind.CRUISE, "length": 7.45, "diameter": 0.74, "span": 3.0},
	&"geran_2": {"kind": Kind.DELTA, "length": 3.5, "diameter": 0.5, "span": 2.5},
	# [ASSUMPTION]
	&"jassm_er": {"kind": Kind.CRUISE, "length": 4.27, "diameter": 0.55, "span": 2.4},
	&"atacms": {"kind": Kind.BALLISTIC, "length": 3.96, "diameter": 0.61, "span": 0.0},
	# [ASSUMPTION]
	&"prsm": {"kind": Kind.BALLISTIC, "length": 4.0, "diameter": 0.43, "span": 0.0},
	# [ASSUMPTION]
	&"homar_k": {"kind": Kind.ROCKET, "length": 4.0, "diameter": 0.24, "span": 0.0},
	# [ASSUMPTION]
	&"warmate": {"kind": Kind.TUBE, "length": 1.1, "diameter": 0.09, "span": 1.6},
	&"storm_shadow": {"kind": Kind.CRUISE, "length": 5.1, "diameter": 0.48, "span": 3.0},
	&"tomahawk": {"kind": Kind.CRUISE, "length": 5.56, "diameter": 0.52, "span": 2.67},
}

const DETAIL_ALPHA := 0.6
const MIN_BODY := 2.0  # px
const MAX_TALL := 0.66  # of the length: wings of a small weapon are pressed together too


static func has_blueprint(id: StringName) -> bool:
	return TABLE.has(id)


## {length_m, diameter_m, span_m}; empty for an unknown id.
static func dimensions(id: StringName) -> Dictionary:
	if not TABLE.has(id):
		return {}
	var row: Dictionary = TABLE[id]
	return {
		"length_m": row["length"],
		"diameter_m": row["diameter"],
		"span_m": row["span"],
	}


## ["7.2 m", "Ø 0.92 m"] (+ "span 3.3 m" for a winged weapon); empty for an unknown id.
static func labels(id: StringName) -> Array[String]:
	var result: Array[String] = []
	if not TABLE.has(id):
		return result
	var dims := dimensions(id)
	result.append("%s m" % _num(dims["length_m"]))
	result.append("Ø %s m" % _num(dims["diameter_m"]))
	if (dims["span_m"] as float) > 0.0:
		result.append(String(TranslationServer.translate("span %s m")) % _num(dims["span_m"]))
	return result


static func _num(value: float) -> String:
	var text := "%.2f" % value
	while text.ends_with("0"):
		text = text.left(-1)
	return text.trim_suffix(".")


## Size in design px of the side drawing of `means_id`: `px` per metre along the weapon; wings and
## fins are pressed together until the drawing fits `room`. ZERO for an unknown id.
static func side_size(means_id: StringName, px: float, room: float) -> Vector2:
	if not TABLE.has(means_id):
		return Vector2.ZERO
	var row: Dictionary = TABLE[means_id]
	var body := _body_half(row, px)
	var length := float(row["length"]) * px
	var most := maxf(minf(room, length * MAX_TALL), body * 2.0)
	return Vector2(length, minf(_half(row) * px * 2.0 + body, most))


## The weapon from the side, nose to the right, its lowest point at `foot` (left end). `k` = HUD
## size factor; `px`, `room` as in `side_size`. Glassy blue for NATO, red for Russia.
static func draw_side(
	canvas: CanvasItem,
	means_id: StringName,
	foot: Vector2,
	px: float,
	room: float,
	k: float,
	nato: bool
) -> void:
	if not TABLE.has(means_id):
		return
	var row: Dictionary = TABLE[means_id]
	var radius: float = row["diameter"] * 0.5
	var half := side_size(means_id, px, room).y * 0.5
	var body := _body_half(row, px)
	var reach := maxf(_half(row) - radius, 0.001)
	var outer := maxf(half - body, 0.0) / reach
	var middle := foot - Vector2(0.0, half * k)
	var place := func(points: PackedVector2Array) -> PackedVector2Array:
		var result := PackedVector2Array()
		for p in points:
			var y := minf(absf(p.y), radius) / radius * body + maxf(absf(p.y) - radius, 0.0) * outer
			result.append(middle + Vector2(p.x * px, y * signf(p.y)) * k)
		return result
	var line := HudColors.ICE if nato else HudColors.RUSSIA_TEXT
	var side := HudColors.side(nato)
	var shapes := _shapes(row["kind"], row["length"], row["diameter"], row["span"])
	var solids: Array = shapes["solid"]
	for i in range(solids.size() - 1, -1, -1):  # the body over the wings
		var points: PackedVector2Array = place.call(solids[i])
		canvas.draw_colored_polygon(
			points, Color(side.darkened(0.72), 0.95) if i == 0 else Color(side, 0.3)
		)
		points.append(points[0])
		canvas.draw_polyline(points, line, HudPaint.stroke(1.0 if i == 0 else 0.9), true)
	for detail: PackedVector2Array in shapes["detail"]:
		canvas.draw_polyline(
			place.call(detail), Color(line, DETAIL_ALPHA), HudPaint.stroke(0.7), true
		)


## Half of the widest part, metres.
static func _half(row: Dictionary) -> float:
	var diameter: float = row["diameter"]
	return maxf(maxf(row["span"], diameter) * 0.5, _fin_half(row["kind"], diameter))


## Half of the body in px, never thinner than MIN_BODY.
static func _body_half(row: Dictionary, px: float) -> float:
	return maxf(float(row["diameter"]) * 0.5 * px, MIN_BODY)


static func _fin_half(kind: int, diameter: float) -> float:
	match kind:
		Kind.BALLISTIC:
			return diameter * 1.0
		Kind.CRUISE:
			return diameter * 1.1
		Kind.ROCKET:
			return diameter * 1.1
		_:
			return 0.0


## Silhouette parts in metres, nose to the right, centred on y = 0, y down:
## {"solid": [polygons], "detail": [polylines]}.
static func _shapes(kind: int, length: float, diameter: float, span: float) -> Dictionary:
	var r := diameter / 2.0
	var solid: Array[PackedVector2Array] = []
	var detail: Array[PackedVector2Array] = []
	match kind:
		Kind.BALLISTIC:
			var shoulder := length * 0.72
			solid.append(_body(length, r, shoulder))
			solid.append_array(_pair([[0.0, -r], [-r * 0.5, -r * 2.0], [length * 0.13, -r]]))
			detail.append(PackedVector2Array([Vector2(shoulder, -r), Vector2(shoulder, r)]))
			detail.append(
				PackedVector2Array([Vector2(length * 0.08, -r), Vector2(length * 0.08, r)])
			)
		Kind.CRUISE:
			solid.append(_body(length, r, length * 0.82))
			var wing_x := length * 0.4
			var half_span := span / 2.0
			(
				solid
				. append_array(
					_pair(
						[
							[wing_x - length * 0.1, -r],
							[wing_x + length * 0.04, -half_span],
							[wing_x + length * 0.1, -half_span],
							[wing_x + length * 0.1, -r],
						]
					)
				)
			)
			(
				solid
				. append_array(
					_pair(
						[
							[0.0, -r],
							[0.0, -r * 2.2],
							[length * 0.1, -r * 2.2],
							[length * 0.17, -r],
						]
					)
				)
			)
			(
				detail
				. append(
					PackedVector2Array(
						[
							Vector2(length * 0.5, r),
							Vector2(length * 0.57, r * 1.45),
							Vector2(length * 0.66, r),
						]
					)
				)
			)
		Kind.DELTA:
			solid.append(_body(length, r, length * 0.8))
			(
				solid
				. append_array(
					_pair(
						[
							[length * 0.06, -r * 0.4],
							[length * 0.66, -r * 0.4],
							[length * 0.06, -span / 2.0],
						]
					)
				)
			)
			solid.append_array(
				_pair([[0.0, -r * 0.4], [-length * 0.07, -r * 1.0], [length * 0.1, -r * 0.4]])
			)
			detail.append(PackedVector2Array([Vector2(0.0, 0.0), Vector2(-length * 0.1, 0.0)]))
		Kind.TUBE:
			solid.append(_body(length, r, length * 0.85))
			var wing_x := length * 0.4
			solid.append_array(
				_pair(
					[
						[wing_x, -r],
						[wing_x, -span / 2.0],
						[wing_x + length * 0.12, -span / 2.0],
						[wing_x + length * 0.12, -r]
					]
				)
			)
			solid.append_array(
				_pair([[0.0, -r], [0.0, -r * 3.0], [length * 0.1, -r * 3.0], [length * 0.1, -r]])
			)
			detail.append(PackedVector2Array([Vector2(length * 0.2, -r), Vector2(length * 0.2, r)]))
		Kind.ROCKET:
			solid.append(_body(length, r, length * 0.9))
			solid.append_array(_pair([[0.0, -r], [-length * 0.04, -r * 2.2], [length * 0.11, -r]]))
			detail.append(
				PackedVector2Array([Vector2(length * 0.65, -r), Vector2(length * 0.65, r)])
			)
	return {"solid": solid, "detail": detail}


## Cylinder from the tail (x = 0) to `shoulder`, then a curved nose to x = `length`.
static func _body(length: float, r: float, shoulder: float) -> PackedVector2Array:
	var upper: Array[Vector2] = [Vector2(0.0, -r), Vector2(shoulder, -r)]
	var steps := 6
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var x := shoulder + (length - shoulder) * t
		var y := -r * sqrt(maxf(0.0, 1.0 - t * t))
		upper.append(Vector2(x, y))
	var poly := PackedVector2Array(upper)
	for i in range(upper.size() - 2, -1, -1):
		poly.append(Vector2(upper[i].x, -upper[i].y))
	return poly


## The upper half-points [[x, y], ...] (y <= 0) as one polygon, plus its mirror image below.
static func _pair(points: Array) -> Array[PackedVector2Array]:
	var upper := PackedVector2Array()
	var lower := PackedVector2Array()
	for p: Array in points:
		upper.append(Vector2(p[0], p[1]))
		lower.append(Vector2(p[0], -p[1]))
	return [upper, lower]
