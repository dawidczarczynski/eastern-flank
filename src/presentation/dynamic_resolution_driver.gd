class_name DynamicResolutionDriver
extends Node
## Feeds DynamicResolution with the cost of each frame and applies its 3D render scale to the
## viewport (TASK-231; HIGH with `--dynres` / EF_DYNRES=1 only, added by BattleController). The
## frame cost is the larger of the GPU time and the CPU time (scripts + render submission), not the
## frame interval: FramePacing caps the window at 60 FPS, so the interval never drops below
## 16.7 ms and would keep lowering the scale. The 2D canvas (HUD) is not scaled.

var _dynres: DynamicResolution
var _viewport: Viewport


## `top_scale`: the AA mode's render scale (GraphicsQuality.features "render_scale").
func setup(viewport: Viewport, top_scale: float) -> void:
	_viewport = viewport
	_dynres = DynamicResolution.new(top_scale)
	RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)


func _process(delta: float) -> void:
	if _dynres == null:
		return
	var rid := _viewport.get_viewport_rid()
	var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
	var cpu_ms := (
		RenderingServer.viewport_get_measured_render_time_cpu(rid)
		+ Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	)
	if _dynres.add_frame(maxf(gpu_ms, cpu_ms), delta):
		_viewport.scaling_3d_scale = _dynres.scale
		print("Dynamic resolution: 3D scale %.2f" % _dynres.scale)
