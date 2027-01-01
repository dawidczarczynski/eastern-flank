class_name SkirmishPlaceCard
extends Button
## One place of the Skirmish page's list (docs/design/hud_v4/skirmish-setup.html): a small picture
## of its land, its name and a line about the ground. Ice when chosen; without the picture when the
## list is narrow.

const HEIGHT := 90.0
const PAD := 8.0
const PICTURE := Vector2(112, 73)
const NARROW := 250.0
const GAP := 12.0
## Drawn by tools/skirmish_places.sh: reading the land here took seconds.
const PICTURES := "res://assets/ui/skirmish_places/"

var place: SkirmishPlace
var picture := TextureRect.new()
var _name := HudLabel.plain("", 14, Color.WHITE, true)
var _text := HudLabel.plain("", 12, HudColors.SOFT)
var _words := VBoxContainer.new()


func _init(shown: SkirmishPlace) -> void:
	place = shown
	toggle_mode = true
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.texture = load(picture_path(place.id)) as Texture2D
	add_child(picture)
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_words)
	for label: HudLabel in [_name, _text]:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_words.add_child(label)
	toggled.connect(func(_on: bool) -> void: show_chosen())
	resized.connect(_lay_out)
	# Wrapped words are first measured at no width, which makes them very high.
	_words.minimum_size_changed.connect(_lay_out)
	HudSize.track(self)


static func picture_path(place_id: StringName) -> String:
	return "%s%s.webp" % [PICTURES, place_id]


func refresh_texts() -> void:
	_name.text = tr(place.name_key)
	_text.text = tr(place.text_key)


## The inks of the state; `toggled` is silent when the group sets it without a signal.
func show_chosen() -> void:
	_name.set_ink(HudColors.INK if button_pressed else Color.WHITE)
	_text.set_ink(HudColors.INK if button_pressed else HudColors.SOFT)


func apply_hud_size() -> void:
	custom_minimum_size.y = HudSize.px(HEIGHT)
	var clear := StyleBoxEmpty.new()
	add_theme_stylebox_override(&"normal", clear)
	for state: StringName in [&"hover", &"pressed", &"hover_pressed", &"focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = HudColors.CHOSEN if state == &"hover" else HudColors.ICE
		box.set_corner_radius_all(roundi(HudSize.px(3.0)))
		if state == &"focus":
			box.draw_center = false
			box.border_color = HudColors.ICE
			box.set_border_width_all(1)
			box.set_expand_margin_all(2.0)
		add_theme_stylebox_override(state, box)
	_lay_out()


func _lay_out() -> void:
	var pad := HudSize.px(PAD)
	picture.visible = size.x >= HudSize.px(NARROW)
	picture.position = Vector2(pad, pad)
	picture.size = PICTURE * HudSize.factor()
	var left := pad + (picture.size.x + HudSize.px(GAP) if picture.visible else 0.0)
	_words.position = Vector2(left, 0.0)
	_words.size = Vector2(maxf(size.x - left - pad, 1.0), size.y)
