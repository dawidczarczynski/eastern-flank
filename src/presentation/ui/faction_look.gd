class_name FactionLook
extends RefCounted
## Name and colour of a player's faction in a battle (FactionDefinition, data/factions/), with
## neutral stand-ins for a player without a known faction.

const NEUTRAL := Color("#a8a598")


static func color_of(faction: FactionDefinition) -> Color:
	return faction.color if faction != null else NEUTRAL


static func color(state: GameState, player_id: int) -> Color:
	return color_of(state.faction_of(player_id))


## Untranslated faction name (a translation key) of `player_id`; "Player N" when unknown.
static func name_of(state: GameState, player_id: int) -> String:
	var faction := state.faction_of(player_id)
	return faction.display_name if faction != null else "Player %d" % (player_id + 1)
