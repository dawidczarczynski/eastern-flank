extends TestCase
## Texts of the end-of-operation notice (TASK-107b).

const Fixtures := preload("res://tests/fixtures.gd")
const Strikes := preload("res://tests/unit/test_strikes.gd")

var _state: OperationalState


func before_each() -> void:
	_state = Operation.build(&"suwalki_gap", 7)
	_state.turn = 31


func _event(winner: int, reason: StringName, by := -1) -> Dictionary:
	return {"winner": winner, "reason": reason, "by": by}


func test_headline_per_viewer_and_reason() -> void:
	var limit := _event(0, &"round_limit")
	assert_eq(StaffMapEndModel.headline(_state, limit, 0), "Victory")
	assert_eq(StaffMapEndModel.headline(_state, limit, 1), "Defeat")
	assert_eq(StaffMapEndModel.headline(_state, _event(-1, &"round_limit"), 0), "Draw")
	assert_eq(StaffMapEndModel.headline(_state, _event(1, &"corridor_closed", 1), 1), "Victory")
	var nuclear := _event(-1, &"nuclear_use", 1)
	assert_eq(StaffMapEndModel.headline(_state, nuclear, 1), "Defeat")
	assert_eq(StaffMapEndModel.headline(_state, nuclear, 0), "Nobody wins")


func test_reason_line_has_a_text_for_every_reason_and_a_generic_one() -> void:
	for reason in [&"corridor_closed", &"round_limit", &"nuclear_use"]:
		var line := StaffMapEndModel.reason_line(_state, _event(-1, reason, 1))
		assert_false(line.is_empty())
		assert_false(line.contains("%"), line)
	assert_eq(
		StaffMapEndModel.reason_line(_state, _event(-1, &"something_new")),
		"The operation has ended."
	)


func test_table_rows_from_the_score_payload() -> void:
	var event := _event(0, &"round_limit")
	event["score"] = {
		0:
		{
			"lines": [{"id": &"chernyakhovsk", "points": 5}, {"id": &"gap_open", "points": 10}],
			"escalation_penalty": -3,
			"total": 12
		},
		1:
		{
			"lines": [{"id": &"vilnius", "points": 5}, {"id": &"corridor", "points": 10}],
			"escalation_penalty": -6,
			"total": 9
		},
	}
	var rows := StaffMapEndModel.table_rows(_state, event, 0)
	assert_eq(rows.size(), 7)
	assert_eq(rows[0], PackedStringArray(["", "You", "Russia"]))
	assert_eq(rows[1], PackedStringArray(["Chernyakhovsk airfield", "5", ""]))
	assert_eq(rows[2], PackedStringArray(["Road to Kaunas open", "10", ""]))
	assert_eq(rows[3], PackedStringArray(["Vilnius", "", "5"]))
	assert_eq(rows[4], PackedStringArray(["Road to Belarus open", "", "10"]))
	assert_eq(rows[5], PackedStringArray(["Raising the war", "−3", "−6"]))
	assert_eq(rows[6], PackedStringArray(["Points", "12", "9"]))
	var russia := StaffMapEndModel.table_rows(_state, event, 1)
	assert_eq(russia[0], PackedStringArray(["", "You", "NATO"]), "the viewer's column first")
	assert_eq(russia[6], PackedStringArray(["Points", "9", "12"]))


func test_detail_line_counts_battles_and_lost_brigades_of_the_viewer() -> void:
	var brigades := 0
	for formation in _state.formations:
		brigades += 1 if formation.owner_id == 0 else 0
	for winner: int in [0, 1, -1]:
		_journal(&"battle_resolved", {"winner": winner})
	_journal(&"formation_destroyed", {"player": 0})
	_journal(&"formation_destroyed", {"player": 1})
	assert_eq(
		StaffMapEndModel.detail_line(_state, _event(0, &"round_limit"), 0),
		"Turns: 30. Battles: 3, won: 1. Your brigades lost: 1 of %d." % (brigades + 1)
	)


## The way through the commands and the journal: a strike and a battle each destroy a brigade.
func test_brigades_destroyed_by_a_strike_or_in_a_battle_are_lost() -> void:
	var state := Strikes._state()
	state.escalation_level = 2
	state.strike_stock[0][&"sure"] = 10
	var target := state.get_formation(&"r")
	for i in target.companies.size():
		target.companies[i].strength = 1 if i == 0 else 0
	var counts := [0, 0]
	for formation in state.formations:
		counts[formation.owner_id] += 1 if formation.strength() > 0 else 0
	var event := _event(0, &"round_limit")
	assert_true(OperationalSimulation.new(state).execute(StrikeCommand.new(&"sure", &"r", 1)))
	assert_true(state.get_formation(&"r") == null, "the strike destroyed it")
	assert_true(_lost(state, event, 1).ends_with("lost: 1 of %d." % counts[1]))
	assert_true(_lost(state, event, 0).ends_with("lost: 0 of %d." % counts[0]))

	Fixtures.theatre_contact(_state)
	var setup := _state.pending_battles[0]
	var loser := 1 - setup.attacker
	var before := _state.formations.filter(
		func(f: Formation) -> bool: return f.owner_id == loser and f.strength() > 0
	)
	var result := StaffMapContacts.draw_result(setup)
	result.winner = setup.attacker
	result.reason = &"annihilation"
	for company in result.companies:
		if company.player == loser:
			company.strength_end = 0
	result.settle(setup)
	assert_true(OperationalSimulation.new(_state).execute(ResolveBattleCommand.new(result)))
	var words := _lost(_state, event, loser)
	assert_true(words.ends_with("lost: 1 of %d." % before.size()), words)
	assert_true(_lost(_state, event, 1 - loser).contains("lost: 0 of"))


func _lost(state: OperationalState, event: Dictionary, viewer: int) -> String:
	return StaffMapEndModel.detail_line(state, event, viewer)


func _journal(kind: StringName, args: Dictionary) -> void:
	var entry := OperationalJournal.Entry.new()
	entry.turn = 2
	entry.category = &"battle"
	entry.kind = kind
	entry.args = args
	_state.journal.entries.append(entry)


func test_corridor_reason_line() -> void:
	assert_eq(
		StaffMapEndModel.reason_line(_state, _event(1, &"corridor_closed", 1)),
		"Russia held the Kaliningrad–Belarus link long enough. The operation ends."
	)


func test_rounds_played_and_resumed_score() -> void:
	assert_eq(StaffMapEndModel.rounds_played(_state, _event(-1, &"round_limit")), 30)
	assert_false(StaffMapEndModel.table_rows(_state, _event(-1, &"round_limit")).is_empty())


func test_annihilation_reason_lines_per_viewer() -> void:
	var won := _event(0, &"annihilation", 0)
	assert_eq(
		StaffMapEndModel.reason_line(_state, won, 0), "Enemy forces destroyed. The operation ends."
	)
	assert_eq(
		StaffMapEndModel.reason_line(_state, won, 1),
		"Your forces were destroyed. The operation ends."
	)
	assert_eq(
		StaffMapEndModel.reason_line(_state, _event(-1, &"annihilation", -1), 0),
		"Both sides were destroyed. The operation ends."
	)
	assert_eq(StaffMapEndModel.headline(_state, won, 0), "Victory")
	assert_eq(StaffMapEndModel.headline(_state, won, 1), "Defeat")
	assert_eq(StaffMapEndModel.headline(_state, _event(-1, &"annihilation", -1), 0), "Draw")


func test_annihilation_ends_mid_round() -> void:
	var event := _event(0, &"annihilation", 0)
	assert_eq(StaffMapEndModel.rounds_played(_state, event), 31)
	assert_true(StaffMapEndModel.detail_line(_state, event, 0).begins_with("Turns: 31."))
