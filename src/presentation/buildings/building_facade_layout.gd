class_name BuildingFacadeLayout
extends RefCounted
## The facade grammar of the buildings (TASK-196b, ADR 0043): windows, doors, gates, plinths and
## weathering laid out by rules in wall space, shaded procedurally in the LOD0 / LOD1
## fragment shaders (assets/shaders/building_facade.gdshaderinc; no geometry, no atlas, no
## per-building texture).
## This is the GDScript twin of the shader's layout and the CPU side that feeds it. `layout` and
## `windows` have no game caller on purpose: they are the reference the tests hold the shader to
## (SHADER_LAYOUT, 100 random walls); the encoding and uniform helpers are used by the meshes.
## A strip row needs eaves >= sill + window height + EAVES_GAP_M (5.5 m for halls: untagged halls
## have 7 m or more, a hall tagged with one 3 m level gets no strip).
##
## A wall is laid out from its length, its eaves height, its floor count, its role and its
## building's facade style (BuildingStyle.facade_style: type * 3 + era, rows of
## BuildingStyleData's facade arrays):
## - **Bays**: floor(length / spacing) bays centred on the wall (equal margins at both ends), one
##   window centred in each bay that the window share keeps (spread evenly: bay i has a window when
##   floor((i + 1) * share) > floor(i * share)); a wall shorter than one bay has none. A strip type
##   has one continuous window from STRIP_END_M to the other end instead.
## - **Rows**: one per floor that fits under the eaves (row k from k * floor height + sill, the
##   window top at least EAVES_GAP_M under the eaves), at most the wall's floor count.
## - **Door**: on the wall of role ROLE_DOOR only (one per building: `wall_roles`), at floor 0 in
##   the middle bay (the wall centre without bays); it removes the windows it overlaps. A gate is
##   the door of a DOOR_GATE type (its own width / height).
## - **Blank**: ROLE_BLANK walls (the gables of a `facade_gable_blank` type) have no window.
##
## The per-vertex data (Mesh CUSTOM1, LOD0 and LOD1; `wall_custom`): x wall length (m), y eaves
## (m), z role * ROLE_STRIDE + floors, w style + STYLE_STRIDE * wall id. Roofs carry ROLE_ROOF,
## the details and plates ROLE_NONE. `SHADER_LAYOUT` is the shader's layout block as text (the
## include contains it verbatim); a test evaluates it for random walls and compares with `layout`.
## `train` and `cover` are the same reference for the filtered window grid far away (TASK-316;
## SHADER_TRAIN, SHADER_COVER, SHADER_GRID, SHADER_LOST),
## `window_share` gives the silhouette its share of window.

const ROLE_PLAIN := 0
const ROLE_DOOR := 1
const ROLE_BLANK := 2
const ROLE_ROOF := 3
const ROLE_NONE := 4
const ROLE_STRIDE := 64
const STYLE_STRIDE := 32
## Uniform array size of the styles (types x eras).
const MAX_STYLES := 32
## Free wall at each end of a strip window, under the eaves above a window and at each end of a
## wall around a door (metres).
const STRIP_END_M := 1.0
const EAVES_GAP_M := 0.3
const DOOR_END_M := 0.3
## A wall is a gable when its normal is this close to the building's long axis.
const GABLE_DOT := 0.7
## Without a road the door is on one of the longest walls: these are as long as the longest within
## this share, and the one facing NO_ROAD_SIDE most (x, z: south, a little east) gets it.
const SAME_LENGTH_SHARE := 0.1
const NO_ROAD_SIDE := Vector2(0.28, 0.96)
## A gate goes on a wall at least this share of the longest wall.
const GATE_LONG_SHARE := 0.75
## Gap kept between a door and a window (metres).
const DOOR_GAP_M := 0.1

## The layout block of building_facade.gdshaderinc (inputs: wall_len, eaves, floors, blank, door,
## facade_seed, facade_a, facade_b, facade_c, facade_e and the BUILDING_* constants; straight-line
## float code, so a test can evaluate it line by line). The window size jitters per building
## (playtest 1): `jitter` gives the two numbers from the building's seed (0 gives 0.5, 0.5: none).
const SHADER_LAYOUT := """	float floor_h = facade_a.x;
	float jit_w = facade_seed * 7.37 + 0.5;
	jit_w = jit_w - floor(jit_w);
	float jit_h = facade_seed * 11.13 + 0.5;
	jit_h = jit_h - floor(jit_h);
	float win_w = facade_a.y * (1.0 + facade_e.x * (2.0 * jit_w - 1.0));
	float win_h = facade_a.z * (1.0 + facade_e.y * (2.0 * jit_h - 1.0));
	float sill = facade_a.w;
	float spacing = facade_b.x;
	float strip = facade_b.z;
	float door_w = facade_c.x;
	float door_h = facade_c.y;
	float open = 1.0 - blank;
	float bays = floor(wall_len / spacing + 0.0001) * open;
	float strip_n = clamp(floor(wall_len - 2.0 * BUILDING_STRIP_END_M - win_w) + 1.0, 0.0, 1.0) * open;
	float count = bays + strip * (strip_n - bays);
	float first_x = 0.5 * (wall_len - (bays - 1.0) * spacing);
	first_x = first_x + strip * (0.5 * wall_len - first_x);
	float width = win_w + strip * (wall_len - 2.0 * BUILDING_STRIP_END_M - win_w);
	float rows_fit = floor((eaves - sill - win_h - BUILDING_EAVES_GAP_M) / floor_h + 0.0001);
	float rows = clamp(rows_fit + 1.0, 0.0, floors);
	float door_fits = clamp(floor(wall_len - door_w - 2.0 * BUILDING_DOOR_END_M) + 1.0, 0.0, 1.0);
	float door_on = door * door_fits * clamp(floor(eaves - door_h) + 1.0, 0.0, 1.0);
	float door_x = 0.5 * wall_len + (floor(0.5 * bays) + 0.5 - 0.5 * bays) * spacing * min(bays, 1.0);
"""

## The body of building_train in the include (the twin: `train`).
const SHADER_TRAIN := """
	float bay = clamp(floor((x - first) / pitch + 0.5), 0.0, max(count - 1.0, 0.0));
	float before = floor(bay * share + 0.0001);
	float here = floor((bay + 1.0) * share + 0.0001) - before;
	float metres = size * before + here * clamp(x - first - bay * pitch + 0.5 * size, 0.0, size);
"""
## The blocks of the include that give a pixel's share of window (the twin: `cover`), after
## SHADER_LAYOUT: the even tone of the window band, the grid itself, less the windows a door takes.
## Inputs also u, v (metres), fw_x, fw_y (the pixel's footprint), share, pattern, band (the height
## of the window rows).
const SHADER_COVER := """		float keep_x = pattern * (1.0 - smoothstep(0.6, 1.1, fw_x / spacing));
		float keep_y = pattern * (1.0 - smoothstep(0.6, 1.1, fw_y / floor_h));
		float kept = share + strip * (1.0 - share);
		float length_m = max(wall_len, 0.1);
		float first_y = sill + 0.5 * win_h;
		float x0 = u - 0.5 * fw_x;
		float x1 = u + 0.5 * fw_x;
		float y0 = v - 0.5 * fw_y;
		float y1 = v + 0.5 * fw_y;
		float cover_x = width * floor(count * kept + 0.0001) / length_m;
		float in_band = clamp(min(y1, sill + band) - max(y0, sill), 0.0, fw_y) / fw_y;
		float cover_y = in_band * rows * win_h / max(band, 0.1);
		cover = cover_x * cover_y;
"""
const SHADER_GRID := """			float at_x0 = building_train(x0, first_x, spacing, width, count, kept);
			float at_x1 = building_train(x1, first_x, spacing, width, count, kept);
			float at_y0 = building_train(y0, first_y, floor_h, win_h, rows, 1.0);
			float at_y1 = building_train(y1, first_y, floor_h, win_h, rows, 1.0);
			cover_x += keep_x * ((at_x1 - at_x0) / fw_x - cover_x);
			cover_y += keep_y * ((at_y1 - at_y0) / fw_y - cover_y);
			cover = cover_x * cover_y;
"""
const SHADER_LOST := """				float reach_x = 0.5 * (width + door_w) + BUILDING_DOOR_GAP_M;
				float block_x = (floor(reach_x / spacing) + 0.5) * spacing + strip * wall_len;
				float block_rows = floor((door_h + BUILDING_DOOR_GAP_M - sill) / floor_h) + 0.5;
				float block_y = first_y + block_rows * floor_h;
				float from_x = door_x - block_x;
				float to_x = door_x + block_x;
				float at_from = building_train(from_x, first_x, spacing, width, count, kept);
				float at_to = building_train(to_x, first_x, spacing, width, count, kept);
				float at_block = building_train(block_y, first_y, floor_h, win_h, rows, 1.0);
				float lost_x = (at_to - at_from) / length_m;
				float lost_in = clamp(at_x1, at_from, at_to) - clamp(at_x0, at_from, at_to);
				lost_x += keep_x * (lost_in / fw_x - lost_x);
				float lost_rows = clamp(block_rows + 0.5, 0.0, rows);
				float lost_y = in_band * lost_rows * win_h / max(band, 0.1);
				float lost_up = (min(at_y1, at_block) - min(at_y0, at_block)) / fw_y;
				lost_y += keep_y * (lost_up - lost_y);
				cover = clamp(cover - door_on * lost_x * lost_y, 0.0, 1.0);
"""
## Footprint of a pixel (share of the bay / floor pitch) between which the grid eases into its mean.
const PATTERN_KEEP := Vector2(0.6, 1.1)
const FRAME_M := 0.07
const POST_M := 0.035
const POST_PITCH_M := 1.5
const CURTAIN_SEEN := 0.4
const CURTAIN_MEAN := 0.53


## The window size jitter of a building (`seed`: its CUSTOM0.w hand-over phase, 0..1): two
## numbers in 0..1, 0.5 = the style's size (the first lines of SHADER_LAYOUT).
static func jitter(seed: float) -> Vector2:
	var w := seed * 7.37 + 0.5
	var h := seed * 11.13 + 0.5
	return Vector2(w - floorf(w), h - floorf(h))


## The layout of one wall: {count, first_x, pitch, width, rows, sill, floor_h, win_h, share,
## strip, door_on, door_x, door_w, door_h} (metres; the twin of SHADER_LAYOUT) of a building with
## the seed `seed` (window size jitter; 0 = none).
static func layout(
	wall_len: float,
	eaves: float,
	floors: int,
	role: int,
	style: int,
	data: BuildingStyleData,
	seed := 0.0
) -> Dictionary:
	var rows_a := style_rows(data)
	var a: Vector4 = rows_a["a"][style]
	var b: Vector4 = rows_a["b"][style]
	var c: Vector4 = rows_a["c"][style]
	var e: Vector4 = rows_a["e"][style]
	var jit := jitter(seed)
	var win_w := a.y * (1.0 + e.x * (2.0 * jit.x - 1.0))
	var win_h := a.z * (1.0 + e.y * (2.0 * jit.y - 1.0))
	var blank := 1.0 if role == ROLE_BLANK else 0.0
	var door := 1.0 if role == ROLE_DOOR else 0.0
	var open := 1.0 - blank
	var bays := floorf(wall_len / b.x + 0.0001) * open
	var strip := b.z
	var strip_n := clampf(floorf(wall_len - 2.0 * STRIP_END_M - win_w) + 1.0, 0.0, 1.0) * open
	var first_x := 0.5 * (wall_len - (bays - 1.0) * b.x)
	first_x += strip * (0.5 * wall_len - first_x)
	var door_on := (
		door
		* clampf(floorf(wall_len - c.x - 2.0 * DOOR_END_M) + 1.0, 0.0, 1.0)
		* clampf(floorf(eaves - c.y) + 1.0, 0.0, 1.0)
	)
	return {
		"count": bays + strip * (strip_n - bays),
		"first_x": first_x,
		"pitch": b.x,
		"width": win_w + strip * (wall_len - 2.0 * STRIP_END_M - win_w),
		"rows":
		clampf(floorf((eaves - a.w - win_h - EAVES_GAP_M) / a.x + 0.0001) + 1.0, 0.0, floors),
		"sill": a.w,
		"floor_h": a.x,
		"win_h": win_h,
		"share": b.y,
		"strip": strip,
		"door_on": door_on,
		"door_x": 0.5 * wall_len + (floorf(0.5 * bays) + 0.5 - 0.5 * bays) * b.x * minf(bays, 1.0),
		"door_w": c.x,
		"door_h": c.y,
	}


## Whether bay `i` of a wall with window share `share` has a window (the shader's rule).
static func bay_has_window(i: int, share: float) -> bool:
	return floorf((i + 1) * share + 0.0001) > floorf(i * share + 0.0001)


## Metres of window from the start of a row of `count` windows (`size` wide, centres from `first`
## every `pitch`, thinned to `share`) to `x`.
static func train(
	x: float, first: float, pitch: float, size: float, count: float, share: float
) -> float:
	var bay := clampf(floorf((x - first) / pitch + 0.5), 0.0, maxf(count - 1.0, 0.0))
	var before := floorf(bay * share + 0.0001)
	var here := floorf((bay + 1.0) * share + 0.0001) - before
	return size * before + here * clampf(x - first - bay * pitch + 0.5 * size, 0.0, size)


## The share of window in a pixel of footprint `fw` (metres) at `at` on a wall `wall_len` long with
## the layout `lay`; `pattern` 1 draws the grid, 0 the even tone of its band.
static func cover(
	lay: Dictionary, wall_len: float, at: Vector2, fw: Vector2, pattern: float
) -> float:
	var count: float = lay["count"]
	var rows: float = lay["rows"]
	if count < 1.0 or rows < 1.0:
		return 0.0
	var pitch: float = lay["pitch"]
	var floor_h: float = lay["floor_h"]
	var width: float = lay["width"]
	var win_h: float = lay["win_h"]
	var sill: float = lay["sill"]
	var strip: float = lay["strip"]
	var kept := lerpf(lay["share"], 1.0, strip)
	var keep := Vector2(
		pattern * (1.0 - smoothstep(PATTERN_KEEP.x, PATTERN_KEEP.y, fw.x / pitch)),
		pattern * (1.0 - smoothstep(PATTERN_KEEP.x, PATTERN_KEEP.y, fw.y / floor_h))
	)
	var first_x: float = lay["first_x"]
	var first_y := sill + 0.5 * win_h
	var lo := at - 0.5 * fw
	var hi := at + 0.5 * fw
	var along := func(a: float, b: float) -> float:
		return (
			train(b, first_x, pitch, width, count, kept)
			- train(a, first_x, pitch, width, count, kept)
		)
	var up := func(a: float, b: float) -> float:
		return (
			train(b, first_y, floor_h, win_h, rows, 1.0)
			- train(a, first_y, floor_h, win_h, rows, 1.0)
		)
	var length := maxf(wall_len, 0.1)
	var cover_x := lerpf(
		width * floorf(count * kept + 0.0001) / length, along.call(lo.x, hi.x) / fw.x, keep.x
	)
	var band := (rows - 1.0) * floor_h + win_h
	var inside := clampf(minf(hi.y, sill + band) - maxf(lo.y, sill), 0.0, fw.y) / fw.y
	var cover_y := lerpf(
		inside * rows * win_h / maxf(band, 0.1), up.call(lo.y, hi.y) / fw.y, keep.y
	)
	# The windows the door removes: the bays and floors whose windows it reaches.
	var reach := 0.5 * (width + float(lay["door_w"])) + DOOR_GAP_M
	var block := (floorf(reach / pitch) + 0.5) * pitch + strip * wall_len
	var a: float = lay["door_x"] - block
	var b: float = lay["door_x"] + block
	var block_rows := floorf((float(lay["door_h"]) + DOOR_GAP_M - sill) / floor_h) + 0.5
	var up_to := first_y + block_rows * floor_h
	var lost_x := lerpf(
		along.call(a, b) / length, along.call(clampf(lo.x, a, b), clampf(hi.x, a, b)) / fw.x, keep.x
	)
	# Far away the loss is spread over the whole band like the windows: one tone, the same area.
	var lost_y := lerpf(
		inside * clampf(block_rows + 0.5, 0.0, rows) * win_h / maxf(band, 0.1),
		up.call(minf(lo.y, up_to), minf(hi.y, up_to)) / fw.y,
		keep.y
	)
	return clampf(cover_x * cover_y - float(lay["door_on"]) * lost_x * lost_y, 0.0, 1.0)


## The share of window in the walls of a silhouette box with the wall lengths `sides` (the long
## walls first) and the height `height`, of a building with `eaves` (metres) and `levels` floors
## (0: untagged, the floors that fit); `a`, `b` the style's rows (`style_rows`), `blank_gables` when
## its short walls have no window. The doors are left out.
static func window_share(
	sides: Vector2,
	height: float,
	eaves: float,
	levels: int,
	a: Vector4,
	b: Vector4,
	blank_gables: bool
) -> float:
	var rows := floorf((eaves - a.w - a.z - EAVES_GAP_M) / a.x + 0.0001) + 1.0
	if levels > 0:
		rows = minf(rows, levels)
	if rows < 1.0:
		return 0.0
	var metres := 0.0
	for k in 1 if blank_gables else 2:
		if b.z > 0.5:
			var strip := sides[k] - 2.0 * STRIP_END_M
			metres += strip if strip >= a.y else 0.0
		else:
			metres += a.y * floorf(floorf(sides[k] / b.x + 0.0001) * b.y + 0.0001)
	return minf(metres * rows * a.z / maxf((sides.x + sides.y) * height, 0.1), 1.0)


## The mean colour of a window of each style (linear; MAX_STYLES entries): glass with its curtains,
## frame and posts by their share, over the palettes' entries.
static func window_tones(data: BuildingStyleData) -> PackedColorArray:
	var rows := style_rows(data)
	var out := PackedColorArray()
	out.resize(MAX_STYLES)
	var n := BuildingStyleData.PALETTE_N
	var palettes: PackedVector4Array = rows["palettes"]
	var curtain := _mean(palettes, 0, n) * CURTAIN_SEEN
	var glass := _mean(palettes, 3 * n, n) * 1.05
	for style in data.type_names.size() * BuildingStyleData.ERAS:
		var era := style % BuildingStyleData.ERAS
		var frame := _mean(
			rows["frames"], era * BuildingStyleData.FRAME_VARIANTS, BuildingStyleData.FRAME_VARIANTS
		)
		var a: Vector4 = rows["a"][style]
		var b: Vector4 = rows["b"][style]
		var pane := 1.0 - 2.0 * FRAME_M / a.z
		if b.z > 0.5:
			pane *= 1.0 - 2.0 * POST_M / POST_PITCH_M
		else:
			pane *= 1.0 - 2.0 * FRAME_M / a.y
			pane *= 1.0 - (2.0 * POST_M / a.y if a.y >= 1.1 else 0.0)
		var behind := glass.lerp(curtain, CURTAIN_MEAN * data.facade_curtain_share[era])
		var tone := frame.lerp(behind, pane)
		out[style] = Color(tone.x, tone.y, tone.z)
	return out


static func _mean(colours: PackedVector4Array, first: int, count: int) -> Vector4:
	var sum := Vector4.ZERO
	for k in count:
		sum += colours[first + k]
	return sum / count


## The door rectangle of a layout (x along the wall, y height; empty without a door).
static func door_rect(lay: Dictionary) -> Rect2:
	if lay["door_on"] < 0.5:
		return Rect2()
	var w: float = lay["door_w"]
	return Rect2(lay["door_x"] - 0.5 * w, 0.0, w, lay["door_h"])


## The window rectangles of a layout (x along the wall, y height), rows bottom up, bays left to
## right; a window the door comes within DOOR_GAP_M of is dropped (the shader's rule).
static func windows(lay: Dictionary) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var door := door_rect(lay)
	var has_door: bool = lay["door_on"] >= 0.5
	var width: float = lay["width"]
	var win_h: float = lay["win_h"]
	for k in int(lay["rows"]):
		var y: float = k * lay["floor_h"] + lay["sill"]
		for i in int(lay["count"]):
			if lay["strip"] < 0.5 and not bay_has_window(i, lay["share"]):
				continue
			var x: float = lay["first_x"] + i * lay["pitch"]
			var rect := Rect2(x - 0.5 * width, y, width, win_h)
			if has_door:
				var apart := (rect.get_center() - door.get_center()).abs()
				var reach := 0.5 * (rect.size + door.size) + Vector2(DOOR_GAP_M, DOOR_GAP_M)
				if apart.x <= reach.x and apart.y <= reach.y:
					continue
			out.append(rect)
	return out


## The facade uniform rows of every style (type * ERAS + era, MAX_STYLES entries): `a` (floor
## height, window width, window height, sill), `b` (spacing, share, strip, plinth), `c` (door
## width, door height, 0, 0), `d` (door colour, linear), `e` (window width / height jitter,
## plinth jitter, shutter share), plus `frames` (FRAME_VARIANTS frame colours per era, linear),
## per era `weather` (plinth darkening, stain, roof moss, new plaster) and `variety` (curtain,
## transom, painted plinth, surround share), `palettes` (curtains, shutters, plinths, glass;
## PALETTE_N linear colours each), `stain_m` (min, max), `wall_variety` (wall tint, macro).
static func style_rows(data: BuildingStyleData) -> Dictionary:
	var a := PackedVector4Array()
	var b := PackedVector4Array()
	var c := PackedVector4Array()
	var d := PackedVector4Array()
	var e := PackedVector4Array()
	e.resize(MAX_STYLES)
	a.resize(MAX_STYLES)
	b.resize(MAX_STYLES)
	c.resize(MAX_STYLES)
	d.resize(MAX_STYLES)
	var eras := BuildingStyleData.ERAS
	for t in data.type_names.size():
		var door := data.facade_door_colours[t].srgb_to_linear()
		for era in eras:
			var k := t * eras + era
			a[k] = Vector4(
				data.type_floor_heights_m[t],
				data.facade_window_w_m[k],
				data.facade_window_h_m[k],
				data.facade_sill_m[k]
			)
			b[k] = Vector4(
				data.facade_spacing_m[k],
				data.facade_window_share[k],
				float(data.facade_strip[t]),
				data.facade_plinth_m[k]
			)
			c[k] = Vector4(data.facade_door_w_m[t], data.facade_door_h_m[t], 0.0, 0.0)
			d[k] = Vector4(door.r, door.g, door.b, 0.0)
			e[k] = Vector4(
				data.facade_window_jitter[t],
				data.facade_window_h_jitter[t],
				data.facade_plinth_jitter_m[t],
				data.facade_shutter_share[k]
			)
	var frames := _linear(data.facade_frame_colours)
	var palettes := PackedVector4Array()
	for palette in [
		data.facade_curtain_colours,
		data.facade_shutter_colours,
		data.facade_plinth_colours,
		data.facade_glass_colours
	]:
		palettes.append_array(_linear(palette))
	var weather := PackedVector4Array()
	var variety := PackedVector4Array()
	for era in eras:
		variety.append(
			Vector4(
				data.facade_curtain_share[era],
				data.facade_transom_share[era],
				data.facade_plinth_paint_share[era],
				data.facade_surround_share[era]
			)
		)
		weather.append(
			Vector4(
				data.weather_plinth_dark[era],
				data.weather_stain[era],
				data.weather_roof_moss[era],
				data.weather_new_plaster[era]
			)
		)
	return {
		"a": a,
		"b": b,
		"c": c,
		"d": d,
		"e": e,
		"frames": frames,
		"weather": weather,
		"variety": variety,
		"palettes": palettes,
		"stain_m": Vector2(data.weather_stain_min_m, data.weather_stain_max_m),
		"wall_variety": Vector2(data.weather_wall_tint, data.weather_wall_macro),
	}


static func _linear(colours: PackedColorArray) -> PackedVector4Array:
	var out := PackedVector4Array()
	for colour in colours:
		var c := colour.srgb_to_linear()
		out.append(Vector4(c.r, c.g, c.b, 0.0))
	return out


## The walls of a BuildingMass `wall_info` (4 floats per vertex: id, azimuth, length, floors):
## wall id -> [outward normal (x, z), length], each wall as its first vertex has it (the walls
## over the footprint come before the gable pieces that share their ids).
static func walls_of(info: PackedFloat32Array) -> Dictionary:
	var walls := {}
	for k in range(0, info.size(), 4):
		var id := int(info[k])
		if not walls.has(id):
			var az := info[k + 1]
			walls[id] = [Vector2(sin(az), -cos(az)), info[k + 2]]
	return walls


## The role of each wall (wall id -> ROLE_*) of a building of style type `type_index`: the
## gables (normal within GABLE_DOT of the long axis `long_axis`) of a gable-blank type are blank;
## the door rule puts one door on the wall that faces `street` best (a unit vector from the
## building to its nearest road; ZERO: the longest wall, of walls as long as it within
## SAME_LENGTH_SHARE the southernmost) among the walls long enough for it (a gate: the walls of at
## least GATE_LONG_SHARE of the longest). The choice does not depend on the wall ids: LOD0 and LOD1
## number the same walls differently (TASK-316).
static func wall_roles(
	info: PackedFloat32Array,
	type_index: int,
	long_axis: Vector2,
	street: Vector2,
	data: BuildingStyleData
) -> Dictionary:
	var walls := walls_of(info)
	var roles := {}
	var longest := 0.0
	for id: int in walls:
		longest = maxf(longest, walls[id][1])
	var blank_gables := data.facade_gable_blank[type_index] != 0
	for id: int in walls:
		var n: Vector2 = walls[id][0]
		var gable := absf(n.dot(long_axis)) > GABLE_DOT
		roles[id] = ROLE_BLANK if blank_gables and gable else ROLE_PLAIN
	var rule := data.facade_door_rule[type_index]
	if rule == BuildingStyleData.DOOR_NONE:
		return roles
	var min_len := data.facade_door_w_m[type_index] + 2.0 * DOOR_END_M
	if rule == BuildingStyleData.DOOR_GATE:
		min_len = maxf(min_len, GATE_LONG_SHARE * longest)
	var longest_open := 0.0
	for id: int in walls:
		if roles[id] != ROLE_BLANK:
			longest_open = maxf(longest_open, walls[id][1])
	var best := -1
	var best_score := -INF
	for id: int in walls:
		var length: float = walls[id][1]
		if roles[id] == ROLE_BLANK or length < min_len - 1e-4:
			continue
		var n: Vector2 = walls[id][0]
		var score := n.dot(street)
		if street == Vector2.ZERO:
			# Long walls first, then the southern one; a square house has the same door every time.
			score = 0.0 if length >= (1.0 - SAME_LENGTH_SHARE) * longest_open else -10.0
			score += length / longest_open if score < 0.0 else n.dot(NO_ROAD_SIDE)
		if score > best_score + 1e-6:
			best_score = score
			best = id
	if best >= 0:
		roles[best] = ROLE_DOOR
	return roles


## CUSTOM1 of the wall vertices (4 floats per vertex, see the class comment).
static func wall_custom(
	info: PackedFloat32Array, roles: Dictionary, eaves: float, style: int
) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(info.size())
	for k in range(0, info.size(), 4):
		var id := int(info[k])
		out[k] = info[k + 2]
		out[k + 1] = eaves
		out[k + 2] = float(int(roles.get(id, ROLE_PLAIN)) * ROLE_STRIDE + int(info[k + 3]))
		out[k + 3] = float(style + STYLE_STRIDE * id)
	return out


## CUSTOM1 of a surface without walls (a roof: ROLE_ROOF; details, plates: ROLE_NONE).
static func surface_custom(role: int, style: int) -> Color:
	return Color(0.0, 0.0, float(role * ROLE_STRIDE), float(style))


## Decodes a CUSTOM1 value: [role, floors, style, wall id].
static func decode(z: float, w: float) -> PackedInt32Array:
	var zi := roundi(z)
	var wi := roundi(w)
	@warning_ignore("integer_division")
	return PackedInt32Array(
		[zi / ROLE_STRIDE, zi % ROLE_STRIDE, wi % STYLE_STRIDE, wi / STYLE_STRIDE]
	)
