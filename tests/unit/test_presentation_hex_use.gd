extends TestCase
## TASK-212: the battle's presentation asks for the ground at a point. Every script of
## src/presentation (the operational staff map aside) that still uses the hex code is listed here
## with why. A new file with a use fails, and so does a listed file that no longer has one.

const ROOT := "res://src/presentation"
const SKIPPED_DIR := "operational"

const TILE := "lattice data: tile terrain or elevation"
const LINKS := "lattice data: road, river and rail links"
const SEEDS := "lattice data: per-tile seeded planning, the look stays identical"
const PITCH := "lattice data: tile size and pitch constants, cut frames"
const FALLBACK := "fallback without raster: the tile types decide"
const T211 := "TASK-211: tile overlays, ranges, unit movement and marks on units"
const T213 := "TASK-213: hex code left in the battle's input, editor and debug tools"

## File (relative to ROOT, without .gd) -> why it still uses Hex / HexGrid / HexBridge.
const ALLOWED := {
	"area_tree_rules": SEEDS,
	"arena_controller": T213,
	"audio/audio_director": TILE,
	"audio/sound_planner": TILE,
	"backdrop_surface": TILE,
	"backdrop_types": FALLBACK,
	"battle_controller": T213,
	"battle_cover": TILE,
	"battle_cursor": T213,
	"bridge_site_lookup": LINKS,
	"bridge_sites": LINKS,
	"buildings/building_field": TILE,
	"damage_history": T211,
	"deployment_model": TILE,
	"feature_ribbon_planner": LINKS,
	"feature_ribbons": LINKS,
	"field_parcels": FALLBACK,
	"foliage_chunks": TILE,
	"forest_field": TILE,
	"forest_shell": TILE,
	"hedge_planner": LINKS,
	"hex_forest_mask_source": FALLBACK,
	"land_cover_forest_mask_source": TILE,
	"map_backdrop": TILE,
	"map_scale": PITCH,
	"map_view": TILE,
	"move_animation": T211,
	"orders_menu_model": T211,
	"overlay_geometry": T211,
	"rail_lines": LINKS,
	"railway_planner": LINKS,
	"railways": LINKS,
	"range_overlay_model": T211,
	"real_scale_vegetation": TILE,
	"ribbon_near_cells": LINKS,
	"ring_surface": TILE,
	"riparian_planner": LINKS,
	"river_shape": LINKS,
	"road_courses": LINKS,
	"road_drawn_widths": LINKS,
	"road_furniture_field": LINKS,
	"road_furniture_runs": LINKS,
	"road_junction_props": LINKS,
	"road_ribbon_chunks": LINKS,
	"road_ribbon_field": LINKS,
	"road_ribbons": LINKS,
	"satellite_colour": PITCH,
	"scatter_planner": SEEDS,
	"shrub_field": TILE,
	"shrub_rules": PITCH,
	"stress_battle": T213,
	"terrain_chunks": TILE,
	"terrain_panel_model": TILE,
	"theatre_margin": PITCH,
	"tree_features": TILE,
	"tree_lines": LINKS,
	"ui/battle_minimap": T211,
	"ui/scenario_preview": LINKS,
	"ui/zoom_scale": PITCH,
	"unit_popup_model": T211,
	"vegetation_masks": TILE,
	"vegetation_ranges": PITCH,
	"water_bridges": LINKS,
}


func test_only_the_listed_files_use_the_hex_code() -> void:
	# The hex classes, and TacticalMap's doors to the lattice.
	var pattern := RegEx.create_from_string(
		"\\bHex\\.|\\bHexGrid\\b|\\bHexBridge\\b|\\.hex_at\\(|\\.hex_centre\\(|\\.grid\\(\\)"
	)
	var comment := RegEx.create_from_string("(^|\\s)#.*")
	var found: Array[String] = []
	_scan(ROOT, pattern, comment, found)
	for file in found:
		assert_true(ALLOWED.has(file), "%s uses the hex code and is not on the list" % file)
	for file: String in ALLOWED:
		assert_true(found.has(file), "%s no longer uses the hex code: take it off the list" % file)


## Adds to `found` every script under `dir` with a hex use outside its comments.
func _scan(dir: String, pattern: RegEx, comment: RegEx, found: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if sub != SKIPPED_DIR:
			_scan(dir.path_join(sub), pattern, comment, found)
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() != "gd":
			continue
		var path := dir.path_join(file)
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if pattern.search(comment.sub(line, "")) != null:
				found.append(path.trim_prefix(ROOT + "/").get_basename())
				break
