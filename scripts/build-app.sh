#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="Cropmark"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

mkdir -p .build/module-cache
export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/module-cache"

echo "Building Cropmark (release)..."
swift build -c release \
    --disable-sandbox \
    -Xswiftc -module-cache-path -Xswiftc "$ROOT_DIR/.build/module-cache" \
    -Xswiftc -warnings-as-errors

BINARY_PATH="$(swift build -c release --disable-sandbox --show-bin-path)/CropmarkApp"
if [[ ! -x "$BINARY_PATH" ]]; then
    echo "Error: expected compiled binary at $BINARY_PATH" >&2
    exit 1
fi

TMP_DIR="$ROOT_DIR/.build/app-bundle-tmp"
rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

ICONSET_DIR="$TMP_DIR/AppIcon.iconset"
ICNS_PATH="$TMP_DIR/AppIcon.icns"

echo "Generating native Retina AppIcon.icns..."
"$BINARY_PATH" --generate-icon "$ICONSET_DIR"
if ! iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH" 2>/dev/null; then
    echo "iconutil unavailable in this environment; writing ICNS directly via built-in encoder..."
    "$BINARY_PATH" --generate-icns "$ICNS_PATH"
fi

echo "Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BINARY_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Cropmark</string>
    <key>CFBundleExecutable</key>
    <string>Cropmark</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.cropmark.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Cropmark</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Cropmark uses Screen Recording permission solely to capture screenshots locally on your Mac.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>PNG Image</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.png</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>JPEG Image</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.jpeg</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>TIFF Image</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.tiff</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>HEIC Image</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.heic</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "Signing $APP_BUNDLE (identity: $SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - \
        -r='designated => identifier "com.cropmark.app"' \
        "$APP_BUNDLE"
else
    codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

BUNDLE_SIZE="$(du -sh "$APP_BUNDLE" | awk '{print $1}')"
echo "Built $APP_BUNDLE ($BUNDLE_SIZE)"
