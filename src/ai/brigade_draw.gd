class_name BrigadeDraw
extends RefCounted
## The AI's choice of a ready-made brigade (TASK-345b, GDD "Brigades"). Pure: its own RNG, seeded
## from the game seed and the player, so no battle's `GameState.rng` is drawn from.


## One of `faction`'s ready-made brigades that are valid at `budget` points, the same for the same
## arguments; null when none is.
static func draw(
	faction: StringName,
	budget: int,
	seed_value: int,
	player: int,
	catalog: ReadyBrigades = null,
	rules: BrigadeRules = null
) -> ReadyBrigade:
	if catalog == null:
		catalog = ReadyBrigades.shipped()
	if rules == null:
		rules = BrigadeRules.shipped()
	var valid: Array[ReadyBrigade] = []
	for ready in catalog.of_faction(faction):
		if ready.brigade(rules).validate(rules, budget) == "":
			valid.append(ready)
	if valid.is_empty():
		return null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("brigade_draw:%d:%d" % [seed_value, player])
	return valid[rng.randi_range(0, valid.size() - 1)]
