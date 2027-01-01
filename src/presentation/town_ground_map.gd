class_name TownGroundMap
extends RefCounted
## The town ground of a battle (TASK-274a TownGround, ADR 0048) as the terrain material reads it
## (TASK-274e, terrain_material.gdshaderinc town_*): one R8 texture with the ground class of every
## 4 m cell over the settlements of the map, its off-map margin and the backdrop ring. The shader
## takes the four nearest cells of a pixel, so a border between two classes is a soft, slightly
## wandering line instead of 4 m stairs; `lookup` is the GDScript twin. The look of a class is
## TownLookSettings (data/map/town_look.tres).
## Made on a worker thread (`of_theatre`), read-only after it; `apply` on the main thread.
## Usage: TownGroundMap.apply(terrain_material, map)  (null switches the town ground off)

const CELL_M := TownData.CELL_M
## Cells per side of a texel of `near`.
const NEAR_CELLS := 8
## The second noise of the wandering borders reads this far away (metres / wave).
const WARP_SHIFT := Vector2(31.7, 11.3)
## `lay_lawn_to_walls`: the zones whose houses stand on lawn, and the step from slabs to lawn.
const LAWN_ZONES: Array[int] = [
	TownGroundRules.Zone.BLOCK_ESTATE, TownGroundRules.Zone.DETACHED_HOUSES
]
const LAWN_STEP := TownGroundRules.Ground.LAWN - TownGroundRules.Ground.SLABS

## The classes (R8, TownGroundRules.Ground, row 0 north); its north-west corner in world units.
var image: Image
var origin := Vector2.ZERO
var metres_per_unit := 1.0
## Where it was read from (the zones and areas for TownPaving, TASK-274b); null for a map made of an
## image.
var ground: TownGround
## 255 per 32 m square with any town ground, else 0 (R8): read with a linear filter it is 0 only
## farther than half a square from every class, where the shader stops after this one fetch.
var near: Image
var _bytes := PackedByteArray()
var _size := Vector2i.ZERO
var _texture: ImageTexture
## The classes the terrain draws where they differ from `image` (`lay_lawn_to_walls`), or null.
var _drawn: Image
var _near_texture: ImageTexture


## The town ground under the cut of `theatre` (the battle map, its margin and the ring) in the
## map's world frame; null without a theatre layer or without a settlement. Reads the layer: one
## thread at a time.
static func of_theatre(theatre: TheatreMargin) -> TownGroundMap:
	if theatre == null:
		return null
	return of_ground(theatre.town_ground(), theatre.layer.metres_per_world_unit())


## `ground` (metres of the map's frame) as a map in world units; null without town ground.
static func of_ground(ground: TownGround, units_m: float) -> TownGroundMap:
	var blocks := ground.blocks()
	if blocks.is_empty():
		return null
	var bounds := Rect2i(blocks[0], Vector2i.ONE)
	for block in blocks:
		bounds = bounds.merge(Rect2i(block, Vector2i.ONE))
	var side := TownData.BLOCK_CELLS
	var size := bounds.size * side
	var classes := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
	var whole := Rect2i(0, 0, side, side)
	for block in blocks:
		var part := Image.create_from_data(
			side, side, false, Image.FORMAT_R8, ground.block_classes(block)
		)
		classes.blit_rect(part, whole, (block - bounds.position) * side)
	var marks := Image.create_empty(
		size.x / NEAR_CELLS, size.y / NEAR_CELLS, false, Image.FORMAT_R8
	)
	for block in blocks:
		var part := near_image(ground.block_classes(block), Vector2i(side, side))
		marks.blit_rect(
			part,
			Rect2i(Vector2i.ZERO, part.get_size()),
			(block - bounds.position) * part.get_size()
		)
	var result := from_image(
		classes, ground.block_rect(bounds.position).position / units_m, units_m, marks
	)
	result.ground = ground
	return result


## `marks`: near_image of `classes` when the caller has it.
static func from_image(
	classes: Image, corner: Vector2, units_m: float, marks: Image = null
) -> TownGroundMap:
	var result := TownGroundMap.new()
	result.image = classes
	result.origin = corner
	result.metres_per_unit = units_m
	result._bytes = classes.get_data()
	result._size = classes.get_size()
	result.near = marks if marks != null else near_image(result._bytes, result._size)
	return result


## `near` of the class bytes `cells` (`cells_size` a multiple of 8 wide in the game; the rest of a
## narrower row counts as town ground).
static func near_image(cells: PackedByteArray, cells_size: Vector2i) -> Image:
	var count := Vector2i((Vector2(cells_size) / NEAR_CELLS).ceil())
	var marks := PackedByteArray()
	marks.resize(count.x * count.y)
	@warning_ignore("integer_division")
	var whole := cells_size.x / NEAR_CELLS
	for y in count.y:
		var last := mini((y + 1) * NEAR_CELLS, cells_size.y)
		for x in count.x:
			var found := 1 if x >= whole else 0
			for row in range(y * NEAR_CELLS, last):
				if found != 0:
					break
				found = cells.decode_u64(row * cells_size.x + x * NEAR_CELLS)
			if found != 0:
				marks[y * count.x + x] = 255
	return Image.create_from_data(count.x, count.y, false, Image.FORMAT_R8, marks)


func size() -> Vector2i:
	return _size


## The class of cell (x, y); 0 outside.
func cell(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= _size.x or y >= _size.y:
		return 0
	return _bytes[y * _size.x + x]


## Erases the field parcels under the hard ground (classes 1 .. TownLookSettings.HARD_LAST): no crop
## is drawn or stands on a car park or a paved yard. Every pixel a hard cell touches goes. Part of
## the parcel bake's worker job (MapView), before anything reads `parcels`.
func clear_parcels(parcels: ParcelMap) -> void:
	if parcels == null:
		return
	var whole := Rect2i(Vector2i.ZERO, parcels.size_px())
	var mpp := parcels.metres_per_pixel
	var corner := origin * metres_per_unit - parcels.origin_m
	# The squares of `near` over the parcels.
	var cell_m := TownData.CELL_M
	var square := cell_m * NEAR_CELLS
	var first := Vector2i((-corner / square).floor())
	var end := Vector2i(((Vector2(whole.size) * mpp - corner) / square).ceil())
	var squares := Rect2i(first, end - first).intersection(Rect2i(Vector2i.ZERO, near.get_size()))
	for cells in _hard_rects(squares):
		var area := Rect2(corner + Vector2(cells.position) * cell_m, Vector2(cells.size) * cell_m)
		var from := Vector2i((area.position / mpp).floor())
		var to := Vector2i((area.end / mpp).ceil())
		var pixels := Rect2i(from, to - from).intersection(whole)
		if pixels.has_area():
			parcels.image.fill_rect(pixels, Color.BLACK)


## Erases the fields that fill the open land (RealParcels.is_open_land) from the parks, lawns and
## rough grass of the towns: no wheat between the blocks. One look per land-cover cell a field may
## show on; at the edge of a village the noisy outline of the cover ends the field.
func clear_open_fields(parcels: ParcelMap) -> void:
	if parcels == null or parcels.look == null or not RealParcels.is_open_land(parcels):
		return
	var cover := parcels.look.cover
	var kinds := cover.cells()
	var marks := near.get_data()
	var side := cover.cell_size * metres_per_unit / parcels.metres_per_pixel
	var pixels := ceili(side) + 1
	for y in cover.height:
		for x in cover.width:
			if (CoverLook.PARCEL_KINDS_MASK >> kinds[y * cover.width + x]) & 1 == 0:
				continue
			var at := cover.origin + Vector2(x, y) * cover.cell_size
			var c := Vector2i(((at - origin) * metres_per_unit / TownData.CELL_M).floor())
			if c.x < 0 or c.y < 0 or c.x >= _size.x or c.y >= _size.y:
				continue
			if marks[c.y / NEAR_CELLS * near.get_width() + c.x / NEAR_CELLS] == 0:
				continue
			if _bytes[c.y * _size.x + c.x] == 0:
				continue
			var corner := (at * metres_per_unit - parcels.origin_m) / parcels.metres_per_pixel
			var from := Vector2i((corner - Vector2.ONE * side * 0.5).floor())
			parcels.image.fill_rect(Rect2i(from, Vector2i(pixels, pixels)), Color.BLACK)


## The hard cells in the `squares` of `near` as rectangles of cells. Looks at the squares with town
## ground alone, eight cells at a time.
func _hard_rects(squares: Rect2i) -> Array[Rect2i]:
	var rects: Array[Rect2i] = []
	var marks := near.get_data()
	var across := near.get_width()
	for square_y in range(squares.position.y, squares.end.y):
		var first := square_y * NEAR_CELLS
		var last := mini(first + NEAR_CELLS, _size.y)
		for square_x in range(squares.position.x, squares.end.x):
			if marks[square_y * across + square_x] == 0:
				continue
			# Rows with the same hard cells make one rectangle per run.
			var open := 0
			var since := first
			for y in range(first, last):
				var hard := hard_bytes(_word(square_x * NEAR_CELLS, y))
				if hard != open:
					_append_runs(rects, open, square_x * NEAR_CELLS, since, y)
					open = hard
					since = y
			_append_runs(rects, open, square_x * NEAR_CELLS, since, last)
	return rects


## The classes of the eight cells from (x, y) on, one per byte; 0 past the east edge.
func _word(x: int, y: int) -> int:
	if x + 8 <= _size.x:
		return _bytes.decode_u64(y * _size.x + x)
	var word := 0
	for k in _size.x - x:
		word |= _bytes[y * _size.x + x + k] << (k * 8)
	return word


## Appends the runs of ones in `hard` (hard_bytes of the cells from `x` on) for the rows `top` ..
## `end` - 1.
static func _append_runs(rects: Array[Rect2i], hard: int, x: int, top: int, end: int) -> void:
	if hard == 0:
		return
	if hard == 0x0101010101010101:
		rects.append(Rect2i(x, top, 8, end - top))
		return
	var start := -1
	for k in 9:
		var here := k < 8 and (hard >> (k * 8)) & 1 != 0
		if here and start < 0:
			start = k
		elif not here and start >= 0:
			rects.append(Rect2i(x + start, top, k - start, end - top))
			start = -1


## 1 in every byte of the eight classes `cells` that is hard ground: class 1 .. 4 plus 3 has bit 2
## set, 0 and 5 .. 8 have not.
static func hard_bytes(cells: int) -> int:
	return ((cells + 0x0303030303030303) >> 2) & 0x0101010101010101


## The class bytes, row by row (`size`).
func bytes() -> PackedByteArray:
	return _bytes


## Twin of the shader's town_lookup at world point `p` for a pixel `foot_m` metres wide: x the class
## that shows, y the class next to it, z the share of the first (0.5 .. 1). (0, 0, 1) off the towns.
func lookup(p: Vector2, look: TownLookSettings, foot_m := 0.0) -> Vector3:
	var m := (p - origin) * metres_per_unit
	var g := m / CELL_M
	if g.x < 0.0 or g.y < 0.0 or g.x > _size.x or g.y > _size.y:
		return Vector3(0, 0, 1)
	if _quad(Vector2i((g - Vector2(0.5, 0.5)).floor())) == Vector4i.ZERO:
		return Vector3(0, 0, 1)
	var q := m / look.warp_wave_m
	var wander := Vector2(value_noise(q), value_noise(q + WARP_SHIFT)) * 2.0 - Vector2.ONE
	g += wander * look.warp_m * sqrt(0.5) / CELL_M - Vector2(0.5, 0.5)
	var c := _quad(Vector2i(g.floor()))
	var f := g - g.floor()
	var w := Vector4((1.0 - f.x) * (1.0 - f.y), f.x * (1.0 - f.y), (1.0 - f.x) * f.y, f.x * f.y)
	for k in 4:
		w[k] *= look.trodden_weight if c[k] == TownLookSettings.TRODDEN else 1.0
	var first := 0
	var first_w := -1.0
	var second := 0
	var second_w := 0.0
	for pass_index in 2:
		for i in 4:
			var sum := 0.0
			for k in 4:
				sum += w[k] if c[k] == c[i] else 0.0
			if pass_index == 0 and sum > first_w:
				first = c[i]
				first_w = sum
			elif pass_index == 1 and c[i] != first and sum > second_w:
				second = c[i]
				second_w = sum
	if second_w <= 0.0:
		return Vector3(first, first, 1)
	var width := minf(maxf(look.border_m(first, second), foot_m), CELL_M)
	var t := clampf((first_w - second_w) * CELL_M / width, 0.0, 1.0)
	return Vector3(first, second, 0.5 + 0.5 * t)


func _quad(at: Vector2i) -> Vector4i:
	return Vector4i(
		cell(at.x, at.y), cell(at.x + 1, at.y), cell(at.x, at.y + 1), cell(at.x + 1, at.y + 1)
	)


## Twin of the material's hash12 / value_noise.
static func value_noise(p: Vector2) -> float:
	var i := p.floor()
	var f := p - i
	var u := f * f * (Vector2(3, 3) - 2.0 * f)
	return lerpf(
		lerpf(_hash(i), _hash(i + Vector2(1, 0)), u.x),
		lerpf(_hash(i + Vector2(0, 1)), _hash(i + Vector2(1, 1)), u.x),
		u.y
	)


static func _hash(p: Vector2) -> float:
	var q := (Vector3(p.x, p.y, p.x) * 0.1031).posmod(1.0)
	q += Vector3.ONE * q.dot(Vector3(q.y, q.z, q.x) + Vector3.ONE * 33.33)
	return fposmod((q.x + q.y) * q.z, 1.0)


func texture() -> ImageTexture:
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	return _texture


## The ground of the battle look (TASK-317d): the slabs the bake lays 4 m (2 m) wide around the
## buildings of block estates and detached houses become lawn, because the paved strip along the
## walls (SceneParts) is there instead. Paved squares and paths stay (their OSM polygons), other
## zones too: their yards are paved. Only the picture of the terrain changes: every reader of the
## classes (plants, fields, streets) and LOW see `image`. Any thread, before `apply`; needs
## `ground`.
func lay_lawn_to_walls() -> void:
	if ground == null:
		return
	var classes := _bytes.duplicate()
	var side := TownData.BLOCK_CELLS
	var blocks := ground.blocks()
	for block in blocks:
		var zones := ground.block_zones(block)
		var first := Vector2i(
			(
				(
					(ground.block_rect(block).position / metres_per_unit - origin)
					* metres_per_unit
					/ CELL_M
				)
				. round()
			)
		)
		for zy in TownData.BLOCK_ZONES:
			for zx in TownData.BLOCK_ZONES:
				var zone := int(zones[zy * TownData.BLOCK_ZONES + zx])
				if not LAWN_ZONES.has(zone):
					continue
				for y in 8:
					var at := (first.y + zy * 8 + y) * _size.x + first.x + zx * 8
					var word := classes.decode_u64(at)
					var other := word ^ (TownGroundRules.Ground.SLABS * 0x0101010101010101)
					other |= other >> 2
					other |= other >> 1
					var slabs := ~other & 0x0101010101010101
					if slabs != 0:
						# 2 -> 5 in the bytes that are slabs.
						classes.encode_u64(at, word + slabs * LAWN_STEP)
	_keep_paved_areas(classes)
	_drawn = Image.create_from_data(_size.x, _size.y, false, Image.FORMAT_R8, classes)


## Gives the cells of `classes` inside the paved OSM polygons their slabs back.
func _keep_paved_areas(classes: PackedByteArray) -> void:
	var rules := TownGroundRules.shipped()
	for area in ground.areas():
		var ground_class := int(rules.area_classes[area.kind])
		if ground_class != 0 and area.surface != 0:
			ground_class = int(rules.surface_classes[area.surface])
		if ground_class != TownGroundRules.Ground.SLABS:
			continue
		var box := area.bounds()
		var corner := origin * metres_per_unit
		var from := Vector2i(((box.position - corner) / CELL_M).floor()).max(Vector2i.ZERO)
		var to := Vector2i(((box.end - corner) / CELL_M).ceil()).min(_size)
		for y in range(from.y, to.y):
			for x in range(from.x, to.x):
				var at := y * _size.x + x
				if classes[at] == _bytes[at]:
					continue
				var p := corner + (Vector2(x, y) + Vector2(0.5, 0.5)) * CELL_M
				var inside := false
				for ring in area.rings:
					if Geometry2D.is_point_in_polygon(p, ring):
						inside = not inside
				if inside:
					classes[at] = _bytes[at]


## The classes as the terrain draws them: `image`, or lay_lawn_to_walls' picture.
func drawn() -> Image:
	return _drawn if _drawn != null else image


func near_texture() -> ImageTexture:
	if _near_texture == null:
		_near_texture = ImageTexture.create_from_image(near)
	return _near_texture


## Makes the border between paving and grass `paving_m` metres wide instead (SceneLook).
static func set_edges(material: ShaderMaterial, paving_m: float) -> void:
	var edges: Variant = material.get_shader_parameter(&"town_edge_m")
	if edges is Vector4:
		var e: Vector4 = edges
		material.set_shader_parameter(&"town_edge_m", Vector4(paving_m, e.y, e.z, e.w))


## Gives the terrain material the town ground `map` and the look of its classes, or switches it off
## (null: the shader skips it, the ground renders as before). `averages`: the mean linear colour of
## every packed ground texture (TerrainTextures.arrays "average_colors").
static func apply(material: ShaderMaterial, map: TownGroundMap, averages: Array[Color]) -> void:
	material.set_shader_parameter(&"town_on", map != null)
	if map == null:
		return
	var look := TownLookSettings.shipped()
	var classes := (
		map.texture() if map._drawn == null else ImageTexture.create_from_image(map._drawn)
	)
	material.set_shader_parameter(&"town_classes", classes)
	material.set_shader_parameter(&"town_near", map.near_texture())
	material.set_shader_parameter(&"town_origin", map.origin)
	material.set_shader_parameter(&"metres_per_unit", map.metres_per_unit)
	var tables := class_tables(look, averages)
	for key: StringName in tables:
		material.set_shader_parameter(key, tables[key])
	var edges := Vector4(look.edge_m, look.soft_edge_m, look.trodden_edge_m, look.trodden_weight)
	material.set_shader_parameter(&"town_edge_m", edges)
	material.set_shader_parameter(&"town_warp", Vector2(look.warp_m, 1.0 / look.warp_wave_m))


## The per-class shader arrays of `look`.
static func class_tables(look: TownLookSettings, averages: Array[Color]) -> Dictionary:
	var layers := PackedVector2Array()
	var tints := PackedVector3Array()
	var mix_tints := PackedVector3Array()
	var scales := PackedVector4Array()
	var shows := PackedVector3Array()
	for i in look.layers.size():
		var first := TerrainTextures.FOLDERS.find(look.layers[i])
		var second := TerrainTextures.FOLDERS.find(look.mix_layers[i])
		layers.append(Vector2(maxi(first, 0), second))
		tints.append(_tint(look.colours[i], first, averages))
		mix_tints.append(_tint(look.mix_colours[i], second, averages))
		var mixed := second >= 0
		scales.append(
			Vector4(
				1.0 / maxf(look.repeat_m[i], 0.01),
				1.0 / look.mix_repeat_m[i] if mixed else 1.0,
				1.0 / look.mix_cell_m[i] if mixed else 1.0,
				1.0 - look.mix_share[i]
			)
		)
		shows.append(Vector3(look.mottle[i], look.detail[i], look.grass[i]))
	return {
		&"town_layers": layers,
		&"town_tint": tints,
		&"town_mix_tint": mix_tints,
		&"town_scale": scales,
		&"town_shows": shows,
	}


## The linear factor that brings ground texture `folder` to the mean colour `wanted` (sRGB).
static func _tint(wanted: Color, folder: int, averages: Array[Color]) -> Vector3:
	if folder < 0:
		return Vector3.ONE
	var mean := averages[folder]
	var base := Vector3.ONE
	if folder < TerrainTextures.LAYERS.size() * 2:
		# The averages of the terrain's own layers carry their tint.
		base = LookPreset.layer_tints(TerrainGround.LAYER_TINTS)[
			folder % TerrainTextures.LAYERS.size()
		]
	var c := wanted.srgb_to_linear()
	return Vector3(
		c.r * base.x / maxf(mean.r, 1e-4),
		c.g * base.y / maxf(mean.g, 1e-4),
		c.b * base.z / maxf(mean.b, 1e-4)
	)
