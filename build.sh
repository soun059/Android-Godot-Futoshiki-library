#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────────────────────────────────────
# Build script for Android-Godot-Futoshiki (com.game.running)
# Requires: Godot 4.6 (headless), Android SDK, JDK 17+
# Output:   ../game.apk  (or ../game-debug.apk for debug builds)
#           ../Simple-Futoshiki/app/src/main/assets/data.pck  (pck mode)
# ─────────────────────────────────────────────────────────────────────────────

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRESET_NAME="Android"
RELEASE_OUT="$PROJECT_DIR/../game.apk"
DEBUG_OUT="$PROJECT_DIR/../game-debug.apk"
# In CI set PCK_OUTPUT env var to control where the PCK lands; locally it goes straight into Simple-Futoshiki assets
PCK_OUT="${PCK_OUTPUT:-$PROJECT_DIR/../Simple-Futoshiki/app/src/main/assets/data.pck}"

BUILD_TYPE="${1:-release}"   # release | debug | pck
CLEAN="${2:-}"               # pass "clean" to wipe .godot cache first

# ── helpers ──────────────────────────────────────────────────────────────────

red()   { printf '\033[0;31m%s\033[0m\n' "$*"; }
green() { printf '\033[0;32m%s\033[0m\n' "$*"; }
yellow(){ printf '\033[0;33m%s\033[0m\n' "$*"; }
info()  { printf '[build] %s\n' "$*"; }
die()   { red "ERROR: $*"; exit 1; }

usage() {
    cat <<EOF
Usage: $(basename "$0") [release|debug|pck] [clean]

  release   Build a signed release APK (default)
  debug     Build a debug APK
  pck       Export game content as data.pck → Simple-Futoshiki/app/src/main/assets/data.pck
  clean     Wipe .godot/ import cache before building

Examples:
  ./build.sh                  # release APK
  ./build.sh debug            # debug APK
  ./build.sh pck              # PCK for Simple-Futoshiki animation integration
  ./build.sh release clean    # clean then release
EOF
    exit 0
}

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && usage

# ── locate godot binary ───────────────────────────────────────────────────────

find_godot() {
    if [[ -n "${GODOT_PATH:-}" ]]; then
        echo "$GODOT_PATH"
        return
    fi
    for cmd in godot godot4 godot-4.6 Godot_v4.6-stable_linux.x86_64; do
        if command -v "$cmd" &>/dev/null; then
            echo "$cmd"
            return
        fi
    done
    for path in \
        "$HOME/.local/bin/godot4" \
        "$HOME/.local/bin/godot" \
        "/usr/local/bin/godot" \
        "/opt/godot/godot" \
        "/snap/bin/godot"; do
        if [[ -x "$path" ]]; then
            echo "$path"
            return
        fi
    done
    return 1
}

# ── checks ───────────────────────────────────────────────────────────────────

check_dependencies() {
    info "Checking dependencies..."

    GODOT_BIN="$(find_godot)" || die "Godot 4.6 not found.
  Install Godot 4.6 and make sure it is on your PATH, or set GODOT_PATH:
    export GODOT_PATH=/path/to/godot"

    GODOT_VERSION="$("$GODOT_BIN" --version 2>/dev/null || true)"
    info "Godot: $GODOT_BIN  ($GODOT_VERSION)"

    if [[ -n "${JAVA_HOME:-}" ]]; then
        JAVA_BIN="$JAVA_HOME/bin/java"
    else
        JAVA_BIN="$(command -v java 2>/dev/null)" \
            || die "Java not found. Install JDK 17+ and set JAVA_HOME."
    fi
    JAVA_VERSION="$("$JAVA_BIN" -version 2>&1 | head -1)"
    info "Java:  $JAVA_BIN  ($JAVA_VERSION)"

    # PCK export doesn't need Android SDK — skip that check for pck mode
    if [[ "$BUILD_TYPE" != "pck" ]]; then
        ANDROID_SDK="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
        if [[ -z "$ANDROID_SDK" ]]; then
            for candidate in \
                "$HOME/android-sdk" \
                "$HOME/Android/Sdk" \
                "$HOME/.android/sdk" \
                "/opt/android-sdk" \
                "/usr/lib/android-sdk"; do
                if [[ -d "$candidate" ]]; then
                    ANDROID_SDK="$candidate"
                    break
                fi
            done
        fi
        [[ -n "$ANDROID_SDK" && -d "$ANDROID_SDK" ]] \
            || die "Android SDK not found.
  Install the Android SDK and set ANDROID_SDK_ROOT:
    export ANDROID_SDK_ROOT=\$HOME/android-sdk"
        info "Android SDK: $ANDROID_SDK"
    fi

    TEMPLATE_SEARCH=(
        "$HOME/.local/share/godot/export_templates"
        "$HOME/Library/Application Support/Godot/export_templates"
    )
    TEMPLATES_FOUND=false
    for tdir in "${TEMPLATE_SEARCH[@]}"; do
        if ls "$tdir"/4.*/ &>/dev/null 2>&1; then
            TEMPLATES_FOUND=true
            info "Export templates: $tdir"
            break
        fi
    done
    if ! $TEMPLATES_FOUND; then
        yellow "WARNING: Could not confirm export templates are installed."
        yellow "  Download them from https://godotengine.org/download and install"
        yellow "  via Editor > Editor Settings > Export Templates > Install from file."
    fi

    if [[ "$BUILD_TYPE" != "pck" ]]; then
        ANDROID_BUILD_DIR="$PROJECT_DIR/android/build"
        if [[ ! -d "$ANDROID_BUILD_DIR" ]]; then
            yellow "WARNING: Android build template not found at $ANDROID_BUILD_DIR"
            yellow "  See README for manual setup instructions."
        else
            info "Android build template: $ANDROID_BUILD_DIR"
        fi
    fi
}

install_android_template() {
    info "Installing Android build template..."
    "$GODOT_BIN" --headless \
        --path "$PROJECT_DIR" \
        --install-android-build-template \
        --quit 2>&1 || true
}

# ── build ────────────────────────────────────────────────────────────────────

do_build() {
    if [[ "$CLEAN" == "clean" ]]; then
        info "Cleaning .godot import cache..."
        rm -rf "$PROJECT_DIR/.godot"
    fi

    if [[ "$BUILD_TYPE" == "pck" ]]; then
        OUTPUT="$PCK_OUT"
        info "Exporting game content PCK -> $OUTPUT"
        mkdir -p "$(dirname "$OUTPUT")"
        "$GODOT_BIN" --headless \
            --path "$PROJECT_DIR" \
            --export-pack "$PRESET_NAME" "$OUTPUT"
        return
    fi

    # APK builds need the Android build template
    if [[ ! -d "$PROJECT_DIR/android/build" ]]; then
        install_android_template
    fi

    if [[ "$BUILD_TYPE" == "debug" ]]; then
        OUTPUT="$DEBUG_OUT"
        info "Building DEBUG APK -> $OUTPUT"
        "$GODOT_BIN" --headless \
            --path "$PROJECT_DIR" \
            --export-debug "$PRESET_NAME" "$OUTPUT"
    else
        OUTPUT="$RELEASE_OUT"
        info "Building RELEASE APK -> $OUTPUT"
        "$GODOT_BIN" --headless \
            --path "$PROJECT_DIR" \
            --export-release "$PRESET_NAME" "$OUTPUT"
    fi
}

report() {
    if [[ -f "$OUTPUT" ]]; then
        SIZE="$(du -sh "$OUTPUT" | cut -f1)"
        green "Build succeeded: $OUTPUT  ($SIZE)"
        if [[ "$BUILD_TYPE" == "pck" ]]; then
            green "PCK copied to Simple-Futoshiki assets — run './build.sh aab' there to produce the final bundle."
        fi
    else
        die "Build finished but output not found at $OUTPUT"
    fi
}

# ── main ─────────────────────────────────────────────────────────────────────

main() {
    [[ "$BUILD_TYPE" != "release" && "$BUILD_TYPE" != "debug" && "$BUILD_TYPE" != "pck" ]] \
        && die "Unknown build type '$BUILD_TYPE'. Use 'release', 'debug', or 'pck'."

    info "Project:    $PROJECT_DIR"
    info "Build type: $BUILD_TYPE"
    info "Preset:     $PRESET_NAME"

    check_dependencies
    do_build
    report
}

main
