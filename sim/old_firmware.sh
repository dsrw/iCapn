#!/usr/bin/env bash
# Build the firmware image of an earlier commit, for the selftests that connect
# to a pedal running it (sim/dfu_selftest.mjs: the editor never updating a pedal
# on the first flash layout over SysEx; SYSEX-DFU.md). The default is the last
# build on the first layout (960 KB slots, protocol 10), before saved rigs.
#
#   sim/old_firmware.sh [rev]     -> build/old-firmware.uf2 (and build/old-firmware-<rev>.uf2)
#
# It builds in a temporary git worktree with this checkout's local.env, so it
# needs what build_pico.sh needs.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
REV="${1:-d64af7e}"
OUT="$ROOT/build"
mkdir -p "$OUT"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/icap-old-XXXXXX")"
cleanup() { git -C "$ROOT" worktree remove --force "$TMP/src" >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT
git -C "$ROOT" worktree add --detach "$TMP/src" "$REV" >/dev/null
[[ -f "$ROOT/local.env" ]] && cp "$ROOT/local.env" "$TMP/src/local.env"
(cd "$TMP/src" && ./build_pico.sh > "$TMP/build.log" 2>&1) || { tail -30 "$TMP/build.log"; exit 1; }
grep -q '>> built:' "$TMP/build.log" || { tail -30 "$TMP/build.log"; exit 1; }
cp "$TMP/src/csource/build/icaptain.uf2" "$OUT/old-firmware-$REV.uf2"
cp "$TMP/src/csource/build/icaptain.uf2" "$OUT/old-firmware.uf2"
echo ">> built: build/old-firmware.uf2 (from $REV)"
