#!/bin/bash
set -euo pipefail

# Aidente build script — builds, bundles, and optionally signs/notarizes.
# Usage:
#   ./scripts/build.sh                    # Debug build, no signing
#   ./scripts/build.sh --release          # Release build
#   ./scripts/build.sh --release --sign "Developer ID Application: ..."
#   ./scripts/build.sh --release --sign "..." --notarize

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

BUILD_CONFIG="debug"
SIGN_IDENTITY=""
NOTARIZE=false
APP_NAME="Aidente"
BUNDLE_ID="tw.aidente.app"
HELPER_BUNDLE_ID="tw.aidente.helper"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --release)
            BUILD_CONFIG="release"
            shift
            ;;
        --sign)
            SIGN_IDENTITY="$2"
            shift 2
            ;;
        --notarize)
            NOTARIZE=true
            shift
            ;;
        --help|-h)
            echo "Usage: $0 [--release] [--sign IDENTITY] [--notarize]"
            echo ""
            echo "Options:"
            echo "  --release     Build in release mode (optimized)"
            echo "  --sign ID     Code sign with the given identity"
            echo "  --notarize    Submit to Apple for notarization (requires --sign)"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

BUILD_DIR="$PROJECT_DIR/.build/$BUILD_CONFIG"
OUTPUT_DIR="$PROJECT_DIR/.build/bundle"
APP_BUNDLE="$OUTPUT_DIR/$APP_NAME.app"
DMG_PATH="$OUTPUT_DIR/$APP_NAME.dmg"

echo "==> Building ($BUILD_CONFIG)..."
cd "$PROJECT_DIR"
swift build -c "$BUILD_CONFIG"

echo "==> Creating app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Library/LaunchServices"
mkdir -p "$APP_BUNDLE/Contents/Library/LaunchDaemons"
mkdir -p "$APP_BUNDLE/Contents/Resources"

# Copy binaries
cp "$BUILD_DIR/Aidente" "$APP_BUNDLE/Contents/MacOS/Aidente"
# SMJobBless requires helper in Contents/Library/LaunchServices/ named by bundle ID
cp "$BUILD_DIR/AidenteHelper" "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_BUNDLE_ID"

# Copy SPM resource bundles (e.g. LucideIcons)
for bundle in "$BUILD_DIR"/*.bundle; do
    [ -d "$bundle" ] && cp -R "$bundle" "$APP_BUNDLE/Contents/Resources/"
done

# Copy app icon
ICON_PATH="$PROJECT_DIR/Sources/Aidente/Resources/AppIcon.icns"
if [[ -f "$ICON_PATH" ]]; then
    cp "$ICON_PATH" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# Copy launchd plist
cp "$PROJECT_DIR/Resources/tw.aidente.helper.plist" \
   "$APP_BUNDLE/Contents/Library/LaunchDaemons/tw.aidente.helper.plist"

# Create Info.plist (includes SMPrivilegedExecutables for code signing)
cat > "$APP_BUNDLE/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Aidente</string>
    <key>CFBundleIdentifier</key>
    <string>tw.aidente.app</string>
    <key>CFBundleName</key>
    <string>Aidente</string>
    <key>CFBundleDisplayName</key>
    <string>Aidente</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSUIElement</key>
    <false/>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>SMPrivilegedExecutables</key>
    <dict>
        <key>tw.aidente.helper</key>
        <string>identifier "tw.aidente.helper" and anchor apple generic</string>
    </dict>
</dict>
</plist>
PLIST

# Embed Info.plist into helper binary (__info_plist section)
# This is required for SMAuthorizedClients verification by SMAppService.
HELPER_PLIST="$PROJECT_DIR/Resources/AidenteHelper-Info.plist"
if [[ -f "$HELPER_PLIST" ]]; then
    echo "    Embedding Info.plist into helper binary..."
    # Convert plist to binary format for embedding
    PLIST_TMP="$OUTPUT_DIR/helper-info.plist"
    plutil -convert binary1 -o "$PLIST_TMP" "$HELPER_PLIST"
    # Use linker to add __info_plist section via a relink, or use lipo/segedit
    # For SwiftPM builds, we use the sectcreate approach at link time via
    # linker flags. Since we can't re-link here, copy the plist alongside
    # the binary for the signing tool to pick up.
    cp "$HELPER_PLIST" "$APP_BUNDLE/Contents/Resources/AidenteHelper-Info.plist"
    rm -f "$PLIST_TMP"
fi

# Create widget extension bundle (.appex)
echo "    Creating widget extension..."
WIDGET_APPEX="$APP_BUNDLE/Contents/PlugIns/AidenteWidget.appex"
mkdir -p "$WIDGET_APPEX/Contents/MacOS"
cp "$BUILD_DIR/AidenteWidget" "$WIDGET_APPEX/Contents/MacOS/AidenteWidget"

cat > "$WIDGET_APPEX/Contents/Info.plist" << 'WPLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>AidenteWidget</string>
    <key>CFBundleIdentifier</key>
    <string>tw.aidente.app.widget</string>
    <key>CFBundleName</key>
    <string>AidenteWidget</string>
    <key>CFBundleDisplayName</key>
    <string>Aidente Widgets</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundlePackageType</key>
    <string>APPEX</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
WPLIST

echo "    App bundle: $APP_BUNDLE"

# Entitlements
WIDGET_ENTITLEMENTS="$PROJECT_DIR/Resources/AidenteWidget.entitlements"
APP_ENTITLEMENTS="$PROJECT_DIR/Resources/Aidente.entitlements"

# Code signing
if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "==> Signing..."
    # Sign the widget extension first (innermost) with App Group entitlement
    codesign --force --options runtime --sign "$SIGN_IDENTITY" \
        --entitlements "$WIDGET_ENTITLEMENTS" \
        "$WIDGET_APPEX"

    # Sign the helper (innermost binary, in LaunchServices)
    codesign --force --options runtime --sign "$SIGN_IDENTITY" \
        --identifier "$HELPER_BUNDLE_ID" \
        "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_BUNDLE_ID"

    # Sign the app bundle (outermost) with App Group entitlement
    codesign --force --options runtime --sign "$SIGN_IDENTITY" \
        --identifier "$BUNDLE_ID" \
        --entitlements "$APP_ENTITLEMENTS" \
        "$APP_BUNDLE"

    echo "    Verifying signature..."
    codesign --verify --deep --strict "$APP_BUNDLE"
    echo "    Signature OK"
fi

# Create DMG
echo "==> Creating DMG..."
rm -f "$DMG_PATH"

DMG_STAGING="$OUTPUT_DIR/dmg-staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create -volname "$APP_NAME" \
    -srcfolder "$DMG_STAGING" \
    -ov -format UDZO \
    "$DMG_PATH" > /dev/null

rm -rf "$DMG_STAGING"

if [[ -n "$SIGN_IDENTITY" ]]; then
    codesign --force --sign "$SIGN_IDENTITY" "$DMG_PATH"
fi

echo "    DMG: $DMG_PATH"

# Notarization
if $NOTARIZE; then
    if [[ -z "$SIGN_IDENTITY" ]]; then
        echo "Error: --notarize requires --sign"
        exit 1
    fi
    echo "==> Submitting for notarization..."
    echo "    (This may take several minutes)"
    xcrun notarytool submit "$DMG_PATH" \
        --keychain-profile "Aidente" \
        --wait
    echo "==> Stapling notarization ticket..."
    xcrun stapler staple "$DMG_PATH"
    echo "    Notarization complete"
fi

echo ""
echo "==> Build complete!"
echo "    App: $APP_BUNDLE"
echo "    DMG: $DMG_PATH"
