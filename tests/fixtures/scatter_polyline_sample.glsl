#[compute]
#version 450

// The sample polyline type of TASK-236 (test fixture only, no real road furniture): marker posts
// every `post_spacing` along a line, jittered along it, on the left or the right of it by the
// slot's hash, 1.2 m tall, in view only. One thread per slot of the window
// (ScatterPolyline.cell_window: scatter_window.x the first slot, z the slot count, y / w one row);
// tests/unit/test_compacted_scatter_layer.gd compiles it and checks its reference
// (sample_posts in the test).

#include "res://assets/shaders/scatter_compute.gdshaderinc"

layout(set = 0, binding = 3, std430) restrict readonly buffer SamplePosts {
	uint post_seed;
	int line_id;
	int line_count;
	float post_spacing;
	float post_jitter;
	float post_offset;
	float post_height;
	float post_reach;
	vec4 line_vertices[];
};

vec4 scatter_line_vertex(int n) {
	return line_vertices[n];
}

#include "res://assets/shaders/forest_hash.gdshaderinc"
#include "res://assets/shaders/vegetation_hash.gdshaderinc"
#include "res://assets/shaders/scatter_polyline.gdshaderinc"

const uint POST_SALT = 4660u; // 0x1234
const uint POST_SIDE_SALT = 4661u;

void main() {
	ivec2 cell;
	if (!scatter_cell(cell)) {
		return;
	}
	uint side_hash = veg_cell_hash(post_seed, ivec2(cell.x, line_id), POST_SIDE_SALT);
	float side = veg_unit(side_hash, 0) < 0.5 ? 1.0 : -1.0;
	vec4 at = scatter_polyline_slot(
		0, line_count, line_id, cell.x, post_spacing, post_jitter, side * post_offset, post_seed,
		POST_SALT
	);
	vec3 base = vec3(at.x, 0.0, at.y);
	if (distance(base.xz, scatter_camera.xz) >= post_reach) {
		return;
	}
	if (!scatter_in_view(base, post_height, 0.1)) {
		return;
	}
	float yaw = atan(at.z, at.w);
	scatter_emit(0, scatter_upright(yaw, 1.0, 1.0), base, vec4(side, 0.0, 0.0, 0.0));
}
