extends TestCase
## OrderIcons (TASK-082): the icons.svg order icons rasterise at runtime; the ring draws them and
## splits translated labels on "|"; the detail card fills bullet sentences.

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
			var drawn := OrderIcons.has_icon(icon) or RadialRing.ICON_LINES.has(icon)
			assert_true(drawn, "icon %s" % icon)


func test_ring_label_lines_split_on_the_bar() -> void:
	var ring := RadialRing.new()
	assert_eq(ring.label_lines(["ORDER_LABEL_BLIND_FIRE"]).size(), 2)
	assert_eq(ring.label_lines(["ATTACK"]), PackedStringArray(["ATTACK"]))
	ring.free()


func test_card_bullets_fill_their_arguments_and_keep_case() -> void:
	var card := RingDetailCard.new()
	assert_eq(
		card.effect_text({"label": "Range %s–%s", "args": ["250 m", "500 m"], "value": ""}),
		"Range 250 m–500 m"
	)
	assert_eq(card.effect_text({"label": "STRENGTH", "value": "8/10"}), "STRENGTH")
	card.free()


## Review fix: only the orders menu keeps its footer in mixed case; the target ring and the staff
## map order ring stay upper case (their Polish reasons are mixed-case translations).
func test_card_footer_case_follows_the_detail() -> void:
	var card := RingDetailCard.new()
	var detail := {"footer_label": "UNAVAILABLE", "footer_value": "Fire first.", "disabled": true}
	card.show_detail(detail, Color.WHITE)
	assert_eq(card.footer_text(), "FIRE FIRST.")
	detail["footer_mixed_case"] = true
	card.show_detail(detail, Color.WHITE)
	assert_eq(card.footer_text(), "Fire first.")
	card.free()


func test_card_description_fills_its_arguments() -> void:
	var card := RingDetailCard.new()
	card.show_detail(
		{"description": "Lay smoke on a point up to %s away.", "description_args": ["500 m"]},
		Color.WHITE
	)
	assert_eq(card.description_text(), "Lay smoke on a point up to 500 m away.")
	card.free()
