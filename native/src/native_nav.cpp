#include "native_nav.h"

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

Dictionary NativeNav::search_area(
		int p_start, int p_budget, const PackedVector3Array &p_obstacles) const {
	Dictionary result;
	ERR_FAIL_COND_V(p_start < 0 || p_start >= width * height || straight <= 0, result);
	ERR_FAIL_COND_V(p_budget < 0 || p_budget >= UNREACHED, result);
	// The block of cells the budget can reach; one cell more on each side unless the grid ends
	// there, and the grid's outer ring is closed: no reached cell lies on the block's edge.
	const int r = MIN(p_budget / (straight * min_cost) + 1, MAX(width, height));
	const int sy = p_start / width;
	const int sx = p_start - sy * width;
	const int x0 = MAX(0, sx - r);
	const int y0 = MAX(0, sy - r);
	const int bw = MIN(width - 1, sx + r) - x0 + 1;
	const int bh = MIN(height - 1, sy + r) - y0 + 1;
	const size_t n = size_t(bw) * bh;
	ERR_FAIL_COND_V(sx == 0 || sy == 0 || sx == width - 1 || sy == height - 1, result);

	std::vector<int32_t> q(n);
	std::vector<uint8_t> wet(n);
	const int32_t *cost_from = cost.ptr();
	const uint8_t *river_from = river.ptr();
	for (int y = 0; y < bh; y++) {
		memcpy(&q[size_t(y) * bw], cost_from + size_t(y0 + y) * width + x0, bw * sizeof(int32_t));
		memcpy(&wet[size_t(y) * bw], river_from + size_t(y0 + y) * width + x0, bw);
	}
	const int start = (sy - y0) * bw + (sx - x0);
	// NavGrid._query_costs: cells overlapping a circle are closed, the start stays open.
	for (int64_t k = 0; k < p_obstacles.size(); k++) {
		const Vector3 circle = p_obstacles[k];
		const Vector2 c(circle.x, circle.y);
		const double cr = circle.z;
		const int cx0 = MAX(x0, int(std::floor((double(c.x) - cr - origin.x) / cell_size)));
		const int cx1 = MIN(x0 + bw - 1, int(std::floor((double(c.x) + cr - origin.x) / cell_size)));
		const int cy0 = MAX(y0, int(std::floor((double(c.y) - cr - origin.y) / cell_size)));
		const int cy1 = MIN(y0 + bh - 1, int(std::floor((double(c.y) + cr - origin.y) / cell_size)));
		const Vector2 side(cell_size, cell_size);
		for (int y = cy0; y <= cy1; y++) {
			for (int x = cx0; x <= cx1; x++) {
				const Vector2 lo = origin + Vector2(x, y) * real_t(cell_size);
				const Vector2 nearest = c.clamp(lo, lo + side);
				if (double(nearest.distance_to(c)) < cr) {
					q[size_t(y - y0) * bw + (x - x0)] = 0;
				}
			}
		}
	}
	q[start] = cost_from[p_start];

	// NavGrid._search: Dijkstra with the same binary heap, so equal costs settle in the same order.
	std::vector<int32_t> dist(n, UNREACHED);
	std::vector<int32_t> parent(n, 0);
	std::vector<int32_t> order;
	std::vector<Entry> heap;
	heap.reserve(4096);
	order.reserve(n / 2);
	const int offsets[8] = { 1, -1, bw, -bw, bw + 1, bw - 1, -bw + 1, -bw - 1 };
	dist[start] = 0;
	parent[start] = -1;
	heap.push_back({ 0, start });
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
