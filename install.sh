#!/bin/bash
# First installation only. Never replace an existing app or LaunchAgent.
set -euo pipefail
cd "$(dirname "$0")"
umask 077
label=local.arloor.display-recover
base="$HOME/Library/Application Support/DisplayRecover"
app="$base/DisplayRecover.app"
plist="$HOME/Library/LaunchAgents/$label.plist"
gui="gui/$(id -u)"
if [[ -e "$app" || -e "$plist" ]] || launchctl print "$gui/$label" >/dev/null 2>&1; then
    echo 'DisplayRecover already installed. Stop and back up the old installation first.' >&2
    exit 1
fi
./build-manual.sh
src=build/DisplayRecover.app
"$src/Contents/MacOS/display-recover" --dry-run
mkdir -p "$base" "$HOME/Library/Logs/DisplayRecover" "$HOME/Library/LaunchAgents"
ditto "$src" "$app"
codesign --verify --strict "$app"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -array "$plist"
plutil -insert ProgramArguments.0 -string "$app/Contents/MacOS/display-recover" "$plist"
plutil -insert RunAtLoad -bool YES "$plist"
plutil -insert KeepAlive -dictionary "$plist"
plutil -insert KeepAlive.SuccessfulExit -bool NO "$plist"
plutil -insert LimitLoadToSessionType -string Aqua "$plist"
plutil -insert ThrottleInterval -integer 15 "$plist"
plutil -insert Umask -integer 63 "$plist"
plutil -lint "$plist"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
launchctl bootstrap "$gui" "$plist"
sleep 2
launchctl print "$gui/$label" | grep 'state = running'
