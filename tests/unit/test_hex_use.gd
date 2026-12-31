extends TestCase
## TASK-212, TASK-213: the battle has no hexes in its rules, its input or its picture (ADR 0029).
## What stays is the lattice the importer writes the terrain data on (terrain type, elevation, road,
## river and rail links; human, 2026-12-29: a hidden grid is fine). Every script outside the
## operational layer that reads it is listed here with why. A new file with a use fails, and so does
## a listed file that no longer has one.

const ROOT := "res://src/presentation"
const SKIPPED_DIR := "operational"
const CORE := "res://src/core"
const AI := "res://src/ai"
## The hex classes themselves, and the staff map's own data.
const SKIPPED_CORE: Array[String] = ["hex", "hex_grid", "staff_map_layers"]

const TILE := "lattice data: tile terrain or elevation"
const LINKS := "lattice data: road, river and rail links"
const SEEDS := "lattice data: per-tile seeded planning, the look stays identical"
const PITCH := "lattice data: tile size and pitch constants, cut frames"
const FALLBACK := "fallback without raster: the tile types decide"
const VIEW := "hands the lattice to the map view, the backdrop and the terrain strip"
const IMPORT := "importer data: regions and chunks are cut on the lattice"
const GROUND := "lattice data: ground height, water and obstacles at a point"
const MENU := "the saved campaign's formations stand on operational hexes; drawn as points"
const PLACES := "starting places of a side, taken from tile centres"
const OPERATIONAL_PLACES := "a skirmish place is two neighbouring operational hexes"

## File (relative to ROOT, without .gd) -> why it still uses Hex / HexGrid.
const ALLOWED := {
	"area_tree_rules": SEEDS,
	"arena_controller": VIEW,
	"audio/audio_director": TILE,
	"audio/sound_planner": TILE,
	"backdrop_surface": TILE,
	"backdrop_types": FALLBACK,
	"battle_hud/battle_minimap": LINKS,
	"battle_controller": VIEW,
	"battle_cover": TILE,
	"battle_cursor": PITCH,
	"bridge_site_lookup": LINKS,
	"bridge_sites": LINKS,
	"buildings/building_field": TILE,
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
	"move_animation": PITCH,
	"ui/menu_map_data": MENU,
	"rail_lines": LINKS,
	"railway_planner": LINKS,
	"railways": LINKS,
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
	"skirmish/skirmish_map_data": PITCH,
	"stress_battle": SEEDS,
	"terrain_chunks": TILE,
	"terrain_panel_model": TILE,
	"theatre_margin": PITCH,
	"tree_features": TILE,
	"tree_lines": LINKS,
	"vegetation_masks": TILE,
	"vegetation_ranges": PITCH,
	"water_bridges": LINKS,
}

## The same for src/core and src/ai (relative to src/).
const ALLOWED_CORE := {
	"core/data/imported_map": IMPORT,
	"core/data/land_cover": FALLBACK,
	"core/data/region_buildings": IMPORT,
	"core/data/region_rails": IMPORT,
	"core/data/region_roads": IMPORT,
	"core/data/region_water": IMPORT,
	"core/data/skirmish_settings": OPERATIONAL_PLACES,
	"core/data/tactical_layer": IMPORT,
	"core/data/town_ground": IMPORT,
	"core/hex_dem": GROUND,
	"core/line_of_sight": GROUND,
	"core/map_ring": IMPORT,
	"core/map_tiler": IMPORT,
	"core/map_tiles": TILE,
	"core/nav_grid": LINKS,
	"core/render_heightfield": GROUND,
	"core/river_widths": LINKS,
	"core/scenario": PLACES,
	"core/sight_bounds": GROUND,
	"core/skirmish": PLACES,
	"core/standing_ground": GROUND,
	"core/tactical_line_of_sight": PITCH,
	"core/tactical_map": TILE,
	"core/tactical_space": PITCH,
	"core/terrain_surface": GROUND,
	"core/tree_trunks": SEEDS,
	"core/water_terrain": GROUND,
}


func test_only_the_listed_files_use_the_hex_code() -> void:
	_check(_uses(ROOT, ROOT + "/"), ALLOWED)


func test_only_the_listed_core_files_use_the_hex_code() -> void:
	var found := _uses(CORE, "res://src/")
	found.append_array(_uses(AI, "res://src/"))
	_check(found, ALLOWED_CORE)


func _check(found: Array[String], allowed: Dictionary) -> void:
	for file in found:
		assert_true(allowed.has(file), "%s uses the hex code and is not on the list" % file)
	for file: String in allowed:
		assert_true(found.has(file), "%s no longer uses the hex code: take it off the list" % file)


## The scripts under `dir` with a hex use, named relative to `root`.
func _uses(dir: String, root: String) -> Array[String]:
	# The hex classes, and TacticalMap's doors to the lattice.
	var pattern := RegEx.create_from_string(
		"\\bHex\\.|\\bHexGrid\\b|\\.hex_at\\(|\\.hex_centre\\(|\\.grid\\(\\)"
	)
	var comment := RegEx.create_from_string("(^|\\s)#.*")
	var found: Array[String] = []
	_scan(dir, root, pattern, comment, found)
	return found


## Adds to `found` every script under `dir` with a hex use outside its comments.
func _scan(dir: String, root: String, pattern: RegEx, comment: RegEx, found: Array[String]) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if sub != SKIPPED_DIR:
			_scan(dir.path_join(sub), root, pattern, comment, found)
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() != "gd" or SKIPPED_CORE.has(file.get_basename()):
			continue
		if file.begins_with("operational_"):
			continue
		var path := dir.path_join(file)
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if pattern.search(comment.sub(line, "")) != null:
				found.append(path.trim_prefix(root).get_basename())
				break
