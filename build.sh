#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="build/MXWheel Auto.app"
mkdir -p "$app/Contents/MacOS"
clang -O2 -Wall -Wextra -Werror -Wno-unused-parameter -fobjc-arc -framework AppKit -framework IOKit -framework CoreGraphics MXWheel.m -o "$app/Contents/MacOS/MXWheel Auto"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>MXWheel Auto</string>
<key>CFBundleIdentifier</key><string>local.mxwheel.auto</string>
<key>CFBundleExecutable</key><string>MXWheel Auto</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>3.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${MXWHEEL_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --verbose "$app"
"$app/Contents/MacOS/MXWheel Auto" --test
