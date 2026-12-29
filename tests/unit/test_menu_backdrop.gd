extends TestCase
## MenuBackdrop, MenuMapData (TASK-346c) and ChamferBox.


func test_cover_fills_the_view_and_keeps_the_aspect() -> void:
	var frame := MenuBackdrop.cover(Vector2(1792, 1008), Vector2(1000, 1000))
	assert_true(frame.size.y >= 1000.0 and frame.size.x >= 1000.0)
	assert_true(absf(frame.size.x / frame.size.y - 1792.0 / 1008.0) < 0.01)
	assert_true(absf(frame.get_center().x - 500.0) < 0.01)  # centred
	var exact := MenuBackdrop.cover(Vector2(1600, 900), Vector2(800, 450))
	assert_eq(exact, Rect2(0, 0, 800, 450))


func test_the_pictures_are_in_the_project() -> void:
	assert_true(MenuMapData.shipped().picture != null)
	assert_true(ResourceLoader.exists(LoadingScreen.PICTURE_PATH))


## Suwałki on the picture is where the operation has its hex, also on another screen.
func test_a_place_keeps_its_spot_on_the_picture() -> void:
	var backdrop := MenuBackdrop.new()
	var definition := OperationDefinition.find(&"suwalki_gap")
	var place := MenuMapData.world(definition.nato_link_from)
	var town := backdrop.data.place_points[backdrop.data.place_names.find("Suwałki")]
	assert_true(place.distance_to(town) < 1.5, "%s, %s" % [place, town])
	for view: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1080)]:
		backdrop.size = view
		var frame := backdrop.map_frame(view)
		var share := (backdrop.map_point(place) - frame.position) / frame.size
		var expected := backdrop.data.pixel(place) / backdrop.data.picture.get_size()
		assert_true(share.distance_to(expected) < 0.001)
	backdrop.free()


func test_map_data_is_complete() -> void:
	var data := MenuMapData.shipped()
	assert_eq(data.place_names.size(), data.place_points.size())
	assert_eq(data.country_names.size(), data.country_points.size())
	assert_eq(data.nato_route_names.size(), 2)
	assert_eq(data.russia_route_names.size(), 2)
	var picture := Rect2(Vector2.ZERO, data.picture.get_size())
	for route: PackedVector2Array in [data.nato_route, data.russia_route]:
		for place in route:
			assert_true(picture.has_point(data.pixel(place)))


func test_a_symbol_cut_by_an_edge_or_the_ribbon_does_not_fit() -> void:
	var view := Vector2(1280, 720)
	var ribbon := HudSize.px(HudRibbon.HEIGHT)
	assert_true(MenuMapOverlay.fits(Rect2(600, 100, 60, 40), view))
	assert_false(MenuMapOverlay.fits(Rect2(600, -5, 60, 40), view))
	assert_false(MenuMapOverlay.fits(Rect2(600, 720 - ribbon - 20, 60, 40), view))


func test_a_smooth_line_keeps_its_points() -> void:
	var points := PackedVector2Array([Vector2(0, 0), Vector2(10, 5), Vector2(20, 0)])
	var line := MenuMapOverlay.smooth(points)
	for point in points:
		assert_true(line.has(point))


func test_chamfer_outline_cuts_the_top_right_and_bottom_left() -> void:
	var points := ChamferBox.outline(Vector2(100, 50), 12.0)
	assert_eq(points.size(), 6)
	assert_eq(points[0], Vector2(0, 0))  # top-left stays square
	assert_eq(points[2], Vector2(100, 12))
	assert_eq(points[4], Vector2(12, 50))


func test_plate_is_a_button_with_chamfered_styles() -> void:
	var plate := MenuStyle.plate("Start")
	assert_eq(plate.text, "START")
	assert_true(plate.get_theme_stylebox(&"hover") is ChamferBox)
	assert_true((plate.get_theme_stylebox(&"hover") as ChamferBox).accent.a > 0.0)
	plate.free()
