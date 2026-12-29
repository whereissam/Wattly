#!/bin/bash
set -euo pipefail

# Wattly build script — builds via xcodebuild, bundles, and optionally signs/notarizes.
# Usage:
#   ./scripts/build.sh                    # Debug build, no signing
#   ./scripts/build.sh --release          # Release build
#   ./scripts/build.sh --release --sign "Apple Development: ..."
#   ./scripts/build.sh --release --sign "..." --notarize
#   DEVELOPMENT_TEAM=XXXXXXXXXX ./scripts/build.sh --release --sign "..."   # your own team

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

BUILD_CONFIG="debug"
XCODE_CONFIG="Debug"
SIGN_IDENTITY=""
NOTARIZE=false
APP_NAME="Wattly"
BUNDLE_ID="tw.wattly.app"
HELPER_BUNDLE_ID="tw.wattly.helper"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --release)
            BUILD_CONFIG="release"
            XCODE_CONFIG="Release"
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

OUTPUT_DIR="$PROJECT_DIR/.build/bundle"
APP_BUNDLE="$OUTPUT_DIR/$APP_NAME.app"
DMG_PATH="$OUTPUT_DIR/$APP_NAME.dmg"

# The Swift targets link the Rust SMC static library, so build it first.
echo "==> Building Rust SMC library..."
"$SCRIPT_DIR/build-rust.sh"

# Ensure Xcode project is up to date
echo "==> Generating Xcode project..."
cd "$PROJECT_DIR"
if command -v xcodegen &>/dev/null; then
    xcodegen generate
else
    echo "    xcodegen not found — using existing .xcodeproj"
fi

# Build with xcodebuild (this properly builds the widget as an app extension)
echo "==> Building with xcodebuild ($XCODE_CONFIG)..."
DERIVED_DATA="$PROJECT_DIR/.build/DerivedData"

SIGN_ARGS=()
if [[ -n "$SIGN_IDENTITY" ]]; then
    SIGN_ARGS=(
        CODE_SIGN_IDENTITY="Apple Development"
        CODE_SIGNING_REQUIRED=YES
        CODE_SIGN_STYLE=Automatic
        DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-7G8HX9M7MF}"
    )
else
    SIGN_ARGS=(CODE_SIGN_IDENTITY="-" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO)
fi

xcodebuild build \
    -project "$PROJECT_DIR/Wattly.xcodeproj" \
    -scheme Wattly \
    -configuration "$XCODE_CONFIG" \
    -derivedDataPath "$DERIVED_DATA" \
    "${SIGN_ARGS[@]}" \
    DSTROOT="$OUTPUT_DIR" \
    2>&1 | tail -20

# Find the built app
BUILT_APP="$DERIVED_DATA/Build/Products/$XCODE_CONFIG/Wattly.app"
if [[ ! -d "$BUILT_APP" ]]; then
    echo "Error: Built app not found at $BUILT_APP"
    exit 1
fi

echo "==> Copying app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$OUTPUT_DIR"
cp -R "$BUILT_APP" "$APP_BUNDLE"

# Ensure helper is in the right location for SMJobBless
echo "    Setting up SMJobBless layout..."
HELPER_SRC="$DERIVED_DATA/Build/Products/$XCODE_CONFIG/WattlyHelper"
if [[ -f "$HELPER_SRC" ]]; then
    mkdir -p "$APP_BUNDLE/Contents/Library/LaunchServices"
    mkdir -p "$APP_BUNDLE/Contents/Library/LaunchDaemons"
    cp "$HELPER_SRC" "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_BUNDLE_ID"
    cp "$PROJECT_DIR/Resources/tw.wattly.helper.plist" \
       "$APP_BUNDLE/Contents/Library/LaunchDaemons/tw.wattly.helper.plist"
fi

echo "    App bundle: $APP_BUNDLE"

# Verify widget extension is embedded (extensionkit uses Contents/Extensions/)
if [[ -d "$APP_BUNDLE/Contents/Extensions/WattlyWidget.appex" ]]; then
    WIDGET_APPEX="$APP_BUNDLE/Contents/Extensions/WattlyWidget.appex"
    echo "    Widget extension: embedded OK (Extensions/)"
elif [[ -d "$APP_BUNDLE/Contents/PlugIns/WattlyWidget.appex" ]]; then
    WIDGET_APPEX="$APP_BUNDLE/Contents/PlugIns/WattlyWidget.appex"
    echo "    Widget extension: embedded OK (PlugIns/)"
else
    WIDGET_APPEX=""
    echo "    WARNING: Widget extension not found in app bundle!"
fi

# Additional code signing (re-sign after helper copy)
WIDGET_ENTITLEMENTS="$PROJECT_DIR/Resources/WattlyWidget.entitlements"
APP_ENTITLEMENTS="$PROJECT_DIR/Resources/Wattly.entitlements"

if [[ -n "$SIGN_IDENTITY" ]]; then
    echo "==> Re-signing after helper placement..."

    # Sign the widget extension
    if [[ -n "$WIDGET_APPEX" && -d "$WIDGET_APPEX" ]]; then
        codesign --force --options runtime --sign "$SIGN_IDENTITY" \
            --entitlements "$WIDGET_ENTITLEMENTS" \
            "$WIDGET_APPEX"
    fi

    # Sign the helper
    if [[ -f "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_BUNDLE_ID" ]]; then
        codesign --force --options runtime --sign "$SIGN_IDENTITY" \
            --identifier "$HELPER_BUNDLE_ID" \
            "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_BUNDLE_ID"
    fi

    # Sign the app bundle
    codesign --force --options runtime --sign "$SIGN_IDENTITY" \
        --identifier "$BUNDLE_ID" \
        --entitlements "$APP_ENTITLEMENTS" \
        --deep \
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
        --keychain-profile "Wattly" \
        --wait
    echo "==> Stapling notarization ticket..."
    xcrun stapler staple "$DMG_PATH"
    echo "    Notarization complete"
fi

echo ""
echo "==> Build complete!"
echo "    App: $APP_BUNDLE"
echo "    DMG: $DMG_PATH"
