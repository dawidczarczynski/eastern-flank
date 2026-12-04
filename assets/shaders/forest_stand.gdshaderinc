// Whether a tree of the real-scale forest may stand at p (world x, z): ForestFill._stands – on the
// stand mask (`mask`, `per_unit` texels per unit from `area`.xy: the forest land cover minus the
// tile-centre clearings, roads, rivers and water) and off the field parcels (ParcelMap
// .blocks_standing: every kind but none (0) and the balk (8)). Shared by the impostors
// (forest_cell.gdshaderinc) and the canopy shell, which drops a crown where no tree stands
// (TASK-245). The compute pass forest_cells.glsl carries the same test for its own block.
#ifndef FOREST_STAND_INC
#define FOREST_STAND_INC

bool forest_stands_at(
		vec2 p, sampler2D mask, vec4 area, float per_unit, bool with_parcels, sampler2D parcel_map,
		vec2 parcel_origin_m, float parcel_metres_per_pixel, float metres_per_unit) {
	ivec2 t = ivec2(floor((p - area.xy) * per_unit));
	ivec2 size = textureSize(mask, 0);
	if (t.x < 0 || t.y < 0 || t.x >= size.x || t.y >= size.y || texelFetch(mask, t, 0).r < 0.5) {
		return false;
	}
	if (!with_parcels) {
		return true;
	}
	ivec2 q = ivec2(floor((p * metres_per_unit - parcel_origin_m) / parcel_metres_per_pixel));
	ivec2 parcel_size = textureSize(parcel_map, 0);
	if (q.x < 0 || q.y < 0 || q.x >= parcel_size.x || q.y >= parcel_size.y) {
		return true;
	}
	int kind = int(round(texelFetch(parcel_map, q, 0).r * 255.0));
	return kind == 0 || kind == 8;
}
#endif
