// The common part of every compute-compacted scatter layer (TASK-236, ADR 0036 decision 6;
// CompactedScatterLayer, GPU_SCATTER_PATTERNS sections 3, 7): one thread per cell of a window (a square
// of grid cells around the camera, or a stretch of slots along a polyline), the layer's own pass
// derives the item of its cell and, when it stands, calls scatter_in_view and scatter_emit, which
// appends it to the list of its model with an atomic counter. CompactedScatterLayer copies the
// lists into the MultiMesh buffers (one MultiMesh per model) and draws only as many as a recent
// count says. Bindings 0..2 are these; a layer's own block and textures start at 3.
// For compute shaders only (#[compute] .glsl files include it first).

#define SCATTER_COMPUTE

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

const int SCATTER_MAX_LISTS = 64;

// CompactedScatterLayer._params (the layout is checked by tests/unit/test_compacted_scatter_layer).
layout(set = 0, binding = 0, std430) restrict readonly buffer ScatterParams {
	// First cell (x, z) and cell counts (x, z) of the window.
	ivec4 scatter_window;
	// The camera position (x, y, z) and the layer's cell spacing (w).
	vec4 scatter_camera;
	// The shadow sweep per unit of item height (xyz: ScatterCull.shadow_per_height), w: 1 when
	// the frustum test is on.
	vec4 scatter_shadow;
	// The camera frustum (ScatterCull.planes_of): normal out of the frustum, distance.
	vec4 scatter_planes[6];
	// Per list its capacity and its first instance in the output.
	uvec4 scatter_capacity[SCATTER_MAX_LISTS / 4];
	uvec4 scatter_first[SCATTER_MAX_LISTS / 4];
	// The building mask's windows (TASK-195b, BuildingMask, building_mask.gdshaderinc): first
	// cell (x, z, world), cells per world unit, on.
	vec4 building_mask_near_rect;
	vec4 building_mask_far_rect;
};

// The building mask's window textures (CompactedScatterLayer.MASK_BINDING).
layout(set = 0, binding = 16) uniform sampler2D building_mask_near;
layout(set = 0, binding = 17) uniform sampler2D building_mask_far;

layout(set = 0, binding = 1, std430) restrict buffer ScatterCounts {
	uint scatter_count[SCATTER_MAX_LISTS];
};

// 16 floats an instance: the MultiMesh buffer of a 3D transform with custom data (three rows of
// basis x, y, z and origin, then the custom data).
layout(set = 0, binding = 2, std430) restrict writeonly buffer ScatterInstances {
	vec4 scatter_out[];
};

// The cell of this thread; false outside the window.
bool scatter_cell(out ivec2 cell) {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	cell = scatter_window.xy + id;
	return id.x < scatter_window.z && id.y < scatter_window.w;
}

// ScatterCull.in_view: the sphere (centre, radius) swept along `sweep` (the light's direction
// times the shadow's length) touches the frustum.
bool scatter_sphere_in_view(vec3 centre, float radius, vec3 sweep) {
	if (scatter_shadow.w < 0.5) {
		return true;
	}
	for (int k = 0; k < 6; k++) {
		vec4 p = scatter_planes[k];
		float d = dot(p.xyz, centre) - p.w;
		if (d + min(0.0, dot(p.xyz, sweep)) > radius) {
			return false;
		}
	}
	return true;
}

// An upright item at `base`, `height` tall and `half_width` wide (ScatterCull.sphere), with its
// shadow.
bool scatter_in_view(vec3 base, float height, float half_width) {
	float half_height = height * 0.5;
	vec3 centre = base + vec3(0.0, half_height, 0.0);
	float radius = sqrt(half_height * half_height + half_width * half_width);
	return scatter_sphere_in_view(centre, radius, scatter_shadow.xyz * height);
}

// Appends an item to list `list`: its model-to-world basis (columns), origin and custom data
// (INSTANCE_CUSTOM). False when the list is full (the item is dropped).
bool scatter_emit(int list, mat3 m, vec3 origin, vec4 custom) {
	uint slot = atomicAdd(scatter_count[list], 1u);
	if (slot >= scatter_capacity[list / 4][list % 4]) {
		return false;
	}
	uint at = (scatter_first[list / 4][list % 4] + slot) * 4u;
	scatter_out[at] = vec4(m[0][0], m[1][0], m[2][0], origin.x);
	scatter_out[at + 1u] = vec4(m[0][1], m[1][1], m[2][1], origin.y);
	scatter_out[at + 2u] = vec4(m[0][2], m[1][2], m[2][2], origin.z);
	scatter_out[at + 3u] = custom;
	return true;
}

// Basis(Vector3.UP, yaw) * Basis.from_scale(width, height, width), columns.
mat3 scatter_upright(float yaw, float width, float height) {
	float c = cos(yaw);
	float s = sin(yaw);
	mat3 rotation = mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c));
	return rotation * mat3(vec3(width, 0.0, 0.0), vec3(0.0, height, 0.0), vec3(0.0, 0.0, width));
}
