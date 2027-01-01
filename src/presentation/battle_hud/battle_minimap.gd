class_name BattleMinimap
extends Control
## The battle minimap of the HUD v4 look (TASK-346d, docs/design/hud_v4/hud_and_map.html): north up,
## framed on the units and goals, or the whole map (M or the corner button). Display and input only:
## it reports a unit or a place that was clicked, the owner selects and moves the camera. The land
## is made once (the cover on the GPU, roads and buildings on a worker) and drawn again only when
## the frame changes; the units only when they change; the camera has a layer of its own.

## A click / drag on the ground: the world point to look at; `live` = while dragging (no easing).
signal navigate(world: Vector2, live: bool)
signal unit_chosen(id: int)
signal north_pressed
## Wheel notches of a zoom step (negative = closer, like CameraMath.zoom).
signal zoom_notch(notches: float)
## The zoom row asks for a camera distance, world units.
signal zoom_to(distance: float)

const SMALL := Vector2(272, 184)
const BIG_WIDTH := 528.0
const RIGHT := 16.0
const BOTTOM := HudRibbon.HEIGHT + 16.0
## The big map ends below the time line.
const TOP_KEPT := 76.0
## Room above the map for the zoom row (TASK-360).
const ZOOM_ROW := 30.0
const PAD_M := 720.0
const SMALLEST_M := 2400.0
const PICK := 10.0
## More units than this are drawn smaller, so that they can still be told apart.
const MANY := 24
const MANY_SCALE := 0.65
const BUTTON := Rect2(-25, 5, 20, 20)  # from the top right corner
const NORTH := Rect2(4, 4, 20, 26)
const BORDER := Color(160 / 255.0, 210 / 255.0, 1.0, 0.55)
const SEEN_DIM := Color(6 / 255.0, 33 / 255.0, 58 / 255.0, 0.3)
const NATO_MARK := Color("#9fd2ff")
const RUSSIA_MARK := Color("#ff7a66")
const LAND := Color("#4d7089")
const WOOD := Color("#28495c")
## Colour per LandCover.Kind (docs/design/hud_v4/README.md "Minimap").
const COVER_COLORS: Array[Color] = [
	LAND,  # OPEN
	LAND,  # GRASS
	LAND,  # FIELD
	Color("#5b7d95"),  # URBAN: the houses stand out on it
	WOOD,  # FOREST
	Color("#3d6076"),  # MARSH
	Color("#0a2038"),  # WATER
	Color("#43657c"),  # ORCHARD
	Color("#40627a"),  # SCRUB
	LAND,  # BARE
]
const _SHADER := preload("res://assets/shaders/minimap_cover.gdshader")

## True while the whole map is shown (M).
var big := false
var zoom_row := MinimapZoomRow.new()
var _bounds := Rect2()
var _frame := Rect2()  # the part of the world shown
var _wanted := Rect2()  # the frame of the small map; empty before the first units
var _units: Array[Dictionary] = []  # {id, world, own, nato, chosen}
var _goals: Array[Dictionary] = []  # {world, radius, colour, name}
var _outline := PackedVector2Array()  # world XZ, closed; the deployment area
var _outline_colour := HudColors.NATO
var _footprint := PackedVector2Array()  # world XZ
var _dragging := false
var _bake_task := -1
var _baked := PackedByteArray()
var _baked_size := Vector2i.ZERO
var _land_redraws := 0
var _mark_redraws := 0

var _clip := Control.new()
var _cover := TextureRect.new()
var _features := TextureRect.new()
var _seen := Layer.new()
var _marks := Layer.new()


## A child control that paints through its owner.
class Layer:
	extends Control
	var painter := Callable()

	func _draw() -> void:
		painter.call(self)


func _init() -> void:
	name = "BattleMinimap"
	mouse_filter = Control.MOUSE_FILTER_STOP
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_clip.clip_contents = true
	add_child(_clip)
	for rect: TextureRect in [_cover, _features]:
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_SCALE
		_clip.add_child(rect)
	_features.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_seen.painter = _paint_seen
	_marks.painter = _paint_marks
	_clip.add_child(_seen)
	add_child(_marks)
	for child: Control in [_clip, _cover, _features, _seen, _marks]:
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child: Control in [_clip, _seen, _marks]:
		child.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(zoom_row)
	zoom_row.zoom_notch.connect(func(notches: float) -> void: zoom_notch.emit(notches))
	zoom_row.zoom_to.connect(func(distance: float) -> void: zoom_to.emit(distance))
	HudSize.track(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_EXIT_TREE:
		finish_bake()


func _enter_tree() -> void:
	apply_hud_size()
	if not get_viewport().size_changed.is_connected(apply_hud_size):
		get_viewport().size_changed.connect(apply_hud_size)


func apply_hud_size() -> void:
	var wanted := _size_px()
	offset_right = -HudSize.px(RIGHT)
	offset_bottom = -HudSize.px(BOTTOM)
	offset_left = offset_right - wanted.x
	offset_top = offset_bottom - wanted.y
	zoom_row.size = MinimapZoomRow.SIZE * HudSize.factor()
	zoom_row.position = Vector2(wanted.x - zoom_row.size.x, -HudSize.px(ZOOM_ROW))
	zoom_row.queue_redraw()
	_place_land(wanted)


## Size on the screen: the big map keeps the map's shape and ends under the time line.
func _size_px() -> Vector2:
	if not big or _bounds.size.x <= 0.0:
		return SMALL * HudSize.factor()
	var width := HudSize.px(BIG_WIDTH)
	var shape := _bounds.size.y / _bounds.size.x
	if is_inside_tree():
		var room := (
			get_viewport_rect().size
			- Vector2(RIGHT * 2.0, BOTTOM + TOP_KEPT + ZOOM_ROW) * HudSize.factor()
		)
		width = minf(width, minf(room.x, room.y / shape))
	return Vector2(width, width * shape).round()


# --- feeding ------------------------------------------------------------------------------------


## The land of `grid` inside `bounds` (the camera's map rectangle, world units). Main thread, once.
func setup_map(grid: HexGrid, cover: LandCover, bounds: Rect2) -> void:
	finish_bake()
	_bounds = bounds
	_frame = bounds
	_wanted = Rect2()
	_cover.texture = _cover_texture(cover)
	var palette := PackedColorArray(COVER_COLORS)
	var material_v4 := ShaderMaterial.new()
	material_v4.shader = _SHADER
	material_v4.set_shader_parameter(&"cover", _cover.texture)
	material_v4.set_shader_parameter(&"palette", palette)
	_cover.material = material_v4
	var roads := grid.roads() if grid.may_have_roads() else null
	var buildings := grid.buildings() if grid.may_have_buildings() else null
	var water := grid.water()
	if roads != null or buildings != null or water != null:
		_baked_size = BattleMinimapBake.size_for(bounds)
		_bake_task = WorkerThreadPool.add_task(
			_bake.bind(roads, buildings, water), false, "minimap roads and buildings"
		)
	apply_hud_size()


func _bake(roads: RoadGeometry, buildings: BuildingGeometry, water: WaterGeometry) -> void:
	_baked = BattleMinimapBake.draw(roads, buildings, water, _bounds, _baked_size)


## Takes the worker's picture, waiting for it when it is not ready.
func finish_bake() -> void:
	if _bake_task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_bake_task)
	_bake_task = -1
	var image := Image.create_from_data(
		_baked_size.x, _baked_size.y, false, Image.FORMAT_RGBA8, _baked
	)
	_baked = PackedByteArray()
	image.fix_alpha_edges()
	image.generate_mipmaps()
	_features.texture = ImageTexture.create_from_image(image)


## The map's land cover as one R8 texture; a map without a raster is sampled at low resolution.
func _cover_texture(cover: LandCover) -> ImageTexture:
	var image: Image
	if cover != null and cover.has_raster():
		image = Image.create_from_data(
			cover.width, cover.height, false, Image.FORMAT_R8, cover.cells()
		)
		var cell := cover.cell_size
		var last := Vector2i(cover.width, cover.height)
		var from := Vector2i(((_bounds.position - cover.origin) / cell + Vector2(0.5, 0.5)).floor())
		var to := Vector2i(((_bounds.end - cover.origin) / cell + Vector2(0.5, 0.5)).ceil())
		from = from.clamp(Vector2i.ZERO, last)
		to = to.clamp(Vector2i.ZERO, last)
		if to.x - from.x >= 2 and to.y - from.y >= 2:
			image = image.get_region(Rect2i(from, to - from))
	else:
		var columns := int(SMALL.x * 0.25)
		var rows := int(SMALL.y * 0.25)
		var bytes := PackedByteArray()
		bytes.resize(columns * rows)
		for j in rows:
			for i in columns:
				var at := (
					_bounds.position
					+ _bounds.size * Vector2(i + 0.5, j + 0.5) / Vector2(columns, rows)
				)
				bytes[j * columns + i] = (
					cover.class_at(at.x, at.y) if cover != null else LandCover.Kind.OPEN
				)
		image = Image.create_from_data(columns, rows, false, Image.FORMAT_R8, bytes)
	return ImageTexture.create_from_image(image)


## The units the player may know of (BattleKnowledge decides) and the goals; nothing is drawn again
## when they are as before.
func show_state(
	state: GameState, knowledge: BattleKnowledge, selected: Array[int], world_of: Callable
) -> void:
	var units: Array[Dictionary] = []
	var points := PackedVector2Array()
	for unit in knowledge.units(state):
		if not state.is_placed(unit.id):
			continue  # not on the map yet (TASK-346f)
		var world: Vector3 = world_of.call(unit.position)
		points.append(Vector2(world.x, world.z))
		(
			units
			. append(
				{
					"id": unit.id,
					"world": points[-1],
					"own": unit.owner_id == knowledge.viewer,
					"nato": BattleKnowledge.is_nato(state, unit.owner_id),
					"chosen": selected.has(unit.id),
				}
			)
		)
	var goals: Array[Dictionary] = []
	var owners := BattleTimeLineModel.goals(state)
	for i in owners.size():
		var centre: Vector3 = world_of.call(state.objectives.points[i])
		var colour := HudColors.ICE
		if owners[i] != HudTimeLine.Goal.NONE:
			colour = HudColors.side(owners[i] == HudTimeLine.Goal.NATO)
		points.append(Vector2(centre.x, centre.z))
		(
			goals
			. append(
				{
					"world": points[-1],
					"radius": MapScale.to_units(state.objectives.radius_m),
					"colour": colour,
					"name": tr("Goal %d") % (i + 1),
				}
			)
		)
	if units == _units and goals == _goals:
		return
	_units = units
	_goals = goals
	var pad := MapScale.to_units(PAD_M)
	_wanted = BattleMinimapFrame.follow(
		_wanted,
		BattleMinimapFrame.around(
			points, _bounds, SMALL.x / SMALL.y, pad, MapScale.to_units(SMALLEST_M)
		),
		points,
		pad
	)
	_place_land(size if size.x > 0.0 else _size_px())
	_redraw_marks()


## Outlines an area (`points`: world XZ, the ring's corners) in `colour`; empty clears it.
func set_outline(points: PackedVector2Array, colour := HudColors.NATO) -> void:
	_outline = points
	if not points.is_empty():
		_outline.append(points[0])
	_outline_colour = colour
	_redraw_marks()


func has_outline() -> bool:
	return not _outline.is_empty()


## Camera pose: look-at point on the ground (XZ), yaw, distance, pitch, field of view (degrees),
## height of the look-at point and the screen aspect (width / height). Called every frame.
func set_camera(
	target: Vector2,
	yaw: float,
	distance: float,
	pitch: float,
	fov_degrees: float,
	look_height: float,
	aspect: float
) -> void:
	if _bake_task >= 0 and WorkerThreadPool.is_task_completed(_bake_task):
		finish_bake()
	if _bounds.size == Vector2.ZERO or fov_degrees <= 0.0:
		return
	var corners := MinimapMath.footprint(
		target, look_height, yaw, distance, pitch, fov_degrees, aspect, _bounds.size.length() * 2.0
	)
	if corners == _footprint:
		return
	_footprint = corners
	_seen.queue_redraw()


## Marks the units `ids` without looking at the state again (while events play it is ahead).
func select(ids: Array[int]) -> void:
	var changed := false
	for unit in _units:
		var chosen: bool = ids.has(unit["id"])
		changed = changed or unit["chosen"] != chosen
		unit["chosen"] = chosen
	if changed:
		_redraw_marks()


func toggle_big() -> void:
	big = not big
	_dragging = false
	apply_hud_size()
	_redraw_marks()


## The map point of unit `id` in local pixels, (-1, -1) when it is not on the map.
func unit_point(id: int) -> Vector2:
	for unit in _units:
		if unit["id"] == id:
			return map_point(unit["world"])
	return Vector2(-1, -1)


func map_point(world: Vector2) -> Vector2:
	return MinimapMath.world_to_map(world, _frame, _area())


## World rectangle in view.
func frame() -> Rect2:
	return _frame


## How often the land and the marks were drawn so far (tests: only when their data changes).
func redraws() -> Vector2i:
	return Vector2i(_land_redraws, _mark_redraws)


func _area() -> Rect2:
	return Rect2(Vector2.ZERO, _shown_size())


func _shown_size() -> Vector2:
	return Vector2(offset_right - offset_left, offset_bottom - offset_top)


## Puts the land's pictures so that the frame fills the box; nothing is redrawn while it stays.
func _place_land(box: Vector2) -> void:
	if _bounds.size.x <= 0.0:
		return
	_frame = _bounds if big or _wanted.size.x <= 0.0 else _wanted
	var k := box.x / _frame.size.x
	var at := (_bounds.position - _frame.position) * k
	var full := _bounds.size * k
	if _cover.position.is_equal_approx(at) and _cover.size.is_equal_approx(full):
		return
	_land_redraws += 1
	for rect: TextureRect in [_cover, _features]:
		rect.position = at
		rect.size = full
	(_cover.material as ShaderMaterial).set_shader_parameter(&"out_size", full)
	_seen.queue_redraw()
	_redraw_marks()


func _redraw_marks() -> void:
	_mark_redraws += 1
	_marks.queue_redraw()


# --- drawing ------------------------------------------------------------------------------------


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), HudColors.INK)


## What the camera does not see is dimmed, what it sees has a white line round it.
func _paint_seen(canvas: Control) -> void:
	if _footprint.is_empty():
		return
	var view := PackedVector2Array()
	for corner in _footprint:
		view.append(map_point(corner))
	var box := Rect2(Vector2.ZERO, canvas.size)
	# Two halves cut through the view, so that what is left of each has no hole in it.
	var middle := clampf(
		(view[0].x + view[1].x + view[2].x + view[3].x) * 0.25, 1.0, box.end.x - 1.0
	)
	for half: Rect2 in [
		Rect2(0.0, 0.0, middle, box.size.y), Rect2(middle, 0.0, box.end.x - middle, box.size.y)
	]:
		for piece in Geometry2D.clip_polygons(_corners(half), view):
			if not Geometry2D.triangulate_polygon(piece).is_empty():
				canvas.draw_colored_polygon(piece, SEEN_DIM)
	view.append(view[0])
	canvas.draw_polyline(view, Color(Color.WHITE, 0.9), HudPaint.stroke(1.3), true)


static func _corners(box: Rect2) -> PackedVector2Array:
	return PackedVector2Array(
		[
			box.position,
			Vector2(box.end.x, box.position.y),
			box.end,
			Vector2(box.position.x, box.end.y)
		]
	)


func _paint_marks(canvas: Control) -> void:
	var k := HudSize.factor()
	_paint_outline(canvas)
	_paint_goals(canvas, false)
	for chosen: bool in [false, true]:  # the selected one is never covered
		for unit in _units:
			if unit["chosen"] == chosen:
				_paint_unit(canvas, unit, k * (MANY_SCALE if _units.size() > MANY else 1.0))
	_paint_goals(canvas, true)
	_paint_scale(canvas, k)
	var north := NORTH.get_center() * k
	HudPaint.text(
		canvas, Vector2(north.x, 13.0 * k), "N", 10, Color.WHITE, true, HudPaint.Align.CENTER
	)
	canvas.draw_polyline(
		PackedVector2Array(
			[north + Vector2(-4, 8) * k, north + Vector2(0, 2) * k, north + Vector2(4, 8) * k]
		),
		Color.WHITE,
		HudPaint.stroke(1.3),
		true
	)
	var button := button_rect()
	canvas.draw_rect(button, Color("#0c3c70e6"))
	canvas.draw_rect(button, Color(HudColors.NATO, 0.6), false, 1.0)
	HudPaint.text(
		canvas,
		Vector2(button.get_center().x, HudPaint.centred_baseline(button.get_center().y, 11, true)),
		"M",
		11,
		HudColors.ICE,
		true,
		HudPaint.Align.CENTER,
		false
	)
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), BORDER, false, 1.0)


func _paint_outline(canvas: Control) -> void:
	if _outline.is_empty():
		return
	var line := PackedVector2Array()
	for p in _outline:
		line.append(map_point(p))
	var box := _corners(Rect2(Vector2.ZERO, canvas.size))
	for piece in Geometry2D.intersect_polyline_with_polygon(line, box):
		canvas.draw_polyline(piece, _outline_colour, HudPaint.stroke(1.5), true)


## The areas lie under the units, their rings and names over them.
func _paint_goals(canvas: Control, over_units: bool) -> void:
	var per_unit := MinimapMath.scale(_frame, _area())
	for goal in _goals:
		var at := map_point(goal["world"])
		var radius := maxf(float(goal["radius"]) * per_unit, HudSize.px(5.0))
		var colour: Color = goal["colour"]
		if not over_units:
			canvas.draw_circle(at, radius, Color(colour, 0.28), true, -1.0, true)
			continue
		HudPaint.ring(canvas, at, radius, colour, 1.8)
		if big:
			var under := at + Vector2(0.0, radius + HudSize.px(12.0))
			HudPaint.text(
				canvas, under, goal["name"], 11, Color.WHITE, false, HudPaint.Align.CENTER
			)


func _paint_unit(canvas: Control, unit: Dictionary, k: float) -> void:
	var at := map_point(unit["world"])
	var ink := NATO_MARK if unit["nato"] else RUSSIA_MARK
	if unit["chosen"]:
		ink = Color.WHITE
		var ring := HudSize.px(11.5)
		HudPaint.ring(canvas, at, ring, HudColors.INK, 4.0)
		HudPaint.ring(canvas, at, ring, Color.WHITE, 1.8)
	var shape := PackedVector2Array()
	if unit["own"]:
		shape = _corners(Rect2(at - Vector2(6.5, 5.0) * k, Vector2(13, 10) * k))
	else:
		for way: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			shape.append(at + way * 7.5 * k)
	canvas.draw_colored_polygon(shape, ink)
	shape.append(shape[0])
	canvas.draw_polyline(shape, HudColors.INK, HudPaint.stroke(1.5), true)


func _paint_scale(canvas: Control, k: float) -> void:
	var length := MapScale.to_units(1000.0) * MinimapMath.scale(_frame, _area())
	if length <= 0.0 or length > canvas.size.x * 0.6:
		return
	var from := Vector2(8.0 * k, canvas.size.y - 12.0 * k)
	var to := from + Vector2(length, 0.0)
	var tick := Vector2(0.0, 3.0 * k)
	canvas.draw_line(from, to, Color.WHITE, maxf(1.0, k))
	canvas.draw_line(from - tick, from + tick, Color.WHITE, maxf(1.0, k))
	canvas.draw_line(to - tick, to + tick, Color.WHITE, maxf(1.0, k))
	HudPaint.text(canvas, to + Vector2(5.0, 4.0) * k, "1 km", 10, Color.WHITE)


# --- input --------------------------------------------------------------------------------------


func button_rect() -> Rect2:
	var k := HudSize.factor()
	return Rect2(
		Vector2(_shown_size().x + BUTTON.position.x * k, BUTTON.position.y * k), BUTTON.size * k
	)


func _get_tooltip(at: Vector2) -> String:
	if button_rect().has_point(at):
		return tr("Whole map or units only (key M)")
	if Rect2(NORTH.position * HudSize.factor(), NORTH.size * HudSize.factor()).has_point(at):
		return tr("Turn the view north")
	return ""


func _gui_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		if _dragging:
			_navigate(motion.position, true)
			accept_event()
		return
	var click := event as InputEventMouseButton
	if click == null:
		return
	accept_event()
	if click.button_index == MOUSE_BUTTON_LEFT:
		if click.pressed:
			_press(click.position)
		else:
			_dragging = false
	elif click.pressed and click.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom_notch.emit(-1.0)
	elif click.pressed and click.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom_notch.emit(1.0)


func _press(at: Vector2) -> void:
	if button_rect().has_point(at):
		toggle_big()
		return
	if Rect2(NORTH.position * HudSize.factor(), NORTH.size * HudSize.factor()).has_point(at):
		north_pressed.emit()
		return
	var id := unit_at(at)
	if id >= 0:
		unit_chosen.emit(id)
		return
	_dragging = true
	_navigate(at, false)


## The nearest unit mark under local pixel `at`, -1 = none.
func unit_at(at: Vector2) -> int:
	var best := -1
	var nearest := HudSize.px(PICK)
	for unit in _units:
		var distance := map_point(unit["world"]).distance_to(at)
		if distance <= nearest:
			nearest = distance
			best = unit["id"]
	return best


func _navigate(at: Vector2, live: bool) -> void:
	var world := MinimapMath.map_to_world(at.clamp(Vector2.ZERO, _shown_size()), _frame, _area())
	navigate.emit(CameraMath.clamp_target(world, _bounds, CameraRig.CLAMP_MARGIN), live)
