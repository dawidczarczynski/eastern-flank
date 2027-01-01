class_name PlacementTag
extends VBoxContainer
## The words at the cursor while a unit is placed (TASK-346f, docs/design/hud_v4/screens.html): the
## unit's name and, under it, the ground there or in red why the place is not allowed, then how to
## turn the unit. Stands on the
## map without a panel. Ignores the mouse.

const OFFSET := Vector2(22, 18)
const EDGE := 8.0
const BAD_INK := HudColors.RUSSIA_DOT
const OK_INK := Color("#cfe4f7")
const HINT := "Hold Shift and drag to turn"

var _name := HudMapText.new("", 12, Color.WHITE, true)
var _words := HudMapText.new("", 11, OK_INK)
var _hint := HudMapText.new("", 11, HudColors.SOFT)


func _init() -> void:
	name = "PlacementTag"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 0)
	add_child(_name)
	add_child(_words)
	add_child(_hint)
	hide()


## Top-left of a `tag` sized tag for the cursor at `mouse`: above-right of it, flipped left / down
## when it would leave the viewport.
static func placement(mouse: Vector2, viewport: Vector2, tag: Vector2) -> Vector2:
	var x := mouse.x + OFFSET.x
	if x + tag.x > viewport.x - EDGE:
		x = mouse.x - OFFSET.x - tag.x
	var y := mouse.y - OFFSET.y - tag.y
	if y < EDGE:
		y = mouse.y + OFFSET.y
	return Vector2(maxf(x, EDGE), maxf(y, EDGE))


## Both already translated.
func show_status(ok: bool, unit_name: String, words: String) -> void:
	_name.text = unit_name
	_words.text = words
	_words.bold = not ok
	_words.color = OK_INK if ok else BAD_INK
	_hint.text = tr(HINT)
	reset_size()


func words_text() -> String:
	return _words.text


func hint_text() -> String:
	return _hint.text


func tag_size() -> Vector2:
	return get_combined_minimum_size()
