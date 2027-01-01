class_name BattleRibbon
extends HudRibbon
## The ribbon of the battle (TASK-361, docs/design/hud_v4/battle_ribbon.html, variant A): the chosen
## platoon at the left, the whole brigade as tiles, Next and End turn at the right. Shows a
## BattleRibbonModel and reports clicks; drawn again only when the model differs from the one it
## shows. It chooses whole groups only.

signal group_chosen(key: String)
## The cursor is on the tile of `key` (on) or left it.
signal group_pointed_at(key: String, on: bool)
signal leave_pressed
signal end_turn_pressed

const TURN_WIDTH := 296.0
const TURN_PAD := 14.0

var chosen := BattleRibbonChosen.new()
var tiles := BattleRibbonTiles.new()
## The main button while a group can act, then End turn is.
var next := HudButton.new("", HudButton.Kind.MAIN)
var end_turn := HudButton.new("", HudButton.Kind.PLAIN)
var _turn := MarginContainer.new()
var _buttons := HBoxContainer.new()
var _count := HudMapText.new("", 11, HudColors.SOFT)
var _points := HudMapText.new("", 11, HudColors.ICE)
var _model := {}
var _redraws := 0


func _init(with_blur := BLUR) -> void:
	super(with_blur)
	name = "BattleRibbon"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_scroll.hide()
	_row.add_child(chosen)
	_row.move_child(chosen, 0)
	_row.add_child(tiles)
	_row.move_child(tiles, 1)
	_row.add_theme_constant_override(&"separation", 0)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for text: HudMapText in [_points, _count]:
		text.outlined = false
		column.add_child(text)
	next.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for button: HudButton in [next, end_turn]:
		button.focus_mode = Control.FOCUS_NONE
		_buttons.add_child(button)
	column.add_child(_buttons)
	_turn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_turn.add_child(column)
	add_to_end(_turn)
	next.pressed.connect(_on_next_pressed)
	end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	chosen.leave_pressed.connect(func() -> void: leave_pressed.emit())
	tiles.chosen.connect(func(key: String) -> void: group_chosen.emit(key))
	tiles.pointed_at.connect(func(key: String, on: bool) -> void: group_pointed_at.emit(key, on))
	resized.connect(_share_room)
	apply_hud_size()


func apply_hud_size() -> void:
	super()
	_row.offset_left = 0.0
	_row.offset_right = 0.0
	if next == null:  # called by the base class before this one is made
		return
	_turn.custom_minimum_size.x = HudSize.px(TURN_WIDTH)
	for side: StringName in [&"margin_left", &"margin_right"]:
		_turn.add_theme_constant_override(side, roundi(HudSize.px(TURN_PAD)))
	_buttons.add_theme_constant_override(&"separation", roundi(HudSize.px(8.0)))
	_share_room()


## Shows `model` (BattleRibbonModel.build); nothing happens when it equals the one shown.
func show_model(model: Dictionary) -> void:
	if model == _model:
		return
	_redraws += 1
	_model = model
	tiles.show_tiles(model["tiles"], model["nato"])
	chosen.show_chosen(model["chosen"], model["nato"])
	_show_turn()
	_share_room()


func _show_turn() -> void:
	var acting: int = _model["can_act"]
	var words := tr("Everyone is done")
	if acting > 0:
		words = tr("Still to act: %d") % acting
		if _model["can_fire"] > 0:
			words += ", " + tr("can fire: %d") % _model["can_fire"]
	_count.text = words
	var points: Vector2i = _model["points"]
	_points.visible = points.y >= 0
	_points.text = tr("Commands left: %d of %d") % [points.x, points.y]
	next.visible = acting > 0
	set_enabled(not end_turn.disabled)
	next.text = tr("Next")
	if _model["next_words"] != "":
		next.text += ": " + _model["next_words"]
	var kind := HudButton.Kind.PLAIN if acting > 0 else HudButton.Kind.MAIN
	if end_turn.kind != kind:
		end_turn.kind = kind
		end_turn.apply_hud_size()
	end_turn.size_flags_horizontal = (Control.SIZE_FILL if acting > 0 else Control.SIZE_EXPAND_FILL)


## Whether the player may act now.
func set_enabled(on: bool) -> void:
	end_turn.disabled = not on
	next.disabled = not on or _model.get("next", "") == ""
	chosen.leave.disabled = not on


## The tiles take what the ends leave; when that is too little the chosen group gives some.
func _share_room() -> void:
	var rest := size.x - HudSize.px(TURN_WIDTH)
	chosen.narrow = tiles.is_tight(rest - HudSize.px(BattleRibbonChosen.WIDTH))


func _on_next_pressed() -> void:
	if not _model.is_empty() and _model["next"] != "":
		group_chosen.emit(_model["next"])


func count_text() -> String:
	return _count.text


func points_text() -> String:
	return _points.text if _points.visible else ""


## The model shown now.
func model() -> Dictionary:
	return _model


## The texts are set again in the current language with the next model.
func refresh_texts() -> void:
	_model = {}
	end_turn.text = tr("End turn")
	end_turn.tooltip_text = tr("Key %s") % "Enter"
	next.tooltip_text = "%s\n%s" % [tr("TIP_NEXT_PLATOON"), tr("Key %s") % "Tab"]
	chosen.refresh_texts()


## How often the ribbon took a new model (tests: only when the data changed).
func redraws() -> int:
	return _redraws


## Marks no group, without looking at the state again (while events play it is ahead).
func release() -> void:
	if _model.is_empty() or (_model["chosen"] as Dictionary).is_empty():
		return
	var released := _model.duplicate(true)
	released["chosen"] = {}
	for tile: Dictionary in released["tiles"]:
		tile["chosen"] = false
	show_model(released)
