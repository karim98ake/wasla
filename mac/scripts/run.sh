#!/bin/zsh
# Build Island, wrap it in Island.app (no Dock icon), sign it ad hoc and start it.
# Usage: scripts/run.sh          (release build)
#        APP=build/dist/Wasla.app NO_LAUNCH=1 scripts/run.sh   (bundle only, Island keeps running; see package.sh)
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
APP="${APP:-build/Island.app}"
NO_LAUNCH="${NO_LAUNCH:-}"
# never cut a « Hder » recording: its marker file exists while it runs
MARK="$HOME/Library/Application Support/Island/hder/recording"
if [ -z "$NO_LAUNCH" ] && [ -f "$MARK" ] && pgrep -xq Island && [ -z "${FORCE:-}" ]; then
  echo "Hder kaysjjel daba: ma n3awedch nlanci Island (FORCE=1 ila bghiti)."; exit 1
fi
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Island"
strip -S "$APP/Contents/MacOS/Island"   # the debug map holds the build folder's full path
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Art" && cp Resources/Art/*.png Resources/Art/*.jpg "$APP/Contents/Resources/Art/" && cp -R Resources/Art/h "$APP/Contents/Resources/Art/"
[ -d Resources/Fonts ] && cp -R Resources/Fonts "$APP/Contents/Resources/"
for d in Audio Quran Adhkar Bridge; do [ -d "Resources/$d" ] && cp -R "Resources/$d" "$APP/Contents/Resources/"; done
cp Resources/SOURCES.md "$APP/Contents/Resources/"
mkdir -p "$APP/Contents/Resources/Darija" && cp scripts/darija/serve.py "$APP/Contents/Resources/Darija/"
cp -R "$ADAPTER" "$APP/Contents/Resources/"
cp ThirdParty/mediaremote-adapter/bin/mediaremote-adapter.pl "$APP/Contents/Resources/"
cp ThirdParty/mediaremote-adapter/LICENSE "$APP/Contents/Resources/MediaRemoteAdapter-LICENSE.txt"
cp ThirdParty/LiveIsland-LICENSE.txt "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/Resources/MediaRemoteAdapter.framework" >/dev/null
# « Island Local » (scripts/signing-setup.sh) keeps macOS permissions across builds; ad hoc otherwise
SIGN="$HOME/Library/Application Support/Island/signing"
if [ -f "$SIGN/island.keychain-db" ] && [ -f "$SIGN/pass" ]; then
  security unlock-keychain -p "$(cat "$SIGN/pass")" "$SIGN/island.keychain-db"
  ID=$(/usr/bin/openssl x509 -in "$SIGN/island-local.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
  codesign --force --keychain "$SIGN/island.keychain-db" --sign "$ID" --identifier ma.karim.island "$APP" >/dev/null
else
  codesign --force --sign - --identifier ma.karim.island "$APP" >/dev/null
fi
[ -n "$NO_LAUNCH" ] && { echo "App prête (pas lancée) : $APP"; exit 0; }
pkill -x Island 2>/dev/null || true
sleep 0.3
open "$APP"
echo "Island lanci : $APP"
