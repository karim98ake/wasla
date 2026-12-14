#!/bin/zsh
STYLE="glossy 3D icon, soft clay render, rounded friendly shapes, soft studio lighting from top-left, high detail, centered, object fills about 80% of the frame, isolated on a perfectly flat solid pure magenta #FF00FF background, no shadow on the background, no floor"
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE square image: $2. Style: $STYLE. Then copy the generated PNG into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
gen d-lang-dar "a waving Moroccan flag (red with a green five-pointed star outline) on a small rounded pole, next to a cute mint tea glass, no text" &
gen d-lang-fr "a waving French flag (blue white red vertical stripes) on a small rounded pole, next to a small croissant, no text" &
gen d-lang-en "a waving British flag Union Jack on a small rounded pole, next to a small red double-decker bus toy, no text" &
gen d-lang-ar "a single big golden Arabic calligraphy letter ض carved like a 3D ornament on a small green zellige tile stand" &
gen d-city "a cute 3D map pin over a tiny Moroccan city with a minaret and palm trees, no text" &
wait
touch DONE4
