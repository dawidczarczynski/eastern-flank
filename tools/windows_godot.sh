# Sourced by the tools that can use the Windows build of Godot from WSL (GPU rendering – under
# WSLg with an old Mesa the Linux build falls back to software rendering).
# GODOT_WIN (WSL path, e.g. /mnt/c/Godot/Godot_v4.5.1-stable_win64.exe) overrides the search.
GODOT_WIN_VERSION="4.5.1"
GODOT_WIN_EXE="Godot_v${GODOT_WIN_VERSION}-stable_win64.exe"

# True when running inside WSL.
is_wsl() {
	grep -qi microsoft /proc/version 2>/dev/null
}

# Prints the WSL path of the Windows Godot exe (GODOT_WIN or the usual places on C:), or fails.
find_windows_godot() {
	if [[ -n "${GODOT_WIN:-}" ]]; then
		[[ -f "$GODOT_WIN" ]] && echo "$GODOT_WIN"
		return
	fi
	local candidate
	for candidate in \
		/mnt/c/Godot/"$GODOT_WIN_EXE" \
		/mnt/c/Godot/*/"$GODOT_WIN_EXE" \
		/mnt/c/godot/"$GODOT_WIN_EXE" \
		/mnt/c/godot/*/"$GODOT_WIN_EXE" \
		"/mnt/c/Program Files/Godot/$GODOT_WIN_EXE" \
		/mnt/c/Users/*/Downloads/"$GODOT_WIN_EXE" \
		/mnt/c/Users/*/Downloads/*/"$GODOT_WIN_EXE" \
		/mnt/c/Users/*/Desktop/"$GODOT_WIN_EXE" \
		/mnt/c/Users/*/Desktop/*/"$GODOT_WIN_EXE"; do
		# The zip extracts to a folder with the same name as the exe – skip that folder.
		if [[ -f "$candidate" ]]; then
			echo "$candidate"
			return 0
		fi
	done
	return 1
}

# The console build next to the exe (its stdout/stderr reach the WSL pipe), or fails.
windows_console_godot() {
	local console="${1%.exe}_console.exe"
	[[ -f "$console" ]] && echo "$console"
}

windows_godot_missing_help() {
	echo "Could not find $GODOT_WIN_EXE. Download Godot $GODOT_WIN_VERSION for Windows (standard, not .NET) from" >&2
	echo "https://godotengine.org/download/archive/${GODOT_WIN_VERSION}-stable/ and unzip it to C:\\Godot," >&2
	echo "or set GODOT_WIN=/mnt/c/path/to/$GODOT_WIN_EXE" >&2
}

# Picks the Godot build for a render tool. $1 = "windows", "linux" or "" (auto: Windows under WSL
# when found). Prints the WSL path of the Windows console build, or nothing for the Linux build;
# fails (127, with help) when "windows" was asked for and the console build is missing.
pick_windows_godot() {
	local exe=""
	if [[ "$1" != "linux" ]] && is_wsl; then
		exe="$(find_windows_godot || true)"
		[[ -n "$exe" ]] && exe="$(windows_console_godot "$exe" || true)"
	fi
	if [[ "$1" == "windows" && -z "$exe" ]]; then
		windows_godot_missing_help
		echo "(the console build ${GODOT_WIN_EXE%.exe}_console.exe from the same zip is needed next to it)" >&2
		return 127
	fi
	echo "$exe"
}

# Runs a Godot script with the Windows console build:
#   run_windows_godot <console exe> <timeout s> <stdout file> <stderr file> <project dir> <godot args...>
# Windows sees the project through \\wsl.localhost\... and must start in a directory on C:. Absolute
# WSL paths in the arguments must already be Windows paths (wslpath -w). Environment variables named
# in GODOT_WIN_ENV (space separated) are passed through WSLENV. Output files get LF line endings.
# Returns Godot's exit code (124 on timeout – the Windows process is killed then, since killing the
# WSL side doesn't stop it; only scripts use the console build, so the editor/game are not affected).
run_windows_godot() {
	local exe="$1" limit="$2" out="$3" err="$4" project="$5"
	shift 5
	local wslenv="${WSLENV:-}" name
	for name in ${GODOT_WIN_ENV:-}; do
		wslenv="${wslenv:+$wslenv:}$name"
	done
	(cd /mnt/c && WSLENV="$wslenv" timeout "$limit" "$exe" --path "$(wslpath -w "$project")" "$@" \
		>"$out" 2>"$err" </dev/null)
	local status=$?
	if [[ $status -eq 124 ]]; then
		taskkill.exe /F /IM "$(basename "$exe")" >/dev/null 2>&1
	fi
	sed -i 's/\r$//' "$out" "$err"
	return $status
}

# Prints a Godot stdout file, turning the Windows path after "<prefix>" (e.g. "Render saved: ")
# back into a WSL path, so callers can open the reported file.
print_with_wsl_paths() {
	local file="$1" prefix="$2" line
	while IFS= read -r line; do
		if [[ "$line" == "$prefix"* ]]; then
			line="$prefix$(wslpath -u "${line#"$prefix"}")"
		fi
		printf '%s\n' "$line"
	done <"$file"
}

# --- Windows-local mirror of the project -------------------------------------------------------
# The Windows Godot reads a project under \\wsl.localhost\... file by file over the 9P bridge:
# compiling the battle scene's scripts took ~50 s that way, ~10 s from a copy on C:. The render
# tools therefore run it on a mirror in %LOCALAPPDATA%\eastern-flank-mirror (WINDOWS_MIRROR=<WSL
# path> overrides it, WINDOWS_MIRROR=0 turns the mirror off). Only files changed since the last sync
# are copied (find -newer a stamp, plus files new to the list, e.g. moved with an old mtime), and
# files gone from the project are deleted from it, so a sync takes well under a second; the first
# one copies everything (~2 min). .git, .screenshots, caches and the mirror's own shader cache
# (.godot/shader_cache, D3D12 pipelines) are left out. Output paths stay WSL paths (wslpath -w), so
# the PNGs land in the project as before. user:// (settings, caches) is the same in both cases.

# Prints the WSL path of the mirror, or nothing when it is turned off: windows_mirror_dir [name].
# The render tools use the default `eastern-flank-mirror` (WINDOWS_MIRROR=<WSL path> overrides it);
# the game (tools/run_windows.sh) has its own, `eastern-flank-run`, so a tool's sync never rewrites
# files under a running game. A git worktree uses `eastern-flank-mirror-<worktree folder>` (~0.7 GB,
# delete it together with the worktree). WINDOWS_MIRROR=0 turns every mirror off. Call it from the
# project folder.
windows_mirror_dir() {
	local name="${1:-eastern-flank-mirror}"
	if [[ "${WINDOWS_MIRROR:-}" == "0" ]]; then
		return 0
	fi
	if [[ -n "${WINDOWS_MIRROR:-}" && "$name" == "eastern-flank-mirror" ]]; then
		echo "$WINDOWS_MIRROR"
		return 0
	fi
	# A git worktree (.git is a file there) gets a mirror of its own: the sync copies only what changed
	# in *this* tree since *its* last sync, so two trees in one mirror end up as a mix of both.
	if [[ -f .git && "$name" == "eastern-flank-mirror" ]]; then
		name="$name-$(basename "$PWD")"
	fi
	local local_app
	local_app="$(cd /mnt/c && cmd.exe /c 'echo %LOCALAPPDATA%' 2>/dev/null | tr -d '\r')"
	[[ -n "$local_app" && "$local_app" != *%* ]] || return 1
	echo "$(wslpath -u "$local_app")/$name"
}

# Lists the project files the mirror gets (relative, sorted), from the current directory. Agent
# worktrees (.claude/worktrees, whole copies of the project) never go in.
_mirror_file_list() {
	find . \( -path ./.git -o -path ./.claude -o -path ./.screenshots -o -path ./.godot/shader_cache \
		-o -path ./.godot/editor -o -name __pycache__ -o -name node_modules \) -prune \
		-o -type f ! -name .test.log ! -name .lint-cache "$@" -print | LC_ALL=C sort
}

# Brings the mirror up to date with the project: sync_windows_mirror <project dir> <mirror dir>.
# Concurrent runs (parallel agents) are serialised with flock. Prints "Mirror: ..." to stderr.
sync_windows_mirror() {
	local project="$1" mirror="$2"
	# One sync state per mirror (the default one keeps its old place: import_needed reads it).
	local state="$project/.screenshots/.mirror"
	[[ "$(basename "$mirror")" == "eastern-flank-mirror" ]] || state="$state-$(basename "$mirror")"
	mkdir -p "$state" "$mirror" || return 1
	(
		flock 9
		cd "$project" || exit 1
		local started=$SECONDS copy="$state/copy" removed="$state/removed"
		touch "$state/stamp.new" # before the scan: a file saved during the sync is copied again next time
		_mirror_file_list >"$state/files.new"
		if [[ -f "$state/stamp" && -f "$state/files" && -f "$mirror/project.godot" ]]; then
			{
				_mirror_file_list -newer "$state/stamp"
				LC_ALL=C comm -13 "$state/files" "$state/files.new"
			} | LC_ALL=C sort -u >"$copy"
			LC_ALL=C comm -23 "$state/files" "$state/files.new" >"$removed"
		else
			echo "Mirror: first sync to $mirror (copies the whole project, ~2 min)" >&2
			cp "$state/files.new" "$copy"
			# Leftovers of an earlier use of this mirror would be compiled with the project.
			(cd "$mirror" && _mirror_file_list) | LC_ALL=C comm -13 "$state/files.new" - >"$removed"
		fi
		if [[ -s "$copy" ]]; then
			tar -cf - --no-recursion -T "$copy" | tar -xf - -C "$mirror" || exit 1
		fi
		if [[ -s "$removed" ]]; then
			(cd "$mirror" && xargs -d '\n' rm -f <"$removed")
		fi
		mv "$state/files.new" "$state/files"
		mv "$state/stamp.new" "$state/stamp"
		echo "Mirror: $(wc -l <"$copy") copied, $(wc -l <"$removed") removed in $((SECONDS - started)) s" >&2
	) 9>"$state/lock"
}

# The class cache and imports must be current before a --script run (new class_name, new or
# changed assets). `godot --import` costs ~12 s even when nothing changed, so it runs only when
# needed: import_needed <project dir> succeeds when the class_name set differs from the last import
# or an importable file (one with a .import next to it, or a new asset) is newer than it.
# mark_imported <project dir> records a finished import.
import_needed() {
	local project="$1" state="$1/.screenshots/.mirror"
	[[ -f "$state/import_stamp" && -f "$state/classes" ]] || return 0
	cd "$project" || return 0
	_class_signature | cmp -s - "$state/classes" || return 0
	local file
	while IFS= read -r file; do
		[[ "$file" == *.import || -f "$file.import" ]] && return 0
		case "$file" in
		*.png | *.jpg | *.jpeg | *.webp | *.svg | *.exr | *.hdr | *.glb | *.gltf | *.obj | *.fbx | \
			*.wav | *.ogg | *.mp3 | *.ttf | *.otf | *.woff | *.woff2 | *.csv)
			_in_gdignored_dir "$file" || return 0 # a new asset Godot has not imported yet
			;;
		esac
	done < <(find . \( -path ./.git -o -path ./.screenshots -o -path ./.godot \) -prune \
		-o -type f -newer "$state/import_stamp" -print)
	return 1
}

# True when a folder on the file's path (relative, ./...) has a .gdignore (Godot skips it).
_in_gdignored_dir() {
	local dir="${1%/*}"
	while [[ "$dir" == ./* || "$dir" == "." ]]; do
		[[ -f "$dir/.gdignore" ]] && return 0
		[[ "$dir" == "." ]] && return 1
		dir="${dir%/*}"
	done
	return 1
}

mark_imported() {
	local state="$1/.screenshots/.mirror"
	mkdir -p "$state"
	(cd "$1" && _class_signature >"$state/classes")
	touch "$state/import_stamp"
}

# "path: class_name" of every script (the global class cache's content), sorted.
_class_signature() {
	grep -rE --include='*.gd' -m1 '^class_name[[:space:]]' . 2>/dev/null | LC_ALL=C sort
}

# --- One render at a time ----------------------------------------------------------------------
# Parallel sessions share this checkout and one GPU: two Godot renders (plus their imports) at once
# each run slower than two in a row, and imports racing on .godot/ can break each other. The render
# tools therefore queue on one lock: acquire_render_lock <project dir> blocks until no other render
# tool runs (flock on the main checkout's .screenshots/.render.lock, released when the calling script exits, also on a
# crash or Ctrl+C), printing who it waits for. RENDER_QUEUE_TIMEOUT=<s> (default 900) bounds the
# wait; returns 124 after it. The wait does not count against the tools' own time limits.
acquire_render_lock() {
	local dir="$1/.screenshots" common
	# One queue for every worktree of the repository: they share one GPU.
	common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
	[[ "$(basename "$common")" == ".git" ]] && dir="$(dirname "$common")/.screenshots"
	mkdir -p "$dir"
	exec 8>>"$dir/.render.lock" || return 1
	if ! flock -n 8; then
		local started=$SECONDS
		echo "Render queue: waiting for another render ($(cat "$dir/.render.owner" 2>/dev/null || echo unknown))..." >&2
		if ! flock -w "${RENDER_QUEUE_TIMEOUT:-900}" 8; then
			echo "ERROR: still queued after ${RENDER_QUEUE_TIMEOUT:-900} s (RENDER_QUEUE_TIMEOUT)" >&2
			return 124
		fi
		echo "Render queue: waited $((SECONDS - started)) s" >&2
	fi
	echo "pid $$, $(basename "$0") since $(date +%H:%M:%S)" >"$dir/.render.owner"
}
