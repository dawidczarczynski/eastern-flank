class_name AutoResolveCalibration
extends RefCounted
## Compares auto-resolve with expanded (vehicle-level) battles played AI-vs-AI (TASK-287, GDD
## "Battle hand-off and auto-resolve"): the calibration cases, one battle per seed as a row, and
## the per-case summary. Run by tools/calibrate_auto_resolve.sh --expanded.
##
## A row: case, seed, winner (-1 = draw or cut by the harness), turns, reason ("harness_limit"
## when `max_turns` ran out), start and lost = company strength of player 0 / 1.

const CASES: Array[String] = [
	"default_battle", "contact_battle", "abrams_v_t72", "mech_v_motor", "combined_pair"
]
## Companies of the pair cases per player, on the default battle's map and deployment columns.
const PAIRS := {
	"abrams_v_t72": [[&"m1a2_sepv3"], [&"t72b3", &"t72b3"]],
	"mech_v_motor":
	[[&"pl_mech_infantry", &"pl_mech_infantry"], [&"ru_motor_rifle", &"ru_motor_rifle"]],
	"combined_pair":
	[[&"m1a2_sepv3", &"homar_k"], [&"ru_motor_rifle", &"ru_motor_rifle", &"bm27_uragan"]],
}
const HARNESS_LIMIT := "harness_limit"
const CSV_HEADER := "case,seed,winner,turns,reason,start0,start1,lost0,lost1"
## Targets of TASK-287: relative loss gap in percent, winner share gap in points.
const LOSS_TARGET_PCT := 10.0
const SHARE_TARGET_POINTS := 5.0


## The vehicle-level BattleSetup of `kind` (CASES), Poland v Russia; null for an unknown case.
## Only `seed` differs between the setups of one case.
static func setup(kind: String, seed_value: int) -> BattleSetup:
	var before := BattleSetup.vehicle_level_default
	BattleSetup.vehicle_level_default = true
	var result: BattleSetup = null
	match kind:
		"default_battle":
			result = Scenario.suwalki_battle_setup(seed_value)
		"contact_battle":
			result = Scenario.contact_battle_setup(seed_value)
		_:
			if PAIRS.has(kind):
				result = _pair_setup(PAIRS[kind] as Array, seed_value)
	BattleSetup.vehicle_level_default = before
	return result


## `battle` expanded and played by the AI on both sides; {} when it cannot be started.
static func play(kind: String, battle: BattleSetup, max_turns: int) -> Dictionary:
	var state := Scenario.from_setup(battle)
	if state == null:
		return {}
	var sim := GameSimulation.new(state)
	if not MatchRunner.run(sim, max_turns):
		return {}
	var result := row(kind, battle, BattleResult.from_battle(battle, sim.state))
	if not sim.state.is_over():
		result["reason"] = HARNESS_LIMIT
	return result


## `battle` settled by AutoResolve with `rules` (null = the shipped ones).
static func auto(kind: String, battle: BattleSetup, rules: AutoResolveRules = null) -> Dictionary:
	return row(kind, battle, AutoResolve.resolve(battle, rules))


static func row(kind: String, battle: BattleSetup, result: BattleResult) -> Dictionary:
	var start: Array[int] = [0, 0]
	var lost: Array[int] = [0, 0]
	for company in result.companies:
		start[company.player] += company.strength_start
		lost[company.player] += company.strength_start - company.strength_end
	return {
		"case": kind,
		"seed": battle.seed,
		"winner": result.winner,
		"turns": result.turns,
		"reason": String(result.reason),
		"start": start,
		"lost": lost,
	}


static func to_csv(r: Dictionary) -> String:
	var start: Array = r["start"]
	var lost: Array = r["lost"]
	return (
		"%s,%d,%d,%d,%s,%d,%d,%d,%d"
		% [
			r["case"],
			r["seed"],
			r["winner"],
			r["turns"],
			r["reason"],
			start[0],
			start[1],
			lost[0],
			lost[1]
		]
	)


## The row of a CSV line; {} for the header, a blank or an incomplete line (an interrupted run).
static func from_csv(line: String) -> Dictionary:
	var parts := line.strip_edges().split(",")
	if parts.size() != 9 or not parts[1].is_valid_int() or not parts[8].is_valid_int():
		return {}
	var start: Array[int] = [int(parts[5]), int(parts[6])]
	var lost: Array[int] = [int(parts[7]), int(parts[8])]
	return {
		"case": parts[0],
		"seed": int(parts[1]),
		"winner": int(parts[2]),
		"turns": int(parts[3]),
		"reason": parts[4],
		"start": start,
		"lost": lost,
	}


## Of the rows of one case: n, mean strength lost per side ("lost") and its standard error
## ("lost_error"), mean start strength ("start"), winner share per side and of draws in percent
## ("share", "draws"), mean turns and the battles cut by the harness ("cut").
static func summarize(rows: Array[Dictionary]) -> Dictionary:
	var n := rows.size()
	var lost: Array[float] = [0.0, 0.0]
	var error: Array[float] = [0.0, 0.0]
	var start: Array[float] = [0.0, 0.0]
	var share: Array[float] = [0.0, 0.0]
	var draws := 0.0
	var turns := 0.0
	var cut := 0
	for r in rows:
		turns += float(r["turns"] as int) / n
		cut += 1 if r["reason"] == HARNESS_LIMIT else 0
		var winner: int = r["winner"]
		if winner < 0:
			draws += 100.0 / n
		else:
			share[winner] += 100.0 / n
		for p in 2:
			lost[p] += float((r["lost"] as Array)[p] as int) / n
			start[p] += float((r["start"] as Array)[p] as int) / n
	for p in 2:
		var squares := 0.0
		for r in rows:
			squares += pow(float((r["lost"] as Array)[p] as int) - lost[p], 2.0)
		error[p] = sqrt(squares / (n - 1) / n) if n > 1 else 0.0
	return {
		"n": n,
		"lost": lost,
		"lost_error": error,
		"start": start,
		"share": share,
		"draws": draws,
		"turns": turns,
		"cut": cut,
	}


## Gap of an auto-resolved summary to the played one: "loss_pct" per side (relative, signed),
## "share_points" (the largest gap of either side's winner share) and "ok" (both in the targets).
static func gap(auto_summary: Dictionary, played: Dictionary) -> Dictionary:
	var loss: Array[float] = [0.0, 0.0]
	var points := 0.0
	var ok := true
	for p in 2:
		var reference: float = (played["lost"] as Array)[p]
		var value: float = (auto_summary["lost"] as Array)[p]
		if reference > 0.0:
			loss[p] = 100.0 * (value - reference) / reference
		elif value > 0.0:
			loss[p] = INF
		ok = ok and absf(loss[p]) <= LOSS_TARGET_PCT
		var share_gap := absf(
			(auto_summary["share"] as Array)[p] as float - ((played["share"] as Array)[p] as float)
		)
		points = maxf(points, share_gap)
	ok = ok and points <= SHARE_TARGET_POINTS + 0.0001
	return {"loss_pct": loss, "share_points": points, "ok": ok}


## The companies of `sides` deployed like the default battle (Scenario.suwalki_battle_setup): no
## attacker, no posture, eliminate the enemy.
static func _pair_setup(sides: Array, seed_value: int) -> BattleSetup:
	var result := BattleSetup.new()
	result.seed = seed_value
	result.map_id = Scenario.SUWALKI_MAP_ID
	result.operation_name = Scenario.SUWALKI_OPERATION_NAME
	result.factions = FactionRegistry.DEFAULT_IDS.duplicate()
	var map := ImportedMap.find(Scenario.SUWALKI_MAP_ID)
	var tactical := TacticalMap.from_grid(map.to_grid(), null, map.metres_per_world_unit())
	var taken: Array[Vector2] = []
	for player in sides.size():
		result.conditions.append(BattleSetup.Conditions.new())
		var faction := FactionRegistry.get_faction(result.factions[player])
		for id: StringName in sides[player]:
			var definition := faction.find_unit(id)
			var column := Scenario.SUWALKI_FRONT_COLUMN
			if definition.is_indirect():
				column = Scenario.SUWALKI_BACK_COLUMN
			if player == 1:
				column = map.width - 1 - column
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = id
			company.strength = definition.max_hp
			var area := Scenario.deployment_area(tactical, map.width, map.height, column)
			company.position = Deployment.first_free(
				area, taken, float(MovementRules.shipped().deployment_spacing_m)
			)
			taken.append(company.position)
			result.companies.append(company)
	return result
