// The rivers and streams of the battle look (TASK-331, ADR 0054): the lakes' water
// (scene_water.gdshaderinc) on the strips of the reaches. LOW draws them with
// water_surface.gdshader.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

#define SCENE_RIVER
#include "res://assets/shaders/scene_water.gdshaderinc"
