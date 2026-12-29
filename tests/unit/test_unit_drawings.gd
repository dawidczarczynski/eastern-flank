extends TestCase
## Every unit has its HUD v4 drawings (TASK-346b); make a missing one with tools/unit_drawings.sh.


func test_every_unit_has_both_drawings() -> void:
	var ids := UnitDrawings.unit_ids()
	assert_true(ids.size() >= 11, "units in data/units")
	for id in ids:
		for view: UnitDrawings.View in UnitDrawings.View.values():
			var path := UnitDrawings.DIR + UnitDrawings.file_name(id, view)
			assert_true(
				ResourceLoader.exists(path),
				"%s missing: run tools/unit_drawings.sh %s" % [path, id]
			)


func test_side_views_share_one_scale() -> void:
	# Lengths with the gun forward, in metres (docs/design/hud_v4/common.js).
	var lengths := {&"m1a2_sepv3": 9.97, &"rosomak": 7.89, &"k9_thunder": 12.12, &"t72b3": 10.1}
	for id: StringName in lengths:
		var length := UnitDrawings.metres(id).x
		assert_true(absf(length - lengths[id]) < 0.15, "%s is %.2f m long" % [id, length])


func test_unknown_unit_has_no_drawing() -> void:
	assert_true(UnitDrawings.texture(&"no_such_unit") == null)
	assert_eq(UnitDrawings.metres(&"no_such_unit"), Vector2.ZERO)


func test_only_russia_is_recoloured() -> void:
	assert_true(UnitDrawings.material(true) == null)
	assert_true(UnitDrawings.material(false).shader == UnitDrawings.RED_SHADER)
	var slot := HudRibbonSlot.for_unit("T-72B3", &"t72b3", false)
	assert_eq(slot.metres, UnitDrawings.metres(&"t72b3"))
	slot.free()


func test_infantry_is_enlarged_and_centred_in_its_slot() -> void:
	var infantry := HudRibbonSlot.for_unit("Infantry", &"pl_mech_infantry")
	var tank := HudRibbonSlot.for_unit("Abrams 1", &"m1a2_sepv3")
	assert_true(infantry.squad)
	assert_false(tank.squad)
	var expected := infantry.metres.y * HudRibbonSlot.SCALE * HudRibbonSlot.SQUAD_ENLARGED
	assert_true(is_equal_approx(infantry.drawing_size().y, expected))
	var picture := infantry.get_child(0) as TextureRect
	var middle := picture.position.x + picture.size.x * 0.5
	assert_true(absf(middle - infantry.custom_minimum_size.x * 0.5) <= 0.5)
	assert_eq((tank.get_child(0) as TextureRect).position.x, HudRibbonSlot.PAD)
	infantry.free()
	tank.free()
