class_name SkirmishRun
extends RefCounted
## One skirmish as the player chose it (TASK-345d): what the setup page hands to the battle scene
## and what "Fight again" starts over. It builds the BattleSetup through Skirmish and queues it in
## BattleOptions.

var side: StringName
var place: StringName
var mission: StringName
var limit: int
var own: Brigade
## The brigades' names as typed or shipped (a translation key for a ready-made one).
var own_name := ""
var enemy: Brigade
var enemy_name := ""
var seed_value := 0


## The player the human commands (1 when the enemy attacks).
func player() -> int:
	return SkirmishSettings.shipped().mission(mission).player_index()


## The same choices and enemy brigade with a new seed.
func again() -> SkirmishRun:
	var next := SkirmishRun.new()
	next.side = side
	next.place = place
	next.mission = mission
	next.limit = limit
	next.own = own
	next.own_name = own_name
	next.enemy = enemy
	next.enemy_name = enemy_name
	next.seed_value = Skirmish.next_seed(seed_value)
	return next


## The battle, each side's briefing titled with its faction and brigade; null when Skirmish
## refuses the choices.
func setup() -> BattleSetup:
	var made := Skirmish.build(side, place, mission, limit, own, enemy, seed_value)
	if made == null:
		return null
	for i in made.missions.size():
		var is_own := i == player()
		var faction := FactionRegistry.get_faction(made.factions[i])
		var brigade_name := own_name if is_own else enemy_name
		var parts: Array[String] = [String(TranslationServer.translate(faction.display_name))]
		if brigade_name != "":
			parts.append(String(TranslationServer.translate(brigade_name)))
		made.missions[i].formation_name = ": ".join(parts)
	return made


## Makes the next battle scene play this skirmish, placed by hand. False (and nothing changes)
## when the setup cannot be built.
func queue() -> bool:
	var made := setup()
	if made == null:
		return false
	BattleOptions.pending_setup = made
	BattleOptions.skirmish = self
	BattleOptions.deployment_requested = true
	return true
