class_name HudSize
extends RefCounted
## The "HUD size" setting (100, 125, 150 %) of the HUD v4 parts. A part multiplies its own lengths
## and font sizes by the factor instead of being scaled as a picture, so text stays sharp; the 3D
## view and the screens of the old look never read it. GameSettings stores the choice.
##
## A part calls `HudSize.track(self)` in _init and has a method `apply_hud_size()`.

const STEPS: Array[int] = [100, 125, 150]
const DEFAULT := 100

static var percent := DEFAULT
static var _notifier := Notifier.new()


## Tells the living parts that the size changed; a freed part drops its connection by itself.
class Notifier:
	extends RefCounted
	signal changed


static func factor() -> float:
	return percent / 100.0


## A length of the design (pixels at 100 %) at the current size.
static func px(length: float) -> float:
	return length * factor()


static func font_px(size: int) -> int:
	return roundi(size * factor())


## Chooses the size and refreshes every part. False when it is not one of STEPS.
static func choose(value: int) -> bool:
	if not value in STEPS:
		return false
	if value != percent:
		percent = value
		_notifier.changed.emit()
	return true


## Keeps `part` at the chosen size: now and on every change.
static func track(part: Control) -> void:
	var apply := Callable(part, &"apply_hud_size")
	_notifier.changed.connect(apply)
	apply.call()
