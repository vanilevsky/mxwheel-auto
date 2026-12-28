#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="$HOME/Applications/MXWheel Auto.app"
exe="$app/Contents/MacOS/MXWheel Auto"
label=local.mxwheel.auto
domain="gui/$(id -u)"
plist="$HOME/Library/LaunchAgents/$label.plist"
test -x "$exe"
codesign --verify --strict "$app"
mkdir -p "$HOME/Library/LaunchAgents" build
if [ -e "$plist" ]; then
    echo "$plist already exists. Refusing to overwrite." >&2
    exit 1
fi
template="build/$label.plist"
cat > "$template" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>Label</key><string>local.mxwheel.auto</string>
<key>ProgramArguments</key><array><string>--watch</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
<key>ThrottleInterval</key><integer>10</integer>
<key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
PLIST
plutil -insert ProgramArguments.0 -string "$exe" "$template"
plutil -lint "$template"
test "$(plutil -extract ProgramArguments.0 raw "$template")" = "$exe"
test "$(plutil -extract ProgramArguments.1 raw "$template")" = "--watch"
test "$(plutil -extract ProgramArguments raw "$template")" = 2
install -m 644 "$template" "$plist"
launchctl bootstrap "$domain" "$plist"
