// How everything drawn on the ground (marks, ranges, rings, the deployment area) meets the scene
// (TASK-355). The overlays lie on the terrain itself, without a lift, and skip the depth test:
// - solid things (units, buildings, fences, cars) write stencil 1 and always cover them: every
//   overlay has `stencil_mode read, compare_not_equal, 1`; the terrain writes 0 where it covers one;
// - grass and trees do not hide them;
// - whatever rises more than see_through above the point, a hill, does (overlay_hidden).
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform float see_through = 0.28; // world units, GroundOverlay.SEE_THROUGH_M
// World units above the overlay that still count as the ground itself.
uniform float ground_band = 0.015;

// View position of what is drawn at the pixel.
vec3 scene_view(vec2 screen_uv, mat4 inv_proj) {
	float d = textureLod(depth_texture, screen_uv, 0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, d);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	return view.xyz / view.w;
}

// Whether a hill stands before the overlay's point (`vertex` in view space, `world_y` its height).
bool overlay_hidden(vec2 screen_uv, vec3 vertex, float world_y, mat4 inv_proj, mat4 inv_view) {
	vec3 scene = scene_view(screen_uv, inv_proj);
	return scene.z > vertex.z && (inv_view * vec4(scene, 1.0)).y - world_y > see_through;
}

// 1 where the opaque surface behind is the ground, 0 on trees and tall grass: fills keep to it.
float overlay_ground(vec2 screen_uv, float world_y, mat4 inv_proj, mat4 inv_view) {
	float above = (inv_view * vec4(scene_view(screen_uv, inv_proj), 1.0)).y - world_y;
	return 1.0 - smoothstep(ground_band, 1.5 * ground_band, above);
}
