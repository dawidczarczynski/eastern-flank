extends TestCase
## HudTheme (what plain Godot controls such as tooltips look like) and FactionLook.

const Fixtures := preload("res://tests/fixtures.gd")


func _assert_color(actual: Color, expected: Color) -> void:
	assert_true(actual.is_equal_approx(expected), "expected %s, got %s" % [expected, actual])


func test_theme_uses_the_hud_font() -> void:
	assert_eq(HudTheme.build().default_font, HudFonts.regular())


func test_faction_helpers_fall_back_to_neutral() -> void:
	var state := Fixtures.battle(Fixtures.plains_grid(1), 2, 1)
	assert_eq(FactionLook.color(state, 1), state.faction_of(1).color)
	assert_eq(FactionLook.color(state, 5), FactionLook.NEUTRAL)
	assert_eq(FactionLook.name_of(state, 5), "Player 6")
	assert_eq(FactionLook.color_of(null), FactionLook.NEUTRAL)


func test_faction_data_matches_the_design_samples() -> void:
	_assert_color(FactionRegistry.get_faction(&"poland").color, Color.html("#5b93d6"))
	_assert_color(FactionRegistry.get_faction(&"poland").ink_color, Color.html("#0f1a26"))
	_assert_color(FactionRegistry.get_faction(&"russia").color, Color.html("#d76a52"))
	_assert_color(FactionRegistry.get_faction(&"russia").ink_color, Color.html("#2a110b"))
