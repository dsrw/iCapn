#!/bin/bash
# Copies the built editor into the app (its `site` folder), at the paths it has in the repo
# so its relative links work: web/editor/app/ and sim/web/ (the simulator's code and assets).
# Build them first: web/editor/build.sh (which needs sim/web/build.sh's output).
set -euo pipefail
out="$1"
repo="$(cd "$(dirname "$0")/.." && pwd)"
for f in web/editor/app/index.html web/editor/app/panel.html web/editor/app/app.js web/editor/app/app.css \
         web/editor/app/pedal.js web/editor/app/drag.js web/editor/app/native.js sim/web/sim.bundle.js \
         web/icon.svg web/icon-180.png; do
  if [ ! -f "$repo/$f" ]; then echo "error: $f is missing: run web/editor/build.sh first" >&2; exit 1; fi
  mkdir -p "$out/$(dirname "$f")"
  cp "$repo/$f" "$out/$f"
done
mkdir -p "$out/sim/web/assets"
rsync -a --delete "$repo/sim/web/assets/" "$out/sim/web/assets/"
