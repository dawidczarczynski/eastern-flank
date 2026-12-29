class_name OrdersMenuModel
extends RefCounted
## Pure model of the radial orders menu (TASK-082, docs/design/hud_v3/README.md §04, GDD "Unit
## orders"): RMB on an own unit opens six slots – 1 Move, 2 Blind fire, 3 the class order (tank:
## Smoke screen, infantry: Ambush, rocket artillery: Scoot), 4 Resupply, 5 Dig in, 6 Camouflage.
## Whether a slot is available and why not come from the commands' validate() (through
## OrderRules.availability and MoveUnitCommand.validate), ranges and bonuses from the order data
## (data/orders/*.tres) – no rules here. Returns untranslated keys; the view translates them.
##
## build() returns {unit_id, slots, details, summary}:
## - slots: SLOT_COUNT entries in the TargetRingModel "slots" format (RadialRing draws them);
##   `label` is one key whose translation separates the two label lines with "|";
## - details: one RingDetailCard dictionary per slot (tab ORDER, title, description, `▸` effect
##   bullets {label, args, value ""}, footer COST / cost or UNAVAILABLE / reason);
## - summary: the card with nothing hovered (unit name, strength, movement, "Choose an order…").
## targeting() says what the map shows while a targeted order waits for its point,
## command() builds the command of a slot for the view to send through GameSimulation.execute().

const MOVE := &"move"
const RESUPPLY := &"resupply"
const CAMOUFLAGE := &"camouflage"
const SLOT_MOVE := 0
const SLOT_BLIND_FIRE := 1
const SLOT_CLASS := 2
const SLOT_RESUPPLY := 3
const SLOT_DIG_IN := 4
const SLOT_CAMOUFLAGE := 5
## Slot 3 per unit class when the class has none of the class orders (shown disabled).
const CLASS_ORDER_FALLBACK := {
	&"tank": OrderRules.SMOKE,
	&"infantry": OrderRules.AMBUSH,
	&"mlrs": OrderRules.SCOOT,
	&"sp_artillery": OrderRules.SCOOT,
}
const CLASS_ORDERS: Array[StringName] = [OrderRules.SMOKE, OrderRules.AMBUSH, OrderRules.SCOOT]
## Orders that need a target point (the view enters the targeting mode for them).
const TARGETED: Array[StringName] = [OrderRules.BLIND_FIRE, OrderRules.SMOKE, OrderRules.SCOOT]
## Orders the menu shows that have no rules yet (GDD: "not built, slot shown disabled").
const NOT_BUILT := "not_built"
## Order id -> {icon, label, title, description, instruction (targeted orders only)}.
const TEXTS := {
	&"move":
	{
		"icon": &"move",
		"label": "ORDER_LABEL_MOVE",
		"title": "Move",
		"description": "Move the unit to a point in its reach.",
		"instruction": "Select a point in reach",
	},
	&"blind_fire":
	{
		"icon": &"blind",
		"label": "ORDER_LABEL_BLIND_FIRE",
		"title": "Blind fire",
		"description": "Fire at a point without seeing the target.",
		"instruction": "Select an enemy in range",
	},
	&"smoke":
	{
		"icon": &"smoke",
		"label": "ORDER_LABEL_SMOKE",
		"title": "Smoke screen",
		"description": "Lay smoke on a point up to %s away.",
		"instruction": "Select a point in range",
	},
	&"ambush":
	{
		"icon": &"ambush",
		"label": "ORDER_LABEL_AMBUSH",
		"title": "Ambush",
		"description": "Wait hidden for the enemy to come close.",
	},
	&"scoot":
	{
		"icon": &"scoot",
		"label": "ORDER_LABEL_SCOOT",
		"title": "Scoot",
		"description": "Fire and relocate: move up to %d after a shot.",
		"instruction": "Select a free point in reach",
	},
	&"resupply":
	{
		"icon": &"supply",
		"label": "ORDER_LABEL_RESUPPLY",
		"title": "Resupply",
		"description": "Restock ammunition.",
	},
	&"dig_in":
	{
		"icon": &"dig",
		"label": "ORDER_LABEL_DIG_IN",
		"title": "Dig in",
		"description": "Entrench the unit where it stands.",
	},
	&"camouflage":
	{
		"icon": &"camo",
		"label": "ORDER_LABEL_CAMOUFLAGE",
		"title": "Camouflage",
		"description": "Hide the unit from enemy sight.",
	},
}
## validate() reason -> player text (translation key), shared by all orders.
const REASON_TEXTS := {
	"game_over": "THE BATTLE IS OVER",
	"unit_not_found": "UNIT NOT FOUND",
	"not_your_unit": "NOT YOUR UNIT",
	"no_command_points": "NO COMMAND POINTS LEFT THIS TURN",
	"already_acted": "Already acted this turn.",
	"already_dug": "Already dug in.",
	"already_ambushing": "Already in ambush.",
	"not_fired": "Fire first.",
	"already_scooted": "Already relocated.",
	"no_unit_at_target": "No enemy at that point.",
	"not_an_enemy": "NOT AN ENEMY",
	"out_of_range": "TARGET OUT OF RANGE",
	"too_close": "TARGET TOO CLOSE",
	"invalid_target": "OFF THE MAP",
}
## Reasons whose text depends on the order: "<reason>/<order>" -> key.
const ORDER_REASON_TEXTS := {
	"order_not_available/dig_in": "This unit cannot dig in.",
	"order_not_available/smoke": "Only tanks lay smoke.",
	"order_not_available/ambush": "Only infantry lays an ambush.",
	"order_not_available/scoot": "Only rocket artillery can scoot.",
	"order_not_available/blind_fire": "This unit cannot fire blind.",
	"unreachable/move": "No movement left.",
	"blocked_destination/move": "CANNOT REACH THAT POINT",
	"blocked_destination/scoot": "CANNOT REACH THAT POINT",
	"unreachable/scoot": "No free ground in reach.",
	"no_targets/blind_fire": "No enemy in range.",
	"no_targets/smoke": "No point in range.",
	"not_built/resupply": "Needs the ammunition rules (not in the game yet).",
	"not_built/camouflage": "Needs fog of war (not in the game yet).",
}
## The steps _can_go tries to each side (metres): a short one for a unit closed in, longer ones over
## a neighbour or a ditch.
const _STEPS_M: Array[float] = [40.0, 125.0, 250.0, 500.0]
const _DIRECTIONS := 16
const COST_ACTION := "ACTION OF THE TURN"
const COST_ACTION_POINT := "ACTION OF THE TURN · 1 CP"
const COST_MOVE := "MOVEMENT POINTS"
const COST_MOVE_POINT := "MOVEMENT POINTS · 1 CP"
const COST_FREE_AFTER_FIRING := "FREE AFTER FIRING"


## The menu of `unit_id` seen by `viewer_player`. An enemy (or a missing) unit gets every slot
## disabled with the reason of its commands (the view opens the menu on own units only).
static func build(state: GameState, viewer_player: int, unit_id: int) -> Dictionary:
	var unit := state.get_unit(unit_id)
	var slots: Array[Dictionary] = []
	var details: Array[Dictionary] = []
	var actions := slot_actions(unit)
	for i in actions.size():
		var action: StringName = actions[i]
		if action == &"":
			slots.append(_empty_slot(i))
			details.append({})
			continue
		var reason := reason_code(state, unit_id, action)
		var text := reason_text(reason, action)
		var texts: Dictionary = TEXTS[action]
		(
			slots
			. append(
				{
					"key": i + 1,
					"action": action,
					"label": [texts["label"]],
					"icon": texts["icon"],
					"enabled": reason == "",
					"empty": false,
					"reason": text,
				}
			)
		)
		details.append(_detail(state, unit, i, action, text))
	return {
		"unit_id": unit_id,
		"viewer": viewer_player,
		"slots": slots,
		"details": details,
		"summary": _summary(unit),
	}


## The order id of each slot for `unit` (&"" = an empty slot): README order, slot 3 by class.
static func slot_actions(unit: Unit) -> Array[StringName]:
	return [
		MOVE,
		OrderRules.BLIND_FIRE,
		class_order(unit),
		RESUPPLY,
		OrderRules.DIG_IN,
		CAMOUFLAGE,
	]


## Slot 3 of `unit`: its class order (the first of Smoke / Ambush / Scoot the data gives its
## class), else the class's usual one shown disabled, else &"" (an empty slot).
static func class_order(unit: Unit) -> StringName:
	if unit == null:
		return &""
	var available := OrderRules.orders_for(unit)
	for order_id in CLASS_ORDERS:
		if available.has(order_id):
			return order_id
	return CLASS_ORDER_FALLBACK.get(unit.definition.unit_class, &"")


## "" when `action` can be given by the unit now, else the validate() code; a targeted order
## with no legal target gets "no_targets" (Scoot "unreachable"), the not built ones NOT_BUILT.
static func reason_code(state: GameState, unit_id: int, action: StringName) -> String:
	if action == MOVE:
		var unit := state.get_unit(unit_id)
		var here := unit.position if unit != null else Vector2.ZERO
		var reason := MoveUnitCommand.new(unit_id, here).validate(state)
		if reason == "unreachable" and _can_go(state, unit_id, MOVE):
			return ""
		return reason
	if OrderRules.definition(action) == null:
		return NOT_BUILT
	var reason := String(OrderRules.availability(state, unit_id, action)["reason"])
	if reason != "":
		return reason
	if action == OrderRules.SCOOT:
		return "" if _can_go(state, unit_id, action) else "unreachable"
	if action == OrderRules.BLIND_FIRE and enemies(state, unit_id).is_empty():
		return "no_targets"
	if action == OrderRules.SMOKE and not _can_lay_smoke(state, unit_id):
		return "no_targets"
	return reason


## Player text (translation key) of a reason code for `action`; unknown codes pass through.
static func reason_text(reason: String, action: StringName) -> String:
	if reason == "":
		return ""
	var key := "%s/%s" % [reason, action]
	if ORDER_REASON_TEXTS.has(key):
		return ORDER_REASON_TEXTS[key]
	return REASON_TEXTS.get(reason, reason)


## What the map shows while targeted order `action` of the unit waits for its point (metres):
## {"enemies": ids of the units it may hit (Blind fire), "band": {at, min_m, max_m} it may be aimed
## in ({} = none), "area": the NavArea it may end in (Scoot) or null, "aim_radius_m": radius of the
## circle at the cursor}. A hint only: the order takes any point its command accepts.
static func targeting(state: GameState, unit_id: int, action: StringName) -> Dictionary:
	var plan := {"enemies": [] as Array[int], "band": {}, "area": null, "aim_radius_m": 0.0}
	var unit := state.get_unit(unit_id)
	if unit == null or not TARGETED.has(action):
		return plan
	plan["aim_radius_m"] = state.radius_of(unit)
	if action == OrderRules.SCOOT:
		plan["area"] = Movement.reachable(state, unit, ScootCommand.budget())
		return plan
	var definition := OrderRules.definition(action)
	var reach := definition.range_m_for(unit.definition.unit_class)
	plan["band"] = {"at": unit.position, "min_m": reach.x, "max_m": reach.y}
	if action == OrderRules.SMOKE:
		plan["aim_radius_m"] = float(definition.radius_m)
	else:
		plan["enemies"] = enemies(state, unit_id)
	return plan


## The enemies Blind fire of the unit may hit now, by id.
static func enemies(state: GameState, unit_id: int) -> Array[int]:
	var result: Array[int] = []
	var unit := state.get_unit(unit_id)
	if unit == null:
		return result
	for other in state.living_units():
		if other.owner_id == unit.owner_id:
			continue
		if BlindFireCommand.new(unit_id, other.position).validate(state) == "":
			result.append(other.id)
	result.sort()
	return result


## Whether the unit can be sent anywhere by `action` (Move, Scoot): a step to any side.
static func _can_go(state: GameState, unit_id: int, action: StringName) -> bool:
	var unit := state.get_unit(unit_id)
	if unit == null:
		return false
	var budget := ScootCommand.budget() if action == OrderRules.SCOOT else unit.move_budget_left
	if budget <= 0:
		return false
	var area := Movement.reachable(state, unit, budget)
	for step in _STEPS_M:
		for i in _DIRECTIONS:
			var p := unit.position + Vector2.from_angle(TAU * i / _DIRECTIONS) * step
			if area.contains(p) and command(action, unit_id, p).validate(state) == "":
				return true
	return false


## Whether smoke may be laid on any side of the unit.
static func _can_lay_smoke(state: GameState, unit_id: int) -> bool:
	var unit := state.get_unit(unit_id)
	var reach := OrderRules.definition(OrderRules.SMOKE).range_m_for(unit.definition.unit_class)
	var middle := (reach.x + reach.y) * 0.5
	for i in _DIRECTIONS:
		var p := unit.position + Vector2.from_angle(TAU * i / _DIRECTIONS) * middle
		if SmokeCommand.new(unit_id, p).validate(state) == "":
			return true
	return false


## The command of `action` for the unit (`target`, metres, for Move and the targeted orders), or
## null for orders without rules.
static func command(action: StringName, unit_id: int, target := Vector2.ZERO) -> Command:
	match action:
		MOVE:
			return MoveUnitCommand.new(unit_id, target)
		OrderRules.BLIND_FIRE:
			return BlindFireCommand.new(unit_id, target)
		OrderRules.SMOKE:
			return SmokeCommand.new(unit_id, target)
		OrderRules.SCOOT:
			return ScootCommand.new(unit_id, target)
		OrderRules.DIG_IN:
			return DigInCommand.new(unit_id)
		OrderRules.AMBUSH:
			return AmbushCommand.new(unit_id)
	return null


static func is_targeted(action: StringName) -> bool:
	return TARGETED.has(action)


## The targeting bar's instruction key of a targeted order.
static func instruction(action: StringName) -> String:
	return String((TEXTS.get(action, {}) as Dictionary).get("instruction", ""))


## The title key of an order.
static func title(action: StringName) -> String:
	return String((TEXTS.get(action, {}) as Dictionary).get("title", ""))


static func _empty_slot(index: int) -> Dictionary:
	return {
		"key": index + 1,
		"action": &"",
		"label": [],
		"icon": &"",
		"enabled": false,
		"empty": true,
		"reason": "",
	}


static func _detail(
	state: GameState, unit: Unit, slot: int, action: StringName, reason: String
) -> Dictionary:
	var texts: Dictionary = TEXTS[action]
	var detail := {
		"tab": "ORDER",
		"key": slot + 1,
		"title": texts["title"],
		"description": texts["description"],
		"description_args": _description_args(unit, action),
		"forecast": {},
		"effects": _effects(unit, action),
		"footer_label": "COST",
		"footer_value": _cost(state, unit, action),
		"disabled": reason != "",
		"footer_mixed_case": true,  # README §04: `1 amunicja · kończy akcję`, reasons as written
	}
	if reason != "":
		detail["footer_label"] = "UNAVAILABLE"
		detail["footer_value"] = reason
	return detail


## Numbers of an order's description from its data (Smoke: maximum range, Scoot: move budget).
static func _description_args(unit: Unit, action: StringName) -> Array:
	if unit == null:
		return []
	if action == OrderRules.SMOKE:
		var reach := OrderRules.definition(action).range_m_for(unit.definition.unit_class)
		return [RangeText.metres(reach.y)]
	if action == OrderRules.SCOOT:
		return [OrderRules.definition(action).move_budget]
	return []


## `▸` bullets of an order; numbers from the order data and the unit.
static func _effects(unit: Unit, action: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if unit == null:
		return result
	var def := OrderRules.definition(action) if action != MOVE else null
	match action:
		MOVE:
			result.append(
				_bullet(
					"%d of %d movement points left",
					[UnitStatus.shown_moves(unit), unit.definition.move_points]
				)
			)
			result.append(_bullet("Ends Dig in and Ambush"))
		OrderRules.BLIND_FIRE:
			var r := def.range_m_for(unit.definition.unit_class)
			result.append(_bullet("Range %s–%s", _range_args(r)))
			result.append(_bullet("No line of sight needed"))
			result.append(_bullet("Attack %s", [_signed(def.attack_modifier)]))
		OrderRules.SMOKE:
			var r := def.range_m_for(unit.definition.unit_class)
			result.append(_bullet("Range %s–%s", _range_args(r)))
			result.append(_bullet("Blocks direct-fire sight through the cloud"))
			result.append(_bullet("Indirect fire is unaffected"))
			result.append(_bullet("Lasts until your next turn"))
		OrderRules.AMBUSH:
			result.append(_bullet("%s attack on counterattacks", [_signed(def.attack_modifier)]))
			result.append(_bullet("Free strike on the first enemy that ends next to you"))
			result.append(_bullet("Cannot move this turn"))
		OrderRules.SCOOT:
			result.append(_bullet("Up to %d movement points of terrain", [def.move_budget]))
			result.append(_bullet("Once per turn, only after firing"))
		OrderRules.DIG_IN:
			result.append(_bullet("%s defence while it stays", [_signed(def.defence_bonus)]))
			result.append(_bullet("Cannot move this turn"))
			result.append(_bullet("Ends when the unit moves"))
	return result


## Cost line: the action slot (+ a command point when the side is limited and the order would
## spend one), movement for Move, nothing extra for Scoot; "" for orders without rules.
static func _cost(state: GameState, unit: Unit, action: StringName) -> String:
	if unit == null or (action != MOVE and OrderRules.definition(action) == null):
		return ""
	if action == OrderRules.SCOOT:
		return COST_FREE_AFTER_FIRING
	var point := (
		state.is_command_limited(unit.owner_id) and (state.per_order_points or not unit.activated)
	)
	if action == MOVE:
		return COST_MOVE_POINT if point else COST_MOVE
	return COST_ACTION_POINT if point else COST_ACTION


static func _bullet(label: String, args: Array = []) -> Dictionary:
	return {"label": label, "args": args, "value": ""}


static func _range_args(reach: Vector2i) -> Array:
	return [RangeText.metres(reach.x), RangeText.metres(reach.y)]


static func _signed(value: int) -> String:
	return ("+%d" % value) if value >= 0 else ("−%d" % -value)


## The card with nothing hovered: the unit's name, strength and movement, "Choose an order…".
static func _summary(unit: Unit) -> Dictionary:
	var detail := {
		"tab": "UNIT",
		"key": 0,
		"title": "",
		"description": "ORDER_RING_CHOOSE",
		"forecast": {},
		"effects": [],
		"footer_label": "",
		"footer_value": "",
		"disabled": false,
	}
	if unit != null:
		detail["title"] = unit.definition.display_name
		detail["effects"] = [
			{"label": "STRENGTH", "value": "%d/%d" % [unit.hp, unit.definition.max_hp]},
			{
				"label": "MOVEMENT",
				"value": "%d/%d" % [UnitStatus.shown_moves(unit), unit.definition.move_points]
			},
		]
	return detail
