#include "native_nav.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <vector>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/rect2i.hpp>

using namespace godot;

namespace {

constexpr int32_t UNREACHED = 1 << 30;
constexpr double COST_PER_M = 100.0; // NavGrid.COST_PER_M

struct Entry {
	int32_t key;
	int32_t item;
};

// NavGrid._right_of.
int right_of(int dir, int cw) {
	if (dir == 1) {
		return cw;
	}
	if (dir == cw) {
		return -1;
	}
	if (dir == -1) {
		return -cw;
	}
	return 1;
}

// Geometry2D.get_closest_point_to_segment of the engine.
Vector2 closest_on_segment(const Vector2 &p_point, const Vector2 &p_a, const Vector2 &p_b) {
	const Vector2 p = p_point - p_a;
	const Vector2 n = p_b - p_a;
	const real_t l2 = n.length_squared();
	if (l2 < real_t(1e-20)) {
		return p_a;
	}
	const real_t d = n.dot(p) / l2;
	if (d <= 0.0) {
		return p_a;
	}
	if (d >= 1.0) {
		return p_b;
	}
	return p_a + n * d;
}

PackedInt32Array packed(const std::vector<int32_t> &p_from) {
	PackedInt32Array out;
	out.resize(p_from.size());
	if (!p_from.empty()) {
		memcpy(out.ptrw(), p_from.data(), p_from.size() * sizeof(int32_t));
	}
	return out;
}

} // namespace

void NativeNav::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "size", "cell_size", "origin", "steps", "cost", "river"),
			&NativeNav::setup);
	ClassDB::bind_method(
			D_METHOD("search_area", "start", "budget", "obstacles"), &NativeNav::search_area);
	ClassDB::bind_method(D_METHOD("search_path", "start", "goal", "budget", "obstacles"),
			&NativeNav::search_path);
	ClassDB::bind_method(
			D_METHOD("smooth", "points", "g", "start", "obstacles"), &NativeNav::smooth);
}

void NativeNav::setup(const Vector2i &p_size, double p_cell_size, const Vector2 &p_origin,
		const PackedInt32Array &p_steps, const PackedInt32Array &p_cost,
		const PackedByteArray &p_river) {
	const int64_t n = int64_t(p_size.x) * p_size.y;
	ERR_FAIL_COND(p_steps.size() != 4 || p_cost.size() != n || p_river.size() != n);
	width = p_size.x;
	height = p_size.y;
	cell_size = p_cell_size;
	origin = p_origin;
	straight = p_steps[0];
	diagonal = p_steps[1];
	crossing = p_steps[2];
	min_cost = p_steps[3];
	cost = p_cost;
	river = p_river;
}

NativeNav::Block NativeNav::block_of(int p_x0, int p_y0, int p_x1, int p_y1, int p_start,
		const PackedVector3Array &p_obstacles) const {
	Block made;
	made.x0 = p_x0;
	made.y0 = p_y0;
	made.w = p_x1 - p_x0 + 1;
	made.h = p_y1 - p_y0 + 1;
	made.cost.resize(size_t(made.w) * made.h);
	made.wet.resize(made.cost.size());
	const int32_t *cost_from = cost.ptr();
	const uint8_t *river_from = river.ptr();
	for (int y = 0; y < made.h; y++) {
		const size_t to = size_t(y) * made.w;
		const size_t from = size_t(p_y0 + y) * width + p_x0;
		memcpy(&made.cost[to], cost_from + from, made.w * sizeof(int32_t));
		memcpy(&made.wet[to], river_from + from, made.w);
	}
	// Cells overlapping a circle are closed, the start stays open.
	const Vector2 side(cell_size, cell_size);
	for (int64_t k = 0; k < p_obstacles.size(); k++) {
		const Vector3 circle = p_obstacles[k];
		const Vector2 c(circle.x, circle.y);
		const double r = circle.z;
		const int x0 = MAX(p_x0, int(std::floor((double(c.x) - r - origin.x) / cell_size)));
		const int x1 = MIN(p_x1, int(std::floor((double(c.x) + r - origin.x) / cell_size)));
		const int y0 = MAX(p_y0, int(std::floor((double(c.y) - r - origin.y) / cell_size)));
		const int y1 = MIN(p_y1, int(std::floor((double(c.y) + r - origin.y) / cell_size)));
		for (int y = y0; y <= y1; y++) {
			for (int x = x0; x <= x1; x++) {
				const Vector2 lo = origin + Vector2(x, y) * real_t(cell_size);
				const Vector2 nearest = c.clamp(lo, lo + side);
				if (double(nearest.distance_to(c)) < r) {
					made.cost[size_t(y - p_y0) * made.w + (x - p_x0)] = 0;
				}
			}
		}
	}
	const int sx = p_start % width - p_x0;
	const int sy = p_start / width - p_y0;
	if (sx >= 0 && sy >= 0 && sx < made.w && sy < made.h) {
		made.cost[size_t(sy) * made.w + sx] = cost_from[p_start];
	}
	return made;
}

void NativeNav::settle(const Block &p_block, int p_start, int p_goal, int p_budget,
		std::vector<int32_t> &r_dist, std::vector<int32_t> &r_parent,
		std::vector<int32_t> &r_order) const {
	// NavGrid._search: Dijkstra with the same binary heap, so equal costs settle in the same order.
	const std::vector<int32_t> &q = p_block.cost;
	const std::vector<uint8_t> &wet = p_block.wet;
	const int bw = p_block.w;
	const size_t n = q.size();
	r_dist.assign(n, UNREACHED);
	r_parent.assign(n, 0);
	r_order.clear();
	std::vector<int32_t> &dist = r_dist;
	std::vector<int32_t> &parent = r_parent;
	std::vector<int32_t> &order = r_order;
	std::vector<Entry> heap;
	heap.reserve(4096);
	order.reserve(n / 2);
	const int offsets[8] = { 1, -1, bw, -bw, bw + 1, bw - 1, -bw + 1, -bw - 1 };
	dist[p_start] = 0;
	parent[p_start] = -1;
	heap.push_back({ 0, p_start });
	while (!heap.empty()) {
		const int32_t idx = heap[0].item;
		const int32_t g = heap[0].key;
		const size_t last = heap.size() - 1;
		const Entry moved = heap[last];
		heap.pop_back();
		if (last > 0) {
			size_t i = 0;
			while (true) {
				const size_t l = 2 * i + 1;
				if (l >= last) {
					break;
				}
				size_t ch = l;
				if (l + 1 < last && heap[l + 1].key < heap[l].key) {
					ch = l + 1;
				}
				if (heap[ch].key >= moved.key) {
					break;
				}
				heap[i] = heap[ch];
				i = ch;
			}
			heap[i] = moved;
		}
		if (g != dist[idx]) {
			continue; // A stale entry: the cell was reached cheaper since.
		}
		order.push_back(idx);
		if (idx == p_goal) {
			return; // Its way is final: every cell on it is settled.
		}
		const bool from_river = wet[idx] != 0;
		for (int k = 0; k < 8; k++) {
			const int m = idx + offsets[k];
			const int32_t c = q[m];
			if (c == 0) {
				continue;
			}
			int64_t step = straight;
			if (k >= 4) {
				// No cutting past a closed corner.
				if (q[idx + offsets[k & 1]] == 0 || q[idx + offsets[2 + ((k >> 1) & 1)]] == 0) {
					continue;
				}
				step = diagonal;
			}
			int64_t ng = g + step * c;
			if (wet[m] == 1 && !from_river) {
				ng += crossing;
			}
			if (ng > p_budget || ng >= dist[m]) {
				continue;
			}
			dist[m] = int32_t(ng);
			parent[m] = idx;
			const Entry made = { int32_t(ng), m };
			size_t j = heap.size();
			heap.push_back(made);
			while (j > 0) {
				const size_t p = (j - 1) >> 1;
				if (heap[p].key <= made.key) {
					break;
				}
				heap[j] = heap[p];
				j = p;
			}
			heap[j] = made;
		}
	}
}

NativeNav::Block NativeNav::block_within(
		int p_start, int p_budget, const PackedVector3Array &p_obstacles) const {
	// The block of cells the budget can reach; one cell more on each side unless the grid ends
	// there, and the grid's outer ring is closed: no reached cell lies on the block's edge.
	const int r = MIN(p_budget / (straight * min_cost) + 1, MAX(width, height));
	const int sy = p_start / width;
	const int sx = p_start - sy * width;
	return block_of(MAX(0, sx - r), MAX(0, sy - r), MIN(width - 1, sx + r), MIN(height - 1, sy + r),
			p_start, p_obstacles);
}

Dictionary NativeNav::search_path(int p_start, int p_goal, int p_budget,
		const PackedVector3Array &p_obstacles) const {
	Dictionary result;
	ERR_FAIL_COND_V(p_start < 0 || p_start >= width * height || straight <= 0, result);
	ERR_FAIL_COND_V(p_goal < 0 || p_goal >= width * height, result);
	ERR_FAIL_COND_V(p_budget < 0 || p_budget >= UNREACHED, result);
	const int sy = p_start / width;
	const int sx = p_start - sy * width;
	ERR_FAIL_COND_V(sx == 0 || sy == 0 || sx == width - 1 || sy == height - 1, result);
	const Block block = block_within(p_start, p_budget, p_obstacles);
	const int gx = p_goal % width - block.x0;
	const int gy = p_goal / width - block.y0;
	if (gx < 0 || gy < 0 || gx >= block.w || gy >= block.h) {
		return result;
	}
	const int goal = gy * block.w + gx;
	std::vector<int32_t> dist;
	std::vector<int32_t> parent;
	std::vector<int32_t> order;
	settle(block, (sy - block.y0) * block.w + sx - block.x0, goal, p_budget, dist, parent, order);
	if (dist[goal] == UNREACHED) {
		return result;
	}
	std::vector<int32_t> chain;
	std::vector<int32_t> costs;
	for (int32_t i = goal; i >= 0; i = parent[i]) {
		const int y = i / block.w;
		chain.push_back((block.y0 + y) * width + block.x0 + (i - y * block.w));
		costs.push_back(dist[i]);
	}
	std::reverse(chain.begin(), chain.end());
	std::reverse(costs.begin(), costs.end());
	result["chain"] = packed(chain);
	result["costs"] = packed(costs);
	return result;
}

Dictionary NativeNav::search_area(
		int p_start, int p_budget, const PackedVector3Array &p_obstacles) const {
	Dictionary result;
	ERR_FAIL_COND_V(p_start < 0 || p_start >= width * height || straight <= 0, result);
	ERR_FAIL_COND_V(p_budget < 0 || p_budget >= UNREACHED, result);
	const int sy = p_start / width;
	const int sx = p_start - sy * width;
	ERR_FAIL_COND_V(sx == 0 || sy == 0 || sx == width - 1 || sy == height - 1, result);
	const Block block = block_within(p_start, p_budget, p_obstacles);
	const int x0 = block.x0;
	const int y0 = block.y0;
	const int bw = block.w;
	const int bh = block.h;
	const int start = (sy - y0) * bw + (sx - x0);

	std::vector<int32_t> dist;
	std::vector<int32_t> parent;
	std::vector<int32_t> order;
	settle(block, start, -1, p_budget, dist, parent, order);

	// NavGrid._outline: directed edges between cell corners, linked into loops.
	const int cw = bw + 1;
	std::vector<int32_t> first(size_t(cw) * (bh + 1), -1);
	std::vector<int32_t> second(first.size(), -1);
	std::vector<int32_t> starts;
	auto add_edge = [&](int from, int to) {
		if (first[from] >= 0) {
			second[from] = to;
		} else {
			first[from] = to;
			starts.push_back(from);
		}
	};
	for (const int32_t i : order) {
		const int y = i / bw;
		const int v = y * cw + (i - y * bw);
		if (dist[i - bw] == UNREACHED) {
			add_edge(v, v + 1);
		}
		if (dist[i + 1] == UNREACHED) {
			add_edge(v + 1, v + 1 + cw);
		}
		if (dist[i + bw] == UNREACHED) {
			add_edge(v + 1 + cw, v + cw);
		}
		if (dist[i - 1] == UNREACHED) {
			add_edge(v + cw, v);
		}
	}
	Array loops;
	for (const int32_t s : starts) {
		if (first[s] < 0) {
			continue;
		}
		PackedVector2Array loop;
		int v = s;
		int dir = 0;
		int prev_dir = INT32_MAX;
		while (true) {
			int e = first[v];
			if (e < 0) {
				break;
			}
			const int alt = second[v];
			if (alt >= 0) {
				// A saddle: turn right of the incoming direction.
				if (dir != 0 && alt - v == right_of(dir, cw)) {
					e = alt;
				} else {
					first[v] = alt;
				}
				second[v] = -1;
			} else {
				first[v] = -1;
			}
			dir = e - v;
			if (dir != prev_dir) {
				const int vy = v / cw;
				loop.append(origin + Vector2(x0 + v - vy * cw, y0 + vy) * real_t(cell_size));
				prev_dir = dir;
			}
			v = e;
			if (v == s) {
				break;
			}
		}
		if (loop.size() >= 3) {
			loops.append(loop);
		}
	}

	// Block indices back to grid indices.
	auto grid_index = [&](int32_t i) {
		const int y = i / bw;
		return (y0 + y) * width + x0 + (i - y * bw);
	};
	std::vector<int32_t> costs(order.size());
	for (size_t k = 0; k < order.size(); k++) {
		costs[k] = dist[order[k]];
		if (order[k] != start) {
			parent[order[k]] = grid_index(parent[order[k]]);
		}
	}
	for (int32_t &i : order) {
		i = grid_index(i);
	}
	result["cells"] = packed(order);
	result["costs"] = packed(costs);
	result["rect"] = Rect2i(x0, y0, bw, bh);
	result["dist"] = packed(dist);
	result["parent"] = packed(parent);
	result["boundary"] = loops;
	return result;
}

// NavGrid._segment_cost, operation by operation (GDScript floats are doubles, Vector2 is single).
int64_t NativeNav::segment_cost(const Vector2 &p_a, const Vector2 &p_b, const Block &p_q) const {
	const Vector2 ua = (p_a - origin) / real_t(cell_size);
	const Vector2 ub = (p_b - origin) / real_t(cell_size);
	int x = int(std::floor(double(ua.x)));
	int y = int(std::floor(double(ua.y)));
	const int ex = int(std::floor(double(ub.x)));
	const int ey = int(std::floor(double(ub.y)));
	const double dx = double(ub.x) - double(ua.x);
	const double dy = double(ub.y) - double(ua.y);
	const double length = p_a.distance_to(p_b);
	const int sx = dx > 0.0 ? 1 : -1;
	const int sy = dy > 0.0 ? 1 : -1;
	double t_max_x = INFINITY;
	double t_max_y = INFINITY;
	double t_dx = INFINITY;
	double t_dy = INFINITY;
	if (dx != 0.0) {
		t_dx = std::fabs(1.0 / dx);
		t_max_x = (double(x + (sx > 0 ? 1 : 0)) - double(ua.x)) / dx;
	}
	if (dy != 0.0) {
		t_dy = std::fabs(1.0 / dy);
		t_max_y = (double(y + (sy > 0 ? 1 : 0)) - double(ua.y)) / dy;
	}
	double t = 0.0;
	int guard = std::abs(ex - x) + std::abs(ey - y) + 2;
	double metres = 0.0;
	int64_t crossings = 0;
	int prev_river = -1;
	while (true) {
		if (x <= 0 || y <= 0 || x >= width - 1 || y >= height - 1) {
			return -1; // The outer ring is closed.
		}
		const int lx = x - p_q.x0;
		const int ly = y - p_q.y0;
		ERR_FAIL_COND_V(lx < 1 || ly < 1 || lx >= p_q.w - 1 || ly >= p_q.h - 1, -1);
		const size_t c = size_t(ly) * p_q.w + lx;
		const double t_next = std::fmin(std::fmin(t_max_x, t_max_y), 1.0);
		if (t_next > t) {
			const int32_t cell = p_q.cost[c];
			if (cell == 0) {
				return -1;
			}
			metres += (t_next - t) * length * cell;
			const int r = p_q.wet[c];
			if (r == 1 && prev_river == 0) {
				crossings++;
			}
			prev_river = r;
		}
		if (t_next >= 1.0 || (x == ex && y == ey) || guard <= 0) {
			break;
		}
		guard--;
		t = t_next;
		if (std::fabs(t_max_x - t_max_y) <= 1e-9) {
			// Exactly through a corner: both side cells must be open.
			if (p_q.cost[c + sx] == 0 || p_q.cost[c + sy * p_q.w] == 0) {
				return -1;
			}
			x += sx;
			y += sy;
			t_max_x += t_dx;
			t_max_y += t_dy;
			guard--;
		} else if (t_max_x < t_max_y) {
			x += sx;
			t_max_x += t_dx;
		} else {
			y += sy;
			t_max_y += t_dy;
		}
	}
	return int64_t(std::round(metres * COST_PER_M)) + crossings * crossing;
}

PackedVector2Array NativeNav::smooth(const PackedVector2Array &p_points,
		const PackedInt32Array &p_g, int p_start, const PackedVector3Array &p_obstacles) const {
	PackedVector2Array out;
	const int last = int(p_points.size()) - 1;
	ERR_FAIL_COND_V(last < 0 || p_g.size() != p_points.size(), out);
	const Vector2 *points = p_points.ptr();
	const int32_t *g = p_g.ptr();
	// Every shortcut stays in the box of the points; two cells around it for the corner checks.
	Vector2 low = points[0];
	Vector2 high = points[0];
	for (int k = 1; k <= last; k++) {
		low = low.min(points[k]);
		high = high.max(points[k]);
	}
	const Block q = block_of(MAX(0, int(std::floor((double(low.x) - origin.x) / cell_size)) - 2),
			MAX(0, int(std::floor((double(low.y) - origin.y) / cell_size)) - 2),
			MIN(width - 1, int(std::floor((double(high.x) - origin.x) / cell_size)) + 2),
			MIN(height - 1, int(std::floor((double(high.y) - origin.y) / cell_size)) + 2), p_start,
			p_obstacles);
	auto shortcut_ok = [&](int i, int j) {
		for (int64_t k = 0; k < p_obstacles.size(); k++) {
			const Vector3 circle = p_obstacles[k];
			const Vector2 c(circle.x, circle.y);
			if (double(closest_on_segment(c, points[i], points[j]).distance_to(c)) < double(circle.z)) {
				return false;
			}
		}
		const int64_t cost_of = segment_cost(points[i], points[j], q);
		return cost_of >= 0 && cost_of <= g[j] - g[i];
	};
	out.append(points[0]);
	int i = 0;
	while (i < last) {
		int lo = i + 1;
		int hi = lo + 1;
		int step = 1;
		while (lo < last) {
			const int cand = MIN(lo + step, last);
			if (shortcut_ok(i, cand)) {
				lo = cand;
				hi = lo + 1;
				step *= 2;
			} else {
				hi = cand;
				break;
			}
		}
		while (hi - lo > 1) {
			const int mid = (lo + hi) / 2;
			if (shortcut_ok(i, mid)) {
				lo = mid;
			} else {
				hi = mid;
			}
		}
		out.append(points[lo]);
		i = lo;
	}
	return out;
}
