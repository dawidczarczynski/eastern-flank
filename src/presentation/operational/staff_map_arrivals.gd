class_name StaffMapArrivals
extends RefCounted
## Clock times of a route on the staff map (TASK-346g): when the formation passes the middle of
## its first turn, where it stands at the end of each turn and when it arrives. A turn is 12 hours
## and the move points are spent evenly over it. Pure; a display, never a rule.

const TURN_MINUTES := 720
const STEP_MINUTES := 30  # times are rounded up to half hours
const DAY_START := 360  # odd turns start at 06:00


## Marks along the previewed route, in order: {hex, text, kind} with `kind` &"middle" (half of the
## first turn), &"stop" (the end of a turn on the way) or &"end" (arrival, or where a contact ends
## it). `preview` = StaffMapRoute.preview_in_posture() of `posture_id`.
static func marks(
	state: OperationalState,
	formation: Formation,
	preview: Dictionary,
	posture_id: StringName,
	movement: OperationalMovement = null
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if preview.is_empty() or (preview["stops"] as Array).is_empty() or posture_id == &"":
		return out
	if movement == null:
		movement = OperationalMovement.shipped()
	var posture := OperationalPosture.find(posture_id)
	var budget := OperationalOrders.budget(formation, posture)
	var route: Array[Vector2i] = preview["route"]
	var stops: Array[Vector2i] = preview["stops"]
	var previous := formation.coord
	var spent := 0
	var turn := 0
	var has_middle := false
	for hex in route:
		spent += movement.step_cost(state.grid, previous, hex)
		previous = hex
		var last := turn == stops.size() - 1
		if hex == stops[turn]:
			var full: bool = last and preview["stop"] != OperationalRoutes.STOP_OUT_OF_POINTS
			var share := clampf(float(spent) / budget, 0.0, 1.0) if full else 1.0
			var minutes := turn * TURN_MINUTES + _rounded(share)
			out.append(_mark(hex, state, minutes, &"end" if last else &"stop"))
			if last:
				break
			turn += 1
			spent = 0
		elif turn == 0 and not has_middle and spent * 2 >= budget:
			has_middle = true
			out.append(_mark(hex, state, _rounded(float(spent) / budget), &"middle"))
	return out


## The time `minutes` after the start of `turn`: "18:00", or with the day when that is more than a
## day away: "16 June, 18:00".
static func text(turn: int, start_date: String, minutes: int) -> String:
	var start := DAY_START if OperationalClock.is_day(turn) else DAY_START + TURN_MINUTES
	var at := start + minutes
	@warning_ignore("integer_division")
	var clock := "%02d:%02d" % [at / 60 % 24, at % 60]
	if minutes <= TURN_MINUTES * 2:
		return clock
	@warning_ignore("integer_division")
	var day_turn := turn + (at / 1440) * 2 - (0 if OperationalClock.is_day(turn) else 1)
	var date := OperationalClock.date(day_turn, start_date)
	if date == "":
		return clock
	return "%s, %s" % [MenuContinuePage.day_text(date), clock]


static func _rounded(share: float) -> int:
	return ceili(share * TURN_MINUTES / STEP_MINUTES - 0.001) * STEP_MINUTES


static func _mark(
	hex: Vector2i, state: OperationalState, minutes: int, kind: StringName
) -> Dictionary:
	return {"hex": hex, "text": text(state.turn, state.start_date, minutes), "kind": kind}
