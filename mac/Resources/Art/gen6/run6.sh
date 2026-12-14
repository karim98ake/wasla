#!/bin/zsh
gen() { codex exec --skip-git-repo-check -s workspace-write "Use your image generation tool to create ONE wide landscape image (widest format available): $2. Then copy the generated image into the current directory as $1.png. Do nothing else." > $1.log 2>&1 < /dev/null; }
COMMON="strictly monochrome: only shades of one single cobalt blue from near-black to bright white highlights, very HIGH CONTRAST (deep near-black shadows, glowing bright white highlights), fine dithered pixel-art texture like a risograph print, detailed and epic, the top 45% of the image is mostly calm dark night sky with a few stars (UI will sit there), the bottom 25% is dark calm water reflecting the scene (text will sit there), no text, no letters, no people"
gen stage-a "a small tropical island in the middle of a calm sea at night: a tall palm tree, a little white lighthouse with a glowing beam, rocks and lush plants, a full moon behind clouds; $COMMON" &
gen stage-b "the Kasbah of the Udayas in Rabat on its cliff above the sea at night, crenellated walls, the Hassan tower far away, palm trees, big billowing clouds lit by the moon; $COMMON" &
wait
touch DONE6
