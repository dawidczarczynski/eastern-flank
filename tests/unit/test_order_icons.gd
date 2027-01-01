extends TestCase
## OrderIcons (TASK-082): the icons.svg order icons rasterise at runtime; the order arc draws them.

const ICONS: Array[StringName] = [
	&"move", &"blind", &"smoke", &"ambush", &"scoot", &"supply", &"dig", &"camo"
]


func test_every_order_icon_rasterises_with_visible_strokes() -> void:
	for id in ICONS:
		var image := OrderIcons.image(id)
		assert_true(image != null, "%s rasterised" % id)
		if image == null:
			continue
		assert_eq(image.get_size(), Vector2i(48, 48))
		var used := image.get_used_rect()
		assert_true(used.size.x > 10 and used.size.y > 10, "%s has strokes: %s" % [id, used])


func test_unknown_icon_is_null() -> void:
	assert_false(OrderIcons.has_icon(&"attack"))
	assert_true(OrderIcons.image(&"attack") == null)


func test_every_menu_icon_exists() -> void:
	for texts: Dictionary in BattleOrdersModel.TEXTS.values():
		if texts.has("icon"):
			var icon: StringName = texts["icon"]
			var drawn := OrderIcons.has_icon(icon) or HudOrderArc.ICON_LINES.has(icon)
			assert_true(drawn, "icon %s" % icon)
