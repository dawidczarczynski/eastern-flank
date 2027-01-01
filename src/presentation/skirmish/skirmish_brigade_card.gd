class_name SkirmishBrigadeCard
extends Control
## One side's brigade on the Skirmish page (docs/design/hud_v4/skirmish-setup.html): whose it is,
## its name, points and units, what it is made of, and "Change". The enemy's has a red line.

const HEIGHT := 128.0
const PAD := Vector2(12, 10)
const NARROWEST := 300.0

var change := HudButton.new("", HudButton.Kind.PLAIN)
var strip := SkirmishUnitStrip.new(26.0, 82.0, true)
var of_enemy: bool
var _whose := HudLabel.plain("", 12, HudColors.SOFT)
var _name := HudLabel.plain("", 16, Color.WHITE, true)
var _facts := HudLabel.plain("", 12, HudColors.SOFT)
var _words := VBoxContainer.new()


func _init(is_enemy: bool) -> void:
	of_enemy = is_enemy
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	change.choice = true
	_name.clip_text = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_facts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.add_theme_constant_override(&"separation", 0)
	for label: HudLabel in [_whose, _name, _facts]:
		_words.add_child(label)
	for part: Control in [_words, strip, change]:
		add_child(part)
	resized.connect(_lay_out)
	_words.minimum_size_changed.connect(_lay_out)
	change.minimum_size_changed.connect(_lay_out)
	HudSize.track(self)


func apply_hud_size() -> void:
	custom_minimum_size = Vector2(NARROWEST, HEIGHT) * HudSize.factor()
	_lay_out()


## `facts` is the line under the name, red when `bad`; `counts` is empty for a brigade not known.
func show_brigade(
	whose: String, brigade_name: String, facts: String, bad: bool, counts: Dictionary, nato: bool
) -> void:
	_whose.text = whose
	_name.text = brigade_name
	_facts.text = facts
	_facts.set_ink(HudColors.RUSSIA_DOT if bad else HudColors.SOFT)
	strip.show_counts(counts, nato)
	change.text = tr("SKIRMISH_CHANGE")
	_lay_out()


## [whose, name, facts], for the tests.
func shown_words() -> PackedStringArray:
	return PackedStringArray([_whose.text, _name.text, _facts.text])


func _lay_out() -> void:
	var pad := PAD * HudSize.factor()
	change.size = change.get_combined_minimum_size()
	change.position = Vector2(size.x - pad.x - change.size.x, pad.y)
	_words.position = pad
	_words.size = Vector2(maxf(change.position.x - pad.x * 1.5, 1.0), 0.0)
	strip.size = Vector2(size.x - pad.x * 2.0, strip.custom_minimum_size.y)
	strip.position = Vector2(pad.x, size.y - pad.y - strip.size.y)
	queue_redraw()


func _draw() -> void:
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.border_color = Color(HudColors.RUSSIA, 0.5) if of_enemy else HudColors.LINE
	box.set_border_width_all(1)
	box.set_corner_radius_all(roundi(HudSize.px(3.0)))
	draw_style_box(box, Rect2(Vector2.ZERO, size))
