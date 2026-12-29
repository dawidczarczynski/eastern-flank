extends SceneTree
## Saves a picture as JPEG (tools/menu_backdrop.sh): to_jpg.gd -- in.png out.jpg


func _initialize() -> void:
	var paths := OS.get_cmdline_user_args()
	var picture := Image.load_from_file(paths[0])
	var failed := picture == null or picture.save_jpg(paths[1], 0.84) != OK
	quit(1 if failed else 0)
