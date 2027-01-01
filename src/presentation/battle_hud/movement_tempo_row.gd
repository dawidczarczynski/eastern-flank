class_name MovementTempoRow
extends Control
## The row under the time line while units are on their way (TASK-363, docs/design/hud_v4/
## battle_tempo.html, variant C): how many they are, how many times faster than in reality they move
## and Skip. Display and input only: the owner changes the speed. Drawn again only on a change.

## One of GameSettings.TEMPOS was clicked.
signal tempo_chosen(tempo: int)
## Skip: every moving unit goes to its destination at once.
signal skip_pressed

const HEIGHT := 24.0
const CELL := 38.0
const GAP := 10.0
const PAD := 10.0
const WORD_GAP := 5.0
const FONT_SIZE := 12
const KEY_SIZE := 10
const SKIP := -2
const NONE := -1

var _movers := 0
var _tempo := 1
var _hovered := NONE


func _init() -> void:
	name = "MovementTempoRow"
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_exited.connect(_hover.bind(NONE))
	hide()
	HudSize.track(self)


## `movers` units are on their way, `tempo` times as fast as in reality; 0 hides the row.
func show_movement(movers: int, tempo: int) -> void:
	if movers == _movers and tempo == _tempo:
		return
	_movers = movers
	_tempo = tempo
	visible = movers > 0
	if not visible:
		_hovered = NONE
	apply_hud_size()


func apply_hud_size() -> void:
	custom_minimum_size = Vector2(_skip_box().end.x, HudSize.px(HEIGHT))
	queue_redraw()


func words() -> String:
	return tr("On the way: %d") % _movers


## The box of a speed (index in GameSettings.TEMPOS), in pixels.
func tempo_box(index: int) -> Rect2:
	var left := HudPaint.text_width(words(), FONT_SIZE, false) + HudSize.px(GAP + index * CELL)
	return Rect2(roundf(left), 0.0, HudSize.px(CELL), HudSize.px(HEIGHT))


func _skip_box() -> Rect2:
	var left := tempo_box(GameSettings.TEMPOS.size() - 1).end.x + HudSize.px(GAP)
	var width := (
		HudPaint.text_width(tr("Skip"), FONT_SIZE, true)
		+ HudPaint.text_width(tr("Space"), KEY_SIZE, false)
		+ HudSize.px(PAD * 2.0 + WORD_GAP)
	)
	return Rect2(left, 0.0, width, HudSize.px(HEIGHT))


## Index of the speed at `at`, SKIP or NONE.
func part_at(at: Vector2) -> int:
	for i in GameSettings.TEMPOS.size():
		if tempo_box(i).has_point(at):
			return i
	return SKIP if _skip_box().has_point(at) else NONE


func _hover(part: int) -> void:
	if part != _hovered:
		_hovered = part
		queue_redraw()


func _draw() -> void:
	var middle := size.y * 0.5
	var baseline := HudPaint.centred_baseline(middle, FONT_SIZE, true)
	HudPaint.text(self, Vector2(0.0, baseline), words(), FONT_SIZE, HudColors.ICE, false)
	for i in GameSettings.TEMPOS.size():
		var box := tempo_box(i)
		var chosen := GameSettings.TEMPOS[i] == _tempo
		_draw_box(box, chosen, _hovered == i)
		var ink := HudColors.INK if chosen else HudColors.ICE
		_draw_word(Vector2(box.get_center().x, baseline), "×%d" % GameSettings.TEMPOS[i], ink)
	var skip := _skip_box()
	_draw_box(skip, false, _hovered == SKIP)
	var left := skip.position.x + HudSize.px(PAD)
	var word := HudPaint.text_width(tr("Skip"), FONT_SIZE, true)
	_draw_word(Vector2(left + word * 0.5, baseline), tr("Skip"), HudColors.ICE)
	HudPaint.text(
		self,
		Vector2(left + word + HudSize.px(WORD_GAP), baseline),
		tr("Space"),
		KEY_SIZE,
		HudColors.SOFT,
		false
	)


func _draw_box(box: Rect2, chosen: bool, hovered: bool) -> void:
	draw_rect(box, HudColors.ICE if chosen else MinimapZoomRow.BUTTON_FILL)
	if hovered and not chosen:
		draw_rect(box, HudColors.CHOSEN)
	draw_rect(box, Color(HudColors.NATO, 0.6), false, 1.0)


## A word centred at `at`, without the outline of text on the map (it stands on a fill).
func _draw_word(at: Vector2, word: String, ink: Color) -> void:
	var left := at.x - HudPaint.text_width(word, FONT_SIZE, true) * 0.5
	draw_string(
		HudPaint.font(true),
		Vector2(left, at.y),
		word,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		HudSize.font_px(FONT_SIZE),
		ink
	)


func _get_tooltip(at: Vector2) -> String:
	var part := part_at(at)
	if part == SKIP:
		return tr("TIP_SKIP_MOVES")
	return "" if part == NONE else "%s\n%s" % [tr("TIP_MOVEMENT_SPEED"), tr("Key %s") % "T"]


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_hover(part_at(motion.position))
		accept_event()
		return
	var click := event as InputEventMouseButton
	if click == null or click.button_index != MOUSE_BUTTON_LEFT:
		return  # the wheel and the other buttons belong to the camera
	accept_event()
	if click.pressed:
		press(part_at(click.position))


func press(part: int) -> void:
	if part == SKIP:
		skip_pressed.emit()
	elif part >= 0:
		tempo_chosen.emit(GameSettings.TEMPOS[part])
