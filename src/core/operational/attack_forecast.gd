class_name AttackForecast
extends RefCounted
## A forecast for the staff map (TASK-346g), never a rule: which enemy formation is likely to
## attack a formation that stands on a hex, and how that battle would probably end. It knows only
## what the map shows (positions, not the other side's orders), changes nothing and draws nothing
## from `state.rng`: the odds come from auto-resolving the same battle with fixed seeds.

const RUNS := 12
const POSTURE := &"advance"
## Share of the battles the defender holds, from which the odds are good / even.
const GOOD_SHARE := 0.6
const EVEN_SHARE := 0.4
## The ratios the odds are rounded to, best first: [defender, attacker].
const RATIOS: Array[Vector2i] = [
	Vector2i(5, 1),
	Vector2i(3, 1),
	Vector2i(2, 1),
	Vector2i(3, 2),
	Vector2i(1, 1),
	Vector2i(2, 3),
	Vector2i(1, 2),
	Vector2i(1, 3),
	Vector2i(1, 5),
]


## The strongest enemy that can get next to `at` in one turn and may attack there; null when none
## can. `defender` is the formation that will stand on `at` (it may still be on its way).
static func attacker(state: OperationalState, defender: Formation, at: Vector2i) -> Formation:
	var best: Formation = null
	var posture := OperationalPosture.find(POSTURE)
	if posture == null:
		return null
	for enemy in state.formations:
		if enemy.owner_id == defender.owner_id or enemy.strength() <= 0:
			continue
		if best != null and enemy.strength() <= best.strength():
			continue
		if not CountryRules.may_enter(state, enemy.owner_id, at):
			continue
		if _gets_next_to(state, enemy, at, OperationalOrders.budget(enemy, posture)):
			best = enemy
	return best


## Share (0 … 1) of the battles in which `defender`, standing on `at`, holds against `enemy`. A
## battle without a winner counts as held; -1 when the battle cannot be fought.
static func hold_share(
	state: OperationalState, enemy: Formation, defender: Formation, at: Vector2i
) -> float:
	var held := 0
	var setup := ContactRules.draft(state, enemy, defender, 1, at)
	for run in RUNS:
		setup.seed = run + 1
		var result := AutoResolve.resolve(setup)
		if result == null:
			return -1.0
		if result.winner != enemy.owner_id:
			held += 1
	return float(held) / RUNS


## `share` as one of RATIOS, the nearest one.
static func ratio(share: float) -> Vector2i:
	var best := RATIOS[0]
	var gap := 2.0
	for entry in RATIOS:
		var distance := absf(share - float(entry.x) / (entry.x + entry.y))
		if distance < gap:
			gap = distance
			best = entry
	return best


## &"good", &"even" or &"poor" for the defender.
static func grade(share: float) -> StringName:
	if share >= GOOD_SHARE:
		return &"good"
	return &"even" if share >= EVEN_SHARE else &"poor"


static func _gets_next_to(
	state: OperationalState, enemy: Formation, at: Vector2i, budget: int
) -> bool:
	var distance := Hex.distance(enemy.coord, at)
	if distance <= 1:
		return true
	# Every step costs at least 1, so a farther enemy cannot come: no search needed.
	if distance - 1 > maxi(budget, 1):
		return false
	var reached := OperationalRoutes.reach(state, enemy, budget)
	for hex in Hex.neighbors(at):
		if reached.has(hex):
			return true
	return false
