class_name StaffMapInstallationMarker
extends Control
## One installation of the staff map (TASK-097a, TASK-346j; look: docs/design/hud_v4/
## installation_markers.html): own a circle, enemy six-sided, in the side's colour with the class
## drawing (airfield, depot, command post, air defence) and 4 dots for how much still works. A
## destroyed one is grey with a cross and no dots; suppressed air defence (TASK-098b) grey with an
## amber slash and the rounds left. Fixed screen size, the control's origin is the marker's middle.
## Ignores the mouse - picking is a 2D hit test in StaffMapInstallations.

const STUDS := 4
const RADIUS := 10.5
const ENEMY := [
	Vector2(0, -12),
	Vector2(10.5, -6),
	Vector2(10.5, 6),
	Vector2(0, 12),
	Vector2(-10.5, 6),
	Vector2(-10.5, -6),
]
const DOTS_Y := 17.0
const DOT_STEP := 5.0
const DOT_RADIUS := 1.9
const DESTROYED_FILL := Color(20 / 255.0, 34 / 255.0, 50 / 255.0, 0.8)

var installation_id: StringName
var class_id: StringName
var owner_id := 0
var integrity := Installation.MAX_INTEGRITY
var destroyed := false
## Rounds the site stays silenced (air defence only, 0 = active).
var suppressed_rounds := 0
var hovered := false:
	set(value):
		if hovered != value:
			hovered = value
			queue_redraw()

## The viewer's own (a circle) or the enemy's (six-sided).
var own := true:
	set(value):
		if own != value:
			own = value
			queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(installation: Installation) -> void:
	installation_id = installation.id
	name = String(installation.id)
	class_id = installation.class_id
	owner_id = installation.owner
	set_integrity(installation.integrity)
	set_suppressed(installation.suppressed_rounds)


func set_suppressed(rounds: int) -> void:
	var value := maxi(rounds, 0) if class_id == &"air_defence" else 0
	if value != suppressed_rounds:
		suppressed_rounds = value
		queue_redraw()


## True while the marker shows the suppressed state (never for a destroyed site).
func is_suppressed() -> bool:
	return suppressed_rounds > 0 and not destroyed


func set_integrity(value: int) -> void:
	integrity = value
	destroyed = value <= 0
	queue_redraw()


## Fraction of the bar that is lit, 0..1.
func bar_fraction() -> float:
	return clampf(float(integrity) / float(Installation.MAX_INTEGRITY), 0.0, 1.0)


## True when `local` (relative to the marker's middle) is on the marker.
func hits(local: Vector2) -> bool:
	return body_rect().has_point(local)


func body_rect() -> Rect2:
	return StaffMapSymbolSpread.badge_rect(Vector2.ZERO, HudSize.factor())


## Number of lit dots.
func lit_studs() -> int:
	return 0 if destroyed else ceili(bar_fraction() * STUDS)


func _draw() -> void:
	if installation_id == &"":
		return
	var k := HudSize.factor()
	var nato := owner_id == 0
	var side := HudColors.side(nato)
	var quiet := destroyed or is_suppressed()
	var line := HudColors.SOFT if quiet else side
	var fill := HudColors.NATO_FILL if nato else HudColors.RUSSIA_FILL
	var glyph_ink := line
	if destroyed:
		fill = DESTROYED_FILL
	elif hovered:
		fill = side
		glyph_ink = HudColors.INK if nato else HudColors.RUSSIA_INK
	_draw_frame(fill, line, k)
	for part: PackedVector2Array in _glyph():
		var points := PackedVector2Array()
		for point in part:
			points.append(point * k)
		draw_polyline(points, glyph_ink, HudPaint.stroke(1.4), true)
	if destroyed:
		var reach := Vector2(8, 8) * k
		draw_line(-reach, reach, HudColors.SOFT, HudPaint.stroke(1.8), true)
		draw_line(
			Vector2(-reach.x, reach.y),
			Vector2(reach.x, -reach.y),
			HudColors.SOFT,
			HudPaint.stroke(1.8),
			true
		)
		return
	_draw_dots(nato, k)
	if is_suppressed():
		draw_line(
			Vector2(-9, 9) * k, Vector2(9, -9) * k, HudColors.WARN, HudPaint.stroke(2.0), true
		)
		HudPaint.text(self, Vector2(12, -7) * k, str(suppressed_rounds), 11, HudColors.WARN, true)


func _draw_frame(fill: Color, line: Color, k: float) -> void:
	if own:
		draw_circle(Vector2.ZERO, RADIUS * k, fill, true, -1.0, true)
		HudPaint.ring(self, Vector2.ZERO, RADIUS * k, line, 1.4)
		return
	var points := PackedVector2Array()
	for point: Vector2 in ENEMY:
		points.append(point * k)
	draw_colored_polygon(points, fill)
	points.append(points[0])
	draw_polyline(points, line, HudPaint.stroke(1.4), true)


## How much still works; the last dot is amber.
func _draw_dots(nato: bool, k: float) -> void:
	var lit := lit_studs()
	var colour := HudColors.ICE if nato else HudColors.RUSSIA_DOT
	if lit < 2:
		colour = HudColors.WARN
	for i in STUDS:
		var at := Vector2((i - (STUDS - 1) * 0.5) * DOT_STEP, DOTS_Y) * k
		draw_circle(
			at, DOT_RADIUS * k, colour if i < lit else HudColors.TEXT_OUTLINE, true, -1.0, true
		)
		if i >= lit:
			HudPaint.ring(self, at, DOT_RADIUS * k, colour, 0.7)


## The class drawing as lines around the middle, design pixels.
func _glyph() -> Array[PackedVector2Array]:
	var lines: Array[PackedVector2Array] = []
	match class_id:
		&"airfield":  # a plane seen from above
			lines.append(PackedVector2Array([Vector2(0, -6), Vector2(0, 6)]))
			lines.append(PackedVector2Array([Vector2(-6, 1), Vector2(0, -2), Vector2(6, 1)]))
			lines.append(PackedVector2Array([Vector2(-2.5, 6), Vector2(2.5, 6)]))
		&"depot":  # a crate with a lid
			lines.append(_box(Rect2(-5, -4.5, 10, 9)))
			lines.append(PackedVector2Array([Vector2(-5, -1.2), Vector2(5, -1.2)]))
			lines.append(PackedVector2Array([Vector2(-1.2, 1.5), Vector2(1.2, 1.5)]))
		&"c2":  # a pole with a pennant
			lines.append(PackedVector2Array([Vector2(-4, -6), Vector2(-4, 6)]))
			for y: float in [-3.0, -4.5, -1.5]:  # filled with strokes
				lines.append(PackedVector2Array([Vector2(-4, -6), Vector2(5, -3), Vector2(-4, y)]))
			lines.append(PackedVector2Array([Vector2(-4, -6), Vector2(5, -3), Vector2(-4, 0)]))
		&"air_defence":  # a dome with an arrow up
			var dome := PackedVector2Array()
			for i in 13:
				dome.append(Vector2(0, 4.5) + Vector2.from_angle(PI + PI * i / 12.0) * 5.5)
			dome.append(dome[0])
			lines.append(dome)
			lines.append(PackedVector2Array([Vector2(0, -1), Vector2(0, -5.5)]))
			lines.append(PackedVector2Array([Vector2(-2, -4), Vector2(0, -6), Vector2(2, -4)]))
	return lines


static func _box(box: Rect2) -> PackedVector2Array:
	return PackedVector2Array(
		[
			box.position,
			Vector2(box.end.x, box.position.y),
			box.end,
			Vector2(box.position.x, box.end.y),
			box.position
		]
	)
