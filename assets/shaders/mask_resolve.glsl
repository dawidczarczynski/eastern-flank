#[compute]
#version 450

// The resolve pass of mask_segments.glsl (TASK-275g; MaskSegmentPainter): each texel byte becomes
// VegetationMasks.paint(base byte, largest code painted): keep-off (255) wins, else the larger
// habitat code with the base byte's flags kept. Four texels per word (the L8 bytes).

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

layout(set = 0, binding = 0, std430) restrict readonly buffer Painted { uint painted[]; };
layout(set = 0, binding = 1, std430) restrict buffer Bytes { uint bytes[]; };

layout(push_constant, std430) uniform Params {
	uint total;
	uint pad0;
	uint pad1;
	uint pad2;
} params;

const uint KEEP_OFF = 255u;
const uint CODE_MASK = 63u;

void main() {
	uint w = gl_GlobalInvocationID.x;
	if (w * 4u >= params.total) {
		return;
	}
	uint word = bytes[w];
	uint result = 0u;
	for (uint k = 0u; k < 4u; k++) {
		uint old = (word >> (8u * k)) & 0xffu;
		uint texel = w * 4u + k;
		uint code = texel < params.total ? painted[texel] : 0u;
		uint value = old;
		if (code != 0u) {
			if (old == KEEP_OFF || code == KEEP_OFF) {
				value = KEEP_OFF;
			} else {
				value = (old & ~CODE_MASK) | max(old & CODE_MASK, code);
			}
		}
		result |= value << (8u * k);
	}
	bytes[w] = result;
}
