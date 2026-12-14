#!/bin/zsh
STYLE="cute 16-bit pixel-art game icon, chunky crisp pixels, warm palette with Moroccan touches, soft top-left light, consistent with a pixel-art orange tabby cat mascot, centered, fills about 80% of the frame, on a perfectly flat solid pure magenta #FF00FF background, no shadow, no ground, no text, no letters, no logos"
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE square image: $2. Then copy the generated PNG into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
gen i-home "a small cozy Moroccan house with a green-tiled roof and a glowing lantern by the door, $STYLE" &
gen i-clip "a clipboard with a pinned paper note and a small heart sticker, $STYLE" &
gen i-files "an open cardboard tray box with photos and a document sticking out, $STYLE" &
gen i-tools "a little red toolbox with a wrench and a pencil, $STYLE" &
gen i-cam "a retro camera with a big lens and a tiny red record light, $STYLE" &
wait
gen i-agents "a friendly small robot head with glowing orange eyes and a tiny antenna spark, $STYLE" &
gen i-quran "a closed green Quran book with gold geometric border resting on a wooden rahla book stand, respectful, $STYLE" &
gen i-settings "a brass gear with a small screwdriver, $STYLE" &
gen i-msg "two overlapping green and white chat speech bubbles with three dots, generic, $STYLE" &
gen i-mail "a cream envelope with a red wax seal and a small notification dot, $STYLE" &
wait
gen bg-day "Wide panoramic banner, 21:9, pixel-art scene of a Moroccan medina rooftop at golden afternoon: terracotta walls, green tiled roofs, potted plants, a sleeping orange cat on a ledge, soft clouds, warm light, calm and beautiful, plenty of empty sky in the upper half for text, 16-bit pixel art, crisp, no text, no people" &
gen bg-night "Wide panoramic banner, 21:9, pixel-art scene of a Moroccan medina rooftop at night: deep indigo sky with stars and a crescent moon, glowing lanterns, a minaret silhouette, an orange cat looking at the moon, calm and beautiful, plenty of empty sky in the upper half for text, 16-bit pixel art, crisp, no text, no people" &
wait
echo done > DONE
