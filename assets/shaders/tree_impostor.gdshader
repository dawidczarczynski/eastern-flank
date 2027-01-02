shader_type spatial;
render_mode world_vertex_coords, cull_disabled, specular_disabled;
// Tree impostors with per-instance data (TASK-135, TreeImpostors; the planned trees of TreeField –
// the dense forest is GPU-placed, forest_impostor.gdshader). Instance data: transform = base +
// scale (x quad width, y tree height), COLOR = tint relative to the baked colour, CUSTOM = (full
// range centre, impostor range centre, atlas row, phase). The picture, the bands and the view
// choice and the lighting: tree_impostor_view.gdshaderinc.

#include "res://assets/shaders/tree_impostor_view.gdshaderinc"
#include "res://assets/shaders/cloud_shadow.gdshaderinc"
#include "res://assets/shaders/far_shadow.gdshaderinc"
#define SHADOW_CASTER_LAYER shadow_caster_map_trees
#include "res://assets/shaders/shadow_caster.gdshaderinc"

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float phase = INSTANCE_CUSTOM.a;
	tint = COLOR.rgb;
	picture.x = INSTANCE_CUSTOM.b;
	float width = length(MODEL_MATRIX[0].xyz);
	float height = length(MODEL_MATRIX[1].xyz);
	float yaw = fract(phase * 7.31 + origin.x * 3.17 + origin.z * 1.93) * 6.2831853;
	float view;
	vec3 face = impostor_facing(origin, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX);
	VERTEX = impostor_corner(origin, face, width, height, yaw, UV, view);
	picture.y = view;
	// Upright: the planned trees carry no ground normal.
	vec3 bx;
	vec3 by;
	vec3 bz;
	impostor_basis(origin, face, vec3(0.0, 1.0, 0.0), bx, by, bz);
	basis_x = bx;
	basis_y = by;
	basis_z = bz;
	NORMAL = bz;
	picture.z = tree_cutaway(origin, height, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX);
	if (!impostor_in_band(distance(origin, cam), INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g, phase)
			|| shadow_caster_skipped(origin, phase, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX)
			|| picture.z >= 1.0) {
		VERTEX = origin;
	}
}

void fragment() {
	vec4 color = impostor_color(UV);
	if (color.a < 0.5 || tree_cutaway_hides(picture.z, FRAGCOORD.xy)) {
		discard;
	}
	vec3 world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 albedo = color.rgb * cloud_shadow_factor(world.xz);
	vec3 normal = normalize((VIEW_MATRIX * vec4(impostor_world_normal(UV), 0.0)).xyz);
	vec3 backlight = color.rgb * backlight_strength;
	ALBEDO = albedo;
	NORMAL = normal;
	ROUGHNESS = 0.85;
	BACKLIGHT = backlight;
	SPECULAR = scene_leaf_specular;
	// Baked far sun shadow beyond the real cascades (TASK-234, far_shadow.gdshaderinc).
	float far_amount = far_shadow_amount(world, -VERTEX.z);
	EMISSION = far_shadow_emission(far_amount, albedo, normal, VIEW, VIEW_MATRIX, 0.85, backlight);
}
