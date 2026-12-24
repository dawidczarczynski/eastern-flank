#pragma once
// The reachable-area search of NavGrid (src/core/nav_grid.gd) in C++ (TASK-298). The GDScript
// `NavGrid._search_area` is the reference: both must return exactly the same Dictionary, down to the
// order of the settled cells, so the heap, the neighbour order and every float operation are its
// copies. Change both together (tests/unit/test_nav_native.gd compares them).

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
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
};
