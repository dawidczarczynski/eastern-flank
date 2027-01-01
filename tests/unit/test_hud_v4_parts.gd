extends TestCase
## HUD v4 foundation (TASK-346a, ADR 0057): colours, font, HUD size and the shared parts.

const README := "res://docs/design/hud_v4/README.md"
const THEATRE := "res://data/maps/suwalki_theatre.tres"
const TEMP := "user://test_hud_v4_settings.cfg"


func before_each() -> void:
	HudSize.choose(100)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))


func after_all() -> void:
	HudSize.choose(HudSize.DEFAULT)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP))


## The README line that starts with `- **<name>**`.
func _readme_line(name: String) -> String:
	for line in FileAccess.get_file_as_string(README).split("\n"):
		if line.begins_with("- **%s**" % name):
			return line
	return ""


## Every colour written in `line`, in order: `#rrggbb` and `rgba(r,g,b,a)`.
func _colors(line: String) -> Array[Color]:
	var result: Array[Color] = []
	var regex := RegEx.create_from_string("#[0-9a-fA-F]{6}|rgba\\(([\\d.,]+)\\)")
	for found in regex.search_all(line):
		if found.get_string().begins_with("#"):
			result.append(Color(found.get_string()))
			continue
		var parts := found.get_string(1).split(",")
		result.append(
			Color(
				parts[0].to_float() / 255.0,
				parts[1].to_float() / 255.0,
				parts[2].to_float() / 255.0,
				parts[3].to_float()
			)
		)
	return result


func _assert_colors(line_name: String, expected: Array[Color]) -> void:
	var found := _colors(_readme_line(line_name))
	assert_eq(found.size(), expected.size(), "colours in the README line " + line_name)
	for i in mini(found.size(), expected.size()):
		assert_true(
			found[i].is_equal_approx(expected[i]),
			"%s, colour %d: README %s, HudColors %s" % [line_name, i, found[i], expected[i]]
		)


func test_colours_match_the_readme() -> void:
	_assert_colors(
		"Colours",
		[
			HudColors.ICE,
			HudColors.NATO,
			HudColors.BLUE,
			HudColors.SOFT,
			HudColors.LINE,
			HudColors.RUSSIA,
			HudColors.WARN,
			HudColors.WARN_TEXT,
			HudColors.INK
		]
	)
	_assert_colors("Splash screen", [HudColors.BACKGROUND])
	_assert_colors("Font", [HudColors.TEXT_OUTLINE])
	_assert_colors(
		"Controls",
		[HudColors.CALL_TOP, HudColors.CALL_BOTTOM, HudColors.CALL_LINE, HudColors.CHOSEN]
	)
	_assert_colors("Ribbon", [HudColors.RIBBON_TOP, HudColors.RIBBON_BOTTOM])
	_assert_colors("Battle, move", [HudColors.REACH])


func _has_glyph(font: Font, ch: String) -> bool:
	if font.has_char(ch.unicode_at(0)):
		return true
	for fallback in font.fallbacks:
		if _has_glyph(fallback, ch):
			return true
	return false


func _missing(font: Font, text: String) -> String:
	var missing := {}
	for ch in text:
		if ch.unicode_at(0) > 32 and not _has_glyph(font, ch):
			missing[ch] = true
	return "".join(missing.keys())


func test_font_covers_the_strings_the_place_names_and_the_symbols() -> void:
	var strings := FileAccess.get_file_as_string("res://assets/i18n/strings.csv")
	# Read as text: loading the theatre map takes a minute.
	var names := ""
	for line in FileAccess.get_file_as_string(THEATRE).split("\n"):
		if line.begins_with("place_names = ") or line.begins_with("reach_names = "):
			names += line
	assert_true(names.length() > 1000, "the theatre map has names")
	var symbols := "■▪▲▴◂▸◆✕●‹›–°·…"
	for font: Font in [HudFonts.regular(), HudFonts.bold()]:
		assert_eq(_missing(font, strings + names + symbols), "", font.get_font_name())


func test_polish_and_lithuanian_letters_are_b612s_own() -> void:
	for font: Font in [HudFonts.regular(), HudFonts.bold()]:
		for ch in "ąćęłńóśźżĄĆĘŁŃÓŚŹŻčėįšųūžČĖĮŠŲŪŽ":
			assert_true((font as FontFile).get_glyph_index(12, ch.unicode_at(0), 0) > 0, ch)
	assert_true(FileAccess.file_exists(HudFonts.DIR + "OFL.txt"))
	assert_true(FileAccess.file_exists(HudFonts.FALLBACK_DIR + "OFL.txt"))


func test_hud_size_is_stored_with_the_other_settings() -> void:
	assert_eq(GameSettings.load_hud_size(TEMP), 100)
	assert_true(GameSettings.save_locale("pl", TEMP))
	assert_true(GameSettings.save_hud_size(150, TEMP))
	assert_eq(GameSettings.load_hud_size(TEMP), 150)
	assert_eq(GameSettings.load_locale(TEMP), "pl", "other entries stay")
	assert_false(GameSettings.save_hud_size(110, TEMP))
	assert_eq(GameSettings.load_hud_size(TEMP), 150)
	var locale := TranslationServer.get_locale()
	GameSettings.apply_saved(TEMP)
	TranslationServer.set_locale(locale)
	assert_eq(HudSize.percent, 150, "applied at the start")


func test_hud_size_scales_the_parts_only() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var parts: Array[Control] = [
		HudButton.new("End turn", HudButton.Kind.MAIN),
		HudValueBar.new(0.5),
		HudUnitSymbol.new(),
		HudRibbonSlot.new("Abrams 1"),
		HudTimeLine.new(),
	]
	var root_scale := tree.root.content_scale_factor
	var heights: Array[float] = []
	for part in parts:
		heights.append(part.custom_minimum_size.y)
	assert_eq(heights, [40.0, 4.0, 45.0, 88.0, 64.0] as Array[float])
	assert_true(HudSize.choose(150))
	for i in parts.size():
		assert_true(
			is_equal_approx(parts[i].custom_minimum_size.y, heights[i] * 1.5), str(parts[i])
		)
	assert_eq(parts[0].get_theme_font_size(&"font_size"), 23)
	assert_eq(tree.root.content_scale_factor, root_scale, "the 3D picture is not scaled")
	assert_false(HudSize.choose(110))
	for part in parts:
		part.free()


func test_button_states_differ() -> void:
	var button := HudButton.new("Defend", HudButton.Kind.PLAIN, true)
	var chosen := button.get_theme_stylebox(&"pressed") as StyleBoxFlat
	assert_eq(chosen.bg_color, HudColors.CHOSEN)
	assert_false((button.get_theme_stylebox(&"normal") as StyleBoxFlat).draw_center)
	var dim := button.get_theme_color(&"font_disabled_color").a
	assert_true(is_equal_approx(dim, HudButton.DISABLED_ALPHA))
	assert_eq((button.get_theme_stylebox(&"focus") as StyleBoxFlat).border_color, HudColors.ICE)
	button.free()
	var main := HudButton.new("End turn", HudButton.Kind.MAIN)
	assert_eq((main.get_theme_stylebox(&"normal") as HudCallBox).top, HudColors.CALL_TOP)
	assert_eq(main.get_theme_color(&"font_color"), Color.WHITE)
	main.free()


func test_the_call_to_action_stands_out_from_the_buttons_beside_it() -> void:
	var main := HudButton.new("End turn", HudButton.Kind.MAIN)
	var plain := HudButton.new("Cancel")
	assert_true(main.custom_minimum_size.y >= plain.custom_minimum_size.y * 1.5)
	var glow := (main.get_theme_stylebox(&"normal") as HudCallBox).glow
	assert_true(glow > 0.0)
	assert_true((main.get_theme_stylebox(&"hover") as HudCallBox).glow > glow)
	assert_eq((main.get_theme_stylebox(&"disabled") as HudCallBox).glow, 0.0)
	assert_eq((plain.get_theme_stylebox(&"normal") as StyleBoxFlat).shadow_size, 0)
	main.large = true
	assert_eq(main.custom_minimum_size.y, HudButton.LARGE_HEIGHT)
	main.kind = HudButton.Kind.ALERT
	main.large = false
	assert_true(main.get_theme_stylebox(&"normal") is StyleBoxFlat, "red again, no arrows")
	main.free()
	plain.free()


func test_own_unit_is_a_rectangle_and_enemy_a_diamond_whatever_the_side() -> void:
	assert_eq(HudUnitSymbol.frame(true)[0], Vector2(-12, -8))
	assert_eq(HudUnitSymbol.frame(false)[0], Vector2(0, -14))
	assert_eq(HudColors.side(true), HudColors.NATO)
	assert_eq(HudColors.side(false), HudColors.RUSSIA)
	var symbol := HudUnitSymbol.new()
	assert_eq(symbol.foot(), Vector2(14, 43))
	symbol.free()


func test_drawings_keep_their_proportions_and_the_chosen_one_grows() -> void:
	var abrams := HudRibbonSlot.new("Abrams", null, Vector2(10, 2.5))
	var rosomak := HudRibbonSlot.new("Rosomak", null, Vector2(8, 3))
	assert_true(is_equal_approx(abrams.drawing_size().x / rosomak.drawing_size().x, 10.0 / 8.0))
	var before := abrams.drawing_size()
	abrams.button_pressed = true
	assert_true(abrams.drawing_size().x > before.x)
	rosomak.metres = Vector2(9, 7)
	assert_true(
		is_equal_approx(
			rosomak.drawing_size().y, minf(7 * HudRibbonSlot.SCALE, HudRibbonSlot.MAX_HEIGHT)
		)
	)
	abrams.free()
	rosomak.free()


func test_ribbon_shows_the_details_of_the_chosen_slot_only() -> void:
	var ribbon := HudRibbon.new(false)
	var chosen: Array[HudRibbonSlot] = []
	ribbon.slot_chosen.connect(func(slot: HudRibbonSlot) -> void: chosen.append(slot))
	for unit_name: String in ["a", "b"]:
		ribbon.add_slot(HudRibbonSlot.new(unit_name), Control.new())
	var slots := ribbon.slots()
	assert_false(ribbon.details_of(slots[0]).visible)
	slots[0].button_pressed = true
	slots[1].button_pressed = true
	assert_eq(chosen, [slots[0], slots[1]] as Array[HudRibbonSlot])
	assert_eq(ribbon.chosen_slot(), slots[1])
	assert_false(ribbon.details_of(slots[0]).visible)
	assert_true(ribbon.details_of(slots[1]).visible)
	assert_eq(-ribbon.offset_top, HudRibbon.HEIGHT)
	ribbon.free()


func test_time_line_steps_fill_the_line() -> void:
	var line := HudTimeLine.new()
	line.steps = 12
	assert_true(line.step_x(1.0) > HudTimeLine.LINE_X)
	assert_true(
		is_equal_approx(line.step_x(6.5), HudTimeLine.LINE_X + HudTimeLine.LINE_WIDTH * 0.5)
	)
	line.free()


func test_devtools_page_stores_the_chosen_size() -> void:
	var page := HudPartsPage.new()
	page.settings_path = TEMP
	page._ready()
	assert_eq(page.ribbon.slots().size(), HudPartsPage.UNITS.size())
	page.size_buttons[2].pressed.emit()
	assert_eq(HudSize.percent, 150)
	assert_eq(GameSettings.load_hud_size(TEMP), 150)
	assert_true(page.size_buttons[2].button_pressed)
	page.free()


func test_time_line_events_make_room_for_the_goals_and_each_other() -> void:
	var line := HudTimeLine.new()
	line.steps = 12
	line.events = [
		{"at": 2.0, "text": "Smoke clears"},
		{"at": 11.0, "text": "Smoke clears"},
		{"at": 12.0, "text": "Last turn"},
	]
	assert_eq(line.event_rows(), [0, 0, 1] as Array[int])
	line.goals = [HudTimeLine.Goal.NONE]
	assert_eq(line.event_rows(), [1, 0, 1] as Array[int])
	line.free()


func test_a_full_screen_window_has_its_call_centred_above_the_other_buttons() -> void:
	var screen := BattleResultScreen.new()
	var call := screen.fight_again
	var others := screen.main_menu.get_parent() as HBoxContainer
	assert_true(call.large)
	assert_eq(call.size_flags_horizontal, Control.SIZE_SHRINK_CENTER)
	assert_eq(call.get_parent(), others.get_parent(), "a row of its own")
	assert_true(call.get_index() < others.get_index(), "the other buttons under it")
	assert_eq(others.alignment, BoxContainer.ALIGNMENT_CENTER)
	assert_eq(screen.change_setup.get_parent(), others)
	screen.free()
