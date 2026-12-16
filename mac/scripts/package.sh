#!/bin/zsh
# The Mac download for the landing: builds Wasla.app without launching it (Island keeps running)
# and zips it to build/dist/Wasla-mac-arm64.zip. Copy that zip to landing/public/downloads/.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/dist
rm -rf "$OUT"; mkdir -p "$OUT"
APP="$OUT/Wasla.app" NO_LAUNCH=1 scripts/run.sh
ditto -c -k --keepParent "$OUT/Wasla.app" "$OUT/Wasla-mac-arm64.zip"
echo "Zip prêt : $OUT/Wasla-mac-arm64.zip ($(du -h "$OUT/Wasla-mac-arm64.zip" | cut -f1))"
