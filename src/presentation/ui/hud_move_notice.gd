class_name HudMoveNotice
extends Control
## Who moves now, in the HUD v4 look (docs/design/hud_v4/map_windows.html "Enemy moves"): words in
## the side's colour under the time line for SECONDS; when the other side moves, the edges of the
## screen take its colour as well. No banner covers the map. Ignores the mouse.

const SECONDS := 1.5
const TOP := 64.0  # under the time line, design px
const FONT_SIZE := 18
const EDGE := 70.0
const EDGE_ALPHA := 0.5

var _words := ""
var _ink := HudColors.ICE
var _edges := false
var _remaining := 0.0


func _init() -> void:
	name = "MoveNotice"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)
	hide()


## Shows the (translated) `words`; `edges` = it is the other side's move.
func show_move(words: String, ink: Color, edges: bool) -> void:
	_words = words
	_ink = ink
	_edges = edges
	_remaining = SECONDS
	show()
	set_process(true)
	queue_redraw()


func words() -> String:
	return _words if visible else ""


func has_edges() -> bool:
	return _edges


## Lower edge of the words on the screen; 0 when hidden.
func bottom() -> float:
	return HudSize.px(TOP + FONT_SIZE + 6.0) if visible else 0.0


func advance(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0.0:
		hide()
		set_process(false)


func _process(delta: float) -> void:
	advance(delta)


func _draw() -> void:
	if _edges:
		var outer := PackedVector2Array(
			[Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]
		)
		var depth := HudSize.px(EDGE)
		var inner := PackedVector2Array(
			[
				Vector2(depth, depth),
				Vector2(size.x - depth, depth),
				size - Vector2(depth, depth),
				Vector2(depth, size.y - depth)
			]
		)
		var strong := Color(_ink, EDGE_ALPHA)
		var clear := Color(_ink, 0.0)
		for i in 4:
			var j := (i + 1) % 4
			draw_polygon(
				PackedVector2Array([outer[i], outer[j], inner[j], inner[i]]),
				PackedColorArray([strong, strong, clear, clear])
			)
	var baseline := HudPaint.centred_baseline(HudSize.px(TOP + FONT_SIZE * 0.5), FONT_SIZE, true)
	HudPaint.text(
		self, Vector2(size.x * 0.5, baseline), _words, FONT_SIZE, _ink, true, HudPaint.Align.CENTER
	)
