extends TestCase
## The crop palette against the regional reference photos (TASK-250a): every CropCatalog plant and
## furrow colour lies in the hue / saturation range measured from the photos of its kind
## (docs/design/reference/measured.json, written by tools/reference_colours.sh), no crop is lime
## green and the plough is grey-brown, not red-brown.
##
## Value (brightness) is not checked against the photos: a photo's brightness is the exposure and
## the light of that day, the catalog holds albedo that the scene's sun lights.

const ReferenceColours := preload("res://tools/reference_colours.gd")
const MEASURED := "res://docs/design/reference/measured.json"
## Widening of the measured ranges: a hue step of 0.02 (~7 degrees) and a saturation step of 0.08
## are below what reads as another colour in the game; the photos are 1–5 per kind.
const HUE_TOLERANCE := 0.02
const SATURATION_TOLERANCE := 0.08
## Saturation cap of every crop colour (plant, furrow, harvest tone): the highest median
## saturation of the measured non-flowering kinds (meadow / green cereal / maize p50 0.46-0.63)
## plus the tolerance. Flowering rapeseed measured p50 0.97 and is the one exception.
const SATURATION_CAP := 0.7
const FLOWERING := [&"rape"]
## "Lime green": hue 0.22-0.30 (yellow-green to green) at a saturation above 0.6 – what the old
## green cereal (h 0.255, s 0.72) looked like; no measured crop region is there.
const LIME_HUE := Vector2(0.22, 0.30)
const LIME_SATURATION := 0.6
## Red-brown plough: a hue under 0.06 (the old plough h 0.024); the photos measure 0.071-0.098.
const PLOUGH_MIN_HUE := 0.06

var _ranges: Dictionary
var _kinds: Array[CropKind]


func before_each() -> void:
	var measured: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MEASURED))
	_ranges = measured["kinds"]
	_kinds = CropCatalog.load_default().kinds


func test_every_catalog_kind_has_measured_reference_photos() -> void:
	for kind in _kinds:
		assert_true(_ranges.has(str(kind.kind_name)), "%s has reference regions" % kind.kind_name)


func test_plant_and_furrow_colours_lie_in_the_measured_hue_and_saturation_range() -> void:
	for kind in _kinds:
		var range: Dictionary = _ranges.get(str(kind.kind_name), {})
		if range.is_empty():
			continue
		for part in ["colour", "furrow"]:
			var c: Color = kind.get(part)
			var label := "%s %s (h %.3f s %.2f)" % [kind.kind_name, part, c.h, c.s]
			assert_true(
				ReferenceColours.hue_in_range(
					c.h,
					float(range["h_min"]) - HUE_TOLERANCE,
					float(range["h_max"]) + HUE_TOLERANCE
				),
				"%s: hue outside %.3f-%.3f" % [label, range["h_min"], range["h_max"]]
			)
			assert_true(
				c.s >= float(range["s_min"]) - SATURATION_TOLERANCE,
				"%s: saturation under %.2f" % [label, range["s_min"]]
			)
			assert_true(
				c.s <= float(range["s_max"]) + SATURATION_TOLERANCE,
				"%s: saturation over %.2f" % [label, range["s_max"]]
			)


func test_no_crop_colour_is_more_saturated_than_the_cap() -> void:
	for kind in _kinds:
		if kind.kind_name in FLOWERING:
			continue
		for part in ["colour", "furrow", "harvest_tone"]:
			var c: Color = kind.get(part)
			assert_true(
				c.s <= SATURATION_CAP,
				"%s %s saturation %.2f over %.2f" % [kind.kind_name, part, c.s, SATURATION_CAP]
			)


func test_no_crop_colour_is_lime_green() -> void:
	for kind in _kinds:
		for part in ["colour", "furrow", "harvest_tone"]:
			var c: Color = kind.get(part)
			var lime := c.h >= LIME_HUE.x and c.h <= LIME_HUE.y and c.s > LIME_SATURATION
			assert_false(lime, "%s %s h %.3f s %.2f" % [kind.kind_name, part, c.h, c.s])


func test_the_plough_is_grey_brown_not_red_brown() -> void:
	for kind in _kinds:
		if kind.kind_name != &"ploughed":
			continue
		for part in ["colour", "furrow", "harvest_tone"]:
			var c: Color = kind.get(part)
			assert_true(c.h >= PLOUGH_MIN_HUE, "plough %s hue %.3f" % [part, c.h])
			assert_true(c.s <= 0.5, "plough %s saturation %.2f" % [part, c.s])
