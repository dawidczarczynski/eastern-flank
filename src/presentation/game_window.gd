class_name GameWindow
extends RefCounted
## The game's window: full screen or a window (GameSettings.load_full_screen). Only a real run of
## the game changes its window: tests and the tools (`--script`) keep the size they started with.

static var _started := false


## Applies the stored choice once per run, in whichever scene the game starts.
static func start(path: String = GameSettings.PATH) -> void:
	if _started:
		return
	_started = true
	apply(GameSettings.load_full_screen(path))


static func apply(full_screen: bool) -> void:
	if not _is_game_run():
		return
	var window := (Engine.get_main_loop() as SceneTree).root
	var wanted := mode_for(full_screen, window.mode)
	if window.mode != wanted:
		window.mode = wanted


## The mode for the choice; a window that is not full screen already keeps its mode (maximized).
static func mode_for(full_screen: bool, current: Window.Mode) -> Window.Mode:
	if full_screen:
		return Window.MODE_FULLSCREEN
	if current in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]:
		return Window.MODE_WINDOWED
	return current


## False for headless runs, tools (their SceneTree has a script) and the editor's Game tab.
static func _is_game_run() -> bool:
	return (
		DisplayServer.get_name() != "headless"
		and Engine.get_main_loop().get_script() == null
		and not Engine.is_embedded_in_editor()
	)
