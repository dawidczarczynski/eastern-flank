class_name BattleKnowledge
extends RefCounted
## The one filter of what the player may know of the battle's units (TASK-346d). The ribbon, the log
## of the enemy's turn, the minimap and the unit views all ask it, so a hidden unit's name, place
## and deeds cannot come out of one of them alone. Today the rules hide only the enemy before the
## battle starts (deployment); tactical fog (TASK-007) would be added here.

var viewer := 0
## The other side is not known yet.
var enemy_hidden := false


func _init(player := 0) -> void:
	viewer = player


func knows_owner(owner_id: int) -> bool:
	return owner_id == viewer or not enemy_hidden


## False for null, as for a unit that is not known.
func knows(unit: Unit) -> bool:
	return unit != null and knows_owner(unit.owner_id)


## The living units the player may know of, in the order of the state.
func units(state: GameState) -> Array[Unit]:
	var known: Array[Unit] = []
	for unit: Unit in state.units.values():
		if unit.is_alive() and knows(unit):
			known.append(unit)
	return known


## Whether `player` belongs to NATO; its colour is blue whoever the human leads. A battle without
## factions counts player 0 as NATO.
static func is_nato(state: GameState, player: int) -> bool:
	var faction := state.faction_of(player)
	var side := SideDefinition.find_for_faction(faction.id) if faction != null else null
	return side.id == &"nato" if side != null else player == 0


## Full strength of `unit` in this battle.
static func max_hp(state: GameState, unit: Unit) -> int:
	return unit.definition.element_hp if state.vehicle_level else unit.definition.max_hp
