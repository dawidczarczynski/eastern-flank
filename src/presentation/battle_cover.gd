class_name BattleCover
extends RefCounted
## The land cover (TASK-108g, LandCover) under a battle the view is about to build: the battle's
## map (BattleSetup.map_id / map_region, or the map of a named scenario) with a margin wide
## enough for the off-map margin and the backdrop ring around the playable mesh, so they continue
## the real land cover beyond the cut. Generated maps get LandCover's fallback (no raster: the
## view keeps its hex-type look). Read-only; GameState does not know its map id, so the view
## asks here.

## World units of land cover around the cut: MapView's off-map margin, its backdrop ring and a
## little more for the backdrop scatter.
const MARGIN := MapView.EXTENT + MapView.BACKDROP_WIDTH + 2.0

## "map id region" -> TheatreMargin (or null) of theatre_for_battle.
static var _theatres: Dictionary = {}


## The cover of the battle of `setup` (when set) or of the scenario `scenario_name` (seed
## `seed_value`) whose rules grid is `grid`. Never null.
static func for_battle(
	setup: BattleSetup, scenario_name: String, seed_value: int, grid: HexGrid
) -> LandCover:
	var where := battle_map(setup, scenario_name, seed_value)
	return LandCover.for_map(where[0], where[1], grid, MARGIN)


## The real land beyond the battle's map (TASK-204, TheatreMargin: the theatre layer's DEM, land
## cover and colour around it, MARGIN wide; MapView.build continues its rasters with it on a
## worker); null on maps no layer holds.
## Kept per map and region.
static func theatre_for_battle(
	setup: BattleSetup, scenario_name: String, seed_value: int
) -> TheatreMargin:
	var where := battle_map(setup, scenario_name, seed_value)
	if String(where[0]) == "":
		return null
	var key := "%s %s" % [where[0], where[1]]
	if not _theatres.has(key):
		var layer := TacticalLayer.find(where[0])
		if layer != null:
			_theatres[key] = TheatreMargin.for_cut(layer, where[1], MARGIN)
		else:
			_theatres[key] = TheatreMargin.for_imported(ImportedMap.find(where[0]), MARGIN)
	return _theatres[key]


## The satellite colour layer (TASK-192b, SatelliteColour) of the same battle and margin; null
## when its map has none.
static func colour_for_battle(
	setup: BattleSetup, scenario_name: String, seed_value: int
) -> SatelliteColour:
	var where := battle_map(setup, scenario_name, seed_value)
	return SatelliteColour.for_map(where[0], where[1], MARGIN)


## colour_for_battle made on a worker (TASK-275e; `threads` false: at once). A tactical layer's
## pixels are read on the worker, which must then be the only reader of that layer (its chunk
## caches take no lock) until the job is joined: the lazy layer reads of the battle's `grid` – its
## water and roads – are made here first on the calling thread, and MapView.build joins the job
## before the land beyond the map reads the layer; the buildings' source is opened here too. An
## imported map's whole raster needs no worker. `ring` (TASK-226b, the view draws the water past
## the map edge): the grid's MapRing is made here first too, so MapView.build can start the water
## terrain over the ring on a worker while the colour is read.
static func colour_job(
	setup: BattleSetup,
	scenario_name: String,
	seed_value: int,
	grid: HexGrid,
	threads: bool,
	ring := false
) -> WorkerJob:
	var where := battle_map(setup, scenario_name, seed_value)
	var layer := TacticalLayer.find(where[0])
	if layer == null:
		var made := SatelliteColour.for_map(where[0], where[1], MARGIN)
		return WorkerJob.start(func() -> SatelliteColour: return made, false, "Colour")
	grid.water()
	grid.roads()
	grid.open_buildings()  # they are gathered on another worker (RoadCourses.start)
	if ring:
		grid.ring()
	var region: Rect2i = where[1]
	return WorkerJob.start(
		func() -> SatelliteColour: return SatelliteColour.from_layer(layer, region, MARGIN),
		threads,
		"Colour"
	)


## The real field parcels (TASK-215b, RealParcels) of the battle's imported map; a tactical layer
## has no parcel polygons, its open land is filled with fields (TASK-350). Null without a map.
static func parcels_for_battle(
	setup: BattleSetup, scenario_name: String, seed_value: int
) -> RealParcels:
	var where := battle_map(setup, scenario_name, seed_value)
	if String(where[0]) == "":
		return null
	if TacticalLayer.find(where[0]) != null:
		return RealParcels.open_land(String(where[0]).hash() & 0x7FFFFFFF)
	return RealParcels.from_imported(ImportedMap.find(where[0]))


## The OSM tree features (TASK-199b, TreeFeatureSet) of the battle's imported map; null when the map
## has none.
static func tree_features_for_battle(
	setup: BattleSetup, scenario_name: String, seed_value: int
) -> TreeFeatureSet:
	var where := battle_map(setup, scenario_name, seed_value)
	if String(where[0]) == "":
		return null
	if TacticalLayer.find(where[0]) != null:
		return null
	return TreeFeatureSet.from_imported(ImportedMap.find(where[0]))


## [map id (StringName), map region (Rect2i)] of the battle of `setup` or of the scenario.
static func battle_map(setup: BattleSetup, scenario_name: String, seed_value: int) -> Array:
	var map_id := &""
	var region := Rect2i()
	if setup != null:
		map_id = setup.map_id
		region = setup.map_region
	elif scenario_name == "suwalki_battle":
		map_id = Scenario.SUWALKI_MAP_ID
	elif scenario_name == "contact_battle":
		var contact := Scenario.contact_battle_setup(seed_value)
		if contact != null:
			map_id = contact.map_id
			region = contact.map_region
	return [map_id, region]
