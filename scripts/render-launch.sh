#!/bin/bash
# Optional offline regeneration on macOS with libpng and pkg-config.
# The iOS app uses the checked-in textures and has no runtime renderer dependency.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
svg=justnoiseradio/Assets.xcassets/jn_intro_logo.imageset/jn_intro_logo.svg
sed 's/width="397" height="79"/width="3176" height="632"/' "$svg" > "$work/wordmark.svg"
sips -s format png "$work/wordmark.svg" --out "$work/mask.png" > /dev/null
clang++ -O3 -ffast-math -std=c++17 scripts/launch-reflections.cpp -o "$work/render" $(pkg-config --cflags --libs libpng)
"$work/render" "$work/mask.png" "$work/chrome.png" "$work/rim.png"
for layer in chrome rim; do
    cp "$work/$layer.png" "justnoiseradio/Assets.xcassets/jn_launch_$layer.imageset/$layer@2x.png"
done
