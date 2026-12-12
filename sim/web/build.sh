#!/usr/bin/env bash
# Build the browser simulator bundle (web/sim.bundle.js) from the sim firmware.
#
# Prereq: sim/icaptain-sim.uf2 must exist — build it from the icaptain root with:
#   ./build_pico.sh
#
# This embeds that uf2 as base64 (web/uf2-data.mjs) and bundles the driver +
# rp2040js into a single self-contained IIFE, then builds the page itself
# (web/sim_page.nim -> web/sim.js, with the shared pedal from ../web/pedal).
# The generated files are gitignored; re-run this after rebuilding the firmware
# (or the Nim emulator, which is bundled when ../build/nemu.wasm exists).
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

if [[ -f ../build/nemu.wasm ]]; then
  echo ">> embedding the Nim emulator (../build/nemu.wasm) -> web/nemu-data.mjs"
  node --input-type=module -e "import{readFileSync,writeFileSync}from'fs';writeFileSync('web/nemu-data.mjs','export const NEMU_WASM_B64 = \"'+readFileSync('../build/nemu.wasm').toString('base64')+'\";\n')"
else
  echo ">> no ../build/nemu.wasm (sim/nemu/build.sh makes it): the page runs rp2040js only"
  echo 'export const NEMU_WASM_B64 = "";' > web/nemu-data.mjs
fi

echo ">> bundling -> web/sim.bundle.js"
node_modules/.bin/esbuild web/sim-entry.mjs --bundle --format=iife --platform=browser --outfile=web/sim.bundle.js

echo ">> the page (Nim + Karax) -> web/sim.js, and the shared pedal styles"
nim js -d:release --hints:off --warnings:off --path:../web/vendor/karax -o:web/sim.js web/sim_page.nim
cp ../web/pedal/pedal.css web/pedal.css

ls -la web/sim.bundle.js web/sim.js
echo ">> done. Open web/index.html in a browser, or publish web/{index.html,sim.bundle.js,sim.js,pedal.css}."
