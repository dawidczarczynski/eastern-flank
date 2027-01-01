class_name BattleRibbonChosen
extends Control
## The left end of the battle ribbon (TASK-361): who takes the orders, always in the same place and
## width. Name, drawing, the strength of each vehicle (only to read: single vehicles are chosen on
## the map), weapon, range and move. `narrow` leaves the drawing, weapon and range out.

signal leave_pressed

const WIDTH := 392.0
const NARROW_WIDTH := 236.0
const TITLE_SIZE := 13
const LEFT := 14.0
const BIG := Vector2(92, 44)
const TEXT_LEFT := 118.0
const VEHICLE := 26.0
const VEHICLE_GAP := 6.0
const VEHICLES_TOP := 27.0
const BAR := 4.0
const BAR_EMPTY := Color(160 / 255.0, 210 / 255.0, 1.0, 0.22)

var narrow := false:
	set(value):
		if value != narrow:
			narrow = value
			apply_hud_size()
var leave := HudButton.new("", HudButton.Kind.PLAIN)
var _model := {}
var _nato := true
var _drawing := BrigadeDrawing.new()


func _init() -> void:
	name = "Chosen"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	leave.compact = true
	leave.focus_mode = Control.FOCUS_NONE
	leave.pressed.connect(func() -> void: leave_pressed.emit())
	add_child(_drawing)
	add_child(leave)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size.x = HudSize.px(NARROW_WIDTH if narrow else WIDTH)
	_place()


## "chosen" of BattleRibbonModel.build, {} = nothing is chosen.
func show_chosen(model: Dictionary, nato: bool) -> void:
	if model == _model and nato == _nato:
		return
	_model = model
	_nato = nato
	_place()


func refresh_texts() -> void:
	leave.tooltip_text = tr("TIP_LEAVE_PLATOON")
	_place()


func title() -> String:
	return tr("No platoon chosen") if _model.is_empty() else _model["title"]


## The lines beside the drawing, as they are read.
func lines() -> PackedStringArray:
	if _model.is_empty():
		return PackedStringArray(
			[tr("Click a platoon here or on the map,"), tr("or press Tab for the next one.")]
		)
	var fight := PackedStringArray([_model["weapon"]])
	if _model["range"] != "":
		fight.append(_model["range"])
	if _model["fire"] != "":
		fight.append(_model["fire"])
	var drive := PackedStringArray([_model["move"]])
	if _model["movers"] != "":
		drive.append(_model["movers"])
	return PackedStringArray([", ".join(fight), ", ".join(drive)])


func _place() -> void:
	leave.visible = _model.get("can_leave", false)
	var word := tr("LEAVE_PLATOON")
	leave.text = word if narrow else "%s  %s" % [word, tr("Space")]
	leave.reset_size()
	leave.position = Vector2(
		custom_minimum_size.x - leave.size.x - HudSize.px(10.0), HudSize.px(3.0)
	)
	_drawing.visible = not _model.is_empty() and not narrow
	if _drawing.visible:
		_drawing.show_unit(_model["type"], _nato, BIG * HudSize.factor())
		_drawing.position = Vector2(
			HudSize.px(LEFT), HudSize.px(HudRibbon.HEIGHT - 10.0) - _drawing.size.y
		)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(size.x - 1.0, 0.0, 1.0, size.y), HudColors.LINE)
	var left := HudSize.px(LEFT)
	_text(Vector2(left, 14.0), title(), TITLE_SIZE, Color.WHITE, true)
	if _model.is_empty():
		for i in 2:
			_text(Vector2(left, 38.0 + i * 15.0), lines()[i], 11, HudColors.SOFT)
		return
	var x := left if narrow else HudSize.px(TEXT_LEFT)
	_draw_vehicles(x)
	if not narrow:
		var at := _text(Vector2(x, 57.0), _model["weapon"], 11, HudColors.ICE, true)
		if _model["range"] != "":
			at = _text(Vector2(at, 57.0), ", " + _model["range"], 11, HudColors.SOFT)
		if _model["fire"] != "":
			at = _text(Vector2(at, 57.0), ", ", 11, HudColors.SOFT)
			_text(Vector2(at, 57.0), _model["fire"], 11, HudColors.WARN_TEXT, true)
	var end := _text(Vector2(x, 73.0), _model["move"], 11, HudColors.ICE, true)
	if _model["movers"] != "":
		_text(Vector2(end, 73.0), ", " + _model["movers"], 11, HudColors.SOFT)


## Writes `words` with their left end at `at`.x (real px) and their middle `at`.y (design px) under
## the top; returns where they end.
func _text(at: Vector2, words: String, font_size: int, ink: Color, bold := false) -> float:
	var base := HudPaint.centred_baseline(HudSize.px(at.y), font_size, bold)
	HudPaint.text(
		self, Vector2(at.x, base), words, font_size, ink, bold, HudPaint.Align.LEFT, false
	)
	return at.x + HudPaint.text_width(words, font_size, bold)


func _draw_vehicles(left: float) -> void:
	var vehicles: Array = _model["vehicles"]
	var step := minf(
		HudSize.px(VEHICLE + VEHICLE_GAP),
		(size.x - left - HudSize.px(10.0)) / maxi(vehicles.size(), 1)
	)
	var width := step - HudSize.px(VEHICLE_GAP)
	for i in vehicles.size():
		var vehicle: Dictionary = vehicles[i]
		var x := left + i * step
		var on: bool = vehicle["on"]
		var alpha := 0.4 if vehicle["lost"] else (0.5 if vehicle["done"] else 1.0)
		var ink := Color(Color.WHITE if on else HudColors.SOFT, alpha)
		var end := _text(Vector2(x, VEHICLES_TOP + 6.0), vehicle["label"], 10, ink, on)
		if vehicle["lost"]:
			var y := HudSize.px(VEHICLES_TOP + 6.0)
			draw_line(Vector2(x, y), Vector2(end, y), ink, 1.0)
		var bar := Rect2(x, HudSize.px(VEHICLES_TOP + 15.0), width, HudSize.px(BAR))
		draw_rect(bar, BAR_EMPTY)
		bar.size.x *= vehicle["share"]
		draw_rect(bar, Color(HudColors.ICE if on else HudColors.BLUE, alpha))
