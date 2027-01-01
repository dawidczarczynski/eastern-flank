class_name SkirmishBrigadeRow
extends Control
## One brigade in the picker of the Skirmish page, 50 px high at 100 %: name, what it is made of,
## points and units (or how far it is over the limit, in red). Ice when chosen. A click or the
## arrow keys mark it, a double click or Enter takes it.

signal marked(row: SkirmishBrigadeRow)
signal taken(row: SkirmishBrigadeRow)

const HEIGHT := 50.0
const PAD := 8.0
const NAME_SHARE := 0.3
const FACTS := 86.0
## Narrower rows leave the drawings out.
const NARROW := 380.0

var entry: Dictionary
var title: String
var points := ""
var facts := ""
var bad := false
var strip := SkirmishUnitStrip.new(18.0, 52.0, false)
var chosen := false:
	set(value):
		chosen = value
		strip.inked = value
		queue_redraw()
var _hovered := false


## `words` stands in place of the drawings (the row of "Any brigade").
func _init(shown: Dictionary, name_text: String, words := "") -> void:
	entry = shown
	title = name_text
	facts = words
	focus_mode = Control.FOCUS_ALL
	tooltip_text = name_text
	tooltip_auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(strip)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	focus_entered.connect(func() -> void: marked.emit(self))
	focus_exited.connect(queue_redraw)
	resized.connect(_lay_out)
	HudSize.track(self)


func show_brigade(model: SkirmishModel, nato: bool) -> void:
	var brigade: Brigade = entry["brigade"]
	var cost := brigade.points(model.rules)
	points = str(cost)
	bad = SkirmishModel.reason_of(brigade, model.limit, model.rules) != ""
	facts = BrigadeBuilderText.units(brigade.units(model.rules))
	if cost > model.limit:
		facts = tr("SKIRMISH_OVER_SHORT %d") % (cost - model.limit)
	strip.show_counts(SkirmishBrigadeList.counts(brigade, model.rules), nato)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(HEIGHT)
	_lay_out()


func _gui_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and click.pressed:
		if click.double_click:
			taken.emit(self)
		else:
			marked.emit(self)
	elif event.is_action_pressed(&"ui_accept"):
		taken.emit(self)
		accept_event()


func _on_hover(on: bool) -> void:
	_hovered = on
	queue_redraw()


func _name_width() -> float:
	if size.x < HudSize.px(NARROW):
		return size.x - HudSize.px(FACTS + PAD * 2.0)
	return size.x * NAME_SHARE


func _lay_out() -> void:
	strip.visible = size.x >= HudSize.px(NARROW)
	var left := HudSize.px(PAD * 2.0) + _name_width()
	strip.size = Vector2(
		maxf(size.x - left - HudSize.px(FACTS + PAD), 1.0), strip.custom_minimum_size.y
	)
	strip.position = Vector2(left, (size.y - strip.size.y) * 0.5).round()
	queue_redraw()


func _draw() -> void:
	if chosen or _hovered:
		var box := StyleBoxFlat.new()
		box.bg_color = HudColors.ICE if chosen else BrigadeUnitRow.HOVER
		box.set_corner_radius_all(roundi(HudSize.px(3.0)))
		draw_style_box(box, Rect2(Vector2.ZERO, size))
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, size).grow(-1.5), HudColors.BLUE, false, 1.0)
	var ink := HudColors.INK if chosen else Color.WHITE
	var left := HudSize.px(PAD)
	var middle := size.y * 0.5
	var line := TextLine.new()
	line.add_string(title, HudPaint.font(true), HudSize.font_px(14))
	line.width = _name_width()
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.draw(get_canvas_item(), Vector2(left, middle - line.get_size().y * 0.5).round(), ink)
	var soft := HudColors.INK if chosen else HudColors.SOFT
	if points == "":
		var at := Vector2(left * 2.0 + _name_width(), HudPaint.centred_baseline(middle, 12))
		if size.x >= HudSize.px(NARROW):
			HudPaint.text(self, at, facts, 12, soft, false, HudPaint.Align.LEFT, false)
		return
	if bad and not chosen:
		ink = HudColors.RUSSIA_DOT
		soft = ink
	var right := size.x - left
	var cost_at := Vector2(right, HudPaint.centred_baseline(middle - HudSize.px(9.0), 14, true))
	HudPaint.text(self, cost_at, points, 14, ink, true, HudPaint.Align.RIGHT, false)
	var facts_at := Vector2(right, HudPaint.centred_baseline(middle + HudSize.px(9.0), 12))
	HudPaint.text(self, facts_at, facts, 12, soft, false, HudPaint.Align.RIGHT, false)
