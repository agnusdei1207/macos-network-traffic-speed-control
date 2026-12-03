#!/bin/bash
# 사용법: scripts/package.sh <빌드_산출물_디렉터리>
set -euo pipefail
cd "$(dirname "$0")/.."

BUILD_DIR="${1:?build directory required}"
APP="TrafficControl"
BUNDLE="$APP.app"
VERSION="${VERSION:-1.1.3}"

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BUILD_DIR/$APP" "$BUNDLE/Contents/MacOS/$APP"
cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
cp scripts/uninstall.sh "$BUNDLE/Contents/Resources/uninstall.sh"
cp scripts/helper.sh "$BUNDLE/Contents/Resources/helper.sh"
chmod 755 "$BUNDLE/Contents/Resources/uninstall.sh" "$BUNDLE/Contents/Resources/helper.sh"

cat > "$BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP</string>
    <key>CFBundleDisplayName</key>
    <string>Traffic Control</string>
    <key>CFBundleIdentifier</key>
    <string>com.agnusdei1207.trafficcontrol</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>$APP</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

printf 'APPL????' > "$BUNDLE/Contents/PkgInfo"
rm -f "$APP.zip"
zip -qry "$APP.zip" "$BUNDLE"
echo "Created $APP.zip (version $VERSION)"
