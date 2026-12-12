// The ground under the buildings (TASK-195a, BuildingGround - src/presentation/buildings/
// building_ground.gd is the GDScript twin; its FLATTEN_EXPRESSION is the expression below): the
// near terrain's vertices are pulled to a building's floor by a weight (1 inside its footprint,
// falling to 0 at 1.5 m outside). The window holds (floor, weight) per near vertex around the camera
// target, so a vertex reads its own texel. Globals registered by BuildingGround.register_off
// (building_flatten_rect.w = 0: off).
global uniform sampler2D building_flatten_map : filter_nearest, repeat_disable;
// x, z of the window's first vertex, vertices per world unit, on (1) / off (0).
global uniform vec4 building_flatten_rect;

float building_flatten(float height, vec2 world_xz) {
	if (building_flatten_rect.w < 0.5) {
		return height;
	}
	ivec2 t = ivec2(round((world_xz - building_flatten_rect.xy) * building_flatten_rect.z));
	ivec2 size = textureSize(building_flatten_map, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return height;
	}
	vec2 flatten = texelFetch(building_flatten_map, t, 0).rg;
	return mix(height, flatten.x, flatten.y);
}
