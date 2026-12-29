class_name MenuMapCamera
extends RefCounted
## The tilted view of the main menu's moving map (docs/design/hud_v4/main_menu.html): where a pixel
## of the map picture stands on the screen at a moment. The camera sways to and fro on sines, so it
## never leaves the middle of the picture. assets/shaders/menu_map.gdshader does the reverse.

## Screen the lengths below are designed for; a larger one shows the same part, larger.
const DESIGN := Vector2(1440, 877)
const ZOOM := 1.02
const EYE := 1100.0  # distance of the eye from the screen
const TILT := deg_to_rad(50.0)
const SHIFT := 0.13  # the map stands this share of the width right of the middle
## Middle of the view in picture pixels, how far it sways and how fast (radians per second).
const CENTRE := Vector2(960, 930)
const SWAY := Vector2(90, 80)
const SWAY_SPEED := Vector2(0.09, 0.07)
const TURN := deg_to_rad(-4.0)
const TURN_SWAY := deg_to_rad(3.5)
const TURN_SPEED := 0.05

var middle: Vector2  # of the screen
var shift: float
var zoom: float
var target: Vector2
var turn: float


func _init(view: Vector2, seconds: float) -> void:
	middle = view * 0.5
	shift = view.x * SHIFT
	zoom = maxf(view.x / DESIGN.x, view.y / DESIGN.y) * ZOOM
	target = (CENTRE + SWAY * Vector2(sin(seconds * SWAY_SPEED.x), cos(seconds * SWAY_SPEED.y)))
	turn = TURN + TURN_SWAY * sin(seconds * TURN_SPEED)


## The screen place of a picture pixel, `height` picture pixels above the map.
func project(pixel: Vector2, height := 0.0) -> Vector2:
	var flat := (pixel - target).rotated(turn)
	var place := Vector2(shift + zoom * flat.x, zoom * (flat.y * cos(TILT) - height * sin(TILT)))
	return middle + place * _nearness(flat.y, height)


## Screen pixels per picture pixel at that place, across the view.
func scale_at(pixel: Vector2) -> float:
	return zoom * _nearness((pixel - target).rotated(turn).y, 0.0)


func _nearness(down: float, height: float) -> float:
	return EYE / (EYE - down * sin(TILT) - height * cos(TILT))
