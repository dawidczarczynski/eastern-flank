class_name UnitLabel
extends Control
## A unit over the battlefield (TASK-111, look: docs/design/hud_v4/hud_and_map.html): the frame of
## HudUnitSymbol (own rectangle, enemy diamond, NATO blue, Russia red) with the class glyph and the
## strength as dots, on a thin stem ANCHOR_OFFSET px above the screen position of the unit's ground
## point, or MODEL_GAP px above the top of the model's screen box when that is higher (close zoom),
## so it never covers the model. The name stands beside enemies and the own unit that is selected
## or pointed at. Positioned by the owner via place(); overlap_shifts / pick are the owner's layout
## and click helpers.

const DOTS := StaffMapFormations.SEGMENTS
const DONE_OPACITY := 0.55
const NAME_SIZE := 11
const NAME_GAP := 5.0
## Pixels between the ground point's screen position and the marker's bottom edge.
const ANCHOR_OFFSET := 18.0
## Pixels between the top of the model's projected bounding box and the marker's bottom edge.
const MODEL_GAP := 6.0

## Pixels the owner moved this marker up to clear a closer one (overlap_shifts), kept by place().
var shift := 0.0
var unit_class: StringName = &""
var title := ""
var _nato := true
var _own := true
var _lit := DOTS
var _stem := ANCHOR_OFFSET
var _selected := false
var _hovered := false
## Whether the name was last drawn at the left of the symbol.
var _name_left := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	HudSize.track(self)


func apply_hud_size() -> void:
	var frame := HudUnitSymbol.OWN if _own else Vector2.ONE * HudUnitSymbol.ENEMY
	var width := maxf(HudSize.px(frame.x), HudPaint.dots_width(DOTS))
	var below := HudUnitSymbol.dots_below(_own) + HudSize.px(HudPaint.DOT_RADIUS + 1.0)
	size = Vector2(width, HudSize.px(frame.y * 0.5 + 1.0) + below).ceil()
	queue_redraw()


## `words` = the unit's name (already translated); `own` = the viewer's unit.
func setup(words: String, nato: bool, own: bool, hp: int, max_hp: int, class_id := &"") -> void:
	title = words
	_nato = nato
	_own = own
	unit_class = class_id
	set_hp(hp, max_hp)
	apply_hud_size()


func set_hp(hp: int, max_hp: int) -> void:
	_lit = StaffMapFormations.lit_segments(hp, max_hp)
	queue_redraw()


## Dots lit now.
func lit() -> int:
	return _lit


func set_done(done: bool) -> void:
	modulate.a = DONE_OPACITY if done else 1.0


func set_state(selected: bool, hovered: bool) -> void:
	_selected = selected
	_hovered = hovered
	queue_redraw()


func shows_name() -> bool:
	return title != "" and (not _own or _selected or _hovered)


func _middle() -> Vector2:
	var frame := HudUnitSymbol.OWN.y if _own else HudUnitSymbol.ENEMY
	return Vector2(size.x * 0.5, HudSize.px(frame * 0.5 + 1.0))


## Where the name stands beside the symbol `rect`: at the right, at the left when the screen ends.
func _name_rect(rect: Rect2) -> Rect2:
	var extent := Vector2(HudPaint.text_width(title, NAME_SIZE), HudSize.px(15.0))
	var gap := HudSize.px(NAME_GAP)
	var top := rect.position.y + _middle().y - extent.y * 0.5
	var right := Rect2(Vector2(rect.end.x + gap, top), extent)
	if is_inside_tree() and right.end.x > get_viewport_rect().size.x:
		right.position.x = rect.position.x - gap - extent.x
	return right


func _draw() -> void:
	var side := HudColors.side(_nato)
	var middle := _middle()
	var foot := Vector2(middle.x, size.y + _stem)
	var top := Vector2(middle.x, size.y)
	draw_line(top, foot, Color(side, 0.8), maxf(1.0, HudSize.factor()), true)
	HudUnitSymbol.draw_mark(self, middle, _nato, _own, unit_class, _lit, DOTS, _selected, _hovered)
	if shows_name():
		var rect := _name_rect(Rect2(position, size))
		var at := Vector2(
			rect.position.x - position.x, HudPaint.centred_baseline(middle.y, NAME_SIZE)
		)
		HudPaint.text(self, at, title, NAME_SIZE, Color.WHITE if _nato else HudColors.RUSSIA_TEXT)


## Screen point of the marker's bottom centre for a unit whose ground point projects to
## `ground_screen` (Camera3D.unproject_position) and whose model's projected box starts at screen
## row `model_top` (INF = unknown): ANCHOR_OFFSET px above the ground point, or MODEL_GAP px above
## the model when that is higher.
static func anchor(ground_screen: Vector2, model_top := INF) -> Vector2:
	var y := minf(ground_screen.y - ANCHOR_OFFSET, model_top - MODEL_GAP)
	return Vector2(ground_screen.x, y)


## The symbol's screen rectangle (before the overlap shift) for that anchor, without the name.
func rect_at(anchor_point: Vector2) -> Rect2:
	return Rect2(anchor_point - Vector2(size.x / 2.0, size.y), size)


## The same with the name when it is shown.
func full_rect_at(anchor_point: Vector2) -> Rect2:
	var rect := rect_at(anchor_point)
	return rect.merge(_name_rect(rect)) if shows_name() else rect


## The rectangle the overlap layout reads: with the name of an enemy, which always stands there, but
## without the name of an own unit. That one comes and goes with the cursor: a marker that made room
## for it would jump away from under the cursor.
func layout_rect_at(anchor_point: Vector2) -> Rect2:
	return rect_at(anchor_point) if _own else full_rect_at(anchor_point)


## True when screen point `point` is on the symbol or its name as drawn.
func covers(point: Vector2) -> bool:
	var rect := Rect2(position, size)
	return rect.has_point(point) or (shows_name() and _name_rect(rect).has_point(point))


## Puts the label at anchor() of the screen projection of `ground_point` (moved up by `shift`);
## hidden when the point is behind the camera (or there is no camera).
func place(camera: Camera3D, ground_point: Vector3, model_top := INF) -> void:
	if camera == null or camera.is_position_behind(ground_point):
		visible = false
		return
	place_at(camera.unproject_position(ground_point), model_top)


## place() for a ground point already projected to `ground_screen`.
func place_at(ground_screen: Vector2, model_top := INF) -> void:
	visible = true
	var lift := (
		ANCHOR_OFFSET if ground_screen.y - ANCHOR_OFFSET <= model_top - MODEL_GAP else MODEL_GAP
	)
	if not is_equal_approx(_stem, lift + shift):
		_stem = lift + shift
		queue_redraw()
	position = (rect_at(anchor(ground_screen, model_top)).position - Vector2(0.0, shift)).round()
	if shows_name():
		var left := _name_rect(Rect2(position, size)).position.x < position.x
		if left != _name_left:
			_name_left = left
			queue_redraw()


## Overlap layout: markers in order of `depths` (distance to the camera, closest first) keep their
## place unless they overlap a closer one (where it is drawn); then they move up by their height,
## once (at most one shift step, so a crowd may still overlap, but no marker is ever hidden).
## Returns the upward shift in pixels per rect.
static func overlap_shifts(rects: Array[Rect2], depths: Array) -> PackedFloat32Array:
	var order: Array[int] = []
	for i in rects.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return depths[a] < depths[b])
	var shifts := PackedFloat32Array()
	shifts.resize(rects.size())
	var kept: Array[Rect2] = []
	for i in order:
		var hit := false
		for other in kept:
			if rects[i].intersects(other):
				hit = true
				break
		if hit:
			shifts[i] = rects[i].size.y
		# Where the marker ends up blocks the farther ones (they test their own unshifted place).
		kept.append(rects[i].grow_side(SIDE_TOP, shifts[i]).grow_side(SIDE_BOTTOM, -shifts[i]))
	return shifts


## Index of the marker under `point` (the closest to the camera when several are), or -1.
static func pick(rects: Array[Rect2], depths: Array, point: Vector2) -> int:
	var best := -1
	for i in rects.size():
		if rects[i].has_point(point) and (best < 0 or depths[i] < depths[best]):
			best = i
	return best
