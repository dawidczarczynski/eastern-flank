class_name StaffMapInsets
extends RefCounted
## Screen pixels the HUD of the staff map covers at the top (time line, buttons) and the bottom
## (the ribbon); they follow the HUD size. `refresh` is called by the StaffMap that is built.

const TOP := 76.0  # design px

static var top := TOP
static var bottom := HudRibbon.HEIGHT


static func refresh() -> void:
	top = HudSize.px(TOP)
	bottom = HudSize.px(HudRibbon.HEIGHT)
