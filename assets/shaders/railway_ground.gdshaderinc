// Things that stand beside a track (TASK-219c, RailwayFurnitureMesh), drawn as rail.gdshader draws
// the track: in a cutting, which is not carved into the terrain, a vertex under the ground is moved up
// the view ray to where the ray enters the ground, and a fragment whose ray enters beyond the cutting's
// edge lies behind that edge. Then the pull towards the camera of the ribbons they stand on.
uniform float units_per_m = 0.0069;
uniform float pull_base = 0.0025;
uniform float pull_per_distance = 0.0037;

float railway_climb(vec3 to_camera) {
	return max(to_camera.y, 0.06);
}

// The view-space position pulled for a vertex at view-space `view`, `below` metres under the ground.
vec3 railway_pull(vec3 view, vec3 to_camera, float below, float extra) {
	float dist = max(length(to_camera), 0.001);
	float ahead = below * units_per_m / railway_climb(to_camera / dist) + pull_base + extra + pull_per_distance * dist;
	return view * (1.0 - min(ahead / dist, 0.8));
}

// Whether the near edge of the cutting hides a fragment `below` metres deep, `across` the track.
bool railway_hidden(vec3 view_dir, vec2 side, float below, float across, vec2 cut) {
	float entry = across + dot(view_dir.xz, side) / railway_climb(view_dir) * below;
	return below > 0.02 && (entry < cut.x - 0.05 || entry > cut.y + 0.05);
}
