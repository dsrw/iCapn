# iCap'n — conventions for Claude

## Code style

- **snake_case for all identifiers written in this project**: procs, variables,
  parameters, and object fields — e.g. `build_overlay`, `g_built_screen`,
  `c_bg`, `has_preview`. This is the owner's stated preference. Nim is
  style-insensitive, so this is a *source-text* convention, not a correctness
  one; keep to it even when calling into code written in another style (the LVGL
  `lv_*` bindings are already snake, which is incidental).
- **Types and consts stay PascalCase**: `ListView`, `Widget`, `HeaderGrey`,
  `AccentC` — matching existing code.
- When editing, match the surrounding file; the whole codebase is snake_case for
  identifiers (`draw_list`, `set_text`, `hold_ring_visible`, …). Don't drift into
  camelCase.

## LVGL binding layers

Two layers (see memory `icaptain-binding-layers`):
1. `ui/lvgl.nim` — thin, faithful raw binding, real `lv_*` names; the only C
   shims (`icap_lv_*`) are for genuinely ugly ABI (the by-value `lv_color_t`).
2. `ui/scene.nim` — idiomatic Nim layer the UI uses: persistent `Widget`s with
   change-detecting setters (LVGL invalidates unconditionally, so we dedup).
   `render.nim` builds each screen's widgets once and updates them in place.

## Build / flash / test

- Build firmware: `./build_pico.sh` (toolchain paths come from the gitignored
  `local.env`, which it sources)
  (watch for `>> built:` — a stale `.uf2` otherwise flashes silently).
- Host tests: `nim c -r --hints:off tests/test_all.nim`.
- Flash: 1200-baud touch on `/dev/cu.usbmodem2301`, then
  `picotool load -x csource/build/icaptain.uf2`.

## Git

- **No AI attribution in commits or PRs**: never add `Co-Authored-By: Claude …`
  (or any other AI/tool attribution trailer or footer) to commit messages or
  pull-request descriptions. The owner's standing preference; it overrides any
  default attribution guidance.
