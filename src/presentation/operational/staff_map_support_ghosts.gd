class_name StaffMapSupportGhosts
extends Control
## Outside support on its way (TASK-121): the frame of a formation symbol (HudUnitSymbol) with a
## dashed outline on its stem at the entry hex, the number of formations in it and a caption beside
## it ("in 3 turns", amber "waiting – Belarus closed"). Screen-space like the symbols; StaffMap
## calls layout() when the camera moved and refresh() after every event. When the package arrives
## the real symbols appear and the ghost goes. Reads only (StaffMapSupportModel.ghosts).

const DASH := 3.0
const TEXT_SIZE := 11
const NAME_GAP := 6.0

var _ghosts: Array[Dictionary] = []
var _nodes: Array[Ghost] = []
var _nato := true


## One ghost marker.
class Ghost:
	extends Control

	var nato := true
	var count := 1
	var caption := ""
	var waiting := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED

	func _draw() -> void:
		var k := HudSize.factor()
		var side := HudColors.side(nato)
		var head := Vector2(0.0, -StaffMapSymbolSpread.LIFT * k)
		var outline := PackedVector2Array()
		var right := 0.0
		for point in HudUnitSymbol.frame(true):
			outline.append(head + point * k)
			right = maxf(right, point.x * k)
		var foot := head + Vector2(0.0, outline[2].y - head.y)
		draw_line(foot, Vector2.ZERO, Color(side, 0.8), maxf(1.0, k), true)
		draw_circle(Vector2.ZERO, 2.0 * k, side, true, -1.0, true)
		draw_colored_polygon(outline, Color(side, 0.15))
		for i in outline.size():
			var next := outline[(i + 1) % outline.size()]
			draw_dashed_line(outline[i], next, side, HudPaint.stroke(1.3), DASH * k, true, true)
		var baseline := HudPaint.centred_baseline(head.y, TEXT_SIZE, true)
		HudPaint.text(
			self,
			Vector2(head.x, baseline),
			"+%d" % count,
			TEXT_SIZE,
			side,
			true,
			HudPaint.Align.CENTER
		)
		var beside := Vector2(right + NAME_GAP * k, HudPaint.centred_baseline(head.y, TEXT_SIZE))
		var ink := HudColors.WARN_TEXT if waiting else HudColors.ICE
		HudPaint.text(self, beside, caption, TEXT_SIZE, ink)


func _init() -> void:
	name = "SupportGhosts"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## The side the support is for.
func set_nato(nato: bool) -> void:
	_nato = nato


## The ghosts shown (see StaffMapSupportModel.ghosts), rebuilt on every call.
func show_ghosts(ghosts: Array[Dictionary]) -> void:
	_ghosts = ghosts
	for node in _nodes:
		remove_child(node)
		node.queue_free()
	_nodes.clear()
	for ghost in _ghosts:
		var node := Ghost.new()
		node.name = "Ghost_" + String(ghost["package"])
		node.nato = _nato
		node.count = ghost["count"]
		node.caption = ghost["text"]
		node.waiting = ghost["waiting"]
		add_child(node)
		_nodes.append(node)


func ghosts() -> Array[Dictionary]:
	return _ghosts


func count() -> int:
	return _nodes.size()


## Puts every ghost on its entry hex; `project` maps a hex to a screen position.
func layout(project: Callable) -> void:
	var view_rect := Rect2(-1e5, -1e5, 2e5, 2e5)
	if is_inside_tree():
		view_rect = get_viewport_rect().grow(HudSize.px(160.0))
	for i in _nodes.size():
		var at: Vector2 = project.call(_ghosts[i]["coord"])
		_nodes[i].visible = view_rect.has_point(at)
		_nodes[i].position = at.round()
