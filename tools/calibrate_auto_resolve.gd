extends SceneTree
## Compares AutoResolve with played AI-vs-AI battles of the same setups (TASK-128). Run via
## tools/calibrate_auto_resolve.sh. Prints per case: wins P0 / P1 / draws and mean strength lost
## by each side, for auto-resolve and for the played battle, and the largest win-share gap.
## `--expanded` (TASK-287) compares with vehicle-level battles instead (AutoResolveCalibration):
## `--seed=S` first seed, `--out=file.csv` appends each played battle and skips the seeds already
## in it, `--from=a.csv,b.csv` plays nothing and reports on the recorded battles. Auto-resolve is
## always computed for exactly the seeds of the played battles.

const CASES := ["crush", "mirror", "fortress", "siege", "caught"]
const POLAND_ROWS := [&"pl_mech_infantry", &"pl_mech_infantry", &"pl_mech_infantry", &"m1a2_sepv3"]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--expanded"):
		quit(_run_expanded(args))
		return
	var count := 50
	var max_turns := 60
	var only := ""
	var variants: Array[AutoResolveRules] = [AutoResolveRules.shipped()]
	for arg in args:
		if arg.begins_with("--seeds="):
			count = int(arg.get_slice("=", 1))
		elif arg.begins_with("--max-turns="):
			max_turns = int(arg.get_slice("=", 1))
		elif arg.begins_with("--rules="):
			variants = []
			for pair in arg.get_slice("=", 1).split(","):
				var rules := AutoResolveRules.new()
				rules.default_rounds = int(pair.get_slice(":", 0))
				rules.break_share = int(pair.get_slice(":", 1))
				variants.append(rules)
		elif arg.begins_with("--case="):
			only = arg.get_slice("=", 1)
	var worst := 0.0
	for kind: String in CASES:
		if only != "" and only != kind:
			continue
		var played := _tally()
		var autos: Array[Dictionary] = []
		for rules in variants:
			autos.append(_tally())
		for s in count:
			var setup := _case(kind, s + 1)
			for i in variants.size():
				_add(autos[i], AutoResolve.resolve(setup, variants[i]))
			_add_played(played, setup, max_turns)
		print("%-9s played %s" % [kind, _line(played)])
		for i in variants.size():
			var gap := _gap(autos[i], played, count)
			worst = maxf(worst, gap)
			print(
				(
					"%-9s auto %2d:%3d %s   gap %.0f points"
					% [
						"",
						variants[i].default_rounds,
						variants[i].break_share,
						_line(autos[i]),
						gap
					]
				)
			)
	print("Largest win-share gap (over every variant): %.0f points" % worst)
	quit()


## kind: "crush", "mirror", "fortress" (TASK-120), "siege" (8 v 4 attackers vs hills defence) and
## "caught" (defender caught on the march on plains).
func _case(kind: String, seed_value: int) -> BattleSetup:
	var pl: Array[StringName] = [&"poland", &"poland"]
	var advance := [&"advance", 0]
	var rows: Array = []
	match kind:
		"crush":
			pl = [&"poland", &"russia"]
			for t in [&"m1a2_sepv3", &"m1a2_sepv3", &"m1a2_sepv3", &"pl_mech_infantry"]:
				rows.append([0, t, 10])
			rows.append([1, &"ru_motor_rifle", 10])
			return _build(pl, rows, [advance, [&"defend", 1]], &"plains", seed_value)
		"siege":
			for i in 2:
				for t in POLAND_ROWS:
					rows.append([0, t, 10])
			for t in POLAND_ROWS:
				rows.append([1, t, 10])
			return _build(pl, rows, [advance, [&"defend", 1]], &"hills", seed_value)
		"caught":
			for player in 2:
				for t in POLAND_ROWS:
					rows.append([player, t, 10])
			return _build(pl, rows, [advance, [&"march", -1]], &"plains", seed_value)
	for player in 2:
		for t in POLAND_ROWS:
			rows.append([player, t, 10])
	if kind == "fortress":
		return _build(pl, rows, [advance, [&"defend", 1]], &"hills", seed_value)
	return _build(pl, rows, [advance, advance], &"plains", seed_value)


func _build(
	factions: Array[StringName], rows: Array, postures: Array, terrain: StringName, seed_value: int
) -> BattleSetup:
	# Played on the Suwalki map (Fixtures.auto_setup deploys there).
	# Loaded here, not preloaded: a preload changes the class load order and breaks the typed
	# formations of the contact battle in --script mode (--expanded).
	var fixtures: GDScript = load("res://tests/fixtures.gd")
	return fixtures.auto_setup(factions, rows, postures, terrain, seed_value)


func _tally() -> Dictionary:
	return {"wins": [0, 0], "draws": 0, "lost": [0, 0]}


func _add(tally: Dictionary, result: BattleResult) -> void:
	if result.winner < 0:
		tally["draws"] += 1
	else:
		tally["wins"][result.winner] += 1
	for company in result.companies:
		tally["lost"][company.player] += company.strength_start - company.strength_end


func _add_played(tally: Dictionary, setup: BattleSetup, max_turns: int) -> void:
	var state := Scenario.from_setup(setup)
	if state == null:
		return
	if setup.terrain == &"hills":
		for unit in state.units.values():
			if unit.owner_id != setup.attacker:
				MapTiles.force_terrain(
					state.map.grid(), state.map.hex_at(unit.position), Terrain.Type.HILLS
				)
	var sim := GameSimulation.new(state)
	MatchRunner.run(sim, max_turns)
	if state.winner < 0:
		tally["draws"] += 1
	else:
		tally["wins"][state.winner] += 1
	for unit in state.units.values():
		pass
	for i in setup.companies.size():
		var unit := state.units.get(i + 1) as Unit
		var left := 0 if unit == null else unit.hp
		tally["lost"][setup.companies[i].player] += setup.companies[i].strength - left


func _line(t: Dictionary) -> String:
	return (
		"%d / %d / %d  losses %.1f / %.1f"
		% [t["wins"][0], t["wins"][1], t["draws"], t["lost"][0] / _n(t), t["lost"][1] / _n(t)]
	)


func _n(t: Dictionary) -> float:
	return float(t["wins"][0] + t["wins"][1] + t["draws"])


func _gap(a: Dictionary, b: Dictionary, count: int) -> float:
	var worst := 0.0
	for p in 2:
		worst = maxf(worst, absf(a["wins"][p] - b["wins"][p]) * 100.0 / count)
	return worst


func _run_expanded(args: PackedStringArray) -> int:
	var count := 200
	var first := 1
	var max_turns := 50
	var out := ""
	var from := PackedStringArray()
	var cases := AutoResolveCalibration.CASES.duplicate()
	var variants: Array[AutoResolveRules] = [null]
	for arg in args:
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--seeds="):
			count = int(value)
		elif arg.begins_with("--seed="):
			first = int(value)
		elif arg.begins_with("--max-turns="):
			max_turns = int(value)
		elif arg.begins_with("--out="):
			out = value
		elif arg.begins_with("--from="):
			from = value.split(",")
		elif arg.begins_with("--case="):
			cases.assign(Array(value.split(",")))
		elif arg.begins_with("--rules="):
			variants.clear()
			for pair in value.split(","):
				variants.append(_rules_of(pair))
		elif arg != "--expanded":
			printerr("Unknown option '%s'" % arg)
			return 2
	for kind in cases:
		if not AutoResolveCalibration.CASES.has(kind):
			printerr("Unknown case '%s' (known: %s)" % [kind, AutoResolveCalibration.CASES])
			return 2
	var known: Dictionary[String, Dictionary] = {}
	for path in from:
		if not FileAccess.file_exists(path):
			printerr("Cannot read '%s'" % path)
			return 1
		_read_rows(path, known)
	var file: FileAccess = null
	if out != "" and from.is_empty():
		if FileAccess.file_exists(out):
			_read_rows(out, known)
		else:
			var created := FileAccess.open(out, FileAccess.WRITE)
			if created != null:
				created.store_line(AutoResolveCalibration.CSV_HEADER)
				created.close()
		file = FileAccess.open(out, FileAccess.READ_WRITE)
		if file == null:
			printerr("Cannot write '%s'" % out)
			return 1
		file.seek_end()
		file.store_line("")  # ends a line an interrupted run left open
	for kind in cases:
		var battle := AutoResolveCalibration.setup(kind, first)
		var rows: Array[Dictionary] = []
		for i in count:
			var key := "%s/%d" % [kind, first + i]
			if not known.has(key):
				if not from.is_empty():
					continue
				battle.seed = first + i
				var played := AutoResolveCalibration.play(kind, battle, max_turns)
				if played.is_empty():
					printerr("Battle %s could not be played" % key)
					return 1
				known[key] = played
				if file != null:
					file.store_line(AutoResolveCalibration.to_csv(played))
					file.flush()
			rows.append(known[key])
		_report_expanded(kind, battle, rows, variants)
	return 0


func _rules_of(pair: String) -> AutoResolveRules:
	var rules := AutoResolveRules.new()
	rules.default_rounds = int(pair.get_slice(":", 0))
	rules.break_share = int(pair.get_slice(":", 1))
	if pair.get_slice_count(":") > 2:
		rules.vehicle_loss_scale = int(pair.get_slice(":", 2))
	return rules


func _read_rows(path: String, known: Dictionary[String, Dictionary]) -> void:
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var r := AutoResolveCalibration.from_csv(line)
		if not r.is_empty():
			known["%s/%d" % [r["case"], r["seed"]]] = r


func _report_expanded(
	kind: String, battle: BattleSetup, rows: Array[Dictionary], variants: Array[AutoResolveRules]
) -> void:
	if rows.is_empty():
		print("%-15s no battles" % kind)
		return
	var played := AutoResolveCalibration.summarize(rows)
	print("%-15s played         %s" % [kind, _expanded_line(played)])
	for rules in variants:
		var autos: Array[Dictionary] = []
		for r in rows:
			battle.seed = r["seed"]
			autos.append(AutoResolveCalibration.auto(kind, battle, rules))
		var s := AutoResolveCalibration.summarize(autos)
		var g := AutoResolveCalibration.gap(s, played)
		var name := "shipped"
		if rules != null:
			name = (
				"%d:%d:%d" % [rules.default_rounds, rules.break_share, rules.vehicle_loss_scale]
			)
		print(
			(
				"%-15s auto %-9s %s | loss gap %+.0f%% / %+.0f%%, share gap %.1f points%s"
				% [
					"",
					name,
					_expanded_line(s),
					g["loss_pct"][0],
					g["loss_pct"][1],
					g["share_points"],
					" OK" if g["ok"] else ""
				]
			)
		)


func _expanded_line(s: Dictionary) -> String:
	return (
		(
			"n %d  lost %.2f+-%.2f of %.0f / %.2f+-%.2f of %.0f"
			+ "  wins %.1f%% / %.1f%% draws %.1f%%  turns %.1f cut %d"
		)
		% [
			s["n"],
			s["lost"][0],
			s["lost_error"][0],
			s["start"][0],
			s["lost"][1],
			s["lost_error"][1],
			s["start"][1],
			s["share"][0],
			s["share"][1],
			s["draws"],
			s["turns"],
			s["cut"]
		]
	)
