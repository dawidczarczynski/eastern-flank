class_name BattleLossChart
extends Control
## Strength lost in each turn on the result screen (TASK-346f): the own side's bars below the line,
## the enemy's above, numbers at the bars and the turns under them. With many turns only the largest
## bar of each side keeps its number and only every few turns are numbered.

## Design size at 100 %.
const BOX := Vector2(700, 130)
const LEFT := 40.0
const RIGHT := 40.0
const AXIS := 60.0
const BAR_WIDTH := 18.0
const BAR_GAP := 3.0
const BAR_MOST := 40.0  # height of the largest bar
const UNIT_HEIGHT := 5.0  # height of one point of strength, at most
const FONT_SIZE := 10
const UNPLAYED_INK := Color("#5f86ab")
const OWN_WORD := "You"
const ENEMY_WORD := "Enemy"

var _own := PackedInt32Array()
var _enemy := PackedInt32Array()
var _own_nato := true
var _turns := 0
var _slots := 12
var _scale := 1.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudSize.track(self)


func apply_hud_size() -> void:
	_fit(_scale)


## `shrink`: share of the HUD size the screen has room for.
func _fit(shrink: float) -> void:
	_scale = shrink
	custom_minimum_size = BOX * HudSize.factor() * shrink
	queue_redraw()


func set_shrink(shrink: float) -> void:
	_fit(shrink)


func show_losses(
	own: PackedInt32Array, enemy: PackedInt32Array, own_nato: bool, turns: int, slots: int
) -> void:
	_own = own
	_enemy = enemy
	_own_nato = own_nato
	_turns = turns
	_slots = maxi(slots, 1)
	queue_redraw()


## Every how many turns a number stands under the line, for places `pitch` design pixels wide.
static func label_step(pitch: float) -> int:
	if pitch >= 18.0:
		return 1
	return 5 if pitch * 5.0 >= 18.0 else 10


func _draw() -> void:
	var k := size.x / BOX.x
	var pitch := (BOX.x - LEFT - RIGHT) / _slots
	var width := minf(BAR_WIDTH, maxf(pitch - BAR_GAP, 2.0))
	var most := 1
	for value in _own:
		most = maxi(most, value)
	for value in _enemy:
		most = maxi(most, value)
	var unit_height := minf(UNIT_HEIGHT, BAR_MOST / most)
	draw_rect(Rect2(LEFT * k, AXIS * k, (BOX.x - LEFT - RIGHT) * k, 1.0), Color(HudColors.ICE, 0.6))
	var own_ink := HudColors.BLUE if _own_nato else HudColors.RUSSIA
	var enemy_ink := HudColors.RUSSIA if _own_nato else HudColors.BLUE
	var step := label_step(pitch)
	var sparse := pitch < 14.0
	for i in _slots:
		var centre := LEFT + (i + 0.5) * pitch
		var up: int = _enemy[i] if i < _enemy.size() else 0
		var down: int = _own[i] if i < _own.size() else 0
		if up > 0:
			var tall := up * unit_height
			draw_rect(
				Rect2((centre - width * 0.5) * k, (AXIS - 2.0 - tall) * k, width * k, tall * k),
				enemy_ink
			)
			if not sparse or up == most:
				_word(Vector2(centre, AXIS - 7.0 - tall), str(up), enemy_ink.lightened(0.5), k)
		if down > 0:
			var tall := down * unit_height
			draw_rect(
				Rect2((centre - width * 0.5) * k, (AXIS + 2.0) * k, width * k, tall * k), own_ink
			)
			if not sparse or down == most:
				_word(Vector2(centre, AXIS + 14.0 + tall), str(down), own_ink.lightened(0.5), k)
		if i == 0 or (i + 1) % step == 0:
			var ink := Color.WHITE if i < _turns else UNPLAYED_INK
			_word(Vector2(centre, AXIS + 66.0), str(i + 1), ink, k)
	_side_word(tr(ENEMY_WORD), AXIS - 20.0, enemy_ink.lightened(0.5), k)
	_side_word(tr(OWN_WORD), AXIS + 26.0, own_ink.lightened(0.5), k)


## `at` in design pixels: the middle of the word and its baseline.
func _word(at: Vector2, words: String, ink: Color, k: float) -> void:
	var size_px := maxi(8, roundi(FONT_SIZE * HudSize.factor() * _scale))
	var face := HudPaint.font(false)
	var width := face.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var from := Vector2(at.x * k - width * 0.5, at.y * k)
	draw_string_outline(
		face, from, words, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 3, HudColors.TEXT_OUTLINE
	)
	draw_string(face, from, words, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, ink)


## Right-aligned left of the line.
func _side_word(words: String, baseline: float, ink: Color, k: float) -> void:
	var size_px := maxi(8, roundi(FONT_SIZE * HudSize.factor() * _scale))
	var width := (
		HudPaint.font(false).get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	)
	var centre := LEFT - 6.0 - width / k * 0.5
	_word(Vector2(centre, baseline), words, ink, k)
