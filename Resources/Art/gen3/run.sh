#!/bin/zsh
STYLE="glossy 3D icon, soft clay render, rounded friendly shapes, warm Moroccan palette (terracotta, saffron, mint green, cream) with subtle zellige details, soft studio lighting from top-left, gentle inner glow, high detail, centered, object fills about 80% of the frame, isolated on a perfectly flat solid pure magenta #FF00FF background, no shadow on the background, no floor, no text, no letters, no logos"
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE square image: $2. Then copy the generated PNG into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
set -A L \
 "d-home|a small cozy Moroccan house with green tiled roof and a warm lit lantern" \
 "d-msg|two overlapping chat speech bubbles, one mint green one cream, with three dots" \
 "d-clip|a clipboard with a pinned note and a small heart sticker" \
 "d-files|an open tray box with photos and a document sticking out" \
 "d-tools|a red toolbox with a wrench and a pencil" \
 "d-cam|a retro camera with a big glossy lens and a tiny red light" \
 "d-agents|a friendly small robot head with glowing warm eyes and an antenna" \
 "d-quran|a closed green Quran book with gold geometric border resting on a carved wooden rahla stand, respectful" \
 "d-settings|a brass gear with a small screwdriver" \
 "d-mail|a cream envelope with a red wax seal and a notification dot" \
 "d-area|a dashed selection rectangle frame with a crosshair, screenshot of an area" \
 "d-window|a small app window with a camera shutter badge, screenshot of a window" \
 "d-screen|a desktop monitor with a camera shutter badge, screenshot of the screen" \
 "d-record|a red record button inside a monitor, screen recording" \
 "d-mic|a vintage studio microphone" \
 "d-folder|an open folder with a photo peeking out" \
 "d-ai|a glowing spark star over a little brain, artificial intelligence usage" \
 "d-chart|a small rising bar chart with a ring gauge, weekly usage" \
 "d-music|a vinyl record with a music note" \
 "d-prayer|a crescent moon above a minaret with a small clock"
i=0
for e in $L; do n=${e%%|*}; d=${e#*|}; gen $n "$d, $STYLE" & i=$((i+1)); if (( i % 5 == 0 )); then wait; fi; done
wait; echo done > DONE
