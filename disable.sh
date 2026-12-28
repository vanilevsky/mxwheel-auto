#!/bin/sh
set -eu
cd "$(dirname "$0")"
label=local.mxwheel.auto
domain="gui/$(id -u)"
plist="$HOME/Library/LaunchAgents/$label.plist"
if launchctl print "$domain/$label" >/dev/null 2>&1; then
    launchctl bootout "$domain/$label"
fi
if [ -f "$plist" ]; then
    mkdir -p build
    mv "$plist" "build/disabled-$(date +%Y%m%d-%H%M%S).plist"
fi
open -W -n -g "$HOME/Applications/MXWheel Auto.app" --args --restore
