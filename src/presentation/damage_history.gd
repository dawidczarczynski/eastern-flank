class_name DamageHistory
extends RefCounted
## Which marks of the damage field (TASK-238) an event of the battle leaves: pure, from the event,
## its index in the simulation's event stream and the state right after the command that emitted
## it (what GameSimulation.event_emitted listeners see). BattleController derives the marks when an
## event is emitted and stamps them when it plays; a saved match (MatchRecord) gives the same marks
## again by re-running its commands (rebuild), so the field of a reloaded or replayed battle is the
## same picture. Look only: nothing here changes the state.
## The marks are GroundMarks dictionaries (crater, scorch, burnt; centre y = 0, the field is 2D);
## their randomness is seeded by the event index, never GameState.rng.

## Key of the marks on a queued event's view copy (attach).
const MARKS_KEY := &"view_damage_marks"
## Set on that copy once its marks were taken (take).
const TAKEN_KEY := &"view_damage_taken"


## The marks `event` leaves: craters and a scorch patch at the target of indirect fire and of a
## fire-support volley, the burnt ground of a destroyed vehicle or the scorch of a destroyed squad.
static func marks_for(
	event: Dictionary, index: int, state: GameState, hex_size: float
) -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	match event.get("type"):
		&"unit_attacked":
			var attacker := state.get_unit(event["attacker_id"])
			var target := state.get_unit(event["target_id"])
			if attacker == null or target == null:
				return marks
			var definition := attacker.definition
			# GroundMarks craters only indirect fire (TASK-131a: tanks fire far too).
			var range_m := float(definition.max_range_m) if definition.is_indirect() else 0.0
			var distance_m := attacker.position.distance_to(target.position)
			var counter: bool = event.get("counter", false)
			var center := BattleCursor.world_of(state, target.position, hex_size)
			marks.append_array(GroundMarks.craters(index, center, range_m, distance_m, counter))
			marks.append_array(
				GroundMarks.impact_scorch(index, center, range_m, distance_m, counter)
			)
		&"fire_support_used", &"fire_support_hit":
			var target := state.get_unit(event.get("target_id", event.get("unit_id", -1)))
			if target == null:
				return marks
			var center := BattleCursor.world_of(state, target.position, hex_size)
			var reach := GroundMarks.INDIRECT_RANGE_M
			var distance := GroundMarks.INDIRECT_DISTANCE_M
			marks.append_array(GroundMarks.craters(index, center, reach, distance, false))
			marks.append_array(GroundMarks.impact_scorch(index, center, reach, distance, false))
		&"unit_died":
			var unit := state.get_unit(event["unit_id"])
			if unit == null:
				return marks
			var center := BattleCursor.world_of(state, unit.position, hex_size)
			if WreckPlan.leaves_wreck(unit.definition):
				marks.append(GroundMarks.wreck_burnt(index, center))
			else:
				marks.append(GroundMarks.death_scorch(index, center))
	return marks


## The view's copy of `event` carrying its marks (marks_for under MARKS_KEY), or `event` itself
## when it leaves none: BattleController queues it when the simulation emits the event.
static func attach(event: Dictionary, index: int, state: GameState, hex_size: float) -> Dictionary:
	var marks := marks_for(event, index, state, hex_size)
	if marks.is_empty():
		return event
	var queued := event.duplicate()
	queued[MARKS_KEY] = marks
	return queued


## The marks of a queued event (attach) the first time it is asked, then none: the animation takes
## them at its impact, the end of the event's playback takes whatever is left, so every mark is
## stamped exactly once whether or not a view played it.
static func take(queued: Dictionary) -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	if not queued.has(MARKS_KEY) or queued.get(TAKEN_KEY, false):
		return marks
	queued[TAKEN_KEY] = true
	marks.assign(queued[MARKS_KEY])
	return marks


## The marks of a whole saved match, in order: its scenario rebuilt from the seed and every command
## executed again (as Replay.run), each emitted event's marks taken as BattleController takes them.
## Empty when the record does not replay (unknown scenario, an undecodable or rejected command).
static func rebuild(record: MatchRecord, hex_size: float) -> Array[Dictionary]:
	var marks: Array[Dictionary] = []
	var state := Scenario.build(record.scenario, record.seed, record.factions)
	if state == null:
		return marks
	var sim := GameSimulation.new(state)
	var index: Array[int] = [0]
	sim.event_emitted.connect(
		func(event: Dictionary) -> void:
			marks.append_array(marks_for(event, index[0], sim.state, hex_size))
			index[0] += 1
	)
	for entry: Dictionary in record.commands:
		var command := CommandCodec.from_dict(entry)
		if command == null or not sim.execute(command):
			marks.clear()
			return marks
	return marks
