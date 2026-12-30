class_name MenuMusic
extends AudioStreamPlayer
## The music of the main menu: one track that repeats on the Music bus and fades in when the menu
## opens. It ends with the menu's scene.

const TRACK := preload("res://assets/audio/music/high_ground_analysis.mp3")
const FADE_IN := 2.5  # s
const SILENT_DB := -40.0


func _init() -> void:
	var track := TRACK.duplicate() as AudioStreamMP3
	track.loop = true
	stream = track
	bus = &"Music"


func _ready() -> void:
	volume_db = SILENT_DB
	play()
	(
		create_tween()
		. tween_property(self, "volume_db", 0.0, FADE_IN)
		. set_ease(Tween.EASE_OUT)
		. set_trans(Tween.TRANS_CUBIC)
	)
