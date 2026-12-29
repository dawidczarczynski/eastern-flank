class_name HudFonts
extends RefCounted
## The HUD v4 font (ADR 0057): B612 regular and bold, extended with the Polish and Lithuanian
## letters and the HUD symbols by tools/build_hud_font.py. Cyrillic place names come from the
## fallback font, Fira Sans. Sizes are given at 100 % and pass through HudSize.

const DIR := "res://assets/fonts/b612/"
const FALLBACK_DIR := "res://assets/fonts/fira_sans/"

static var _fonts: Dictionary = {}  # style name -> FontFile


static func regular() -> Font:
	return _font("Regular")


static func bold() -> Font:
	return _font("Bold")


static func _font(style: String) -> Font:
	if not _fonts.has(style):
		var font := load(DIR + "B612-%s.ttf" % style) as FontFile
		var fallback := load(FALLBACK_DIR + "FiraSans-%s.ttf" % style) as FontFile
		if font == null or fallback == null:
			push_error("HudFonts: missing font %s" % style)
			return font
		font.fallbacks = [fallback]
		_fonts[style] = font
	return _fonts[style]
