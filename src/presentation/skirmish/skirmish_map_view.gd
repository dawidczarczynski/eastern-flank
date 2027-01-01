class_name SkirmishMapView
extends Control
## The map of the Skirmish page (TASK-345d, docs/design/hud_v4/screens.html): the land of the
## chosen place in the minimap's colours, where each side starts, the two goals and, when one side
## attacks, an arrow. The land is read once per place on a worker thread; only this control's
## drawing changes with the other choices.

const ZONE_ALPHA := 0.2
const GOAL_RADIUS := 19.0
const ARROW := 84.0
const GOAL_INK := Color("#def1ff")
const EDGE_TEXT := 10.0
const _SHADER := preload("res://assets/shaders/minimap_cover.gdshader")

## Off for the small picture of a place card: the land only.
var marked := true
## How much of the top, and of the bottom, the page cuts off (pixels): the words stay clear of it.
var cut_top := 0.0:
	set(value):
		cut_top = value
		_marks.queue_redraw()
## The land shown; null while it is read.
var data: SkirmishMapData
var _place: SkirmishPlace
var _mission: SkirmishMission
var _side: StringName
var _settings: SkirmishSettings
var _task := -1
var _task_place: SkirmishPlace
var _cover := TextureRect.new()
var _features := TextureRect.new()
var _marks := Control.new()


func _init() -> void:
	name = "SkirmishMap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for layer: Control in [_cover, _features, _marks]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(layer)
	for picture: TextureRect in [_cover, _features]:
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_SCALE
	_features.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var material_cover := ShaderMaterial.new()
	material_cover.shader = _SHADER
	material_cover.set_shader_parameter(&"palette", PackedColorArray(BattleMinimap.COVER_COLORS))
	_cover.material = material_cover
	_marks.draw.connect(_draw_marks)
	resized.connect(_on_resized)
	set_process(false)


## Shows `place` with the player of `side` and `mission`'s goals and starts.
func show_choice(
	settings: SkirmishSettings, side: StringName, place: StringName, mission: StringName
) -> void:
	_settings = settings
	_side = side
	_mission = settings.mission(mission)
	_place = settings.place(place)
	_read()


## Height over width of the cut (before it is read, that of the shipped cut).
func aspect() -> float:
	if data != null:
		return data.bounds.size.y / data.bounds.size.x
	var contact := ContactSettings.shipped()
	return contact.height * 1.5 / (contact.width * sqrt(3.0))


## Waits for the worker and shows what it read (screenshots, tests).
func finish() -> void:
	while _task >= 0:
		_take_task()


func _read() -> void:
	var found := SkirmishMapData.cached(_place.id)
	if found != null:
		_show(found)
		return
	data = null
	_cover.hide()
	_features.hide()
	_marks.queue_redraw()
	# Outside the tree (tests) nobody would wait for the worker.
	if _task >= 0 or not is_inside_tree():
		return  # a running one is taken first, then this place is read
	# The roads and rivers are drawn by the battle's scale, so set it here, on the main thread.
	MapScale.apply_map_id(ContactSettings.shipped().layer_for(_settings.theatre))
	_task_place = _place
	var place := _place
	var settings := _settings
	_task = WorkerThreadPool.add_task(
		func() -> void: SkirmishMapData.of(place, settings), false, "skirmish map"
	)
	set_process(true)


func _process(_delta: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		_take_task()


func _take_task() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	set_process(false)
	var found := SkirmishMapData.cached(_task_place.id)
	if _task_place == _place and found != null:
		_show(found)
	elif _task_place != _place:
		_read()


func _show(found: SkirmishMapData) -> void:
	data = found
	_cover.texture = ImageTexture.create_from_image(data.cover)
	_features.texture = ImageTexture.create_from_image(data.features)
	(_cover.material as ShaderMaterial).set_shader_parameter(&"cover", _cover.texture)
	_cover.show()
	_features.show()
	_on_resized()


func _on_resized() -> void:
	(_cover.material as ShaderMaterial).set_shader_parameter(
		&"out_size", Vector2(maxf(size.x, 1.0), maxf(size.y, 1.0))
	)
	_marks.queue_redraw()


func _enter_tree() -> void:
	if _place != null and data == null:
		_read.call_deferred()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		set_process(false)


func _draw_marks() -> void:
	if data == null or not marked:
		return
	var per_unit := size.x / data.bounds.size.x
	var player := _mission.player_index()
	var west_is_own := _side == _settings.sides[0]
	for i in 2:
		var side_index := player if i == 0 else 1 - player
		var west := (i == 0) == west_is_own
		_draw_zone(west, _zone_width(side_index, per_unit), i == 0)
	_draw_goals(per_unit, player)
	_draw_corner(tr("You start here"), west_is_own, true)
	_draw_corner(tr("Enemy"), not west_is_own, false)


## How far `player`'s start reaches in from its edge, in pixels: its third of the cut, or for a
## side around the goals as far as its units are put.
func _zone_width(player: int, per_unit: float) -> float:
	var around := (
		_mission.layout == SkirmishMission.Layout.AROUND_GOALS
		and player != _mission.attacking_player()
	)
	if not around:
		return size.x / 3.0
	var reach := ContactSettings.shipped().defender_radius_m * data.units_per_metre
	return size.x * 0.5 + reach * per_unit


func _draw_zone(west: bool, width: float, own: bool) -> void:
	var from := 0.0 if west else size.x - width
	_marks.draw_rect(Rect2(from, 0.0, width, size.y), Color(_colour(own), ZONE_ALPHA))


func _colour(own: bool) -> Color:
	var nato := (_side == _settings.sides[0]) == own
	return HudColors.NATO if nato else HudColors.RUSSIA


func _draw_goals(per_unit: float, player: int) -> void:
	var colour := GOAL_INK
	if _mission.goals == SkirmishMission.Goals.DEFENDERS:
		colour = _colour(player != _mission.attacking_player())
	var radius := HudSize.px(GOAL_RADIUS)
	for i in data.goals.size():
		var at := (data.goals[i] - data.bounds.position) * per_unit
		_marks.draw_circle(at, radius, Color(colour, 0.3))
		_marks.draw_circle(at, radius, colour, false, HudSize.px(2.0), true)
		var under := at + Vector2(0.0, radius + HudSize.px(EDGE_TEXT))
		if under.y + HudSize.px(4.0) > size.y - cut_top:  # cut off there: above the goal
			under.y = at.y - radius - HudSize.px(5.0)
		HudPaint.text(
			_marks, under, tr("Goal %d") % (i + 1), 11, Color.WHITE, true, HudPaint.Align.CENTER
		)
	if _mission.attacking_player() >= 0 and not data.goals.is_empty():
		_draw_arrow(per_unit, player)


## From the attacker's side towards the southern goal.
func _draw_arrow(per_unit: float, player: int) -> void:
	var own_attacks := player == _mission.attacking_player()
	var west := own_attacks == (_side == _settings.sides[0])
	var way := 1.0 if west else -1.0
	var goal := (data.goals[data.goals.size() - 1] - data.bounds.position) * per_unit
	var tip := goal - Vector2(way * HudSize.px(GOAL_RADIUS + 6.0), 0.0)
	var tail := tip - Vector2(way * HudSize.px(ARROW), 0.0)
	var colour := Color.WHITE if own_attacks else _colour(false)
	var width := HudSize.px(2.5)
	_marks.draw_line(tail, tip, colour, width, true)
	var head := HudSize.px(9.0)
	var barbs := PackedVector2Array(
		[tip + Vector2(-way * head, -head * 0.66), tip, tip + Vector2(-way * head, head * 0.66)]
	)
	_marks.draw_polyline(barbs, colour, width, true)


func _draw_corner(words: String, left: bool, bold: bool) -> void:
	var at := Vector2(HudSize.px(EDGE_TEXT), cut_top + HudSize.px(18.0))
	if not left:
		at.x = size.x - at.x
	var align := HudPaint.Align.LEFT if left else HudPaint.Align.RIGHT
	HudPaint.text(_marks, at, words, 13, Color.WHITE, bold, align)
