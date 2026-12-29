class_name StaffMapForcesModel
extends RefCounted
## The formations of one side for the Forces tab of the ribbon (TASK-346g): short name, companies
## grouped by unit type, strength dots, real units left, order and arrival. Pure; reads the
## OperationalState.

const SHORT_KEY := "FORMATION_SHORT_"


## The formation's short name for the map and the ribbon: its FORMATION_SHORT_ text, else
## "1/20", else the full name.
static func short_name(formation: Formation) -> String:
	var key := SHORT_KEY + String(formation.id).to_upper()
	var words := String(TranslationServer.translate(key))
	if words != key:
		return words
	var number := StaffMapFormations.designation(formation.display_name, formation.parent)
	return number if number.contains("/") else _t(formation.display_name)


## The companies by unit type in their order: [{unit, companies, units, units_max}]. `companies`
## counts the ones still fighting; a type that is gone stays in the list with 0.
static func groups(formation: Formation) -> Array[Dictionary]:
	var by_unit := {}
	var out: Array[Dictionary] = []
	for company in formation.companies:
		if not by_unit.has(company.unit_type):
			by_unit[company.unit_type] = out.size()
			out.append({"unit": company.unit_type, "companies": 0, "units": 0, "units_max": 0})
		var group := out[by_unit[company.unit_type]]
		var count := units_of(company)
		group["companies"] += 1 if company.strength > 0 else 0
		group["units"] += count.x
		group["units_max"] += count.y
	return out


## Real units (vehicles and squads) of a company: (left, at full strength).
static func units_of(company: Formation.Company) -> Vector2i:
	var toe := CompanyToe.for_company(company.unit_type, company.toe)
	var full := toe.real_total() if toe != null else company.max_strength
	if company.max_strength <= 0:
		return Vector2i(0, full)
	return Vector2i(ceili(float(company.strength) * full / company.max_strength), full)


## Real units of the whole formation: (left, at full strength).
static func units(formation: Formation) -> Vector2i:
	var total := Vector2i.ZERO
	for company in formation.companies:
		total += units_of(company)
	return total


## (n, m) of "n of m can act": the formations of `player` that can still get an order this turn –
## without one, and no more than the orders left – and all of them.
static func can_act(state: OperationalState, player: int) -> Vector2i:
	var all := 0
	var free := 0
	for formation in state.formations:
		if formation.owner_id != player or formation.strength() <= 0:
			continue
		all += 1
		if formation.order == null:
			free += 1
	if state.current_player != player or not state.result.is_empty():
		return Vector2i(0, all)
	return Vector2i(mini(free, state.orders_left()), all)


## "Arrives 18:00" of an order, "Stops 18:00" when a contact ends it before, "" without an order or
## route.
static func arrival_text(state: OperationalState, formation: Formation) -> String:
	if formation.order == null:
		return ""
	var preview := StaffMapRoute.preview_in_posture(
		state, formation, formation.order.destination, formation.posture
	)
	var marks := StaffMapArrivals.marks(state, formation, preview, formation.posture)
	if marks.is_empty():
		return ""
	var arrives: bool = marks[-1]["hex"] == formation.order.destination
	return _t("Arrives %s" if arrives else "Stops %s") % marks[-1]["text"]


## When the enemy of `viewer` moves next: "today", "tonight" or "tomorrow".
static func enemy_time_text(state: OperationalState, viewer: int) -> String:
	var same_turn := state.current_player == viewer and state.first_player == viewer
	var turn := state.turn if same_turn else state.turn + 1
	if not OperationalClock.is_day(turn):
		return _t("tonight")
	return _t("today") if turn == state.turn else _t("tomorrow")


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
