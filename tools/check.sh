#!/usr/bin/env bash
# Full verification (--full: also the slow tests) before handing in a task: lint + tests. The agent MUST run this before finishing work.
# Prints the time of every step (the Godot tests are ~all of it; iterate with tools/test.sh <filter>).
# A green run stamps the working tree (.check-stamp): on an unchanged tree the next run (orchestrator after
# engineer, reviewer after orchestrator) only says so and exits 0; --force runs anyway. A --full stamp
# also covers a fast run.
# The fast run also runs the slow tests of the test files that belong to changed .gd files
# (src/.../x.gd or tests/unit/test_x.gd changed -> all of test_x.gd), and every green run feeds the measured
# times back into tests/shard_weights.json / tests/slow_tests.txt (tools/shard_weights.py --update).
# The wall-clock budget tests (tests/timing_tests.txt) are in neither run: tools/test.sh --timing, on demand.
set -euo pipefail
cd "$(dirname "$0")/.."

mode=fast
force=0
for arg in "$@"; do
	case "$arg" in
	--full) mode=full ;;
	--force) force=1 ;;
	*)
		echo "Usage: tools/check.sh [--full] [--force]" >&2
		exit 2
		;;
	esac
done

STAMP=.check-stamp
# The working tree's content: HEAD, the diff against it and the untracked files.
tree_hash() {
	{
		git rev-parse HEAD
		git diff HEAD --binary
		git ls-files -o --exclude-standard -z | xargs -0 -r sha1sum
	} | sha1sum | cut -d' ' -f1
}

if ((!force)) && [[ -f $STAMP ]]; then
	read -r stamped_mode stamped_hash <"$STAMP" || true
	if [[ ${stamped_hash:-} == "$(tree_hash)" && ($stamped_mode == full || $mode == fast) ]]; then
		[[ $stamped_mode == full ]] && which="tools/check.sh --full" || which="tools/check.sh"
		echo "== OK (already green: $which passed on this exact tree; --force reruns) =="
		exit 0
	fi
fi
rm -f "$STAMP"

step() {
	local title="$1"
	shift
	local start=$SECONDS
	echo "== $title =="
	"$@"
	echo "   ($((SECONDS - start)) s)"
}

# test_x.gd for every changed or new x.gd / test_x.gd that has such a test file.
changed_test_files() {
	{
		git diff HEAD --name-only
		git ls-files -o --exclude-standard
	} | grep -E '\.gd$' | xargs -r -n1 basename | sed -E 's/^(test_)?/test_/' | sort -u |
		while read -r f; do
			if [[ -f tests/unit/$f || -f tests/integration/$f ]]; then echo "$f"; fi
		done | paste -sd, -
	return 0
}

# The Python tool tests (one core, ~40 s) run in the background while Godot imports and tests.
tool_tests() {
	local failed=0 suite
	for suite in "tools/unit_catalog:test_*.py" "tools/backlog_view:test_*.py" "tools/devtools:test_*.py" \
		"tools:test_backlog.py" "tools:test_perf_history.py" "tools:test_import_map.py" "tools:test_shard_weights.py"; do
		if ! out=$(python3 -m unittest discover -s "${suite%%:*}" -p "${suite#*:}" 2>&1); then
			echo "FAILED: tool tests ${suite%%:*} ${suite#*:}"
			tail -30 <<<"$out"
			failed=1
		fi
	done
	return $failed
}
tool_log=$(mktemp)
tool_tests >"$tool_log" 2>&1 &
tool_pid=$!
trap 'kill $tool_pid 2>/dev/null || true; rm -f "$tool_log"' EXIT

step "lint" tools/lint.sh
step "code map" python3 tools/codemap.py
step "backlog statuses" python3 tools/backlog.py
export TEST_TIMES=1 # TIME lines in .test.log for the weights update below
# Default: without the slow tests (tests/slow_tests.txt) except those of changed files; --full runs all.
if [[ $mode == full ]]; then
	step "tests (full)" tools/test.sh
else
	TEST_SLOW_FILES=$(changed_test_files)
	export TEST_SLOW_FILES
	if [[ -n $TEST_SLOW_FILES ]]; then echo "(slow tests of changed files run too: $TEST_SLOW_FILES)"; fi
	step "tests (fast)" tools/test.sh --fast
fi
python3 tools/shard_weights.py --update .test.log
echo "== tool tests =="
if ! wait $tool_pid; then
	cat "$tool_log"
	exit 1
fi
echo "   (all passed)"
echo "$mode $(tree_hash)" >"$STAMP"
echo "== OK =="
