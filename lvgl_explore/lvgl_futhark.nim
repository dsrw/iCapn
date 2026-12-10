## P3 exploration: futhark-generated LVGL binding (SPEC §14).
##
## Goal: de-risk whether futhark can parse LVGL 8.3's macro-heavy headers and
## produce a Nim binding that COMPILES, WITHOUT the display hardware (the ST7789
## flush callback stays a stub pending the screen SPI pins from the probe).
##
## This is an exploration artifact, not part of the firmware build.
##
## Reproduce:
##   nimble install -y futhark        # 0.16.1 used here (needs libclang)
##   cd lvgl_explore
##   nim c -c --mm:orc --maxLoopIterationsVM:1000000000 lvgl_futhark.nim
##
## OUTCOME (2026-12-07) — futhark does NOT cleanly bind LVGL 8.3; we fall back to
## the hand-written lvgl.nim (SPEC §14's own plan). How far it got:
##   1. futhark/opir parsed the ENTIRE LVGL 8.3.11 tree once given a C sysroot
##      (sysPath below) and emitted a 21,960-line binding (lvgl_generated.nim).
##   2. The large AST overran Nim's compile-time VM loop cap — needs
##      --maxLoopIterationsVM:1e9 (finding #1: LVGL is big enough to strain the
##      futhark macro).
##   3. It then fails to compile: `undeclared identifier lv_color_t_570426403`.
##      Root cause: LVGL's macro-conditional `lv_color_t` union appears under two
##      libclang USRs, so futhark mangles it to two hashes (_399 and _403); its
##      name-based "already declared, not redeclaring" dedup guard
##      (futhark.nim:199) keeps _399 (the public `lv_color_t` alias) but drops
##      _403, leaving 95 references to _403 dangling. 390 types hit that dedup
##      guard; lv_color_t is the first to dangle and likely not the last.
##   4. The documented escape hatch (a renameCallback returning the plain name
##      with overloading off, see `noHash` below) did NOT fix it — the hash still
##      appears at the reference sites.
## Fixing would need per-type retype/forward/post-patching of the generated file,
## re-done on every LVGL/config change — not clean. So: extend lvgl.nim by hand,
## wrapping only the ~6 widgets v1 uses (label/list/bar/arc/led/img + disp/draw
## buf + flush), which is small and stable.
##
## futhark drives libclang (opir) over `lvgl/lvgl.h` with LV_CONF_INCLUDE_SIMPLE
## so our vendored vendor/lv_conf.h is picked up.

import std/os, futhark

const vendor = currentSourcePath().parentDir.parentDir / "vendor"
# Give opir's clang a C sysroot for <stdint.h> etc. For the de-risking parse we
# use the host macOS SDK; the real ARM binding should instead point at the
# arm-none-eabi newlib include dir (same type shapes, so this parse is valid).
const sdkInc = "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk/usr/include"

# Make the generated C (and this compile) see lv_conf.h + the LVGL tree.
{.passC: "-DLV_CONF_INCLUDE_SIMPLE".}
{.passC: "-I" & vendor.}

proc noHash(name: string, kind: SymbolKind, partof: string,
            overloading: var bool): string =
  ## Unify futhark's hash-suffixed duplicates: LVGL's macro-conditional types
  ## (notably `lv_color_t`) appear under two libclang USRs, so futhark mangles
  ## them to `lv_color_t_570426399` / `_570426403` and its name-based dedup guard
  ## then leaves the second hash's references dangling. Returning the plain name
  ## with overloading off collapses the duplicates onto one declaration.
  overloading = false
  name

importc:
  define "LV_CONF_INCLUDE_SIMPLE"
  sysPath sdkInc                                    # <stdint.h>, <stddef.h>...
  path vendor                                       # for "lv_conf.h"
  outputPath vendor & "/../lvgl_explore/lvgl_generated.nim"
  renameCallback noHash
  "lvgl/lvgl.h"

# Smoke: name a few symbols the binding must expose for render.nim. If these
# resolve, the macro-heavy headers produced a usable binding.
proc smoke() =
  discard lv_init
  discard lv_label_create
  discard lv_obj_clean
  discard lv_bar_set_value
  discard lv_disp_draw_buf_init

when isMainModule:
  smoke()
