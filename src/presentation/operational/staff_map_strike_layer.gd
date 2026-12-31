class_name StaffMapStrikeLayer
extends Control
## What the strike mode draws over the staff map in screen space (TASK-097b), in one node (few
## draw calls): the corners around the targets, the planned flight with the weapon's range (HUD v4,
## TASK-346h) while the mode is open, and the strike trail:
## one trace per missile (flies for the weapon's duration with its arc, wobble and glyph head, then
## stays as a faint trace), an animated effect
## where each ends (StaffMapStrikeFx), interception marks on the air-defence sites and the
## launcher marker at each launch hex (TASK-147: silhouette, launch tick, side chip, label). The
## data comes from StaffMapStrikeHud (targets) and StaffMapStrikeTrail (traces, bursts); the layer
## only reads them and re-draws when the camera moved (`layout`) or an arc grows.

const ARC_SEGMENTS := 24
const INTERCEPTOR_SEGMENTS := 12
## Apex of the interceptor arc (share of its length): flatter than a cruise missile.
const INTERCEPTOR_ARC := 0.2
const DOT_SEGMENTS := 48
const HEAD_SIZE := 16.0
const FAINT_ALPHA := 0.5
const MARK_RADIUS := 8.0
const RANGE_FILL := Color(90 / 255.0, 176 / 255.0, 1.0, 0.1)
const RANGE_SEGMENTS := 72
const RANGE_LARGEST := 1.1  # share of the larger screen side: a wider circle says nothing
const AIM_DASH := 7.0
const AIM_ARC := 0.2

## (Vector2i) -> Vector2: where the marker of the installation on a hex stands from its centre.
var installation_shift := Callable()
## (StringName) -> Rect2: the frame of a formation's symbol on the screen; empty when unknown.
var symbol_frame := Callable()
## (Vector2 ground, hex units) -> Vector2 screen, for the circle of the range.
var ground_to_screen := Callable()

var _palette: StaffMapPalette
var _screen_of_hex: Callable  # (Vector2i) -> Vector2
var _aim := {}  # {from: Vector2i, target (a mark), range_hexes, ok} of the target that is shown
var _trail: StaffMapStrikeTrail
var _targets: Array[Dictionary] = []  # {id, coord, installation, status, hovered}
var _viewer := 0
var _labels := true
var _label_font: Font


func _init() -> void:
	name = "StrikeLayer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	set_process(false)


func setup(palette: StaffMapPalette, screen_of_hex: Callable, trail: StaffMapStrikeTrail) -> void:
	_palette = palette
	_screen_of_hex = screen_of_hex
	_trail = trail


## `targets`: [{id, coord, installation (bool), status (&"legal" / &"conditional" / &"illegal"),
## hovered (bool)}]; empty hides the glows.
func set_targets(targets: Array[Dictionary], viewer: int) -> void:
	_targets = targets
	_viewer = viewer
	queue_redraw()


## The flight that is planned: a line from the launcher and the weapon's range; {} = none.
func set_aim(aim: Dictionary) -> void:
	if aim != _aim:
		_aim = aim
		queue_redraw()


func aim() -> Dictionary:
	return _aim


func target_count() -> int:
	return _targets.size()


## The status of the first target on `coord` (&"" when none), for tests.
func status_at(coord: Vector2i) -> StringName:
	for target in _targets:
		if target["coord"] == coord:
			return target["status"]
	return &""


## Launcher labels only at the zoom levels where counters are labelled (Z1 / Z2).
func set_labels(shown: bool) -> void:
	if shown != _labels:
		_labels = shown
		queue_redraw()


func labels_shown() -> bool:
	return _labels


## The camera moved or the trail changed: redraw, and animate while an arc grows.
func layout() -> void:
	set_process(_trail != null and _trail.animating())
	queue_redraw()


func _process(delta: float) -> void:
	_trail.clock += delta
	if not _trail.animating():
		set_process(false)
	queue_redraw()


func _draw() -> void:
	if _palette == null or not _screen_of_hex.is_valid():
		return
	if not _aim.is_empty():
		_draw_aim()
	for target in _targets:
		_draw_target(target)
	var markers := _trail.visible_launchers()
	for i in range(markers.size() - 1, -1, -1):  # the newest on top
		_draw_launcher(markers[i]["marker"], int(markers[i]["slot"]))
	for trace in _trail.traces:
		_draw_trace(trace)
	for burst in _trail.bursts:
		_draw_burst(burst)
	for head in heads():
		_draw_head(head)


## HUD v4: corners in the enemy's colour around a target, amber when it costs a level, white and
## thicker when pointed at or chosen; one that can not be struck is dimmed.
func _draw_target(target: Dictionary) -> void:
	var k := HudSize.factor()
	var box := target_box(target)
	var status: StringName = target["status"]
	if status != &"legal" and status != &"conditional":
		var radius := minf(box.size.x, box.size.y) * 0.5
		draw_circle(box.get_center(), radius, Color(HudColors.BACKGROUND, 0.5), true, -1.0, true)
		return
	var hovered: bool = target["hovered"]
	var ink := HudColors.side(_viewer == 1) if status == &"legal" else HudColors.WARN
	if hovered:
		ink = Color.WHITE
	for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		var tip := box.position + box.size * corner
		var inward := (Vector2.ONE - corner * 2.0) * 7.0 * k
		draw_polyline(
			PackedVector2Array([tip + Vector2(inward.x, 0), tip, tip + Vector2(0, inward.y)]),
			ink,
			HudPaint.stroke(2.5 if hovered else 1.6),
			true
		)


## The box the corners stand on: the badge of an installation, the symbol of a formation.
func target_box(target: Dictionary) -> Rect2:
	var k := HudSize.factor()
	var at: Vector2 = _screen_of_hex.call(target["coord"])
	if target["installation"]:
		at += _shift_at(target["coord"])
		return Rect2(at + Vector2(-19, -19) * k, Vector2(38, 41) * k)
	var frame := Rect2()
	if symbol_frame.is_valid():
		frame = symbol_frame.call(target["id"])
	if frame.size == Vector2.ZERO:
		frame = Rect2(at, Vector2.ZERO).grow(17.0 * k)
	return frame.grow(3.0 * k)


## Small rects along the planned flight, for the words beside the target to keep clear of.
func aim_rects() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	if not _aim.is_empty():
		for point in _aim_points(24):  # wide enough to count like a symbol
			rects.append(Rect2(point, Vector2.ZERO).grow(HudSize.px(14.0)))
	return rects


func _aim_points(count: int) -> PackedVector2Array:
	var from: Vector2 = _screen_of_hex.call(_aim["from"])
	var to := target_box(_aim["target"]).get_center()
	return StaffMapStrikeFlight.points(from, to, count, 1.0, AIM_ARC)


## The range around the launcher and a dashed arc from it to the target.
func _draw_aim() -> void:
	var from: Vector2 = _screen_of_hex.call(_aim["from"])
	var to := target_box(_aim["target"]).get_center()
	_draw_range()
	var dashes := maxi(ceili(from.distance_to(to) / HudSize.px(AIM_DASH)), 8)
	var points := _aim_points(dashes)
	var ink := Color(Color.WHITE, 0.9 if _aim["ok"] else 0.4)
	for i in range(0, points.size() - 1, 2):
		draw_line(points[i], points[i + 1], ink, HudPaint.stroke(1.6), true)
	draw_circle(from, HudSize.px(3.0), ink, true, -1.0, true)


func _draw_range() -> void:
	if not ground_to_screen.is_valid():
		return
	var centre := Hex.to_world(_aim["from"], 1.0)
	var ground := StaffMapAirDefence.ring(
		Vector2(centre.x, centre.z),
		StaffMapAirDefence.radius_units(int(_aim["range_hexes"])),
		RANGE_SEGMENTS
	)
	var ring := PackedVector2Array()
	var box := Rect2(ground_to_screen.call(ground[0]), Vector2.ZERO)
	for point in ground:
		ring.append(ground_to_screen.call(point))
		box = box.expand(ring[ring.size() - 1])
	if box.size.x > maxf(size.x, size.y) * RANGE_LARGEST:
		return
	draw_colored_polygon(ring, RANGE_FILL)
	ring.append(ring[0])
	draw_polyline(ring, Color(HudColors.ICE, 0.8), HudPaint.stroke(1.2), true)
	var top := ring[0]
	for point in ring:
		if point.y < top.y:
			top = point
	HudPaint.text(
		self,
		top - Vector2(0.0, HudSize.px(5.0)),
		StaffMapStrike.range_text(_aim["range_hexes"]),
		11,
		HudColors.ICE,
		true,
		HudPaint.Align.CENTER
	)


func _shift_at(coord: Vector2i) -> Vector2:
	if installation_shift.is_valid():
		return installation_shift.call(coord)
	return StaffMapInstallations.OFFSET


func _draw_trace(trace: Dictionary) -> void:
	var look := _look(trace)
	var colour := look.shade(StaffMapFormations.side_colour(_palette, trace["player"]))
	var progress := _trail.progress(trace)
	if progress <= 0.0:
		return
	var points := _points(trace, progress)
	if points.size() >= 2:
		if _trail.finished(trace):
			_polyline(points, Color(colour, FAINT_ALPHA), 2.0, look.dotted)
		else:
			_polyline(points, Color(colour, 0.35), 1.5, look.dotted)
			var keep := maxi(2, ceili(points.size() * look.trail_length))
			_polyline(points.slice(points.size() - keep), Color(colour, 0.95), 2.5, look.dotted)
	var defender := StaffMapFormations.side_colour(_palette, 1 - int(trace["player"]))
	_draw_interceptor(trace, defender)
	for mark: Dictionary in trace["marks"]:
		_draw_mark(_screen_of_hex.call(mark["coord"]), int(mark["count"]), defender)
	if int(trace.get("more", 0)) > 0:
		var font := HudTheme.mono(700, 0)
		var label := "+%d" % int(trace.get("more", 0))
		draw_string(
			font,
			_end_point(trace) + Vector2(12.0, -12.0),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			11,
			_palette.ui_text
		)


## The interceptor an air-defence site fires at an intercepted missile: a short arc from the site
## to the point where the missile is shot down, with a bright head while it flies and a faint line
## once it has arrived.
func _draw_interceptor(trace: Dictionary, colour: Color) -> void:
	var at := _trail.interceptor_progress(trace)
	if at <= 0.0:
		return
	var site: Vector2 = (
		_screen_of_hex.call(trace["interceptor"]["from"]) + _shift_at(trace["interceptor"]["from"])
	)
	var target := _burst_point(trace)
	var points := PackedVector2Array()
	for i in INTERCEPTOR_SEGMENTS + 1:
		var t := at * float(i) / INTERCEPTOR_SEGMENTS
		points.append(StaffMapStrikeFlight.point(site, target, t, INTERCEPTOR_ARC))
	if at >= 1.0:
		draw_polyline(points, Color(colour, FAINT_ALPHA), 1.5, true)
		return
	draw_polyline(points, Color(colour, 0.4), 1.5, true)
	var tail := points.slice(maxi(points.size() - 4, 0))
	draw_polyline(tail, Color(colour, 0.95), 2.5, true)
	draw_circle(points[points.size() - 1], 3.0, colour.lightened(0.4))


## One solid or dotted (every other segment) polyline.
func _polyline(points: PackedVector2Array, colour: Color, width: float, dotted: bool) -> void:
	if not dotted:
		draw_polyline(points, colour, width, true)
		return
	for i in range(0, points.size() - 1, 2):
		draw_line(points[i], points[i + 1], colour, width, true)


## The first `progress` of a trace's flight, in screen pixels.
func _points(trace: Dictionary, progress: float) -> PackedVector2Array:
	var look := _look(trace)
	var from: Vector2 = _screen_of_hex.call(trace["from"])
	return StaffMapStrikeFlight.points(
		from,
		_end_point(trace),
		DOT_SEGMENTS if look.dotted else ARC_SEGMENTS,
		progress,
		look.arc_height,
		_bow(trace),
		float(trace["lateral"]),
		look.wobble,
		int(trace.get("seed", 0))
	)


## The weapon's look of a trace (the default look for a hand-made trace without one).
func _look(trace: Dictionary) -> StrikeWeaponLook:
	var look: Variant = trace.get("look")
	if look is StrikeWeaponLook:
		return look
	return StrikeWeaponLook.for_means(trace.get("means", &""))


## The per-missile variation of the arc, damped so the weapon's own arc height stays readable.
func _bow(trace: Dictionary) -> float:
	return 1.0 + (float(trace["bow"]) - 1.0) * 0.25


## The missiles in flight now: [{at, angle, look, colour}] (one head per missile, drawn in
## `_draw`); empty before launch and after impact.
func heads() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if _palette == null or not _screen_of_hex.is_valid() or _trail == null:
		return list
	for trace in _trail.traces:
		var progress := _trail.progress(trace)
		if progress <= 0.0 or _trail.finished(trace):
			continue
		var look := _look(trace)
		var from: Vector2 = _screen_of_hex.call(trace["from"])
		var to := _end_point(trace)
		var bow := _bow(trace)
		var lateral := float(trace["lateral"])
		var seed_value := int(trace.get("seed", 0))
		var direction := StaffMapStrikeFlight.heading(
			from, to, progress, look.arc_height, bow, lateral, look.wobble, seed_value
		)
		(
			list
			. append(
				{
					"at":
					StaffMapStrikeFlight.point(
						from, to, progress, look.arc_height, bow, lateral, look.wobble, seed_value
					),
					"angle": direction.angle(),
					"look": look,
					"colour": look.shade(StaffMapFormations.side_colour(_palette, trace["player"])),
				}
			)
		)
	return list


func _draw_head(head: Dictionary) -> void:
	var look: StrikeWeaponLook = head["look"]
	var colour: Color = head["colour"]
	draw_circle(head["at"], HEAD_SIZE * 0.45, Color(_palette.map_void, 0.6))
	StaffMapWeaponGlyph.draw_glyph(
		self, look.glyph, head["at"], HEAD_SIZE, colour.lightened(0.35), float(head["angle"]), 1.6
	)


## Where a trace's full arc ends on screen: the target (plus its offset). An intercepted missile
## flies the same arc but is shot down short of it (`_burst_point`).
func _end_point(item: Dictionary) -> Vector2:
	var offset: Vector2 = item["offset"]
	var coord: Vector2i = item["coord"] if item.has("coord") else item["to"]
	var at: Vector2 = _screen_of_hex.call(coord)
	if item["class_id"] != &"formation":
		at += _shift_at(coord)  # the marker may stand beside the hex centre
	return at + offset


## Where a burst plays: the target, or for an intercepted missile the point of its arc where it is
## shot down.
func _burst_point(burst: Dictionary) -> Vector2:
	var end := _end_point(burst)
	if burst["outcome"] != StaffMapStrikeTrail.INTERCEPTED:
		return end
	var look := _look(burst)
	return StaffMapStrikeFlight.point(
		_screen_of_hex.call(_origin_of(burst)),
		end,
		StaffMapStrikeTrail.cut_of(burst),
		look.arc_height,
		_bow(burst),
		float(burst["lateral"]),
		look.wobble,
		int(burst.get("seed", 0))
	)


## The launching hex of a burst's strike (its trace's `from`).
func _origin_of(item: Dictionary) -> Vector2i:
	if item.has("from"):
		return item["from"]
	for trace in _trail.traces:
		if trace["strike"] == item["strike"]:
			return trace["from"]
	return item["coord"]


func _draw_mark(at: Vector2, count: int, colour: Color) -> void:
	draw_arc(at, MARK_RADIUS, 0.0, TAU, 16, colour, 1.5, true)
	var d := MARK_RADIUS * 0.55
	draw_line(at + Vector2(-d, -d), at + Vector2(d, d), colour, 1.5, true)
	draw_line(at + Vector2(-d, d), at + Vector2(d, -d), colour, 1.5, true)
	if count > 0:
		var font := HudTheme.mono(700, 0)
		draw_string(
			font,
			at + Vector2(MARK_RADIUS + 3.0, 4.0),
			"×%d" % count,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			11,
			_palette.ui_text
		)


func _draw_burst(burst: Dictionary) -> void:
	StaffMapStrikeFx.draw(
		self, burst, _trail.burst_age(burst), _burst_point(burst), burst_colour(burst["outcome"])
	)


## The burst colour of an outcome: hit red, intercepted amber, missed grey.
func burst_colour(outcome: StringName) -> Color:
	match outcome:
		StaffMapStrikeTrail.HIT:
			return _palette.ui_alert
		StaffMapStrikeTrail.INTERCEPTED:
			return _palette.ui_amber
	return UiPalette.HUD_MUTED


## One launcher marker (variant B): the launch tick on the launch hex centre with its single pulse,
## the silhouette 6 px above it (pop-in, map.void halo), the side chip at its top-left and the
## platform label under the tick; stacked markers sit up-right of the newest, fainter. An aircraft
## is not parked: it flies in from behind the launch point facing the target, launches and turns
## away (StaffMapLauncherFlyover); its tick and label stay at the launch point.
func _draw_launcher(marker: Dictionary, slot: int) -> void:
	var age := _trail.launcher_age(marker)
	var kind: Variant = marker["kind"]
	var aircraft := StaffMapLauncherFlyover.is_aircraft(kind)
	var alpha := _trail.launcher_alpha(marker)
	if not aircraft:
		alpha *= StaffMapLauncherMarker.stack_alpha(slot)
	var player := int(marker["player"])
	var colour := StaffMapFormations.side_colour(_palette, player)
	var tick: Vector2 = _screen_of_hex.call(marker["origin"])
	if slot == 0 and alpha > 0.0:
		var pulse_age := age - (StaffMapLauncherMarker.lead_in(kind) if aircraft else 0.0)
		_draw_tick(tick, StaffMapLauncherMarker.pulse(pulse_age), alpha)
	if aircraft:
		var flyover := StaffMapLauncherFlyover.variant(int(marker.get("strike", 0)))
		var target: Vector2 = _screen_of_hex.call(marker.get("to", marker["origin"]))
		var pose := StaffMapLauncherFlyover.pose(
			age, tick, target, flyover["side"], flyover["lateral"]
		)
		var plane_alpha := float(pose["alpha"])
		if plane_alpha > 0.0:
			var heading: Vector2 = pose["heading"]
			_draw_glyph(kind, pose["at"], heading.angle(), 1.0, colour, plane_alpha)
			var corner: Vector2 = pose["at"] - Vector2.ONE * StaffMapLauncherMarker.GLYPH_PX * 0.5
			_draw_side_chip(
				corner, player, Color(colour, plane_alpha), Color(_palette.map_void, plane_alpha)
			)
	elif alpha > 0.0:
		var box := StaffMapLauncherMarker.glyph_rect(StaffMapLauncherMarker.pop_scale(age))
		box.position += tick + StaffMapLauncherMarker.stack_offset(slot)
		var scale := box.size.x / StaffMapLauncherMarker.GLYPH_PX
		_draw_glyph(kind, box.get_center(), 0.0, scale, colour, alpha)
		_draw_side_chip(box.position, player, Color(colour, alpha), Color(_palette.map_void, alpha))
	if _labels and slot == 0 and alpha > 0.0 and str(marker["label"]) != "":
		_draw_launcher_label(tick, TranslationServer.translate(marker["label"]), alpha)


## The launch tick ring and its pulse ({radius, alpha} of StaffMapLauncherMarker.pulse).
func _draw_tick(tick: Vector2, ring: Dictionary, alpha: float) -> void:
	var width := StaffMapLauncherMarker.TICK_WIDTH
	var ink := Color(_palette.ui_text, alpha)
	draw_arc(tick, StaffMapLauncherMarker.TICK_RADIUS, 0.0, TAU, 20, ink, width, true)
	if float(ring["alpha"]) > 0.0:
		var pulse := Color(_palette.ui_text, float(ring["alpha"]) * alpha)
		draw_arc(tick, ring["radius"], 0.0, TAU, 24, pulse, width, true)


## A launcher silhouette of GLYPH_PX * `scale` centred on `centre`, its nose turned to `angle`
## (0 = the drawing's nose to the right), filled in `colour` over a map.void halo.
func _draw_glyph(
	kind: Variant, centre: Vector2, angle: float, scale: float, colour: Color, alpha: float
) -> void:
	var shape := StaffMapLauncherGlyphs.shape(kind)
	var halo := Color(_palette.map_void, alpha)
	var fill := Color(colour, alpha)
	var factor := StaffMapLauncherMarker.GLYPH_PX * scale / StaffMapLauncherGlyphs.BOX
	var fills: Array[PackedVector2Array] = []
	for polygon: PackedVector2Array in shape["fills"]:
		fills.append(_placed(polygon, centre, factor, angle))
	for polygon in fills:
		var ring := polygon.duplicate()
		ring.append(polygon[0])
		draw_polyline(ring, halo, StaffMapLauncherMarker.HALO_PX, true)
	for polygon in fills:
		draw_colored_polygon(polygon, fill)
	for polygon: PackedVector2Array in shape["cutouts"]:
		draw_colored_polygon(_placed(polygon, centre, factor, angle), halo)


## A polygon of the 24-unit glyph box scaled, turned about the box centre and centred on `centre`.
static func _placed(
	polygon: PackedVector2Array, centre: Vector2, scale: float, angle := 0.0
) -> PackedVector2Array:
	var middle := Vector2.ONE * StaffMapLauncherGlyphs.BOX * 0.5
	var points := PackedVector2Array()
	points.resize(polygon.size())
	for i in polygon.size():
		points[i] = centre + ((polygon[i] - middle) * scale).rotated(angle)
	return points


## The mini side chip at the glyph's top-left: own rectangle 9 x 6.5, enemy diamond 9 x 9 (as
## drawn in the mockup); the shape follows the side colour (StaffMapFormations.side_colour).
func _draw_side_chip(corner: Vector2, player: int, fill: Color, halo: Color) -> void:
	var points: PackedVector2Array
	if player == 0:
		var at := corner + Vector2(-3.0, -3.0)
		points = PackedVector2Array(
			[at, at + Vector2(9.0, 0.0), at + Vector2(9.0, 6.5), at + Vector2(0.0, 6.5)]
		)
	else:
		var c := corner + Vector2(1.5, 1.0)
		points = PackedVector2Array(
			[c + Vector2(0, -4.5), c + Vector2(4.5, 0), c + Vector2(0, 4.5), c + Vector2(-4.5, 0)]
		)
	draw_colored_polygon(points, fill)
	var ring := points.duplicate()
	ring.append(points[0])
	draw_polyline(ring, halo, 1.2, true)


## The platform label centred under the launch tick (IBM Plex Sans Condensed 500 11, 3 px halo).
func _draw_launcher_label(tick: Vector2, text: String, alpha: float) -> void:
	if _label_font == null:
		_label_font = HudTheme.font("IBMPlexSansCondensed-Medium")
	var size := StaffMapLauncherMarker.LABEL_SIZE
	var width := _label_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var top := (
		StaffMapLauncherMarker.TICK_RADIUS
		+ StaffMapLauncherMarker.LABEL_GAP
		+ _label_font.get_ascent(size)
	)
	var origin := tick + Vector2(-width * 0.5, top)
	draw_string_outline(
		_label_font,
		origin,
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		size,
		StaffMapLauncherMarker.LABEL_HALO_PX,
		Color(StaffMapPlaceLayer.HALO, alpha)
	)
	draw_string(
		_label_font,
		origin,
		text,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		size,
		Color(_palette.ui_text, alpha)
	)
