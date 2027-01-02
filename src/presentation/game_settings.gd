class_name GameSettings
extends RefCounted
## User settings kept between runs in `user://settings.cfg` (language, sound, graphics). Only the
## presentation layer reads them; the simulation never sees a locale. Every function takes the
## file path so tests use a temp file.

const PATH := "user://settings.cfg"
const SECTION := "game"
const LOCALE_KEY := "locale"
## Available locales (assets/i18n/strings.csv columns) and the name each shows for itself.
const LOCALES: Array[String] = ["en", "pl"]
const LOCALE_NAMES := {"en": "English", "pl": "Polski"}
## Sound (TASK-123): master, ambient and music volume 0..1 and a mute switch.
const SOUND_SECTION := "sound"
const DEFAULT_MASTER := 0.8
const DEFAULT_AMBIENT := 1.0
const DEFAULT_MUSIC := 0.6
## Graphics quality (TASK-330): the levels the player can pick, in the order of the menu button,
## under the name they are stored by. LOW is for slow renderers only and is picked by detection.
const GRAPHICS_SECTION := "graphics"
const QUALITY_KEY := "quality"
const QUALITY_AUTO := -1
const QUALITIES := {
	"auto": QUALITY_AUTO,
	"performance": GraphicsQuality.Level.PERFORMANCE,
	"high": GraphicsQuality.Level.HIGH,
}
## Names stored by earlier versions: HIGH's picture was called ultra until TASK-344.
const OLD_QUALITIES := {"ultra": "high"}
## Size of the HUD v4 parts in percent (TASK-346a), one of HudSize.STEPS.
const HUD_SIZE_KEY := "hud_size"
const MOVING_BACKGROUND_KEY := "moving_background"
const FULL_SCREEN_KEY := "full_screen"
## The last choices of the Skirmish page (TASK-345d), SkirmishModel's keys.
const TEMPO_KEY := "tempo"
## How many times faster than in reality units may move in a battle (TASK-362).
const TEMPOS: Array[int] = [1, 4, 16]

const SKIRMISH_SECTION := "skirmish"


## The locale with a region stripped ("pl_PL" -> "pl"); "" when it is not one of LOCALES.
static func normalize(locale: String) -> String:
	var language := locale.split("_")[0].split("-")[0].to_lower()
	return language if language in LOCALES else ""


## The locale after `current` in LOCALES, wrapping around; an unknown one starts at the first.
static func next_locale(current: String) -> String:
	var index := LOCALES.find(normalize(current))
	return LOCALES[(index + 1) % LOCALES.size()]


## The stored locale; "" when there is no file, no entry or an unknown value.
static func load_locale(path: String = PATH) -> String:
	var config := ConfigFile.new()
	if config.load(path) != OK:
		return ""
	return normalize(str(config.get_value(SECTION, LOCALE_KEY, "")))


## Stores the locale, keeping other entries of the file. Returns false when writing failed or
## the locale is unknown.
static func save_locale(locale: String, path: String = PATH) -> bool:
	if normalize(locale) == "":
		return false
	var config := ConfigFile.new()
	config.load(path)  # a missing file just starts a new one
	config.set_value(SECTION, LOCALE_KEY, normalize(locale))
	return config.save(path) == OK


## Switches the game language and stores the choice. Returns the locale now active.
static func set_locale(locale: String, path: String = PATH) -> String:
	var normalized := normalize(locale)
	if normalized == "":
		return normalize(TranslationServer.get_locale())
	TranslationServer.set_locale(normalized)
	save_locale(normalized, path)
	return normalized


## Applies the stored locale (nothing when none is stored) and HUD size at start. Returns the
## active locale.
static func apply_saved(path: String = PATH) -> String:
	HudSize.choose(load_hud_size(path))
	var stored := load_locale(path)
	if stored != "":
		TranslationServer.set_locale(stored)
	return normalize(TranslationServer.get_locale())


## The stored sound settings {"master", "ambient", "music", "muted"}; defaults for what is missing.
static func load_sound(path: String = PATH) -> Dictionary:
	var config := ConfigFile.new()
	config.load(path)
	return {
		"master":
		clampf(float(config.get_value(SOUND_SECTION, "master", DEFAULT_MASTER)), 0.0, 1.0),
		"ambient":
		clampf(float(config.get_value(SOUND_SECTION, "ambient", DEFAULT_AMBIENT)), 0.0, 1.0),
		"music": clampf(float(config.get_value(SOUND_SECTION, "music", DEFAULT_MUSIC)), 0.0, 1.0),
		"muted": bool(config.get_value(SOUND_SECTION, "muted", false)),
	}


## Stores the sound settings (values clamped to 0..1), keeping other entries of the file.
static func save_sound(sound: Dictionary, path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(
		SOUND_SECTION, "master", clampf(float(sound.get("master", DEFAULT_MASTER)), 0.0, 1.0)
	)
	config.set_value(
		SOUND_SECTION, "ambient", clampf(float(sound.get("ambient", DEFAULT_AMBIENT)), 0.0, 1.0)
	)
	config.set_value(
		SOUND_SECTION, "music", clampf(float(sound.get("music", DEFAULT_MUSIC)), 0.0, 1.0)
	)
	config.set_value(SOUND_SECTION, "muted", bool(sound.get("muted", false)))
	return config.save(path) == OK


## The choice after `current` in QUALITIES, wrapping around; an unknown one starts at Auto.
static func next_quality(current: int) -> int:
	var levels := QUALITIES.values()
	return levels[(levels.find(current) + 1) % levels.size()]


## The stored graphics quality (GraphicsQuality.Level); QUALITY_AUTO when none or unknown.
static func load_quality(path: String = PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	var stored := str(config.get_value(GRAPHICS_SECTION, QUALITY_KEY, "auto"))
	return QUALITIES.get(OLD_QUALITIES.get(stored, stored), QUALITY_AUTO)


## Stores the graphics quality, keeping other entries of the file. False when it is not one of
## QUALITIES or writing failed.
static func save_quality(quality: int, path: String = PATH) -> bool:
	var stored: Variant = QUALITIES.find_key(quality)
	if stored == null:
		return false
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(GRAPHICS_SECTION, QUALITY_KEY, stored)
	return config.save(path) == OK


## The stored HUD size in percent; HudSize.DEFAULT when none or unknown.
static func load_hud_size(path: String = PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	var stored := int(str(config.get_value(GRAPHICS_SECTION, HUD_SIZE_KEY, HudSize.DEFAULT)))
	return stored if stored in HudSize.STEPS else HudSize.DEFAULT


## Stores the HUD size, keeping other entries of the file. False when it is not one of
## HudSize.STEPS or writing failed.
static func save_hud_size(percent: int, path: String = PATH) -> bool:
	if not percent in HudSize.STEPS:
		return false
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(GRAPHICS_SECTION, HUD_SIZE_KEY, percent)
	return config.save(path) == OK


## The tempo after `current`, the first one after the last.
static func next_tempo(current: int) -> int:
	return TEMPOS[(TEMPOS.find(current) + 1) % TEMPOS.size()]


## The stored tempo of movement in a battle; the first one when none or unknown.
static func load_tempo(path: String = PATH) -> int:
	var config := ConfigFile.new()
	config.load(path)
	var stored := int(str(config.get_value(SECTION, TEMPO_KEY, TEMPOS[0])))
	return stored if stored in TEMPOS else TEMPOS[0]


## Stores the tempo, keeping other entries of the file. False when it is not one of TEMPOS or
## writing failed.
static func save_tempo(tempo: int, path: String = PATH) -> bool:
	if not tempo in TEMPOS:
		return false
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(SECTION, TEMPO_KEY, tempo)
	return config.save(path) == OK


## Whether the map behind the main menu moves; on when nothing is stored.
static func load_moving_background(path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	var stored: Variant = config.get_value(GRAPHICS_SECTION, MOVING_BACKGROUND_KEY, true)
	return stored if stored is bool else true


## Stores the choice, keeping other entries of the file. False when writing failed.
static func save_moving_background(on: bool, path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(GRAPHICS_SECTION, MOVING_BACKGROUND_KEY, on)
	return config.save(path) == OK


## Whether the game fills the screen; on when nothing is stored.
static func load_full_screen(path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	var stored: Variant = config.get_value(GRAPHICS_SECTION, FULL_SCREEN_KEY, true)
	return stored if stored is bool else true


## Stores the choice, keeping other entries of the file. False when writing failed.
static func save_full_screen(on: bool, path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)
	config.set_value(GRAPHICS_SECTION, FULL_SCREEN_KEY, on)
	return config.save(path) == OK


## The stored Skirmish choices; {} when there is no file. SkirmishModel checks every value.
static func load_skirmish(path: String = PATH) -> Dictionary:
	var config := ConfigFile.new()
	var result := {}
	if config.load(path) != OK or not config.has_section(SKIRMISH_SECTION):
		return result
	for key in config.get_section_keys(SKIRMISH_SECTION):
		result[key] = config.get_value(SKIRMISH_SECTION, key)
	return result


static func save_skirmish(choices: Dictionary, path: String = PATH) -> bool:
	var config := ConfigFile.new()
	config.load(path)  # a missing file just starts a new one
	for key: String in choices:
		config.set_value(SKIRMISH_SECTION, key, choices[key])
	return config.save(path) == OK
