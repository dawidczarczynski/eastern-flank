#[compute]
#version 450

// The segment rule of the vegetation masks on the GPU (TASK-275g; MaskSegmentPainter): every
// texel whose centre lies within a segment's near reach gets the near code, within its far reach
// the far code (VegetationMasks._paint_segment, HexForestMaskSource._segment). One workgroup per
// segment walks the segment's texel box. The result is bit-identical to the GDScript reference:
// - the texel centres are the reference's own float32 values (per column / row, made on the CPU);
// - every float operation is the reference's float32 operation in its order, `precise` (no fused
//   multiply-add), and float32 add / sub / mul are correctly rounded on the GPU;
// - the one division (the projection t) is done in integers, rounded to nearest even like the CPU
//   (the reference divides in double and rounds to float32: the same value, 53 >= 2 x 24 + 2 bits);
// - the reach limits come as doubles and are compared exactly (f64_up);
// - the codes combine with atomicMax: painting is order-independent (keep-off 255 wins, else the
//   larger code), the resolve pass merges them with the base bytes (mask_resolve.glsl).

layout(local_size_x = 64, local_size_y = 1, local_size_z = 1) in;

// Per segment: a.x, a.y, b.x, b.y.
layout(set = 0, binding = 0, std430) restrict readonly buffer Points { vec4 points[]; };
// Per segment as doubles (lo, hi words): near reach squared, far reach squared, far reach.
layout(set = 0, binding = 1, std430) restrict readonly buffer Limits { uint limits[]; };
// Per segment: near code | far code << 8.
layout(set = 0, binding = 2, std430) restrict readonly buffer Codes { uint codes[]; };
// The texel centres: x per column, z per row (float32 of the reference).
layout(set = 0, binding = 3, std430) restrict readonly buffer Columns { float column_x[]; };
layout(set = 0, binding = 4, std430) restrict readonly buffer Rows { float row_z[]; };
// Per texel the largest code painted (0 = none).
layout(set = 0, binding = 5, std430) restrict buffer Painted { uint painted[]; };
// The forest filter (FILTER): the land-cover raster's kinds, four cells a word, and its frame:
// origin x, z, rect x, z, w, h (float32 bits), width, height, 1 / cell size (double, lo / hi),
// the forest kind.
layout(set = 0, binding = 6, std430) restrict readonly buffer Cells { uint cells[]; };
layout(set = 0, binding = 7, std430) restrict readonly buffer Cover { uint cover[]; };

// LandCoverForestMaskSource: paint a segment only when it runs through or next to forest
// (_near_forest_cover with CoverLook.has_forest_weight, in its float32 / double operations).
layout(constant_id = 0) const bool FILTER = false;

layout(push_constant, std430) uniform Params {
	// Area corner x, z (float32) and texels per unit (float32 of the reference's double).
	vec2 origin;
	float per_unit;
	uint size_x;
	uint size_y;
	uint count;
	uint first;
	uint pad;
} params;

// The float32 nearest to a finite double (lo, hi words), ties to even; 0 below the normal range.
float f64_rn(uint lo, uint hi) {
	uint sign = hi & 0x80000000u;
	int e64 = int((hi >> 20) & 0x7ffu);
	uint m = ((hi & 0xfffffu) << 3) | (lo >> 29);
	uint tail = lo & 0x1fffffffu;
	int e = e64 - 1023 + 127;
	if (e64 == 0 || e <= 0) {
		return uintBitsToFloat(sign);
	}
	if (tail > 0x10000000u || (tail == 0x10000000u && (m & 1u) != 0u)) {
		m += 1u;
		if (m == 0x800000u) {
			m = 0u;
			e += 1;
		}
	}
	return uintBitsToFloat(sign | (uint(e) << 23) | m);
}

// The smallest float32 >= a double >= 0 (lo, hi words): for every float32 d >= 0, d < v exactly
// when d < f64_up(v). Below the normal range FLT_MIN (a distance is 0 or far above it).
float f64_up(uint lo, uint hi) {
	int e64 = int((hi >> 20) & 0x7ffu);
	uint m = ((hi & 0xfffffu) << 3) | (lo >> 29);
	bool tail = (lo & 0x1fffffffu) != 0u;
	if (e64 == 0 && m == 0u && !tail) {
		return 0.0;
	}
	int e = e64 - 1023 + 127;
	if (e <= 0) {
		return uintBitsToFloat(0x00800000u);
	}
	if (tail) {
		m += 1u;
		if (m == 0x800000u) {
			m = 0u;
			e += 1;
		}
	}
	return uintBitsToFloat((uint(e) << 23) | m);
}

// x / y for y > 0, rounded to the nearest float32 (ties to even), in integers. A quotient below
// the normal range gives 0 (it only scales a vector added to a point: the point stays the same).
float div_rn(float x, float y) {
	uint xb = floatBitsToUint(x);
	uint yb = floatBitsToUint(y);
	uint sign = xb & 0x80000000u;
	xb &= 0x7fffffffu;
	if (xb == 0u) {
		return 0.0;
	}
	int ex = int(xb >> 23);
	int ey = int(yb >> 23);
	uint mx = xb & 0x7fffffu;
	uint my = yb & 0x7fffffu;
	if (ex == 0) {
		while ((mx & 0x800000u) == 0u) {
			mx <<= 1;
			ex -= 1;
		}
		ex += 1;
	} else {
		mx |= 0x800000u;
	}
	if (ey == 0) {
		while ((my & 0x800000u) == 0u) {
			my <<= 1;
			ey -= 1;
		}
		ey += 1;
	} else {
		my |= 0x800000u;
	}
	int e = ex - ey + 127;
	if (mx < my) {
		mx <<= 1;
		e -= 1;
	}
	// 26 quotient bits (24 + guard + round) and the remainder as the sticky bit.
	uint q = 0u;
	uint r = mx;
	for (int i = 0; i < 26; i++) {
		q <<= 1;
		if (r >= my) {
			r -= my;
			q |= 1u;
		}
		r <<= 1;
	}
	uint m = q >> 2;
	bool guard = (q & 2u) != 0u;
	bool rest = (q & 1u) != 0u || r != 0u;
	if (guard && (rest || (m & 1u) != 0u)) {
		m += 1u;
		if (m == 0x1000000u) {
			m >>= 1;
			e += 1;
		}
	}
	if (e <= 0) {
		return 0.0;
	}
	if (e >= 255) {
		return uintBitsToFloat(sign | 0x7f800000u);
	}
	return uintBitsToFloat(sign | (uint(e) << 23) | (m & 0x7fffffu));
}

uint cell_kind(int i, int j) {
	uint k = uint(j) * cover[6] + uint(i);
	return (cells[k >> 2] >> (8u * (k & 3u))) & 0xffu;
}

// CoverLook.has_forest_weight(x, z): x, z doubles.
bool has_forest_weight(double x, double z) {
	uvec2 xb = unpackDouble2x32(x);
	uvec2 zb = unpackDouble2x32(z);
	float fx = f64_rn(xb.x, xb.y);
	float fz = f64_rn(zb.x, zb.y);
	float rect_x = uintBitsToFloat(cover[2]);
	float rect_z = uintBitsToFloat(cover[3]);
	precise float end_x = rect_x + uintBitsToFloat(cover[4]);
	precise float end_z = rect_z + uintBitsToFloat(cover[5]);
	if (fx < rect_x || fz < rect_z || fx >= end_x || fz >= end_z) {
		return false;
	}
	int width = int(cover[6]);
	int height = int(cover[7]);
	double inverse = packDouble2x32(uvec2(cover[8], cover[9]));
	uint forest = cover[10];
	precise double u = clamp((x - double(uintBitsToFloat(cover[0]))) * inverse, 0.0LF, double(width - 1));
	precise double v = clamp((z - double(uintBitsToFloat(cover[1]))) * inverse, 0.0LF, double(height - 1));
	int i = min(int(floor(u)), width - 1);
	int j = min(int(floor(v)), height - 1);
	if (cell_kind(i, j) == forest) {
		return true;
	}
	precise double fu = u - double(i);
	precise double fv = v - double(j);
	int i2 = min(i + 1, width - 1);
	int j2 = min(j + 1, height - 1);
	if (fu > 0.0LF && cell_kind(i2, j) == forest) {
		return true;
	}
	if (fv > 0.0LF && cell_kind(i, j2) == forest) {
		return true;
	}
	return fu > 0.0LF && fv > 0.0LF && cell_kind(i2, j2) == forest;
}

// _near_forest_cover(a, b): a.lerp(b, t) at t 0, 0.5, 1 and half a unit to the four sides.
bool near_forest(vec2 a, vec2 b) {
	for (int k = 0; k < 3; k++) {
		float t = float(k) * 0.5;
		precise float px = a.x + (b.x - a.x) * t;
		precise float pz = a.y + (b.y - a.y) * t;
		double x = double(px);
		double z = double(pz);
		precise double xp = x + 0.5LF;
		precise double xm = x - 0.5LF;
		precise double zp = z + 0.5LF;
		precise double zm = z - 0.5LF;
		if (has_forest_weight(x, z) || has_forest_weight(xp, z) || has_forest_weight(x, zp)
				|| has_forest_weight(xm, z) || has_forest_weight(x, zm)) {
			return true;
		}
	}
	return false;
}

void main() {
	uint s = gl_WorkGroupID.x + params.first;
	if (s >= params.count) {
		return;
	}
	vec4 p = points[s];
	vec2 a = p.xy;
	vec2 b = p.zw;
	uint l = s * 6u;
	float near_limit = f64_up(limits[l], limits[l + 1u]);
	float far_limit = f64_up(limits[l + 2u], limits[l + 3u]);
	float far = f64_rn(limits[l + 4u], limits[l + 5u]);
	// The texel box: ((a.min(b) - Vector2.ONE * far - area.position) * per_unit).floor() etc.
	precise vec2 lo = floor(((min(a, b) - vec2(far)) - params.origin) * params.per_unit);
	precise vec2 hi = ceil(((max(a, b) + vec2(far)) - params.origin) * params.per_unit);
	int x0 = max(int(lo.x), 0);
	int z0 = max(int(lo.y), 0);
	int x1 = min(int(hi.x), int(params.size_x) - 1);
	int z1 = min(int(hi.y), int(params.size_y) - 1);
	if (x1 < x0 || z1 < z0) {
		return;
	}
	if (FILTER && !near_forest(a, b)) {
		return;
	}
	uint code = codes[s];
	uint near_code = code & 0xffu;
	uint far_code = (code >> 8) & 0xffu;
	precise float abx = b.x - a.x;
	precise float aby = b.y - a.y;
	precise float length_squared = abx * abx + aby * aby;
	uint w = uint(x1 - x0 + 1);
	uint n = w * uint(z1 - z0 + 1);
	for (uint i = gl_LocalInvocationID.x; i < n; i += 64u) {
		int px = x0 + int(i % w);
		int pz = z0 + int(i / w);
		float cx = column_x[px];
		float cz = row_z[pz];
		float t = 0.0;
		if (length_squared > 0.0) {
			precise float along = (cx - a.x) * abx + (cz - a.y) * aby;
			t = clamp(div_rn(along, length_squared), 0.0, 1.0);
		}
		precise float qx = a.x + abx * t;
		precise float qy = a.y + aby * t;
		precise float dx = cx - qx;
		precise float dy = cz - qy;
		precise float d = dx * dx + dy * dy;
		uint value = 0u;
		if (d < near_limit) {
			value = near_code;
		} else if (d < far_limit) {
			value = far_code;
		}
		if (value != 0u) {
			atomicMax(painted[uint(pz) * params.size_x + uint(px)], value);
		}
	}
}
