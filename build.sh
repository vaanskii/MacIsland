#!/bin/bash
# Builds build/MacIsland.app.   ./build.sh run   also (re)starts it.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/MacIsland.app

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/MacIsland" "$APP/Contents/MacOS/MacIsland"
cp Info.plist "$APP/Contents/Info.plist"
clang -arch arm64 -arch arm64e -arch x86_64 -mmacosx-version-min=14.0 -dynamiclib -fobjc-arc -O2 \
  -framework Foundation Bridge/nowplaying.m -o "$APP/Contents/Resources/nowplaying.dylib"

# A real certificate keeps macOS permissions between rebuilds; "-" is the fallback.
ID=$(security find-identity -v -p codesigning | awk '$1=="1)"{print $2}')
codesign --force --sign "${ID:--}" "$APP/Contents/Resources/nowplaying.dylib"
codesign --force --sign "${ID:--}" "$APP"
echo "Built $APP"

if [ "${1:-}" = run ]; then
  pkill -x MacIsland && sleep 0.5 || true
  open "$APP"
fi
