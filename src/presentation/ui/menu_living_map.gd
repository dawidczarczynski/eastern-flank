class_name MenuLivingMap
extends Control
## The moving map behind the main menu (TASK-346i, docs/design/hud_v4/main_menu.html): the theatre
## picture seen tilted, with brigades, routes with a light running along them, and rockets. What is
## on it comes from MenuMapData; it shows no saved or running campaign.

const SHADER := preload("res://assets/shaders/menu_map.gdshader")
## The moment that stands still when the background does not move.
const STILL_TIME := 12.0
const LONGEST_STEP := 0.05  # s; a hitch does not make the map jump
const LANE_WIDTH := 4.0
const DASH := Vector2(16, 27)  # length and step, picture pixels
const LIGHT_SPEED := 46.0  # picture pixels per second
const LIGHT_APART := 130.0
const LIGHT := Vector2(28, 8)
const ROCKET_WIDTH := 5.0
const ROCKET_HEIGHT := 0.3  # top of the arc, share of the way
const ROCKET_TAIL := 0.25
const ROCKET_STEPS := 20
const FLIGHT_TIME := 1.9
const BLAST_TIME := 0.9  # of a flight time
const BLAST := Vector2(100, 6)  # radius and line width
const BLAST_START := 0.14
const RING_STEPS := 40
const NATO_BOX := Vector2(26, 17)
const NATO_STEM := 22.0
const RUSSIA_BOX := 18.0
const RUSSIA_STEM := 17.0
const NATO_FILL := Color(16 / 255.0, 66 / 255.0, 120 / 255.0, 0.92)
const RUSSIA_FILL := Color(104 / 255.0, 28 / 255.0, 24 / 255.0, 0.92)
const NAME_SIZE := 12
const VEIL := Color(4 / 255.0, 16 / 255.0, 30 / 255.0)
const PAGE_DIM := 0.45  # darkness over the whole map while a page is open
const FADE_TIME := 0.5

## The map moves; false: the same map standing still, without lights and rockets.
var moving := true:
	set(value):
		moving = value
		set_process(value)
		refresh()
## Seconds since the menu opened.
var seconds := 0.0
var _data: MenuMapData
var _camera: MenuMapCamera
var _ground := ColorRect.new()
var _material := ShaderMaterial.new()
var _marks := Control.new()
var _veil := Control.new()
var _dim := ColorRect.new()
var _fade: Tween
var _lanes: Array[Curve2D] = []  # in picture pixels


func _init(data: MenuMapData) -> void:
	_data = data
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_material.shader = SHADER
	_material.set_shader_parameter(&"picture", data.picture)
	_material.set_shader_parameter(&"eye", MenuMapCamera.EYE)
	_material.set_shader_parameter(&"tilt", MenuMapCamera.TILT)
	_ground.material = _material
	_dim.color = Color(VEIL, 0.0)
	for layer: Control in [_ground, _marks, _veil, _dim]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(layer)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_marks.draw.connect(_draw_marks)
	_veil.draw.connect(_draw_veil)
	for lane in data.lanes:
		var curve := Curve2D.new()
		for place in lane:
			curve.add_point(data.pixel(place))
		_lanes.append(curve)
	resized.connect(refresh)


func _process(delta: float) -> void:
	if is_visible_in_tree():
		show_moment(seconds + minf(delta, LONGEST_STEP))


## The map as it is `at` seconds after the menu opened.
func show_moment(at: float) -> void:
	seconds = at
	refresh()


func refresh() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_camera = MenuMapCamera.new(size, seconds if moving else STILL_TIME)
	_material.set_shader_parameter(&"view", size)
	_material.set_shader_parameter(&"middle", _camera.middle)
	_material.set_shader_parameter(&"shift", _camera.shift)
	_material.set_shader_parameter(&"zoom", _camera.zoom)
	_material.set_shader_parameter(&"turn", _camera.turn)
	_material.set_shader_parameter(&"target_px", _camera.target)
	_marks.queue_redraw()


## Behind a page: darker, and only the land, so that nothing crosses the page's texts.
func dim(on: bool) -> void:
	var alpha := PAGE_DIM if on else 0.0
	var marks := 0.0 if on else 1.0
	if _fade != null:
		_fade.kill()
	if not is_inside_tree():
		_dim.color.a = alpha
		_marks.modulate.a = marks
		return
	_fade = create_tween().set_parallel()
	_fade.tween_property(_dim, "color:a", alpha, FADE_TIME)
	_fade.tween_property(_marks, "modulate:a", marks, FADE_TIME)


## How far a rocket is, in flight times: up to 1 it flies, then its ring grows. Repeats.
static func rocket_phase(at: float, delay: float, period: float) -> float:
	return fposmod(at - delay, period) / FLIGHT_TIME


func _draw_marks() -> void:
	if _camera == null:
		return
	for i in _lanes.size():
		_draw_lane(_lanes[i], i >= _lanes.size() - _data.eastern_lanes)
	if moving:
		for i in _lanes.size():
			_draw_light(_lanes[i], seconds * LIGHT_SPEED + i * LIGHT_APART)
		for i in _data.rocket_from.size():
			_draw_rocket(i)
	for i in _data.brigade_names.size():
		_draw_brigade(i, i >= _data.brigade_names.size() - _data.eastern_brigades)


func _draw_lane(lane: Curve2D, eastern: bool) -> void:
	var color := HudColors.RUSSIA if eastern else HudColors.NATO
	var at := 0.0
	while at < lane.get_baked_length():
		var from := lane.sample_baked(at)
		var width := _stroke(LANE_WIDTH, from)
		var to := _camera.project(lane.sample_baked(at + DASH.x))
		_marks.draw_line(_camera.project(from), to, color, width, true)
		at += DASH.y


func _draw_light(lane: Curve2D, travelled: float) -> void:
	var middle := fposmod(travelled, lane.get_baked_length())
	var half := (LIGHT.x - LIGHT.y) * 0.5  # its round ends add the rest
	var from := lane.sample_baked(maxf(middle - half, 0.0))
	var to := lane.sample_baked(middle + half)
	var width := _stroke(LIGHT.y, from)
	_marks.draw_line(_camera.project(from), _camera.project(to), Color.WHITE, width, true)
	for end: Vector2 in [from, to]:
		_marks.draw_circle(_camera.project(end), width * 0.5, Color.WHITE, true, -1.0, true)


func _draw_rocket(index: int) -> void:
	var phase := rocket_phase(seconds, _data.rocket_delays[index], _data.rocket_period)
	var from := _data.pixel(_data.rocket_from[index])
	var to := _data.pixel(_data.rocket_to[index])
	if phase < 1.0 + ROCKET_TAIL:
		var tail := maxf(phase - ROCKET_TAIL, 0.0)
		var tip := minf(phase, 1.0)
		if tip - tail < 0.001:
			return
		var top := from.distance_to(to) * ROCKET_HEIGHT * 4.0
		var line := PackedVector2Array()
		for step in ROCKET_STEPS + 1:
			var way := lerpf(tail, tip, float(step) / ROCKET_STEPS)
			line.append(_camera.project(from.lerp(to, way), top * way * (1.0 - way)))
		var width := _stroke(ROCKET_WIDTH, from.lerp(to, tip))
		_marks.draw_polyline(line, HudColors.WARN_TEXT, width, true)
	var grown := (phase - 1.0) / BLAST_TIME
	if grown > 0.0 and grown < 1.0:
		var radius := BLAST.x * lerpf(BLAST_START, 1.0, grown)
		var ring := PackedVector2Array()
		for step in RING_STEPS + 1:
			ring.append(_camera.project(to + Vector2.from_angle(TAU * step / RING_STEPS) * radius))
		var color := Color(HudColors.WARN, 1.0 - grown)
		_marks.draw_polyline(ring, color, _stroke(BLAST.y, to), true)


## Width on the screen of a line `width` picture pixels wide; Godot adds a soft edge to it.
func _stroke(width: float, at: Vector2) -> float:
	return maxf(width * _camera.scale_at(at) - 1.0, 1.0)


## A brigade stands upright on the map: larger near the viewer, gone behind the menu.
func _draw_brigade(index: int, eastern: bool) -> void:
	var foot := _camera.project(_data.pixel(_data.brigade_points[index]))
	var alpha := clampf(foot.x / size.x * 9.0 - 2.6, 0.0, 1.0)
	if alpha <= 0.0:
		return
	var large := clampf(0.55 + foot.y / size.y * 0.75, 0.6, 1.35)
	_marks.draw_set_transform(foot, 0.0, Vector2.ONE * large)
	var line := Color(HudColors.RUSSIA if eastern else HudColors.NATO, alpha)
	var fill := RUSSIA_FILL if eastern else NATO_FILL
	fill.a *= alpha
	var stem := HudSize.px(RUSSIA_STEM if eastern else NATO_STEM)
	_marks.draw_line(Vector2.ZERO, Vector2(0.0, -stem), line, HudPaint.stroke(2.0), true)
	var top := -stem
	var corners := PackedVector2Array()
	if eastern:
		var half := HudSize.px(RUSSIA_BOX) * sqrt(0.5)
		top -= half * 2.0
		corners = [Vector2(0, top), Vector2(half, top + half), Vector2(0, -stem)]
		corners.append(Vector2(-half, top + half))
	else:
		var box := NATO_BOX * HudSize.factor()
		top -= box.y
		corners = [Vector2(-box.x * 0.5, top), Vector2(box.x * 0.5, top)]
		corners.append_array([Vector2(box.x * 0.5, -stem), Vector2(-box.x * 0.5, -stem)])
	_marks.draw_colored_polygon(corners, fill)
	corners.append(corners[0])
	_marks.draw_polyline(corners, line, HudPaint.stroke(1.5), true)
	var ink := Color(HudColors.ICE, alpha)
	var at := Vector2(0.0, top - HudSize.px(6.0))
	var words := tr(_data.brigade_names[index])
	HudPaint.text(_marks, at, words, NAME_SIZE, ink, false, HudPaint.Align.CENTER)
	_marks.draw_set_transform(Vector2.ZERO)


## Dark towards the left, where the menu stands, and at the bottom.
func _draw_veil() -> void:
	var across := [[0.0, 0.9], [0.24, 0.62], [0.52, 0.0]]
	for i in across.size() - 1:
		var from: float = across[i][0] * size.x
		var to: float = across[i + 1][0] * size.x
		var left := Color(VEIL, across[i][1])
		var right := Color(VEIL, across[i + 1][1])
		_veil.draw_polygon(
			[Vector2(from, 0), Vector2(to, 0), Vector2(to, size.y), Vector2(from, size.y)],
			[left, right, right, left]
		)
	var low := size.y * 0.78
	var clear := Color(VEIL, 0.0)
	var dark := Color(VEIL, 0.6)
	_veil.draw_polygon(
		[Vector2(0, low), Vector2(size.x, low), size, Vector2(0, size.y)],
		[clear, clear, dark, dark]
	)
