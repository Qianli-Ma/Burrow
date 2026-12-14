#!/bin/bash
# Builds Burrow.app from the Swift package.
# Usage: scripts/build-app.sh [--debug] [--open]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG=release
OPEN=false
for arg in "$@"; do
    case "$arg" in
        --debug) CONFIG=debug ;;
        --open) OPEN=true ;;
        *) echo "Unknown option: $arg" >&2; exit 1 ;;
    esac
done

cd "$ROOT"

# With only the Command Line Tools installed, the macOS 27 SDK's SwiftUI macros
# (@State) have no compiler plugin. Fall back to the newest older SDK if needed.
pick_sdk() {
    local sdk
    for sdk in $(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX2[0-6]*.sdk 2> /dev/null | sort -rV); do
        echo "$sdk"
        return 0
    done
    return 1
}

build() {
    local rc=0
    swift build -c "$CONFIG" > "$ROOT/.build/last-build.log" 2>&1 || rc=$?
    grep -E 'error:|Build complete' "$ROOT/.build/last-build.log" | sed 's/\x1b\[[0-9;]*m//g' | grep -v '^ ' | sort -u | head -20 || true
    return "$rc"
}

mkdir -p .build
DEV_DIR="$(xcode-select -p 2> /dev/null || true)"
if [[ -z "${SDKROOT:-}" ]] && ! find "$DEV_DIR" -name '*SwiftUIMacros*' -print -quit 2> /dev/null | grep -q .; then
    if FALLBACK_SDK=$(pick_sdk); then
        echo "No SwiftUI macro plugin in $DEV_DIR; using SDK $FALLBACK_SDK"
        export SDKROOT="$FALLBACK_SDK"
    fi
fi
if ! build; then
    if grep -q "SwiftUIMacros" .build/last-build.log && FALLBACK_SDK=$(pick_sdk); then
        echo "Retrying with SDK: $FALLBACK_SDK"
        export SDKROOT="$FALLBACK_SDK"
        build
    else
        echo "Build failed; see .build/last-build.log" >&2
        exit 1
    fi
fi

BIN="$(swift build -c "$CONFIG" --show-bin-path)/Burrow"
APP="$ROOT/build/Burrow.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Burrow"

VERSION="1.0.0"
cat > "$APP/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Burrow</string>
    <key>CFBundleDisplayName</key><string>Burrow</string>
    <key>CFBundleIdentifier</key><string>app.burrow.mole-gui</string>
    <key>CFBundleExecutable</key><string>Burrow</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>Burrow</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHumanReadableCopyright</key><string>Unofficial GUI for the Mole CLI (GPL-3.0).</string>
    <key>NSDesktopFolderUsageDescription</key><string>Mole scans your Desktop for installer files and disk usage.</string>
    <key>NSDocumentsFolderUsageDescription</key><string>Mole scans Documents for installer files and disk usage.</string>
    <key>NSDownloadsFolderUsageDescription</key><string>Mole scans Downloads for installer files and disk usage.</string>
    <key>NSAppleEventsUsageDescription</key><string>Mole removes login items left behind by uninstalled apps.</string>
</dict>
</plist>
EOF

# Icon
ICONSET="$ROOT/.build/Burrow.iconset"
if [[ ! -f "$ROOT/.build/icon-1024.png" ]]; then
    swift "$ROOT/scripts/make-icon.swift" "$ROOT/.build/icon-1024.png"
fi
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$ROOT/.build/icon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" > /dev/null
    sips -z $((s * 2)) $((s * 2)) "$ROOT/.build/icon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Burrow.icns"

codesign --force --deep --sign - "$APP" > /dev/null 2>&1 || echo "warning: ad-hoc codesign failed" >&2

echo "Built $APP"
if [[ "$OPEN" == "true" ]]; then open "$APP"; fi
