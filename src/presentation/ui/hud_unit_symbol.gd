class_name HudUnitSymbol
extends BaseButton
## A unit on the map in the HUD v4 look: own units a rectangle 24 x 16, enemies a diamond 28 x 28,
## on a thin stem, strength as dots, the name beside it. The colour is the side's (NATO blue,
## Russia red), the shape says own or enemy. Selected (button_pressed): ice fill, ink lines.
## Place it so that foot() lies on the unit's point on the ground.

const OWN := Vector2(24, 16)
const ENEMY := 28.0
const STEM := 26.0
const STEM_TOP := 8.0  # the visible part of the stem, under the dots
const BOX := Vector2(28, 45)
const FRAME_Y := 14.0  # centre of the frame below the top edge
const FOOT_Y := FRAME_Y + 3.0 + STEM
const DISABLED_ALPHA := 0.4

var nato := true
var own := true
var unit_class: StringName = &""  # HudClassGlyph.CLASSES
var strength := 0
var strength_max := 0
var title := ""
## Devtools page only: &"hover" or &"focus" is drawn without the mouse or keyboard.
var pose: StringName = &"":
	set(value):
		pose = value
		queue_redraw()


func _init(is_nato := true, is_own := true, glyph: StringName = &"") -> void:
	nato = is_nato
	own = is_own
	unit_class = glyph
	toggle_mode = true
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = BOX * HudSize.factor()
	queue_redraw()


func set_strength(filled: int, total: int) -> void:
	strength = filled
	strength_max = total
	queue_redraw()


func set_title(words: String) -> void:
	title = words
	queue_redraw()


## The point of the symbol that marks the unit's place, in local pixels.
func foot() -> Vector2:
	return Vector2(BOX.x * 0.5, FOOT_Y) * HudSize.factor()


## The frame's outline in design pixels around its centre.
static func frame(is_own: bool) -> PackedVector2Array:
	if is_own:
		var h := OWN * 0.5
		return PackedVector2Array([-h, Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)])
	var r := ENEMY * 0.5
	return PackedVector2Array([Vector2(0, -r), Vector2(r, 0), Vector2(0, r), Vector2(-r, 0)])


func _draw() -> void:
	var k := HudSize.factor()
	var side := HudColors.side(nato)
	var selected := button_pressed
	var line := HudColors.INK if selected else side
	var fill := HudColors.NATO_FILL if nato else HudColors.RUSSIA_FILL
	if selected:
		fill = HudColors.ICE if nato else HudColors.RUSSIA
	elif (is_hovered() or pose == &"hover") and not disabled:
		fill = Color(side, 0.55)
	self_modulate.a = DISABLED_ALPHA if disabled else 1.0
	var centre := Vector2(BOX.x * 0.5, FRAME_Y) * k
	draw_line(foot() - Vector2(0.0, STEM_TOP * k), foot(), Color(side, 0.8), maxf(1.0, k), true)
	draw_circle(foot(), 2.0 * k, side, true, -1.0, true)
	var outline := PackedVector2Array()
	for point in frame(own):
		outline.append(centre + point * k)
	draw_colored_polygon(outline, fill)
	outline.append(outline[0])
	draw_polyline(outline, side, HudPaint.stroke(1.3), true)
	draw_glyph(self, unit_class, centre, line, k * (1.0 if own else 0.75))
	var dot := HudColors.ICE if nato else HudColors.RUSSIA_DOT
	var dots_at := centre + Vector2(-HudPaint.dots_width(strength_max) * 0.5, 0.0)
	dots_at.y += (14.0 if own else 17.0) * k
	HudPaint.dots(self, dots_at, strength, strength_max, dot, dot)
	if title != "":
		var ink := Color.WHITE if nato else HudColors.RUSSIA_TEXT
		var at := Vector2(
			centre.x + (17.0 if own else 18.0) * k, HudPaint.centred_baseline(centre.y, 11)
		)
		HudPaint.text(self, at, title, 11, ink)
	if has_focus() or pose == &"focus":
		var grow := 1.0 + 5.0 / (ENEMY * 0.5)
		var focus := PackedVector2Array()
		for point in outline:
			var out := (point - centre) * grow
			if own:  # the same gap on all four sides
				out = (point - centre) + (point - centre).sign() * 4.0 * k
			focus.append(centre + out)
		draw_polyline(focus, HudColors.ICE, HudPaint.stroke(1.0), true)


## The frame with its class glyph around `centre` and the strength dots `dots_below` it, as the
## symbols on the staff map and over the battlefield show it.
static func draw_mark(
	item: CanvasItem,
	centre: Vector2,
	is_nato: bool,
	is_own: bool,
	glyph: StringName,
	filled: int,
	total: int,
	selected := false,
	hovered := false
) -> void:
	var k := HudSize.factor()
	var side := HudColors.side(is_nato)
	var fill := HudColors.NATO_FILL if is_nato else HudColors.RUSSIA_FILL
	if selected:
		fill = HudColors.ICE if is_nato else HudColors.RUSSIA
	elif hovered:
		fill = Color(side.darkened(0.25), 0.95)
	var outline := PackedVector2Array()
	for point in frame(is_own):
		outline.append(centre + point * k)
	item.draw_colored_polygon(outline, fill)
	outline.append(outline[0])
	item.draw_polyline(outline, side, HudPaint.stroke(1.3), true)
	draw_glyph(
		item, glyph, centre, HudColors.INK if selected else side, k * (1.0 if is_own else 0.75)
	)
	var dot := HudColors.ICE if is_nato else HudColors.RUSSIA_DOT
	var dots_at := centre + Vector2(-HudPaint.dots_width(total) * 0.5, dots_below(is_own))
	HudPaint.dots(item, dots_at, filled, total, dot, dot)


## Screen pixels from the middle of the frame down to the middle of the dots.
static func dots_below(is_own: bool) -> float:
	return HudSize.px(14.0 if is_own else 17.0)


## The glyph of a unit class around `centre`, also for the symbols of the staff map.
static func draw_glyph(
	item: CanvasItem, glyph: StringName, centre: Vector2, ink: Color, k: float
) -> void:
	for part in HudClassGlyph.lines(glyph, OWN):
		var points := PackedVector2Array()
		for point in part:
			points.append(centre + (point - OWN * 0.5) * k)
		item.draw_polyline(points, ink, HudPaint.stroke(1.3), true)
	for dot in HudClassGlyph.dots(glyph, OWN):
		item.draw_circle(centre + (dot - OWN * 0.5) * k, 1.8 * k, ink, true, -1.0, true)
