class_name Toast
extends HudPanel
## Transient message of the staff map. Hides itself after SECONDS; a new message restarts the
## countdown. Placed by its owner. Ignores the mouse.

## Emitted whenever a message is put on screen (the owner re-centres the new width).
signal shown

const SECONDS := 2.8

var _remaining := 0.0
var _queue: Array[Dictionary] = []
var _text := HudLabel.plain()


func _init() -> void:
	super()
	name = "Toast"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_text.name = "Message"
	add_child(_text)
	lay_out(0.0, Vector2(12, 7))
	set_process(false)
	hide()


## Shows `message` (already translated) and restarts the countdown.
func show_message(message: String, color: Color = HudColors.ICE) -> void:
	_text.text = message
	_text.set_ink(color)
	_remaining = SECONDS
	show()
	set_process(true)
	shown.emit()


## Like `show_message`, but a message already on screen is not cut off: this one waits its turn
## (several events of one action show one after the other, in order).
func enqueue(message: String, color: Color = HudColors.ICE) -> void:
	if _remaining > 0.0:
		_queue.append({"message": message, "color": color})
	else:
		show_message(message, color)


func message() -> String:
	return _text.text


func remaining() -> float:
	return _remaining


func advance(delta: float) -> void:
	if _remaining <= 0.0:
		return
	_remaining -= delta
	if _remaining <= 0.0:
		_remaining = 0.0
		if not _queue.is_empty():
			var next: Dictionary = _queue.pop_front()
			show_message(next["message"], next["color"])
			return
		hide()
		set_process(false)


func _process(delta: float) -> void:
	advance(delta)
