extends SceneTree
## Runs a check that needs real frames: `godot --headless --path . -s res://tests/run_probe.gd --
## <script>`. The script is a Node; it prints its findings and frees itself, which ends the run.
## Loaded here, not named as the main script: the game's resources load only once the engine is up.

const LONGEST_SECONDS := 60.0


func _initialize() -> void:
	TerrainTextures.cache_dir = ""  # nothing goes into the player's cache folder
	MeshLods.cache_dir = ""
	ComputeShaders.cache_dir = ""
	var script: GDScript = load(OS.get_cmdline_user_args()[0])
	var probe: Node = script.new()
	probe.tree_exited.connect(quit)
	root.add_child.call_deferred(probe)
	create_timer(LONGEST_SECONDS).timeout.connect(quit)
