shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// The weeds and bedding flowers of the towns (TASK-274c; TownPlacesField): two crossed cards an
// instance, INSTANCE_CUSTOM: r the tile of TownHerbTexture, g the tint, a the wind phase. An unused
// slot has a zero basis. HIGH only.

#include "res://assets/shaders/wind.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/scene_ground.gdshaderinc"

uniform sampler2D card : source_color, filter_linear_mipmap, repeat_disable;

const float TILES = 5.0;
// The grass sways by its own size (a hand of real-scale plants would jump by a metre).
const float SWAY = 0.09;

varying float tint;
varying float root;

void vertex() {
	float up = 1.0 - UV.y;
	root = up;
	tint = INSTANCE_CUSTOM.g;
	if (dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz) > 1.0e-14) {
		VERTEX += wind_offset(MODEL_MATRIX[3].xyz, up, INSTANCE_CUSTOM.a) * SWAY;
	}
	UV.x = (INSTANCE_CUSTOM.r + clamp(UV.x, 0.01, 0.99)) / TILES;
}

void fragment() {
	vec4 texel = texture(card, UV);
	if (texel.a < 0.4) {
		discard;
	}
	vec2 xz = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	ALBEDO = scene_ground(texel.rgb * tint, xz, 50.0) * mix(0.55, 1.0, root) * cloud_shadow_factor((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz);
	ROUGHNESS = 0.9;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}
