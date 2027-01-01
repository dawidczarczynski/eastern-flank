class_name StaffMapRouteRibbon
extends Node3D
## The route lines of the staff map (TASK-092c; look: docs/design/hud_v4/hud_and_map.html): dashed
## screen-space ribbons (constant pixel width under zoom and tilt, shader staff_map_line) in the
## side's colour lying on the relief, with a dark casing under them. Rebuilt only when the shown
## routes change. The dashes flow while `set_flowing(true)`. The posture is told by the mark at the
## end of the line (StaffMapRouteMarks).

const LINE_PX := 2.5
const CASING_PX := 6.0
const CASING := Color(4 / 255.0, 24 / 255.0, 44 / 255.0, 0.6)
const DASH_ON_PX := 9.0
const DASH_OFF_PX := 5.0
const FLOW_PX_PER_SEC := 19.0
const PRIORITY := 15

var _casing: MeshInstance3D
var _line: MeshInstance3D
var _vertex_count := 0
var _flow := 0.0
var _px_per_unit := 1.0
var _opacity := 1.0


func _init(p_name := "RouteRibbon") -> void:
	name = p_name
	_casing = _node("Casing", CASING, HudSize.px(CASING_PX), PRIORITY)
	_line = _node("Line", Color.WHITE, HudSize.px(LINE_PX), PRIORITY + 1)
	_set_line(&"dash_on_px", HudSize.px(DASH_ON_PX))
	_set_line(&"dash_off_px", HudSize.px(DASH_OFF_PX))
	hide()
	set_process(false)


func _process(delta: float) -> void:
	_flow = fmod(_flow + FLOW_PX_PER_SEC * delta, HudSize.px(DASH_ON_PX + DASH_OFF_PX))
	_each_material(func(m: ShaderMaterial) -> void: m.set_shader_parameter(&"flow_px", _flow))


## HDR gain of the line colour (the casing stays dark): above 1.0 the bloom makes it glow.
func set_glow(gain: float) -> void:
	_set_line(&"glow", gain)


## A thin, faint variant (the alternative-posture line): the line `width_px` wide, its casing a
## little wider.
func set_thin(width_px: float) -> void:
	_set_line(&"width_px", width_px)
	(_casing.material_override as ShaderMaterial).set_shader_parameter(&"width_px", width_px + 1.4)


## Screen pixels per map unit along the ground (the dash pitch stays constant on screen).
func set_scale_px(px_per_unit: float) -> void:
	_px_per_unit = px_per_unit
	_each_material(
		func(m: ShaderMaterial) -> void: m.set_shader_parameter(&"px_per_unit", px_per_unit)
	)


## The dashes flow along the line (only while aiming); false stops them where they are.
func set_flowing(flowing: bool) -> void:
	set_process(flowing)


func is_flowing() -> bool:
	return is_processing()


## Line and casing opacity 0 … 1 (the commit settle).
func set_opacity(opacity: float) -> void:
	_opacity = opacity
	_each_material(func(m: ShaderMaterial) -> void: m.set_shader_parameter(&"opacity", opacity))


## Shows the line through `points` (3D, already on the relief) in `colour`.
func show_line(points: PackedVector3Array, colour: Color) -> void:
	show_lines([points], colour)


## Shows several polylines (the orders of many formations) as one mesh; `opacity` 0 … 1 fades line
## and casing together.
func show_lines(lines: Array, colour: Color, opacity := 1.0) -> void:
	_vertex_count = 0
	for line: PackedVector3Array in lines:
		_vertex_count += line.size()
	var mesh := StaffMapLines.polylines_mesh(lines) if not lines.is_empty() else null
	_casing.mesh = mesh
	_line.mesh = mesh
	set_opacity(opacity)
	_set_line(&"line_color", colour)
	show()


func clear() -> void:
	_vertex_count = 0
	hide()
	set_process(false)


func point_count() -> int:
	return _vertex_count if visible else 0


## Shader parameter `param` (a float) of the line; 0 when it is not set (tests).
func line_parameter(param: StringName) -> float:
	var value: Variant = (_line.material_override as ShaderMaterial).get_shader_parameter(param)
	return float(value) if value != null else 0.0


func _set_line(param: StringName, value: Variant) -> void:
	(_line.material_override as ShaderMaterial).set_shader_parameter(param, value)


func _each_material(apply: Callable) -> void:
	for node: MeshInstance3D in [_casing, _line]:
		apply.call(node.material_override as ShaderMaterial)


func _node(node_name: String, colour: Color, width: float, priority: int) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	node.material_override = StaffMapLines.material(colour, width, priority)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 16384.0
	add_child(node)
	return node
