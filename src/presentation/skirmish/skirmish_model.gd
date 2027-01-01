class_name SkirmishModel
extends RefCounted
## The choices of the Skirmish page (TASK-345d): side, place, mission, point limit, enemy and own
## brigade, kept in the settings file, with what each list offers and why the chosen brigade may
## not fight. Pure: no nodes; the rules are in Skirmish and Brigade.

const DEFAULT_MISSION := &"defend"
## The ready-made brigade chosen when nothing else is (its display name).
const DEFAULT_BRIGADE := "Balanced"
## The enemy brigade is drawn when the battle starts.
const ANY := &""

var settings: SkirmishSettings
var rules: BrigadeRules
var store_dir: String
var settings_path: String

var side: StringName
var place: StringName
var mission: StringName
var limit: int
## The enemy brigade: a ready-made id of the other side, or else a saved one's file and name (as
## for the own brigade); ANY without a file = drawn when the battle starts.
var enemy: StringName = ANY
var enemy_path := ""
var enemy_name := ""
## The chosen own brigade: a ready-made id, or else a saved one's file and name (a file number is
## used again after a delete, so both must match).
var own_ready: StringName
var own_path := ""
var own_name := ""


func _init(p_settings_path := GameSettings.PATH, p_store_dir := BrigadeStore.DIR) -> void:
	settings = SkirmishSettings.shipped()
	rules = BrigadeRules.shipped()
	settings_path = p_settings_path
	store_dir = p_store_dir
	load_choices()


## Reads the remembered choices; a missing or unknown value falls back to the first side and
## place, Defend, the larger limit, any enemy and the side's balanced brigade.
func load_choices() -> void:
	var stored := GameSettings.load_skirmish(settings_path)
	side = StringName(str(stored.get("side", "")))
	if not side in settings.sides:
		side = settings.sides[0]
	place = StringName(str(stored.get("place", "")))
	if settings.place(place) == null:
		place = settings.places[0].id
	mission = StringName(str(stored.get("mission", "")))
	if settings.mission(mission) == null:
		mission = DEFAULT_MISSION
	limit = str(stored.get("limit", "")).to_int()
	if not limit in settings.limits:
		limit = settings.limits.max()
	enemy = StringName(str(stored.get("enemy", "")))
	enemy_path = str(stored.get("enemy_path", ""))
	enemy_name = str(stored.get("enemy_name", ""))
	check_enemy()
	own_ready = StringName(str(stored.get("own", "")))
	own_path = str(stored.get("own_path", ""))
	own_name = str(stored.get("own_name", ""))
	check_own()


func save() -> void:
	var data := {
		"side": String(side),
		"place": String(place),
		"mission": String(mission),
		"limit": limit,
		"enemy": String(enemy),
		"enemy_path": enemy_path,
		"enemy_name": enemy_name,
		"own": String(own_ready),
		"own_path": own_path,
		"own_name": own_name,
	}
	GameSettings.save_skirmish(data, settings_path)


func choose_side(id: StringName) -> void:
	if id == side or not id in settings.sides:
		return
	side = id
	check_enemy()
	_choose_default_own()
	save()


func choose_place(id: StringName) -> void:
	if settings.place(id) != null:
		place = id
		save()


func choose_mission(id: StringName) -> void:
	if settings.mission(id) != null:
		mission = id
		save()


## A ready-made own brigade turns into the one of the same name for the new limit.
func choose_limit(points: int) -> void:
	if points == limit or not points in settings.limits:
		return
	var before := ReadyBrigades.shipped().find(own_ready)
	limit = points
	check_enemy()
	if before != null:
		own_ready = _ready_named(before.display_name)
	check_own()
	save()


## A ready-made brigade of the other side, or ANY.
func choose_enemy(id: StringName) -> void:
	enemy = id
	enemy_path = ""
	enemy_name = ""
	check_enemy()
	save()


## Chooses `entry` of own_choices, or with `for_enemy` of enemy_choices.
func choose_entry(entry: Dictionary, for_enemy: bool) -> void:
	if for_enemy:
		enemy = entry["ready"]
		enemy_path = entry["path"]
		enemy_name = entry["name"] if enemy_path != "" else ""
	else:
		own_ready = entry["ready"]
		own_path = entry["path"]
		own_name = entry["name"] if own_path != "" else ""
	save()


## Chooses the entry of own_choices at `index`.
func choose_own(index: int) -> void:
	var choices := own_choices()
	if index < 0 or index >= choices.size():
		return
	choose_entry(choices[index], false)


## Chooses the saved brigade in the file `path`; false (nothing changes) when that side has none
## there.
func choose_saved(path: String, for_enemy := false) -> bool:
	for entry in enemy_choices() if for_enemy else own_choices():
		if path != "" and entry["path"] == path:
			choose_entry(entry, for_enemy)
			return true
	return false


## What the enemy may bring besides ANY, as own_choices.
func enemy_choices() -> Array[Dictionary]:
	return _choices_of(settings.enemy_of(side))


## What the player may bring: see _choices_of.
func own_choices() -> Array[Dictionary]:
	return _choices_of(side)


## The ready-made brigades of `faction` for the limit, then its saved ones (whatever they cost):
## {"ready": id or &"", "path": "" or file, "name" (a translation key when ready-made),
## "brigade": Brigade}.
func _choices_of(faction: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for ready in ReadyBrigades.shipped().of_limit(faction, limit, rules):
		var entry := {"ready": ready.id, "path": "", "name": ready.display_name}
		entry["brigade"] = ready.brigade(rules)
		result.append(entry)
	for saved in BrigadeStore.list_all(store_dir):
		var template: BrigadeTemplate = saved["template"]
		if template == null or template.brigade.faction != faction:
			continue
		var entry := {"ready": &"", "path": saved["path"], "name": template.name}
		entry["brigade"] = template.brigade
		result.append(entry)
	return result


## The place of the chosen brigade in own_choices; -1 when the side has none at all.
func own_index() -> int:
	var choices := own_choices()
	for i in choices.size():
		if _is_chosen(choices[i]):
			return i
	return -1


## The chosen entry of own_choices; {} when there is none.
func own_entry() -> Dictionary:
	var index := own_index()
	return own_choices()[index] if index >= 0 else {}


## The chosen entry of enemy_choices; {} for ANY.
func enemy_entry() -> Dictionary:
	for entry in enemy_choices():
		if _is_chosen_enemy(entry):
			return entry
	return {}


## Why the chosen brigade may not fight, translated; "" when it may.
func reason() -> String:
	var entry := own_entry()
	return reason_of(entry.get("brigade", null) as Brigade, limit, rules)


## The same for the chosen enemy brigade; ANY always may.
func enemy_reason() -> String:
	var entry := enemy_entry()
	return reason_of(entry["brigade"], limit, rules) if not entry.is_empty() else ""


static func reason_of(brigade: Brigade, budget: int, brigade_rules: BrigadeRules) -> String:
	if brigade == null:
		return TranslationServer.translate("The brigade is empty")
	match brigade.validate(brigade_rules, budget):
		"":
			return ""
		"over_budget":
			var over := brigade.points(brigade_rules) - budget
			return BrigadeBuilderText.counted("SKIRMISH_OVER", over)
		"too_many_units":
			var words := String(TranslationServer.translate("More than %d units"))
			return words % brigade_rules.unit_limit
		"empty_brigade":
			return TranslationServer.translate("The brigade is empty")
	return TranslationServer.translate("This brigade has units that no longer exist or do not fit")


## The battle of the choices with the game seed `seed_value`; "Any" is drawn from it. Null when
## either brigade may not fight. `brigade` (from the builder) takes the place of the chosen one.
func build_run(seed_value: int, brigade: Brigade = null, brigade_name := "") -> SkirmishRun:
	var run := SkirmishRun.new()
	if brigade == null:
		var entry := own_entry()
		brigade = entry.get("brigade", null) as Brigade
		brigade_name = entry.get("name", "")
	if reason_of(brigade, limit, rules) != "" or brigade.faction != side:
		return null
	run.side = side
	run.place = place
	run.mission = mission
	run.limit = limit
	run.own = brigade
	run.own_name = brigade_name
	run.seed_value = seed_value
	var chosen := enemy_entry()
	if not chosen.is_empty():
		if enemy_reason() != "":
			return null
		run.enemy = chosen["brigade"]
		run.enemy_name = chosen["name"]
		return run
	var player := settings.mission(mission).player_index()
	var ready := BrigadeDraw.draw(settings.enemy_of(side), limit, seed_value, 1 - player)
	if ready == null:
		return null
	run.enemy = ready.brigade(rules)
	run.enemy_name = ready.display_name
	return run


func _is_chosen(entry: Dictionary) -> bool:
	if own_ready != &"":
		return entry["ready"] == own_ready
	return own_path != "" and entry["path"] == own_path and entry["name"] == own_name


func _is_chosen_enemy(entry: Dictionary) -> bool:
	if enemy != ANY:
		return entry["ready"] == enemy
	return enemy_path != "" and entry["path"] == enemy_path and entry["name"] == enemy_name


## Falls back to ANY when the chosen enemy is not listed (other side or limit, file deleted).
func check_enemy() -> void:
	if enemy_entry().is_empty():
		enemy = ANY
		enemy_path = ""
		enemy_name = ""


## Falls back to the default brigade when the chosen one is gone (its file was deleted).
func check_own() -> void:
	if own_index() < 0:
		_choose_default_own()


func _choose_default_own() -> void:
	own_path = ""
	own_name = ""
	own_ready = _ready_named(DEFAULT_BRIGADE)


## The side's ready-made brigade of this name for the limit; its first one without such a name.
func _ready_named(display_name: String) -> StringName:
	var offered := ReadyBrigades.shipped().of_limit(side, limit, rules)
	for ready in offered:
		if ready.display_name == display_name:
			return ready.id
	return offered[0].id if not offered.is_empty() else &""
