#!/usr/bin/env bash
# iCap'n device (RP2040) build.
#
# Replicates piconim's three steps, but adds -d:pico and the ARM cross switches
# so the SAME codebase builds for the device without disturbing the native host
# build (nimble test / nimble host). See PICO_BUILD.md.
#
#   1. nim c -c -d:pico <cross switches>  ->  csource/build/nimcache/*.c
#      (and the bootloader, src/icap_boot.nim -> csource/build/nimcache_boot/*.c)
#   2. generate csource/imports.cmake     ->  Nim lib include path + SDK libs
#   3. cmake configure (first run) + make  ->  the app linked for each slot, and
#      the bootloader (SYSEX-DFU.md)
#   4. tools/mkimage.py                    ->  csource/build/icaptain.uf2: the
#      bootloader, slot A and the slot record, what a pedal's flashed with by
#      hand; csource/build/icaptain_{a,b}.bin are the slot images, and
#      icap_updater.bin the updater (SYSEX-DFU.md, "Growing the slots")
#
# Extra Nim switches: NIM_EXTRA, e.g. NIM_EXTRA=-d:rules_demo (the sim runs
# the demo pedal's rules program when flash holds none).
# The slots' size is src/icaptain/dfu/layout.nim's ICAP_SLOT_KB (one line);
# ICAP_SLOT_KB=704 overrides it for one build. ICAP_BUILD_DIR builds elsewhere
# than csource/build (and leaves sim/ alone), e.g. a second firmware for the
# selftests: ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh
#
# Requires:  PICO_SDK_PATH set (Pico SDK 2.1.1) and arm-none-eabi-gcc on PATH.
#            Put machine-specific setup in ./local.env (gitignored); it is
#            sourced automatically if present, e.g.
#              export PICO_SDK_PATH=$HOME/src/pico-sdk
#              export PATH=$HOME/opt/arm-gnu-toolchain/bin:$PATH
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"
# shellcheck disable=SC1091
[[ -f local.env ]] && source local.env

MAIN=icaptain
BUILD="${ICAP_BUILD_DIR:-csource/build}"
NIMCACHE="$BUILD/nimcache"
SLOT_KB="${ICAP_SLOT_KB:-$(grep -o 'ICAP_SLOT_KB {.intdefine: "icap_slot_kb".} = [0-9]*' src/icaptain/dfu/layout.nim | grep -o '[0-9]*$')}"
[[ -n "$SLOT_KB" ]] || { echo "error: no ICAP_SLOT_KB in src/icaptain/dfu/layout.nim" >&2; exit 1; }
echo ">> slots of $SLOT_KB KB"

# ONE image runs on hardware AND in the rp2040js simulator: at boot the firmware
# probes for a second core (core1_try_launch) and runs dual-core on silicon
# or single-core (inline render on core0) under a one-core emulator. So there is
# no separate sim build — the device .uf2 is copied to sim/icaptain-sim.uf2 at the
# end for the sim tooling to load.
if [[ -z "${PICO_SDK_PATH:-}" ]]; then
  echo "error: PICO_SDK_PATH not set (export it, or put it in ./local.env)" >&2
  exit 1
fi

# --- 1. Nim -> C -----------------------------------------------------------
# -d:pico flips config.nims into the device branch (cross switches live there
# too, so this is self-consistent); we also pass them explicitly for clarity.
echo ">> nim c -c -d:pico ./src/$MAIN.nim"
# --panics:on: a Defect (an index out of range, a nil) ends the program where it
# happens (Nim's exit, the SDK's _exit, a breakpoint with no debugger: a hard
# fault, recovery.nim's isr_hardfault) instead of unwinding as an exception
# nothing catches. No unwinding code after every call: 33 KB smaller.
nim c -c \
  -d:pico --panics:on \
  -d:useLvgl \
  --cpu:arm --os:any \
  --mm:atomicArc -d:useMalloc -d:checkAbi \
  --threads:off --opt:size -d:release \
  --nimcache:"$NIMCACHE" \
  --hints:off \
  -d:icap_slot_kb="$SLOT_KB" \
  ${NIM_EXTRA:-} \
  "./src/$MAIN.nim"

# The bootloader: the same switches, without LVGL; plain ARC (one core).
echo ">> nim c -c -d:pico -d:icap_boot ./src/icap_boot.nim"
nim c -c \
  -d:pico -d:icap_boot \
  --cpu:arm --os:any \
  --mm:arc -d:useMalloc \
  --threads:off --opt:size -d:release \
  --nimcache:"$BUILD/nimcache_boot" \
  --hints:off \
  ./src/icap_boot.nim

# The updater: one core, no LVGL, plain ARC.
echo ">> nim c -c -d:pico -d:icap_updater ./src/icap_updater.nim"
nim c -c \
  -d:pico -d:icap_updater \
  --cpu:arm --os:any \
  --mm:arc -d:useMalloc \
  --threads:off --opt:size -d:release \
  --nimcache:"$BUILD/nimcache_updater" \
  --hints:off \
  -d:icap_slot_kb="$SLOT_KB" \
  ./src/icap_updater.nim

# CMake GLOBs every .c in the nimcaches, so drop any this build didn't generate
# (a module no longer imported leaves its .c behind, and linking it can clash).
prune_nimcache() {
  python3 - "$1" "$2" <<'PY'
import json, os, sys
cache, main = sys.argv[1], sys.argv[2]
keep = {os.path.basename(c[0]) for c in json.load(open(os.path.join(cache, main + ".json")))["compile"]}
for f in os.listdir(cache):
    if f.endswith(".c") and f not in keep and f != main + ".c":
        os.remove(os.path.join(cache, f)); print(">> pruned stale", f)
PY
}
prune_nimcache "$NIMCACHE" "$MAIN"
prune_nimcache "$BUILD/nimcache_boot" icap_boot
prune_nimcache "$BUILD/nimcache_updater" icap_updater

# piconim renames @m<main>.c -> <main>.c; the CMake GLOB picks up every .c, so
# the rename is cosmetic. Do it anyway for parity / readability.
if [[ -f "$NIMCACHE/@m$MAIN.c" ]]; then
  mv -f "$NIMCACHE/@m$MAIN.c" "$NIMCACHE/$MAIN.c"
fi

# --- 2. imports.cmake ------------------------------------------------------
# nimbase.h lives in the Nim lib dir. Locate it from the nim binary.
NIMBASE="$(dirname "$(dirname "$(readlink -f "$(command -v nim)" 2>/dev/null || command -v nim)")")/lib"
if [[ ! -f "$NIMBASE/nimbase.h" ]]; then
  # Fallback: scan `nim dump` output.
  NIMBASE="$(nim dump 2>&1 | tr ' ' '\n' | grep -E '/lib$' | while read -r d; do
    [[ -f "$d/nimbase.h" ]] && echo "$d" && break; done)"
fi
if [[ ! -f "$NIMBASE/nimbase.h" ]]; then
  echo "error: could not locate nimbase.h (Nim lib path)" >&2
  exit 1
fi
echo ">> nimbase.h at $NIMBASE"

# The pico-sdk libraries iCap'n links. TinyUSB (device, host for gear mode, board) is NOT auto-
# detected by include-scanning, so it is listed explicitly here.
PICO_LIBS="pico_stdlib pico_unique_id hardware_pio hardware_adc hardware_pwm hardware_spi hardware_clocks hardware_uart hardware_dma hardware_watchdog tinyusb_device tinyusb_host tinyusb_board"

mkdir -p "$BUILD"
cat > "$BUILD/imports.cmake.new" <<EOF
# Generated by build_pico.sh — do not edit.
set(NIMBASE_DIR "$NIMBASE")
set(ICAP_SLOT_KB $SLOT_KB)
function(link_imported_libs name)
  target_link_libraries(\${name} $PICO_LIBS)
endfunction()
EOF
if ! cmp -s "$BUILD/imports.cmake.new" "$BUILD/imports.cmake"; then mv "$BUILD/imports.cmake.new" "$BUILD/imports.cmake"; else rm "$BUILD/imports.cmake.new"; fi

# --- 2b. the build id ------------------------------------------------------
# What the image is built from, hashed: the Nim-generated C, our C sources and
# the build files. The same source builds the same id; the editor compares the
# id a pedal reports (INFO) with the firmware it carries (csource/icap_build.c).
VERSION="$(grep -o 'FIRMWARE_VERSION\* = \[[^]]*\]' src/icaptain/core.nim | sed "s/'u8//g" | grep -o '[0-9][0-9]*' | tr '\n' ' ')"
read -r V_MAJOR V_MINOR V_PATCH _ <<<"$VERSION 0 0 0"
BUILD_ID="$( { ls "$NIMCACHE"/*.c | LC_ALL=C sort | xargs cat
               cat csource/*.c csource/*.h csource/*.pio csource/CMakeLists.txt vendor/lv_conf.h
               echo "slots $SLOT_KB"
               echo "$PICO_SDK_PATH" | sed 's:.*/::'; } | shasum -a 256 | cut -c1-8)"
mkdir -p "$BUILD"
cat > "$BUILD/icap_build.h.new" <<EOF
// Generated by build_pico.sh — do not edit.
#define ICAP_BUILD_ID 0x${BUILD_ID}u
#define ICAP_VERSION_MAJOR $V_MAJOR
#define ICAP_VERSION_MINOR $V_MINOR
#define ICAP_VERSION_PATCH $V_PATCH
extern const unsigned char icap_build_tag[16];
EOF
# Only touch it when it changes, so make doesn't rebuild for nothing.
if ! cmp -s "$BUILD/icap_build.h.new" "$BUILD/icap_build.h"; then mv "$BUILD/icap_build.h.new" "$BUILD/icap_build.h"; else rm "$BUILD/icap_build.h.new"; fi
echo ">> build id $BUILD_ID (version $V_MAJOR.$V_MINOR.$V_PATCH)"

# --- 3. CMake configure (first run) + make ---------------------------------
if [[ ! -f "$BUILD/CMakeCache.txt" ]]; then
  echo ">> cmake configure (first run; compiles the SDK — this is slow)"
  cmake -S csource -B "$BUILD" -DPICO_SDK_PATH="$PICO_SDK_PATH"
fi
rm -f csource/imports.cmake   # (where it was before: the build directory has it now)

# Touch CMakeLists so the GLOB of nimcache is re-evaluated (piconim does this).
touch csource/CMakeLists.txt

echo ">> make"
make -C "$BUILD" -j"$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"

# --- 4. the image: bootloader, slot A, the slot record ----------------------
python3 tools/mkimage.py --slot-kb "$SLOT_KB" "$BUILD/icap_boot.bin" "$BUILD/${MAIN}_a.bin" "$BUILD/${MAIN}_b.bin" \
  "$BUILD/icap_updater.bin" "$BUILD/$MAIN.uf2"

echo ""
echo ">> built: $BUILD/$MAIN.uf2"
ls -la "$BUILD/$MAIN.uf2"

# Same image for the simulator — copy it where the sim tooling loads it, with
# slot B's image and the updater, which the editor carries besides
# (sim/web/pack.mjs). Not for a build elsewhere (ICAP_BUILD_DIR).
if [[ -z "${ICAP_BUILD_DIR:-}" ]]; then
  mkdir -p sim
  cp "$BUILD/$MAIN.uf2" sim/icaptain-sim.uf2
  cp "$BUILD/${MAIN}_b.bin" sim/icaptain-sim-b.bin
  cp "$BUILD/icap_updater.bin" sim/icap-updater.bin
  echo ">> sim uf2: sim/icaptain-sim.uf2 (identical to the device image), sim/icaptain-sim-b.bin, sim/icap-updater.bin"
fi
