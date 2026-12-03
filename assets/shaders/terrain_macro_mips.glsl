#[compute]
#version 450

// Mipmaps of one slot of the far macro texture (TASK-235, TerrainMacro): one thread per texel of
// mip level k averages the 2 x 2 texels of level k - 1 (clamped at an odd edge). The albedo array
// holds sRGB-coded colour (as the bake viewport stored it): averaged in linear light and coded
// again (`srgb` = 1); the normal / roughness array and every alpha are averaged as they are.
// The GDScript twin of one texel: TerrainMacro.mip_texel (tests compare).

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, rgba8) uniform restrict readonly image2D source;
layout(set = 0, binding = 1, rgba8) uniform restrict writeonly image2D target;

layout(push_constant, std430) uniform Params {
	ivec2 source_size;
	ivec2 target_size;
	int srgb;
	int pad0;
	int pad1;
	int pad2;
} P;

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 to_srgb(vec3 c) {
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= P.target_size.x || id.y >= P.target_size.y) {
		return;
	}
	vec4 sum = vec4(0.0);
	for (int dy = 0; dy < 2; dy++) {
		for (int dx = 0; dx < 2; dx++) {
			ivec2 at = min(id * 2 + ivec2(dx, dy), P.source_size - 1);
			vec4 c = imageLoad(source, at);
			if (P.srgb == 1) {
				c.rgb = to_linear(c.rgb);
			}
			sum += c;
		}
	}
	vec4 mean = sum * 0.25;
	if (P.srgb == 1) {
		mean.rgb = to_srgb(mean.rgb);
	}
	imageStore(target, id, mean);
}
