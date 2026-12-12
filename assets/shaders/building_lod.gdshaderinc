// Which LOD draws a building (TASK-195a, BuildingLod - src/presentation/buildings/building_lod.gd
// is the GDScript twin; its SHADER_FUNCTIONS is the text below and a test compares them). Included
// by the three building shaders (building_lod0 / building_lod1 / building_far), each of which draws
// a building only where building_lod_drawn returns its own LOD: the wanted LOD from the main
// camera's distance `d` to the building's anchor with the building's own `phase` in the hand-over
// band, moved to the next coarser LOD where the wanted tile is not built (`mask`: bit 1 the LOD0
// tile, bit 2 the LOD1 tile), small buildings dropped by the silhouette beyond the mid range.

// near, mid, far from, far to (world units; BuildingLod.ranges).
uniform vec4 building_lod_ranges = vec4(2.77, 13.86, 31.18, 34.64);
// Half width of the hand-over band as a share of its range (BuildingLod.BAND_SHARE).
uniform float building_band_share = 0.1;

int building_lod_wanted(float d, float phase) {
	float k = 1.0 + building_band_share * (2.0 * phase - 1.0);
	if (d < building_lod_ranges.x * k) {
		return 0;
	}
	if (d < building_lod_ranges.y * k) {
		return 1;
	}
	if (d < mix(building_lod_ranges.z, building_lod_ranges.w, phase)) {
		return 2;
	}
	return 3;
}

int building_lod_drawn(float d, float phase, int mask, bool small) {
	int lod = building_lod_wanted(d, phase);
	if (lod == 0 && (mask & 1) == 0) {
		lod = 1;
	}
	if (lod == 1 && (mask & 2) == 0) {
		lod = 2;
	}
	if (lod == 2 && small && d >= building_lod_ranges.y) {
		lod = 3;
	}
	return lod;
}
