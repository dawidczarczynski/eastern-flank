class_name TownPitches
extends RefCounted
## The markings of the sports pitches (TASK-274c): an outline and a centre line as painted strips on
## the ground (TownParking's pieces; RoadRibbonChunks draws them), the frame of the goals that
## TownPlaces puts at its ends. Pure geometry in metres; a pitch is planned once.

## Steps in which the frame shrinks until it fits, and its smallest share.
const SHRINK := 0.94
const LEAST := 0.45

var _fields: Array[PackedVector2Array] = []
var _boxes: Array[Rect2] = []
var _line_m := 0.1


## TOWN_GREEN_OFF=1: none, as TownGreen.
func _init(ground: TownGround, rules: TownGreenRules) -> void:
	_line_m = rules.pitch_line_m
	if OS.get_environment("TOWN_GREEN_OFF") == "1":
		return
	var kinds := TownPavingRules.kinds_of(rules.pitch_tags)
	for area in ground.areas():
		if not area.kind in kinds:
			continue
		var field := field_of(area, rules)
		if not field.is_empty():
			_fields.append(field)
			_boxes.append(area.bounds())


## The corners of the marked field of `area` (the first two along its long side), empty when it is
## smaller than pitch_min_m2 or holds no rectangle of a sensible size.
static func field_of(area: TownArea, rules: TownGreenRules) -> PackedVector2Array:
	if TownParking.area_m2(area) < rules.pitch_min_m2:
		return PackedVector2Array()
	var frame := TownPlaces._framed(area)
	var rings: Array[PackedVector2Array] = frame[1]
	var box := TownPlaces._box(rings[0])
	var edge := rules.pitch_edge_m
	var share := 1.0
	while share >= LEAST:
		var size := box.size * share
		var room := Rect2(box.get_center() - size * 0.5, size)
		if TownPlaces._holds(rings, room.grow(-0.05)):
			var field := room.grow(-edge)
			var out := PackedVector2Array()
			for c: Vector2 in [Vector2.ZERO, Vector2(1, 0), Vector2.ONE, Vector2(0, 1)]:
				out.append(TownPlaces._back(frame[0], field.position + field.size * c))
			return out
		share *= SHRINK
	return PackedVector2Array()


## The lines of a field: [from, to] each.
static func lines_of(field: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for k in 4:
		out.append(PackedVector2Array([field[k], field[(k + 1) % 4]]))
	out.append(PackedVector2Array([(field[0] + field[1]) * 0.5, (field[2] + field[3]) * 0.5]))
	return out


## Appends the lines whose pieces have their middle in `rect`, as TownParking.append.
func append(out: RoadRibbons.MeshArrays, rect: Rect2, owns: Callable, mpu: float) -> void:
	for n in _fields.size():
		if not _boxes[n].intersects(rect, true):
			continue
		for line in lines_of(_fields[n]):
			var length := line[0].distance_to(line[1])
			var parts := maxi(ceili(length / TownParking.PIECE_M), 1)
			var along := (line[1] - line[0]) / length
			for p in parts:
				TownParking._piece(
					out,
					line[0].lerp(line[1], float(p) / parts),
					line[0].lerp(line[1], float(p + 1) / parts),
					Vector2(-along.y, along.x),
					[length * p / parts, _line_m * 0.5, TownPavingLook.Paint.KERB_LINE, 1.0],
					owns,
					mpu
				)
