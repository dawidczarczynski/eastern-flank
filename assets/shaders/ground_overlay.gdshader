// A ring draped on the terrain (the objectives' circles; TASK-057, TASK-355): over grass and trees,
// behind units and buildings (overlay_depth.gdshaderinc). It moves with the buildings' flattened near
// ground (TASK-195b, building_flatten_delta) as the mesh under it.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled;
stencil_mode read, compare_not_equal, 1;

#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/overlay_depth.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
varying vec3 world_pos;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (overlay_hidden(SCREEN_UV, VERTEX, world_pos.y, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX)) {
		discard;
	}
	// COLOR is white unless the mesh has vertex colours (the range overlay mixes tints in one mesh);
	// they are authored as sRGB like the albedo uniform, so convert them to linear.
	ALBEDO = albedo.rgb * pow(COLOR.rgb, vec3(2.2));
	ALPHA = albedo.a * COLOR.a;
}
