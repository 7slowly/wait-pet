#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=".build/WaitPet.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/WaitPet "$APP/Contents/MacOS/WaitPet"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/words.json Resources/phrases.json Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign -s - --force "$APP"
echo "Built: $(pwd)/$APP"
