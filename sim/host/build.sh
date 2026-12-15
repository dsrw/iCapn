#!/usr/bin/env bash
# Build the host engine: the firmware's own code (both cores' loops, the UI and
# LVGL) over the host HAL (-d:sim_host), Nim -> C -> wasm with Homebrew's LLVM
# and wasi-libc, as nemu/build.sh builds the emulator. No CPU is emulated.
#
#   sim/host/build.sh     # -> build/host.wasm, and sim/web/host-data.mjs (it, base64)
#
# NIM_EXTRA passes extra Nim switches (e.g. NIM_EXTRA=-d:rules_demo, as for
# build_pico.sh). Toolchain: brew install llvm lld wasi-libc wasi-runtimes
# binaryen; override the locations with LLVM=, LLD=, WASI_SYSROOT=, WASI_RT=.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BREW="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
LLVM="${LLVM:-$BREW/opt/llvm/bin}"
LLD="${LLD:-$BREW/opt/lld/bin}"
WASI_SYSROOT="${WASI_SYSROOT:-$BREW/opt/wasi-libc/share/wasi-sysroot}"
WASI_RT="${WASI_RT:-$BREW/opt/wasi-runtimes/share/wasi-runtimes}"

for need in "$LLVM/clang" "$LLVM/llvm-ar" "$LLD/wasm-ld" "$WASI_SYSROOT/include" "$WASI_RT"; do
  if [[ ! -e "$need" ]]; then
    echo "error: the wasm toolchain is missing ($need)." >&2
    echo "  macOS: brew install llvm lld wasi-libc wasi-runtimes binaryen" >&2
    echo "  elsewhere: set LLVM=, LLD=, WASI_SYSROOT=, WASI_RT= (sim/README.md)" >&2
    exit 1
  fi
done

T=--target=wasm32-wasip1
CFLAGS=("$T" --sysroot="$WASI_SYSROOT" -resource-dir="$WASI_RT" -O2 -flto -w
        -DLV_CONF_INCLUDE_SIMPLE -I"$ROOT/vendor")
OBJ="$ROOT/build/host-lvgl"
mkdir -p "$OBJ"

# --- LVGL and the firmware's fonts -> build/host-lvgl/liblvgl.a (rebuilt per changed file)
echo ">> LVGL -> $OBJ/liblvgl.a"
sources=$(cd "$ROOT" && find vendor/lvgl/src -name '*.c'; echo csource/icap_font_bold_14.c; echo csource/icap_font_bold_18.c; echo csource/icap_font_bold_28.c; echo csource/icap_font_bold_40.c)
todo=()
objs=()
for src in $sources; do
  o="$OBJ/$(echo "$src" | tr / _).o"
  objs+=("$o")
  if [[ ! -f "$o" || "$ROOT/$src" -nt "$o" || "$ROOT/vendor/lv_conf.h" -nt "$o" ]]; then todo+=("$src"); fi
done
if (( ${#todo[@]} )); then
  printf '%s\n' "${todo[@]}" | (cd "$ROOT" && xargs -P "$(sysctl -n hw.ncpu 2>/dev/null || nproc)" -I{} \
    sh -c 'o="$0/$(echo "{}" | tr / _).o"; exec "$@" -c "{}" -o "$o"' "$OBJ" "$LLVM/clang" "${CFLAGS[@]}")
  rm -f "$OBJ/liblvgl.a"
fi
[[ -f "$OBJ/liblvgl.a" ]] || "$LLVM/llvm-ar" rcs "$OBJ/liblvgl.a" "${objs[@]}"

# --- the firmware -> build/host.wasm
echo ">> the firmware (-d:sim_host) -> build/host.wasm"
cd "$HERE"
nim c --hints:off --warnings:off \
  --cpu:wasm32 --os:linux --cc:clang \
  --clang.exe:"$LLVM/clang" --clang.linkerexe:"$LLVM/clang" \
  -d:wasm -d:sim_host -d:useLvgl -d:nimPreviewFloatRoundtrip \
  --mm:arc -d:useMalloc --threads:off --noMain --exceptions:goto -d:noSignalHandler \
  -d:release --opt:speed \
  --passC:$T --passC:--sysroot="$WASI_SYSROOT" --passC:-resource-dir="$WASI_RT" --passC:-flto \
  --passC:-I"$ROOT/vendor" \
  --passL:$T --passL:--sysroot="$WASI_SYSROOT" --passL:-resource-dir="$WASI_RT" --passL:-flto \
  --passL:-fuse-ld="$LLD/wasm-ld" --passL:-mexec-model=reactor \
  --passL:-Wl,-z,stack-size=1048576 --passL:-Wl,--initial-memory=8388608 \
  --passL:-Wl,--max-memory=268435456 \
  --passL:"$OBJ/liblvgl.a" \
  ${NIM_EXTRA:-} \
  --nimcache:"$ROOT/build/host-wasm-cache" -o:"$ROOT/build/host.wasm" api.nim
if command -v wasm-opt >/dev/null; then
  wasm-opt -O3 --enable-bulk-memory --enable-nontrapping-float-to-int --enable-sign-ext \
    --enable-mutable-globals "$ROOT/build/host.wasm" -o "$ROOT/build/host.wasm"
fi
echo ">> built: $ROOT/build/host.wasm ($(wc -c < "$ROOT/build/host.wasm") bytes)"

echo ">> embedding it -> sim/web/host-data.mjs"
cd "$ROOT/sim"
node --input-type=module -e "import{readFileSync,writeFileSync}from'fs';writeFileSync('web/host-data.mjs','export const HOST_WASM_B64 = \"'+readFileSync('../build/host.wasm').toString('base64')+'\";\n')"
