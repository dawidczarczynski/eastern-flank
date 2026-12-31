class_name HudBackdrop
extends Control
## The view behind a full screen of the HUD v4 look, blurred and darker (result of a battle, battle
## begins, end of the campaign): copies the screen once a frame and draws a blurred mipmap of it.

const SHADER := preload("res://assets/shaders/battle_result_backdrop.gdshader")
const BRIGHTNESS := 0.36


func _init(brightness := BRIGHTNESS) -> void:
	name = "Backdrop"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	var fill := ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var look := ShaderMaterial.new()
	look.shader = SHADER
	look.set_shader_parameter(&"brightness", brightness)
	fill.material = look
	add_child(fill)
