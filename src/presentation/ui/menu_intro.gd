class_name MenuIntro
extends Control
## The start of the game (TASK-346i): the logo stands where the splash screen showed it and moves to
## its place in the menu while the map fades in. Any key or click ends it. It plays once per run.

signal finished

const TIME := 2.6
const WAIT := 0.5  # the logo rests first
const LONGEST_STEP := 0.05  # s; the first frames after loading may be slow
## The splash picture (assets/branding/splash.png) and the logo on it.
const SPLASH := Vector2(1920, 1080)
const SPLASH_LOGO := Rect2(510, 407, 900, 266)
const LOGO := preload("res://assets/branding/logo_hud.png")

static var played := false

var _cover := ColorRect.new()
var _logo := TextureRect.new()
var _menu: Control
var _target: Control
var _seconds := 0.0


## `menu` fades in at the end; `target` is the logo in it, where the moving one arrives.
func _init(menu: Control, target: Control) -> void:
	played = true
	_menu = menu
	_target = target
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.color = HudColors.BACKGROUND
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cover)
	_logo.texture = LOGO
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	_menu.modulate.a = 0.0
	_target.self_modulate.a = 0.0  # the moving logo stands for it until it arrives


func _process(delta: float) -> void:
	show_moment(_seconds + minf(delta, LONGEST_STEP))


func _input(event: InputEvent) -> void:
	var key := event is InputEventKey or event is InputEventMouseButton
	if (key or event is InputEventJoypadButton) and event.is_pressed():
		get_viewport().set_input_as_handled()
		finish()


func show_moment(at: float) -> void:
	_seconds = at
	var share := clampf((at - WAIT) / (TIME - WAIT), 0.0, 1.0)
	_cover.color.a = 1.0 - clampf(share * 1.6, 0.0, 1.0)
	_menu.modulate.a = clampf(share * 4.0 - 3.0, 0.0, 1.0)
	var place := logo_place(share, size, _target.get_global_rect())
	_logo.position = place.position
	_logo.size = place.size
	if share >= 1.0:
		finish()


## Ends the start at once: the menu stands complete.
func finish() -> void:
	if is_queued_for_deletion():
		return
	_menu.modulate.a = 1.0
	_target.self_modulate.a = 1.0
	hide()
	set_process(false)
	set_process_input(false)
	queue_free()
	finished.emit()


## The logo on a screen of size `view`: from its place on the splash screen (`share` 0) to `target`.
static func logo_place(share: float, view: Vector2, target: Rect2) -> Rect2:
	var factor := minf(view.x / SPLASH.x, view.y / SPLASH.y)
	var from := view * 0.5 + (SPLASH_LOGO.position - SPLASH * 0.5) * factor
	var way := ease(share, -3.0)
	return Rect2(
		from.lerp(target.position, way), (SPLASH_LOGO.size * factor).lerp(target.size, way)
	)
