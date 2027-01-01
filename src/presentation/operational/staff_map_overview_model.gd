class_name StaffMapOverviewModel
extends RefCounted
## Pure view-model of the state of politics (TASK-119b, HUD v4: TASK-346h): the levels of the war
## and what each side caused (StaffMapLevelsWindow) and the countries as seen by a viewer
## (StaffMapCountryStates). Reads the OperationalState only, never changes it, holds no
## side-specific code. What happened is in the journal.
##
## Deliberate asymmetry (GDD "Escalation ladder"): the footer names what each side caused and
## de-escalated; the countries show effects only – nothing says who decided. Do not add a "by".

const STANCE_WORDS := {
	&"own": "own",
	&"allied": "allied",
	&"neutral": "neutral",
	&"hostile": "hostile",
	&"enemy": "enemy",
}


## One row per level 0 .. top: {level, name, roe, event, current, nuclear}.
static func ladder_rows(state: OperationalState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var ladder := state.ladder
	for level in ladder.levels.size():
		(
			rows
			. append(
				{
					"level": level,
					"name": StaffMapEscalation.level_name(state, level),
					"roe": StaffMapEscalation.roe_text(state, level),
					"event": _entry_event(state, level),
					"current": level == state.escalation_level,
					"nuclear": level == ladder.top(),
				}
			)
		)
	return rows


## Per side {name, caused, deescalated, net} (net = caused - deescalated, at least 0).
static func footer(state: OperationalState) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for side in state.player_sides.size():
		var caused: int = state.escalation_caused[side]
		var down: int = state.escalation_deescalated[side]
		(
			rows
			. append(
				{
					"name": StaffMapFormations.side_name(state, side),
					"caused": caused,
					"deescalated": down,
					"net": maxi(caused - down, 0),
				}
			)
		)
	return rows


## One row per country in setup order: {id, name, stance, stance_text, open, own, enemy, pending}.
## `stance` is own / allied / neutral / hostile / enemy as seen from `viewer`; `pending` is the
## number of formations that still come when the country joins (0 once contributed).
static func country_rows(state: OperationalState, viewer: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for country in state.countries:
		var stance := stance_for(state, viewer, country)
		var own := 0
		var enemy := 0
		for f in state.formations:
			if f.strength() <= 0 or state.country_at(f.coord) != country.id:
				continue
			if f.owner_id == viewer:
				own += 1
			else:
				enemy += 1
		(
			rows
			. append(
				{
					"id": country.id,
					"name": TranslationServer.translate(country.definition.display_name),
					"stance": stance,
					"stance_text": TranslationServer.translate(STANCE_WORDS[stance]),
					"open": CountryRules.may_enter_country(state, viewer, country.id),
					"own": own,
					"enemy": enemy,
					"pending": 0 if country.contributed else country.contribution.size(),
				}
			)
		)
	return rows


static func stance_for(state: OperationalState, viewer: int, country: CountryState) -> StringName:
	match CountryRules.relation(state, viewer, country.id):
		&"own":
			return &"own" if country.stance == CountryState.BELLIGERENT else &"allied"
		&"enemy":
			return &"enemy"
		&"hostile":
			return &"hostile"
	return &"neutral"


static func _entry_event(state: OperationalState, level: int) -> String:
	var ladder := state.ladder
	if level == ladder.top():
		return TranslationServer.translate("ESC_MARK_END")
	if level == ladder.sanctuary_open_level:
		return TranslationServer.translate("ESC_MARK_SANCTUARY")
	if level == ladder.allies_join_level:
		return TranslationServer.translate("ESC_MARK_ALLIES")
	if level == ladder.cap():
		return TranslationServer.translate("ESC_MARK_CAP")
	return ""
