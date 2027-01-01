shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The short grass of the towns' lawns with the battle look (TASK-317c, TownPlacesField list LAWN):
// single blades (TownPlaceMeshes._blades). INSTANCE_CUSTOM: r 0 lawn, 1 rough grass, g the tint, b
// how far the tuft has blended into the ground (the end of its range), a the wind phase. The colour
// is the ground's own (TownLookSettings colours through scene_ground), darker at the root. Seen
// steeply from above blades are only specks, so there they lie down and take the ground's colour.

#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"

uniform vec3 lawn_color : source_color = vec3(0.37, 0.4, 0.205);
uniform vec3 rough_color : source_color = vec3(0.425, 0.415, 0.25);

const float SWAY = 0.05;
// Brightness of a blade at the root and at the tip against the ground.
const vec2 BLADE = vec2(0.72, 1.06);
// Sine of the view's angle over the ground from which the blades sink and at which they are gone.
const vec2 STEEP = vec2(0.5, 0.8);

varying vec3 ground;
varying float root;
varying float blend;

void vertex() {
	root = 1.0 - UV.y;
	blend = INSTANCE_CUSTOM.b;
	ground = vec3(0.0);
	if (dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz) > 1.0e-14) {
		vec3 foot = MODEL_MATRIX[3].xyz;
		float steep = smoothstep(STEEP.x, STEEP.y, normalize(MAIN_CAM_INV_VIEW_MATRIX[3].xyz - foot).y);
		blend = max(blend, steep);
		VERTEX += wind_offset(foot, root, INSTANCE_CUSTOM.a) * SWAY;
		VERTEX.y -= (VERTEX.y - foot.y) * steep;
		ground = scene_ground(mix(lawn_color, rough_color, INSTANCE_CUSTOM.r), foot.xz, 0.1)
			* mix(INSTANCE_CUSTOM.g, 1.0, blend) * cloud_shadow_factor(foot.xz);
	}
}

void fragment() {
	ALBEDO = ground * mix(mix(BLADE.x, BLADE.y, root), 1.0, blend);
	ROUGHNESS = 0.9;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
