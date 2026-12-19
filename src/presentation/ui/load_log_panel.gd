class_name LoadLogPanel
extends Control
## The terrain viewer's live load log (TASK-276, devtools only): two dark mono panels on the
## loading screen, beside its centred notice – left the LoadTimeline stages as they open and
## close (the running one amber, newest at the bottom, following the end when long), right what
## every thread runs (LoadJobs) and how far each chunk layer is (ChunkManager.progress()).
## Refreshed every REFRESH_MSEC on the frames the main thread gets; a main-thread gap longer than
## LoadLogText.BLOCK_NOTE_MS is noted with the stage it blocked in. It owns the LoadJobs registry
## it is given and turns it off when it leaves the tree (with the loading screen).

const REFRESH_MSEC := 250
const FONT_SIZE := 11
const MARGIN := 16.0
const STAGE_WIDTH := 0.36  # share of the screen width
const SIDE_WIDTH := 0.34
const MAX_NOTES := 4

var _jobs: LoadJobs
var _progress: Callable
var _stages: RichTextLabel
var _side: RichTextLabel
var _last_refresh := -REFRESH_MSEC
var _last_frame := -1
var _last_stage := ""
var _notes: PackedStringArray = []


## `jobs`: the registry to show (turned off with the panel); `progress` () -> Dictionary of
## ChunkManager.progress() ({} while there are no chunks yet).
func _init(jobs: LoadJobs = null, progress := Callable()) -> void:
	name = "LoadLogPanel"
	_jobs = jobs
	_progress = progress
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stages = _panel(0.0, STAGE_WIDTH, "StageLog")
	_side = _panel(1.0 - SIDE_WIDTH, 1.0, "Threads")


func _ready() -> void:
	refresh()


func _exit_tree() -> void:
	if _jobs != null:
		LoadJobs.stop(_jobs)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _last_frame >= 0:
		var note := LoadLogText.block_note(now - _last_frame, _last_stage)
		if note != "":
			_notes.append(note)
			if _notes.size() > MAX_NOTES:
				_notes.remove_at(0)
	_last_frame = now
	if now - _last_refresh >= REFRESH_MSEC:
		refresh()


## Rebuilds both panels from the active timeline, the registry and the chunk progress now.
func refresh() -> void:
	_last_refresh = Time.get_ticks_msec()
	var timeline := LoadTimeline.active
	var stages: Array[Dictionary] = timeline.stages() if timeline != null else []
	_last_stage = LoadLogText.running_stage(stages)
	var text := PackedStringArray()
	text.append(_amber("LOAD STAGES"))
	if timeline != null:
		text.append(_muted("%s  %.1f s" % [timeline.title, timeline.total_ms() / 1000.0]))
	for line in LoadLogText.stage_lines(stages):
		var escaped := _escape(line["text"])
		text.append(_amber(escaped) if line["running"] else escaped)
	_stages.text = "\n".join(text)
	var side := PackedStringArray()
	side.append(_amber("THREADS"))
	var rows: Array[Dictionary] = _jobs.rows() if _jobs != null else []
	var lines := LoadLogText.thread_lines(
		rows,
		_jobs.queued() if _jobs != null else 0,
		_jobs.running() if _jobs != null else 0,
		_last_stage
	)
	side.append(_muted(lines[0]))
	for k in range(1, lines.size()):
		side.append(_escape(lines[k]))
	for note in _notes:
		side.append(_amber(_escape(note)))
	side.append("")
	side.append(_amber("CHUNK LAYERS"))
	var progress: Dictionary = _progress.call() if _progress.is_valid() else {}
	if progress.is_empty():
		side.append(_muted("(no chunks yet)"))
	for line in LoadLogText.layer_lines(progress):
		side.append(_escape(line))
	_side.text = "\n".join(side)


## The stage log's text (no markup): for tests.
func stage_text() -> String:
	return _stages.get_parsed_text()


## The thread and chunk layer panel's text (no markup): for tests.
func side_text() -> String:
	return _side.get_parsed_text()


func _panel(left: float, right: float, node_name: String) -> RichTextLabel:
	var box := PanelContainer.new()
	box.name = node_name
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.anchor_left = left
	box.anchor_right = right
	box.anchor_top = 0.0
	box.anchor_bottom = 1.0
	box.offset_left = MARGIN
	box.offset_right = -MARGIN
	box.offset_top = MARGIN
	box.offset_bottom = -MARGIN
	var style := StyleBoxFlat.new()
	style.bg_color = UiPalette.PANEL
	style.border_color = UiPalette.PANEL_BORDER
	style.set_border_width_all(1)
	style.set_content_margin_all(10)
	box.add_theme_stylebox_override(&"panel", style)
	add_child(box)
	var label := RichTextLabel.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.bbcode_enabled = true
	label.scroll_following = true
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.add_theme_font_override(&"normal_font", HudTheme.mono(500))
	label.add_theme_font_size_override(&"normal_font_size", FONT_SIZE)
	label.add_theme_color_override(&"default_color", UiPalette.HUD_TEXT)
	box.add_child(label)
	return label


func _amber(text: String) -> String:
	return "[color=#%s]%s[/color]" % [UiPalette.AMBER.to_html(false), text]


func _muted(text: String) -> String:
	return "[color=#%s]%s[/color]" % [UiPalette.HUD_MUTED.to_html(false), _escape(text)]


static func _escape(text: String) -> String:
	return text.replace("[", "[lb]")
