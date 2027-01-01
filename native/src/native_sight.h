#pragma once
// The ray of TacticalLineOfSight.blocker (src/core/tactical_line_of_sight.gd) in C++ (TASK-292). The
// GDScript function is the reference: both must return exactly the same number, so the order of the
// samples and every float operation are its copies. The bounds of SightBounds only save time there;
// here the height of a block is enough. Change both together (tests/unit/test_sight_lines.gd
// compares them). Read-only after `setup`: rays of several threads may share one.

#include <cstdint>
#include <vector>

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/rect2i.hpp>
#include <godot_cpp/variant/vector2.hpp>

class NativeSight : public godot::RefCounted {
	GDCLASS(NativeSight, godot::RefCounted)

	// The metre heights of the hexes, row by row over `hexes` (axial q, r); NAN = no hex there.
	godot::Rect2i hexes;
	std::vector<double> heights;
	bool blended = false;
	double metres_per_unit = 1.0;
	// The land-cover raster and the metres standing on each of its cells' kinds.
	godot::Vector2 origin;
	double cell_size = 1.0;
	int columns = 0;
	int rows = 0;
	std::vector<uint8_t> cells;
	std::vector<double> obstacle_m;
	// The highest ground of each block of 2 ^ block_shift cells.
	int block_shift = 0;
	int block_columns = 0;
	std::vector<float> high;
	// Lines without a sample this close to an end.
	double step_m = 16.0;
	double clear_m = 0.0;

	double height_or(int p_q, int p_r, double p_fallback) const;
	double ground_at(double p_x, double p_z) const;
	bool in_bounds(const godot::Vector2 &p_at) const;

protected:
	static void _bind_methods();

public:
	void set_ground(const godot::Rect2i &p_hexes, const godot::PackedFloat64Array &p_heights,
			bool p_blended, double p_metres_per_unit);
	void set_cover(const godot::Vector2i &p_size, const godot::Vector2 &p_origin, double p_cell_size,
			const godot::PackedByteArray &p_cells, const godot::PackedFloat64Array &p_obstacle_m);
	void set_blocks(int p_shift, int p_columns, const godot::PackedFloat32Array &p_high);
	void set_rule(double p_step_m, double p_clear_m);
	double blocker(const godot::Vector2 &p_a, const godot::Vector2 &p_b, double p_start, double p_end,
			double p_first_m) const;
	// TacticalMap.ground_m_at.
	double ground_m(const godot::Vector2 &p_at) const;
	// SightLines.blocked_from: for each fixed point the metres from it where its ray to `p_to` is
	// blocked, -1 when nothing does; `p_hints` = the answers to start looking at.
	godot::PackedFloat64Array blocked_from(const godot::PackedVector2Array &p_fixed,
			const godot::PackedFloat64Array &p_eyes, const godot::PackedFloat64Array &p_hints,
			const godot::Vector2 &p_to, double p_eye) const;
};
