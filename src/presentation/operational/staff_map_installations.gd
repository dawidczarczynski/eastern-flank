class_name StaffMapInstallations
extends Control
## The installation markers of the staff map (TASK-097a) in screen space, one
## StaffMapInstallationMarker per installation of both sides (no fog yet), placed up-left of the
## hex centre so a formation counter on the same hex stays readable. StaffMap calls layout() when
## the camera moved and refresh() after every event; picking is a 2D hit test (marker_at).
## Reads the OperationalState only.

## Offset of a marker from its hex centre on screen.
const OFFSET := Vector2(-26, -22)
## What an installation gives (translation keys, English text), per class.
const GIVES := {
	&"airfield": "Fire support in nearby battles",
	&"depot": "Supply for nearby formations",
	&"c2": "Command and control of the front",
	&"air_defence": "Intercepts incoming strikes",
}
const CLASS_NAMES := {
	&"airfield": "Airfield",
	&"depot": "Depot",
	&"c2": "Command post",
	&"air_defence": "Air defence",
}

## Badges glide to a new place beside their point instead of jumping (`ease_shifts`).
var animate := false

var _state: OperationalState
var _palette: StaffMapPalette
var _markers := {}  # StringName -> StaffMapInstallationMarker
var _points := {}  # StringName -> Vector2 (screen, hex centre)
var _hovered: StringName = &""
var _depth := 1.0
var _shift := {}  # StringName -> Vector2: marker from its hex centre
var _goal := {}  # the shifts the badges glide to


func _init() -> void:
	name = "Installations"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Facts for the hover card (pure): name, class name, country name, integrity %, what it gives.
## Texts are translated.
static func info(state: OperationalState, installation: Installation) -> Dictionary:
	var definition := CountryDefinition.find(state.country_at(installation.coord))
	var country := ""
	if definition != null:
		country = String(TranslationServer.translate(definition.display_name))
	return {
		"name": String(TranslationServer.translate(installation.display_name)),
		"class": String(TranslationServer.translate(CLASS_NAMES.get(installation.class_id, ""))),
		"country": country,
		"integrity": installation.integrity,
		"destroyed": installation.destroyed(),
		"gives": String(TranslationServer.translate(GIVES.get(installation.class_id, ""))),
		"owner": installation.owner,
		"air_defence": StaffMapAirDefence.card_model(state, installation),
	}


func build(state: OperationalState, palette: StaffMapPalette) -> void:
	_state = state
	_palette = palette
	for installation in state.installations:
		var marker := StaffMapInstallationMarker.new()
		marker.setup(installation, palette)
		marker.depth = _depth
		add_child(marker)
		_markers[installation.id] = marker


## HUD v4: the side whose installations are drawn as circles.
func set_viewer(player: int) -> void:
	for installation in _state.installations:
		marker(installation.id).own = installation.owner == player


## Slab depth of every marker (0 = flat map, 1 = tilted; StaffMapCounter.depth_for_pitch).
func set_depth(value: float) -> void:
	_depth = value
	for id: StringName in _markers:
		marker(id).depth = value


func marker(installation_id: StringName) -> StaffMapInstallationMarker:
	return _markers.get(installation_id) as StaffMapInstallationMarker


func marker_count() -> int:
	return _markers.size()


## Re-reads the integrities (after an event).
func refresh() -> void:
	for installation in _state.installations:
		var m := marker(installation.id)
		if m == null:
			continue
		if m.integrity != installation.integrity:
			m.set_integrity(installation.integrity)
		m.set_suppressed(installation.suppressed_rounds)


## `points`: installation id -> screen position of its hex centre.
func layout(points: Dictionary) -> void:
	_points = points
	var view_rect := Rect2(-1e5, -1e5, 2e5, 2e5)
	if is_inside_tree():
		view_rect = get_viewport_rect().grow(
			StaffMapInstallationMarker.RADIUS * StaffMapCounter.TILE_SCALE * 2.0
		)
	for id: StringName in _markers:
		var m := marker(id)
		var at: Vector2 = _points.get(id, Vector2(-1e6, -1e6)) + shift_of(id)
		m.visible = view_rect.has_point(at)
		m.position = at.round()


## Where the marker stands from its hex centre on screen.
func shift_of(id: StringName) -> Vector2:
	return _shift.get(id, Vector2.ZERO) if _palette != null and _palette.hud_v4 else OFFSET


## The same for the installation on hex `coord` (strikes know their target by its hex).
func shift_at(coord: Vector2i) -> Vector2:
	for installation in _state.installations:
		if installation.coord == coord:
			return shift_of(installation.id)
	return OFFSET


## HUD v4: chooses where the badges stand from their places on several plans of the whole map
## (`plans` = installation id -> place, blocked[k] = the goal marks of plans[k]). Returns the room
## they take on each plan.
func plan(plans: Array[Dictionary], blocked: Array) -> Array:
	var factor := HudSize.factor()
	var places: Array[PackedVector2Array] = []
	for points in plans:
		places.append(PackedVector2Array(points.values()))
	var shifts := StaffMapSymbolSpread.steady_badges(places, factor, blocked)
	var rooms: Array = []
	for k in plans.size():
		var rects: Array[Rect2] = []
		for i in shifts.size():
			rects.append(StaffMapSymbolSpread.badge_rect(places[k][i] + shifts[i], factor))
		rooms.append(rects)
	var ids := plans[0].keys()
	for i in ids.size():
		_goal[ids[i]] = shifts[i]
		if not animate or not _shift.has(ids[i]):
			_shift[ids[i]] = shifts[i]
	return rooms


## Moves the badges on towards their planned places; true while one still moves.
func ease_shifts(share: float) -> bool:
	var moving := false
	for id: StringName in _goal:
		var next := StaffMapSymbolSpread.nearer(_shift[id], _goal[id], share)
		moving = moving or next != _shift[id]
		_shift[id] = next
	return moving


## Screen rects of all markers, also of those outside the screen.
func screen_rects() -> Array[Rect2]:
	if _palette.hud_v4:
		var badges: Array[Rect2] = []
		for id: StringName in _points:
			var centre: Vector2 = _points[id] + shift_of(id)
			badges.append(StaffMapSymbolSpread.badge_rect(centre, HudSize.factor()))
		return badges
	var half := Vector2.ONE * StaffMapInstallationMarker.RADIUS * StaffMapCounter.TILE_SCALE
	var rects: Array[Rect2] = []
	for id: StringName in _points:
		var at: Vector2 = _points[id]
		rects.append(Rect2(at + OFFSET - half, half * 2.0))
	return rects


## The id of the marker under a screen point, or &"".
func marker_at(screen: Vector2) -> StringName:
	var children := get_children()
	for i in range(children.size() - 1, -1, -1):  # topmost first
		var m := children[i] as StaffMapInstallationMarker
		if m != null and m.visible and m.hits(screen - m.position):
			return m.installation_id
	return &""


func set_hovered(installation_id: StringName) -> void:
	if installation_id == _hovered:
		return
	if _markers.has(_hovered):
		marker(_hovered).hovered = false
	_hovered = installation_id
	if _markers.has(installation_id):
		marker(installation_id).hovered = true
		move_child(marker(installation_id), -1)  # the pointed-at marker is never covered


func hovered() -> StringName:
	return _hovered
