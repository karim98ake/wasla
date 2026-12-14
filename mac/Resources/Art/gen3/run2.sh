#!/bin/zsh
STYLE="glossy 3D icon, soft clay render, rounded friendly shapes, warm palette (terracotta, saffron, mint green, cream), soft studio lighting from top-left, high detail, centered, object fills about 80% of the frame, isolated on a perfectly flat solid pure magenta #FF00FF background, no shadow on the background, no floor, no text, no letters, no logos, respectful"
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE square image: $2. Then copy the generated PNG into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
set -A L \
 "d-bible|a closed leather Holy Bible book with a small simple gold cross on the cover, beside a lit candle" \
 "d-torah|a Torah scroll partly unrolled on two wooden handles, with a small menorah beside it" \
 "d-leaf|a calm lotus flower floating on a little water drop with a soft glow, mindfulness" \
 "d-private|a closed padlock made of cream ceramic with a small heart, privacy" \
 "d-globe|a small globe with a map pin, choosing a city" \
 "d-wave|a cute friendly waving hand, welcome" \
 "d-sport|a pair of running shoes with a small dumbbell" \
 "d-water|a glass of water with a lemon slice and droplets" \
 "d-focus|a target with an arrow in the bullseye and a small timer" \
 "d-phone|a smartphone with a sleeping moon and zzz on the screen, less phone time" \
 "d-family|a small cozy house with a red heart above it" \
 "d-learn|an open book with a graduation cap on top" \
 "d-sleep|a crescent moon on a soft pillow with stars" \
 "d-palette|a painter palette with color dots and a brush, theme and colors" \
 "d-party|a party popper with confetti bursting, celebration"
i=0
for e in $L; do n=${e%%|*}; d=${e#*|}; gen $n "$d, $STYLE" & i=$((i+1)); if (( i % 5 == 0 )); then wait; fi; done
wait; echo done > DONE
