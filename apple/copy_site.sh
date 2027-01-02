#!/bin/bash
# Copies the built editor into the app (its `site` folder), at the paths it has in the repo
# so its relative links work: web/editor/app/ and sim/web/ (the simulator's code and assets,
# which carry the firmware the editor updates a pedal to).
#
# First it rebuilds whatever is older than its sources, so an app build never carries an old
# editor or old firmware: the firmware (./build_pico.sh), then the simulator's files
# (sim/web/build.sh), then the editor (web/editor/build.sh). Xcode runs this with a bare PATH,
# so the tools come from the login shell's PATH. ICAP_SKIP_SITE_BUILD=1 copies without building.
set -euo pipefail
out="$1"
repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"

# Whether anything under the given paths is newer than `$1` (or `$1` is missing).
stale() {
  local target="$1"; shift
  [ -f "$target" ] || return 0
  [ -n "$(find "$@" -type f -newer "$target" \
            -not -path '*/build/*' -not -path '*/nimcache/*' -not -path '*/node_modules/*' \
            -not -path 'sim/web/assets/*' -not -name '.DS_Store' -print -quit 2>/dev/null)" ]
}

if [ "${ICAP_SKIP_SITE_BUILD:-0}" != 1 ]; then
  login_shell="$(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}')"
  if [ -x "${login_shell:-}" ]; then
    PATH="$(env -i HOME="$HOME" "$login_shell" -lc 'printf %s "$PATH"' 2>/dev/null):$PATH"
    export PATH
  fi
  uf2=csource/build/icaptain.uf2
  bundle=sim/web/sim.bundle.js
  editor=web/editor/app/app.js
  if stale "$uf2" src csource build_pico.sh tools/mkimage.py; then
    echo "note: the firmware is older than its sources: ./build_pico.sh"
    ./build_pico.sh > /dev/null
    touch "$uf2"
  fi
  if stale "$bundle" "$uf2" src sim/nemu sim/host sim/web sim/*.mjs; then
    echo "note: the simulator's files are older than their sources: sim/web/build.sh"
    sim/web/build.sh > /dev/null
    touch "$bundle"
  fi
  if stale "$editor" "$bundle" src web/editor/app web/editor/build.sh dsl/examples db/gear; then
    echo "note: the editor is older than its sources: web/editor/build.sh"
    web/editor/build.sh > /dev/null
    touch "$editor"
  fi
fi

for f in web/editor/app/index.html web/editor/app/panel.html web/editor/app/app.js web/editor/app/app.css \
         web/editor/app/pedal.js web/editor/app/drag.js web/editor/app/native.js sim/web/sim.bundle.js \
         web/icon.svg web/icon-180.png; do
  if [ ! -f "$repo/$f" ]; then echo "error: $f is missing: run web/editor/build.sh first" >&2; exit 1; fi
  mkdir -p "$out/$(dirname "$f")"
  cp "$repo/$f" "$out/$f"
done
mkdir -p "$out/sim/web/assets"
rsync -a --delete "$repo/sim/web/assets/" "$out/sim/web/assets/"
