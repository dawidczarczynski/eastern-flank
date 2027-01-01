class_name MenuMusic
extends AudioStreamPlayer
## The music of the main menu and the loading screens: one track that repeats on the Music bus. It
## lives under the root, so it plays on through a scene change; it fades in when it starts and out
## once no node of GROUP (the main menu, a LoadingScreen) is left, then frees itself.

const TRACK := preload("res://assets/audio/music/high_ground_analysis.mp3")
## Nodes of this group keep the music playing while they are in the tree.
const GROUP := &"menu_music"
const FADE_IN := 2.5  # s
const FADE_OUT := 3.0  # s
## Longest step of a fade: the frame after a blocking load lasts seconds and would cut the music.
const MAX_STEP := 0.05  # s
const SILENT := 0.0001  # linear, -80 dB

static var _playing: MenuMusic

var _level := 0.0  # 0 silent .. 1 full


## Starts the music, or keeps the one that plays (a fade-out turns back); no-op without a tree.
static func start(tree: SceneTree) -> void:
	if tree == null:
		return
	if is_instance_valid(_playing) and not _playing.is_queued_for_deletion():
		return
	_playing = MenuMusic.new()
	tree.root.add_child.call_deferred(_playing)  # the root is busy during a scene's _ready


func _init() -> void:
	name = "MenuMusic"
	var track := TRACK.duplicate() as AudioStreamMP3
	track.loop = true
	stream = track
	SoundMix.setup_buses()  # an unknown bus would fall back to Master
	bus = &"Music"
	process_mode = Node.PROCESS_MODE_ALWAYS
	volume_db = linear_to_db(SILENT)


func _ready() -> void:
	play()


func _process(delta: float) -> void:
	if not fade(delta, get_tree().get_first_node_in_group(GROUP) != null):
		queue_free()


## One step of the fade towards full (`wanted`) or silence; false once it has faded out.
func fade(delta: float, wanted: bool) -> bool:
	var step := minf(delta, MAX_STEP)
	_level = move_toward(_level, 1.0 if wanted else 0.0, step / (FADE_IN if wanted else FADE_OUT))
	volume_db = linear_to_db(maxf(_level, SILENT))
	return wanted or _level > 0.0
