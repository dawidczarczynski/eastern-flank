class_name DeploymentSymbols
extends Control
## The symbol of every platoon on the map while the units are placed (TASK-359,
## docs/design/hud_v4/deployment.html): the battle's unit symbol with the platoon's name over the
## middle of its vehicles, which carry none of their own meanwhile. Ice = in hand or its slot is
## pointed at. Ignores the mouse; the owner asks `hit`.

const STEM := HudUnitSymbol.STEM + 3.0
const NAME_AT := 17.0  # px from the middle of the frame

## Where the words at the cursor are (empty: nowhere): a name under them is not drawn.
var words_box := Rect2()
var _nato := true
var _project: Callable  # (Vector3) -> Vector2, INF behind the camera
var _marks: Array[Dictionary] = []  # {"key", "glyph", "name", "at" (Vector3), "lit"}


func _init() -> void:
	name = "DeploymentSymbols"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func setup(nato: bool, project: Callable) -> void:
	_nato = nato
	_project = project


func show_marks(marks: Array[Dictionary]) -> void:
	_marks = marks
	queue_redraw()


func marks() -> Array[Dictionary]:
	return _marks


## The key of the platoon whose symbol or name is at screen point `at`; "" when there is none.
func hit(at: Vector2) -> String:
	var best := ""
	var nearest := -INF
	for spot in _spots():
		if (spot["box"] as Rect2).has_point(at) and (spot["foot"] as Vector2).y > nearest:
			nearest = (spot["foot"] as Vector2).y
			best = spot["mark"]["key"]
	return best


## Where the symbols are now; those further from the camera make room for the nearer ones.
func _spots() -> Array[Dictionary]:
	var k := HudSize.factor()
	var spots: Array[Dictionary] = []
	var boxes: Array[Rect2] = []
	var depths: Array[float] = []
	for mark in _marks:
		var foot: Vector2 = _project.call(mark["at"])
		if not foot.is_finite():
			continue
		var frame := HudUnitSymbol.OWN * k
		var box := Rect2(foot - Vector2(frame.x * 0.5, STEM * k + frame.y * 0.5), frame)
		box.size.x = frame.x * 0.5 + NAME_AT * k + HudPaint.text_width(mark["name"], 11)
		if box.position.x < HudSize.px(DeploymentList.WIDTH):
			continue  # under the list
		spots.append({"mark": mark, "foot": foot, "box": box})
		boxes.append(box.grow(2.0 * k))
		depths.append(-foot.y)
	var shifts := UnitLabel.overlap_shifts(boxes, depths)
	for i in spots.size():
		var box: Rect2 = spots[i]["box"]
		box.position.y -= shifts[i]
		spots[i]["box"] = box
	return spots


func _draw() -> void:
	var k := HudSize.factor()
	var side := HudColors.side(_nato)
	for spot in _spots():
		var mark: Dictionary = spot["mark"]
		var box: Rect2 = spot["box"]
		var centre := box.position + HudUnitSymbol.OWN * k * 0.5
		var foot: Vector2 = spot["foot"]
		draw_line(Vector2(centre.x, box.end.y), foot, Color(side, 0.8), maxf(1.0, k), true)
		draw_circle(foot, 2.0 * k, side, true, -1.0, true)
		HudUnitSymbol.draw_mark(self, centre, _nato, true, mark["glyph"], 0, 0, mark["lit"])
		if words_box.has_area() and words_box.intersects(box):
			continue
		var ink := Color.WHITE if _nato else HudColors.RUSSIA_TEXT
		var at := Vector2(centre.x + NAME_AT * k, HudPaint.centred_baseline(centre.y, 11))
		HudPaint.text(self, at, mark["name"], 11, ink)
