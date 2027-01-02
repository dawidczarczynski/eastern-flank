class_name MenuSettingsPage
extends MenuPage
## Main menu, Settings (docs/design/hud_v4/screens.html): one row per setting, every choice visible.
## A choice counts at once and is stored (GameSettings). In a battle (TASK-346f, the pause) it holds
## only what counts at once: full screen, HUD size, sound and volumes.

signal language_changed
signal moving_changed(on: bool)

const WIDTH := 430.0
const LABEL_WIDTH := 86.0
const LABEL_GAP := 12.0
const LOCALE_NAME := "locale"
const QUALITY := "quality"
const HUD_SIZE := "hud_size"
const SOUND := "sound"
const MOVING := "moving"
const FULL_SCREEN := "full_screen"
const QUALITY_KEYS := {
	GameSettings.QUALITY_AUTO: "QUALITY_AUTO",
	GraphicsQuality.Level.PERFORMANCE: "QUALITY_PERFORMANCE",
	GraphicsQuality.Level.HIGH: "QUALITY_HIGH",
}

var master: HudSlider
var ambient: HudSlider
var music: HudSlider
## GameSettings.load_sound(): master, ambient, music, muted. Shared with the menu's AudioDirector.
var sound: Dictionary
var _path: String
var _heading: HudLabel
var _labels: Dictionary = {}  # translation key -> HudLabel
var _choices: Dictionary = {}  # setting -> {value: HudButton}
var _master_value: HudLabel
var _ambient_value: HudLabel
var _music_value: HudLabel
var _note: HudLabel
var _in_battle: bool


func _init(settings_path: String, sound_settings: Dictionary, in_battle := false) -> void:
	super()
	_in_battle = in_battle
	_path = settings_path
	sound = sound_settings
	_heading = _title()
	if not in_battle:
		_add_choice("Language", LOCALE_NAME, GameSettings.LOCALES, _on_language)
		_add_choice("Graphics", QUALITY, GameSettings.QUALITIES.values(), _on_quality)
	_add_choice("MENU_FULL_SCREEN", FULL_SCREEN, [true, false], _on_full_screen)
	_add_choice("MENU_HUD_SIZE", HUD_SIZE, HudSize.STEPS, _on_hud_size)
	if not in_battle:
		_add_choice("MENU_MOVING", MOVING, [true, false], _on_moving)
	_add_choice("Sound", SOUND, [true, false], _on_sound)
	master = HudSlider.new(sound["master"])
	_master_value = _add_slider("MENU_VOLUME", master, _on_master)
	music = HudSlider.new(sound["music"])
	_music_value = _add_slider("MENU_MUSIC", music, _on_music)
	ambient = HudSlider.new(sound["ambient"])
	_ambient_value = _add_slider("MENU_FOREST_SOUND", ambient, _on_ambient)
	_note = HudLabel.new("", 12, TEXT_INK, false, WIDTH)
	column.add_child(_note)


func first_focus() -> Control:
	if _in_battle:
		return choice(HUD_SIZE, HudSize.percent)
	return choice(LOCALE_NAME, GameSettings.normalize(TranslationServer.get_locale()))


## The button of `value` in the row of `setting`.
func choice(setting: String, value: Variant) -> HudButton:
	return (_choices[setting] as Dictionary).get(value)


## The value chosen in the row of `setting`.
func chosen(setting: String) -> Variant:
	for value: Variant in _choices[setting]:
		if choice(setting, value).button_pressed:
			return value
	return null


func refresh_texts() -> void:
	_heading.text = tr("Settings")
	for key: String in _labels:
		(_labels[key] as HudLabel).text = tr(key)
	for locale: String in _choices.get(LOCALE_NAME, {}):
		choice(LOCALE_NAME, locale).text = GameSettings.LOCALE_NAMES[locale]
	for level: int in _choices.get(QUALITY, {}):
		choice(QUALITY, level).text = tr(QUALITY_KEYS[level])
	for percent: int in _choices[HUD_SIZE]:
		choice(HUD_SIZE, percent).text = "%d %%" % percent
	for setting: String in [SOUND, MOVING, FULL_SCREEN]:
		if not _choices.has(setting):
			continue
		choice(setting, true).text = tr("MENU_SOUND_ON")
		choice(setting, false).text = tr("MENU_SOUND_OFF")
	if not _in_battle:
		_mark(LOCALE_NAME, GameSettings.normalize(TranslationServer.get_locale()))
		_mark(QUALITY, GraphicsQuality.player_choice)
		_mark(MOVING, GameSettings.load_moving_background(_path))
	_mark(FULL_SCREEN, GameSettings.load_full_screen(_path))
	_mark(HUD_SIZE, HudSize.percent)
	_mark(SOUND, not sound["muted"])
	_master_value.text = "%d %%" % roundi(sound["master"] * 100.0)
	_music_value.text = "%d %%" % roundi(sound["music"] * 100.0)
	_ambient_value.text = "%d %%" % roundi(sound["ambient"] * 100.0)
	_note.text = tr(BattlePause.SETTINGS_NOTE) if _in_battle else quality_note()


## What the chosen graphics level means; for Auto, the level the game picks on this card.
static func quality_note() -> String:
	var level := GraphicsQuality.player_choice
	if level != GameSettings.QUALITY_AUTO:
		return TranslationServer.translate(QUALITY_KEYS[level] + "_NOTE")
	var picked := GraphicsQuality.pick(OS.get_cmdline_user_args(), GraphicsQuality.detect_here())
	var level_name: String = TranslationServer.translate(
		"QUALITY_" + GraphicsQuality.level_name(picked)
	)
	return TranslationServer.translate("Auto picks %s on this card.") % level_name


func _add_choice(key: String, setting: String, values: Array, handler: Callable) -> void:
	var options := _add_row(key)
	var group := ButtonGroup.new()
	var made := {}
	for value: Variant in values:
		var button := HudButton.new("", HudButton.Kind.PLAIN, true)
		button.button_group = group
		button.pressed.connect(handler.bind(value))
		options.add_child(button)
		made[value] = button
	_choices[setting] = made


func _add_slider(key: String, slider: HudSlider, handler: Callable) -> HudLabel:
	var options := _add_row(key)
	slider.value_changed.connect(handler)
	options.add_child(slider)
	var value := HudLabel.new("", 12, Color.WHITE, true)
	options.add_child(value)
	return value


## A row: its name on the left; returns the box for its controls.
func _add_row(key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", roundi(LABEL_GAP))
	column.add_child(row)
	var label := HudLabel.new("", 12, HudColors.SOFT, false, LABEL_WIDTH)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	_labels[key] = label
	var options := HBoxContainer.new()
	options.mouse_filter = Control.MOUSE_FILTER_IGNORE
	options.add_theme_constant_override(&"separation", 5)
	row.add_child(options)
	return options


func _mark(setting: String, value: Variant) -> void:
	for other: Variant in _choices[setting]:
		choice(setting, other).set_pressed_no_signal(other == value)


func _on_language(locale: String) -> void:
	GameSettings.set_locale(locale, _path)
	language_changed.emit()


## The next battle draws with the new level; nothing in the menu depends on it.
func _on_quality(level: int) -> void:
	GraphicsQuality.player_choice = level
	GameSettings.save_quality(level, _path)
	refresh_texts()


func _on_hud_size(percent: int) -> void:
	HudSize.choose(percent)
	GameSettings.save_hud_size(percent, _path)
	refresh_texts()


func _on_full_screen(on: bool) -> void:
	GameSettings.save_full_screen(on, _path)
	GameWindow.apply(on)


func _on_moving(on: bool) -> void:
	GameSettings.save_moving_background(on, _path)
	moving_changed.emit(on)


func _on_sound(on: bool) -> void:
	sound["muted"] = not on
	_store_sound()


func _on_master(value: float) -> void:
	sound["master"] = value
	_store_sound()


func _on_music(value: float) -> void:
	sound["music"] = value
	_store_sound()


func _on_ambient(value: float) -> void:
	sound["ambient"] = value
	_store_sound()


func _store_sound() -> void:
	SoundMix.apply(sound)
	GameSettings.save_sound(sound, _path)
	refresh_texts()
