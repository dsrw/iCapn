#!/usr/bin/env bash
# Build the browser simulator bundle (web/sim.bundle.js) from the sim firmware.
#
# Prereq: sim/icaptain-sim.uf2 must exist — build it from the icaptain root with:
#   source /Volumes/Data/scott/opt/picoenv.sh && ICAP_SIM=1 ./build_pico.sh
#
# This embeds that uf2 as base64 (web/uf2-data.mjs) and bundles the driver +
# rp2040js into a single self-contained IIFE the page loads. Both generated
# files are gitignored; re-run this after rebuilding the firmware.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE/.."

if [[ ! -f icaptain-sim.uf2 ]]; then
  echo "error: sim/icaptain-sim.uf2 not found." >&2
  echo "  build it first: (from icaptain/) ICAP_SIM=1 ./build_pico.sh" >&2
  exit 1
fi

echo ">> embedding uf2 -> web/uf2-data.mjs"
node --input-type=module -e "import{readFileSync,writeFileSync}from'fs';writeFileSync('web/uf2-data.mjs','export const UF2_B64 = \"'+readFileSync('icaptain-sim.uf2').toString('base64')+'\";\n')"

echo ">> bundling -> web/sim.bundle.js"
node_modules/.bin/esbuild web/sim-entry.mjs --bundle --format=iife --platform=browser --outfile=web/sim.bundle.js

ls -la web/sim.bundle.js
echo ">> done. Open web/index.html in a browser, or publish web/{index.html,sim.bundle.js}."
