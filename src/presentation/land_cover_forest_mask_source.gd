class_name LandCoverForestMaskSource
extends HexForestMaskSource
## The ForestMaskSource of a map with a land-cover raster (TASK-108g, ADR 0028; replaces the
## transitional HexForestMaskSource there): forest where the raster's forest cover lies, with
## CoverLook's noisy soft outline, so forest edges follow the real ones and never a hex edge.
## The forest mask is evaluated on a coarse lattice of about one raster cell (CoverLook's soft
## value, short-cut inside and outside the forest) and resized bilinearly to the requested
## resolution, so its 0.5 level – the one ForestFill and forest_impostor.gdshader cut at – is a
## smooth curve, at a fraction of the cost of a per-texel test. The keep-off mask is the parent's:
## a clearing at every tile centre on forest, roads and rivers near forest, and the real water
## (the parent's `water`). No hex type read.

## Raster cells per side of a block of _forest_blocks.
const FOREST_BLOCK := 8
const NEAR_STEPS: Array[float] = [0.0, 0.5, 1.0]

## TASK-275g: test and paint the road and river keep-off as one MaskSegmentPainter batch (the same
## bytes): a compute pass once MaskSegmentPainter.available() started its GPU thread, else its CPU
## rule; set on the main thread.
var gpu := false

var _look: CoverLook


func _init(
	look: CoverLook,
	clearing_units: float = 0.0,
	water_network: WaterNetwork = null,
	margin_units: float = 0.0
) -> void:
	super(clearing_units, water_network, margin_units)
	_look = look


func build(map: TacticalMap, area: Rect2, per_unit: float) -> Dictionary:
	var grid := map.grid()
	var size := ForestMaskSource.mask_size(area, per_unit)
	var blocks := _forest_blocks()
	var forest := _forest_cover(area, size, blocks)
	var keep_off := PackedByteArray()
	keep_off.resize(size.x * size.y)
	if clearing > 0.0:
		for c in grid.coords():
			var w := Hex.to_world(c, Hex.SIZE)
			if _look.forest_weight(w.x, w.z) > 0.0:
				HexForestMaskSource._disc(
					keep_off, size, Vector2(w.x, w.z), clearing, area, per_unit
				)
	if FeatureRibbonPlanner.has_features(grid):
		var painter := MaskSegmentPainter.new(area, per_unit, size) if gpu else null
		if painter != null:
			# The GPU tests every segment against the forest itself (the same rule).
			painter.set_forest_filter(_look, _near_forest_cover.bind(blocks))
		for kind: FeatureRibbonPlanner.Kind in [
			FeatureRibbonPlanner.Kind.ROAD,
			FeatureRibbonPlanner.Kind.RIVER,
			FeatureRibbonPlanner.Kind.RAIL
		]:
			var lines := FeatureRibbonPlanner.lines(grid, kind)
			var halves := FeatureRibbonPlanner.half_widths(grid, kind)
			var reach_extra := FeatureRibbonPlanner.clearance(kind)
			for n in lines.size():
				var line: PackedVector2Array = lines[n]
				var widths: PackedFloat32Array = halves[n]
				for k in line.size() - 1:
					var reach := maxf(widths[k], widths[k + 1]) + reach_extra
					if painter != null:
						painter.add_segment(line[k], line[k + 1], reach, 255, reach, 0)
						continue
					if _near_forest_cover(line[k], line[k + 1], blocks):
						HexForestMaskSource._segment(
							keep_off, size, line[k], line[k + 1], reach, area, per_unit
						)
		if painter != null:
			keep_off = painter.paint(keep_off)
	_keep_off_water(keep_off, size, area, per_unit)
	return {
		"forest": forest,
		"keep_off": Image.create_from_data(size.x, size.y, false, Image.FORMAT_L8, keep_off),
	}


## The forest mask (L8, `size` texels over `area`): CoverLook.forest_value on a lattice of about
## one raster cell, resized bilinearly.
func _forest_cover(area: Rect2, size: Vector2i, blocks_in := PackedByteArray()) -> Image:
	var cell := _look.cover.cell_size
	var coarse := Vector2i(
		clampi(ceili(area.size.x / cell), 1, size.x), clampi(ceili(area.size.y / cell), 1, size.y)
	)
	var step := area.size / Vector2(coarse)
	var bytes := PackedByteArray()
	bytes.resize(coarse.x * coarse.y)
	# TASK-275g: only the lattice points near a forest cell are evaluated; elsewhere forest_value
	# is exactly 0 (no forest cell among its four bilinear cells), the byte stays 0.
	var cover := _look.cover
	var blocks := _forest_blocks() if blocks_in.is_empty() else blocks_in
	var stride := ceili(float(cover.width) / FOREST_BLOCK)
	var block_rows := ceili(float(cover.height) / FOREST_BLOCK)
	var inverse := 1.0 / cover.cell_size
	# The lattice columns grouped by the block column of their cell: [block, first i, last i].
	var runs: Array[PackedInt32Array] = []
	for i in coarse.x:
		var x := area.position.x + (i + 0.5) * step.x
		var block := (
			clampi(floori((x - cover.origin.x) * inverse), 0, cover.width - 1) / FOREST_BLOCK
		)
		if runs.is_empty() or runs[-1][0] != block:
			runs.append(PackedInt32Array([block, i, i]))
		else:
			runs[-1][2] = i
	var near := PackedByteArray()
	near.resize(stride)
	for j in coarse.y:
		var z := area.position.y + (j + 0.5) * step.y
		var cell_row := clampi(floori((z - cover.origin.y) * inverse), 0, cover.height - 1)
		# Block rows of the cells one above to two below (the bilinear pair and a margin), then
		# dilated by a block column to each side.
		near.fill(0)
		var any := false
		for by in range(
			maxi(cell_row - 1, 0) / FOREST_BLOCK,
			mini(cell_row + 2, cover.height - 1) / FOREST_BLOCK + 1
		):
			if by >= block_rows:
				break
			for bx in stride:
				if blocks[by * stride + bx] != 0:
					near[bx] = 1
					any = true
		if not any:
			continue
		for run in runs:
			var bx := run[0]
			if (
				near[bx] == 0
				and (bx == 0 or near[bx - 1] == 0)
				and (bx + 1 >= stride or near[bx + 1] == 0)
			):
				continue
			for i in range(run[1], run[2] + 1):
				var x := area.position.x + (i + 0.5) * step.x
				bytes[j * coarse.x + i] = clampi(roundi(_look.forest_value(x, z) * 255.0), 0, 255)
	var image := Image.create_from_data(coarse.x, coarse.y, false, Image.FORMAT_L8, bytes)
	if coarse != size:
		image.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	return image


## TASK-275g: 1 per FOREST_BLOCK x FOREST_BLOCK block of raster cells that holds a forest cell
## (a cheap exact "no" before _near_forest_cover's 15 cover reads).
func _forest_blocks() -> PackedByteArray:
	var cover := _look.cover
	var stride := ceili(float(cover.width) / FOREST_BLOCK)
	var blocks := PackedByteArray()
	blocks.resize(stride * ceili(float(cover.height) / FOREST_BLOCK))
	var cells := cover.cells()
	for j in cover.height:
		var row := cells.slice(j * cover.width, (j + 1) * cover.width)
		var at := row.find(LandCover.Kind.FOREST)
		while at >= 0:
			var block := at / FOREST_BLOCK
			blocks[(j / FOREST_BLOCK) * stride + block] = 1
			at = row.find(LandCover.Kind.FOREST, (block + 1) * FOREST_BLOCK)
	return blocks


## False only when no forest cell lies among the cells whose bilinear weights any point within
## half a unit of the segment a-b reads (so _near_forest_cover is false there too); a margin of one
## cell beyond them absorbs rounding.
func _forest_block_near(blocks: PackedByteArray, a: Vector2, b: Vector2) -> bool:
	var cover := _look.cover
	var inverse := 1.0 / cover.cell_size
	var lo := (a.min(b) - Vector2(0.5, 0.5) - cover.origin) * inverse
	var hi := (a.max(b) + Vector2(0.5, 0.5) - cover.origin) * inverse
	var i0 := clampi(floori(lo.x) - 1, 0, cover.width - 1) / FOREST_BLOCK
	var i1 := clampi(floori(hi.x) + 2, 0, cover.width - 1) / FOREST_BLOCK
	var j0 := clampi(floori(lo.y) - 1, 0, cover.height - 1) / FOREST_BLOCK
	var j1 := clampi(floori(hi.y) + 2, 0, cover.height - 1) / FOREST_BLOCK
	var stride := ceili(float(cover.width) / FOREST_BLOCK)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			if blocks[j * stride + i] != 0:
				return true
	return false


## Whether the segment a-b runs through or next to forest (only there the ribbons matter).
func _near_forest_cover(a: Vector2, b: Vector2, blocks := PackedByteArray()) -> bool:
	if not blocks.is_empty() and not _forest_block_near(blocks, a, b):
		return false
	# a.lerp(b, t) and half a unit to the four sides (the same points as the old offset list:
	# p, then x +- 0.5 and z +- 0.5; adding 0.0 changed nothing).
	for t: float in NEAR_STEPS:
		var p := a.lerp(b, t)
		var x := p.x
		var z := p.y
		if (
			_look.has_forest_weight(x, z)
			or _look.has_forest_weight(x + 0.5, z)
			or _look.has_forest_weight(x, z + 0.5)
			or _look.has_forest_weight(x - 0.5, z)
			or _look.has_forest_weight(x, z - 0.5)
		):
			return true
	return false
