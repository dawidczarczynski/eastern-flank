shader_type spatial;
render_mode cull_disabled, shadows_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// Masts, signals, barriers, platforms ... of the railways (TASK-219c, RailwayFurnitureMesh): COLOR =
// linear albedo, alpha 0.5 on the crossing panels, which lie on the road ribbon and are pulled over it.
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/railway_ground.gdshaderinc"

uniform float panel_extra = 0.009;
uniform float panel_extra_per_distance = 0.0008;
varying vec3 world_pos;
varying vec4 track;
varying vec2 cut;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	track = CUSTOM0;
	cut = CUSTOM1.xy;
	vec3 to_camera = CAMERA_POSITION_WORLD - world_pos;
	float extra = COLOR.a < 0.9 ? panel_extra + panel_extra_per_distance * length(to_camera) : 0.0;
	vec3 view = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(railway_pull(view, to_camera, track.z, extra), 1.0);
}

void fragment() {
	if (railway_hidden(normalize(CAMERA_POSITION_WORLD - world_pos), track.xy, track.z, track.w, cut)) {
		discard;
	}
	ALBEDO = COLOR.rgb * cloud_shadow_factor(world_pos.xz);
	ROUGHNESS = 0.8;
	SPECULAR = 0.3;
}
