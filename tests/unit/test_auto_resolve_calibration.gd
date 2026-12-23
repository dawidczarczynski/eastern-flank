extends TestCase
## The auto-resolve calibration harness (TASK-287): cases, played and auto rows, CSV, summary.


func _row(winner: int, lost: Array[int], reason := "eliminated") -> Dictionary:
	var start: Array[int] = [10, 20]
	return {
		"case": "abrams_v_t72",
		"seed": 3,
		"winner": winner,
		"turns": 6,
		"reason": reason,
		"start": start,
		"lost": lost,
	}


func test_every_case_is_a_vehicle_level_setup_and_leaves_the_default_off() -> void:
	for kind in AutoResolveCalibration.CASES:
		var setup := AutoResolveCalibration.setup(kind, 5)
		assert_true(setup.vehicle_level, kind)
		assert_eq(setup.seed, 5)
		assert_eq(CompanyExpansion.plan(setup).error, "", kind)
	assert_false(BattleSetup.vehicle_level_default)
	assert_true(AutoResolveCalibration.setup("nope", 1) == null)


func test_pair_companies() -> void:
	var setup := AutoResolveCalibration.setup("combined_pair", 1)
	var rows: Array = []
	for company in setup.companies:
		rows.append([company.player, company.unit_type])
	assert_eq(
		rows,
		[
			[0, &"m1a2_sepv3"],
			[0, &"homar_k"],
			[1, &"ru_motor_rifle"],
			[1, &"ru_motor_rifle"],
			[1, &"bm27_uragan"]
		]
	)


func test_played_rows_are_deterministic_and_cut_by_the_harness() -> void:
	var setup := AutoResolveCalibration.setup("abrams_v_t72", 2)
	var a := AutoResolveCalibration.play("abrams_v_t72", setup, 2)
	assert_eq(a, AutoResolveCalibration.play("abrams_v_t72", setup, 2))
	assert_eq(a["reason"], AutoResolveCalibration.HARNESS_LIMIT)
	assert_eq(a["winner"], -1)
	assert_eq(a["start"], [10, 16])


func test_auto_row_is_the_auto_resolve_result() -> void:
	var setup := AutoResolveCalibration.setup("mech_v_motor", 4)
	var r := AutoResolveCalibration.auto("mech_v_motor", setup)
	var result := AutoResolve.resolve(setup)
	assert_eq(r["winner"], result.winner)
	var lost := 0
	for company in result.companies:
		lost += company.strength_start - company.strength_end
	assert_eq((r["lost"][0] as int) + (r["lost"][1] as int), lost)


func test_csv_round_trip() -> void:
	var r := _row(1, [10, 4])
	assert_eq(AutoResolveCalibration.from_csv(AutoResolveCalibration.to_csv(r)), r)
	assert_eq(AutoResolveCalibration.from_csv(AutoResolveCalibration.CSV_HEADER), {})
	assert_eq(AutoResolveCalibration.from_csv("abrams_v_t72,3,1,6"), {}, "interrupted line")


func test_summary_and_gap() -> void:
	var played: Array[Dictionary] = [
		_row(0, [4, 20]), _row(1, [10, 10]), _row(0, [6, 20]), _row(-1, [4, 10], "harness_limit")
	]
	var s := AutoResolveCalibration.summarize(played)
	assert_eq([s["n"], s["cut"], s["draws"]], [4, 1, 25.0])
	assert_eq(s["lost"], [6.0, 15.0])
	assert_eq(s["share"], [50.0, 25.0])
	assert_true(absf((s["lost_error"][0] as float) - sqrt(24.0 / 3.0 / 4.0)) < 0.0001)
	var same := AutoResolveCalibration.gap(s, s)
	assert_true(same["ok"])
	var auto: Array[Dictionary] = [_row(0, [3, 18]), _row(0, [3, 18])]
	var g := AutoResolveCalibration.gap(AutoResolveCalibration.summarize(auto), s)
	assert_eq(g["loss_pct"], [-50.0, 20.0])
	assert_eq(g["share_points"], 50.0)
	assert_false(g["ok"])
