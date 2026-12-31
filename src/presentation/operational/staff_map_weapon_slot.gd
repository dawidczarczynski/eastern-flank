class_name StaffMapWeaponSlot
extends HudRibbonSlot
## One weapon in the Strikes tab (HUD v4, TASK-346h): its side drawing standing over the ribbon's
## line, true to scale to the others, name and number left under it. A weapon with none left is pale
## but can be chosen: its details say why it can not be used.

const PX := 15.0  # per metre
const PX_CHOSEN := 24.0
const SMALL_ENLARGED := 2.0  # a loitering munition is too small to see at the scale of a missile
const SMALL_LENGTH := 2.0  # metres
const STAND := 12.0  # over the line
const STAND_CHOSEN := 8.0
const ROOM := 44.0
const ROOM_CHOSEN := 48.0
const SLOT_WIDTH := 84.0

var weapon: StringName
var used_up := false


## `entry` of StaffMapStrike.means_list.
func show_weapon(entry: Dictionary, is_nato: bool) -> void:
	weapon = entry["id"]
	nato = is_nato
	used_up = int(entry["stock"]) < 1
	caption = "%s %d" % [entry["name"], entry["stock"]]
	apply_hud_size()


func scale_px() -> float:
	var px := PX_CHOSEN if button_pressed else PX
	var size_m := WeaponBlueprint.dimensions(weapon)
	if not size_m.is_empty() and float(size_m["length_m"]) < SMALL_LENGTH:
		px *= SMALL_ENLARGED
	return px


func apply_hud_size() -> void:
	var room := ROOM_CHOSEN if button_pressed else ROOM
	var width := maxf(WeaponBlueprint.side_size(weapon, scale_px(), room).x, SLOT_WIDTH)
	var inner := maxf(HudSize.px(width), HudPaint.text_width(caption, FONT_SIZE, true))
	custom_minimum_size = Vector2(
		ceilf(inner + HudSize.px(PAD) * 2.0), HudSize.px(HudRibbon.HEIGHT)
	)
	queue_redraw()


func _draw() -> void:
	super()
	self_modulate.a = DISABLED_ALPHA if used_up else 1.0
	var stand := STAND_CHOSEN if button_pressed else STAND
	WeaponBlueprint.draw_side(
		self,
		weapon,
		Vector2(PAD, HudRibbon.LINE_Y - stand) * HudSize.factor(),
		scale_px(),
		ROOM_CHOSEN if button_pressed else ROOM,
		HudSize.factor(),
		nato
	)
