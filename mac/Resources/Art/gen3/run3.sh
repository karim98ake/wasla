#!/bin/zsh
STYLE="glossy 3D icon, soft clay render, rounded friendly shapes, warm Moroccan palette (terracotta, saffron, mint green, cream) with subtle zellige details, soft studio lighting from top-left, high detail, centered, object fills about 80% of the frame, isolated on a perfectly flat solid pure magenta #FF00FF background, no shadow on the background, no floor, no text, no letters, no logos"
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE square image: $2. Then copy the generated PNG into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
set -A L \
 "d-rename|a paper tag label with a pencil writing on it, renaming files" \
 "d-pdf|a red document page with a folded corner and a small ribbon bookmark, PDF document" \
 "d-image|a framed landscape photo with a small sun, picture" \
 "d-video|a film clapperboard with a play button" \
 "d-zip|a folder with a big zipper across it, compressed archive" \
 "d-cutout|scissors cutting a portrait photo out of its background, remove background" \
 "d-merge|two document pages joining into one with a small plus, merge" \
 "d-resize|a photo with four outward corner arrows, resize" \
 "d-compress|a document squeezed by a small vise clamp, make smaller" \
 "d-tasks|a checklist clipboard with green check marks" \
 "d-timer|a cute tomato kitchen timer, focus timer" \
 "d-notes|a notepad with a pencil and a coffee cup" \
 "d-calendar|a desk calendar page with a small star" \
 "d-audio|headphones with a music sound wave" \
 "d-gif|a stack of three small picture frames like animation frames with motion lines"
i=0
for e in $L; do n=${e%%|*}; d=${e#*|}; gen $n "$d, $STYLE" & i=$((i+1)); if (( i % 5 == 0 )); then wait; fi; done
wait; echo done > DONE
