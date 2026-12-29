#!/usr/bin/env bash
# Reproducible Red Dust exports (Godot 4.7 pinned, see
# docs/audits/M2_PLATFORM_QUALIFICATION.md). Usage:
#   tools/export_builds.sh [linux|windows|android|all]   (default: all)
# Fails loudly when the engine, templates or (for Android) JDK/SDK are
# missing -- a missing tool must never look like a successful build.
set -euo pipefail

GODOT="${GODOT:-godot}"
PINNED_VERSION="4.7.stable.official.5b4e0cb0f"
TARGET="${1:-all}"
OUT_DIR="${OUT_DIR:-build}"
mkdir -p "$OUT_DIR"

fail() { echo "export_builds: ERROR: $*" >&2; exit 1; }

command -v "$GODOT" >/dev/null 2>&1 || fail "godot binary not found (set GODOT=/path/to/godot)"
actual="$("$GODOT" --version 2>/dev/null || true)"
[ "$actual" = "$PINNED_VERSION" ] || fail "expected Godot $PINNED_VERSION, got '${actual:-none}'"
echo "export_builds: engine $actual"

TEMPLATES_DIR="${HOME}/.local/share/godot/export_templates/4.7.stable"
[ -f "$TEMPLATES_DIR/version.txt" ] || fail "export templates not installed under $TEMPLATES_DIR (install the Godot 4.7 export templates .tpz there)"
[ "$(tr -d '[:space:]' < "$TEMPLATES_DIR/version.txt")" = "4.7.stable" ] \
  || fail "export templates version mismatch in $TEMPLATES_DIR/version.txt"
echo "export_builds: templates 4.7.stable OK"

export_one() {
	local preset="$1" mode="$2" path="$3"
	echo "export_builds: exporting preset '$preset' -> $path"
	"$GODOT" --headless --path . --export-"$mode" "$preset" "$path" \
		|| fail "export of preset '$preset' failed (see Godot output above)"
	[ -s "$path" ] || fail "export produced no output at $path"
}

check_android_tools() {
	command -v java >/dev/null 2>&1 || fail "JDK not found on PATH; Android export needs a JDK (Godot 4.7: JDK 17) -- set JAVA_HOME/set up temurin-17"
	local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
	[ -n "$sdk" ] && [ -d "$sdk/build-tools" ] || fail "Android SDK not found (set ANDROID_HOME); build-tools with aapt2/apksigner are required"
	ls "$sdk"/build-tools/*/aapt2 >/dev/null 2>&1 || fail "no aapt2 under $sdk/build-tools -- incomplete Android SDK"
	echo "export_builds: android tools OK (java: $(java -version 2>&1 | head -1); sdk: $sdk)"
}

case "$TARGET" in
	linux)   export_one "Linux" release "$OUT_DIR/red-dust-linux-x86_64" ;;
	windows) export_one "Windows" release "$OUT_DIR/red-dust-windows-x86_64.exe" ;;
	android)
		check_android_tools
		export_one "Android" debug "$OUT_DIR/red-dust-android-arm64-debug.apk" ;;
	all)
		export_one "Linux" release "$OUT_DIR/red-dust-linux-x86_64"
		export_one "Windows" release "$OUT_DIR/red-dust-windows-x86_64.exe"
		check_android_tools
		export_one "Android" debug "$OUT_DIR/red-dust-android-arm64-debug.apk" ;;
	*) fail "unknown target '$TARGET' (want linux|windows|android|all)" ;;
esac

( cd "$OUT_DIR" && sha256sum red-dust-* > SHA256SUMS.txt )
echo "export_builds: done. Artifacts:"
ls -lh "$OUT_DIR"/red-dust-* "$OUT_DIR/SHA256SUMS.txt"
cat "$OUT_DIR/SHA256SUMS.txt"
