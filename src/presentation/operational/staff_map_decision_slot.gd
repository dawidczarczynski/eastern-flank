class_name StaffMapDecisionSlot
extends HudRibbonSlot
## One political decision in the Politics tab (HUD v4, docs/design/hud_v4/hud_and_map.html
## "politics"): its name bold over the ribbon's line, on two lines when long, its price in levels
## under it. One that can not be taken now is pale; it can be chosen and says why.

const SLOT_WIDTH := 104.0
const TITLE_SIZE := 13
const TITLE_LEADING := 16.0
const TITLE_BOTTOM := 7.0  # from the line to the last baseline

var decision: StringName
var title := ""
var blocked := false
var red := false


func show_decision(id: StringName, words: String, price: String, is_blocked: bool) -> void:
	decision = id
	red = id == StaffMapDecisionsModel.NUCLEAR
	title = words
	caption = price
	blocked = is_blocked
	apply_hud_size()


func apply_hud_size() -> void:
	var inner := HudSize.px(SLOT_WIDTH)
	for word in title.split(" "):
		inner = maxf(inner, HudPaint.text_width(word, TITLE_SIZE, true))
	inner = maxf(inner, HudPaint.text_width(caption, FONT_SIZE, true))
	custom_minimum_size = Vector2(
		ceilf(inner + HudSize.px(PAD) * 2.0), HudSize.px(HudRibbon.HEIGHT)
	)
	queue_redraw()


## The name cut into lines that fit the slot.
func lines() -> PackedStringArray:
	var room := custom_minimum_size.x - HudSize.px(PAD) * 2.0 + 0.5
	var found := PackedStringArray()
	for word in title.split(" "):
		var last := found.size() - 1
		if last >= 0 and _fits(found[last] + " " + word, room):
			found[last] += " " + word
		else:
			found.append(word)
	return found


func _fits(words: String, room: float) -> bool:
	return HudPaint.text_width(words, TITLE_SIZE, true) <= room


func _draw() -> void:
	super()
	self_modulate.a = DISABLED_ALPHA if blocked and not button_pressed else 1.0
	var words := lines()
	var ink := HudColors.RUSSIA_TEXT if red else HudColors.ICE
	for i in words.size():
		var up := TITLE_BOTTOM + (words.size() - 1 - i) * TITLE_LEADING
		HudPaint.text(
			self,
			Vector2(PAD, HudRibbon.LINE_Y - up) * HudSize.factor(),
			words[i],
			TITLE_SIZE,
			ink,
			true,
			HudPaint.Align.LEFT,
			false
		)
