## The pedal's screen in the editor's drawing (ADVANCED-EDITOR.md, "The pedal"): what it
## stands for when gear is picked on the drawing, and the tuner's look drawn there meanwhile.
## (The live screen is the simulator's or a connected pedal's: main.nim paints it.)

import ../../../src/icaptain/rules/parts

const
  SCREEN_BINDS* = [PEDAL_TUNER]
    ## The Pedal's parts the screen stands for while gear is picked: today its tuner. With
    ## more, the screen shows each one the pick takes in turn (`SCREEN_CYCLE_MS` each), and a
    ## click picks the one shown.
  SCREEN_CYCLE_MS* = 1500

proc bind_shown*(fits: seq[string], now_ms: float): string =
  ## Of the binds a pick takes (`fits`), the one the screen shows now ("": none).
  if fits.len == 0: "" else: fits[int(now_ms / SCREEN_CYCLE_MS) mod fits.len]

# --- the tuner's look (as the firmware draws it: `ui/render.nim`, build_tuner) ---------------------

type Ctx = ref object of RootObj   ## a canvas's 2D context

proc ctx_of(id: cstring): Ctx {.importjs: "((c) => c ? c.getContext('2d') : null)(icapById(#))".}
proc fresh(id: cstring): bool {.importjs: "((c) => !!c && !c.__icapLook && (c.__icapLook = true))(icapById(#))".}
proc fill_style(c: Ctx, s: cstring) {.importjs: "#.fillStyle = #".}
proc fill_rect(c: Ctx, x, y, w, h: float) {.importjs: "#.fillRect(#, #, #, #)".}
proc stroke_rect(c: Ctx, s: cstring, x, y, w, h: float) {.
  importjs: "((c, s, x, y, w, h) => { c.strokeStyle = s; c.lineWidth = 1; c.strokeRect(x, y, w, h); })(#, #, #, #, #, #)".}
proc fill_round(c: Ctx, x, y, w, h, r: float) {.
  importjs: "((c, x, y, w, h, r) => { c.beginPath(); c.roundRect ? c.roundRect(x, y, w, h, r) : c.rect(x, y, w, h); c.fill(); })(#, #, #, #, #, #)".}
proc clip_round(c: Ctx, x, y, w, h, r: float) {.
  importjs: "((c, x, y, w, h, r) => { c.save(); c.beginPath(); c.roundRect ? c.roundRect(x, y, w, h, r) : c.rect(x, y, w, h); c.clip(); })(#, #, #, #, #, #)".}
proc unclip(c: Ctx) {.importjs: "#.restore()".}
proc text_at(c: Ctx, s: cstring, font: cstring, x, y: float, align: cstring) {.
  importjs: "((c, s, f, x, y, a) => { c.font = f; c.textAlign = a; c.textBaseline = 'top'; c.fillText(s, x, y); })(#, #, #, #, #, #)".}

const
  FACE = "Montserrat, \"Helvetica Neue\", Arial, sans-serif"
  INK = "#e7eaf1"
  DIM = "#636d82"
  MUTED = "#8b93a7"
  SEP = "#262c3a"
  HEADER_GRAY = "#1c2230"
  OFF = "#ffb020"         # (T_OFF: a note off; T_GREEN in tune)
  BAND = "#10141c"
  STRIP_X = 12.0
  STRIP_W = 216.0
  PERIOD = 24.0           # the strobe's stripes repeat (STROBE_PERIOD)

proc paint_tuner*(id: cstring) =
  ## The tuner's screen into canvas `id` (240 x 240), once: E2 four cents flat, as the
  ## firmware draws a reading (its title bar, the note, the cents, the needle on its strip,
  ## the strobe), so a pick shows what the screen picks.
  if not fresh(id): return
  let c = ctx_of(id)
  if c == nil: return
  c.fill_style("#000"); c.fill_rect(0, 0, 240, 240)
  c.fill_style(HEADER_GRAY); c.fill_round(0, 0, 240, 26, 8); c.fill_rect(0, 8, 240, 18)
  c.fill_style(INK); c.text_at("Tuner", cstring("bold 14px " & FACE), 8, 6, "left")
  c.stroke_rect(MUTED, 206.5, 7.5, 24, 12)                  # the battery, on USB: gray
  c.fill_style(MUTED); c.fill_rect(209, 10, 18, 6); c.fill_rect(230, 10, 2, 5)
  c.fill_style(INK); c.text_at("E2", cstring("bold 40px " & FACE), 120, 40, "center")
  c.fill_style(OFF); c.text_at("-4 cents", cstring("18px " & FACE), 120, 94, "center")
  c.fill_style(SEP); c.fill_round(STRIP_X, 138, STRIP_W, 4, 2)
  c.fill_style(MUTED); c.fill_rect(119, 124, 2, 32)
  let half = STRIP_W / 2
  c.fill_style(OFF); c.fill_round(STRIP_X + half - 40 * half / 500 - 4, 126, 8, 28, 3)
  c.fill_style(BAND); c.fill_round(STRIP_X, 170, STRIP_W, 26, 4)
  c.clip_round(STRIP_X, 170, STRIP_W, 26, 4)
  c.fill_style(MUTED)
  for k in 0 ..< 11: c.fill_rect(STRIP_X + float(k) * PERIOD + 7 - PERIOD, 170, PERIOD / 2, 26)
  c.unclip()
  c.fill_style(DIM); c.text_at("Press to close", cstring("14px " & FACE), 120, 220, "center")
