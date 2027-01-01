// Second pass of the deployment area (TASK-355): the blue outline of every solid thing (stencil 1:
// units, buildings, cars) that stands in it. An outline pixel is one whose depth stands out from its
// neighbours: 1 / distance is linear across a flat surface on the screen, so its second difference
// is 0 on walls, roofs and hulls and large where the thing ends.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled;
stencil_mode read, compare_equal, 1;

#include "res://assets/shaders/building_flatten.gdshaderinc"
#include "res://assets/shaders/overlay_depth.gdshaderinc"

const int MAX_CORNERS = 8;

uniform vec4 colour : source_color = vec4(1.0);
uniform float fade = 1.0;
uniform float outline_alpha = 0.9;
uniform float width_px = 1.5;
// Far off a house is a few pixels: the outline thins to 1 px and pales between these distances
// (world units), or it would paint whole villages.
uniform vec2 far_band = vec2(2.0, 9.0);
uniform float far_alpha = 0.35;
// The area's corners in world XZ, in the order of DeploymentArea.hull.
uniform vec2 corners[MAX_CORNERS];
uniform int corner_count = 0;
// How much farther (world units) what lies beside an outline is.
uniform float step_depth = 0.012;

void vertex() {
	VERTEX.y += building_flatten_delta((MODEL_MATRIX * vec4(VERTEX, 1.0)).xz);
}

bool in_area(vec2 p) {
	for (int i = 0; i < corner_count; i++) {
		vec2 a = corners[i];
		vec2 to = corners[(i + 1) % corner_count] - a;
		if (to.x * (p.y - a.y) - to.y * (p.x - a.x) < 0.0) {
			return false;
		}
	}
	return true;
}

float nearness(vec2 uv, mat4 inv_proj) {
	return -1.0 / scene_view(uv, inv_proj).z;
}

void fragment() {
	vec3 scene = scene_view(SCREEN_UV, INV_PROJECTION_MATRIX);
	if (!in_area((INV_VIEW_MATRIX * vec4(scene, 1.0)).xz)) {
		discard;
	}
	float far = smoothstep(far_band.x, far_band.y, -scene.z);
	vec2 px = mix(width_px, 1.0, far) / VIEWPORT_SIZE;
	float own = -1.0 / scene.z;
	float across = 2.0 * own - nearness(SCREEN_UV + vec2(px.x, 0.0), INV_PROJECTION_MATRIX)
			- nearness(SCREEN_UV - vec2(px.x, 0.0), INV_PROJECTION_MATRIX);
	float down = 2.0 * own - nearness(SCREEN_UV + vec2(0.0, px.y), INV_PROJECTION_MATRIX)
			- nearness(SCREEN_UV - vec2(0.0, px.y), INV_PROJECTION_MATRIX);
	// Back to a distance: d(1 / z) = dz / z^2.
	float stands_out = max(across, down) * scene.z * scene.z;
	ALBEDO = colour.rgb;
	ALPHA = smoothstep(0.5 * step_depth, step_depth, stands_out) * mix(outline_alpha, far_alpha, far) * fade;
}
