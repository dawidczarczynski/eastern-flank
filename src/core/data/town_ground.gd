class_name TownGround
extends RefCounted
## What the ground of the towns and villages under a battle map is (TASK-274a, ADR 0048): a
## TownGroundRules.Ground per 4 m cell and a TownGroundRules.Zone per 32 m cell, for a TacticalLayer
## cut or an imported map inside a layer. Look only: no game rule may read it.
## Points are Vector2(x east, z south) in metres from the centre of the map's tile (0, 0), as
## RegionBuildings. Cells come in blocks of 256 m on the layer's grid; a block without a settlement
## is missing (`Ground.NONE`, today's look).
## Immutable after `cut` / `for_imported`, so any thread may read it. Pure and deterministic.

## North-west corner of block (0, 0) in this map's frame.
var _origin := Vector2.ZERO
var _bounds := Rect2()
## Layer frame -> this map's frame.
var _shift := Vector2.ZERO
var _chunks: Array[TownData] = []
## Block (Vector2i) -> its 64 x 64 classes / 8 x 8 zones (PackedByteArray, row 0 north).
var _classes: Dictionary = {}
var _zones: Dictionary = {}


## The town ground of `region` of `layer` and `margin_m` around it, in the cut's frame; without any
## block for a null layer, an invalid region or a layer without town data.
static func cut(layer: TacticalLayer, region: Rect2i, margin_m: float) -> TownGround:
	if layer == null or layer.region_problem(region) != "" or layer.chunk_size <= 0:
		return TownGround.new()
	return _gather(layer, region, margin_m, -_corner_of(layer, region))


## The town ground of an imported map that lies inside a theatre layer, in the map's own frame;
## without any block when no layer holds the map.
static func for_imported(map: ImportedMap, margin_m: float) -> TownGround:
	var home := RegionBuildings.home_of(map)
	if home.is_empty():
		return TownGround.new()
	return _gather(home["layer"], home["region"], margin_m, home["shift"])


func has_data() -> bool:
	return not _classes.is_empty()


## The ground at a point; NONE off the settlements and on forest and water.
func ground_at(point: Vector2) -> TownGroundRules.Ground:
	var cell := Vector2i(((point - _origin) / TownData.CELL_M).floor())
	var block := _block_of(cell, TownData.BLOCK_CELLS)
	var classes: PackedByteArray = _classes.get(block, PackedByteArray())
	if classes.is_empty():
		return TownGroundRules.Ground.NONE
	var local := cell - block * TownData.BLOCK_CELLS
	return classes[local.y * TownData.BLOCK_CELLS + local.x] as TownGroundRules.Ground


## The town zone at a point; NONE off the settlements.
func zone_at(point: Vector2) -> TownGroundRules.Zone:
	var cell := Vector2i(((point - _origin) / TownData.ZONE_M).floor())
	var block := _block_of(cell, TownData.BLOCK_ZONES)
	var zones: PackedByteArray = _zones.get(block, PackedByteArray())
	if zones.is_empty():
		return TownGroundRules.Zone.NONE
	var local := cell - block * TownData.BLOCK_ZONES
	return zones[local.y * TownData.BLOCK_ZONES + local.x] as TownGroundRules.Zone


## The blocks with town ground, sorted by row, then column.
func blocks() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	out.assign(_classes.keys())
	out.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.y == b.y else a.y < b.y
	)
	return out


## Where a block lies, metres in this map's frame.
func block_rect(block: Vector2i) -> Rect2:
	return Rect2(
		_origin + Vector2(block) * TownData.BLOCK_M, Vector2(TownData.BLOCK_M, TownData.BLOCK_M)
	)


## The 64 x 64 ground classes of a block (row 0 north); empty when it has none.
func block_classes(block: Vector2i) -> PackedByteArray:
	return _classes.get(block, PackedByteArray())


## The 8 x 8 zones of a block (row 0 north); empty when it has none.
func block_zones(block: Vector2i) -> PackedByteArray:
	return _zones.get(block, PackedByteArray())


## The area polygons whose bounds touch the map and its margin, each once, sorted by id. Decodes the
## chunks' polygons on the first call: keep the result.
func areas() -> Array[TownArea]:
	var found := {}
	for town in _chunks:
		var counts := town.area_ring_counts
		var sizes := town.area_ring_sizes
		var points := town.area_points
		var ids := town.area_ids
		var kinds := town.area_kinds
		var surfaces := town.area_surfaces
		var ring := 0
		var point := 0
		for i in ids.size():
			var area := TownArea.new()
			area.id = ids[i]
			area.kind = kinds[i]
			area.surface = surfaces[i]
			for r in range(ring, ring + counts[i]):
				if not found.has(area.id):
					area.rings.append(
						Transform2D(0.0, _shift) * points.slice(point, point + sizes[r])
					)
				point += sizes[r]
			ring += counts[i]
			if not found.has(area.id) and area.bounds().intersects(_bounds, true):
				found[area.id] = area
	var order := found.keys()
	order.sort()
	var out: Array[TownArea] = []
	for id: int in order:
		out.append(found[id])
	return out


## OSM way ids -> true of the cycle paths (match with RoadGeometry.run_way_ids).
func cycle_ways() -> Dictionary:
	var out := {}
	for town in _chunks:
		for id in town.cycle_way_ids:
			out[id] = true
	return out


## The settlements whose centre lies on the map or its margin: {"kind": TownData.Settlement,
## "centre": Vector2, "hectares": float}.
func settlements() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for town in _chunks:
		for i in town.settlement_kinds.size():
			var centre := town.settlement_centres[i] + _shift
			if _bounds.has_point(centre):
				(
					out
					. append(
						{
							"kind": town.settlement_kinds[i],
							"centre": centre,
							"hectares": town.settlement_hectares[i],
						}
					)
				)
	return out


static func _block_of(cell: Vector2i, side: int) -> Vector2i:
	return Vector2i(floori(float(cell.x) / side), floori(float(cell.y) / side))


## Centre of the region's first tile in the layer's frame, metres.
static func _corner_of(layer: TacticalLayer, region: Rect2i) -> Vector2:
	var corner := Hex.to_world(
		MapTiles.offset_to_axial(region.position.x, region.position.y), Hex.SIZE
	)
	return Vector2(corner.x, corner.z) * layer.metres_per_world_unit()


static func _gather(
	layer: TacticalLayer, region: Rect2i, margin_m: float, shift: Vector2
) -> TownGround:
	var out := TownGround.new()
	out._shift = shift
	var m := layer.metres_per_world_unit()
	var half := Hex.SQRT3 * 0.5
	var wanted := (
		Rect2(
			_corner_of(layer, region) + Vector2(-half, -1.0) * m,
			Vector2(Hex.SQRT3 * region.size.x + half, 1.5 * (region.size.y - 1) + 2.0) * m
		)
		. grow(margin_m)
	)
	out._bounds = Rect2(wanted.position + shift, wanted.size)
	# A block belongs to the chunk of its north-west corner, up to a block beyond the hexes it covers.
	var pad := ceili((margin_m + TownData.BLOCK_M) / layer.hex_spacing_m) + 2
	var first := (region.position - Vector2i(pad, pad)).clamp(Vector2i.ZERO, Vector2i.MAX)
	var last := (region.end + Vector2i(pad, pad)).min(
		Vector2i(layer.width, layer.height) - Vector2i.ONE
	)
	@warning_ignore("integer_division")
	for cy in range(first.y / layer.chunk_size, last.y / layer.chunk_size + 1):
		@warning_ignore("integer_division")
		for cx in range(first.x / layer.chunk_size, last.x / layer.chunk_size + 1):
			var town := layer.town_chunk(Vector2i(cx, cy))
			if town == null:
				continue
			out._chunks.append(town)
			out._origin = town.grid_origin + shift
			var start := Vector2i(((wanted.position - town.grid_origin) / TownData.BLOCK_M).floor())
			var end := Vector2i(((wanted.end - town.grid_origin) / TownData.BLOCK_M).ceil())
			for block in town.blocks_in(Rect2i(start, end - start)):
				var classes := town.block_classes(block)
				if classes.is_empty():
					continue
				out._classes[block] = classes
				out._zones[block] = town.block_zones(block)
	return out
