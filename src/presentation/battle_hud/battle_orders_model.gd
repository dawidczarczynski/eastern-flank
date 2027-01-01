class_name BattleOrdersModel
extends RefCounted
## Pure model of the five orders of a unit (TASK-346e, GDD "Unit orders"): 1 Move, 2 Fire, 3 the
## order of its class (tank: smoke screen, infantry: ambush, rocket artillery: scoot), 4 Dig in,
## 5 Blind fire. Whether an order can be given and why not come from the commands' validate(),
## ranges and bonuses from the order data (data/orders/*.tres); there are no rules here. Enemies the
## player does not know (BattleKnowledge) play no part. Returns translation keys; `facts` is
## translated.

const MOVE := &"move"
const FIRE := &"fire"
## The call for fire support (FireSupportModel): waits for a target like an order, but belongs to no
## unit and stands in no slot.
const SUPPORT := &"fire_support"
const SLOT_MOVE := 0
const SLOT_FIRE := 1
const SLOT_CLASS := 2
const SLOT_DIG_IN := 3
const SLOT_BLIND_FIRE := 4
const SLOT_COUNT := 5
const CLASS_ORDERS: Array[StringName] = [OrderRules.SMOKE, OrderRules.AMBUSH, OrderRules.SCOOT]
## Slot 3 per unit class when the data gives the class none of the class orders (shown dimmed).
const CLASS_ORDER_FALLBACK := {
	&"tank": OrderRules.SMOKE,
	&"infantry": OrderRules.AMBUSH,
	&"mlrs": OrderRules.SCOOT,
	&"sp_artillery": OrderRules.SCOOT,
}
## Orders that wait for a place or a target on the map.
const WAITING: Array[StringName] = [
	FIRE, OrderRules.SMOKE, OrderRules.SCOOT, OrderRules.BLIND_FIRE, SUPPORT
]
## Of those, the ones aimed at an enemy unit.
const AT_UNITS: Array[StringName] = [FIRE, OrderRules.BLIND_FIRE, SUPPORT]
## Order -> {icon, title, instruction (waiting orders only)}.
const TEXTS := {
	MOVE: {"icon": &"move", "title": "Move"},
	FIRE: {"icon": &"attack", "title": "Fire", "instruction": "Select an enemy"},
	OrderRules.SMOKE:
	{"icon": &"smoke", "title": "Smoke screen", "instruction": "Select a point in range"},
	OrderRules.AMBUSH: {"icon": &"ambush", "title": "Ambush"},
	OrderRules.SCOOT:
	{"icon": &"scoot", "title": "Scoot", "instruction": "Select a free point in reach"},
	OrderRules.DIG_IN: {"icon": &"dig", "title": "Dig in"},
	OrderRules.BLIND_FIRE:
	{"icon": &"blind", "title": "Blind fire", "instruction": "Select an enemy in range"},
	SUPPORT: {"title": "Fire support", "instruction": "Select a visible enemy company"},
}
## validate() reason -> player text (translation key).
const REASON_TEXTS := {
	"game_over": "The battle is over",
	"unit_not_found": "Unit not found",
	"not_your_unit": "Not your unit",
	"not_your_turn": "Not your turn",
	"no_command_points": "No commands left",
	"already_acted": "Already acted",
	"already_attacked": "Already acted",
	"already_dug": "Already dug in",
	"already_ambushing": "Already in ambush",
	"not_fired": "Fire first",
	"already_scooted": "Already relocated",
	"no_unit_at_target": "No enemy there",
	"not_an_enemy": "Not an enemy",
	"out_of_range": "Out of range",
	"too_close": "Too close",
	"no_line_of_sight": "No line of sight",
	"invalid_target": "Off the map",
	"order_not_available": "Not for this unit",
	"no_targets": "No enemy in range",
	"no_sight": "No enemy in sight",
	"unreachable": "Cannot get there",
	"blocked_destination": "Cannot stand there",
	"no_fire_support": "No fire support left",
	"fire_support_used_this_turn": "Already used this turn",
	"target_not_visible": "Target not visible",
	"unknown_target": "No enemy there",
	"target_dead": "No enemy there",
	"friendly_target": "Not an enemy",
}
## "<reason>/<order>" -> key where the order changes the words.
const ORDER_REASON_TEXTS := {
	"unreachable/move": "No movement left",
	"unreachable/scoot": "No free ground in reach",
	"no_targets/smoke": "No point in range",
}
## The steps _can_go tries to each side (metres): a short one for a unit closed in, longer ones over
## a neighbour or a ditch.
const _STEPS_M: Array[float] = [40.0, 125.0, 250.0, 500.0]
const _DIRECTIONS := 16
const JOIN := " · "


## The slots of `unit` in the format HudOrderArc draws: {"key", "action", "label" ([key]), "icon",
## "enabled", "empty", "reason" (key, "" when enabled)}.
static func slots(state: GameState, knowledge: BattleKnowledge, unit: Unit) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for action in actions(unit):
		var empty := action == &""
		var reason := "" if empty else reason_code(state, knowledge, unit.id, action)
		(
			result
			. append(
				{
					"key": result.size() + 1,
					"action": action,
					"label": [] if empty else [title(action)],
					"icon": &"" if empty else TEXTS[action]["icon"],
					"enabled": not empty and reason == "",
					"empty": empty,
					"reason": reason_text(reason, action),
				}
			)
		)
	return result


## The order of each slot for `unit`, &"" = an empty slot.
static func actions(unit: Unit) -> Array[StringName]:
	return [MOVE, FIRE, class_order(unit), OrderRules.DIG_IN, OrderRules.BLIND_FIRE]


## Slot 3: the first class order the data gives the unit's class, else the usual one of the class
## (never possible), else &"".
static func class_order(unit: Unit) -> StringName:
	var available := OrderRules.orders_for(unit)
	for order_id in CLASS_ORDERS:
		if available.has(order_id):
			return order_id
	return CLASS_ORDER_FALLBACK.get(unit.definition.unit_class, &"")


## "" when `action` can be given by the unit now, else the validate() code; an order without any
## legal target gets "no_targets" or "no_sight" (Fire: enemies in range, none of them seen).
static func reason_code(
	state: GameState, knowledge: BattleKnowledge, unit_id: int, action: StringName
) -> String:
	if action == FIRE:
		return _fire_reason(state, knowledge, unit_id)
	if action == MOVE:
		var here := state.get_unit(unit_id).position
		var problem := MoveUnitCommand.new(unit_id, here).validate(state)
		if problem == "unreachable" and _can_go(state, unit_id, MOVE):
			return ""
		return problem
	var reason := String(OrderRules.availability(state, unit_id, action)["reason"])
	if reason != "":
		return reason
	if action == OrderRules.SCOOT:
		return "" if _can_go(state, unit_id, action) else "unreachable"
	if action == OrderRules.BLIND_FIRE and targets(state, knowledge, unit_id, action).is_empty():
		return "no_targets"
	if action == OrderRules.SMOKE and not _can_lay_smoke(state, unit_id):
		return "no_targets"
	return reason


## Player text (translation key) of a reason code for `action`; unknown codes pass through.
static func reason_text(reason: String, action: StringName) -> String:
	if reason == "":
		return ""
	var key := "%s/%s" % [reason, action]
	return ORDER_REASON_TEXTS.get(key, REASON_TEXTS.get(reason, reason))


static func title(action: StringName) -> String:
	return String((TEXTS.get(action, {}) as Dictionary).get("title", ""))


static func instruction(action: StringName) -> String:
	return String((TEXTS.get(action, {}) as Dictionary).get("instruction", ""))


## The enemies the player knows, in the order of the state.
static func enemies(state: GameState, knowledge: BattleKnowledge) -> Array[Unit]:
	var result: Array[Unit] = []
	for unit in knowledge.units(state):
		if unit.owner_id != knowledge.viewer:
			result.append(unit)
	return result


## The known enemies `action` (one of AT_UNITS) may be aimed at now, the nearest first (then by id).
static func targets(
	state: GameState, knowledge: BattleKnowledge, unit_id: int, action: StringName
) -> Array[int]:
	var found: Array[Unit] = []
	for enemy in enemies(state, knowledge):
		if command(action, unit_id, enemy.position, enemy, knowledge.viewer).validate(state) == "":
			found.append(enemy)
	var unit := state.get_unit(unit_id)
	if unit != null:
		var from := unit.position
		found.sort_custom(
			func(a: Unit, b: Unit) -> bool:
				var to_a := from.distance_squared_to(a.position)
				var to_b := from.distance_squared_to(b.position)
				return to_a < to_b if to_a != to_b else a.id < b.id
		)
	var ids: Array[int] = []
	for enemy in found:
		ids.append(enemy.id)
	return ids


## The command of `action`: at metre point `at`, for the orders at units at `target`.
static func command(
	action: StringName, unit_id: int, at := Vector2.ZERO, target: Unit = null, player := 0
) -> Command:
	match action:
		MOVE:
			return MoveUnitCommand.new(unit_id, at)
		FIRE:
			return AttackCommand.new(unit_id, target.id if target != null else -1)
		SUPPORT:
			return FireSupportCommand.new(player, target.id if target != null else -1)
		OrderRules.BLIND_FIRE:
			return BlindFireCommand.new(unit_id, target.position if target != null else at)
		OrderRules.SMOKE:
			return SmokeCommand.new(unit_id, at)
		OrderRules.SCOOT:
			return ScootCommand.new(unit_id, at)
		OrderRules.DIG_IN:
			return DigInCommand.new(unit_id)
		OrderRules.AMBUSH:
			return AmbushCommand.new(unit_id)
	return null


## What the ground shows while `action` waits: {"band": {at, min_m, max_m} it may be aimed in ({} =
## none), "area": the NavArea it may end in (Scoot) or null, "aim_radius_m": radius of the circle at
## the cursor (0 = none)}.
static func plan(state: GameState, unit_id: int, action: StringName) -> Dictionary:
	var result := {"band": {}, "area": null, "aim_radius_m": 0.0}
	var unit := state.get_unit(unit_id)
	if unit == null:
		return result
	if action == OrderRules.SCOOT:
		result["area"] = Movement.reachable(state, unit, ScootCommand.budget())
	elif action == OrderRules.SMOKE or action == OrderRules.BLIND_FIRE:
		var definition := OrderRules.definition(action)
		var reach := definition.range_m_for(unit.definition.unit_class)
		result["band"] = {"at": unit.position, "min_m": reach.x, "max_m": reach.y}
		if action == OrderRules.SMOKE:
			result["aim_radius_m"] = float(definition.radius_m)
	return result


## One line about what `action` does and costs, for the line over the ribbon while the order is
## pointed at.
static func facts(state: GameState, unit: Unit, action: StringName) -> String:
	var parts := PackedStringArray([_t(title(action))])
	var definition := OrderRules.definition(action) if action != MOVE and action != FIRE else null
	match action:
		MOVE:
			parts.append(_t("Ends Dig in and Ambush"))
		FIRE:
			parts.append("%s %s" % [_t("Range"), RangeText.metres(unit.definition.max_range_m)])
			parts.append(_t("Ends the movement of this turn"))
		OrderRules.BLIND_FIRE:
			parts.append(_range(definition, unit))
			parts.append(_t("No line of sight needed"))
			parts.append(_t("Attack %s") % _signed(definition.attack_modifier))
		OrderRules.SMOKE:
			parts.append(_range(definition, unit))
			parts.append(_t("Blocks direct-fire sight through the cloud"))
			parts.append(_t("Lasts until your next turn"))
		OrderRules.AMBUSH:
			parts.append(_t("%s attack on counterattacks") % _signed(definition.attack_modifier))
			parts.append(_t("Free strike on the first enemy that ends next to you"))
			parts.append(_t("Cannot move this turn"))
		OrderRules.SCOOT:
			var metres := roundi(float(ScootCommand.budget()) / NavGrid.COST_PER_M)
			parts.append(_t("Up to %d m of open ground") % metres)
			parts.append(_t("Once per turn, only after firing"))
		OrderRules.DIG_IN:
			parts.append(_t("%s defence while it stays") % _signed(definition.defence_bonus))
			parts.append(_t("Cannot move this turn"))
			parts.append(_t("Ends when the unit moves"))
	if _costs_a_command(state, unit, action):
		parts.append(_t("Costs 1 command"))
	return JOIN.join(parts)


static func _costs_a_command(state: GameState, unit: Unit, action: StringName) -> bool:
	return (
		action != OrderRules.SCOOT
		and state.is_command_limited(unit.owner_id)
		and (state.per_order_points or not unit.activated)
	)


static func _range(definition: OrderDefinition, unit: Unit) -> String:
	var reach := definition.range_m_for(unit.definition.unit_class)
	return _t("Range %s–%s") % [RangeText.metres(reach.x), RangeText.metres(reach.y)]


## Why the unit can fire at no known enemy: what is wrong with the unit itself, else the best that
## can be said of its targets. "" when it can fire at one.
static func _fire_reason(state: GameState, knowledge: BattleKnowledge, unit_id: int) -> String:
	var result := "no_targets"
	for enemy in enemies(state, knowledge):
		var reason := AttackCommand.new(unit_id, enemy.id).validate(state)
		if reason == "no_line_of_sight":
			result = "no_sight"
		elif reason != "out_of_range" and reason != "too_close":
			return reason
	return result


## Whether the unit can be sent anywhere by `action` (Move, Scoot): a step to any side.
static func _can_go(state: GameState, unit_id: int, action: StringName) -> bool:
	var unit := state.get_unit(unit_id)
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


static func _signed(value: int) -> String:
	return ("+%d" % value) if value >= 0 else ("−%d" % -value)


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
