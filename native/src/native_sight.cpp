#include "native_sight.h"

#include <algorithm>
#include <cmath>
#include <limits>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/vector3.hpp>

using namespace godot;

namespace {

constexpr double SQRT3 = 1.7320508075688772; // Hex.SQRT3
constexpr int DIRECTIONS[6][2] = { { 1, 0 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 } };

// Hex.to_world with size 1, as the 32-bit vector it returns.
Vector2 to_world(int p_q, int p_r) {
	return Vector2(real_t(SQRT3 * (p_q + p_r / 2.0)), real_t(1.5 * p_r));
}

// Hex.from_world with size 1.
Vector2i from_world(real_t p_x, real_t p_z) {
	const double qf = SQRT3 / 3.0 * p_x - p_z / 3.0;
	const double rf = 2.0 / 3.0 * p_z;
	const double sf = -qf - rf;
	double q = std::round(qf);
	double r = std::round(rf);
	const double s = std::round(sf);
	const double dq = std::fabs(q - qf);
	const double dr = std::fabs(r - rf);
	const double ds = std::fabs(s - sf);
	if (dq > dr && dq > ds) {
		q = -r - s;
	} else if (dr > ds) {
		r = -q - s;
	}
	return Vector2i(int(q), int(r));
}

double smoothstep(double p_w) {
	return p_w * p_w * (3.0 - 2.0 * p_w);
}

} // namespace

void NativeSight::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_ground", "hexes", "heights", "blended", "metres_per_unit"),
			&NativeSight::set_ground);
	ClassDB::bind_method(D_METHOD("set_cover", "size", "origin", "cell_size", "cells", "obstacle_m"),
			&NativeSight::set_cover);
	ClassDB::bind_method(D_METHOD("set_blocks", "shift", "columns", "high"), &NativeSight::set_blocks);
	ClassDB::bind_method(D_METHOD("set_rule", "step_m", "clear_m"), &NativeSight::set_rule);
	ClassDB::bind_method(
			D_METHOD("blocker", "a", "b", "start", "end", "first_m"), &NativeSight::blocker);
	ClassDB::bind_method(D_METHOD("ground_m", "at"), &NativeSight::ground_m);
	ClassDB::bind_method(D_METHOD("blocked_from", "fixed", "eyes", "hints", "to", "eye"),
			&NativeSight::blocked_from);
}

void NativeSight::set_ground(const Rect2i &p_hexes, const PackedFloat64Array &p_heights,
		bool p_blended, double p_metres_per_unit) {
	ERR_FAIL_COND(p_heights.size() != int64_t(p_hexes.size.x) * p_hexes.size.y);
	hexes = p_hexes;
	heights.assign(p_heights.ptr(), p_heights.ptr() + p_heights.size());
	blended = p_blended;
	metres_per_unit = p_metres_per_unit;
}

void NativeSight::set_cover(const Vector2i &p_size, const Vector2 &p_origin, double p_cell_size,
		const PackedByteArray &p_cells, const PackedFloat64Array &p_obstacle_m) {
	ERR_FAIL_COND(p_cells.size() != int64_t(p_size.x) * p_size.y);
	origin = p_origin;
	cell_size = p_cell_size;
	cells.assign(p_cells.ptr(), p_cells.ptr() + p_cells.size());
	obstacle_m.assign(256, 0.0);
	for (int64_t i = 0; i < std::min<int64_t>(p_obstacle_m.size(), 256); i++) {
		obstacle_m[i] = p_obstacle_m[i];
	}
	columns = p_size.x;
	rows = p_size.y;
}

void NativeSight::set_blocks(int p_shift, int p_columns, const PackedFloat32Array &p_high) {
	ERR_FAIL_COND(p_columns != ((columns - 1) >> p_shift) + 1);
	ERR_FAIL_COND(p_high.size() != int64_t(p_columns) * (((rows - 1) >> p_shift) + 1));
	block_shift = p_shift;
	block_columns = p_columns;
	high.assign(p_high.ptr(), p_high.ptr() + p_high.size());
}

void NativeSight::set_rule(double p_step_m, double p_clear_m) {
	step_m = p_step_m;
	clear_m = p_clear_m;
}

double NativeSight::height_or(int p_q, int p_r, double p_fallback) const {
	const int x = p_q - hexes.position.x;
	const int y = p_r - hexes.position.y;
	if (x < 0 || y < 0 || x >= hexes.size.x || y >= hexes.size.y) {
		return p_fallback;
	}
	const double h = heights[size_t(y) * hexes.size.x + x];
	return std::isnan(h) ? p_fallback : h;
}

// TerrainSurface.base_height_at (_authored_height on a blended grid).
double NativeSight::ground_at(double p_x, double p_z) const {
	const Vector2i c = from_world(real_t(p_x), real_t(p_z));
	const double own = height_or(c.x, c.y, NAN);
	if (std::isnan(own)) {
		return 0.0;
	}
	if (!blended) {
		return own;
	}
	const Vector2 centre = to_world(c.x, c.y);
	const Vector2 p(real_t(p_x - centre.x), real_t(p_z - centre.y));
	for (int k = 0; k < 6; k++) {
		const int *da = DIRECTIONS[k];
		const int *db = DIRECTIONS[(k + 1) % 6];
		const Vector2 a = to_world(da[0], da[1]);
		const Vector2 b = to_world(db[0], db[1]);
		const double det = double(a.x) * b.y - double(a.y) * b.x;
		double u = (double(p.x) * b.y - double(p.y) * b.x) / det;
		double v = (double(a.x) * p.y - double(a.y) * p.x) / det;
		if (u < -1e-9 || v < -1e-9) {
			continue;
		}
		u = std::max(u, 0.0);
		v = std::max(v, 0.0);
		const double w0 = smoothstep(std::max(1.0 - u - v, 0.0));
		const double wa = smoothstep(u);
		const double wb = smoothstep(v);
		const double ha = height_or(c.x + da[0], c.y + da[1], own);
		const double hb = height_or(c.x + db[0], c.y + db[1], own);
		return (w0 * own + wa * ha + wb * hb) / (w0 + wa + wb);
	}
	return own;
}

// TacticalMap.in_bounds.
bool NativeSight::in_bounds(const Vector2 &p_at) const {
	const Vector3 unit = Vector3(p_at.x, 0.0, p_at.y) / real_t(metres_per_unit);
	const Vector2i hex = from_world(unit.x, unit.z);
	return !std::isnan(height_or(hex.x, hex.y, NAN));
}

double NativeSight::ground_m(const Vector2 &p_at) const {
	return in_bounds(p_at) ? ground_at(p_at.x / metres_per_unit, p_at.y / metres_per_unit) : 0.0;
}

double NativeSight::blocker(const Vector2 &p_a, const Vector2 &p_b, double p_start, double p_end,
		double p_first_m) const {
	ERR_FAIL_COND_V(high.empty() || heights.empty(), -1.0);
	const double length = p_a.distance_to(p_b);
	if (length <= 2.0 * clear_m) {
		return -1.0;
	}
	const int n = int(std::ceil(length / step_m));
	int up = std::clamp(int(std::round(p_first_m / length * n)), 1, n - 1);
	int down = up - 1;
	bool upwards = true;
	while (up < n || down > 0) {
		int k = up;
		if (down <= 0 || (upwards && up < n)) {
			up++;
		} else {
			k = down;
			down--;
		}
		upwards = !upwards;
		const double t = double(k) / n;
		const double along = t * length;
		if (along <= clear_m || length - along <= clear_m) {
			continue;
		}
		const Vector2 p = p_a.lerp(p_b, real_t(t));
		const double sight = p_start + (p_end - p_start) * t;
		const double x = p.x / metres_per_unit;
		const double z = p.y / metres_per_unit;
		const int i = std::clamp(int(std::floor((x - origin.x) / cell_size + 0.5)), 0, columns - 1);
		const int j = std::clamp(int(std::floor((z - origin.y) / cell_size + 0.5)), 0, rows - 1);
		const double obstacle = obstacle_m[cells[size_t(j) * columns + i]];
		const size_t block = size_t(j >> block_shift) * block_columns + (i >> block_shift);
		if (double(high[block]) + obstacle <= sight) {
			continue;
		}
		// TacticalMap.top_m_at.
		if (!in_bounds(p)) {
			continue;
		}
		if (ground_at(x, z) + obstacle > sight) {
			return along;
		}
	}
	return -1.0;
}

PackedFloat64Array NativeSight::blocked_from(const PackedVector2Array &p_fixed,
		const PackedFloat64Array &p_eyes, const PackedFloat64Array &p_hints, const Vector2 &p_to,
		double p_eye) const {
	PackedFloat64Array result;
	const int64_t count = p_fixed.size();
	ERR_FAIL_COND_V(p_eyes.size() != count || p_hints.size() != count, result);
	result.resize(count);
	double *out = result.ptrw();
	for (int64_t i = 0; i < count; i++) {
		const Vector2 fixed = p_fixed[i];
		const double hint = std::max(p_hints[i], 0.0);
		const bool swapped = p_to.y < fixed.y || (p_to.y == fixed.y && p_to.x < fixed.x);
		const double length = fixed.distance_to(p_to);
		double at;
		if (swapped) {
			at = blocker(p_to, fixed, p_eye, p_eyes[i], length - hint);
			at = at < 0.0 ? -1.0 : length - at;
		} else {
			at = blocker(fixed, p_to, p_eyes[i], p_eye, hint);
		}
		out[i] = at;
	}
	return result;
}
