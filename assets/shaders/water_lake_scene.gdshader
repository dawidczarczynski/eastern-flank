// The lakes of the battle look (TASK-317e, ADR 0052): scene_water.gdshaderinc. LOW draws its lakes
// with water_surface.gdshader.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#include "res://assets/shaders/scene_water.gdshaderinc"
