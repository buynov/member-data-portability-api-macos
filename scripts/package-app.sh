#!/bin/bash
# Builds build/LinkedIn Member Data.app. Requires the Swift command-line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --build-system native
BIN_DIR="$(swift build -c release --build-system native --show-bin-path)"
APP="build/LinkedIn Member Data.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN_DIR/MemberData" "$APP/Contents/MacOS/MemberData"
cp Packaging/Info.plist "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/MemberData"

codesign --force --sign - "$APP/Contents/MacOS/MemberData"
codesign --force --sign - --entitlements Packaging/MemberData.entitlements "$APP"

echo "Built $APP"
