#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
out="${1:-build}"
mkdir -p "$out"
swiftc ModePair.swift ModePairTests.swift -o "$out/mode-pair-tests"
"$out/mode-pair-tests"
app="$out/DisplayRecover.app"
mkdir -p "$app/Contents/MacOS"
cp DisplayRecover-Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
swiftc -O ModePair.swift Manual.swift Notifications.swift -o "$app/Contents/MacOS/display-recover"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
