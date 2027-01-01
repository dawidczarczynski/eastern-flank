class_name StaffMapFormations
extends RefCounted
## Pure view rules of the formation symbols on the staff map (TASK-092b): own / enemy relative to
## the viewer, the names and colours of the sides, the strength in fifths, the short designation,
## the viewer side from the command line and Tab cycling. No nodes – tested headless.

const OWN := &"own"
const ENEMY := &"enemy"
const SEGMENTS := 5
## The side the human plays when the command line names none (TASK-094 moves it to the session).
const DEFAULT_SIDE := &"nato"
const SIDE_ARG := "--side="


## One view function decides friend or foe (TASK-114 turns it into stance(country, side)).
static func viewer_relation(owner_id: int, viewer_player: int) -> StringName:
	return OWN if owner_id == viewer_player else ENEMY


## A side keeps its colour whoever views the map (TASK-093b): the first side of the operation
## (player 0, NATO) is always blue, the second (Russia) always red. Only the shape (rectangle /
## diamond) and the YOUR / ENEMY labels depend on the viewer.
static func side_colour(palette: StaffMapPalette, owner_id: int) -> Color:
	return palette.side_own if owner_id == 0 else palette.side_enemy


## Translated name of the side `player` leads; "" when unknown.
static func side_name(state: OperationalState, player: int) -> String:
	var side := SideDefinition.find(state.player_sides[player])
	return TranslationServer.translate(side.display_name) if side != null else ""


## Lit segments of the 5-segment gauge: strength / max rounded to the nearest fifth (halves up),
## at least one while anything is left: 40 / 30 / 20 / 10 of 40 -> 5 / 4 / 3 / 1.
static func lit_segments(strength: int, max_strength: int) -> int:
	if strength <= 0 or max_strength <= 0:
		return 0
	@warning_ignore("integer_division")
	var lit := (2 * SEGMENTS * strength + max_strength) / (2 * max_strength)
	return clampi(lit, 1, SEGMENTS)


## Short designation "<battalion number>/<parent number>", e.g. "1/15" for the 1st Mechanised
## Battalion of the 15th Mechanised Brigade; read from the untranslated names.
static func designation(display_name: String, parent: String) -> String:
	var own := _leading_number(display_name)
	var higher := _leading_number(parent)
	if own == "":
		return higher
	return own if higher == "" else "%s/%s" % [own, higher]


## The player the human views the map as: `--side=<side id>` among the user arguments, else
## DEFAULT_SIDE, else player 0.
static func viewer_from_args(args: PackedStringArray, player_sides: Array[StringName]) -> int:
	var wanted := DEFAULT_SIDE
	for arg in args:
		if arg.begins_with(SIDE_ARG):
			wanted = StringName(arg.substr(SIDE_ARG.length()).to_lower())
	var index := player_sides.find(wanted)
	if index < 0:
		if wanted != DEFAULT_SIDE:
			push_warning("Staff map: unknown side '%s', using the default" % wanted)
		index = maxi(player_sides.find(DEFAULT_SIDE), 0)
	return index


## The id after `current` in `ids` (wrapping); the first one when `current` is not in the list.
static func next_in_cycle(ids: Array[StringName], current: StringName) -> StringName:
	if ids.is_empty():
		return &""
	var index := ids.find(current)
	return ids[(index + 1) % ids.size()] if index >= 0 else ids[0]


static func _leading_number(text: String) -> String:
	var digits := ""
	for ch in text:
		if ch < "0" or ch > "9":
			break
		digits += ch
	return digits
