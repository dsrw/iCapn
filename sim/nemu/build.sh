#!/usr/bin/env bash
# Build the Nim emulator: Nim -> C -> wasm with Homebrew's LLVM and wasi-libc
# (no emscripten), and natively.
#
#   sim/nemu/build.sh            # -> build/nemu.wasm
#   sim/nemu/build.sh native     # -> build/nemu-bench (CPU speed) and build/nemu-emu-bench
#                                #    (emu_bench.mjs's session and hashes, natively)
#
# Toolchain (macOS): brew install llvm lld wasi-libc wasi-runtimes binaryen
# Override the locations with LLVM=, LLD=, WASI_SYSROOT=, WASI_RT=.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BREW="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"
LLVM="${LLVM:-$BREW/opt/llvm/bin}"
LLD="${LLD:-$BREW/opt/lld/bin}"
WASI_SYSROOT="${WASI_SYSROOT:-$BREW/opt/wasi-libc/share/wasi-sysroot}"
WASI_RT="${WASI_RT:-$BREW/opt/wasi-runtimes/share/wasi-runtimes}"
mkdir -p "$ROOT/build"
cd "$HERE"

if [[ "${1:-wasm}" == native ]]; then
  for prog in bench emu_bench; do
    out="$ROOT/build/nemu-${prog//_/-}"
    nim c --hints:off -d:danger --panics:on --opt:speed --mm:arc --passC:-flto --passL:-flto \
      --nimcache:"$ROOT/build/nemu-native-cache-$prog" -o:"$out" $prog.nim
    echo ">> built: $out"
  done
  exit 0
fi

for need in "$LLVM/clang" "$LLD/wasm-ld" "$WASI_SYSROOT/include" "$WASI_RT"; do
  if [[ ! -e "$need" ]]; then
    echo "error: the wasm toolchain is missing ($need)." >&2
    echo "  macOS: brew install llvm lld wasi-libc wasi-runtimes binaryen" >&2
    echo "  elsewhere: set LLVM=, LLD=, WASI_SYSROOT=, WASI_RT= (sim/README.md)" >&2
    exit 1
  fi
done

T=--target=wasm32-wasip1
nim c --hints:off --warnings:off \
  --cpu:wasm32 --os:linux --cc:clang \
  --clang.exe:"$LLVM/clang" --clang.linkerexe:"$LLVM/clang" \
  -d:wasm --mm:arc -d:useMalloc --threads:off --noMain --exceptions:goto -d:noSignalHandler \
  -d:danger --panics:on --opt:speed \
  --passC:$T --passC:--sysroot="$WASI_SYSROOT" --passC:-resource-dir="$WASI_RT" --passC:-flto \
  --passC:-mbulk-memory --passC:-msimd128 \
  --passL:$T --passL:--sysroot="$WASI_SYSROOT" --passL:-resource-dir="$WASI_RT" --passL:-flto \
  --passL:-fuse-ld="$LLD/wasm-ld" --passL:-mexec-model=reactor \
  --passL:-Wl,-z,stack-size=1048576 --passL:-Wl,--initial-memory=33554432 \
  --passL:-Wl,--max-memory=2147483648 \
  --nimcache:"$ROOT/build/nemu-wasm-cache" -o:"$ROOT/build/nemu.wasm" api.nim
if command -v wasm-opt >/dev/null; then
  wasm-opt -O3 --enable-bulk-memory --enable-simd --enable-nontrapping-float-to-int \
    "$ROOT/build/nemu.wasm" -o "$ROOT/build/nemu.wasm"
fi
echo ">> built: $ROOT/build/nemu.wasm ($(wc -c < "$ROOT/build/nemu.wasm") bytes)"
