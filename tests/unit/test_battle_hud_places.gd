extends TestCase
## BattleHudPlaces (TASK-346e): the arc, the card and the words of an order never cover the unit or
## the target, never leave the free part of the screen and never overlap, at every HUD size.

const SCREEN := Rect2(14, 64, 1252, 540)
const SIZES: Array[float] = [1.0, 1.25, 1.5]


func test_a_box_stands_on_the_first_free_side() -> void:
	var at := Vector2(600, 300)
	var half := Vector2(20, 20)
	var room := Vector2(100, 30)
	var none: Array[Rect2] = []
	var box := BattleHudPlaces.place_box(at, half, room, BattleHudPlaces.BESIDE, SCREEN, none)
	assert_eq(box, Rect2(Vector2(620, 285), room))
	var other := BattleHudPlaces.place_box(
		at, half, room, BattleHudPlaces.BESIDE, SCREEN, [box] as Array[Rect2]
	)
	assert_true(other.end.x <= at.x - half.x + 0.01, "the other side: %s" % other)


func test_rounding_does_not_push_a_box_off_its_first_side() -> void:
	var none: Array[Rect2] = []
	for i in 200:
		var at := Vector2(300.123 + i * 1.37, 200.77 + i * 0.91)
		var box := BattleHudPlaces.place_box(
			at, Vector2(21, 18), Vector2(225.3, 42), BattleHudPlaces.BESIDE, SCREEN, none
		)
		assert_true(box.position.x > at.x, "right of %s" % at)


func test_boxes_round_many_places_never_overlap() -> void:
	for k in SIZES:
		var half := BattleOrderMarks.AROUND_UNIT * k
		var room := Vector2(70, 14) * k
		var taken: Array[Rect2] = []
		var placed := 0
		for i in 40:
			var at := SCREEN.position + Vector2(fmod(i * 337.0, 1252.0), fmod(i * 191.0, 540.0))
			var box := BattleHudPlaces.place_box(
				at, half, room, BattleHudPlaces.BESIDE, SCREEN, taken
			)
			if not box.has_area():
				continue
			placed += 1
			assert_true(SCREEN.grow(0.01).encloses(box), "on the screen: %s" % box)
			assert_false(box.grow(-0.5).intersects(Rect2(at - half, half * 2.0)), "off its unit")
			for other in taken:
				assert_false(box.grow(-0.5).intersects(other), "%s over %s" % [box, other])
			taken.append(box)
		assert_true(placed > 25, "%d placed at %f" % [placed, k])


func test_only_what_must_be_said_covers_something() -> void:
	var at := Vector2(200, 200)
	var full: Array[Rect2] = [SCREEN]
	var sides := BattleHudPlaces.BESIDE
	var half := Vector2(10, 10)
	var room := Vector2(80, 20)
	assert_false(BattleHudPlaces.place_box(at, half, room, sides, SCREEN, full).has_area())
	var must := BattleHudPlaces.place_box(at, half, room, sides, SCREEN, full, true)
	assert_eq(must.size, room)
	assert_true(SCREEN.encloses(must))


func _arc_box(k: float) -> Rect2:
	return Rect2(Vector2(-230, -95) * k, Vector2(200, 190) * k)


func _placed(unit: Vector2, box: Rect2, at: Dictionary) -> Rect2:
	var x := box.position.x if at["left"] else -box.end.x
	return Rect2(unit + Vector2(x, box.position.y + at["shift"]), box.size)


func test_the_arc_stays_beside_its_unit_on_the_screen_and_off_the_panels() -> void:
	var panels: Array[Rect2] = [Rect2(1000, 430, 266, 174), Rect2(14, 64, 320, 30)]
	var none: Array[Rect2] = []
	for k in SIZES:
		var box := _arc_box(k)
		var found := 0
		for i in 60:
			var unit := SCREEN.position + Vector2(fmod(i * 211.0, 1252.0), fmod(i * 97.0, 540.0))
			var at := BattleHudPlaces.place_arc(unit, box, SCREEN, panels, none)
			if at.is_empty():
				continue
			found += 1
			var rect := _placed(unit, box, at)
			assert_true(SCREEN.grow(0.01).encloses(rect), "%s on the screen" % rect)
			assert_false(rect.has_point(unit), "off the unit")
			for panel in panels:
				assert_false(rect.grow(-0.01).intersects(panel), "off the panels")
		assert_true(found > 40, "%d places at %f" % [found, k])


func test_the_arc_is_left_of_the_unit_unless_there_is_no_room() -> void:
	var none: Array[Rect2] = []
	var box := _arc_box(1.0)
	var middle := BattleHudPlaces.place_arc(Vector2(600, 330), box, SCREEN, none, none)
	assert_eq(middle, {"left": true, "shift": 0.0})
	assert_false(BattleHudPlaces.place_arc(Vector2(80, 330), box, SCREEN, none, none)["left"])
	assert_eq(BattleHudPlaces.place_arc(Vector2(-50, 330), box, SCREEN, none, none), {})


func test_the_arc_rather_leaves_the_tags_of_other_units_free() -> void:
	var none: Array[Rect2] = []
	var tags: Array[Rect2] = [Rect2(430, 250, 60, 30)]
	var at := BattleHudPlaces.place_arc(Vector2(600, 330), _arc_box(1.0), SCREEN, none, tags)
	assert_false(_placed(Vector2(600, 330), _arc_box(1.0), at).intersects(tags[0]))
	assert_false(at["left"], "a short way to the other side beats a cover")


func test_a_ring_label_takes_the_first_free_bearing() -> void:
	var points := PackedVector2Array([Vector2(0, 0), Vector2(300, 200), Vector2(500, 200)])
	var room := Vector2(40, 16)
	var none: Array[Rect2] = []
	var first := GroundRangeLabels.place(points, room, SCREEN, none)
	assert_eq(first.get_center(), points[1], "the first one on the screen")
	var next := GroundRangeLabels.place(points, room, SCREEN, [first] as Array[Rect2])
	assert_eq(next.get_center(), points[2])
	assert_false(GroundRangeLabels.place(points, room, SCREEN, [SCREEN] as Array[Rect2]).has_area())
