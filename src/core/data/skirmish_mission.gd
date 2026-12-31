class_name SkirmishMission
extends Resource
## One mission of a skirmish (TASK-345d, GDD "Skirmish"): who attacks, how the goals start, where
## the sides deploy and how the battle is won. The setup builder, the page, the briefing and the
## remembered settings read the list of SkirmishSettings, so a new mission is a new entry.

## Who attacks, seen from the player.
enum Attacker { PLAYER, ENEMY, NOBODY }
## Who owns the goals at the start.
enum Goals { DEFENDERS, NEUTRAL }
## AROUND_GOALS: the attacker in its third of the cut, the defender around the goals.
## OWN_THIRDS: each side in its own third.
enum Layout { AROUND_GOALS, OWN_THIRDS }
## TAKE_OR_HOLD: the attacker takes both goals, else the defender holds both at the turn limit.
## HOLD_MOST: the side owning more goals at the turn limit. ELIMINATE always counts as well.
enum Victory { TAKE_OR_HOLD, HOLD_MOST }

@export var id: StringName
## Translation key of the mission's name and of the sentence about it on the setup page.
@export var name_key: String
@export var text_key: String
@export var attacker: Attacker = Attacker.NOBODY
@export var goals: Goals = Goals.NEUTRAL
@export var layout: Layout = Layout.OWN_THIRDS
@export var victory: Victory = Victory.HOLD_MOST


## The player index of the human: the attacker is player 0, so 1 when the enemy attacks.
func player_index() -> int:
	return 1 if attacker == Attacker.ENEMY else 0


## The attacking player, -1 when nobody attacks.
func attacking_player() -> int:
	return -1 if attacker == Attacker.NOBODY else 0


## The briefing task (BattleSetup.Mission.task) of `player`: the id when nobody attacks,
## otherwise &"attack" / &"defend".
func task_of(player: int) -> StringName:
	if attacker == Attacker.NOBODY:
		return id
	return &"attack" if player == attacking_player() else &"defend"


## "" when the entry is consistent.
func problem() -> String:
	if id == &"" or name_key == "" or text_key == "":
		return "a mission needs an id, a name and a text"
	var needs_attacker := (
		goals == Goals.DEFENDERS or layout == Layout.AROUND_GOALS or victory == Victory.TAKE_OR_HOLD
	)
	if needs_attacker and attacker == Attacker.NOBODY:
		return "mission '%s' needs an attacker" % id
	return ""
