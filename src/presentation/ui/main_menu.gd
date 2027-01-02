extends Control
## Main menu in the HUD v4 look (TASK-346c, docs/design/hud_v4/screens.html): logo and entries on
## the left over MenuBackdrop; the page of the chosen entry (MenuPage) opens beside them. Pages
## are built when first opened. Mouse and keyboard: up / down and Enter in the menu, Enter moves
## into the page, Esc closes the page.
## Presentation only: it switches scenes, pages and the UI language (GameSettings stores the
## choice).

const BATTLE_SCENE := "res://scenes/battle/battle.tscn"
const STAFF_MAP_SCENE := "res://scenes/operational/staff_map.tscn"
## By path: the page names the battle's code, which would load with the menu (seconds).
const UNITS_PAGE := "res://src/presentation/ui/menu_units_page.gd"
## By path too: most runs never open it.
const BRIGADE_BUILDER := "res://src/presentation/brigade_builder/brigade_builder_screen.gd"
## And the Skirmish page: it names the rules of a battle.
const SKIRMISH_PAGE := "res://src/presentation/ui/menu_skirmish_page.gd"
const LOGO := preload("res://assets/branding/logo_hud.png")
const LEFT := 46.0
const LOGO_WIDTH := 195.0
const LOGO_INDENT := 7.0
const LOGO_GAP := 24.0
## The menu alone, without a page (docs/design/hud_v4/main_menu.html).
const HOME_LEFT := 60.0
const HOME_LOGO_WIDTH := 330.0
const HOME_LOGO_INDENT := 8.0
const HOME_LOGO_GAP := 30.0
const HOME_ABOVE_MIDDLE := 190.0
const LINE_ROOM := 17.0
## Entries in order: [page, translation key]. A line stands before "units".
const ENTRIES: Array[Array] = [
	["continue", "MENU_CONTINUE"],
	["campaign", "MENU_CAMPAIGN"],
	["skirmish", "MENU_SKIRMISH"],
	["brigades", "MENU_BRIGADES"],
	["units", "MENU_UNITS"],
	["settings", "Settings"],
	["quit", "MENU_QUIT"],
	["devtools", ""],
]
const LINE_BEFORE := "units"

## Where the settings are stored (a test points it at a temp file).
var settings_path := GameSettings.PATH
## Where the campaign saves are (a test points it at a temp folder).
var save_dir := CampaignSaver.DIR
## Where the saved brigades are (a test points it at a temp folder).
var brigade_dir := BrigadeStore.DIR
## The brigade builder while it is open (a BrigadeBuilderScreen).
var builder: Control
## Debug run (`--debug` user argument; a test sets it before _ready): the menu gets the Devtools
## page (benches and switches for the developer, not translated).
var debug := OS.get_cmdline_user_args().has("--debug")
var _backdrop: MenuBackdrop
var _page_layer := Control.new()
var _menu := VBoxContainer.new()
var _logo := TextureRect.new()
var _line := Control.new()
var _entries: Dictionary = {}  # page -> MenuEntry
var _pages: Dictionary = {}  # page -> MenuPage, built so far
var _open := ""  # the open page, "" = none
var _waiting: HudLabel  # shown while the Units page loads
var _loading_units := false
var _continue_problem := ""  # translation key of the last failed load
var _sound: Dictionary = {}  # GameSettings.load_sound(): master, ambient, music, muted


func _init() -> void:
	add_to_group(MenuMusic.GROUP)


func _ready() -> void:
	Engine.max_fps = FramePacing.max_fps(true)
	GameWindow.start(settings_path)
	GameSettings.apply_saved(settings_path)
	_sound = GameSettings.load_sound(settings_path)
	SoundMix.apply(_sound)
	GraphicsQuality.player_choice = GameSettings.load_quality(settings_path)
	StaffMapDefaults.terrain_viewer_session = false
	Session.abandon()  # the menu is outside any campaign (TASK-094c); Continue loads a save
	_build()
	refresh_texts()
	refresh_continue()
	var wanted := BattleOptions.take_menu_page()
	if wanted != "":
		show_page(wanted)
	if is_inside_tree():
		if wanted == "":
			_first_entry().grab_focus()
		if (
			_backdrop.living.moving
			and not MenuIntro.played
			and DisplayServer.get_name() != "headless"
		):
			add_child(MenuIntro.new(_menu, _logo))


func _notification(what: int) -> void:
	FramePacing.apply_notification(what)


func _process(_delta: float) -> void:
	if _loading_units:
		_poll_units()


## The menu entry of a page ("quit" too); null for one this menu does not have.
func entry(page_name: String) -> MenuEntry:
	return _entries.get(page_name)


## The page of that name, built when needed.
func page_of(page_name: String) -> MenuPage:
	if not _pages.has(page_name):
		var page := _make_page(page_name)
		_pages[page_name] = page
		page.hide()
		_page_layer.add_child(page)
		page.refresh_texts()
	return _pages[page_name]


## The open page; "" when only the menu shows.
func page() -> String:
	return _open


## Opens a page beside the menu ("" closes the open one) and moves the keyboard into it.
func show_page(page_name: String) -> void:
	var before := _open
	_open = page_name
	_loading_units = false
	_waiting.hide()
	for other: String in _entries:
		(_entries[other] as MenuEntry).chosen = other == page_name
	for other: String in _pages:
		(_pages[other] as MenuPage).visible = other == page_name
	if page_name == "":
		_backdrop.show_home()
		apply_hud_size()
		if is_inside_tree():
			(entry(before) if before != "" else _first_entry()).grab_focus()
		return
	var page := page_of(page_name)
	_fill(page_name, page)
	_backdrop.show_page(page.on_map)
	apply_hud_size()
	page.show()
	page.opened()
	var focus := page.first_focus()
	if is_inside_tree() and focus != null:
		focus.grab_focus()


## Opens the brigade builder of `faction` over the menu, for `budget` points (-1 = the rules').
## No "Fight" from the Brigades page: nothing takes the brigade there.
func open_builder(faction: StringName, budget := -1) -> void:
	if builder != null:
		return
	builder = (load(BRIGADE_BUILDER) as GDScript).new(faction, budget, brigade_dir) as Control
	builder.connect(&"back_requested", close_builder)
	for part: Control in [_backdrop, _page_layer, _menu]:
		part.hide()
	add_child(builder)


## Skirmish, Edit and New: the builder on `entry` of SkirmishModel's lists ({} = an empty brigade)
## with the point limit as its budget. "Fight" there starts the skirmish with the brigade as it
## stands; not for a brigade of the enemy.
func edit_skirmish_brigade(entry: Dictionary, for_enemy: bool) -> void:
	var model: SkirmishModel = page_of("skirmish").get("model")
	if builder != null:
		return
	open_builder(model.settings.enemy_of(model.side) if for_enemy else model.side, model.limit)
	if not for_enemy:
		builder.set("can_fight", true)
		builder.connect(&"brigade_chosen", _on_builder_fight)
	if entry.is_empty():
		return
	if entry["path"] != "":
		(builder.get("model") as BrigadeBuilderModel).load_saved(entry["path"])
		builder.call(&"refresh")
	else:
		builder.call(&"start_from", entry["ready"])


## Back to the page the builder was opened from.
func close_builder() -> void:
	if builder == null:
		return
	if _open == "skirmish":
		var built := builder.get("model") as BrigadeBuilderModel
		var own: StringName = (page_of(_open).get("model") as SkirmishModel).side
		page_of(_open).call(&"return_from_builder", built.path(), built.brigade.faction != own)
	remove_child(builder)
	builder.queue_free()
	builder = null
	for part: Control in [_backdrop, _page_layer, _menu]:
		part.show()
	var focus := page_of(_open).first_focus() if _open != "" else null
	if is_inside_tree() and focus != null:
		focus.grab_focus()


## The text that says why Continue is disabled or why the save did not load ("" when neither).
func continue_note() -> String:
	return tr(_continue_problem) if _continue_problem != "" else entry("continue").tooltip_text


## Enables Continue when a campaign save exists; otherwise its tooltip says why not.
func refresh_continue() -> void:
	var has_save := CampaignSaver.latest(save_dir) != ""
	entry("continue").disabled = not has_save
	entry("continue").tooltip_text = "" if has_save else tr("MENU_CONTINUE_NONE")


## Continue: loads the latest save (validated by its replay) into Session and opens the staff map.
## False (the page says why, the menu stays) when there is no save or it cannot be loaded.
func continue_campaign() -> bool:
	var path := CampaignSaver.latest(save_dir)
	var loaded := CampaignSaver.load_campaign(path) if path != "" else {}
	if loaded.is_empty() or loaded["error"] != "":
		_continue_problem = "CAMPAIGN_LOAD_" + String(loaded.get("error", "unreadable")).to_upper()
		if not loaded.is_empty():
			push_warning("Cannot load %s: %s" % [path, loaded["detail"]])
		refresh_continue()
		var page := page_of("continue") as MenuContinuePage
		page.problem = _continue_problem
		page.refresh_texts()
		return false
	_continue_problem = ""
	Session.resume(loaded["record"], loaded["simulation"])
	_change_scene(STAFF_MAP_SCENE)
	return true


## Sets every text in the current language (also after a language switch).
func refresh_texts() -> void:
	for item in ENTRIES:
		var button := entry(item[0])
		if button != null:
			button.text = tr(item[1]) if item[1] != "" else "Devtools"
	_waiting.text = tr("MENU_UNITS_LOADING")
	_backdrop.living.refresh()
	for page: MenuPage in _pages.values():
		page.refresh_texts()
	refresh_continue()


func _unhandled_key_input(event: InputEvent) -> void:
	if builder == null and event.is_action_pressed(&"ui_cancel") and _open != "":
		show_page("")
		get_viewport().set_input_as_handled()


func apply_hud_size() -> void:
	var home := _open == ""
	for button: MenuEntry in _entries.values():
		button.large = home
	var width := HOME_LOGO_WIDTH if home else LOGO_WIDTH
	_logo.custom_minimum_size = (
		Vector2(width, width * LOGO.get_height() / LOGO.get_width()) * HudSize.factor()
	)
	var frame := _logo.get_parent() as MarginContainer
	var indent := HOME_LOGO_INDENT if home else LOGO_INDENT
	frame.add_theme_constant_override(&"margin_left", roundi(HudSize.px(indent)))
	var gap := HOME_LOGO_GAP if home else LOGO_GAP
	frame.add_theme_constant_override(&"margin_bottom", roundi(HudSize.px(gap)))
	_line.custom_minimum_size.y = HudSize.px(LINE_ROOM)
	_line.queue_redraw()
	_place_menu()


func _on_moving_changed(on: bool) -> void:
	_backdrop.living.moving = on


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = HudColors.BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_backdrop = MenuBackdrop.new()
	_backdrop.living.moving = GameSettings.load_moving_background(settings_path)
	add_child(_backdrop)
	_page_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_page_layer)
	_build_menu()
	_waiting = HudLabel.new("", 12, MenuPage.TEXT_INK)
	_waiting.hide()
	add_child(_waiting)
	resized.connect(_place_menu)
	_menu.minimum_size_changed.connect(_place_menu)
	HudSize.track(self)
	var audio := AudioDirector.create(self, null, null, 1.0)
	audio.settings = _sound  # the Settings page edits this dictionary: clicks follow the volume
	audio.hook_tree(self)
	MenuMusic.start(get_tree() if is_inside_tree() else null)


func _build_menu() -> void:
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_theme_constant_override(&"separation", 0)
	add_child(_menu)
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu.add_child(frame)
	_logo.texture = LOGO
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	frame.add_child(_logo)
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_line.draw.connect(_draw_line)
	for item in ENTRIES:
		var page_name: String = item[0]
		if page_name == "devtools" and not debug:
			continue
		if page_name == LINE_BEFORE:
			_menu.add_child(_line)
		var button := MenuEntry.new()
		button.pressed.connect(_on_entry_pressed.bind(page_name))
		_menu.add_child(button)
		_entries[page_name] = button


func _draw_line() -> void:
	var middle := roundf(_line.size.y * 0.5)
	var home := _open == ""
	var from := HudSize.px(MenuEntry.LARGE_PAD if home else MenuEntry.PAD)
	var width := HudSize.px(MenuEntry.LARGE_WIDTH if home else MenuEntry.WIDTH)
	_line.draw_rect(Rect2(from, middle, width, 1.0), HudColors.LINE)


func _place_menu() -> void:
	if _open == "":
		_menu.size = _menu.get_combined_minimum_size()
		var top := size.y * 0.5 - HudSize.px(HOME_ABOVE_MIDDLE)
		top = clampf(top, MenuPage.EDGE, maxf(size.y - _menu.size.y - MenuPage.EDGE, MenuPage.EDGE))
		_menu.position = Vector2(HudSize.px(HOME_LEFT), top).round()
	else:
		MenuPage.place(_menu, LEFT, size)
	_waiting.position = Vector2(HudSize.px(MenuPage.LEFT), size.y * 0.5)


func _first_entry() -> MenuEntry:
	return entry("campaign") if entry("continue").disabled else entry("continue")


func _on_entry_pressed(page_name: String) -> void:
	match page_name:
		"quit":
			get_tree().quit()
		"units":
			_open_units()
		"campaign":
			_open_campaign()
		_:
			show_page(page_name)


func _make_page(page_name: String) -> MenuPage:
	var page_made: MenuPage
	match page_name:
		"continue":
			var page := MenuContinuePage.new(_backdrop)
			page.continue_requested.connect(continue_campaign)
			return page
		"campaign":
			var page := MenuCampaignPage.new(_backdrop)
			page.start_requested.connect(_on_side_chosen)
			return page
		"settings":
			var page := MenuSettingsPage.new(settings_path, _sound)
			page.language_changed.connect(refresh_texts)
			page.moving_changed.connect(_on_moving_changed)
			return page
		"devtools":
			var page := MenuDevtoolsPage.new()
			page.scene_requested.connect(_change_scene)
			page.terrain_viewer_requested.connect(_on_terrain_viewer)
			return page
	if page_name == "brigades":
		var brigades := MenuBrigadesPage.new()
		brigades.build_requested.connect(open_builder)
		page_made = brigades
	elif page_name == "skirmish":
		var script := load(SKIRMISH_PAGE) as GDScript
		page_made = script.new(settings_path, brigade_dir) as MenuPage
		page_made.connect(&"edit_requested", edit_skirmish_brigade)
		page_made.connect(&"start_requested", _start_skirmish)
	else:
		page_made = (load(UNITS_PAGE) as GDScript).new() as MenuPage
	return page_made


## Gives a page what it shows.
func _fill(page_name: String, page: MenuPage) -> void:
	if page_name == "continue":
		var path := CampaignSaver.latest(save_dir)
		(page as MenuContinuePage).show_save(CampaignSummary.read(path) if path != "" else null)
	elif page_name == "campaign":
		(page as MenuCampaignPage).present(
			OperationDefinition.find(StaffMapDefaults.DEFAULT_OPERATION)
		)


## Campaign: the choice of side; `--side=` skips it.
func _open_campaign() -> void:
	var definition := OperationDefinition.find(StaffMapDefaults.DEFAULT_OPERATION)
	if definition == null or definition.sides.size() != 2:
		push_warning("Main menu: no playable operation '%s'" % StaffMapDefaults.DEFAULT_OPERATION)
		return
	var side := side_from_args(OS.get_cmdline_user_args(), definition)
	if side != &"":
		_on_side_chosen(side)
		return
	show_page("campaign")


## The side id given by `--side=` when it is one of the operation's sides, else &"" (an unknown
## value falls back to the choice).
static func side_from_args(args: PackedStringArray, definition: OperationDefinition) -> StringName:
	for arg in args:
		if arg.begins_with(StaffMapFormations.SIDE_ARG):
			var wanted := StringName(arg.substr(StaffMapFormations.SIDE_ARG.length()).to_lower())
			for side in definition.sides:
				if side.id == wanted:
					return wanted
			return &""
	return &""


## Remembers the side for the staff map and opens it.
func _on_side_chosen(side_id: StringName) -> void:
	Session.chosen_side = side_id
	_change_scene(STAFF_MAP_SCENE)


## Skirmish: queues the battle and opens it behind the loading screen.
func _start_skirmish(run: SkirmishRun) -> void:
	if run.queue() and is_inside_tree():
		SceneLoader.open(get_tree(), BATTLE_SCENE, BattleOptions.pending_setup.operation_name)


## "Fight" in the builder opened by the Skirmish page: a saved brigade stays chosen; an unsaved one
## fights this once.
func _on_builder_fight(brigade: Brigade, brigade_name: String) -> void:
	var path := (builder.get("model") as BrigadeBuilderModel).path()
	var page := page_of("skirmish")
	page.call(&"return_from_builder", path)
	page.call(&"finish_map")  # as MenuSkirmishPage._on_start
	var model: SkirmishModel = page.get("model")
	var run := model.build_run(randi(), brigade, brigade_name)
	if run != null:
		_start_skirmish(run)


## The staff map without units or HUD: a click on a hex opens its terrain (StaffMap picker).
func _on_terrain_viewer() -> void:
	StaffMapDefaults.terrain_viewer_session = true
	_change_scene(STAFF_MAP_SCENE)


## Units: its code and the battle scene it takes the sunlight from load on a thread, so the menu
## does not freeze the first time.
func _open_units() -> void:
	if _loading_units:
		return
	if _pages.has("units") or not is_inside_tree():
		show_page("units")
		return
	show_page("")
	_open = "units"
	entry("units").chosen = true
	entry("units").grab_focus()
	_backdrop.show_page(false)
	apply_hud_size()
	_waiting.show()
	_loading_units = true
	for path: String in [UNITS_PAGE, BATTLE_SCENE]:
		ResourceLoader.load_threaded_request(path)


func _poll_units() -> void:
	for path: String in [UNITS_PAGE, BATTLE_SCENE]:
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	var kept: Array[Resource] = []  # the page's own load() finds them in the cache
	for path: String in [UNITS_PAGE, BATTLE_SCENE]:
		kept.append(ResourceLoader.load_threaded_get(path))
	show_page("units")


func _change_scene(path: String) -> void:
	if is_inside_tree():
		get_tree().change_scene_to_file(path)
