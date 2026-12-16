## Mirror mode on core1 (MIRROR.md): while an editor wants the pedal's screen,
## every pass core1 runs is recorded (`mirror`'s session) for core0 to send on.
## Here it's tied to core1's model, `UiApp`: a stream starts with a snapshot
## of it, and both ends start drawing over at that pass.

import ./[xcore, mirror, ui_core]
import ./ui/render

var app: ptr UiApp

proc take(kind: TakeKind, data: pointer) {.nimcall.} =
  if kind == TK_BEGIN:
    let t = cast[ptr uint32](data)[]
    if session_begin(app[], app[].view.board.name, t) == BR_SYNCED:
      render_reset()
      app[].start_over()
  else:
    session_take(kind, data)

proc start_mirroring*(ui: ptr UiApp) =
  ## Core1's passes are recorded whenever core0 says an editor wants them
  ## (`set_mirror_want`). Call before core1's first pass.
  app = ui
  recorder = Recorder(ring: addr mirror_ring)
  session = Session()
  rec_sink = take
  link_mode = LM_RECORD
