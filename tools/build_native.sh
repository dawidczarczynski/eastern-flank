#!/usr/bin/env bash
# Builds the native library (native/src, TASK-298) into addons/ef_native/bin/ for Linux and Windows.
# Usage: tools/build_native.sh [linux|windows]   (default: both)
# Needs git, scons, g++ and, for Windows, x86_64-w64-mingw32-g++. godot-cpp is fetched once, at the
# pinned commit, into $EF_CACHE (default ~/.cache/eastern-flank). Commit the built files.
# Exit codes: 0 ok, 1 build failed, 2 invalid arguments, 127 a tool is missing.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT_CPP_TAG="godot-4.5-stable"
GODOT_CPP_COMMIT="e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77"
cache="${EF_CACHE:-$HOME/.cache/eastern-flank}"
godot_cpp="$cache/godot-cpp-4.5"
case "${1:-all}" in
	all) platforms=(linux windows) ;;
	linux | windows) platforms=("$1") ;;
	*)
		echo "Usage: tools/build_native.sh [linux|windows]" >&2
		exit 2
		;;
esac
needed=(git scons g++)
[[ " ${platforms[*]} " == *" windows "* ]] && needed+=(x86_64-w64-mingw32-g++)
for tool in "${needed[@]}"; do
	command -v "$tool" >/dev/null || {
		echo "Missing: $tool" >&2
		exit 127
	}
done
if [[ ! -d "$godot_cpp" ]]; then
	mkdir -p "$cache"
	git clone -q --depth 1 --branch "$GODOT_CPP_TAG" https://github.com/godotengine/godot-cpp.git "$godot_cpp"
fi
[[ "$(git -C "$godot_cpp" rev-parse HEAD)" == "$GODOT_CPP_COMMIT" ]] || {
	echo "$godot_cpp is not at $GODOT_CPP_COMMIT ($GODOT_CPP_TAG): move it away and run again" >&2
	exit 1
}
root="$PWD"
mkdir -p addons/ef_native/bin
for platform in "${platforms[@]}"; do
	extra=()
	[[ "$platform" == windows ]] && extra=(use_mingw=yes)
	(cd native && scons -Q -j"$(nproc)" platform="$platform" arch=x86_64 target=template_release \
		build_profile="$root/native/build_profile.json" godot_cpp="$godot_cpp" work="$cache/native-obj" \
		out="$root/addons/ef_native/bin" "${extra[@]}")
done
strip --strip-unneeded addons/ef_native/bin/*.so
[[ " ${platforms[*]} " == *" windows "* ]] && x86_64-w64-mingw32-strip --strip-unneeded addons/ef_native/bin/*.dll
ls -l addons/ef_native/bin
