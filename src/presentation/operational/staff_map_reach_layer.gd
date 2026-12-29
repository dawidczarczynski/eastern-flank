class_name StaffMapReachLayer
extends Node3D
## The T+1 reach contour of the staff map (TASK-155, order_lines_analysis.md decision 5): while an
## own formation is armed, a thin line around the hexes it can end one march turn on
## (`OperationalRoutes.reach` with the march budget – whatever posture is picked, the contour is
## always the march one). Outer boundary only (`FrontLine.outline`), smoothed like the front line,
## 1.5 px under any zoom, below the counters and the order lines, ignores the mouse, read-only
## (rule 3).
##
## Work happens only when something changed: `refresh` compares a signature of the armed
## formation and the formations on the map – never per frame while the camera rests and the
## simulation stands.

const WIDTH_PX := 1.5
const ALPHA := 0.7
const PRIORITY_LINE := 15
const POSTURE := &"march"
const ROUND_POINTS := 9  # HUD v4: outline points averaged to each side

var _relief: StaffMapRelief
var _palette: StaffMapPalette
var _line: MeshInstance3D
var _fill: MeshInstance3D  # HUD v4 only
var _top := Vector3.INF
var _signature := ""
var _reach: Dictionary = {}
var _rebuilds := 0


func _init(relief: StaffMapRelief, palette: StaffMapPalette) -> void:
	name = "ReachContour"
	_relief = relief
	_palette = palette
	_line = MeshInstance3D.new()
	_line.name = "Line"
	var colour := StaffMapFormations.side_colour(palette, 0)
	colour.a = ALPHA
	_line.material_override = StaffMapLines.material(
		colour, WIDTH_PX, PRIORITY_LINE, palette.glow_orders if palette.glow_enabled else 1.0
	)
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line.extra_cull_margin = 16384.0
	add_child(_line)
	visible = false
	if palette.hud_v4:
		_fill = MeshInstance3D.new()
		_fill.name = "Fill"
		_fill.material_override = _fill_material()
		_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fill.extra_cull_margin = 16384.0
		add_child(_fill)


## Shows the contour of `formation` (null or `shown` false hides it) and recomputes it only when
## the armed formation or the formations on the map changed since the last call.
func refresh(state: OperationalState, formation: Formation, shown: bool) -> void:
	var armed := formation != null and shown
	visible = armed
	if not armed:
		return
	if _fill != null:
		_colour_side(formation.owner_id)
	var signature := _signature_of(state, formation)
	if signature == _signature:
		return
	_signature = signature
	_rebuilds += 1
	var posture := OperationalPosture.find(POSTURE)
	if posture == null:
		_reach = {}
	else:
		_reach = OperationalRoutes.reach(
			state, formation, OperationalOrders.budget(formation, posture)
		)
	if _fill != null:
		_draw_area(formation.coord)
		return
	var draped: Array = []
	for loop: PackedVector2Array in FrontLine.outline(_reach):
		var points := PackedVector3Array()
		for p in FrontLine.smooth(loop):
			points.append(_relief.surface_point(p))
		draped.append(points)
	_line.mesh = StaffMapLines.polylines_mesh(draped)


func _colour_side(owner_id: int) -> void:
	var side := StaffMapFormations.side_colour(_palette, owner_id)
	var line := _line.material_override as ShaderMaterial
	line.set_shader_parameter(&"line_color", Color(side, ALPHA))
	(_fill.material_override as StandardMaterial3D).albedo_color = (
		HudColors.REACH if owner_id == 0 else Color(HudColors.RUSSIA, HudColors.REACH.a * 0.7)
	)


## HUD v4: one filled area with a round outline (the hexes under it are only the rule).
func _draw_area(from: Vector2i) -> void:
	var area_hexes := _reach.duplicate()
	area_hexes[from] = 0  # its own place is no hole in the area
	var draped: Array = []
	var vertices := PackedVector3Array()
	_top = Vector3.INF
	for loop: PackedVector2Array in FrontLine.outline(area_hexes):
		var area := rounded(loop)
		if Geometry2D.is_polygon_clockwise(area):
			continue  # a hole (a lake, another formation): too small to matter in a round area
		var points := PackedVector3Array()
		for p in area:
			points.append(_relief.surface_point(p))
			if points[-1].z < _top.z:
				_top = points[-1]
		draped.append(points)
		for index in Geometry2D.triangulate_polygon(area.slice(0, area.size() - 1)):
			vertices.append(points[index])
	_line.mesh = StaffMapLines.polylines_mesh(draped)
	var mesh := ArrayMesh.new()
	if not vertices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_fill.mesh = mesh


## The northernmost point of the outline (the caption stands there); Vector3.INF without an area.
func top_point() -> Vector3:
	return _top


## `loop` (closed, hex corners) as a round line: each point is the mean of its surroundings along
## the line, so single hexes no longer show.
static func rounded(loop: PackedVector2Array) -> PackedVector2Array:
	var line := FrontLine.smooth(loop, 1)
	var n := line.size() - 1  # the last point repeats the first
	@warning_ignore("integer_division")
	var reach := mini(ROUND_POINTS, n / 6)
	if reach < 1:
		return line
	for _pass in 2:
		var out := PackedVector2Array()
		var sum := Vector2.ZERO
		for k in range(-reach, reach + 1):
			sum += line[posmod(k, n)]
		for i in n:
			out.append(sum / (2 * reach + 1))
			sum += line[(i + reach + 1) % n] - line[posmod(i - reach, n)]
		out.append(out[0])
		line = out
	return line


static func _fill_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = HudColors.REACH
	material.render_priority = PRIORITY_LINE - 1
	return material


## Number of recomputations so far (tests: nothing recomputes without a change).
func rebuild_count() -> int:
	return _rebuilds


## Hex -> move points of the last contour (tests).
func reach() -> Dictionary:
	return _reach


static func _signature_of(state: OperationalState, formation: Formation) -> String:
	var parts := PackedStringArray(
		[str(formation.id), str(formation.readiness), str(state.turn), str(state.current_player)]
	)
	for f in state.formations:
		parts.append("%d:%d,%d" % [f.owner_id, f.coord.x, f.coord.y])
	return "|".join(parts)
