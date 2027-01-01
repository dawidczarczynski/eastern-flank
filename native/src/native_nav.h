#pragma once
// The reachable-area search of NavGrid (src/core/nav_grid.gd) in C++ (TASK-298). The GDScript
// `NavGrid._search_area` is the reference: both must return exactly the same Dictionary, down to the
// order of the settled cells, so the heap, the neighbour order and every float operation are its
// copies. Change both together (tests/unit/test_nav_native.gd compares them).

#include <cstdint>
#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

class NativeNav : public godot::RefCounted {
	GDCLASS(NativeNav, godot::RefCounted)

	int width = 0;
	int height = 0;
	double cell_size = 8.0;
	godot::Vector2 origin;
	int straight = 0;
	int diagonal = 0;
	int crossing = 0;
	int min_cost = 1;
	godot::PackedInt32Array cost;
	godot::PackedByteArray river;

	// The cells x0 .. x0 + w, y0 .. y0 + h of one query: 0 = closed (NavGrid._query_costs).
	struct Block {
		int x0 = 0;
		int y0 = 0;
		int w = 0;
		int h = 0;
		std::vector<int32_t> cost;
		std::vector<uint8_t> wet;
	};
	Block block_of(int p_x0, int p_y0, int p_x1, int p_y1, int p_start,
			const godot::PackedVector3Array &p_obstacles) const;
	Block block_within(
			int p_start, int p_budget, const godot::PackedVector3Array &p_obstacles) const;
	// NavGrid._search over the block: stops once `p_goal` is settled (-1: searches everything).
	void settle(const Block &p_block, int p_start, int p_goal, int p_budget,
			std::vector<int32_t> &r_dist, std::vector<int32_t> &r_parent,
			std::vector<int32_t> &r_order) const;
	int64_t segment_cost(const godot::Vector2 &p_a, const godot::Vector2 &p_b, const Block &p_q) const;

protected:
	static void _bind_methods();

public:
	// The grid: `p_steps` = [straight, diagonal, crossing, cheapest cell cost].
	void setup(const godot::Vector2i &p_size, double p_cell_size, const godot::Vector2 &p_origin,
			const godot::PackedInt32Array &p_steps, const godot::PackedInt32Array &p_cost,
			const godot::PackedByteArray &p_river);
	// {"cells", "costs", "rect", "dist", "parent", "boundary"} as in NavArea. `p_start` is open and
	// `p_budget` in [0, NavArea.UNREACHED).
	godot::Dictionary search_area(int p_start, int p_budget,
			const godot::PackedVector3Array &p_obstacles) const;
	// The way to the cell `p_goal` in the tree of search_area without searching the rest:
	// {"chain" (cells from the start), "costs"}, empty when the budget does not reach it.
	godot::Dictionary search_path(int p_start, int p_goal, int p_budget,
			const godot::PackedVector3Array &p_obstacles) const;
	// NavGrid._smooth: string pulling over the grid path `p_points` with the costs `p_g`.
	godot::PackedVector2Array smooth(const godot::PackedVector2Array &p_points,
			const godot::PackedInt32Array &p_g, int p_start,
			const godot::PackedVector3Array &p_obstacles) const;
};
