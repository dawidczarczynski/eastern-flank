#[compute]
#version 450

// The baked far sun shadow (TASK-234, ADR 0036 decision 4): once per battle, one thread per texel
// of a level (FarSunShadow) marches from the texel's centre towards the sun over the drawn
// casters – the lattice ground (as drawn: TerrainLattice.mesh_height_at, no lower than the water
// surface), the forest canopy (the stand mask's forest lifted by the canopy shell's height) and the
// buildings' roof tops (TASK-195a) –
// and stores the light height: the height above which a point there sees the sun, max over the
// march of (caster height - distance x tan(sun elevation)) less the level's bias. The receivers
// compare their own height with it (far_shadow.gdshaderinc), so the ground, the canopy shell and the
// impostors' cards all read the one map. The twin in GDScript: FarShadowMap (tests compare).

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D heights;
layout(set = 0, binding = 1) uniform sampler2D forest_mask;
layout(set = 0, binding = 2, r32f) uniform restrict writeonly image2D light_heights;

layout(set = 0, binding = 4) uniform sampler2D roofs;

layout(set = 0, binding = 3, std430) restrict readonly buffer Params {
	// The level: origin (x, z), texel size, march steps.
	vec4 level;
	// height_origin (x, z), height_step, water_surface
	vec4 height;
	// height_cells (x, z), the level's size in texels (x, z)
	ivec4 cells;
	// The stand mask: origin (x, z), texels per unit, the canopy lift (0: no forest)
	vec4 mask;
	// Toward the sun, horizontal (x, z, unit), tan(elevation), the march step
	vec4 sun;
	// x: the level's bias (one step's rise plus FarShadowMap.BIAS_M), y: the floor
	// (FarShadowMap.floor_height: a finite value under the lowest caster, so the linear filter
	// between a texel with no caster up-sun and a shading one stays a one-texel ramp)
	vec4 extra;
	// The buildings' roof tops (TASK-195a, FarShadowMap.roof): origin (x, z), texels per unit,
	// on (1) / off (0).
	vec4 roof;
} P;

// TerrainLattice.mesh_height_at (as forest_cells.glsl lattice_height).
float lattice_height(vec2 p) {
	float fx = clamp((p.x - P.height.x) / P.height.z, 0.0, float(P.cells.x));
	float fz = clamp((p.y - P.height.y) / P.height.z, 0.0, float(P.cells.y));
	int i = min(int(floor(fx)), P.cells.x - 1);
	int j = min(int(floor(fz)), P.cells.y - 1);
	float u = fx - float(i);
	float v = fz - float(j);
	float ha = texelFetch(heights, ivec2(i, j), 0).r;
	float hb = texelFetch(heights, ivec2(i + 1, j), 0).r;
	float hc = texelFetch(heights, ivec2(i, j + 1), 0).r;
	float h;
	if (u + v <= 1.0) {
		h = ha + u * (hb - ha) + v * (hc - ha);
	} else {
		float hd = texelFetch(heights, ivec2(i + 1, j + 1), 0).r;
		h = hd + (1.0 - u) * (hc - hd) + (1.0 - v) * (hb - hd);
	}
	return max(h, P.height.w);
}

// The canopy lift where the stand mask holds forest (nearest texel, as ForestFill._stands).
float canopy(vec2 p) {
	if (P.mask.w <= 0.0) {
		return 0.0;
	}
	ivec2 t = ivec2(floor((p - P.mask.xy) * P.mask.z));
	ivec2 size = textureSize(forest_mask, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y || texelFetch(forest_mask, t, 0).r < 0.5) {
		return 0.0;
	}
	return P.mask.w;
}

// The roof top of the nearest texel (FarShadowMap.roof), very low where no building stands.
float roof(vec2 p) {
	if (P.roof.w <= 0.0) {
		return -1.0e6;
	}
	ivec2 t = ivec2(floor((p - P.roof.xy) * P.roof.z));
	ivec2 size = textureSize(roofs, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y) {
		return -1.0e6;
	}
	return texelFetch(roofs, t, 0).r;
}

float caster(vec2 p) {
	return max(lattice_height(p) + canopy(p), roof(p));
}

void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= P.cells.z || id.y >= P.cells.w) {
		return;
	}
	vec2 p = P.level.xy + (vec2(id) + 0.5) * P.level.z;
	float light_height = P.extra.y;
	int steps = int(P.level.w);
	for (int k = 1; k <= steps; k++) {
		float d = float(k) * P.sun.w;
		light_height = max(light_height, caster(p + P.sun.xy * d) - d * P.sun.z - P.extra.x);
	}
	imageStore(light_heights, id, vec4(light_height, 0.0, 0.0, 0.0));
}
