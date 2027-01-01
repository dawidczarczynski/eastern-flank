extends SceneTree
## Several battles in one process (TASK-329, tools/memory_loop.sh): loads the battle, lets it run a
## moment, leaves it for an empty scene and prints the memory after each step. A battle gives back
## what it took when the `left` rows stay level after the first one (which fills the caches).
##   MEMORY_LOOP=<scenario>[,<scenario>…]  the battles in order (default suwalki_battle x 4)
##   MEMORY_DETAIL=1  at the end lists what outlived the battle before the last and does not belong
##                    to the last one: the leaks, each with the way it was reached in its battle

const BATTLE := "res://scenes/battle/battle.tscn"
## Frames a battle is shown, and frames the empty scene waits for the render thread to free things.
const SHOWN_FRAMES := 90
const LEFT_FRAMES := 30

var _names: PackedStringArray
var _index := 0
var _battle: Node
var _frames := 0
var _detail := OS.get_environment("MEMORY_DETAIL") == "1"
var _seen: Array[Dictionary] = []  # per battle: instance id -> path of the object


func _initialize() -> void:
	var list := OS.get_environment("MEMORY_LOOP")
	if list == "":
		list = "suwalki_battle,suwalki_battle,suwalki_battle,suwalki_battle"
	_names = list.split(",")
	root.gui_disable_input = true
	_report("start")
	_open()


func _open() -> void:
	BattleOptions.menu_choice = _names[_index]
	_battle = (load(BATTLE) as PackedScene).instantiate()
	root.add_child(_battle)
	_frames = 0


func _process(_delta: float) -> bool:
	if _battle != null and not bool(_battle.get("is_built")):
		return false
	_frames += 1
	if _battle != null and _frames >= SHOWN_FRAMES:
		_report("shown")
		if _detail and _index >= _names.size() - 2:
			_seen.append(_walk(_battle))
		_battle.free()
		_battle = null
		_frames = 0
	elif _battle == null and _frames >= LEFT_FRAMES:
		_report("left")
		_index += 1
		if _index >= _names.size():
			_list_leaks()
			return true
		_open()
	return false


func _report(step: String) -> void:
	var mega := 1048576.0
	print(
		(
			(
				"MEMORY %d %-15s %-5s video %5.0f MB  textures %5.0f  buffers %5.0f  ram %5.0f"
				+ "  objects %d  resources %d  orphans %d"
			)
			% [
				_index + 1,
				_names[_index],
				step,
				Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / mega,
				Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / mega,
				Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / mega,
				Performance.get_monitor(Performance.MEMORY_STATIC) / mega,
				int(Performance.get_monitor(Performance.OBJECT_COUNT)),
				int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
				int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
			]
		)
	)


## Every object reachable from `from` through children, properties, arrays and dictionaries.
func _walk(from: Object) -> Dictionary:
	var found := {from.get_instance_id(): "battle"}
	var open: Array = [[from, "battle"]]
	while not open.is_empty():
		var entry: Array = open.pop_back()
		var value: Variant = entry[0]
		var path: String = entry[1]
		if value is Object:
			if value is Node:
				for child: Node in (value as Node).get_children(true):
					_note(child, "%s/%s" % [path, child.name], found, open)
			for property in (value as Object).get_property_list():
				if property["type"] in [TYPE_OBJECT, TYPE_ARRAY, TYPE_DICTIONARY]:
					_note(value.get(property["name"]), path + "." + property["name"], found, open)
		elif value is Array:
			for item: Variant in value:
				_note(item, path + "[]", found, open)
		elif value is Dictionary:
			for key: Variant in value:
				_note(key, path + "{key}", found, open)
				_note(value[key], path + "{}", found, open)
	return found


func _note(value: Variant, path: String, found: Dictionary, open: Array) -> void:
	if value is Object:
		if not is_instance_valid(value) or found.has((value as Object).get_instance_id()):
			return
		found[(value as Object).get_instance_id()] = path
		open.append([value, path])
	elif (value is Array and not (value as Array).is_typed()) or value is Dictionary:
		if path.count("{}") + path.count("[]") < 12:
			open.append([value, path])
	elif value is Array and (value as Array).get_typed_builtin() == TYPE_OBJECT:
		open.append([value, path])


func _list_leaks() -> void:
	if _seen.size() < 2:
		return
	var lines := {}
	for id: int in _seen[0]:
		if _seen[1].has(id) or not is_instance_id_valid(id):
			continue
		var object := instance_from_id(id)
		var script := object.get_script() as Script
		var name := object.get_class()
		if script != null:
			name += ":" + (script.get_global_name() if script.get_global_name() != &"" else "?")
		if object is Texture2D:
			name += " %s" % (object as Texture2D).get_size()
		var line := "LEAK %s  %s" % [name, _seen[0][id]]
		lines[line] = int(lines.get(line, 0)) + 1
	for line: String in lines:
		print("%s  x%d" % [line, lines[line]])
	print("LEAKS %d kinds of %d objects walked" % [lines.size(), _seen[0].size()])
