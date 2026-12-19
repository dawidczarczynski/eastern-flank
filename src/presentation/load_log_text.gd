class_name LoadLogText
extends RefCounted
## The text of the terrain viewer's live load log (TASK-276, LoadLogPanel): pure formatting of a
## LoadTimeline's stages, the LoadJobs rows and ChunkManager.progress(), so it is tested without
## a GPU or a scene.

## A main-thread gap between two refreshes longer than this is reported as a block.
const BLOCK_NOTE_MS := 500.0


## One line per stage in the order they began (indented by depth): {text, running}. "start s,
## duration ms" for a closed stage, "> ... running" with the elapsed time for an open one; worker
## stages (thread time, summed over workers) end in "/w".
static func stage_lines(stages: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in stages:
		var running: bool = s.get("open", false)
		var label := "  ".repeat(int(s["depth"])) + str(s["name"])
		if int(s["lane"]) == LoadTimeline.Lane.WORKER:
			label += " /w"
		var text := (
			"%s %-36s %7.2f s %8.0f ms%s"
			% [
				">" if running else " ",
				label,
				float(s["start_ms"]) / 1000.0,
				float(s["duration_ms"]),
				"  running" if running else "",
			]
		)
		out.append({"text": text, "running": running})
	return out


## The innermost open main-thread stage ("" when none is open).
static func running_stage(stages: Array[Dictionary]) -> String:
	for k in range(stages.size() - 1, -1, -1):
		var s := stages[k]
		if s.get("open", false) and int(s["lane"]) == LoadTimeline.Lane.MAIN:
			return str(s["name"])
	return ""


## The thread table: a "queued N  running N" header, then one line per row of LoadJobs.rows() –
## its running job with how long it has run, or "idle" – and its finished jobs and busy time. The
## main thread shows `main_stage` (the open main stage of the timeline) when it runs no job of
## its own, and gets a row even before it ran one.
static func thread_lines(
	rows: Array[Dictionary], queued: int, running: int, main_stage := ""
) -> PackedStringArray:
	var out: PackedStringArray = ["queued %d  running %d" % [queued, running]]
	var has_main := false
	for row in rows:
		has_main = has_main or row["label"] == "main"
	if not has_main:
		out.append(_thread_line("main", "", 0.0, 0, 0.0, main_stage))
	for row in rows:
		out.append(
			_thread_line(
				row["label"],
				row["job"],
				row["elapsed_ms"],
				row["done"],
				row["busy_ms"],
				main_stage if row["label"] == "main" else ""
			)
		)
	return out


## One line per chunk layer of ChunkManager.progress(), in its order: planned / total, built /
## total and the summed plan / build ms.
static func layer_lines(progress: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	for id: StringName in progress:
		var p: Dictionary = progress[id]
		(
			out
			. append(
				(
					"%-16s plan %4d/%-4d built %4d/%-4d %8.0f ms %7.0f ms"
					% [
						id,
						p["planned"],
						p["total"],
						p["built"],
						p["total"],
						p["plan_ms"],
						p["build_ms"],
					]
				)
			)
		)
	return out


## "main thread blocked X s in <stage>" when the refresh gap `gap_ms` shows the main thread
## blocked (the panel could not draw meanwhile), else "".
static func block_note(gap_ms: float, stage: String) -> String:
	if gap_ms < BLOCK_NOTE_MS:
		return ""
	return (
		"main thread blocked %.1f s in %s" % [gap_ms / 1000.0, stage if stage != "" else "(none)"]
	)


static func _thread_line(
	label: String, job: String, elapsed_ms: float, done: int, busy_ms: float, stage: String
) -> String:
	var now := "idle"
	if job != "":
		now = "%s  %.0f ms" % [job, elapsed_ms]
	elif stage != "":
		now = "stage %s" % stage
	return "%-9s %-36s %5d jobs %6.1f s" % [label, now.left(36), done, busy_ms / 1000.0]
