# gdlint: disable=max-public-methods,max-file-lines
class_name BattleMinimap
extends Control
## The battle HUD minimap with the zoom strip (TASK-280, docs/design/hud_v3/README.md "09 Minimap
## with zoom strip", `battle_minimap.html` variant B1): a north-up overview of the whole map that
## moves the camera, with the zoom tape of TASK-267 docked under it as a horizontal strip.
## Display and input only: a click / drag emits `navigate`, the owner moves the CameraRig; the
## owner feeds the units (`set_units`), the camera (`set_camera`) and the zoom (`set_zoom_view`).
## The maths is in MinimapMath and ZoomScale. The terrain raster is the map's land cover uploaded
## once as an R8 texture and coloured by assets/shaders/minimap_cover.gdshader; the roads are
## rasterised once on a worker thread.

## A click / drag on the map: the world point to look at; `live` = while dragging (no easing).
signal navigate(world: Vector2, live: bool)
signal north_pressed
signal reset_pressed
## Wheel notches of a zoom step (negative = closer, like CameraMath.zoom).
signal zoom_notch(notches: float)

const WIDTH := 306.0
const PAD := 6.0
const MAP_SIZE := Vector2(292, 202)
const FRAME_H := 1.0 + PAD + MAP_SIZE.y + PAD + MinimapStrip.SIZE.y + 1.0
const FRAME_CHAMFER := 12.0
const ROUND_R := 11.0
const ROUND_INSET := 13.0
const RIGHT := 18.0
const BOTTOM := 98.0
const NAV_SECONDS := 0.25
## M / the handle slide the whole block out to the right screen edge in this time (ease out).
const SLIDE_SECONDS := 0.2
## The narrow tab that stays at the right screen edge while the block is out.
const HANDLE_SIZE := Vector2(22, 92)
const HANDLE_CHAMFER := 6.0
const HANDLE_FONT_SIZE := 11
const HANDLE_HOT := 0.18  # lightening of the amber on hover
## The `▸` triangle drawn in the amber header tab after `MAP · ZOOM`: gap before it, its size.
const ARROW_GAP := 9.0
const ARROW_SIZE := Vector2(7, 9)
const PULSE_SECONDS := 1.5
const OWN_HALF := 3.0
const ENEMY_HALF := 4.0
const BRACKET := 6.0
const BRACKET_ARM := 4.0
const ROAD_COLOR := Color("#a29c8f")
const ROAD_ALPHA := 200
const ENEMY_PULSE := Color("#d76a52")
const HOVER_FRAME := Color(232 / 255.0, 176 / 255.0, 74 / 255.0, 0.7)
const CAP_ICON := Color(232 / 255.0, 176 / 255.0, 74 / 255.0, 0.75)
const ROUND_FILL := Color(8 / 255.0, 11 / 255.0, 8 / 255.0, 0.7)
const ROUND_FILL_HOT := Color(58 / 255.0, 46 / 255.0, 20 / 255.0, 0.9)
const LETTERBOX := Color("#0c100b")
## Palette of the land-cover kinds (LandCover.Kind order).
const OPEN_COLOR := Color("#62752f")
const COVER_COLORS: Array[Color] = [
	OPEN_COLOR,  # OPEN
	OPEN_COLOR,  # GRASS
	Color("#6b7b35"),  # FIELD
	Color("#86837b"),  # URBAN
	Color("#2f4a26"),  # FOREST
	Color("#2c4a40"),  # MARSH
	Color("#17323b"),  # WATER
	Color("#566b2d"),  # ORCHARD
	Color("#586b2f"),  # SCRUB
	Color("#7a7a4a"),  # BARE
]
const _SHADER := preload("res://assets/shaders/minimap_cover.gdshader")

## True while the block is slid out (or sliding out) to the right; M and the handle toggle it.
var collapsed := false

var _slide_t := 0.0  # 0 = shown, 1 = slid out; linear in time, eased by slide_progress()

var _bounds := Rect2()
var _area := Rect2()  # the letterboxed map inside MAP_SIZE (box-local px)
var _grid: HexGrid
var _hex_size := 1.0
var _human := 0
var _units: Array[Dictionary] = []  # {world, own, color, id}
var _selected := -1
var _known: Dictionary = {}  # unit id -> true (to spot new contacts)
var _have_units := false
var _outline := PackedVector2Array()  # world XZ, closed; the deployment area
var _outline_colour := UiPalette.AMBER
var _pulses: Array[Dictionary] = []  # {world, age}
var _footprint := PackedVector2Array()  # world XZ
var _camera_world := Vector2.ZERO
var _target_world := Vector2.ZERO
var _yaw := 0.0
var _have_camera := false
var _hover_hex: Variant = null
var _hover_item := &""
var _pressed_item := &""
var _mouse := Vector2.ZERO
var _block_hover := false
var _dragging := false

var _strip: MinimapStrip
var _raster: TextureRect
var _roads_rect: TextureRect
var _overlay: _Layer
var _road_task := -1
var _road_bytes := PackedByteArray()
var _road_size := Vector2i.ZERO
var _bake_ms := 0.0


## A child control that paints through its owner (it must come after the raster children).
class _Layer:
	extends Control
	var painter := Callable()

	func _draw() -> void:
		if painter.is_valid():
			painter.call(self)


func _init() -> void:
	name = "BattleMinimap"
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_raster = TextureRect.new()
	_raster.name = "Raster"
	_roads_rect = TextureRect.new()
	_roads_rect.name = "Roads"
	_strip = MinimapStrip.new()
	_overlay = _Layer.new()
	_overlay.name = "Overlay"
	_overlay.painter = _paint_overlay
	for child: Control in [_raster, _roads_rect, _strip, _overlay]:
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		child.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		add_child(child)
	for rect: TextureRect in [_raster, _roads_rect]:
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_layout()


func _exit_tree() -> void:
	_finish_road_task()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_finish_road_task()
	elif what == NOTIFICATION_MOUSE_ENTER:
		_block_hover = true
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_block_hover = false
		_hover_item = &""
		_sync_strip()
		queue_redraw()
		_overlay.queue_redraw()


## Waits for the road worker (if any) and drops its result.
func _finish_road_task() -> void:
	if _road_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_road_task)
		_road_task = -1
		_road_bytes = PackedByteArray()


## The zoom strip under the map.
func strip() -> MinimapStrip:
	return _strip


## Size of the whole block (header included); the owner may read it to avoid it.
func block_size() -> Vector2:
	return Vector2(WIDTH, _header_height() + FRAME_H)


func _layout() -> void:
	var size_px := block_size()
	custom_minimum_size = size_px
	var shift := slide_progress() * (WIDTH + RIGHT)
	offset_right = -RIGHT + shift
	offset_left = -RIGHT - size_px.x + shift
	offset_bottom = -BOTTOM
	offset_top = -BOTTOM - size_px.y
	var top := _map_box().position
	_overlay.position = top
	_overlay.size = MAP_SIZE
	_raster.position = top + _area.position
	_raster.size = _area.size
	_roads_rect.position = _raster.position
	_roads_rect.size = _area.size
	_strip.position = Vector2(1.0, _strip_y())
	for child: Control in [_raster, _roads_rect, _strip, _overlay]:
		child.visible = _slide_t < 1.0
	queue_redraw()
	_overlay.queue_redraw()


func _header_height() -> float:
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	return ceilf(font.get_height(FramedPanel.TAB_FONT_SIZE)) + FramedPanel.TAB_PADDING.y * 2.0


func _frame_rect() -> Rect2:
	return Rect2(Vector2(0, _header_height()), Vector2(WIDTH, FRAME_H))


## The 292 x 202 box of the map in this control's coordinates.
func _map_box() -> Rect2:
	return Rect2(_frame_rect().position + Vector2(1.0 + PAD, 1.0 + PAD), MAP_SIZE)


func _strip_y() -> float:
	return _map_box().end.y + PAD


func _minus_rect() -> Rect2:
	return Rect2(_strip.position + _strip.minus_rect().position, _strip.minus_rect().size)


func _plus_rect() -> Rect2:
	return Rect2(_strip.position + _strip.plus_rect().position, _strip.plus_rect().size)


func _north_centre() -> Vector2:
	return Vector2(ROUND_INSET + ROUND_R, ROUND_INSET + ROUND_R)  # in map-box coordinates


func _home_centre() -> Vector2:
	return Vector2(MAP_SIZE.x - ROUND_INSET - ROUND_R, ROUND_INSET + ROUND_R)


# --- feeding ------------------------------------------------------------------------------------


## Builds the terrain for `bounds` (the camera's map rectangle): the land-cover raster (the
## fallback grid cover is sampled at low resolution) and, on a worker thread, the roads.
func setup_map(grid: HexGrid, cover: LandCover, bounds: Rect2, hex_size: float, human: int) -> void:
	_finish_road_task()
	var started := Time.get_ticks_usec()
	_grid = grid
	_bounds = bounds
	_hex_size = hex_size
	_human = human
	_area = MinimapMath.fit_rect(bounds, MAP_SIZE)
	var texture := _cover_texture(cover)
	_bake_terrain(texture)
	_start_roads(grid)
	_bake_ms = (Time.get_ticks_usec() - started) / 1000.0
	print(
		"Minimap bake: %.1f ms (raster %s)" % [_bake_ms, "cover" if cover.has_raster() else "grid"]
	)
	_layout()


## Milliseconds the last `setup_map` took on the calling thread (the roads run on a worker).
func bake_ms() -> float:
	return _bake_ms


func _cover_texture(cover: LandCover) -> ImageTexture:
	var image: Image
	if cover != null and cover.has_raster():
		var whole := Image.create_from_data(
			cover.width, cover.height, false, Image.FORMAT_R8, cover.cells()
		)
		var cell := cover.cell_size
		var i0 := clampi(floori((_bounds.position.x - cover.origin.x) / cell + 0.5), 0, cover.width)
		var j0 := clampi(
			floori((_bounds.position.y - cover.origin.y) / cell + 0.5), 0, cover.height
		)
		var i1 := clampi(ceili((_bounds.end.x - cover.origin.x) / cell + 0.5), 0, cover.width)
		var j1 := clampi(ceili((_bounds.end.y - cover.origin.y) / cell + 0.5), 0, cover.height)
		if i1 - i0 < 2 or j1 - j0 < 2:
			image = whole
		else:
			image = whole.get_region(Rect2i(i0, j0, i1 - i0, j1 - j0))
	else:
		var columns := int(_area.size.x * 0.25)
		var rows := int(_area.size.y * 0.25)
		var bytes := PackedByteArray()
		bytes.resize(columns * rows)
		for j in rows:
			var z := _bounds.position.y + (j + 0.5) / rows * _bounds.size.y
			for i in columns:
				var x := _bounds.position.x + (i + 0.5) / columns * _bounds.size.x
				bytes[j * columns + i] = (
					cover.class_at(x, z) if cover != null else LandCover.Kind.OPEN
				)
		image = Image.create_from_data(columns, rows, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(image)


func _bake_terrain(texture: ImageTexture) -> void:
	var palette := PackedColorArray()
	var base := UiPalette.PANEL_BG
	for c in COVER_COLORS:
		var color := c
		if c == OPEN_COLOR or c == COVER_COLORS[LandCover.Kind.FIELD]:  # darkened 25 % by ink, 85 %
			color = base.lerp(c.lerp(UiPalette.INK, 0.25), 0.85)
		palette.append(Color(color, 1.0))
	var material := ShaderMaterial.new()
	material.shader = _SHADER
	material.set_shader_parameter("cover", texture)
	material.set_shader_parameter("palette", palette)
	material.set_shader_parameter("out_size", _area.size)
	_raster.texture = texture
	_raster.material = material


func _start_roads(grid: HexGrid) -> void:
	if not grid.may_have_roads():
		return
	var roads := grid.roads()
	if roads == null or not roads.has_data():
		return
	_road_size = Vector2i(_area.size)
	_road_task = WorkerThreadPool.add_task(_rasterise_roads.bind(roads), false, "minimap roads")


func _rasterise_roads(roads: RoadGeometry) -> void:
	var w := _road_size.x
	var h := _road_size.y
	var bytes := PackedByteArray()
	bytes.resize(w * h * 4)
	var scale_px := MinimapMath.scale(_bounds, _area)
	var origin := _bounds.position
	var colour := ROAD_COLOR
	var r := colour.r8
	var g := colour.g8
	var b := colour.b8
	var points := roads.run_points
	var first := 0
	for run in roads.run_count():
		var n := roads.run_sizes[run]
		var prev := Vector2.ZERO
		for k in n:
			var p := points[first + k]
			var cur := (Vector2(MapScale.to_units(p.x), MapScale.to_units(p.y)) - origin) * scale_px
			if k > 0:
				var steps := ceili(maxf(absf(cur.x - prev.x), absf(cur.y - prev.y)))
				for s in range(maxi(steps, 1) + 1):
					var q := prev.lerp(cur, float(s) / maxf(steps, 1.0))
					var x := int(q.x)
					var y := int(q.y)
					if x >= 0 and y >= 0 and x < w and y < h:
						var o := (y * w + x) * 4
						bytes[o] = r
						bytes[o + 1] = g
						bytes[o + 2] = b
						bytes[o + 3] = ROAD_ALPHA
			prev = cur
		first += n
	_road_bytes = bytes


## Units to show (all living ones, like the 3D map) and the selected unit's id. A hostile unit
## that was not there before gets the red contact ring. `only_player` >= 0 shows that side alone
## (the other one is hidden, not gone: it gets no contact ring when it comes back).
func set_units(state: GameState, selected_id: int, only_player := -1) -> void:
	_units.clear()
	var seen: Dictionary = {}
	for unit: Unit in state.units.values():
		if not unit.is_alive():
			continue
		if only_player >= 0 and unit.owner_id != only_player:
			continue
		var own := unit.owner_id == _human
		var world := HexBridge.world_of(state, unit.position, _hex_size)
		(
			_units
			. append(
				{
					"world": Vector2(world.x, world.z),
					"own": own,
					"id": unit.id,
					"color": UiPalette.faction_color(state, unit.owner_id),
				}
			)
		)
		seen[unit.id] = true
		if _have_units and not own and not _known.has(unit.id):
			_pulses.append({"world": Vector2(world.x, world.z), "age": 0.0})
	_known = seen
	_have_units = only_player < 0
	_selected = selected_id
	_overlay.queue_redraw()


## Outlines an area (`points`: world XZ, the ring's corners) in `colour`; empty clears it.
func set_outline(points: PackedVector2Array, colour := UiPalette.AMBER) -> void:
	_outline = points
	if not points.is_empty():
		_outline.append(points[0])
	_outline_colour = colour
	_overlay.queue_redraw()


func has_outline() -> bool:
	return not _outline.is_empty()


func _paint_outline(canvas: Control) -> void:
	if _outline.is_empty():
		return
	var line := PackedVector2Array()
	for p in _outline:
		line.append(_map_point(p))
	var clip := PackedVector2Array(
		[
			_area.position,
			Vector2(_area.end.x, _area.position.y),
			_area.end,
			Vector2(_area.position.x, _area.end.y),
		]
	)
	for piece in Geometry2D.intersect_polyline_with_polygon(line, clip):
		canvas.draw_polyline(piece, _outline_colour, 1.5, true)


## Camera pose: look-at point on the ground (XZ), yaw, distance, pitch, field of view (degrees),
## height of the look-at point and the screen aspect (width / height).
func set_camera(
	target: Vector2,
	yaw: float,
	distance: float,
	pitch: float,
	fov_degrees: float,
	look_height: float,
	aspect: float
) -> void:
	_poll_roads()
	if _bounds.size == Vector2.ZERO or fov_degrees <= 0.0:
		return
	var reach := _bounds.size.length() * 2.0
	var corners := MinimapMath.footprint(
		target, look_height, yaw, distance, pitch, fov_degrees, aspect, reach
	)
	var camera := MinimapMath.camera_xz(target, yaw, distance, pitch)
	if (
		_have_camera
		and corners == _footprint
		and target == _target_world
		and camera == _camera_world
		and is_equal_approx(yaw, _yaw)
	):
		return
	_have_camera = true
	_footprint = corners
	_target_world = target
	_camera_world = camera
	_yaw = yaw
	_overlay.queue_redraw()


## Camera distance and height (metres), the zoom range (metres) and one hex across (metres).
func set_zoom_view(
	distance_m: float, height_m: float, min_m: float, max_m: float, hex_m: float
) -> void:
	_strip.set_zoom_view(distance_m, height_m, min_m, max_m, hex_m)


## The tile under the 3D map cursor (Vector2i) or null; shown in the strip when the cursor is not
## over the minimap itself.
func set_hover_hex(coord: Variant) -> void:
	if typeof(coord) == typeof(_hover_hex) and coord == _hover_hex:
		return
	_hover_hex = coord
	_sync_strip()


func toggle_collapsed() -> void:
	collapsed = not collapsed
	_dragging = false
	_pressed_item = &""
	_hover_item = &""
	_sync_strip()
	_layout()


## 0 = block shown, 1 = fully slid out to the right (ease out over SLIDE_SECONDS).
func slide_progress() -> float:
	return 1.0 - pow(1.0 - _slide_t, 3.0)


## Moves the slide towards its target by `delta` seconds.
func advance_slide(delta: float) -> void:
	var target := 1.0 if collapsed else 0.0
	if is_equal_approx(_slide_t, target):
		return
	_slide_t = move_toward(_slide_t, target, delta / SLIDE_SECONDS)
	_layout()


## The handle tab in this control's coordinates: left of the block, centred on its height. After
## the slide it is the only thing on screen, against the right edge.
func handle_rect() -> Rect2:
	return Rect2(Vector2(-HANDLE_SIZE.x, (block_size().y - HANDLE_SIZE.y) * 0.5), HANDLE_SIZE)


## The whole amber `MAP · ZOOM ▸` header tab: clicking anywhere on it slides the block out.
func hide_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(_tab_width(), _header_height()))


## Distance currently drawn at the strip's pointer (metres).
func shown_metres() -> float:
	return _strip.shown_metres()


## Opacity of the strip's ticks and text (1 while zooming, ZoomScale.IDLE_ALPHA when idle).
func content_alpha() -> float:
	return _strip.content_alpha()


## The footprint in world XZ (4 corners, near-left first); empty before the first camera.
func footprint_world() -> PackedVector2Array:
	return _footprint


## Where a unit is drawn (minimap box pixels); (-1, -1) when it is not shown.
func unit_point(unit_id: int) -> Vector2:
	for entry in _units:
		if entry["id"] == unit_id:
			return MinimapMath.world_to_map(entry["world"], _bounds, _area)
	return Vector2(-1, -1)


func pulse_count() -> int:
	return _pulses.size()


func area() -> Rect2:
	return _area


func _process(delta: float) -> void:
	advance_slide(delta)
	_poll_roads()
	if not _pulses.is_empty():
		for pulse in _pulses:
			pulse["age"] += delta
		_pulses = _pulses.filter(func(p: Dictionary) -> bool: return p["age"] < PULSE_SECONDS)
		_overlay.queue_redraw()


## Applies the road raster once the worker is done (also called from the camera feed, which keeps
## running when the tree is paused, e.g. in screenshot runs).
func _poll_roads() -> void:
	if _road_task >= 0 and WorkerThreadPool.is_task_completed(_road_task):
		WorkerThreadPool.wait_for_task_completion(_road_task)
		_road_task = -1
		var image := Image.create_from_data(
			_road_size.x, _road_size.y, false, Image.FORMAT_RGBA8, _road_bytes
		)
		_roads_rect.texture = ImageTexture.create_from_image(image)
		_road_bytes = PackedByteArray()


func _sync_strip() -> void:
	_strip.hover_item = _hover_item if _hover_item in [&"minus", &"plus"] else &""
	_strip.pressed_item = _pressed_item if _pressed_item in [&"minus", &"plus"] else &""
	_strip.hex_text = _hex_text()


## `12·11` of the tile under the minimap cursor (else the 3D map's hovered tile), or an em dash.
func _hex_text() -> String:
	var coord: Variant = _hover_hex
	if _hover_item == &"map":
		var world := MinimapMath.map_to_world(_mouse - _map_box().position, _bounds, _area)
		var c := Hex.from_world(Vector3(world.x, 0.0, world.y), _hex_size)
		coord = c if _grid != null and _grid.has_tile(c) else null
	if coord == null:
		return "—"
	var offset := MapTiles.axial_to_offset(coord as Vector2i)
	return "%02d·%02d" % [offset.x + 1, offset.y + 1]


# --- input --------------------------------------------------------------------------------------


func _has_point(point: Vector2) -> bool:
	if collapsed:
		return handle_rect().has_point(point)
	return _frame_rect().has_point(point) or hide_rect().has_point(point)


func _item_at(point: Vector2) -> StringName:
	if collapsed:
		return &"handle" if handle_rect().has_point(point) else &""
	if hide_rect().has_point(point):
		return &"hide"
	var box := _map_box()
	if box.has_point(point):
		return _map_item(point - box.position)
	if _minus_rect().has_point(point):
		return &"minus"
	if _plus_rect().has_point(point):
		return &"plus"
	return &""


func _map_item(local: Vector2) -> StringName:
	if local.distance_to(_north_centre()) <= ROUND_R:
		return &"north"
	if local.distance_to(_home_centre()) <= ROUND_R:
		return &"home"
	return &"map"


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_mouse = motion.position
		var item := _item_at(motion.position)
		if item != _hover_item:
			_hover_item = item
			mouse_default_cursor_shape = (
				Control.CURSOR_ARROW if item == &"" else Control.CURSOR_POINTING_HAND
			)
			_sync_strip()
			queue_redraw()
			_overlay.queue_redraw()
		if _dragging:
			_navigate_to(motion.position, true)
		elif item == &"map":
			_sync_strip()
			_overlay.queue_redraw()
		accept_event()
		return
	var button := event as InputEventMouseButton
	if button == null:
		return
	accept_event()
	match button.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if button.pressed and not collapsed:
				zoom_notch.emit(-1.0)
		MOUSE_BUTTON_WHEEL_DOWN:
			if button.pressed and not collapsed:
				zoom_notch.emit(1.0)
		MOUSE_BUTTON_LEFT:
			if button.pressed:
				_press(button.position)
			else:
				_dragging = false
				if _pressed_item != &"":
					_pressed_item = &""
					_sync_strip()
					queue_redraw()
					_overlay.queue_redraw()


func _press(point: Vector2) -> void:
	var item := _item_at(point)
	_pressed_item = item
	_sync_strip()
	queue_redraw()
	_overlay.queue_redraw()
	match item:
		&"handle", &"hide":
			toggle_collapsed()
		&"north":
			north_pressed.emit()
		&"home":
			reset_pressed.emit()
		&"minus":
			if _strip.item_enabled(item):
				zoom_notch.emit(1.0)
		&"plus":
			if _strip.item_enabled(item):
				zoom_notch.emit(-1.0)
		&"map":
			_dragging = true
			_navigate_to(point, false)


func _navigate_to(point: Vector2, live: bool) -> void:
	var box := _map_box()
	var world := MinimapMath.map_to_world(_clamp_to_area(point - box.position), _bounds, _area)
	navigate.emit(
		MinimapMath.click_target(
			MinimapMath.world_to_map(world, _bounds, _area), _bounds, _area, CameraRig.CLAMP_MARGIN
		),
		live
	)


func _clamp_to_area(local: Vector2) -> Vector2:
	return Vector2(
		clampf(local.x, _area.position.x, _area.end.x),
		clampf(local.y, _area.position.y, _area.end.y)
	)


func _get_tooltip(_at_position: Vector2) -> String:
	var item := _hover_item
	if item in [&"plus", &"minus", &"home", &"north", &"handle", &"hide"]:
		return String(item)
	return ""


func _make_custom_tooltip(for_text: String) -> Object:
	var texts: Dictionary = {
		"handle": [tr("SHOW MAP"), "M", "TIP_MINIMAP_SHOW"],
		"hide": [tr("HIDE MAP"), "M", "TIP_MINIMAP_HIDE"],
		"plus": [tr("ZOOM IN"), tr("WHEEL ↑"), "TIP_MINIMAP_ZOOM_IN"],
		"minus": [tr("ZOOM OUT"), tr("WHEEL ↓"), "TIP_MINIMAP_ZOOM_OUT"],
		"home": [tr("RESET VIEW"), tr("HOME"), "TIP_MINIMAP_RESET"],
		"north": [tr("FACE NORTH"), "", "TIP_MINIMAP_NORTH"],
	}
	if not texts.has(for_text):
		return null
	var entry: Array = texts[for_text]
	return ActionTooltip.new(String(entry[0]).to_upper(), String(entry[1]).to_upper(), tr(entry[2]))


# --- drawing: header, frame, strip --------------------------------------------------------------


func _tab_width() -> float:
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	var text := tr("MAP · ZOOM").to_upper()
	return (
		FramedPanel.TAB_PADDING.x
		+ font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FramedPanel.TAB_FONT_SIZE).x
		+ ARROW_GAP
		+ ARROW_SIZE.x
		+ FramedPanel.TAB_RIGHT_PADDING
	)


func _draw() -> void:
	_draw_header()
	_draw_handle()
	var frame := _frame_rect()
	var line := HOVER_FRAME if _block_hover else UiPalette.LINE
	var box := frame.size
	var outer := HudShapes.chamfer(box, 0, FRAME_CHAMFER, 0, FRAME_CHAMFER)
	var inner := HudShapes.chamfer_inset(box, 1.0, 0, FRAME_CHAMFER, 0, FRAME_CHAMFER)
	for i in outer.size():
		outer[i] += frame.position
	for i in inner.size():
		inner[i] += frame.position
	draw_colored_polygon(outer, line)
	draw_colored_polygon(inner, UiPalette.PANEL_STRONG)
	draw_rect(_map_box(), LETTERBOX)


func _draw_header() -> void:
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	var text := tr("MAP · ZOOM").to_upper()
	var size_px := FramedPanel.TAB_FONT_SIZE
	var tab := Vector2(_tab_width(), _header_height())
	var fill := UiPalette.AMBER
	if _hover_item == &"hide":
		fill = fill.lightened(HANDLE_HOT)
	draw_colored_polygon(HudShapes.header_tab(tab), fill)
	var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var ax := FramedPanel.TAB_PADDING.x + text_w + ARROW_GAP
	var ay := tab.y * 0.5
	draw_colored_polygon(
		PackedVector2Array(
			[
				Vector2(ax, ay - ARROW_SIZE.y * 0.5),
				Vector2(ax + ARROW_SIZE.x, ay),
				Vector2(ax, ay + ARROW_SIZE.y * 0.5),
			]
		),
		UiPalette.INK
	)
	draw_string(
		font,
		Vector2(FramedPanel.TAB_PADDING.x, FramedPanel.TAB_PADDING.y + font.get_ascent(size_px)),
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		size_px,
		UiPalette.INK
	)
	var meta_font := HudTheme.mono(400, 1)
	var meta := _extent_text()
	var w := meta_font.get_string_size(meta, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	draw_string(
		meta_font,
		Vector2(WIDTH - w, tab.y - 5.0),
		meta,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		10,
		UiPalette.HUD_MUTED
	)


## The vertical `◂ MAP` tab (HUD v3 tab look, chamfered on its left corners); it fades in while
## the block slides out and takes the mouse only once `collapsed`.
func _draw_handle() -> void:
	var fade := slide_progress()
	if fade <= 0.0:
		return
	var rect := handle_rect()
	var fill := UiPalette.AMBER
	if _hover_item == &"handle":
		fill = fill.lightened(HANDLE_HOT)
	var shape := HudShapes.chamfer(rect.size, HANDLE_CHAMFER, 0, 0, HANDLE_CHAMFER)
	for i in shape.size():
		shape[i] += rect.position
	var ink := UiPalette.INK
	ink.a = fade
	fill.a = fade
	var outline := UiPalette.LINE
	outline.a = fade
	draw_colored_polygon(shape, fill)
	var closed := shape.duplicate()
	closed.append(shape[0])
	draw_polyline(closed, outline, 1.0)
	var font := HudTheme.mono(600, FramedPanel.TAB_SPACING)
	var step := ceilf(font.get_height(HANDLE_FONT_SIZE)) - 1.0
	var label := handle_label()
	var column := ARROW_SIZE.y + ARROW_GAP + step * label.length()
	var top := rect.position.y + (rect.size.y - column) * 0.5
	var cx := rect.position.x + rect.size.x * 0.5
	draw_colored_polygon(
		PackedVector2Array(
			[
				Vector2(cx + ARROW_SIZE.x * 0.5, top),
				Vector2(cx - ARROW_SIZE.x * 0.5, top + ARROW_SIZE.y * 0.5),
				Vector2(cx + ARROW_SIZE.x * 0.5, top + ARROW_SIZE.y),
			]
		),
		ink
	)
	top += ARROW_SIZE.y + ARROW_GAP
	for i in label.length():
		var glyph := label[i]
		var gw := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, HANDLE_FONT_SIZE).x
		draw_string(
			font,
			Vector2(
				rect.position.x + (rect.size.x - gw) * 0.5,
				top + step * i + font.get_ascent(HANDLE_FONT_SIZE)
			),
			glyph,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			HANDLE_FONT_SIZE,
			ink
		)


## The handle's vertical label (`MAP` / `MAPA`), one glyph per row under the `◂` triangle.
func handle_label() -> String:
	return tr("MAP").to_upper()


## `N ↑ · 7.5 × 5.2 KM`: the map's extent.
func _extent_text() -> String:
	var mpu := MapScale.metres_per_unit
	return "N ↑ · %.1f × %.1f KM" % [_bounds.size.x * mpu / 1000.0, _bounds.size.y * mpu / 1000.0]


# --- drawing: the map overlay -------------------------------------------------------------------


func _map_point(world: Vector2) -> Vector2:
	return MinimapMath.world_to_map(world, _bounds, _area)


func _paint_overlay(canvas: Control) -> void:
	if _bounds.size == Vector2.ZERO:
		return
	_paint_footprint(canvas)
	_paint_outline(canvas)
	_paint_units(canvas)
	_paint_round(canvas, _north_centre(), &"north")
	_paint_round(canvas, _home_centre(), &"home")
	if _hover_item == &"map" and not _dragging:
		_paint_crosshair(canvas, _mouse - _map_box().position)


func _paint_footprint(canvas: Control) -> void:
	if _footprint.size() != 4:
		return
	var pts := PackedVector2Array()
	for p in _footprint:
		pts.append(_map_point(p))
	var clip := PackedVector2Array(
		[
			_area.position,
			Vector2(_area.end.x, _area.position.y),
			_area.end,
			Vector2(_area.position.x, _area.end.y),
		]
	)
	var fill := Color(UiPalette.AMBER, 0.22 if _dragging else 0.08)
	for piece in Geometry2D.intersect_polygons(pts, clip):
		if piece.size() >= 3 and not Geometry2D.triangulate_polygon(piece).is_empty():
			canvas.draw_colored_polygon(piece, fill)
	var loop := PackedVector2Array(pts)
	loop.append(pts[0])
	for seg in Geometry2D.intersect_polyline_with_polygon(loop, clip):
		canvas.draw_polyline(seg, UiPalette.AMBER, 1.5, true)
	# Dashed line from the near edge to the camera, 1 px.
	var near := (_footprint[0] + _footprint[1]) * 0.5
	var dash := PackedVector2Array([_map_point(near), _map_point(_camera_world)])
	for seg in Geometry2D.intersect_polyline_with_polygon(dash, clip):
		canvas.draw_dashed_line(seg[0], seg[1], Color(UiPalette.AMBER, 0.7), 1.0, 2.0)
	var dot := _map_point(_target_world)
	if _area.has_point(dot):
		canvas.draw_circle(dot, 1.8, UiPalette.AMBER)


func _paint_units(canvas: Control) -> void:
	var selected_point := Vector2(-1, -1)
	for entry in _units:
		var p := _map_point(entry["world"]).round() + Vector2(0.5, 0.5)
		var color: Color = entry["color"]
		if entry["own"]:
			var rect := Rect2(p - Vector2.ONE * OWN_HALF, Vector2.ONE * OWN_HALF * 2.0)
			canvas.draw_rect(rect, color)
			canvas.draw_rect(rect, UiPalette.INK, false, 1.0)
		else:
			var pts := PackedVector2Array(
				[
					p + Vector2(0, -ENEMY_HALF),
					p + Vector2(ENEMY_HALF, 0),
					p + Vector2(0, ENEMY_HALF),
					p + Vector2(-ENEMY_HALF, 0),
				]
			)
			canvas.draw_colored_polygon(pts, color)
			var loop := PackedVector2Array(pts)
			loop.append(pts[0])
			canvas.draw_polyline(loop, UiPalette.INK, 1.0)
		if entry["id"] == _selected:
			selected_point = p
	if selected_point.x >= 0.0:
		_paint_brackets(canvas, selected_point)
	for pulse in _pulses:
		var p := _map_point(pulse["world"])
		var phase := fposmod(pulse["age"] / (PULSE_SECONDS / 3.0), 1.0)
		var fade := 1.0 - float(pulse["age"]) / PULSE_SECONDS
		canvas.draw_arc(
			p, 9.0 + phase * 5.0, 0.0, TAU, 24, Color(ENEMY_PULSE, (1.0 - phase) * fade), 1.5, true
		)
		canvas.draw_arc(p, 9.0, 0.0, TAU, 24, Color(ENEMY_PULSE, 0.8 * fade), 1.5, true)


func _paint_brackets(canvas: Control, p: Vector2) -> void:
	var b := BRACKET
	var l := BRACKET_ARM
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := p + Vector2(sx * b, sy * b)
			canvas.draw_polyline(
				PackedVector2Array(
					[corner + Vector2(0, -sy * l), corner, corner + Vector2(-sx * l, 0)]
				),
				UiPalette.AMBER,
				1.5
			)


func _paint_round(canvas: Control, centre: Vector2, item: StringName) -> void:
	var hot := _hover_item == item
	canvas.draw_circle(centre, ROUND_R, ROUND_FILL_HOT if hot else ROUND_FILL)
	canvas.draw_arc(
		centre, ROUND_R - 0.5, 0.0, TAU, 32, UiPalette.AMBER if hot else UiPalette.LINE, 1.0, true
	)
	if item == &"north":
		var tick := MinimapMath.facing(_yaw) * 9.0
		canvas.draw_line(centre, centre + tick, UiPalette.HUD_MUTED, 1.0)
		(
			canvas
			. draw_colored_polygon(
				PackedVector2Array(
					[
						centre + Vector2(0, -8),
						centre + Vector2(3, 1),
						centre + Vector2(0, -1),
						centre + Vector2(-3, 1),
					]
				),
				UiPalette.AMBER
			)
		)
		var font := HudTheme.mono(700)
		canvas.draw_string(
			font,
			centre + Vector2(-2.5, 8.0),
			"N",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			7,
			UiPalette.AMBER
		)
		return
	var color := UiPalette.AMBER if hot else CAP_ICON
	var o := centre - Vector2(7, 7)
	for line: Array in [
		[Vector2(1.5, 7.5), Vector2(7, 2.5), Vector2(12.5, 7.5)],
		[Vector2(3.5, 6), Vector2(3.5, 12), Vector2(10.5, 12), Vector2(10.5, 6)],
		[Vector2(6, 12), Vector2(6, 9), Vector2(8, 9), Vector2(8, 12)],
	]:
		var pts := PackedVector2Array()
		for p: Vector2 in line:
			pts.append(o + p)
		canvas.draw_polyline(pts, color, 1.5, true)


func _paint_crosshair(canvas: Control, p: Vector2) -> void:
	var color := Color(UiPalette.HUD_TEXT, 0.85)
	canvas.draw_line(p + Vector2(-8, 0), p + Vector2(-3, 0), color, 1.0)
	canvas.draw_line(p + Vector2(3, 0), p + Vector2(8, 0), color, 1.0)
	canvas.draw_line(p + Vector2(0, -8), p + Vector2(0, -3), color, 1.0)
	canvas.draw_line(p + Vector2(0, 3), p + Vector2(0, 8), color, 1.0)
