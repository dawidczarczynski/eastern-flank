class_name BattleFireModel
extends RefCounted
## What the player reads before giving an order with a target (TASK-346e): the forecast of a shot
## (Fire, Blind fire, Fire support) and the facts of a smoke screen, as the card at the target and
## as the few words at the other enemies. Every number is the one the command will use:
## CombatForecast, AttackCommand, FireSupportCommand. Pure; texts are translated.

## Below this share a chance to destroy the target is not worth a line.
const KILL_SHOWN := 0.005


## The card of `action` (BattleOrdersModel.AT_UNITS) of `attacker` (null for Fire support, which is
## `player`'s) at `target`: {"problem" (validate() code, "" = can be given), "hit" (share of the
## shots that hit, -1 = no shot possible), "title", "rows" ([[label, value]]), "confirm" (text of
## the main button, "" = none), "forecast" (CombatForecast or null)}.
static func shot(
	state: GameState,
	names: BattleNames,
	action: StringName,
	attacker: Unit,
	target: Unit,
	player: int
) -> Dictionary:
	var id := attacker.id if attacker != null else -1
	var problem := BattleOrdersModel.command(action, id, target.position, target, player).validate(
		state
	)
	var rows: Array[Array] = [[_t("Target"), names.unit_name(target)]]
	if attacker != null:
		var distance := attacker.position.distance_to(target.position)
		rows.append([_t("Distance"), distance_text(distance)])
	var card := {
		"problem": problem,
		"hit": -1.0,
		"title": _t(BattleOrdersModel.reason_text(problem, action)),
		"rows": rows,
		"confirm": "",
		"forecast": null,
	}
	if problem != "":
		if problem == "out_of_range" or problem == "too_close":
			rows.append([_t("Range"), _range_text(action, attacker)])
		return card
	card["hit"] = hit_share(state, action, attacker, target)
	card["title"] = _t("%s hit") % percent(card["hit"])
	card["confirm"] = _t("Fire")
	if action == BattleOrdersModel.SUPPORT:
		rows.append([_t("Expected loss"), _loss_text(_support_loss(state, target), target.hp)])
		rows.append([_t("Return fire"), _t("none")])
		rows.append_array(_support_circle(state, player, target))
		var left := state.fire_support_left[player] - 1
		rows.append([_t("Left afterwards"), str(left)])
		return card
	var f := forecast(state, action, attacker, target)
	card["forecast"] = f
	rows.append([_t("Expected loss"), _loss_text(f.expected_damage, target.hp)])
	if f.kill_chance >= KILL_SHOWN:
		rows.append([_t("Destroyed"), percent(f.kill_chance)])
	var answer := _t("none")
	if f.counter_possible:
		var die := AttackCommand.die(state, target)
		answer = (
			_t("%s, loss %s")
			% [percent(float(f.counter_hit_on) / die), _decimal(f.counter_expected)]
		)
	rows.append([_t("Return fire"), answer])
	return card


## The odds of the strike `action` (Fire or Blind fire) with the answer of the target. Blind fire
## hits with its own faces and is answered like any other shot.
static func forecast(
	state: GameState, action: StringName, attacker: Unit, target: Unit
) -> CombatForecast:
	var f := AttackCommand.forecast(state, attacker, target)
	if action != OrderRules.BLIND_FIRE:
		return f
	return CombatForecast.of_faces(
		state,
		attacker,
		target,
		CombatForecast.blind_hit_on(state, attacker, target),
		f.counter_hit_on if f.counter_possible else -1
	)


## The share of the shots of `action` that hit `target`.
static func hit_share(state: GameState, action: StringName, attacker: Unit, target: Unit) -> float:
	if action == BattleOrdersModel.SUPPORT:
		return float(FireSupportCommand.hit_on(state, target)) / FireSupportCommand.die(state)
	var f := forecast(state, action, attacker, target)
	return float(f.hit_on) / f.die


## The words at an enemy that is not aimed at: {"ok", "text"}, "81 %" or why not.
static func words_at(
	state: GameState, action: StringName, attacker: Unit, target: Unit, player: int
) -> Dictionary:
	var id := attacker.id if attacker != null else -1
	var order := BattleOrdersModel.command(action, id, target.position, target, player)
	var problem := order.validate(state)
	if problem != "":
		return {"ok": false, "text": _t(BattleOrdersModel.reason_text(problem, action))}
	return {"ok": true, "text": percent(hit_share(state, action, attacker, target))}


## The card of a smoke screen `unit` lays on metre point `at` (the same keys as `shot`).
static func smoke(state: GameState, unit: Unit, at: Vector2) -> Dictionary:
	var problem := SmokeCommand.new(unit.id, at).validate(state)
	var wide := 2 * OrderRules.definition(OrderRules.SMOKE).radius_m
	return {
		"problem": problem,
		"hit": -1.0,
		"title":
		_t("Smoke screen" if problem == "" else BattleOrdersModel.reason_text(problem, &"smoke")),
		"rows":
		[
			[_t("Distance"), distance_text(unit.position.distance_to(at))],
			[_t("Width"), "%d m" % wide],
			[_t("Clears"), _t("your next turn")],
		],
		"confirm": _t("Lay smoke") if problem == "" else "",
		"forecast": null,
	}


## Where the ray of a direct-fire `attacker` to `target` is blocked and the words for it: {"at"
## (metres), "text"}; {} when it is not, or when the weapon needs no sight.
static func blocked(state: GameState, attacker: Unit, target: Unit) -> Dictionary:
	if attacker.definition.is_indirect():
		return {}
	var block := SightLines.of_state(state).first_block(attacker.position, target.position)
	if block.is_empty():
		return {}
	const WORDS := {
		SightLines.FOREST: "Blocked by forest",
		SightLines.BUILDINGS: "Blocked by buildings",
		SightLines.GROUND: "Blocked by a hill",
		SightLines.SMOKE: "Blocked by smoke",
	}
	return {"at": block["at"], "text": _t(WORDS[block["cause"]])}


## "850 m", "1.02 km": exact enough to compare with the rings.
static func distance_text(metres: float) -> String:
	return "%d m" % roundi(metres) if metres < 999.5 else "%.2f km" % (metres / 1000.0)


## "81 %"; "<1 %" and ">99 %" when it is not quite impossible or certain.
static func percent(share: float) -> String:
	if share > 0.0 and share < 0.01:
		return "<1 %"
	if share > 0.99 and share < 1.0:
		return ">99 %"
	return "%d %%" % roundi(share * 100.0)


static func _loss_text(expected: float, strength: int) -> String:
	return _t("%s of %d") % [_decimal(expected), strength]


static func _decimal(value: float) -> String:
	return "%.1f" % value


## Who else the salvo of a vehicle-level battle hits round `target` (TASK-297): own units too.
static func _support_circle(state: GameState, player: int, target: Unit) -> Array:
	var inside := FireSupportCommand.units_hit(state, player, target)
	var own := inside.filter(func(unit: Unit) -> bool: return unit.owner_id == player).size()
	var rows := []
	if inside.size() - own > 1:
		rows.append([_t("Enemies in the circle"), str(inside.size() - own)])
	if own > 0:
		rows.append([_t("Your own in the circle"), str(own)])
	return rows


## Mean hits of a mission, no more than the target has left.
static func _support_loss(state: GameState, target: Unit) -> float:
	var share := hit_share(state, BattleOrdersModel.SUPPORT, null, target)
	var hits := CombatForecast.binomial(FireSupportCommand.shots(state), share)
	var total := 0.0
	for k in hits.size():
		total += mini(k, target.hp) * hits[k]
	return total


static func _range_text(action: StringName, attacker: Unit) -> String:
	var near := attacker.definition.min_range_m
	var far := attacker.definition.max_range_m
	if action == OrderRules.BLIND_FIRE:
		var reach := OrderRules.definition(action).range_m_for(attacker.definition.unit_class)
		near = reach.x
		far = reach.y
	if near <= 0:
		return RangeText.metres(far)
	return "%s–%s" % [RangeText.metres(near), RangeText.metres(far)]


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
