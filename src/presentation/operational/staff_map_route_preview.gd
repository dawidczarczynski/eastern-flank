class_name StaffMapRoutePreview
extends RefCounted
## Route preview of the staff map (TASK-092c): for the selected own formation and the hex under
## the cursor it plans the route (StaffMapRoute, OperationalRoutes) and shows the ribbon,
## the clock times on it, the target mark and what else the player must know. Read-only: it never
## executes a command (rule 3). Hover is debounced: a new hex is planned at most every
## DEBOUNCE_MSEC, the last one always.

const DEBOUNCE_MSEC := 60
const ALT_LINE_PX := 1.3
const ALT_OPACITY := 0.6
const OFF := Vector2i(-100000, -100000)

var _ribbon: StaffMapRouteRibbon
var _marks: StaffMapRouteMarks
var _relief: StaffMapRelief
var _palette: StaffMapPalette
var _movement: OperationalMovement
var _state: OperationalState
var _formation_id: StringName = &""
var _hex := OFF
var _editing := false  # the aimed line re-aims an issued order: the label says its cost
var _posture_override: StringName = &""
var _shown_posture: StringName = &""
var _dirty := false
var _last_msec := -DEBOUNCE_MSEC
var _shown := {}  # the last preview() result (for tests and the panel)
var _plans := 0
var _flowing := false
var _alt_ribbon: StaffMapRouteRibbon  # the thin line of the other posture (TASK-153 stage 2)
var _alt_plans := 0
var _extras := {}  # the last shown {conflict, alternative}


func _init(
	ribbon: StaffMapRouteRibbon,
	marks: StaffMapRouteMarks,
	relief: StaffMapRelief,
	palette: StaffMapPalette
) -> void:
	_ribbon = ribbon
	_marks = marks
	_relief = relief
	_palette = palette
	_movement = OperationalMovement.shipped()


## The previewed formation (&"" or not found: no preview). `state` is the live OperationalState.
func set_formation(state: OperationalState, formation_id: StringName) -> void:
	_state = state
	_formation_id = formation_id
	var formation := _formation()
	if formation != null:
		var colour := StaffMapFormations.side_colour(_palette, formation.owner_id)
		_marks.colour = colour.lightened(0.5)
	_request()


## The hex under the cursor (OFF / no tile: hides the preview).
func set_hex(hex: Vector2i) -> void:
	if hex == _hex:
		return
	_hex = hex
	_request()


## The aim re-aims an issued order (EDITING): the note at the target says what that costs.
func set_editing(editing: bool) -> void:
	if editing == _editing:
		return
	_editing = editing
	_request()


## Previews the route in `posture` instead of the default one of a left click (the order ring's
## hovered slot); &"" = the default: attack on an enemy-held hex, else march.
func set_posture(posture: StringName) -> void:
	if posture == _posture_override:
		return
	_posture_override = posture
	_request()


## The ribbon of the alternative-posture line (thin and faint, under the main line).
func set_alt_ribbon(ribbon: StaffMapRouteRibbon) -> void:
	_alt_ribbon = ribbon
	ribbon.set_thin(ALT_LINE_PX)


## The conflict / alternative of the last shown preview ({} entries when absent).
func extras() -> Dictionary:
	return _extras


func alt_plans_made() -> int:
	return _alt_plans


## The dashes flow while the player is aiming (TASK-153); idle previews stand still.
func set_flowing(flowing: bool) -> void:
	_flowing = flowing
	if _ribbon.visible:
		_ribbon.set_flowing(flowing)


## Screen pixels per map unit (the flowing dashes keep their pitch on screen).
func set_line_scale(px_per_unit: float) -> void:
	_ribbon.set_scale_px(px_per_unit)
	if _alt_ribbon != null:
		_alt_ribbon.set_scale_px(px_per_unit)


## The posture of the last shown preview.
func shown_posture() -> StringName:
	return _shown_posture


## The state changed under the preview (turn ended, formation moved): plan again.
func invalidate() -> void:
	_request()


## Applies a pending change once the debounce time has passed; call every frame (cheap).
func tick(now_msec: int) -> void:
	if _dirty and now_msec - _last_msec >= DEBOUNCE_MSEC:
		rebuild(now_msec)


## Plans and draws at once.
func rebuild(now_msec := Time.get_ticks_msec()) -> void:
	_dirty = false
	_last_msec = now_msec
	_shown = {}
	var formation := _formation()
	if formation == null or _hex == OFF or _state == null or not _state.grid.has_tile(_hex):
		_hide()
		return
	_shown_posture = (
		_posture_override
		if _posture_override != &""
		else StaffMapOrderRingModel.default_posture(_state, formation, _hex)
	)
	var preview := StaffMapRoute.preview_in_posture(
		_state, formation, _hex, _shown_posture, _movement
	)
	_plans += 1
	if preview.is_empty():
		_hide()
		return
	_shown = preview
	if preview["route"].is_empty():
		_ribbon.clear()
		_extras = {}
		if _alt_ribbon != null:
			_alt_ribbon.clear()
		var reason: String = preview["reason"]
		var closed := (
			StaffMapBorders.closed_info(_state, formation, _hex)
			if reason == StaffMapRoute.REASON_CLOSED
			else {}
		)
		if closed.is_empty():
			_marks.show_unreachable(_anchor(_hex), tr_reason(reason))
		else:
			_show_closed(formation, closed)
		return
	_show_route(formation, preview)


## Last previewed route data ({} when nothing is shown).
func shown() -> Dictionary:
	return _shown


func plans_made() -> int:
	return _plans


func is_pending() -> bool:
	return _dirty


## What the player must know besides the times on the route, written at the target: no orders
## left, the price of re-aiming, a contact on the way.
static func note_of(
	state: OperationalState, formation: Formation, preview: Dictionary, editing := false
) -> String:
	var free := state.ordered_this_turn.has(formation.id)
	if formation.owner_id == state.current_player:
		if state.orders_left() <= 0 and not free:
			return StaffMapOrderRingModel.reason_text(StaffMapOrderGesture.REASON_NO_ORDERS)
		if editing:
			return _tr_static(StaffMapOrderGesture.edit_cost_label(free)).capitalize()
	if preview["stop"] == OperationalRoutes.STOP_CONTACT:
		return _tr_static("Stops at the enemy")
	return ""


## The clock times along a route as {at (point on the relief), text, kind} (StaffMapArrivals).
static func times_of(
	state: OperationalState,
	relief: StaffMapRelief,
	formation: Formation,
	preview: Dictionary,
	posture: StringName
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var route: Array[Vector2i] = preview["route"]
	var line := StaffMapRoute.smoothed_line(formation.coord, route)
	for mark in StaffMapArrivals.marks(state, formation, preview, posture):
		var at := _anchor_at(relief, mark["hex"])
		if mark["kind"] != &"end":  # on the drawn round line, not in the middle of the hex
			at = relief.surface_point(nearest_on(line, Vector2(at.x, at.z)))
		out.append({"at": at, "text": mark["text"], "kind": mark["kind"]})
	return out


static func nearest_on(line: PackedVector2Array, point: Vector2) -> Vector2:
	var best := point
	var gap := INF
	for i in line.size() - 1:
		var at := Geometry2D.get_closest_point_to_segment(point, line[i], line[i + 1])
		if at.distance_squared_to(point) < gap:
			gap = at.distance_squared_to(point)
			best = at
	return best


## The gesture's verdict of a full `preview` (StaffMapRoute.preview_in_posture, {} = the
## formation's own hex): {valid, reason, incident} with `incident` = the route has border
## warnings (the prompt must confirm). View-only reading of the planner, no rule.
static func verdict_of(
	state: OperationalState, formation: Formation, preview: Dictionary
) -> Dictionary:
	if preview.is_empty():
		return {"valid": false, "reason": StaffMapRoute.REASON_NO_ROUTE, "incident": false}
	var route: Array[Vector2i] = preview["route"]
	if route.is_empty():
		return {"valid": false, "reason": preview["reason"], "incident": false}
	return {
		"valid": true,
		"reason": "",
		"incident": not StaffMapBorders.warnings(state, formation, route).is_empty(),
	}


## The cheap verdict of hovering `hex` (no route search: only the reachability rules).
static func quick_verdict(
	state: OperationalState, formation: Formation, hex: Vector2i, posture_id: StringName
) -> Dictionary:
	var posture := OperationalPosture.find(posture_id)
	var avoids := posture == null or posture.avoids_contact
	var reason := StaffMapRoute.unreachable_reason(state, formation, hex, avoids)
	return {"valid": reason == "", "reason": reason, "incident": false}


static func tr_reason(reason: String) -> String:
	return _tr_static(reason)


static func _tr_static(key: String) -> String:
	return TranslationServer.translate(key)


func _show_route(formation: Formation, preview: Dictionary) -> void:
	_extras = {}
	var extras := {}
	var conflict := StaffMapOrderExtras.conflict(_state, formation, _hex)
	if not conflict.is_empty():
		_extras["conflict"] = conflict
		extras["conflict"] = {"at": _anchor(_hex), "text": conflict["text"]}
	_show_alternative(formation, preview)
	var attack := StaffMapRoute.is_attack(_state, formation, _hex, _shown_posture)
	var style := StaffMapRoute.style(_shown_posture, false, attack)
	var geometry := geometry_of(_relief, formation, preview)
	_ribbon.show_line(geometry["line"], _marks.colour)
	_ribbon.set_flowing(_flowing)
	extras["times"] = times_of(_state, _relief, formation, preview, _shown_posture)
	_marks.show_route(
		geometry["target"],
		note_of(_state, formation, preview, _editing),
		geometry["before"],
		style,
		warning_marks(_state, _relief, formation, preview["route"]),
		extras
	)


## The thin line of the other posture (march vs advance) when its route differs; its plan runs
## here, so it is debounced with the main one (DEBOUNCE_MSEC).
func _show_alternative(formation: Formation, preview: Dictionary) -> void:
	if _alt_ribbon == null:
		return
	_alt_plans += 1
	var alt := StaffMapOrderExtras.alternative(
		_state, formation, _hex, _shown_posture, preview, _movement
	)
	if alt.is_empty():
		_alt_ribbon.clear()
		return
	_extras["alternative"] = alt
	var geometry := geometry_of(_relief, formation, alt["preview"])
	_alt_ribbon.show_lines([geometry["line"]], _marks.colour, ALT_OPACITY)


## Incident warnings of the previewed route (empty when none): {kind, at, text, ends}.
func warnings() -> Array[Dictionary]:
	var formation := _formation()
	if formation == null or _shown.is_empty() or _shown["route"].is_empty():
		return []
	return StaffMapBorders.warnings(_state, formation, _shown["route"])


## The warning markers of a route as {at (point on the relief), text, ends} (TASK-116).
static func warning_marks(
	state: OperationalState, relief: StaffMapRelief, formation: Formation, route: Array[Vector2i]
) -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	var hexes: Array[Vector2i] = [formation.coord]
	hexes.append_array(route)
	for warning in StaffMapBorders.warnings(state, formation, route):
		var k := maxi(hexes.find(warning["at"]), 1)
		(
			marks
			. append(
				{
					"kind": warning["kind"],
					"at": _anchor_at(relief, warning["at"]),
					"before": _anchor_at(relief, hexes[k - 1]),
					"after": _anchor_at(relief, hexes[mini(k + 1, hexes.size() - 1)]),
					"text": warning["text"],
					"chip": warning["chip"],
					"tag": warning["tag"],
					"sentence": warning["sentence"],
				}
			)
		)
	return marks


## The drawable geometry of a previewed or issued route of `formation` on `relief`: {line (the
## smoothed line, dashed in the shader), start, target, before (the point before the target)}.
static func geometry_of(
	relief: StaffMapRelief, formation: Formation, preview: Dictionary
) -> Dictionary:
	var route: Array[Vector2i] = preview["route"]
	var line := PackedVector3Array()
	for p in StaffMapRoute.smoothed_line(formation.coord, route):
		line.append(relief.surface_point(p))
	var before := route[route.size() - 2] if route.size() > 1 else formation.coord
	return {
		"line": line,
		"start": _anchor_at(relief, formation.coord),
		"target": _anchor_at(relief, route[route.size() - 1]),
		"before": _anchor_at(relief, before),
	}


## Closed country: the dashed line up to the border (60 %), the cross in the hex outline and the
## plate (the hex line from the formation; the planner has no route into a closed hex).
func _show_closed(formation: Formation, info: Dictionary) -> void:
	var from := StaffMapRoute.centre(formation.coord)
	var to := StaffMapRoute.centre(_hex)
	var steps := maxi(Hex.distance(formation.coord, _hex), 1)
	var points := PackedVector2Array([from])
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var hex := Hex.from_world(Vector3(lerpf(from.x, to.x, t), 0.0, lerpf(from.y, to.y, t)), 1.0)
		if _state.country_at(hex) != _state.country_at(formation.coord):
			break
		points.append(StaffMapRoute.centre(hex))
	_ribbon.clear()
	if points.size() > 1:
		var line := PackedVector3Array()
		for p in points:
			line.append(_relief.surface_point(p))
		_ribbon.show_lines([line], _marks.colour, 0.6)
	var corners := PackedVector3Array()
	var centre := StaffMapRoute.centre(_hex)
	for k in 6:
		var angle := deg_to_rad(30.0 + 60.0 * k)
		corners.append(_relief.surface_point(centre + Vector2(cos(angle), sin(angle))))
	_marks.show_closed(_anchor(_hex), corners, info["title"], info["reason"])


func _hide() -> void:
	_extras = {}
	_ribbon.clear()
	if _alt_ribbon != null:
		_alt_ribbon.clear()
	_marks.clear()


func _request() -> void:
	_dirty = true


func _formation() -> Formation:
	if _state == null or _formation_id == &"":
		return null
	return _state.get_formation(_formation_id)


func _anchor(hex: Vector2i) -> Vector3:
	return _anchor_at(_relief, hex)


static func _anchor_at(relief: StaffMapRelief, hex: Vector2i) -> Vector3:
	return relief.surface_point(StaffMapRoute.centre(hex))
