#!/bin/zsh
# Build Island, wrap it in Island.app (no Dock icon), sign it ad hoc and start it.
# Usage: scripts/run.sh          (release build)
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. The now-playing adapter (ThirdParty/mediaremote-adapter, BSD-3), built once. Needs cmake.
ADAPTER=".build/mediaremote-adapter/MediaRemoteAdapter.framework"
if [ ! -d "$ADAPTER" ]; then
  command -v cmake >/dev/null || { echo "cmake manque : brew install cmake"; exit 1; }
  cmake -S ThirdParty/mediaremote-adapter -B .build/mediaremote-adapter -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 >/dev/null
  cmake --build .build/mediaremote-adapter --target MediaRemoteAdapter -j 8 >/dev/null
fi

# 2. The app. A failed build stops here (the old binary is not reused).
if ! swift build -c release 2>&1 | grep -v "^\[" ; then :; fi
swift build -c release >/dev/null 2>&1 || { echo "Build échoué : voir les erreurs au-dessus."; exit 1; }
BIN=".build/release/Island"
APP="build/Island.app"
# never cut a « Hder » recording: its marker file exists while it runs
MARK="$HOME/Library/Application Support/Island/hder/recording"
if [ -f "$MARK" ] && pgrep -xq Island && [ -z "$FORCE" ]; then
  echo "Hder kaysjjel daba: ma n3awedch nlanci Island (FORCE=1 ila bghiti)."; exit 1
fi
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Island"
cp Resources/Info.plist "$APP/Contents/Info.plist"
for d in Audio Quran Adhkar; do [ -d "Resources/$d" ] && cp -R "Resources/$d" "$APP/Contents/Resources/"; done
cp Resources/SOURCES.md "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Darija" && cp scripts/darija/serve.py "$APP/Contents/Resources/Darija/"
cp -R "$ADAPTER" "$APP/Contents/Resources/"
cp ThirdParty/mediaremote-adapter/bin/mediaremote-adapter.pl "$APP/Contents/Resources/"
cp ThirdParty/mediaremote-adapter/LICENSE "$APP/Contents/Resources/MediaRemoteAdapter-LICENSE.txt"
cp ThirdParty/LiveIsland-LICENSE.txt "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/Resources/MediaRemoteAdapter.framework" >/dev/null
codesign --force --sign - --identifier ma.karim.island "$APP" >/dev/null
pkill -x Island 2>/dev/null || true
sleep 0.3
open "$APP"
echo "Island lanci : $APP"
