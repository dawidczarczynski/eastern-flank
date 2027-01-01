extends TestCase
## StaffMapWindow: the one frame of every window at the left of the staff map – panel, X, place.


func _windows() -> Array[StaffMapWindow]:
	return [StaffMapOptionsWindow.new(), StaffMapCountryCard.new()]


func test_every_window_shares_the_frame() -> void:
	for window in _windows():
		assert_true(window.close_button() != null, "%s has an X" % window.name)
		assert_false(window.is_open(), "%s starts closed" % window.name)
		assert_eq(window.mouse_filter, Control.MOUSE_FILTER_STOP)
		window.open()
		assert_eq(
			window.position, StaffMapWindow.CORNER * HudSize.factor(), "%s place" % window.name
		)
		assert_true(window.close())
		assert_false(window.close(), "closing a closed window reports false")
		window.free()


func test_x_emits_close_requested() -> void:
	var window := StaffMapOptionsWindow.new()
	var emitted := [false]
	window.close_requested.connect(func() -> void: emitted[0] = true)
	window.close_button().pressed.emit()
	assert_true(emitted[0])
	window.free()
