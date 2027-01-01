class_name GroundMarksView
extends Node3D
## The ground decals of TASK-058: one Decal node per track or tyre mark. Craters, scorch and
## the burnt ground of wrecks go into the map's damage field instead (TASK-238, `damage_source`;
## DamageField: a stamp per mark, no node, no cap); tracks stay decals – short-lived, bounded by
## the pool and revealed along their length while the vehicle drives, which a stamp cannot do.
## Decals project only onto the terrain and grass visual layers (MapView), so units and trees are
## never covered. At most `max_decals` exist (GraphicsQuality "decals_max"); GroundMarks.Pool
## decides which one goes when it is full. New marks fade in over FADE_IN.
## The view holds no game state – BattleController feeds it while the matching animation plays.
## In the chunked world (TASK-072b) it is the "marks" layer of MapView's ChunkManager: a decal is
## shown only while its chunk (TreeField.CHUNK_SIZE, by the decal's centre) is live, and hidden –
## not dropped, so reveal levels and the pool stay – when the camera moves away.

## Decals project onto the terrain layer and the grass layer only (the grass would otherwise hide
## the marks on plains: blades are tinted like the ground below them). Units, trees, bushes, rocks
## and overlays stay on layer 1 and are never covered.
const CULL_MASK := MapView.TERRAIN_LAYER_MASK | MapView.GRASS_LAYER_MASK
const FADE_IN := 0.3
## Height of the projection box, centred on the ground height at the mark.
const BOX_HEIGHT := 0.6
## The box edges fade out over this much, so a mark stays solid on slopes within the box.
const EDGE_FADE := 0.08
const TEXTURE_SIZE := 128
const TRACK_ALPHA := 0.85
## The same with real_tracks: turned earth instead of near-black bars, and its paint (times the
## texture's colour).
const EARTH_ALPHA := 0.62
const EARTH := Color(2.0, 1.95, 1.8)
const CRATER_ALPHA := 1.0
const SCORCH_ALPHA := 1.0

## Reveal steps of a growing track mark (one cached texture per step and kind).
const REVEAL_LEVELS := 32
const _LEVEL_META := &"reveal_level"

static var _textures := {}
static var _reveal_textures := {}

## Callable() -> DamageField: where craters, scorch and burnt ground go (MapView.damage); without
## it they are decals as before (tests, the debug demo without a map).
var damage_source := Callable()

## Track marks end at the real rear of the hull and overlap by a metre instead of the hex-sized
## values (battle look, TASK-317f).
var real_tracks := false

var _pool: GroundMarks.Pool = GroundMarks.Pool.new(0)
## Registered with a ChunkManager: decals show only in live chunks (else always).
var _chunked := false
## Vector2i chunk -> true for the live chunks.
var _live: Dictionary = {}


## `max_decals` from GraphicsQuality.features (0 = no marks at all).
func setup(max_decals: int) -> void:
	for child in get_children():
		remove_child(child)
		child.free()
	_pool = GroundMarks.Pool.new(max_decals)


## The decals as the "marks" chunk layer over `area` (the terrain).
func chunk_layer(area: Rect2) -> ChunkLayer:
	_chunked = true
	_live.clear()
	for decal in decals():
		_refresh_visible(decal)
	return ChunkLayer.new(&"marks", TreeField.CHUNK_SIZE, area, build_chunk, free_chunk)


## Shows the decals of `chunk` (ChunkLayer.build_chunk; marks have no plan).
func build_chunk(chunk: Vector2i, _plan: Variant) -> void:
	_live[chunk] = true
	_refresh_chunk(chunk)


## Hides the decals of `chunk`.
func free_chunk(chunk: Vector2i) -> void:
	_live.erase(chunk)
	_refresh_chunk(chunk)


func _refresh_chunk(chunk: Vector2i) -> void:
	for decal in decals():
		if TreeField.chunk_of(decal.position) == chunk:
			_refresh_visible(decal)


## A decal shows when its reveal level (growing tracks) is above 0 and its chunk is live.
func _refresh_visible(decal: Decal) -> void:
	var level: int = decal.get_meta(_LEVEL_META, 1)
	decal.visible = level > 0 and (not _chunked or _live.has(TreeField.chunk_of(decal.position)))


func is_active() -> bool:
	return _pool.max_count > 0


## Number of live decals.
func decal_count() -> int:
	return _pool.size()


func decals() -> Array[Decal]:
	var nodes: Array[Decal] = []
	for child in get_children():
		if child is Decal and not child.is_queued_for_deletion():
			nodes.append(child)
	return nodes


## Adds the decals of `marks` (GroundMarks dictionaries); with `animate` they fade in.
## Craters, scorch and burnt ground become stamps of the damage field when there is one (even
## with decals off).
func add_marks(marks: Array[Dictionary], animate := true) -> void:
	var field: DamageField = damage_source.call() if damage_source.is_valid() else null
	if field != null:
		field.add_marks(marks)  # the field kinds only, as one batch
	for mark in marks:
		if field != null and DamageStamp.is_field_kind(mark["kind"]):
			continue
		if is_active():
			_add(mark, animate)


## How far a track mark reaches into its neighbour (world units).
func track_overlap() -> float:
	return (
		EffectSizes.units(GroundMarks.TRACK_OVERLAP_M) if real_tracks else GroundMarks.TRACK_OVERLAP
	)


## How far behind the middle of the vehicle its mark ends (world units).
func track_rear() -> float:
	return (
		EffectSizes.units(GroundMarks.TRACK_REAR_M)
		if real_tracks
		else GroundMarks.TRACK_REAR_OFFSET
	)


## Adds the track or tyre marks of `marks` with nothing revealed yet (invisible) and returns
## their decals in the same order; BattleController grows them with `set_reveal()`.
func add_growing_tracks(marks: Array[Dictionary]) -> Array[Decal]:
	var nodes: Array[Decal] = []
	if not is_active():
		return nodes
	for mark in marks:
		var decal := _add(mark, false)
		decal.set_meta(&"mark_length", mark["length"])
		_set_level(decal, 0)
		nodes.append(decal)
	return nodes


## Reveals `fraction` (0..1) of a track decal from add_growing_tracks(), measured along its
## length from the start. Ignores decals that were evicted or freed meanwhile.
func set_reveal(decal: Decal, fraction: float) -> void:
	if not is_instance_valid(decal) or decal.is_queued_for_deletion():
		return
	var length: float = decal.get_meta(&"mark_length", 0.0)
	var overlap := track_overlap()
	var cut := (overlap * 0.5 + clampf(fraction, 0.0, 1.0) * length) / (length + overlap)
	var level := REVEAL_LEVELS if fraction >= 1.0 else floori(cut * REVEAL_LEVELS)
	_set_level(decal, level)


func _set_level(decal: Decal, level: int) -> void:
	if decal.get_meta(_LEVEL_META, -1) == level:
		return
	decal.set_meta(_LEVEL_META, level)
	_refresh_visible(decal)
	if level > 0:
		decal.texture_albedo = _reveal_texture(decal.get_meta(&"mark_kind"), level)


func _add(mark: Dictionary, animate: bool) -> Decal:
	var kind: StringName = mark["kind"]
	var decal := Decal.new()
	decal.name = "Mark_%s" % kind
	decal.set_meta(&"mark_kind", kind)
	decal.cull_mask = CULL_MASK
	decal.texture_albedo = _texture(kind)
	decal.upper_fade = EDGE_FADE
	decal.lower_fade = EDGE_FADE
	var long_side: float = mark["length"]
	if kind == GroundMarks.KIND_TRACK or kind == GroundMarks.KIND_TYRE:
		long_side += track_overlap()
	decal.size = Vector3(long_side, BOX_HEIGHT, mark["width"])
	decal.transform = Transform3D(
		Basis(Vector3.UP, mark["yaw"]) * Basis(Vector3.BACK, mark["pitch"]), mark["center"]
	)
	var alpha := _alpha(kind)
	var paint := Color.WHITE
	if real_tracks and kind in [GroundMarks.KIND_TRACK, GroundMarks.KIND_TYRE]:
		alpha = EARTH_ALPHA
		paint = EARTH
	decal.modulate = Color(paint, 0.0 if animate else alpha)
	add_child(decal)
	_refresh_visible(decal)
	if animate:
		decal.create_tween().tween_property(decal, "modulate:a", alpha, FADE_IN)
	for evicted: Decal in _pool.add(kind, decal):
		evicted.queue_free()
	return decal


static func _alpha(kind: StringName) -> float:
	match kind:
		GroundMarks.KIND_TRACK, GroundMarks.KIND_TYRE:
			return TRACK_ALPHA
		GroundMarks.KIND_CRATER:
			return CRATER_ALPHA
		_:
			return SCORCH_ALPHA


static func _reveal_texture(kind: StringName, level: int) -> Texture2D:
	if level >= REVEAL_LEVELS:
		return _texture(kind)
	var key := "%s_%d" % [kind, level]
	if not _reveal_textures.has(key):
		var base := DecalTextures.tread(TEXTURE_SIZE)
		if kind == GroundMarks.KIND_TYRE:
			base = DecalTextures.tyre(TEXTURE_SIZE)
		var image := DecalTextures.revealed(base, float(level) / REVEAL_LEVELS)
		_reveal_textures[key] = ImageTexture.create_from_image(image)
	return _reveal_textures[key]


static func _texture(kind: StringName) -> ImageTexture:
	if not _textures.has(kind):
		var image: Image
		match kind:
			GroundMarks.KIND_TRACK:
				image = DecalTextures.tread(TEXTURE_SIZE)
			GroundMarks.KIND_TYRE:
				image = DecalTextures.tyre(TEXTURE_SIZE)
			GroundMarks.KIND_CRATER:
				image = DecalTextures.crater(TEXTURE_SIZE)
			GroundMarks.KIND_BURNT:
				image = DecalTextures.burnt_ground(TEXTURE_SIZE)
			_:
				image = DecalTextures.scorch(TEXTURE_SIZE)
		_textures[kind] = ImageTexture.create_from_image(image)
	return _textures[kind]


## Screenshot debug demo (tools/screenshot.gd, SCREENSHOT_MARKS): a scripted move and rocket
## strike around `unit` (drawn at world point `at`) without animation – tracks leading past it,
## craters and a scorch patch to its right. `pitch` = 250 m in world units, `ground` =
## MapView.ground_point.
func debug_demo(unit: Unit, at: Vector3, pitch: float, ground: Callable) -> void:
	var points := PackedVector3Array()
	for i in range(-2, 3):
		points.append(ground.call(at + Vector3(i - 0.5, 0.0, 0.866) * pitch))
	var marks := GroundMarks.track_segments(
		points, unit.definition.unit_class, unit.definition.mobility
	)
	if marks.is_empty():  # not a vehicle: show the tank marks anyway
		marks = GroundMarks.track_segments(points, &"tank")
	# The last segment is only 60 % revealed, as in the middle of a move.
	var growing := add_growing_tracks(marks)
	for i in growing.size():
		set_reveal(growing[i], 0.6 if i == growing.size() - 1 else 1.0)
	marks.clear()
	var strike: Vector3 = ground.call(at + Vector3(2.5, 0.0, -0.866) * pitch)
	marks.append_array(GroundMarks.craters(1, strike, 1250.0, 750.0, false))
	marks.append_array(GroundMarks.impact_scorch(1, strike, 1250.0, 750.0, false))
	var burnt: Vector3 = ground.call(at + Vector3(1.0, 0.0, -1.732) * pitch)
	marks.append(GroundMarks.death_scorch(2, burnt))
	add_marks(marks, false)
