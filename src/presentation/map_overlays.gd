class_name MapOverlays
extends Node3D
## The marks of orders on the ground of the battle (TASK-211): the reach area of the selected unit,
## the range circles with the ground direct fire cannot see, the circles of targets and of the
## cursor's aim point. Takes metre points and models (ReachField, RangeOverlayModel, RangeSight);
## knows no rules. Every layer is a GroundSheet drawn by its shader, so showing a shape costs a
## texture or a few uniforms; the sight rays are traced on a worker thread, one shape at a time.

## Style numbers of ground_circles.gdshader.
enum Style { RUSSIA, NATO, AIM, AIM_BAD }

const REACH_SHADER := preload("res://assets/shaders/reach_area.gdshader")
const RANGE_SHADER := preload("res://assets/shaders/range_circles.gdshader")
const CIRCLE_SHADER := preload("res://assets/shaders/ground_circles.gdshader")
const MAX_CIRCLES := 48
## Fill and line colours by Style (sRGB, alpha).
const FILLS: Array[Color] = [
	Color(1.0, 0.5, 0.44, 0.2),
	Color(0.35, 0.65, 1.0, 0.2),
	Color(0.87, 0.945, 1.0, 0.22),
	Color(1.0, 0.5, 0.44, 0.12),
]
const LINES: Array[Color] = [
	Color(1.0, 0.5, 0.44, 0.95),
	Color(0.55, 0.78, 1.0, 0.95),
	Color(0.87, 0.945, 1.0, 1.0),
	Color(1.0, 0.5, 0.44, 0.95),
]
const SIGHT_CACHE := 8

## World units per metre (the battle sets it from its map and tile size).
var units_per_metre := 1.0 / MapScale.metres_per_unit
## Milliseconds the last reach / range update took on the calling thread.
var reach_ms := 0.0
var range_ms := 0.0

var _reach := GroundSheet.new()
var _range := GroundSheet.new()
var _targets := GroundSheet.new()
var _aim := GroundSheet.new()
var _labels: GroundRangeLabels
var _height := Callable()
var _area: NavArea
var _range_key: Array = []
var _sight: RangeSight
var _sights := {}  # key -> RangeSight
var _sight_keys: Array = []
var _job := -1  # the WorkerThreadPool task tracing _job_sight
var _job_sight: RangeSight


func _init() -> void:
	name = "MapOverlays"
	process_mode = Node.PROCESS_MODE_ALWAYS


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_end_job()


## Lays the layers on `lattice`.
func setup(lattice: TerrainLattice) -> void:
	var heights := GroundSheet.height_texture(lattice)
	_reach.setup(REACH_SHADER, lattice, heights)
	_range.setup(RANGE_SHADER, lattice, heights)
	_targets.setup(CIRCLE_SHADER, lattice, heights)
	_aim.setup(CIRCLE_SHADER, lattice, heights)
	_reach.name = "Reach"
	_range.name = "Range"
	_targets.name = "Targets"
	_aim.name = "Aim"
	_height = lattice.mesh_height_at
	for sheet: GroundSheet in [_targets, _aim]:
		sheet.material.set_shader_parameter(&"fills", _packed(FILLS))
		sheet.material.set_shader_parameter(&"lines", _packed(LINES))
	for sheet: GroundSheet in [_range, _reach, _targets, _aim]:
		if sheet.get_parent() == null:
			add_child(sheet)
	_end_job()
	_sight = null
	_area = null
	_range_key = []
	_sights.clear()
	_sight_keys.clear()


## The ring labels go to `hud_root`; `clear_area` and `taken` as in GroundRangeLabels.
func add_labels(hud_root: Control, clear_area := Callable(), taken := Callable()) -> void:
	_labels = GroundRangeLabels.new()
	_labels.clear_area = clear_area
	_labels.taken = taken
	hud_root.add_child(_labels)
	hud_root.move_child(_labels, 0)


## The reach area `area` (null or nothing reached: none). The same area again costs nothing.
func show_reach(area: NavArea) -> void:
	if area != null and area == _area and _reach.visible:
		return
	_area = area
	if area == null or area.boundary.is_empty():
		_reach.hide()
		return
	var started := Time.get_ticks_usec()
	var material := _reach.material
	material.set_shader_parameter(&"cells", ImageTexture.create_from_image(ReachField.image(area)))
	material.set_shader_parameter(&"area_origin", ReachField.origin_m(area) * units_per_metre)
	material.set_shader_parameter(&"cell_size", area.cell_size_m * units_per_metre)
	_reach.cover(_world_rect(ReachField.bounds_m(area)))
	reach_ms = (Time.get_ticks_usec() - started) / 1000.0


func clear_reach() -> void:
	_area = null
	_reach.hide()


## The range circles of `model` (RangeOverlayModel.build) round metre point `at`; `lines` (made with
## the smoke circles `smoke`, over a TacticalMap.sight_copy: a worker thread asks them) and the
## map's `bounds_m` give the sight shape of direct fire. The same again costs nothing.
func show_range(
	at: Vector2, model: Dictionary, lines: SightLines, smoke: PackedVector3Array, bounds_m: Rect2
) -> void:
	var key := [at, model["min_m"], model["effective_m"], model["max_m"], model["indirect"], smoke]
	if key == _range_key and _range.visible:
		return
	var started := Time.get_ticks_usec()
	_range_key = key
	var centre := at * units_per_metre
	var far: float = model["max_m"] * units_per_metre
	var material := _range.material
	material.set_shader_parameter(&"centre", centre)
	material.set_shader_parameter(&"r_min", model["min_m"] * units_per_metre)
	material.set_shader_parameter(&"r_effective", model["effective_m"] * units_per_metre)
	material.set_shader_parameter(&"r_max", far)
	var rings := PackedFloat32Array()
	for ring: int in model["rings_m"]:
		rings.append(ring * units_per_metre)
	material.set_shader_parameter(&"ring_count", rings.size())
	rings.resize(RangeOverlayModel.MAX_RINGS)
	material.set_shader_parameter(&"rings", rings)
	_sight = null
	material.set_shader_parameter(&"use_sight", false)
	if not model["indirect"] and lines != null:
		_sight = _sight_of(key, at, model["max_m"], lines, bounds_m)
		if _sight.is_done():
			_apply_sight()
	_range.cover(Rect2(centre - Vector2(far, far), Vector2(far, far) * 2.0).grow(0.05))
	_show_labels(at, model)
	range_ms = (Time.get_ticks_usec() - started) / 1000.0


func clear_range() -> void:
	_range_key = []
	_sight = null
	_range.hide()
	if _labels != null:
		_labels.show_labels([] as Array[Dictionary])


## What the ring labels keep off has changed.
func refresh_labels() -> void:
	if _labels != null:
		_labels.queue_redraw()


## Circles of the targets: [{at (metres), radius_m, style}], and the `band` an order may be aimed
## in ({at, min_m, max_m}, {} = none).
func show_targets(circles: Array[Dictionary], band := {}) -> void:
	_show_circles(_targets, circles, band)


## The cursor's circle at the exact metre point `at`; `ok` = the order may be aimed there.
func show_aim(at: Vector2, radius_m: float, ok: bool) -> void:
	var circle := {"at": at, "radius_m": radius_m, "style": Style.AIM if ok else Style.AIM_BAD}
	_show_circles(_aim, [circle] as Array[Dictionary], {})


## A circle at every place ([{at, radius_m}]) the units of a group would go to.
func show_places(places: Array[Dictionary]) -> void:
	var circles: Array[Dictionary] = []
	for place in places:
		circles.append({"at": place["at"], "radius_m": place["radius_m"], "style": Style.AIM})
	_show_circles(_aim, circles, {})


func clear_aim() -> void:
	_aim.hide()


func clear_targets() -> void:
	_targets.hide()


func clear() -> void:
	clear_reach()
	clear_range()
	clear_targets()
	clear_aim()


## Traces what is left of the sight rays at once (tests, screenshots).
func finish_sight() -> void:
	_end_job()
	if _sight != null and not _sight.is_done():
		_sight.stop = false
		_sight.advance()
	if _sight != null:
		_apply_sight()


func sight() -> RangeSight:
	return _sight


## Shows a speck of every layer at metre point `at`, so their pipelines compile behind the loading
## screen; `end_warm_up` hides them.
func warm_up(at: Vector2) -> void:
	var speck := Rect2(at * units_per_metre, Vector2.ONE * 0.5)
	for sheet: GroundSheet in [_reach, _range, _targets, _aim]:
		sheet.cover(speck)


func end_warm_up() -> void:
	clear()


func _process(_delta: float) -> void:
	if _job >= 0:
		_job_sight.stop = _job_sight != _sight  # another unit is looked at now
		if not WorkerThreadPool.is_task_completed(_job):
			return
		var traced := _job_sight
		_end_job()
		if traced == _sight and traced.is_done():
			_apply_sight()
	if _sight != null and not _sight.is_done():
		_sight.stop = false
		_job_sight = _sight
		_job = WorkerThreadPool.add_task(_sight.advance, false, "Range sight")


## Stops the worker thread's tracing; what it traced stays.
func _end_job() -> void:
	if _job < 0:
		return
	_job_sight.stop = true
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	_job_sight = null


func _sight_of(
	key: Array, at: Vector2, max_m: float, lines: SightLines, bounds_m: Rect2
) -> RangeSight:
	if _sights.has(key):
		return _sights[key]
	var made := RangeSight.new(lines, at, max_m, bounds_m)
	if _sight_keys.size() >= SIGHT_CACHE:
		_sights.erase(_sight_keys.pop_front())
	_sights[key] = made
	_sight_keys.append(key)
	return made


func _apply_sight() -> void:
	var material := _range.material
	material.set_shader_parameter(&"sight", ImageTexture.create_from_image(_sight.image()))
	material.set_shader_parameter(&"sight_reach", _sight.reach_m * units_per_metre)
	material.set_shader_parameter(&"use_sight", true)


## Every ring with its distance, the ranges themselves first.
func _show_labels(at: Vector2, model: Dictionary) -> void:
	if _labels == null:
		return
	var rings: Array[Dictionary] = []
	if model["effective_m"] > 0:
		rings.append(_ring_label(at, model["effective_m"], tr("effective %s")))
	rings.append(_ring_label(at, model["max_m"], tr("max %s")))
	for ring: int in model["rings_m"]:
		rings.append(_ring_label(at, ring, "%s"))
	_labels.show_labels(rings)


func _ring_label(at: Vector2, metres: int, wording: String) -> Dictionary:
	var points := PackedVector3Array()
	for bearing in GroundRangeLabels.BEARINGS:
		var p := (at + Vector2.from_angle(bearing) * metres) * units_per_metre
		points.append(Vector3(p.x, float(_height.call(p.x, p.y)), p.y))
	var whole := "%d km" % (metres / 1000)
	var text := whole if metres % 1000 == 0 else RangeText.metres(metres)
	return {"text": wording % text, "points": points}


func _show_circles(sheet: GroundSheet, circles: Array[Dictionary], band: Dictionary) -> void:
	var packed := PackedVector4Array()
	var rect := Rect2()
	for circle: Dictionary in circles.slice(0, MAX_CIRCLES):
		var p: Vector2 = circle["at"] * units_per_metre
		var radius: float = circle["radius_m"] * units_per_metre
		packed.append(Vector4(p.x, p.y, radius, circle["style"]))
		# Room for a circle drawn at its smallest size seen from the overview.
		var box := Rect2(p, Vector2.ZERO).grow(maxf(radius, 1.0))
		rect = box if rect.size == Vector2.ZERO else rect.merge(box)
	var band_value := Vector4.ZERO
	if not band.is_empty():
		var p: Vector2 = band["at"] * units_per_metre
		var far: float = band["max_m"] * units_per_metre
		band_value = Vector4(p.x, p.y, band["min_m"] * units_per_metre, far)
		var box := Rect2(p, Vector2.ZERO).grow(far + 0.05)
		rect = box if rect.size == Vector2.ZERO else rect.merge(box)
	if rect.size == Vector2.ZERO:
		sheet.hide()
		return
	sheet.material.set_shader_parameter(&"count", packed.size())
	packed.resize(MAX_CIRCLES)
	sheet.material.set_shader_parameter(&"circles", packed)
	sheet.material.set_shader_parameter(&"band", band_value)
	sheet.cover(rect)


func _world_rect(bounds_m: Rect2) -> Rect2:
	return Rect2(bounds_m.position * units_per_metre, bounds_m.size * units_per_metre)


## `source_color` uniform arrays take a packed array of sRGB colours.
static func _packed(colours: Array[Color]) -> PackedColorArray:
	var out := PackedColorArray()
	for c in colours:
		out.append(c)
	return out
