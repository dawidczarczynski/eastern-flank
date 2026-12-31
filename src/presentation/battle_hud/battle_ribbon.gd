class_name BattleRibbon
extends HudRibbon
## The ribbon of the battle (TASK-346d): shows a BattleRibbonModel and reports clicks. It is made
## or drawn again only when the model differs from the one it shows.

signal unit_chosen(id: int)
signal end_turn_pressed
signal place_rest_pressed

const WEAPON_KEY := "WEAPON_"

var end_turn := HudButton.new("", HudButton.Kind.MAIN)
## "Place for me", only while the units are placed.
var place_rest := HudButton.new("", HudButton.Kind.PLAIN)
var _count := HudMapText.new("", 12, HudColors.SOFT)
var _points := HudMapText.new("", 11, HudColors.ICE)
var _model := {}
var _facts := {}  # slot key -> UnitDetails
var _redraws := 0


## Weapon, attack and defence, move left and range beside the chosen slot; the units of a platoon
## as small numbered buttons before them.
class UnitDetails:
	extends HBoxContainer

	signal member_pressed(id: int)

	const ROWS := 2

	var members := GridContainer.new()
	var weapon := HudMapText.new("", 12, HudColors.ICE, true)
	var values := HudMapText.new("", 11, HudColors.SOFT)
	var move := HudMapText.new("", 12, HudColors.ICE, true)
	var bar := HudValueBar.new()
	var reach := HudMapText.new("", 12, HudColors.SOFT)
	var _columns: Array[VBoxContainer] = []
	var _move_row := HBoxContainer.new()
	var _shown: Array = []

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		members.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(members)
		_move_row.add_child(move)
		_move_row.add_child(bar)
		for rows: Array in [[weapon, values], [_move_row, reach]]:
			var column := VBoxContainer.new()
			column.alignment = BoxContainer.ALIGNMENT_CENTER
			column.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for part: Control in rows:
				part.mouse_filter = Control.MOUSE_FILTER_IGNORE
				if part is HudMapText:
					(part as HudMapText).outlined = false
				column.add_child(part)
			add_child(column)
			_columns.append(column)
		move.outlined = false
		HudSize.track(self)

	func apply_hud_size() -> void:
		add_theme_constant_override(&"separation", roundi(HudSize.px(16.0)))
		_move_row.add_theme_constant_override(&"separation", roundi(HudSize.px(7.0)))
		for way: StringName in [&"h_separation", &"v_separation"]:
			members.add_theme_constant_override(way, roundi(HudSize.px(3.0)))
		for column in _columns:
			column.add_theme_constant_override(&"separation", roundi(HudSize.px(3.0)))

	func show_members(list: Array, selected: int) -> void:
		members.visible = list.size() > 1
		var ids := list.map(func(m: Dictionary) -> int: return m["id"])
		if ids != _shown:
			_shown = ids
			for child in members.get_children():
				members.remove_child(child)
				child.queue_free()
			members.columns = maxi(1, list.size() if list.size() <= 3 else ceili(list.size() / 2.0))
			for member: Dictionary in list:
				var button := HudButton.new(member["label"], HudButton.Kind.PLAIN, true)
				button.focus_mode = Control.FOCUS_NONE
				button.pressed.connect(func() -> void: member_pressed.emit(member["id"]))
				members.add_child(button)
		for i in list.size():
			var button := members.get_child(i) as HudButton
			button.set_pressed_no_signal(list[i]["id"] == selected)
			button.modulate.a = HudRibbonSlot.DISABLED_ALPHA if list[i]["spent"] else 1.0

	func show_facts(facts: Dictionary) -> void:
		for column in _columns:
			column.visible = not facts.is_empty()
		if facts.is_empty():
			return
		weapon.text = tr(WEAPON_KEY + String(facts["type"]).to_upper())
		values.text = tr("Attack %d, defense %d") % [facts["attack"], facts["defense"]]
		move.text = "%s %d m" % [tr("Move"), facts["move_m"]]
		bar.value = facts["move_share"]
		reach.text = "%s %s" % [tr("Range"), facts["range"]]


func _init(with_blur := BLUR) -> void:
	super(with_blur)
	name = "BattleRibbon"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var texts := VBoxContainer.new()
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for text: HudMapText in [_count, _points]:
		text.outlined = false
		texts.add_child(text)
	add_to_end(texts)
	place_rest.focus_mode = Control.FOCUS_NONE
	place_rest.pressed.connect(func() -> void: place_rest_pressed.emit())
	place_rest.hide()
	add_to_end(place_rest)
	end_turn.focus_mode = Control.FOCUS_NONE
	end_turn.pressed.connect(func() -> void: end_turn_pressed.emit())
	add_to_end(end_turn)


## Shows `model` (BattleRibbonModel.build); nothing happens when it equals the one shown.
func show_model(model: Dictionary) -> void:
	if model == _model:
		return
	_redraws += 1
	var before: Array = _model.get("slots", [])
	_model = model
	var list: Array = model["slots"]
	if _keys(before) != _keys(list):
		_build(list)
	var facts: Dictionary = model["selected"]
	var all := slots()
	for i in list.size():
		var data: Dictionary = list[i]
		var slot := all[i]
		slot.caption = data["name"]
		slot.spent = data["spent"]
		slot.set_strength(data["lit"], data["dots"])
		slot.tooltip_text = data["name"]
		var details: UnitDetails = _facts[data["key"]]
		details.show_members(data["members"], model.get("picked", facts.get("id", -1)))
		details.show_facts(facts if data["chosen"] else {})
		if slot.button_pressed != data["chosen"]:
			slot.button_pressed = data["chosen"]
			if data["chosen"]:
				reveal(slot)
	_show_counts(model)


func _show_counts(model: Dictionary) -> void:
	var counts: Vector2i = model["can_act"]
	_count.text = tr("%d of %d can act") % [counts.x, counts.y]
	place_rest.visible = model.get("deploying", false)
	if model.get("deploying", false):
		_count.text = tr("Still to place: %d") % counts.x if counts.x > 0 else tr("All in place")
	var points: Vector2i = model["points"]
	_points.visible = points.y >= 0
	_points.text = tr("Commands left: %d of %d") % [points.x, points.y]


func count_text() -> String:
	return _count.text


func points_text() -> String:
	return _points.text if _points.visible else ""


## The model shown now.
func model() -> Dictionary:
	return _model


## The texts are set again in the current language.
func refresh_texts() -> void:
	_model = {}


## How often the ribbon took a new model (tests: only when the data changed).
func redraws() -> int:
	return _redraws


func details(key: String) -> UnitDetails:
	return _facts.get(key)


## Marks no unit, without looking at the state again (while events play it is ahead).
func release() -> void:
	if _model.is_empty() or (_model["selected"] as Dictionary).is_empty():
		return
	var model := _model.duplicate(true)
	model["selected"] = {}
	for slot: Dictionary in model["slots"]:
		slot["chosen"] = false
	show_model(model)


func _build(list: Array) -> void:
	clear_slots()
	_facts.clear()
	for data: Dictionary in list:
		var slot := HudRibbonSlot.for_unit(data["name"], data["type"], _model["nato"])
		slot.focus_mode = Control.FOCUS_NONE
		var key: String = data["key"]
		slot.copies = clampi((data["ids"] as Array).size(), 1, HudRibbonSlot.MAX_COPIES)
		slot.pressed.connect(_on_slot_pressed.bind(key))
		var details_box := UnitDetails.new()
		details_box.member_pressed.connect(func(id: int) -> void: unit_chosen.emit(id))
		_facts[key] = details_box
		add_slot(slot, details_box)


func _on_slot_pressed(key: String) -> void:
	for i in (_model["slots"] as Array).size():
		var data: Dictionary = _model["slots"][i]
		if data["key"] == key:
			# The picture follows the game's selection, which may refuse the click.
			slots()[i].set_pressed_no_signal(data["chosen"])
			slots()[i].apply_hud_size()
			unit_chosen.emit(data["next"])
			return


static func _keys(list: Array) -> Array:
	return list.map(
		func(s: Dictionary) -> Array: return [s["key"], s["type"], (s["ids"] as Array).size()]
	)
