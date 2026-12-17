#!/usr/bin/env bash
# Build the browser simulator from the sim firmware: what the simulator page
# (web/index.html) and the editor (../web/editor/app/) load.
#
# Prereq: sim/icaptain-sim.uf2 must exist — build it from the icaptain root with:
#   ./build_pico.sh
#
# Builds the Nim emulator (nemu/build.sh -> ../build/nemu.wasm; it needs the wasm
# toolchain, see sim/README.md) and the host engine (host/build.sh ->
# ../build/host.wasm: the firmware's own code, no CPU emulated), then (web/pack.mjs):
#   web/sim.bundle.js       the code (sim-entry.mjs bundled: IcapSim, IcapSimLoader,
#                           IcapLink, IcapMirror, IcapFirmware); no binaries in it
#   web/assets/             what it fetches as needed, each named by its content:
#     host.<hash>.wasm        the host engine (the editor's, at load; the mirror's)
#     nemu.<hash>.wasm        the emulator (the simulator page's, at load; ?engine=nemu)
#     firmware.<hash>.json    the firmware carried: version, build, slots, its parts
#     fw-<offset>.<hash>.gz   its flash, a gzipped file per run (boot, slot A, slot B,
#                             the slot record): an update fetches one slot's, the
#                             emulator all but the slot it doesn't run, a download
#                             all (made back into the uf2, byte for byte)
# and the page itself (web/sim_page.nim -> web/sim.js, with the shared pedal from
# ../web/pedal). The generated files are gitignored; re-run this after rebuilding
# the firmware or an engine. tools/stage_site.mjs publishes them (with the editor):
# .github/workflows/pages.yml.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE/.."

if [[ ! -f icaptain-sim.uf2 ]]; then
  echo "error: sim/icaptain-sim.uf2 not found." >&2
  echo "  build it first: (from icaptain/) ./build_pico.sh" >&2
  exit 1
fi
rm -f web/uf2-data.mjs web/nemu-data.mjs web/host-data.mjs   # (what the bundle embedded before)

echo ">> the Nim emulator -> ../build/nemu.wasm"
nemu/build.sh

echo ">> the host engine (the firmware built to wasm) -> ../build/host.wasm"
host/build.sh

echo ">> the files -> web/assets/, and the code -> web/sim.bundle.js"
node web/pack.mjs

echo ">> the page (Nim + Karax) -> web/sim.js, and the shared pedal styles"
nim js -d:release --hints:off --warnings:off --path:../web/vendor/karax -o:web/sim.js web/sim_page.nim
cp ../web/pedal/pedal.css web/pedal.css

ls -la web/sim.bundle.js web/sim.js
echo ">> done. Serve the repo (python3 tools/serve.py) and open /sim/web/; tools/stage_site.mjs publishes it."
