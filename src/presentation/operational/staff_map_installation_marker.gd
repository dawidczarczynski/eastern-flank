class_name StaffMapInstallationMarker
extends Control
## One installation marker of the staff map (TASK-097a, TASK-142): the same hexagonal game tile as
## the formation counters (base R 18, docs/design/operational_map "Counter and marker tokens") with
## a chamfered square plate in the side colour carrying the engraved class glyph (airfield, depot,
## command post, air defence) and 4 integrity studs under it. A destroyed installation is a grey
## plate with an ui.alert cross and unlit studs. Fixed screen size, the control's origin is the hex
## centre. `depth` comes from StaffMapCounter.depth_for_pitch (0 = flat hexagon, no wall / shadow).
## Ignores the mouse - picking is a 2D hit test in StaffMapInstallations.

const RADIUS := 18.0
const PLATE := 18.0
const CUT := 4.0
const PLATE_Y := -2.0
const STUDS := 4
const STUD_RADIUS := 2.1
const STUD_PITCH := 6.2
const STUD_Y := 11.2
const GLYPH_WIDTH := 1.0
const HOVER_LIGHTEN := 0.15
const DESTROYED_FILL := Color("#6d7076")
const DESTROYED_INK := Color("#2a2c30")
const SHADOW_SIZE := Vector2(64, 26)
## Suppressed air defence (TASK-098b): grey plate, amber slash, badge with the rounds left.
const SUPPRESSED_GREY := 0.7
const SLASH_WIDTH := 2.0
const BADGE_RADIUS := 7.0
const BADGE_AT := Vector2(15.0, -14.0)
const BADGE_FONT := 10

## HUD v4 (TASK-346j, docs/design/hud_v4/installation_markers.html): own a circle, enemy six-sided.
const V4_RADIUS := 10.5
const V4_ENEMY := [
	Vector2(0, -12),
	Vector2(10.5, -6),
	Vector2(10.5, 6),
	Vector2(0, 12),
	Vector2(-10.5, 6),
	Vector2(-10.5, -6),
]
const V4_DOTS_Y := 17.0
const V4_DOT_STEP := 5.0
const V4_DOT_RADIUS := 1.9
const V4_DESTROYED_FILL := Color(20 / 255.0, 34 / 255.0, 50 / 255.0, 0.8)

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

var depth := 1.0:
	set(value):
		if not is_equal_approx(depth, value):
			depth = value
			queue_redraw()

## HUD v4: the viewer's own (a circle) or the enemy's (six-sided).
var own := true:
	set(value):
		if own != value:
			own = value
			queue_redraw()

var _palette: StaffMapPalette


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup(installation: Installation, palette: StaffMapPalette) -> void:
	_palette = palette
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


## True while the plate shows the suppressed state (never for a destroyed site).
func is_suppressed() -> bool:
	return suppressed_rounds > 0 and not destroyed


func set_integrity(value: int) -> void:
	integrity = value
	destroyed = value <= 0
	queue_redraw()


## Fraction of the bar that is lit, 0..1.
func bar_fraction() -> float:
	return clampf(float(integrity) / float(Installation.MAX_INTEGRITY), 0.0, 1.0)


func fill_colour() -> Color:
	var colour := DESTROYED_FILL
	if not destroyed:
		colour = StaffMapFormations.side_colour(_palette, owner_id)
		if is_suppressed():
			colour = colour.lerp(Color(0.5, 0.5, 0.5), SUPPRESSED_GREY)
	if hovered:
		colour = colour.lerp(Color.WHITE, HOVER_LIGHTEN)
	return colour


func ink_colour() -> Color:
	return DESTROYED_INK if destroyed else StaffMapFormations.side_ink(_palette, owner_id)


## True when `local` (relative to the hex centre) is on the tile or its wall.
func hits(local: Vector2) -> bool:
	if _palette != null and _palette.hud_v4:
		return body_rect().has_point(local)
	var scale_y := StaffMapCounter.squash(depth) * StaffMapCounter.TILE_SCALE
	for shift in [StaffMapCounter.WALL_DEPTH * depth, 0.0]:
		var p := Vector2(local.x / StaffMapCounter.TILE_SCALE, (local.y - shift) / scale_y)
		if StaffMapCounter.in_hex(p, RADIUS + 1.0):
			return true
	return false


## Tile and wall around the centre.
func body_rect() -> Rect2:
	if _palette != null and _palette.hud_v4:
		return StaffMapSymbolSpread.badge_rect(Vector2.ZERO, HudSize.factor())
	var k := StaffMapCounter.TILE_SCALE
	var h := RADIUS * sqrt(3.0) * 0.5 * StaffMapCounter.squash(depth) * k
	return Rect2(-RADIUS * k, -h, RADIUS * k * 2.0, h * 2.0 + StaffMapCounter.WALL_DEPTH * depth)


## Number of lit integrity studs.
func lit_studs() -> int:
	return 0 if destroyed else ceili(bar_fraction() * STUDS)


func _plate(c: Vector2) -> PackedVector2Array:
	var half := PLATE * 0.5
	return PackedVector2Array(
		[
			c + Vector2(-half + CUT, -half),
			c + Vector2(half - CUT, -half),
			c + Vector2(half, -half + CUT),
			c + Vector2(half, half - CUT),
			c + Vector2(half - CUT, half),
			c + Vector2(-half + CUT, half),
			c + Vector2(-half, half - CUT),
			c + Vector2(-half, -half + CUT),
		]
	)


func _draw() -> void:
	if _palette == null:
		return
	if _palette.hud_v4:
		_draw_v4()
		return
	StaffMapCounter.draw_shadow(self, SHADOW_SIZE, depth)
	var sy := StaffMapCounter.squash(depth)
	var k := StaffMapCounter.TILE_SCALE
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(k, k * sy))
	var side := DESTROYED_FILL if destroyed else StaffMapFormations.side_colour(_palette, owner_id)
	var base := StaffMapCounter.base_colour(_palette, side)
	StaffMapCounter.draw_base(self, _palette, RADIUS, base, depth, hovered)
	var plate_colour := fill_colour().lerp(Color(0.5, 0.5, 0.5), StaffMapCounter.PLATE_GREY)
	var rise := StaffMapCounter.PLATE_RISE * depth / (sy * k)
	if rise > 0.05:
		draw_colored_polygon(
			_plate(Vector2(0, PLATE_Y)), plate_colour.lerp(Color.BLACK, StaffMapCounter.WALL_DARKEN)
		)
	var c := Vector2(0, PLATE_Y - rise)
	var top := _plate(c)
	draw_colored_polygon(top, plate_colour)
	var edge := top.slice(6, 8)
	edge.append_array(top.slice(0, 3))
	draw_polyline(edge, Color(1, 1, 1, StaffMapCounter.EDGE_ALPHA), 0.8)
	var area := Rect2(c - Vector2.ONE * (PLATE * 0.5 - 3.0), Vector2.ONE * (PLATE - 6.0))
	_draw_glyph(area, plate_colour.lerp(Color.BLACK, StaffMapCounter.ENGRAVE_DARKEN))
	if destroyed:
		var x := area.grow(1.5)
		draw_line(x.position, x.end, _palette.ui_alert, 1.6, true)
		draw_line(
			Vector2(x.position.x, x.end.y),
			Vector2(x.end.x, x.position.y),
			_palette.ui_alert,
			1.6,
			true
		)
	if is_suppressed():
		var slash := area.grow(2.0)
		draw_line(
			Vector2(slash.position.x, slash.end.y),
			Vector2(slash.end.x, slash.position.y),
			_palette.ui_amber,
			SLASH_WIDTH,
			true
		)
	_draw_studs(base)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_suppressed():
		_draw_badge()


## The rounds left as a small number in a round badge, top right of the tile.
func _draw_badge() -> void:
	var at := BADGE_AT * StaffMapCounter.TILE_SCALE
	draw_circle(at, BADGE_RADIUS + 1.0, _palette.ui_amber)
	draw_circle(at, BADGE_RADIUS, _palette.map_void)
	var font := HudTheme.mono(700, 0)
	var text := str(suppressed_rounds)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT).x
	draw_string(
		font,
		at + Vector2(-width * 0.5, 3.5),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		BADGE_FONT,
		_palette.ui_amber
	)


func _draw_studs(base: Color) -> void:
	var colour := (
		_palette.ui_alert
		if bar_fraction() < 0.5
		else StaffMapFormations.side_colour(_palette, owner_id)
	)
	var recess := base.lerp(Color.BLACK, 0.55)
	for i in STUDS:
		var at := Vector2((i - (STUDS - 1) * 0.5) * STUD_PITCH, STUD_Y)
		draw_circle(at, STUD_RADIUS + 0.4, base.lerp(Color.BLACK, 0.3))
		draw_circle(at, STUD_RADIUS, colour if i < lit_studs() else recess)


func _draw_glyph(a: Rect2, ink: Color) -> void:
	var c := a.get_center()
	match class_id:
		&"airfield":  # a plane seen from above
			draw_line(Vector2(c.x, a.position.y), Vector2(c.x, a.end.y), ink, GLYPH_WIDTH)
			draw_line(Vector2(a.position.x, c.y), Vector2(a.end.x, c.y), ink, GLYPH_WIDTH)
			draw_line(
				Vector2(c.x - a.size.x * 0.25, a.end.y),
				Vector2(c.x + a.size.x * 0.25, a.end.y),
				ink,
				GLYPH_WIDTH
			)
		&"depot":  # a crate with a lid line
			draw_rect(a.grow(-1.0), ink, false, GLYPH_WIDTH)
			draw_line(
				Vector2(a.position.x, c.y - 1.5), Vector2(a.end.x, c.y - 1.5), ink, GLYPH_WIDTH
			)
		&"c2":  # a pole with a pennant
			draw_line(
				Vector2(a.position.x + 1, a.position.y),
				Vector2(a.position.x + 1, a.end.y),
				ink,
				GLYPH_WIDTH
			)
			draw_colored_polygon(
				PackedVector2Array(
					[
						Vector2(a.position.x + 1, a.position.y),
						Vector2(a.end.x, a.position.y + a.size.y * 0.3),
						Vector2(a.position.x + 1, a.position.y + a.size.y * 0.6),
					]
				),
				ink
			)
		&"air_defence":  # a dome on a base line
			draw_arc(Vector2(c.x, a.end.y), a.size.x * 0.5, PI, TAU, 12, ink, GLYPH_WIDTH)
			draw_line(Vector2(a.position.x, a.end.y), Vector2(a.end.x, a.end.y), ink, GLYPH_WIDTH)
		_:
			draw_circle(c, 2.0, ink)


func _draw_v4() -> void:
	var k := HudSize.factor()
	var nato := owner_id == 0
	var side := HudColors.side(nato)
	var quiet := destroyed or is_suppressed()
	var line := HudColors.SOFT if quiet else side
	var fill := HudColors.NATO_FILL if nato else HudColors.RUSSIA_FILL
	var glyph_ink := line
	if destroyed:
		fill = V4_DESTROYED_FILL
	elif hovered:
		fill = side
		glyph_ink = HudColors.INK if nato else HudColors.RUSSIA_INK
	_draw_v4_frame(fill, line, k)
	for part: PackedVector2Array in _v4_glyph():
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
	_draw_v4_dots(nato, k)
	if is_suppressed():
		draw_line(
			Vector2(-9, 9) * k, Vector2(9, -9) * k, HudColors.WARN, HudPaint.stroke(2.0), true
		)
		HudPaint.text(self, Vector2(12, -7) * k, str(suppressed_rounds), 11, HudColors.WARN, true)


func _draw_v4_frame(fill: Color, line: Color, k: float) -> void:
	if own:
		draw_circle(Vector2.ZERO, V4_RADIUS * k, fill, true, -1.0, true)
		HudPaint.ring(self, Vector2.ZERO, V4_RADIUS * k, line, 1.4)
		return
	var points := PackedVector2Array()
	for point: Vector2 in V4_ENEMY:
		points.append(point * k)
	draw_colored_polygon(points, fill)
	points.append(points[0])
	draw_polyline(points, line, HudPaint.stroke(1.4), true)


## How much still works; the last dot is amber.
func _draw_v4_dots(nato: bool, k: float) -> void:
	var lit := lit_studs()
	var colour := HudColors.ICE if nato else HudColors.RUSSIA_DOT
	if lit < 2:
		colour = HudColors.WARN
	for i in STUDS:
		var at := Vector2((i - (STUDS - 1) * 0.5) * V4_DOT_STEP, V4_DOTS_Y) * k
		draw_circle(
			at, V4_DOT_RADIUS * k, colour if i < lit else HudColors.TEXT_OUTLINE, true, -1.0, true
		)
		if i >= lit:
			HudPaint.ring(self, at, V4_DOT_RADIUS * k, colour, 0.7)


## The class drawing as lines around the middle, design pixels.
func _v4_glyph() -> Array[PackedVector2Array]:
	var lines: Array[PackedVector2Array] = []
	match class_id:
		&"airfield":  # a plane seen from above
			lines.append(PackedVector2Array([Vector2(0, -6), Vector2(0, 6)]))
			lines.append(PackedVector2Array([Vector2(-6, 1), Vector2(0, -2), Vector2(6, 1)]))
			lines.append(PackedVector2Array([Vector2(-2.5, 6), Vector2(2.5, 6)]))
		&"depot":  # a crate with a lid
			lines.append(_v4_box(Rect2(-5, -4.5, 10, 9)))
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


static func _v4_box(box: Rect2) -> PackedVector2Array:
	return PackedVector2Array(
		[
			box.position,
			Vector2(box.end.x, box.position.y),
			box.end,
			Vector2(box.position.x, box.end.y),
			box.position
		]
	)
