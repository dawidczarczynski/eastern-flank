class_name HudRibbonProbe
extends RefCounted
## Cost of the HUD v4 ribbon over the battle (TASK-346a), for tools/screenshot.gd with
## SCREENSHOT_HUD_RIBBON=1: the same standing view without the ribbon, with the plain fill and with
## the blur, taking turns in one run so that drift hits all three alike. Prints the median and mean
## GPU and frame ms per variant and the differences.

const VARIANTS: Array[String] = ["none", "fill", "blur"]
const ROUNDS := 8
const SETTLE := 12  # frames after a switch; the measured GPU time lags a few frames
const SAMPLES := 40

var _root: Window
var _layer := CanvasLayer.new()
var _ribbons: Array[HudRibbon] = [null, HudRibbon.new(false), HudRibbon.new(true)]
var _gpu: Array[PackedFloat64Array] = [[], [], []]
var _wall: Array[PackedFloat64Array] = [[], [], []]
var _frame := 0
var _last_usec := 0


func _init(root: Window) -> void:
	_root = root
	_layer.layer = 90
	root.add_child(_layer)
	for i in [1, 2]:
		_layer.add_child(_ribbons[i])
		_ribbons[i].hide()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


## Advances by one rendered frame; true when done and printed.
func step() -> bool:
	Engine.max_fps = 0
	var now := Time.get_ticks_usec()
	var period := SETTLE + SAMPLES
	var turn := _frame / period
	if turn >= ROUNDS * VARIANTS.size():
		_print()
		return true
	var variant := turn % VARIANTS.size()
	var phase := _frame % period
	if phase == 0:
		for i in [1, 2]:
			_ribbons[i].visible = i == variant
	elif phase >= SETTLE:
		var rid := _root.get_viewport_rid()
		_gpu[variant].append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
		_wall[variant].append((now - _last_usec) / 1000.0)
	_last_usec = now
	_frame += 1
	return false


func _print() -> void:
	print("HUD_RIBBON viewport %dx%d" % [_root.size.x, _root.size.y])
	for i in VARIANTS.size():
		print(
			(
				"HUD_RIBBON %s gpu median %.3f mean %.3f ms, frame median %.3f mean %.3f ms"
				% [VARIANTS[i], median(_gpu[i]), mean(_gpu[i]), median(_wall[i]), mean(_wall[i])]
			)
		)
	print(
		(
			"HUD_RIBBON blur over fill: gpu median %+.3f ms, mean %+.3f ms"
			% [median(_gpu[2]) - median(_gpu[1]), mean(_gpu[2]) - mean(_gpu[1])]
		)
	)


static func median(values: PackedFloat64Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2] if not sorted.is_empty() else 0.0


static func mean(values: PackedFloat64Array) -> float:
	var total := 0.0
	for value in values:
		total += value
	return total / maxi(values.size(), 1)
