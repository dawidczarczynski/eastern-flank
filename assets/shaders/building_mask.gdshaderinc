// Where no vegetation may stand because a building is there (TASK-195b, BuildingMask -
// src/presentation/buildings/building_mask.gd is the GDScript twin; its SHADER_FUNCTIONS is the
// text below): the footprints + 1 m as bits, 8 cells along x per R8 texel, in two windows around
// the camera - NEAR (0.5 m cells, 4 x 4 tiles of 256 m) and FAR (2 m cells dilated by one, 12 x 12
// tiles) - each tile one block of bytes, the blocks read BUILDING_MASK_WIDTH bytes a texel row, and
// a presence row after them (one texel per tile of the window, 255 when the tile is in it).
// A placing layer calls building_blocked(world_xz) before its heavy work and drops the item.
// Rects: x, z of the window's first cell (world units), cells per world unit, on (1) / off (0).
// A spatial shader reads the global uniforms (BuildingMask.register_off); a compute pass
// (SCATTER_COMPUTE, scatter_compute.gdshaderinc) declares the same names itself.
#ifndef BUILDING_MASK_INCLUDED
#define BUILDING_MASK_INCLUDED
#ifndef SCATTER_COMPUTE
global uniform sampler2D building_mask_near : filter_nearest, repeat_disable;
global uniform sampler2D building_mask_far : filter_nearest, repeat_disable;
global uniform vec4 building_mask_near_rect;
global uniform vec4 building_mask_far_rect;
#endif

const int BUILDING_MASK_NEAR_TILES = 4;
const int BUILDING_MASK_NEAR_CELLS = 512;
const int BUILDING_MASK_FAR_TILES = 12;
const int BUILDING_MASK_FAR_CELLS = 128;
const int BUILDING_MASK_WIDTH = 256;

// BuildingMask.window_bit, first part: the cell of p in a window (xy) and its tile's index in the
// window (z), or z = -1 when the window is off or does not cover p.
ivec3 building_mask_cell(vec4 rect, int tiles, int tile_cells, vec2 p) {
	if (rect.w < 0.5) {
		return ivec3(0, 0, -1);
	}
	ivec2 c = ivec2(floor((p - rect.xy) * rect.z));
	int side = tiles * tile_cells;
	if (c.x < 0 || c.y < 0 || c.x >= side || c.y >= side) {
		return ivec3(0, 0, -1);
	}
	ivec2 t = c / tile_cells;
	return ivec3(c, t.x + t.y * tiles);
}

// BuildingMask.window_texel: the texel of the cell's byte - the tiles are blocks of
// tile_cells * tile_cells / 8 bytes in window order, rows of tile_cells / 8 bytes, read
// BUILDING_MASK_WIDTH bytes a texel row.
ivec2 building_mask_texel(ivec3 c, int tile_cells) {
	ivec2 local = c.xy - (c.xy / tile_cells) * tile_cells;
	int row_bytes = tile_cells / 8;
	int at = c.z * row_bytes * tile_cells + local.y * row_bytes + local.x / 8;
	return ivec2(at % BUILDING_MASK_WIDTH, at / BUILDING_MASK_WIDTH);
}

// BuildingMask.window_size: the presence row follows the tiles' rows (texel = tile index).
ivec2 building_mask_presence(ivec3 c, int tiles, int tile_cells) {
	return ivec2(c.z, tiles * tiles * tile_cells * (tile_cells / 8) / BUILDING_MASK_WIDTH);
}

// BuildingMask.window_bit, second part: 1 blocked, 0 free, -1 the window lacks the tile.
int building_mask_bit(ivec3 c, float presence, float bits) {
	if (c.z < 0 || presence < 0.5) {
		return -1;
	}
	return (int(round(bits * 255.0)) >> (c.x % 8)) & 1;
}

// BuildingMask.window_blocked: no item stands here (a building's footprint + 1 m).
bool building_blocked(vec2 p) {
	const int NT = BUILDING_MASK_NEAR_TILES;
	const int NC = BUILDING_MASK_NEAR_CELLS;
	const int FT = BUILDING_MASK_FAR_TILES;
	const int FC = BUILDING_MASK_FAR_CELLS;
	ivec3 c = building_mask_cell(building_mask_near_rect, NT, NC, p);
	if (c.z >= 0) {
		float presence = texelFetch(building_mask_near, building_mask_presence(c, NT, NC), 0).r;
		float bits = texelFetch(building_mask_near, building_mask_texel(c, NC), 0).r;
		int bit = building_mask_bit(c, presence, bits);
		if (bit >= 0) {
			return bit == 1;
		}
	}
	c = building_mask_cell(building_mask_far_rect, FT, FC, p);
	if (c.z < 0) {
		return false;
	}
	float presence = texelFetch(building_mask_far, building_mask_presence(c, FT, FC), 0).r;
	float bits = texelFetch(building_mask_far, building_mask_texel(c, FC), 0).r;
	return building_mask_bit(c, presence, bits) == 1;
}
#endif
