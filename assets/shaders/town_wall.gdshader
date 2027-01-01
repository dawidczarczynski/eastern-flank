shader_type spatial;
render_mode specular_disabled;
stencil_mode write, compare_always, 1; // overlay_depth.gdshaderinc
// The solid fences of the towns (TASK-274f): walls, concrete panels, clinker, hedges
// (town_fence.gdshaderinc). They cast near shadows (ShadowCasterRules, layer town_walls) and sink into
// the ground over the last tenth of their range.
#define SHADOW_CASTER_LAYER shadow_caster_town_walls
#include "res://assets/shaders/shadow_caster.gdshaderinc"
#include "res://assets/shaders/town_fence.gdshaderinc"

void vertex() {
	vec3 foot_at;
	float far;
	int part;
	int look;
	vec2 at_m;
	bool stands = fence_vertex(INSTANCE_ID, MAIN_CAM_INV_VIEW_MATRIX[3].xyz, VERTEX, NORMAL, UV, foot_at, far, part, look, at_m);
	v_part = part;
	v_style = look;
	v_at = at_m;
	v_world = VERTEX;
	if (!stands
			|| shadow_caster_skipped(foot_at, 0.5, MAIN_CAM_INV_VIEW_MATRIX, INV_VIEW_MATRIX, PROJECTION_MATRIX)) {
		VERTEX = vec3(foot_at.x, -1000.0, foot_at.z);
	} else {
		VERTEX.y -= smoothstep(0.9, 1.0, far) * 2.5 * units_per_m;
	}
}

void fragment() {
	ALBEDO = fence_colour().rgb * cloud_shadow_factor(v_world.xz);
	ROUGHNESS = 0.95;
}
