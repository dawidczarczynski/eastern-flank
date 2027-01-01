class_name LoadingScreen
extends ColorRect
## Full-screen loading screen in the HUD v4 look (docs/design/hud_v4/screens.html, Loading): logo,
## name of the battle, the player's task, a bar that never moves backwards with the name of the
## stage, and one hint, over the blurred battle picture. The battle scene shows it while it builds,
## reports set_progress() per stage and calls finish() when done; finish() frees it at once.

const LOGO := preload("res://assets/branding/logo_hud.png")
const PICTURE_PATH := "res://assets/menu/battle_blurred.webp"
const PICTURE_DIM := 0.56
const WIDTH := 560.0
const LOGO_WIDTH := 300.0
const NAME_SIZE := 26
const BAR_HEIGHT := 3.0
## Gaps under the logo, above the bar and above the hint; the block's middle in the screen's height.
const GAPS: Array[float] = [44.0, 40.0, 26.0]
const MIDDLE := 0.46
## Translation keys of the hints; one is shown per load.
const HINTS: Array[String] = [
	"HINT_FOREST", "HINT_RANGE", "HINT_ARTILLERY", "HINT_DEPLOYMENT", "HINT_OBJECTIVES"
]
## The share of the whole bar the scene load (SceneLoader) covers; the battle's own build
## continues from here, so the hand-over does not make the bar jump back.
const SCENE_LOAD_SHARE := 0.08

## Hint of the running load: the two screens of one load (SceneLoader, battle) show the same.
static var _hint_index := 0

var _column := VBoxContainer.new()
var _logo := TextureRect.new()
var _operation: HudLabel
var _task: HudLabel
var _status: HudLabel
var _hint: HudLabel
var _bar := Control.new()
var _spacers: Array[Control] = []
var _progress := 0.0


func _init() -> void:
	name = "LoadingScreen"
	add_to_group(MenuMusic.GROUP)  # music that plays goes on until the screen is gone
	z_index = 100  # HUD widgets are added while it is up and must not draw over it
	mouse_filter = Control.MOUSE_FILTER_STOP  # nothing behind may be clicked while loading
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	color = HudColors.BACKGROUND
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var picture := TextureRect.new()
	picture.texture = load(PICTURE_PATH) as Texture2D
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.modulate = Color(PICTURE_DIM, PICTURE_DIM, PICTURE_DIM)
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(picture)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_theme_constant_override(&"separation", 0)
	add_child(_column)
	_logo.texture = LOGO
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_column.add_child(_logo)
	_add_gap()
	_operation = _add_text(NAME_SIZE, HudColors.ICE, true)
	_operation.name = "OperationName"
	_task = _add_text(12, MenuPage.TEXT_INK)
	_task.name = "Task"
	_task.text = " "  # keeps its line until the battle knows the task
	_add_gap()
	_bar.name = "ProgressBar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.draw.connect(_draw_bar)
	_column.add_child(_bar)
	_status = _add_text(11, MenuPage.TEXT_INK)
	_status.name = "Status"
	_add_gap()
	_hint = _add_text(12, MenuPage.TEXT_INK)
	_hint.name = "Hint"
	_hint.text = tr(HINTS[_hint_index])
	resized.connect(_place)
	_column.minimum_size_changed.connect(_place)
	HudSize.track(self)


## Picks the hint of the next load; SceneLoader calls it before it makes its screen.
static func next_hint() -> void:
	_hint_index = randi() % HINTS.size()


func apply_hud_size() -> void:
	var width := HudSize.px(LOGO_WIDTH)
	_logo.custom_minimum_size = Vector2(width, width * LOGO.get_height() / LOGO.get_width())
	_bar.custom_minimum_size = Vector2(HudSize.px(WIDTH), HudSize.px(BAR_HEIGHT + 8.0))
	for i in _spacers.size():
		_spacers[i].custom_minimum_size.y = HudSize.px(GAPS[i])
	_place()


## `operation_name` is an untranslated name ("" falls back to the game title).
func set_operation(operation_name: String) -> void:
	_operation.text = tr(operation_name if operation_name != "" else "Eastern Flank")


## The player's task in one sentence, translated ("" keeps the line empty).
func set_task(task: String) -> void:
	_task.text = task if task != "" else " "


## `status` is a translation key.
func set_status(status: String) -> void:
	_status.text = tr(status)


## Fills the bar to `fraction` (0..1) of its width. The bar never moves backwards: a stage that
## discovers more work than it counted just stalls it.
func set_progress(fraction: float) -> void:
	_progress = maxf(_progress, clampf(fraction, 0.0, 1.0))
	_bar.queue_redraw()


func progress() -> float:
	return _progress


func operation_text() -> String:
	return _operation.text


func task_text() -> String:
	return _task.text.strip_edges()


func status_text() -> String:
	return _status.text


func hint_text() -> String:
	return _hint.text


## The scene is built: remove the screen.
func finish() -> void:
	hide()
	queue_free()


func _place() -> void:
	var needed := _column.get_combined_minimum_size()
	_column.size = needed
	_column.position = Vector2((size.x - needed.x) * 0.5, size.y * MIDDLE - needed.y * 0.5).round()


func _draw_bar() -> void:
	var full := Vector2(_bar.size.x, HudSize.px(BAR_HEIGHT))
	_bar.draw_rect(Rect2(Vector2.ZERO, full), Color(HudColors.SOFT, 0.25))
	_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(full.x * _progress, full.y)), HudColors.BLUE)


func _add_gap() -> void:
	var gap := Control.new()
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_column.add_child(gap)
	_spacers.append(gap)


func _add_text(font_size: int, ink: Color, bold := false) -> HudLabel:
	var label := HudLabel.new("", font_size, ink, bold, WIDTH)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_column.add_child(label)
	return label
