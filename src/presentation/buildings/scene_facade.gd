class_name SceneFacade
extends RefCounted
## Lays out the facades of the battle look's buildings (TASK-317d, SceneBuildings): which pattern of
## columns each wall of a building carries, chosen from its type, its size and its id, and where the
## door is. The fragment shader (building_scene.gdshaderinc) draws it, SceneParts builds the
## balconies, canopies and roof houses that belong to it; both read the same packed numbers, and
## `layout` / `kind_at` are the twins of the shader's lines (SHADER_LAYOUT, SHADER_KIND,
## SHADER_GROUND; a test evaluates both on random walls).
##
## Per vertex (CUSTOM1): x wall length (m), y eaves (m), z floors + 64 * pattern + 8192 * door
## column (NO_DOOR: none) + 524288 * role (BuildingFacadeLayout.ROLE_*), w style + 32 * wall id.
## Roofs: x, y the long axis of the building, z the role (and floors), w the style.

const PATTERN_STEP := 64
const DOOR_STEP := 8192
const ROLE_STEP := 524288
const NO_DOOR := 63
const MAX_FLOORS := 63
## Walls of blocks from this long (or as long as half the longest) are fronts and backs, the
## shorter ones gables; walls shorter than MIN_WALL_M stay blank.
const LONG_WALL_M := 14.0
const MIN_WALL_M := 2.4
## A bay: a short wall that stands out of the outline (or lies back in it) between walls this short.
const BAY_M := Vector2(1.7, 4.4)
const BAY_DEPTH_M := Vector2(0.5, 2.8)
## Pieces of a front shorter than this have windows alone.
const SHORT_WALL_M := 13.0
## Walls of a set from this long on have downpipes at their ends.
const DOWNPIPE_WALL_M := {
	&"house": 4.0, &"public": 4.0, &"barn": 4.0, &"block": 14.0, &"tower": 14.0
}
const SECTORS := 16
## A balcony ends this far from its column's sides; it needs this much air before it.
const BALCONY_SIDE_M := 0.15
const BALCONY_CLEAR_M := 0.3
## A row of houses: the pieces of its front from this long on have a door each.
const ROW_PIECE_M := 4.0
## A wall with a neighbour this close (metres) in front of most of it is a party wall; shortest wall
## that takes a door.
const PARTY_M := 1.2
const DOOR_WALL_M := 2.5
const SALT_VARIANT := 60
const SALT_SIDE := 61
const GARAGES: Array[String] = ["garage", "garages", "carport"]

const SHADER_LAYOUT := """	float n = max(1.0, floor(wall_len / wanted + 0.5));
	float pitch = wall_len / n;
	float storey = max(eaves - base - attic, 1.0) / max(floors, 1.0);
	float shift = floor(0.5 * (length_n - mod(n, length_n)));
"""
## The kind of a column: its letter, the door's kind in the door's column, on the ground floor the
## kind it has there; whether its window is lit.
const SHADER_KIND := """	if (abs(column - door) < 0.5) {
		return int(pattern.w + 0.5);
	}
	return int(scene_column(int(pattern.x + mod(column + shift, pattern.y) + 0.5)) + 0.5);
"""
const SHADER_GROUND := """	if (row < 0.5 && scene_kind_c[kind].y >= 0.0) {
		kind = int(scene_kind_c[kind].y + 0.5);
	}
"""
const SHADER_LIT := (
	"step(building_facade_hash(vec2(column + 13.0 * row + 0.25, wall_id + 0.5)"
	+ " + seed * 53.0), scene_shares.y)"
)


## The class of a building in SceneBuildings.sets. `osm` its type tag ("" untagged), `cls` its
## BuildingDefaults class, `style_type` its BuildingStyleData type.
static func set_of(osm: String, cls: String, style_type: String, floors: int) -> StringName:
	if cls == "church" or cls == "greenhouse" or style_type == "silo":
		return &""
	if cls == "hall":
		return &"hall"
	if osm in GARAGES:
		return &"garage"
	if cls == "commercial":
		return &"public" if floors < 7 else &"tower"
	var block := (
		style_type == "apartments" or floors >= 4 or (floors == 3 and style_type != "house")
	)
	if block:
		return &"tower" if floors >= 7 else &"block"
	match style_type:
		"industrial":
			return &"hall"
		"barn":
			return &"barn"
		"shed":
			return &"shed"
	return &"house"


## Wall id -> Vector2i(pattern, door column) of a building's walls. `walls` and `roles` as
## BuildingFacadeLayout.walls_of / wall_roles give them; the door wall is a front.
static func plan(
	walls: Dictionary, roles: Dictionary, set_name: StringName, id: int, look: SceneBuildings
) -> Dictionary:
	var out := {}
	if set_name == &"" or not look.sets.has(set_name):
		for wall: int in walls:
			out[wall] = Vector2i(0, NO_DOOR)
		return out
	var entry := look.sets[set_name]
	var fronts: Array = entry["front"]
	var backs: Array = entry["back"]
	var sides: Array = entry["side"]
	var variant := mini(
		int(BuildingMass.hash01(id, SALT_VARIANT) * fronts.size()), fronts.size() - 1
	)
	var longest := 0.0
	var facing := Vector2.ZERO
	var door_wall := -1
	for wall: int in walls:
		longest = maxf(longest, walls[wall][1])
		if roles.get(wall, 0) == BuildingFacadeLayout.ROLE_DOOR:
			door_wall = wall
			facing = walls[wall][0]
	var blocky := set_name == &"block" or set_name == &"tower" or set_name == &"public"
	var bays := {}
	if blocky and entry.has("bay"):
		for wall: int in walls:
			if wall != door_wall and is_bay(walls, wall):
				bays[wall] = true
	if bays.size() >= 2 and entry.has("bayed"):
		# The outline has its balconies: windows and stairwells between them.
		fronts = [entry["bayed"][0]]
		backs = [entry["bayed"][1]]
		variant = 0
	var short := ""
	if entry.has("short"):
		short = entry["short"][0]
	var row: Array = entry.get("row", [])
	var runs := _runs(walls) if blocky or not row.is_empty() else {}
	if not row.is_empty() and door_wall >= 0:
		if runs[_direction(facing)] < look.row_front_m:
			row = []
	if blocky:
		for run: float in runs.values():
			longest = maxf(longest, run)
	for wall: int in walls:
		var normal: Vector2 = walls[wall][0]
		var length: float = walls[wall][1]
		if bays.has(wall):
			out[wall] = Vector2i(look.pattern_of(set_name, entry["bay"][0]), NO_DOOR)
			continue
		if length < MIN_WALL_M:
			out[wall] = Vector2i(0, NO_DOOR)
			continue
		var along := normal.dot(facing)
		var side := SceneBuildings.Side.SIDE
		if blocky:
			var run: float = runs[_direction(normal)]
			if run >= minf(LONG_WALL_M, 0.5 * longest) and run >= 0.35 * longest:
				side = SceneBuildings.Side.FRONT if along > -0.3 else SceneBuildings.Side.BACK
		elif absf(along) > 0.7:
			side = SceneBuildings.Side.FRONT if along > 0.0 else SceneBuildings.Side.BACK
		if wall == door_wall:
			side = SceneBuildings.Side.FRONT
		var text: String
		match side:
			SceneBuildings.Side.FRONT:
				text = fronts[variant]
			SceneBuildings.Side.BACK:
				text = backs[variant]
			_:
				text = sides[mini(
					int(BuildingMass.hash01(id * 31 + wall, SALT_SIDE) * sides.size()),
					sides.size() - 1
				)]
		if short != "" and side != SceneBuildings.Side.SIDE and length < SHORT_WALL_M:
			text = short  # no entrance on every piece of a stepped front
		elif (
			not row.is_empty()
			and side == SceneBuildings.Side.FRONT
			and _direction(normal) == _direction(facing)
			and length >= ROW_PIECE_M
		):
			text = row[mini(variant, row.size() - 1)]
		var pattern := look.pattern_of(set_name, text)
		var door := NO_DOOR
		if wall == door_wall and not _has_door(pattern, length, look):
			door = mini(int(layout(length, 3.0, 1, pattern, look)["columns"]) / 2, NO_DOOR - 1)
		out[wall] = Vector2i(pattern, door)
	return out


## Metres of wall per direction it faces (SECTORS of the compass): a facade cut up by bays counts as
## one.
static func _runs(walls: Dictionary) -> Dictionary:
	var out := {}
	for wall: int in walls:
		var key := _direction(walls[wall][0])
		out[key] = float(out.get(key, 0.0)) + float(walls[wall][1])
	return out


static func _direction(normal: Vector2) -> int:
	return posmod(roundi(normal.angle() / TAU * SECTORS), SECTORS)


## Whether wall `wall` is the front of a stack of balconies the map's outline has: a metre or two
## before its neighbours, or a loggia as far behind them (ids run around the outline).
static func is_bay(walls: Dictionary, wall: int) -> bool:
	var length: float = walls[wall][1]
	if length < BAY_M.x or length > BAY_M.y or not walls.has(wall - 1) or not walls.has(wall + 1):
		return false
	var normal: Vector2 = walls[wall][0]
	var turns := 0.0
	for next: int in [wall - 1, wall + 1]:
		var depth: float = walls[next][1]
		if depth < BAY_DEPTH_M.x or depth > BAY_DEPTH_M.y:
			return false
		var out: Vector2 = walls[next][0]
		if absf(normal.dot(out)) > 0.3:
			return false
		# Both neighbours turn the same way: their normals point apart.
		turns += signf(normal.cross(out)) * (1.0 if next > wall else -1.0)
	return absf(turns) > 1.5


## Whether a balcony of the wall from `a` to `b` (ring order) with the plan `chosen` (pattern, door)
## overlaps one of the outlines `others` (metres).
static func balcony_hits(
	a: Vector2,
	b: Vector2,
	chosen: Vector2i,
	look: SceneBuildings,
	others: Array[PackedVector2Array]
) -> bool:
	if others.is_empty():
		return false
	var length := a.distance_to(b)
	var dir := (b - a) / maxf(length, 1e-4)
	var out := Vector2(-dir.y, dir.x)  # BuildingMass.ring_walls
	var lay := layout(length, 3.0, 2, chosen.x, look)
	var pitch: float = lay["pitch"]
	for column in int(lay["columns"]):
		var kind := look.kinds[kind_at(chosen.x, column, 1, lay, chosen.y, look)]
		if int(kind[SceneBuildings.K_STYLE]) != SceneBuildings.Style.BALCONY:
			continue
		var from := a + dir * (column * pitch + BALCONY_SIDE_M)
		var to := a + dir * ((column + 1) * pitch - BALCONY_SIDE_M)
		var deep := out * (look.balcony_depth_m + BALCONY_CLEAR_M)
		var stack := PackedVector2Array([from, to, to + deep, from + deep])
		for ring in others:
			for part in Geometry2D.intersect_polygons(stack, ring):
				if BuildingFootprint.area(part) > 0.01:
					return true
	return false


## Whether the wall from `a` to `b` (ring order) stands against one of the outlines `others`
## (metres): two of three points in front of it are inside or behind a gap of PARTY_M.
static func is_party(a: Vector2, b: Vector2, others: Array[PackedVector2Array]) -> bool:
	var dir := (b - a).normalized()
	var out := Vector2(-dir.y, dir.x)
	var hits := 0
	for share: float in [0.2, 0.5, 0.8]:
		var foot := a.lerp(b, share)
		for ring in others:
			if (
				Geometry2D.is_point_in_polygon(foot + out * PARTY_M, ring)
				or Geometry2D.is_point_in_polygon(foot + out * 0.3, ring)
			):
				hits += 1
				break
	return hits >= 2


## Whether a wall `length` metres long shows a column of `pattern` that has a door.
static func _has_door(pattern: int, length: float, look: SceneBuildings) -> bool:
	var lay := layout(length, 3.0, 1, pattern, look)
	for column in int(lay["columns"]):
		var style := int(
			look.kinds[kind_at(pattern, column, 0, lay, NO_DOOR, look)][SceneBuildings.K_STYLE]
		)
		if style == SceneBuildings.Style.DOOR or style == SceneBuildings.Style.GATE:
			return true
	return false


## {columns, pitch, storey, base, shift} of a wall (the twin of SHADER_LAYOUT).
static func layout(
	length: float, eaves: float, floors: int, pattern: int, look: SceneBuildings
) -> Dictionary:
	var row := look.patterns[pattern]
	var columns := maxf(1.0, floorf(length / float(row["pitch"]) + 0.5))
	var letters := float((row["text"] as String).length())
	return {
		"columns": columns,
		"pitch": length / columns,
		"storey": maxf(eaves - float(row["base"]) - float(row["attic"]), 1.0) / maxf(floors, 1.0),
		"base": float(row["base"]),
		"shift": floorf(0.5 * (letters - fmod(columns, letters))),
	}


## The kind (index into SceneBuildings.kinds) in `column` of the storey `row` (0: ground floor).
static func kind_at(
	pattern: int, column: int, row: int, lay: Dictionary, door: int, look: SceneBuildings
) -> int:
	var entry := look.patterns[pattern]
	var text: String = entry["text"]
	var kind := look.kind_of(text[(column + int(lay["shift"])) % text.length()])
	if column == door:
		kind = entry["door"]
	if row == 0 and look.kinds[kind][SceneBuildings.K_GROUND] >= 0.0:
		kind = int(look.kinds[kind][SceneBuildings.K_GROUND])
	return kind


## CUSTOM1 of the wall vertices of BuildingMass' `wall_info`.
static func wall_custom(
	info: PackedFloat32Array, plans: Dictionary, roles: Dictionary, eaves: float, style: int
) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(info.size())
	for k in range(0, info.size(), 4):
		var wall := int(info[k])
		var plan_of: Vector2i = plans.get(wall, Vector2i(0, NO_DOOR))
		out[k] = info[k + 2]
		out[k + 1] = eaves
		out[k + 2] = packed(
			mini(int(info[k + 3]), MAX_FLOORS),
			plan_of.x,
			plan_of.y,
			int(roles.get(wall, BuildingFacadeLayout.ROLE_PLAIN))
		)
		out[k + 3] = style + BuildingFacadeLayout.STYLE_STRIDE * wall
	return out


static func packed(floors: int, pattern: int, door: int, role: int) -> float:
	return float(floors + PATTERN_STEP * pattern + DOOR_STEP * door + ROLE_STEP * role)


## [floors, pattern, door column, role] of a packed value.
static func unpacked(value: float) -> PackedInt32Array:
	var v := roundi(value)
	@warning_ignore("integer_division")
	return PackedInt32Array(
		[v % PATTERN_STEP, v / PATTERN_STEP % 128, v / DOOR_STEP % 64, v / ROLE_STEP]
	)


## CUSTOM1 of a roof (its long axis for the rolls of tar paper) or another surface without walls.
static func surface_custom(role: int, axis: Vector2, style: int) -> Color:
	return Color(axis.x, axis.y, packed(1, 0, NO_DOOR, role), style)


## Mean share of a wall of `pattern` (the storeys' part) that is opening (x, with its tone in y)
## and rail (z): what the shader's grid melts into and the silhouettes carry.
static func mean_of(pattern: int, storey: float, look: SceneBuildings) -> Vector3:
	var row := look.patterns[pattern]
	var text: String = row["text"]
	var open := 0.0
	var tone := 0.0
	var rail := 0.0
	for letter in text:
		var kind := look.kinds[look.kind_of(letter)]
		var width := minf(kind[SceneBuildings.K_WIDTH], float(row["pitch"]) - 0.3)
		var height := minf(kind[SceneBuildings.K_HEIGHT], storey - 0.05)
		var foot := minf(kind[SceneBuildings.K_RAIL], height)
		if int(kind[SceneBuildings.K_STYLE]) == SceneBuildings.Style.BALCONY:
			foot = 1.05
			width = float(row["pitch"]) - 0.3
			height = storey - 0.2
		var share := width * (height - foot) / (float(row["pitch"]) * storey)
		open += share
		tone += share * kind[SceneBuildings.K_TONE]
		rail += width * foot / (float(row["pitch"]) * storey)
	var count := float(text.length())
	return Vector3(open / count, tone / maxf(open, 1e-4), rail / count)


## The uniform rows of building_scene.gdshaderinc.
static func uniforms(look: SceneBuildings) -> Dictionary:
	var kind_a := PackedVector4Array()
	var kind_b := PackedVector4Array()
	var kind_c := PackedVector4Array()
	for list: PackedVector4Array in [kind_a, kind_b, kind_c]:
		list.resize(SceneBuildings.MAX_KINDS)
	for k in look.kinds.size():
		var v := look.kinds[k]
		kind_a[k] = Vector4(v[0], v[1], v[2], v[3])
		kind_b[k] = Vector4(v[4], v[5], v[6], v[7])
		kind_c[k] = Vector4(v[8], v[9], 0.0, 0.0)
	var pattern_a := PackedVector4Array()
	var pattern_b := PackedVector4Array()
	pattern_a.resize(SceneBuildings.MAX_PATTERNS)
	pattern_b.resize(SceneBuildings.MAX_PATTERNS)
	var pattern_mean := pattern_a.duplicate()
	var columns := PackedVector4Array()
	@warning_ignore("integer_division")
	columns.resize(SceneBuildings.MAX_COLUMNS / 4)
	var first := 0
	for k in look.patterns.size():
		var row := look.patterns[k]
		var text: String = row["text"]
		pattern_a[k] = Vector4(first, text.length(), row["pitch"], row["door"])
		pattern_b[k] = Vector4(
			row["base"],
			row["attic"],
			1.0 if row["set"] in [&"block", &"tower"] else 0.0,
			float(DOWNPIPE_WALL_M.get(row["set"], 0.0))
		)
		var mean := mean_of(k, 2.9, look)
		pattern_mean[k] = Vector4(mean.x, mean.y, mean.z, 0.0)
		for letter in text:
			@warning_ignore("integer_division")
			var at := first / 4
			var four := columns[at]
			four[first % 4] = look.kind_of(letter)
			columns[at] = four
			first += 1
	return {
		&"scene_kind_a": kind_a,
		&"scene_kind_b": kind_b,
		&"scene_kind_c": kind_c,
		&"scene_pattern_a": pattern_a,
		&"scene_pattern_b": pattern_b,
		&"scene_pattern_mean": pattern_mean,
		&"scene_columns": columns,
		&"scene_fields": linear(look.field_colours),
		&"scene_rails": linear(look.rail_colours),
		&"scene_homes": homes(SceneGround.life()),
		&"scene_cloth": cloth(SceneGround.life()),
		&"scene_shares":
		Vector4(
			look.renovated_share,
			clampf(look.lit_share * SceneGround.window_light(), 0.0, 1.0),
			look.glazed_share,
			look.panel_swing
		),
		&"scene_wear": Vector4(look.wear.x, look.wear.y, look.wear.z, look.joint_dark),
		&"scene_balcony_reach": MapScale.to_units(look.balcony_reach_m),
	}


## The shares of balconies with washing, flowers, stored things and a dish (null: none).
static func homes(life: SceneLife) -> Vector4:
	if life == null:
		return Vector4.ZERO
	return Vector4(life.washing_share, life.flowers_share, life.stored_share, life.dish_share)


## Eight colours of cloth and boxes.
static func cloth(life: SceneLife) -> PackedVector4Array:
	var out := linear(life.home_colours) if life != null else PackedVector4Array()
	out.resize(8)
	return out


static func linear(colours: PackedColorArray) -> PackedVector4Array:
	var out := PackedVector4Array()
	for colour in colours:
		var c := colour.srgb_to_linear()
		out.append(Vector4(c.r, c.g, c.b, 1.0))
	return out
