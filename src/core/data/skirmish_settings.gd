class_name SkirmishSettings
extends Resource
## The choices of a skirmish (TASK-345d), kept in data/battle/skirmish.tres: factions, places,
## missions, point limits and where the goals are. The cut size, turn limit, deployment distances
## and goal radius are those of contact battles (ContactSettings).

const PATH := "res://data/battle/skirmish.tres"

static var _shipped: SkirmishSettings

## Theatre map (ImportedMap id) the places' hexes are on.
@export var theatre: StringName
## The two factions; the first starts west, the second east.
@export var sides: Array[StringName] = []
@export var places: Array[SkirmishPlace] = []
@export var missions: Array[SkirmishMission] = []
## Point limits the player can choose.
@export var limits: Array[int] = []
## The two goals lie this far north and south of the cut's centre, metres.
@export var goal_offset_m: int = 1500
## Smallest distance between the two goals, metres.
@export var min_goal_gap_m: int = 2000


## The shipped data/battle/skirmish.tres, loaded once.
static func shipped() -> SkirmishSettings:
	if _shipped == null:
		_shipped = load(PATH) as SkirmishSettings
	return _shipped


func place(id: StringName) -> SkirmishPlace:
	for entry in places:
		if entry.id == id:
			return entry
	return null


func mission(id: StringName) -> SkirmishMission:
	for entry in missions:
		if entry.id == id:
			return entry
	return null


## The other faction; &"" for a faction that is not a side.
func enemy_of(side: StringName) -> StringName:
	var i := sides.find(side)
	return sides[1 - i] if i >= 0 and sides.size() == 2 else &""


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if sides.size() != 2 or sides[0] == sides[1]:
		return "a skirmish needs two different sides"
	if places.is_empty() or missions.is_empty() or limits.is_empty():
		return "no places, missions or limits"
	if goal_offset_m < 1 or min_goal_gap_m < 1:
		return "the goal distances must be positive"
	var found := _place_problem()
	return found if found != "" else _mission_problem()


func _place_problem() -> String:
	for entry in places:
		if entry == null or entry.id == &"" or entry.name_key == "" or place(entry.id) != entry:
			return "a place without a name or an id of its own"
		if Hex.distance(entry.west_hex, entry.east_hex) != 1:
			return "the hexes of place '%s' are not neighbours" % entry.id
	return ""


func _mission_problem() -> String:
	for entry in missions:
		if entry == null or mission(entry.id) != entry:
			return "a mission without an id of its own"
		var found := entry.problem()
		if found != "":
			return found
	return ""
