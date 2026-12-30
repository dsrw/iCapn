#!/usr/bin/env bash
# Build the firmware image of an earlier commit, for the selftests that connect
# to a pedal running it (sim/dfu_selftest.mjs, SYSEX-DFU.md). The default is the
# last build before the slots could move (protocol 14: the slot record's first
# format, its bootloader without a version), which the editor updates over
# SysEx; `first-layout` names the last build on the first flash layout (960 KB
# slots, protocol 10, before saved rigs), which it never does; `slots-640` the
# last build with 640 KB slots (the layout a pedal updated before 576 KB slots
# has), which the editor shrinks. Where the build makes them, slot B's image and
# the updater come too (build/<name>-b.bin, build/<name>-updater.bin), so a
# test can put that firmware in slot B as an update would. Where the commit has
# them, its upload (sim/connect_bridge.nim, as its editor uploads a document:
# build/<name>-bridge.js) and its example rigs (build/<name>-examples/) come
# too, so a test saves rigs on that firmware as its own editor made them (in its
# config's layout, whatever this checkout's is).
#
#   sim/old_firmware.sh [rev [name]]   -> build/<name>.uf2 (and build/<name>-<rev>.uf2)
#   sim/old_firmware.sh                -> build/old-firmware.uf2, from 0d6e962
#   sim/old_firmware.sh d64af7e first-layout   -> build/first-layout.uf2
#   sim/old_firmware.sh 7bd4f49 slots-640      -> build/slots-640.uf2, -b.bin, -updater.bin
#
# It builds in a temporary git worktree with this checkout's local.env, so it
# needs what build_pico.sh needs.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
REV="${1:-0d6e962}"
NAME="${2:-old-firmware}"
OUT="$ROOT/build"
mkdir -p "$OUT"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/icap-old-XXXXXX")"
cleanup() { git -C "$ROOT" worktree remove --force "$TMP/src" >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT
git -C "$ROOT" worktree add --detach "$TMP/src" "$REV" >/dev/null
[[ -f "$ROOT/local.env" ]] && cp "$ROOT/local.env" "$TMP/src/local.env"
(cd "$TMP/src" && ./build_pico.sh > "$TMP/build.log" 2>&1) || { tail -30 "$TMP/build.log"; exit 1; }
grep -q '>> built:' "$TMP/build.log" || { tail -30 "$TMP/build.log"; exit 1; }
cp "$TMP/src/csource/build/icaptain.uf2" "$OUT/$NAME-$REV.uf2"
cp "$TMP/src/csource/build/icaptain.uf2" "$OUT/$NAME.uf2"
[[ -f "$TMP/src/csource/build/icaptain_b.bin" ]] && cp "$TMP/src/csource/build/icaptain_b.bin" "$OUT/$NAME-b.bin"
[[ -f "$TMP/src/csource/build/icap_updater.bin" ]] && cp "$TMP/src/csource/build/icap_updater.bin" "$OUT/$NAME-updater.bin"
if [[ -f "$TMP/src/sim/connect_bridge.nim" ]]; then
  (cd "$TMP/src" && nim js -d:nodejs -d:release --hints:off --warnings:off -o:"$OUT/$NAME-bridge.js" \
    sim/connect_bridge.nim > "$TMP/bridge.log" 2>&1) || { tail -30 "$TMP/bridge.log"; exit 1; }
  rm -rf "$OUT/$NAME-examples"
  cp -R "$TMP/src/dsl/examples" "$OUT/$NAME-examples"
fi
echo ">> built: build/$NAME.uf2 (from $REV)"
