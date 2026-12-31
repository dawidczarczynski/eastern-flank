class_name StaffMapStrikePage
extends StaffMapRibbonPage
## The Strikes tab (HUD v4, docs/design/hud_v4/hud_and_map.html "strike"): one slot per weapon of
## the side with the number left; the chosen one shows its range, its accuracy and how many fly at
## once, or why it can not be used. Shows StaffMapStrike.means_list and only reports clicks.

signal weapon_picked(id: StringName)
signal salvo_stepped(delta: int)

var _entries: Array[Dictionary] = []
var _chosen: StringName = &""
var _salvo := 1
var _limit := 0
var _left := 0
var _nato := true
var _details := {}  # StringName -> Details


## Beside the chosen weapon: two facts, then the salvo or the reason.
class Details:
	extends HBoxContainer

	const NOTE_WIDTH := 170.0

	var range_fact := StaffMapRibbonPage.fact("", "")
	var accuracy := StaffMapRibbonPage.fact("", "")
	var salvo := HudLabel.plain("", 12, HudColors.ICE, true)
	var fewer := StaffMapRibbonPage.small_button("−")
	var more := StaffMapRibbonPage.small_button("+")
	var note := HudLabel.plain("", 11, HudColors.SOFT, false, NOTE_WIDTH)
	var stepper := HBoxContainer.new()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for part: Array in [[range_fact, accuracy], [stepper, note]]:
			var column := VBoxContainer.new()
			column.mouse_filter = Control.MOUSE_FILTER_IGNORE
			column.alignment = BoxContainer.ALIGNMENT_CENTER
			add_child(column)
			for line: Control in part:
				column.add_child(line)
		for line: Control in [fewer, salvo, more]:
			stepper.add_child(line)
		HudSize.track(self)

	func apply_hud_size() -> void:
		add_theme_constant_override(&"separation", roundi(HudSize.px(16.0)))
		stepper.add_theme_constant_override(&"separation", roundi(HudSize.px(6.0)))


## `entries` of StaffMapStrike.means_list; `limit` 0 = the chosen weapon can not be used.
func show_weapons(
	entries: Array[Dictionary],
	chosen: StringName,
	salvo: int,
	limit: int,
	strikes_left: int,
	is_nato: bool
) -> void:
	var same := _ids(entries) == _ids(_entries) and is_nato == _nato
	_entries = entries
	_chosen = chosen
	_salvo = salvo
	_limit = limit
	_nato = is_nato
	if _left != strikes_left:
		_left = strikes_left
		end_changed.emit()
	if _ribbon == null:
		return
	if same:
		_update()
	else:
		rebuild()


func end_text() -> String:
	return BrigadeBuilderText.counted("STRIKES_LEFT", _left)


func weapon_ids() -> Array:
	return _ids(_entries)


func slot(id: StringName) -> StaffMapWeaponSlot:
	if _ribbon != null:
		for found in _ribbon.slots():
			if (found as StaffMapWeaponSlot).weapon == id:
				return found
	return null


func details(id: StringName) -> Details:
	return _details.get(id)


func slot_chosen(picked: HudRibbonSlot) -> void:
	if not _quiet:
		weapon_picked.emit((picked as StaffMapWeaponSlot).weapon)


func _build() -> void:
	_details.clear()
	for entry in _entries:
		var made := StaffMapWeaponSlot.new()
		made.focus_mode = Control.FOCUS_NONE
		made.weapon = entry["id"]
		var beside := Details.new()
		beside.fewer.pressed.connect(func() -> void: salvo_stepped.emit(-1))
		beside.more.pressed.connect(func() -> void: salvo_stepped.emit(1))
		_details[entry["id"]] = beside
		_ribbon.add_slot(made, beside)
	_update()


func _update() -> void:
	for entry in _entries:
		var id: StringName = entry["id"]
		var shown := slot(id)
		shown.show_weapon(entry, _nato)
		shown.tooltip_text = hint(entry)
		_press(shown, id == _chosen)
		var beside := details(id)
		(beside.range_fact.get_child(0) as Label).text = tr("Range")
		(beside.range_fact.get_child(1) as Label).text = entry["range_text"]
		(beside.accuracy.get_child(0) as Label).text = tr("Accuracy")
		(beside.accuracy.get_child(1) as Label).text = "%d %%" % entry["accuracy"]
		var usable: bool = entry["enabled"] and _left > 0
		beside.stepper.visible = usable
		beside.note.set_ink(HudColors.SOFT if usable else HudColors.WARN_TEXT)
		if not usable:
			var empty: String = entry["empty_text"]
			beside.note.text = empty if empty != "" else tr("No strikes left this turn")
			continue
		var count := _salvo if id == _chosen else 1
		beside.salvo.text = tr("Fire %d at once") % count
		beside.fewer.disabled = count <= 1
		beside.more.disabled = count >= _limit
		beside.note.text = tr("Click a target on the map")


## What the drawing does not say: designation, class, platform, air defence, salvo, real size.
static func hint(entry: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append("%s, %s" % [entry["designation"], String(entry["class_text"]).to_lower()])
	if String(entry["platform"]) != "":
		lines.append(_capital(String(TranslationServer.translate(entry["platform"]))))
	lines.append(_say("For air defence: %s") % entry["intercept_text"])
	lines.append(_say("At most %d at once") % entry["max_salvo"])
	lines.append(", ".join(WeaponBlueprint.labels(entry["id"])))
	return "\n".join(lines)


static func _capital(words: String) -> String:
	return words.left(1).to_upper() + words.substr(1)


static func _say(key: String) -> String:
	return String(TranslationServer.translate(key))


static func _ids(entries: Array[Dictionary]) -> Array:
	return entries.map(func(entry: Dictionary) -> Variant: return entry["id"])
