#!/usr/bin/env bash
set -euo pipefail

# Self-contained Release Packaging, Signing, DMG & Notarization Pipeline for FreeHarbor.app
#
# Usage:
#   DEVELOPER_ID_APP="Developer ID Application: ..." ./Scripts/package-release.sh
#   DEVELOPER_ID_APP="Developer ID Application: ..." NOTARY_PROFILE="freeharbor-notary" ./Scripts/package-release.sh --notarize
#   ./Scripts/package-release.sh --adhoc
#   ./Scripts/package-release.sh --unsigned
#
# Environment variables:
#   DEVELOPER_ID_APP   Signing identity for Developer ID + Hardened Runtime release builds
#   NOTARY_PROFILE     Keychain profile name for `xcrun notarytool` (used with --notarize)
#   DIST_DIR           Output directory (defaults to macos-app/dist)
#   QBT_ENGINE_PATH    Path to qbittorrent-nox binary (defaults to ../build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox)
#   QBT_QT_PLUGIN_PATH Path to Qt plugins directory (defaults to $(brew --prefix qtbase)/share/qt/plugins)

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MACOS_APP_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd -- "$MACOS_APP_DIR/.." && pwd)"

SIGN_MODE="developer-id"
DO_NOTARIZE=0
DIST_DIR="${DIST_DIR:-$MACOS_APP_DIR/dist}"

usage() {
    cat <<'EOF'
Usage: package-release.sh [options]

Options:
  --adhoc            Ad-hoc sign binaries for local testing without DEVELOPER_ID_APP
  --unsigned         Skip code signing (note: Apple Silicon requires signatures to execute)
  --notarize         Notarize the DMG and staple both DMG and app (requires DEVELOPER_ID_APP and NOTARY_PROFILE)
  --output-dir DIR   Output directory for FreeHarbor.app and FreeHarbor-arm64.dmg (default: macos-app/dist)
  -h, --help         Show this help message
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --adhoc)
            SIGN_MODE="adhoc"
            shift
            ;;
        --unsigned)
            SIGN_MODE="unsigned"
            shift
            ;;
        --notarize)
            DO_NOTARIZE=1
            shift
            ;;
        --output-dir)
            if [ $# -lt 2 ]; then
                echo "Error: --output-dir requires an argument" >&2
                exit 1
            fi
            DIST_DIR="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

log() {
    printf '\n==> %s\n' "$*"
}

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

# Validate signing and notarization configuration early
if [ "$SIGN_MODE" = "developer-id" ] && [ -z "${DEVELOPER_ID_APP:-}" ]; then
    die "DEVELOPER_ID_APP is not set. Set DEVELOPER_ID_APP or pass --adhoc / --unsigned for local builds."
fi

if [ "$DO_NOTARIZE" -eq 1 ]; then
    if [ "$SIGN_MODE" != "developer-id" ] || [ -z "${DEVELOPER_ID_APP:-}" ]; then
        die "--notarize requires Developer ID signing (DEVELOPER_ID_APP must be set without --adhoc/--unsigned)."
    fi
    if [ -z "${NOTARY_PROFILE:-}" ]; then
        die "--notarize requires NOTARY_PROFILE to be set in the environment."
    fi
fi

# Locate Homebrew, qbittorrent-nox, and Qt plugins
BREW_BIN=""
for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$candidate" ]; then
        BREW_BIN="$candidate"
        break
    fi
done

BREW_PREFIX=""
QTBASE_PREFIX=""
if [ -n "$BREW_BIN" ]; then
    BREW_PREFIX="$("$BREW_BIN" --prefix)"
    QTBASE_PREFIX="$("$BREW_BIN" --prefix qtbase 2>/dev/null || true)"
fi

ENGINE_SRC="${QBT_ENGINE_PATH:-$REPO_ROOT/build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox}"
if [ ! -x "$ENGINE_SRC" ]; then
    die "qbittorrent-nox binary not found or not executable at: $ENGINE_SRC (build it first or set QBT_ENGINE_PATH)"
fi

if [ -n "${QBT_QT_PLUGIN_PATH:-}" ]; then
    QT_PLUGINS_SRC="$QBT_QT_PLUGIN_PATH"
elif [ -n "$QTBASE_PREFIX" ] && [ -d "$QTBASE_PREFIX/share/qt/plugins/tls" ]; then
    QT_PLUGINS_SRC="$QTBASE_PREFIX/share/qt/plugins"
elif [ -d "/opt/homebrew/opt/qtbase/share/qt/plugins/tls" ]; then
    QT_PLUGINS_SRC="/opt/homebrew/opt/qtbase/share/qt/plugins"
elif [ -d "/usr/local/opt/qtbase/share/qt/plugins/tls" ]; then
    QT_PLUGINS_SRC="/usr/local/opt/qtbase/share/qt/plugins"
else
    die "Qt TLS plugins directory not found. Install qtbase via Homebrew or set QBT_QT_PLUGIN_PATH."
fi

QT_TLS_SRC="$QT_PLUGINS_SRC/tls"
[ -d "$QT_TLS_SRC" ] || die "Qt TLS plugins directory not found at: $QT_TLS_SRC"

ICON_SRC="$MACOS_APP_DIR/Resources/AppIcon.icns"
[ -f "$ICON_SRC" ] || die "AppIcon.icns not found at $ICON_SRC. Run ./Scripts/generate-icon.swift first."

DMG_BG_SRC="$MACOS_APP_DIR/Resources/DMGBackground.tiff"
if [ ! -f "$DMG_BG_SRC" ]; then
    swift "$SCRIPT_DIR/generate-dmg-background.swift" "$DMG_BG_SRC"
fi

APP_DIR="$DIST_DIR/FreeHarbor.app"
DMG_PATH="$DIST_DIR/FreeHarbor-arm64.dmg"
ENGINE_DIR="$APP_DIR/Contents/Resources/engine"
ENGINE_BIN="$ENGINE_DIR/qbittorrent-nox"
ENGINE_LIB_DIR="$ENGINE_DIR/lib"
ENGINE_TLS_DIR="$ENGINE_DIR/plugins/tls"

# ---------------------------------------------------------------------------
# Step 1: Build Release FreeHarbor.app (Apple Silicon arm64)
# ---------------------------------------------------------------------------
log "Step 1/5: Building FreeHarbor (Release, arm64)"
cd "$MACOS_APP_DIR"
SDK_VERSION="$(xcrun --show-sdk-version)"
SWIFT_BUILD_ARGS=(
    -c release
    --arch arm64
    -Xlinker -platform_version
    -Xlinker macos
    -Xlinker 14.0
    -Xlinker "$SDK_VERSION"
)
swift build "${SWIFT_BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)"
FREEHARBOR_BIN_SRC="$BIN_DIR/FreeHarbor"
[ -x "$FREEHARBOR_BIN_SRC" ] || die "Built FreeHarbor executable not found at: $FREEHARBOR_BIN_SRC"

mkdir -p "$DIST_DIR"
rm -rf "$APP_DIR" "$DMG_PATH"
mkdir -p \
    "$APP_DIR/Contents/MacOS" \
    "$APP_DIR/Contents/Resources" \
    "$ENGINE_LIB_DIR" \
    "$ENGINE_TLS_DIR"

cp "$FREEHARBOR_BIN_SRC" "$APP_DIR/Contents/MacOS/FreeHarbor"
chmod 755 "$APP_DIR/Contents/MacOS/FreeHarbor"
cp "$MACOS_APP_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$MACOS_APP_DIR/Resources/catalog.json" "$APP_DIR/Contents/Resources/catalog.json"
cp "$ICON_SRC" "$APP_DIR/Contents/Resources/AppIcon.icns"

# Verify arm64 architecture and linked SDK version (ensures modern macOS UI/Liquid Glass)
if ! lipo -archs "$APP_DIR/Contents/MacOS/FreeHarbor" | grep -qw "arm64"; then
    die "FreeHarbor binary is not arm64."
fi
if ! lipo -archs "$ENGINE_SRC" | grep -qw "arm64"; then
    die "qbittorrent-nox binary at $ENGINE_SRC is not arm64."
fi
LINKED_SDK="$(vtool -show-build "$APP_DIR/Contents/MacOS/FreeHarbor" | awk '$1 == "sdk" { print $2; exit }')"
echo "FreeHarbor linked against macOS SDK $LINKED_SDK (minos 14.0)."
if [ "$LINKED_SDK" != "$SDK_VERSION" ]; then
    die "Expected FreeHarbor LC_BUILD_VERSION sdk $SDK_VERSION, got ${LINKED_SDK:-unknown}"
fi

# ---------------------------------------------------------------------------
# Step 2: Embed Engine & Qt TLS Plugins
# ---------------------------------------------------------------------------
log "Step 2/5: Embedding qbittorrent-nox and Qt TLS plugins"
cp -L "$ENGINE_SRC" "$ENGINE_BIN"
chmod 755 "$ENGINE_BIN"

PLUGIN_COUNT=0
PLUGIN_DESTS=()
PLUGIN_SRCS=()
for plugin_src in "$QT_TLS_SRC"/*.dylib; do
    [ -e "$plugin_src" ] || continue
    plugin_name="$(basename "$plugin_src")"
    plugin_dest="$ENGINE_TLS_DIR/$plugin_name"
    cp -L "$plugin_src" "$plugin_dest"
    chmod 755 "$plugin_dest"
    PLUGIN_DESTS+=("$plugin_dest")
    PLUGIN_SRCS+=("$plugin_src")
    PLUGIN_COUNT=$((PLUGIN_COUNT + 1))
done
[ "$PLUGIN_COUNT" -gt 0 ] || die "No Qt TLS plugin .dylib files found in $QT_TLS_SRC"

# Write qt.conf next to qbittorrent-nox so Qt resolves plugins strictly inside the bundle
cat >"$ENGINE_DIR/qt.conf" <<'EOF'
[Paths]
Prefix = .
Plugins = plugins
EOF

echo "Embedded qbittorrent-nox and $PLUGIN_COUNT Qt TLS plugin(s)."

# ---------------------------------------------------------------------------
# Step 3: Recursively Relocate All Non-System Dependencies
# ---------------------------------------------------------------------------
log "Step 3/5: Relocating all Homebrew and transitive dependencies"

is_system_dep() {
    case "$1" in
        /System/Library/*|/usr/lib/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

bundled_lib_name() {
    local base
    base="$(basename "$1")"
    case "$base" in
        *.dylib)
            printf '%s\n' "$base"
            ;;
        *)
            # Framework Mach-O binaries (e.g., QtCore, QtNetwork, QtSql, QtXml)
            printf '%s.dylib\n' "$base"
            ;;
    esac
}

canonicalize_path() {
    local target="$1"
    local dir base
    dir="$(dirname "$target")"
    base="$(basename "$target")"
    if [ -d "$dir" ]; then
        printf '%s/%s\n' "$(cd "$dir" && pwd -P)" "$base"
    else
        printf '%s\n' "$target"
    fi
}

list_macho_deps() {
    local macho="$1"
    local self_id=""
    self_id="$(otool -D "$macho" 2>/dev/null | sed -n '2p' | awk '{print $1}' || true)"
    otool -L "$macho" | tail -n +2 | awk '{print $1}' | while IFS= read -r dep; do
        [ -n "$dep" ] || continue
        if [ -n "$self_id" ] && [ "$dep" = "$self_id" ]; then
            continue
        fi
        printf '%s\n' "$dep"
    done
}

list_macho_rpaths() {
    local macho="$1"
    otool -l "$macho" | awk '
        $1 == "cmd" && $2 == "LC_RPATH" { in_rpath = 1; next }
        in_rpath && $1 == "path" { print $2; in_rpath = 0 }
    '
}

resolve_dep_source() {
    local dep="$1"
    local loader_src="$2"
    local loader_dir
    loader_dir="$(cd "$(dirname "$loader_src")" && pwd -P)"
    local engine_src_dir
    engine_src_dir="$(cd "$(dirname "$ENGINE_SRC")" && pwd -P)"

    case "$dep" in
        /*)
            if [ -e "$dep" ]; then
                canonicalize_path "$dep"
                return 0
            fi
            ;;
        @loader_path/*)
            local rel="${dep#@loader_path/}"
            local candidate="$loader_dir/$rel"
            if [ -e "$candidate" ]; then
                canonicalize_path "$candidate"
                return 0
            fi
            ;;
        @executable_path/*)
            local rel="${dep#@executable_path/}"
            local candidate="$engine_src_dir/$rel"
            if [ -e "$candidate" ]; then
                canonicalize_path "$candidate"
                return 0
            fi
            ;;
        @rpath/*)
            local rel="${dep#@rpath/}"
            local rpath expanded candidate
            while IFS= read -r rpath; do
                [ -n "$rpath" ] || continue
                case "$rpath" in
                    @loader_path*)
                        expanded="${loader_dir}${rpath#@loader_path}"
                        ;;
                    @executable_path*)
                        expanded="${engine_src_dir}${rpath#@executable_path}"
                        ;;
                    *)
                        expanded="$rpath"
                        ;;
                esac
                candidate="$expanded/$rel"
                if [ -e "$candidate" ]; then
                    canonicalize_path "$candidate"
                    return 0
                fi
            done < <(list_macho_rpaths "$loader_src")

            # Fallback search in Homebrew Qt and lib prefixes
            for search_dir in \
                "${QTBASE_PREFIX:+$QTBASE_PREFIX/lib}" \
                "${BREW_PREFIX:+$BREW_PREFIX/lib}" \
                "/opt/homebrew/opt/qtbase/lib" \
                "/opt/homebrew/lib" \
                "/usr/local/opt/qtbase/lib" \
                "/usr/local/lib"; do
                [ -n "$search_dir" ] || continue
                candidate="$search_dir/$rel"
                if [ -e "$candidate" ]; then
                    canonicalize_path "$candidate"
                    return 0
                fi
            done
            ;;
    esac

    return 1
}

rewrite_macho_load_path() {
    local dest_file="$1"
    local old_dep="$2"
    local lib_name="$3"
    local new_dep=""

    if [ "$dest_file" = "$ENGINE_BIN" ]; then
        new_dep="@loader_path/lib/$lib_name"
    elif [ "$(dirname "$dest_file")" = "$ENGINE_TLS_DIR" ]; then
        new_dep="@loader_path/../../lib/$lib_name"
    else
        new_dep="@loader_path/$lib_name"
    fi

    if [ "$old_dep" != "$new_dep" ]; then
        install_name_tool -change "$old_dep" "$new_dep" "$dest_file" 2>/dev/null
    fi
}

# Breadth-first queue (parallel arrays for macOS Bash 3.2 compatibility)
QUEUE_DEST=("$ENGINE_BIN")
QUEUE_SRC=("$ENGINE_SRC")
for idx in "${!PLUGIN_DESTS[@]}"; do
    QUEUE_DEST+=("${PLUGIN_DESTS[$idx]}")
    QUEUE_SRC+=("${PLUGIN_SRCS[$idx]}")
done

COPIED_LIB_COUNT=0
QUEUE_IDX=0
while [ "$QUEUE_IDX" -lt "${#QUEUE_DEST[@]}" ]; do
    current_dest="${QUEUE_DEST[$QUEUE_IDX]}"
    current_src="${QUEUE_SRC[$QUEUE_IDX]}"
    QUEUE_IDX=$((QUEUE_IDX + 1))

    while IFS= read -r dep; do
        [ -n "$dep" ] || continue
        if is_system_dep "$dep"; then
            continue
        fi

        resolved_src="$(resolve_dep_source "$dep" "$current_src")" \
            || die "Could not resolve dependency '$dep' required by '$current_src'"

        lib_name="$(bundled_lib_name "$resolved_src")"
        lib_dest="$ENGINE_LIB_DIR/$lib_name"

        if [ ! -f "$lib_dest" ]; then
            cp -L "$resolved_src" "$lib_dest"
            chmod 755 "$lib_dest"
            QUEUE_DEST+=("$lib_dest")
            QUEUE_SRC+=("$resolved_src")
            COPIED_LIB_COUNT=$((COPIED_LIB_COUNT + 1))
        fi

        rewrite_macho_load_path "$current_dest" "$dep" "$lib_name"
    done < <(list_macho_deps "$current_src")
done

# Fix install names (-id) on all copied dylibs and plugins
for dylib in "$ENGINE_LIB_DIR"/*.dylib "$ENGINE_TLS_DIR"/*.dylib; do
    [ -f "$dylib" ] || continue
    install_name_tool -id "@loader_path/$(basename "$dylib")" "$dylib" 2>/dev/null
done

# Strip all LC_RPATH entries from engine binary, libs, and plugins so no Homebrew or escaping paths remain
strip_all_rpaths() {
    local target="$1"
    local rpath
    while IFS= read -r rpath; do
        [ -n "$rpath" ] || continue
        install_name_tool -delete_rpath "$rpath" "$target" 2>/dev/null || true
    done < <(list_macho_rpaths "$target" | awk '!seen[$0]++')
}

strip_all_rpaths "$ENGINE_BIN"
for dylib in "$ENGINE_LIB_DIR"/*.dylib "$ENGINE_TLS_DIR"/*.dylib; do
    [ -f "$dylib" ] || continue
    strip_all_rpaths "$dylib"
done

echo "Relocated $COPIED_LIB_COUNT library file(s) into Contents/Resources/engine/lib/."

# ---------------------------------------------------------------------------
# Hard Verification: Audit otool -L and LC_RPATH for Zero External References
# ---------------------------------------------------------------------------
log "Verifying zero external Homebrew / /usr/local links across all bundled Mach-O files"

AUDIT_TARGETS=("$APP_DIR/Contents/MacOS/FreeHarbor" "$ENGINE_BIN")
for dylib in "$ENGINE_TLS_DIR"/*.dylib "$ENGINE_LIB_DIR"/*.dylib; do
    [ -f "$dylib" ] || continue
    AUDIT_TARGETS+=("$dylib")
done

AUDIT_FAILURES=0
for macho in "${AUDIT_TARGETS[@]}"; do
    macho_dir="$(dirname "$macho")"
    while IFS= read -r dep; do
        [ -n "$dep" ] || continue
        case "$dep" in
            /opt/homebrew/*|/usr/local/*)
                printf 'FAIL [external dep]: %s -> %s\n' "$macho" "$dep" >&2
                AUDIT_FAILURES=$((AUDIT_FAILURES + 1))
                ;;
            /System/Library/*|/usr/lib/*)
                ;;
            @loader_path/*)
                rel="${dep#@loader_path/}"
                if [ ! -f "$macho_dir/$rel" ]; then
                    printf 'FAIL [missing @loader_path target]: %s -> %s (expected %s)\n' \
                        "$macho" "$dep" "$macho_dir/$rel" >&2
                    AUDIT_FAILURES=$((AUDIT_FAILURES + 1))
                fi
                ;;
            *)
                printf 'FAIL [unexpected non-system dep]: %s -> %s\n' "$macho" "$dep" >&2
                AUDIT_FAILURES=$((AUDIT_FAILURES + 1))
                ;;
        esac
    done < <(list_macho_deps "$macho")

    while IFS= read -r rpath; do
        [ -n "$rpath" ] || continue
        case "$rpath" in
            /opt/homebrew*|/usr/local*)
                printf 'FAIL [external LC_RPATH]: %s -> %s\n' "$macho" "$rpath" >&2
                AUDIT_FAILURES=$((AUDIT_FAILURES + 1))
                ;;
        esac
    done < <(list_macho_rpaths "$macho")
done

if [ "$AUDIT_FAILURES" -ne 0 ]; then
    die "Dependency audit failed with $AUDIT_FAILURES issue(s)."
fi
echo "Audit passed: 0 external /opt/homebrew or /usr/local references across ${#AUDIT_TARGETS[@]} Mach-O binary/library files."

# ---------------------------------------------------------------------------
# Step 4: Inside-Out Code Signing (Hardened Runtime for Developer ID)
# ---------------------------------------------------------------------------
log "Step 4/5: Code signing ($SIGN_MODE)"

sign_item() {
    local target="$1"
    if [ "$SIGN_MODE" = "developer-id" ]; then
        codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "$target"
    elif [ "$SIGN_MODE" = "adhoc" ]; then
        codesign --force --sign - "$target"
    fi
}

if [ "$SIGN_MODE" = "unsigned" ]; then
    echo "Skipping code signing (--unsigned)."
else
    # 1. Every .dylib in Contents/Resources/engine/lib/
    for dylib in "$ENGINE_LIB_DIR"/*.dylib; do
        [ -f "$dylib" ] || continue
        sign_item "$dylib"
    done

    # 2. Every .dylib in Contents/Resources/engine/plugins/tls/
    for plugin in "$ENGINE_TLS_DIR"/*.dylib; do
        [ -f "$plugin" ] || continue
        sign_item "$plugin"
    done

    # 3. Embedded engine executable
    sign_item "$ENGINE_BIN"

    # 4. Outer FreeHarbor.app bundle
    sign_item "$APP_DIR"

    echo "Verifying code signature..."
    codesign --verify --deep --strict --verbose=2 "$APP_DIR"
fi

touch "$APP_DIR"

# ---------------------------------------------------------------------------
# Step 5: Create DMG & Optional Notarization
# ---------------------------------------------------------------------------
log "Step 5/5: Creating styled $DMG_PATH"

DMG_WORK="$(mktemp -d "${TMPDIR:-/tmp}/freeharbor-dmg.XXXXXX")"
DMG_STAGE="$DMG_WORK/stage"
RW_DMG="$DMG_WORK/FreeHarbor-rw.dmg"
ATTACHED_DEV=""

cleanup() {
    if [ -n "$ATTACHED_DEV" ]; then
        hdiutil detach "$ATTACHED_DEV" -quiet >/dev/null 2>&1 || hdiutil detach "$ATTACHED_DEV" -force -quiet >/dev/null 2>&1 || true
    fi
    rm -rf "$DMG_WORK"
}
trap cleanup EXIT

mkdir -p "$DMG_STAGE/.background"
ditto "$APP_DIR" "$DMG_STAGE/FreeHarbor.app"
ln -s /Applications "$DMG_STAGE/Applications"
cp "$DMG_BG_SRC" "$DMG_STAGE/.background/background.tiff"

STAGE_MB="$(du -sm "$DMG_STAGE" | awk '{print $1}')"
DMG_SIZE_MB=$((STAGE_MB + 40))

hdiutil create \
    -volname "FreeHarbor" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDRW \
    -size "${DMG_SIZE_MB}m" \
    "$RW_DMG"

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
ATTACHED_DEV="$(printf '%s\n' "$ATTACH_OUT" | awk '$1 ~ /^\/dev\/disk/ { print $1; exit }')"
MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUT" | awk -F'\t' 'NF >= 3 && $3 != "" { print $3; exit }')"
[ -n "$ATTACHED_DEV" ] && [ -d "$MOUNT_POINT" ] || die "Failed to attach writable DMG for Finder layout."

MOUNT_VOL_NAME="$(basename "$MOUNT_POINT")"

# Copy custom volume icon onto the mounted image and set the custom-icon attribute
cp "$ICON_SRC" "$MOUNT_POINT/.VolumeIcon.icns"
SETFILE_BIN="$(xcrun -f SetFile 2>/dev/null || true)"
if [ -n "$SETFILE_BIN" ] && [ -x "$SETFILE_BIN" ]; then
    "$SETFILE_BIN" -a C "$MOUNT_POINT" || true
    "$SETFILE_BIN" -a V "$MOUNT_POINT/.VolumeIcon.icns" || true
fi

# Configure Finder drag-to-Applications window layout (640x400 canvas + ~28pt title bar)
if osascript - "$MOUNT_VOL_NAME" <<'APPLESCRIPT'
on run argv
    set volName to item 1 of argv
    tell application "Finder"
        tell disk volName
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set the bounds of container window to {160, 140, 800, 568}
            set viewOptions to the icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 112
            set text size of viewOptions to 13
            set background picture of viewOptions to file ".background:background.tiff"
            set position of item "FreeHarbor.app" of container window to {175, 182}
            set position of item "Applications" of container window to {465, 182}
            close
            open
            update without registering applications
            delay 2
            close
        end tell
    end tell
end run
APPLESCRIPT
then
    echo "Applied Finder DMG window layout (.DS_Store)."
else
    echo "Warning: Could not configure Finder DMG layout via AppleScript (headless or Automation denied); continuing with standard DMG." >&2
fi

rm -rf "$MOUNT_POINT/.fseventsd" 2>/dev/null || true
sync
hdiutil detach "$ATTACHED_DEV" -quiet || hdiutil detach "$ATTACHED_DEV" -force -quiet
ATTACHED_DEV=""

hdiutil convert "$RW_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$DMG_PATH"

if [ "$SIGN_MODE" = "developer-id" ]; then
    echo "Signing DMG with Developer ID..."
    codesign --force --timestamp --sign "$DEVELOPER_ID_APP" "$DMG_PATH"
    codesign --verify --verbose=2 "$DMG_PATH"
fi

if [ "$DO_NOTARIZE" -eq 1 ]; then
    log "Submitting DMG for Apple notarization (profile: $NOTARY_PROFILE)"
    xcrun notarytool submit "$DMG_PATH" \
        --keychain-profile "$NOTARY_PROFILE" \
        --wait

    log "Stapling notarization tickets to DMG and FreeHarbor.app"
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler staple "$APP_DIR"

    log "Verifying Gatekeeper assessment"
    spctl -a -vvv -t exec "$APP_DIR"
fi

log "Release packaging complete!"
echo "App bundle: $APP_DIR"
echo "DMG image:  $DMG_PATH"
