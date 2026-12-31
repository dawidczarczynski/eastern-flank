extends RefCounted
## States of the brigade builder for tools/screenshot.sh (TASK-345c):
## SCREENSHOT_SCENE=menu SCREENSHOT_SHOTS=brigade:<state>[;<HUD size>],... (see the header of
## tools/screenshot.gd). The builder is opened from the menu as in play, with a throw-away folder
## of saved brigades.

const DIR := "user://screenshot_brigades"
const STATES: Array[String] = [
	"empty",
	"filled",
	"drag",
	"replace",
	"out",
	"over",
	"russia",
	"open",
	"delete",
	"ask",
	"taken",
	"broken",
	"fight",
	"leave",
]


## Opens the builder of `menu` in `state`; false for an unknown one. The caller lets it settle.
static func apply(menu: Node, state: String) -> bool:
	if not state in STATES:
		return false
	_clear()
	menu.call("close_builder")
	menu.set("brigade_dir", DIR)
	menu.call("show_page", "brigades")
	var russia := state == "russia"
	menu.call("open_builder", &"russia" if russia else &"poland")
	var screen := menu.get("builder") as BrigadeBuilderScreen
	if state == "fight":
		screen.can_fight = true
	if state == "empty":
		return true
	_fill(screen, russia)
	if state == "over":  # 340 of 350 points
		for id: StringName in [&"rosomak", &"m1a2_sepv3", &"k9_thunder"]:
			screen.model.add(id)
		screen.refresh()
	if state in ["open", "delete", "broken"]:
		_save_some()
	match state:
		"ask":
			screen.save()
		"taken":
			_save_some()
			screen.save_as("Suwałki Guard")
		"leave":
			screen.leave()
		"open":
			screen.open_list()
		"delete":
			screen.open_list()
			screen.panel.ask_delete(screen.model.saved()[0]["path"])
		"broken":
			for entry in screen.model.saved():
				var template: BrigadeTemplate = entry["template"]
				if template != null and template.name == "Old Guard":
					screen.model.load_saved(entry["path"])
			screen.refresh()
		"drag", "replace", "out", "over":
			_drag.call_deferred(screen, state)
	return true


## Once the slots are laid out: a unit held over one of them.
static func _drag(screen: BrigadeBuilderScreen, state: String) -> void:
	await screen.get_tree().process_frame
	await screen.get_tree().process_frame
	var id := &"rosomak" if state == "over" else &"m1a2_sepv3"
	if state == "replace":
		id = &"rosomak"
	var from := Vector2i(0, 4) if state == "out" else BrigadeBuilderModel.NOWHERE
	var target := {"drag": Vector2i(0, 6), "replace": Vector2i(0, 4), "over": Vector2i(0, 8)}
	var control: Control = (
		screen.unit_rows[&"k9_thunder"] if state == "out" else screen.slots[target[state]]
		as Control
	)
	var at := control.get_global_rect().get_center()
	screen.press(id, from, Vector2.ZERO)
	screen.drag_to(at)


static func _fill(screen: BrigadeBuilderScreen, russia: bool) -> void:
	var counts := (
		{&"btr_82a": 3, &"t72b3": 4, &"2s19_msta_s": 2, &"bm27_uragan": 1}
		if russia
		else {&"rosomak": 3, &"m1a2_sepv3": 3, &"k9_thunder": 1, &"homar_k": 1}
	)
	for id: StringName in counts:
		for i in counts[id]:
			screen.model.add(id)
	if screen.model.points() > 0 and not russia:
		screen.model.name = "Suwałki Guard"
	else:
		screen.model.name = "Northern Fist"
	screen.model.selected = &"t72b3" if russia else &"m1a2_sepv3"
	screen.refresh()


static func _save_some() -> void:
	_write("Suwałki Guard", {&"rosomak": 3, &"m1a2_sepv3": 5, &"k9_thunder": 2})
	_write("Iron Bridge", {&"rosomak": 4, &"m1a2_sepv3": 3})
	_write("Old Guard", {&"m1a2_sepv3": 8, &"rosomak": 1, &"k9_thunder": 1})
	var file := FileAccess.open(DIR + "/brigade_9.json", FileAccess.WRITE)
	file.store_string("{")
	file.close()


static func _write(brigade_name: String, counts: Dictionary) -> void:
	if BrigadeStore.name_taken(brigade_name, DIR):
		return
	var brigade := Brigade.create(&"poland")
	var rules := BrigadeRules.shipped()
	for id: StringName in counts:
		var row := rules.row_index(rules.find(id).row)
		for i in counts[id]:
			brigade.rows[row][brigade.rows[row].find(Brigade.EMPTY)] = id
	BrigadeStore.save(BrigadeTemplate.create(brigade_name, brigade), DIR)


static func _clear() -> void:
	var access := DirAccess.open(DIR)
	if access != null:
		for file in access.get_files():
			access.remove(file)
