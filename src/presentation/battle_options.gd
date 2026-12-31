class_name BattleOptions
extends RefCounted
## Debug options of the battle scene read from the user command line (after `--`), e.g.
## `tools/run.sh --scenario=suwalki_battle` (TASK-088). Pure parsing, no scene access.

const SCENARIO_PREFIX := "--scenario="
const DEFAULT_SCENARIO := "suwalki_battle"
## Scenario picked in the main menu; "" = none (the `--scenario=` argument or the default applies).
static var menu_choice := ""
## A battle to start instead of a scenario (TASK-094b: the staff map's debug "Open battle map");
## the battle scene takes it once (take_pending_setup), so a later start uses the scenario again.
static var pending_setup: BattleSetup = null

## The skirmish `pending_setup` belongs to (TASK-345d); the battle scene takes it with the setup.
static var skirmish: SkirmishRun = null

## The next battle is started by a player from the game (main menu, staff map): it opens with the
## deployment phase (TASK-210). Off for everything else that opens the battle scene (tools, frame
## suite, recordings, tests), so their pictures and timings stay as they were.
static var deployment_requested := false

## The page the main menu opens when it next starts ("" = none): the way from a finished single
## battle back to its setup (TASK-346f).
static var menu_page := ""


## The requested menu page, cleared; "" when there is none.
static func take_menu_page() -> String:
	var page := menu_page
	menu_page = ""
	return page


## Whether the battle starting now was asked for with a deployment phase; clears the request.
static func take_deployment_request() -> bool:
	var requested := deployment_requested
	deployment_requested = false
	return requested


## The skirmish of the pending setup, cleared; null when there is none.
static func take_skirmish() -> SkirmishRun:
	var run := skirmish
	skirmish = null
	return run


## The pending setup, cleared; null when there is none.
static func take_pending_setup() -> BattleSetup:
	var setup := pending_setup
	pending_setup = null
	return setup


## The scenario to start: the main menu's choice, else `--scenario=` / the default.
static func chosen(args: PackedStringArray) -> String:
	return menu_choice if menu_choice in Scenario.NAMES else scenario_name(args)


## The scenario after `current` in Scenario.NAMES (wraps around).
static func next_scenario(current: String) -> String:
	var i := Scenario.NAMES.find(current)
	return Scenario.NAMES[(i + 1) % Scenario.NAMES.size()]


## The scenario named by `--scenario=<name>` (one of Scenario.NAMES); DEFAULT_SCENARIO when the
## option is missing, or – with a warning – when the name is unknown. The last option wins.
static func scenario_name(args: PackedStringArray) -> String:
	var result := DEFAULT_SCENARIO
	for arg in args:
		if not arg.begins_with(SCENARIO_PREFIX):
			continue
		var candidate := arg.substr(SCENARIO_PREFIX.length()).strip_edges()
		if candidate in Scenario.NAMES:
			result = candidate
		else:
			push_warning(
				(
					"Unknown scenario '%s' (%s); using %s"
					% [candidate, ", ".join(Scenario.NAMES), DEFAULT_SCENARIO]
				)
			)
			result = DEFAULT_SCENARIO
	return result
