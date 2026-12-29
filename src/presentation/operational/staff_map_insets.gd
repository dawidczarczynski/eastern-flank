class_name StaffMapInsets
extends RefCounted
## Screen pixels the bars of the staff map cover at the top and the bottom. The old look has fixed
## ones; the HUD v4 look follows the HUD size (TASK-346g). Set by the StaffMap that is built.

const V4_TOP := 76.0

static var top := StaffMapCameraMath.TOP_INSET
static var bottom := float(ActionBar.HEIGHT)


static func use(hud_v4: bool) -> void:
	top = HudSize.px(V4_TOP) if hud_v4 else StaffMapCameraMath.TOP_INSET
	bottom = HudSize.px(HudRibbon.HEIGHT) if hud_v4 else float(ActionBar.HEIGHT)


## Lower edge a notice near the bottom bar keeps free, from the bottom of the screen.
static func notice() -> float:
	return bottom + ActionBar.NOTICE_GAP
