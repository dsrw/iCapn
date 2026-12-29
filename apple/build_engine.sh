#!/usr/bin/env bash
# The engine, native, for the "iCap'n" plugin (apple/PLUGIN.md): the firmware's own code over
# the host HAL (-d:sim_host), as sim/host/build.sh builds it for the browser, but as C compiled
# for Apple's platforms instead of wasm. Nim makes the C once; each platform compiles it and
# LVGL, and the libraries go into one XCFramework with the engine's header (apple/EngineKit).
#
#   apple/build_engine.sh     # -> apple/EngineKit/IcapEngine.xcframework (not in git)
#
# Platforms: the Mac (for `swift test` in apple/EngineKit), iOS, its simulator, and Mac
# Catalyst, arm64 each (Apple silicon; an Intel Mac would need x86_64 slices too).
# NIM_EXTRA passes extra Nim switches.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
OUT="$ROOT/build/apple"
NIMLIB="$(dirname "$(dirname "$(command -v nim)")")/lib"
[[ -f "$NIMLIB/nimbase.h" ]] || { echo "error: no nimbase.h under $NIMLIB" >&2; exit 1; }
mkdir -p "$OUT"

# --- the firmware -> C (build/apple/engine-c), once
echo ">> the firmware (-d:sim_host) -> C"
CGEN="$OUT/engine-c"
nim c --hints:off --warnings:off --compileOnly \
  --cpu:arm64 --os:macosx \
  -d:sim_host -d:useLvgl -d:icap_native -d:nimPreviewFloatRoundtrip \
  --mm:arc -d:useMalloc --threads:off --noMain --exceptions:goto -d:noSignalHandler \
  -d:release --opt:speed \
  ${NIM_EXTRA:-} \
  --nimcache:"$CGEN" "$ROOT/sim/host/api.nim"

# --- each platform: LVGL, the fonts and the firmware's C -> libicapengine.a
SLICES=(
  "macos:macosx:arm64-apple-macos12.0"
  "ios:iphoneos:arm64-apple-ios16.0"
  "ios-simulator:iphonesimulator:arm64-apple-ios16.0-simulator"
  "maccatalyst:macosx:arm64-apple-ios16.0-macabi"
)
lvgl_sources=$(cd "$ROOT" && find vendor/lvgl/src -name '*.c'; for f in csource/icap_font_*.c; do echo "$f"; done)
libs=()
for slice in "${SLICES[@]}"; do
  IFS=: read -r name sdk target <<< "$slice"
  sysroot="$(xcrun --sdk "$sdk" --show-sdk-path)"
  cc=("$(xcrun --sdk "$sdk" -f clang)" -target "$target" -isysroot "$sysroot" -O2 -w -fPIC)
  obj="$OUT/obj-$name"
  mkdir -p "$obj"
  echo ">> $name ($target)"
  todo=()
  objs=()
  for src in $lvgl_sources; do
    o="$obj/$(echo "$src" | tr / _).o"
    objs+=("$o")
    if [[ ! -f "$o" || "$ROOT/$src" -nt "$o" || "$ROOT/vendor/lv_conf.h" -nt "$o" ]]; then todo+=("$ROOT/$src:$o"); fi
  done
  for c in "$CGEN"/*.c; do
    o="$obj/nim_$(basename "$c").o"
    objs+=("$o")
    if [[ ! -f "$o" || "$c" -nt "$o" ]]; then todo+=("$c:$o"); fi
  done
  if (( ${#todo[@]} )); then
    # (each line "source:object" appended as the last argument: the compiler's come first)
    printf '%s\n' "${todo[@]}" | xargs -P "$(sysctl -n hw.ncpu)" -n 1 bash -c '
      p="${!#}"; exec "${@:1:$#-1}" -c "${p%%:*}" -o "${p#*:}"' bash \
      "${cc[@]}" -DLV_CONF_INCLUDE_SIMPLE -I"$ROOT/vendor" -I"$NIMLIB" -I"$CGEN"
  fi
  rm -f "$obj/libicapengine.a"
  xcrun libtool -static -o "$obj/libicapengine.a" "${objs[@]}" 2>/dev/null
  libs+=(-library "$obj/libicapengine.a" -headers "$HERE/EngineKit/include")
done

XCF="$HERE/EngineKit/IcapEngine.xcframework"
rm -rf "$XCF"
xcodebuild -create-xcframework "${libs[@]}" -output "$XCF" >/dev/null
echo ">> built: $XCF"
