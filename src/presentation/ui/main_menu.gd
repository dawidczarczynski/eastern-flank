# gdlint: disable=max-public-methods
extends Control
## Main menu (TASK-084, TASK-124; layout of docs/design/operational_map/main_menu.html, variant A:
## logo and menu on the right over MenuBackdrop – the staff map breaking into the battle): Continue
## (the latest campaign save, TASK-094d), Start scenario, Operation (staff map, TASK-093a), Unit
## catalog and Settings. The scenario and the settings are separate pages of this scene, each with
## a Back button (Esc does the same).
## Presentation only: it switches scenes and the UI language (GameSettings stores the choice).

const BATTLE_SCENE := "res://scenes/battle/battle.tscn"
const CATALOG_SCENE := "res://scenes/ui/unit_catalog.tscn"
const STAFF_MAP_SCENE := "res://scenes/operational/staff_map.tscn"
const ARENA_SCENE := "res://scenes/battle/arena.tscn"
const HUD_PARTS_SCENE := "res://scenes/ui/hud_parts.tscn"
const BUTTON_WIDTH := 340.0
const EDGE_MARGIN := 64.0  # gap between the menu column and the screen edge
const LOGO := preload("res://assets/branding/logo_light.png")
const DEV_TUNABLES_SCRIPT := "res://src/presentation/dev_tunables.gd"
const LOOK_PRESET_SCRIPT := "res://src/presentation/look_preset.gd"
const FPS_OVERLAY_SCRIPT := "res://src/presentation/fps_overlay.gd"
const SCENARIO_WIDTH := 860.0
const PREVIEW_SIZE := Vector2(480, 340)

## Where the language is stored (a test points it at a temp file).
var settings_path := GameSettings.PATH
## Where the campaign saves are (a test points it at a temp folder).
var save_dir := CampaignSaver.DIR
## Debug run (`--debug` user argument; a test sets it before _ready): the main page gets a
## Devtools page (benches and switches for the developer, not translated).
var debug := OS.get_cmdline_user_args().has("--debug")
var _continue: Button  # main page: loads the latest campaign save
var _continue_note: Label  # why Continue is disabled / why the save did not load
var _continue_problem := ""  # translation key of the last failed load
var _scenario_name := BattleOptions.chosen(OS.get_cmdline_user_args())
var _start: Button  # main page: opens the scenario page
var _operation: Button  # main page: opens the operational staff map
var _catalog: Button
var _devtools: Button  # main page, debug only: opens the devtools page
var _devtools_page: Control
var _devtools_title: Label
var _arena_button: Button
var _terrain_button: Button  # devtools: the bare staff map; a click on a hex shows its terrain
var _hud_parts_button: Button  # devtools: the shared parts of HUD v4 in all states (TASK-346a)
## Devtools switches (toggle rows): graphics quality (Auto / LOW / HIGH / ULTRA, lit when forced),
## true unit size, look preset (lit when not the default) and the FPS overlay.
var _quality_row: StaffMapWindow.ToggleRow
var _look_row: StaffMapWindow.ToggleRow
var _fps_row: StaffMapWindow.ToggleRow
var _water_row: StaffMapWindow.ToggleRow
## Vehicle-level battles (TASK-281): companies expand into vehicles / squads in battles built later.
var _vehicle_row: StaffMapWindow.ToggleRow
var _tools_caption: Label
var _switches_caption: Label
var _devtools_back: Button
var _settings: Button
var _backdrop: MenuBackdrop
var _main_page: Control
var _scenario_page: Control
var _settings_page: Control
var _side_overlay: Control  # scrim + SideSelectWindow over the menu (TASK-149)
var _side_select: SideSelectWindow
var _scenario_buttons: Dictionary = {}  # scenario name -> Button
var _preview: ScenarioPreview
var _begin: Button  # scenario page: starts the battle
var _scenario_back: Button
var _scenario_title: Label
var _language: Button
var _settings_back: Button
var _settings_title: Label
var _sound: Dictionary = {}  # GameSettings.load_sound(): master, ambient, muted
var _graphics: Button
var _mute: Button
var _master_label: Label
var _master_slider: HSlider
var _ambient_label: Label
var _ambient_slider: HSlider


func _ready() -> void:
	Engine.max_fps = FramePacing.max_fps(true)
	GameSettings.apply_saved(settings_path)
	_sound = GameSettings.load_sound(settings_path)
	SoundMix.apply(_sound)
	GraphicsQuality.player_choice = GameSettings.load_quality(settings_path)
	StaffMapDefaults.terrain_viewer_session = false
	Session.abandon()  # the menu is outside any campaign (TASK-094c); Continue loads a save
	_build()
	refresh_texts()
	refresh_continue()
	if is_inside_tree():
		_start.grab_focus()


func _notification(what: int) -> void:
	FramePacing.apply_notification(what)


## Current language button text: "LANGUAGE: ENGLISH".
func language_text() -> String:
	return _language.text


func continue_button() -> Button:
	return _continue


## The text under Continue ("" when it is enabled and nothing failed).
func continue_note() -> String:
	return _continue_note.text if _continue_note.visible else ""


## Enables Continue when a campaign save exists; otherwise the note says why not.
func refresh_continue() -> void:
	var has_save := CampaignSaver.latest(save_dir) != ""
	_continue.disabled = not has_save
	var key := _continue_problem if has_save else "MENU_CONTINUE_NONE"
	_continue_note.text = tr(key) if key != "" else ""
	_continue_note.visible = key != ""
	_continue_note.add_theme_color_override(
		&"font_color", UiPalette.DISABLED if _continue_problem != "" else UiPalette.HUD_MUTED
	)
	_continue.tooltip_text = _continue_note.text


## Continue: loads the latest save (validated by its replay) into Session and opens the staff map.
## False (the note says why, the menu stays) when there is no save or it cannot be loaded.
func continue_campaign() -> bool:
	var path := CampaignSaver.latest(save_dir)
	var loaded := CampaignSaver.load_campaign(path) if path != "" else {}
	if loaded.is_empty() or loaded["error"] != "":
		_continue_problem = "CAMPAIGN_LOAD_" + String(loaded.get("error", "unreadable")).to_upper()
		if not loaded.is_empty():
			push_warning("Cannot load %s: %s" % [path, loaded["detail"]])
		refresh_continue()
		return false
	_continue_problem = ""
	Session.resume(loaded["record"], loaded["simulation"])
	if is_inside_tree():
		get_tree().change_scene_to_file(STAFF_MAP_SCENE)
	return true


func start_button() -> Button:
	return _start


func operation_button() -> Button:
	return _operation


func catalog_button() -> Button:
	return _catalog


func settings_button() -> Button:
	return _settings


func begin_button() -> Button:
	return _begin


func scenario_back_button() -> Button:
	return _scenario_back


func settings_back_button() -> Button:
	return _settings_back


func scenario_button(scenario_name: String) -> Button:
	return _scenario_buttons[scenario_name]


func preview() -> ScenarioPreview:
	return _preview


func selected_scenario() -> String:
	return _scenario_name


func language_button() -> Button:
	return _language


func graphics_button() -> Button:
	return _graphics


func mute_button() -> Button:
	return _mute


func master_slider() -> HSlider:
	return _master_slider


func ambient_slider() -> HSlider:
	return _ambient_slider


## The visible page: "main", "scenario" or "settings".
func page() -> String:
	if _scenario_page.visible:
		return "scenario"
	if _devtools_page != null and _devtools_page.visible:
		return "devtools"
	return "settings" if _settings_page.visible else "main"


func show_page(page_name: String) -> void:
	_main_page.visible = page_name == "main"
	_scenario_page.visible = page_name == "scenario"
	_settings_page.visible = page_name == "settings"
	if _devtools_page != null:
		_devtools_page.visible = page_name == "devtools"
	if not is_inside_tree():
		return
	match page_name:
		"main":
			_start.grab_focus()
		"scenario":
			_begin.grab_focus()
		"settings":
			_settings_back.grab_focus()
		"devtools":
			_devtools_back.grab_focus()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		if page() != "main":
			show_page("main")
			get_viewport().set_input_as_handled()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = UiPalette.BG_APP
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	add_child(ScreenDecor.new())
	var main_column := _column(BUTTON_WIDTH)
	_main_page = main_column.get_parent()
	_build_main(main_column)
	var scenario_column := _column(SCENARIO_WIDTH)
	_scenario_page = scenario_column.get_parent()
	_build_scenarios(scenario_column)
	var settings_column := _column(BUTTON_WIDTH)
	_settings_page = settings_column.get_parent()
	_build_settings(settings_column)
	if debug:
		var devtools_column := _column(BUTTON_WIDTH)
		_devtools_page = devtools_column.get_parent()
		_build_devtools(devtools_column)
	_build_side_select()
	var audio := AudioDirector.create(self, null, null, 1.0)
	audio.settings = _sound  # the menu edits this dictionary: clicks follow mute and volume
	audio.hook_tree(self)
	show_page("main")


## A page: a column of `width` on the right of the screen over a gradient that fades the backdrop
## into the panel colour (docs/design/operational_map/main_menu.html, variant A). Returns the
## column; its
## parent is the page (shown / hidden by show_page).
func _column(width: float) -> VBoxContainer:
	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(page)
	var shade := TextureRect.new()
	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([Color(UiPalette.PANEL_STRONG, 0.0), UiPalette.PANEL_STRONG])
	gradient.offsets = PackedFloat32Array([0.0, 0.26])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(1, 0)
	shade.texture = texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	shade.offset_left = -(width + EDGE_MARGIN + 96.0)
	shade.offset_right = 0.0
	page.add_child(shade)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	column.anchor_left = 1.0
	column.anchor_right = 1.0
	column.anchor_top = 0.5
	column.anchor_bottom = 0.5
	column.offset_left = -(width + EDGE_MARGIN)
	column.offset_right = -EDGE_MARGIN
	column.grow_vertical = Control.GROW_DIRECTION_BOTH
	page.add_child(column)
	return column


func _build_main(column: VBoxContainer) -> void:
	var logo := TextureRect.new()
	logo.texture = LOGO
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logo.custom_minimum_size = Vector2(
		BUTTON_WIDTH, BUTTON_WIDTH * LOGO.get_height() / LOGO.get_width()
	)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(logo)
	var hatch := HatchBar.new(UiPalette.AMBER, Vector2(BUTTON_WIDTH, 6), true)
	hatch.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(hatch)
	column.add_child(_spacer(26.0))
	_continue = _add_button(column, continue_campaign)
	_continue_note = MenuStyle.label("", HudTheme.display(600, 2), 13, UiPalette.HUD_MUTED)
	column.add_child(_continue_note)
	_start = _add_button(column, show_page.bind("scenario"))
	_operation = _add_button(column, _on_operation_pressed)
	_catalog = _add_button(column, _on_catalog_pressed)
	_settings = _add_button(column, show_page.bind("settings"))
	if debug:
		_devtools = _add_button(column, show_page.bind("devtools"))


func _build_scenarios(column: VBoxContainer) -> void:
	_scenario_title = MenuStyle.label("", HudTheme.display(700, 4), 28, UiPalette.HUD_TEXT)
	column.add_child(_scenario_title)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	column.add_child(row)
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 8)
	list.custom_minimum_size = Vector2(BUTTON_WIDTH, 0)
	row.add_child(list)
	var group := ButtonGroup.new()
	for scenario_name: String in BattleOptions.LABELS:
		var b := MenuStyle.plate("", true)
		b.button_group = group
		b.pressed.connect(_select_scenario.bind(scenario_name))
		list.add_child(b)
		_scenario_buttons[scenario_name] = b
	_preview = ScenarioPreview.new()
	_preview.custom_minimum_size = PREVIEW_SIZE
	row.add_child(_preview)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 12)
	column.add_child(buttons)
	_scenario_back = _add_button(buttons, show_page.bind("main"))
	_begin = _add_button(buttons, _on_begin_pressed)
	if not BattleOptions.LABELS.has(_scenario_name):  # e.g. a dev scenario from `--scenario=`
		_scenario_name = BattleOptions.LABELS.keys()[0]
	_select_scenario(_scenario_name)


func _build_settings(column: VBoxContainer) -> void:
	_settings_title = MenuStyle.label("", HudTheme.display(700, 4), 28, UiPalette.HUD_TEXT)
	column.add_child(_settings_title)
	_language = _add_button(column, _on_language_pressed)
	_graphics = _add_button(column, _on_graphics_pressed)
	_mute = _add_button(column, _on_mute_pressed)
	_master_label = MenuStyle.label("", HudTheme.display(600, 2), 13, UiPalette.HUD_TEXT)
	column.add_child(_master_label)
	_master_slider = _add_slider(column, _sound["master"], _on_master_changed)
	_ambient_label = MenuStyle.label("", HudTheme.display(600, 2), 13, UiPalette.HUD_TEXT)
	column.add_child(_ambient_label)
	_ambient_slider = _add_slider(column, _sound["ambient"], _on_ambient_changed)
	column.add_child(_spacer(10.0))
	_settings_back = _add_button(column, show_page.bind("main"))


## Debug only: the developer's benches. Add new devtools here as plates.
func _build_devtools(column: VBoxContainer) -> void:
	_devtools_title = MenuStyle.label("", HudTheme.display(700, 4), 28, UiPalette.HUD_TEXT)
	column.add_child(_devtools_title)
	_tools_caption = MenuStyle.caption("Tools")
	column.add_child(_tools_caption)
	_arena_button = _add_button(column, _on_arena_pressed)
	_terrain_button = _add_button(column, _on_terrain_pressed)
	_hud_parts_button = _add_button(column, _on_hud_parts_pressed)
	column.add_child(_spacer(6.0))
	# Switches (TASK-186b): kept in DevTunables, they count once the arena is open.
	_switches_caption = MenuStyle.caption("Switches")
	column.add_child(_switches_caption)
	_quality_row = _add_switch(column, "Graphics quality", _on_quality_pressed)
	_look_row = _add_switch(column, "Look preset", _on_look_pressed)
	_fps_row = _add_switch(column, "FPS overlay", _on_fps_pressed)
	_water_row = _add_switch(column, "Water errors", _on_water_pressed)
	_vehicle_row = _add_switch(column, "Vehicle-level units", _on_vehicle_pressed)
	add_child((load(FPS_OVERLAY_SCRIPT) as GDScript).new() as Label)
	column.add_child(_spacer(10.0))
	_devtools_back = _add_button(column, show_page.bind("main"))


func _on_quality_pressed() -> void:
	var dev := _dev_tunables()
	dev.quality_choice = (int(dev.quality_choice) + 1) % 4
	_refresh_devtools_switches()


func _on_look_pressed() -> void:
	var dev := _dev_tunables()
	var looks: Array = (load(LOOK_PRESET_SCRIPT) as GDScript).get("PRESETS").keys()
	dev.look_name = looks[(looks.find(dev.look_name) + 1) % looks.size()]
	dev.battle_overrides = true
	dev.apply_look()
	_refresh_devtools_switches()


func _on_fps_pressed() -> void:
	var dev := _dev_tunables()
	dev.fps_overlay = not dev.fps_overlay
	_refresh_devtools_switches()


func _on_water_pressed() -> void:
	var dev := _dev_tunables()
	dev.water_errors = not dev.water_errors
	_refresh_devtools_switches()


func _on_vehicle_pressed() -> void:
	var dev := _dev_tunables()
	dev.call("set_vehicle_units", not dev.call("vehicle_units"))
	_refresh_devtools_switches()


func _refresh_devtools_switches() -> void:
	var dev := _dev_tunables()
	var quality_names := ["AUTO", "LOW", "HIGH", "ULTRA"]
	var quality := int(dev.quality_choice)
	_quality_row.set_value(quality != 0, quality_names[quality])  # 0 = DevTunables.QualityChoice.AUTO
	var default_look: StringName = (load(LOOK_PRESET_SCRIPT) as GDScript).get("DEFAULT_PRESET")
	_look_row.set_value(dev.look_name != default_look, String(dev.look_name).to_upper())
	_fps_row.set_on(dev.fps_overlay)
	_water_row.set_on(dev.water_errors)
	_vehicle_row.set_on(dev.call("vehicle_units"))


## DevTunables, LookPreset and FpsOverlay are only needed on the DEVTOOLS page. They are loaded by
## path when used: naming them in this script would load the battle code with the menu (seconds).
func _dev_tunables() -> GDScript:
	return load(DEV_TUNABLES_SCRIPT) as GDScript


func _on_arena_pressed() -> void:
	get_tree().change_scene_to_file(ARENA_SCENE)


## The staff map without units or HUD: a click on a hex opens its terrain (StaffMap picker).
func _on_terrain_pressed() -> void:
	StaffMapDefaults.terrain_viewer_session = true
	get_tree().change_scene_to_file(STAFF_MAP_SCENE)


func _on_hud_parts_pressed() -> void:
	get_tree().change_scene_to_file(HUD_PARTS_SCENE)


func hud_parts_button() -> Button:
	return _hud_parts_button


func terrain_button() -> Button:
	return _terrain_button


func devtools_button() -> Button:
	return _devtools


func arena_button() -> Button:
	return _arena_button


func devtools_back_button() -> Button:
	return _devtools_back


func _add_button(parent: Control, handler: Callable) -> Button:
	var b := MenuStyle.plate("")
	b.pressed.connect(handler)
	parent.add_child(b)
	return b


## A devtools switch: the HUD toggle row (box, name, state word) without a key cap.
func _add_switch(parent: Control, label: String, handler: Callable) -> StaffMapWindow.ToggleRow:
	var row := StaffMapWindow.toggle_row(label.to_upper(), "")
	row.pressed.connect(handler)
	parent.add_child(row)
	return row


func _add_slider(parent: Control, value: float, handler: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = value
	slider.custom_minimum_size = Vector2(0, 24)
	slider.value_changed.connect(handler)
	parent.add_child(slider)
	return slider


func _spacer(height: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, height)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


## Sets every text in the current language (also after a language switch).
func refresh_texts() -> void:
	_backdrop.refresh_texts()
	_continue.text = tr("MENU_CONTINUE").to_upper()
	_start.text = tr("Start scenario").to_upper()
	_operation.text = tr("Operation").to_upper()
	_catalog.text = tr("Unit catalog").to_upper()
	_settings.text = tr("Settings").to_upper()
	if debug:
		_devtools.text = "DEVTOOLS"
		_devtools_title.text = "DEVTOOLS"
		_arena_button.text = "ARENA"
		_terrain_button.text = "TERRAIN VIEWER"
		_hud_parts_button.text = "HUD V4 PARTS"
		_tools_caption.text = "TOOLS"
		_switches_caption.text = "SWITCHES"
		_refresh_devtools_switches()
		_devtools_back.text = "‹ " + tr("Back").to_upper()
	_scenario_title.text = tr("Start scenario").to_upper()
	for scenario_name: String in _scenario_buttons:
		var label: String = BattleOptions.LABELS.get(scenario_name, scenario_name)
		(_scenario_buttons[scenario_name] as Button).text = tr(label).to_upper()
	_begin.text = tr("Start").to_upper()
	_scenario_back.text = "‹ " + tr("Back").to_upper()
	_settings_title.text = tr("Settings").to_upper()
	_settings_back.text = "‹ " + tr("Back").to_upper()
	var locale := GameSettings.normalize(TranslationServer.get_locale())
	var native: String = GameSettings.LOCALE_NAMES.get(locale, locale)
	_language.text = ("%s: %s" % [tr("Language"), native]).to_upper()
	_graphics.text = _graphics_text().to_upper()
	var state := tr("On") if not _sound["muted"] else tr("Off")
	_mute.text = ("%s: %s" % [tr("Sound"), state]).to_upper()
	_master_label.text = (
		("%s: %d%%" % [tr("Master volume"), roundi(_sound["master"] * 100.0)]).to_upper()
	)
	_ambient_label.text = (
		("%s: %d%%" % [tr("Ambient volume"), roundi(_sound["ambient"] * 100.0)]).to_upper()
	)


## "Graphics: Ultra", or "Graphics: Auto (High)" with the level the game picks by itself.
func _graphics_text() -> String:
	var choice := GraphicsQuality.player_choice
	var level := GraphicsQuality.pick(
		OS.get_cmdline_user_args() if choice < 0 else PackedStringArray(),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name()
	)
	var level_text := tr("QUALITY_" + GraphicsQuality.level_name(level))
	if choice < 0:
		level_text = "%s (%s)" % [tr("QUALITY_AUTO"), level_text]
	return "%s: %s" % [tr("Graphics"), level_text]


## Selects `scenario_name` in the list and shows its preview.
func _select_scenario(scenario_name: String) -> void:
	_scenario_name = scenario_name
	(_scenario_buttons[scenario_name] as Button).set_pressed_no_signal(true)
	_preview.show_scenario(scenario_name)


func _on_begin_pressed() -> void:
	BattleOptions.menu_choice = _scenario_name
	BattleOptions.deployment_requested = true
	SceneLoader.open(get_tree(), BATTLE_SCENE, Scenario.SUWALKI_OPERATION_NAME)


func _on_language_pressed() -> void:
	GameSettings.set_locale(GameSettings.next_locale(TranslationServer.get_locale()), settings_path)
	refresh_texts()
	refresh_continue()


## Operation: asks which side to command before the staff map opens (TASK-149).
func _on_operation_pressed() -> void:
	var definition := OperationDefinition.find(StaffMapDefaults.DEFAULT_OPERATION)
	if definition == null or definition.sides.size() != 2:
		push_warning("Main menu: no playable operation '%s'" % StaffMapDefaults.DEFAULT_OPERATION)
		get_tree().change_scene_to_file(STAFF_MAP_SCENE)
		return
	if side_from_args(OS.get_cmdline_user_args(), definition) != &"":
		Session.chosen_side = side_from_args(OS.get_cmdline_user_args(), definition)
		get_tree().change_scene_to_file(STAFF_MAP_SCENE)  # --side= skips the chooser
		return
	_side_select.present(definition, StaffMapDefaults.DEFAULT_SEED, get_viewport_rect().size)
	_side_overlay.show()
	_side_select.card(0).grab_focus()
	if is_inside_tree():  # fade 150 ms
		_side_overlay.modulate.a = 0.0
		create_tween().tween_property(_side_overlay, "modulate:a", 1.0, 0.15)


## The side id given by `--side=` when it is one of the operation's sides, else &"" (an unknown
## value falls back to the chooser).
static func side_from_args(args: PackedStringArray, definition: OperationDefinition) -> StringName:
	for arg in args:
		if arg.begins_with(StaffMapFormations.SIDE_ARG):
			var wanted := StringName(arg.substr(StaffMapFormations.SIDE_ARG.length()).to_lower())
			for side in definition.sides:
				if side.id == wanted:
					return wanted
			return &""
	return &""


## The side selection overlay: a scrim (a click on it goes back) and the window, hidden.
func _build_side_select() -> void:
	_side_overlay = Control.new()
	_side_overlay.name = "SideOverlay"
	_side_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_side_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_side_overlay.gui_input.connect(_on_side_overlay_input)
	var scrim := ColorRect.new()
	scrim.color = UiPalette.SCRIM_SCREEN
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side_overlay.add_child(scrim)
	_side_select = SideSelectWindow.new()
	_side_select.cancelled.connect(close_side_select)
	_side_select.start_requested.connect(_on_side_chosen)
	_side_overlay.add_child(_side_select)
	_side_overlay.hide()
	add_child(_side_overlay)


func _on_side_overlay_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		close_side_select()


## Closes the side selection (BACK, X, Esc, click on the scrim); false when it was not open.
func close_side_select() -> bool:
	var was_open := _side_overlay.visible
	_side_overlay.hide()
	if was_open and is_inside_tree():
		_operation.grab_focus()
	return was_open


func side_select() -> SideSelectWindow:
	return _side_select


func is_side_select_open() -> bool:
	return _side_overlay.visible


## START: remembers the side for the staff map and opens it.
func _on_side_chosen(side_id: StringName) -> void:
	Session.chosen_side = side_id
	if is_inside_tree():
		get_tree().change_scene_to_file(STAFF_MAP_SCENE)


func _on_catalog_pressed() -> void:
	get_tree().change_scene_to_file(CATALOG_SCENE)


## The next battle draws with the new level; nothing in the menu depends on it.
func _on_graphics_pressed() -> void:
	GraphicsQuality.player_choice = GameSettings.next_quality(GraphicsQuality.player_choice)
	GameSettings.save_quality(GraphicsQuality.player_choice, settings_path)
	refresh_texts()


func _on_mute_pressed() -> void:
	_sound["muted"] = not _sound["muted"]
	_store_sound()


func _on_master_changed(value: float) -> void:
	_sound["master"] = value
	_store_sound()


func _on_ambient_changed(value: float) -> void:
	_sound["ambient"] = value
	_store_sound()


func _store_sound() -> void:
	SoundMix.apply(_sound)
	GameSettings.save_sound(_sound, settings_path)
	refresh_texts()
