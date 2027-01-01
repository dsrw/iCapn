## iCap'n firmware entry point.
##
## Clean-room MIT Nim firmware for the PaintAudio MIDI Captain (RP2040),
## replacing MIDI Captain MAX.
##
## The work is split by core:
## - core0 (`io_core`): switches, encoder, pedals, the engine, MIDI, LEDs,
##   battery, config saves. The real-time path; never waits on the UI.
## - core1 (`ui_core`): navigation, editing, the config, drawing.
## They share nothing but what `xcore` carries: input events, log entries and a
## status block one way; the config and the UI state the other.
##
## One image runs both ways: dual-core on silicon (and in the simulator with
## its second core on), and single-core under a one-core emulator (the
## simulator's default off, or stock rp2040js), where core0 runs one pass of
## each loop in turn.
## On the ESP32-S3 (`-d:esp32`, ESP32-S3.md) both loops run in one FreeRTOS
## task, one pass each in turn (the single-core path): the boards are headless,
## so the UI pass is cheap. On the host build `main` runs a short smoke test
## and exits.

import icaptain/[boards, factory, engine, io_core, ui_core, xcore, ui_mirror]
import icaptain/models/board
import icaptain/ui/[render, lvgl]

when defined(pico):
  import icaptain/hal/pico/[cores, sdk, usb, flash]

  const
    PACE_US = 4000'u32
      ## core0's loop cadence when idle (it parks in WFI between). Anything
      ## latency-critical wakes it sooner: USB and the encoder are IRQ-driven
      ## and the footswitch pins raise a wake-only IRQ. On the cadence: radio
      ## UART polling, pedal sampling (250 Hz), and core1's config and commands.
    CORE1_MAX_PARK_MS = 30'u32
      ## core1's longest park (= LV_DISP_DEF_REFR_PERIOD), so timed UI (the hold
      ## ring, popups) stays current.

  var
    g_io: IoApp      ## core0's
    g_ui: UiApp      ## core1's (built on core0 before core1 starts)
    g_dual_core: bool

  proc now_ms(): uint32 = uint32(time_us_64() div 1000)

  proc ui_pass(last_tick: var uint32, framed: bool) =
    ## One UI pass, on whichever core runs the UI: feed LVGL its clock, update
    ## the UI, redraw if needed.
    let t = now_ms()
    if last_tick != 0 and t > last_tick: lv_tick_inc(t - last_tick)
    last_tick = t
    if g_ui.tick(t):
      if framed: render_frame_begin()
      g_ui.draw()
      discard lv_timer_handler()   # flush before marking the frame done, so
      if framed: render_frame_done()  # the backlight only lights after it

  proc core1_entry() =
    ## core1: owns LVGL and the panel (all LVGL calls stay on one core).
    init_display()
    var last_tick = 0'u32
    while true:
      # Read the epoch before the pass: anything core0 sends after it moves the
      # epoch, so the wait below falls straight through.
      let seen = render_epoch()
      ui_pass(last_tick, framed = true)
      # LVGL is pumped every wake (animations, pending invalidations), then
      # core1 parks until its next timer is due or core0 sends something.
      let due_ms = lv_timer_handler()
      core1_wait(min(due_ms, CORE1_MAX_PARK_MS), seen)

  proc setup(board: Board) {.noinline.} =
    ## Everything built before the loop. (IoApp and UiApp are built in place:
    ## each is several KB, and a temporary of either on core0's 8 KB stack
    ## overflows it.)
    # The Clovis Comet rig is the first-run default; a config saved in flash
    # replaces it.
    g_io.init(board, factory_rig())
    g_ui.init(board, g_io.engine.config)
    xcore_init(g_io.engine.config)
    # Mirror mode (MIRROR.md): core1's passes are recorded while an editor
    # wants to show its screen (core0 sends them on).
    start_mirroring(addr g_ui)
    # Launch the UI on core1 if there is one (silicon); otherwise (a one-core
    # emulator) run it on core0 after each I/O pass.
    g_dual_core = core1_try_launch(core1_entry)
    if not g_dual_core: init_display()

elif defined(esp32):
  import icaptain/hal/esp32/glue

  const PACE_MS = 4'u32
    ## The pedal task's cadence when idle (as the Pico's core0). A footswitch
    ## edge, MIDI in (USB, BLE) or a USB event wakes it sooner.

  var
    g_io: IoApp      ## built in place, as on the Pico (each is several KB)
    g_ui: UiApp

  proc setup(board: Board) {.noinline.} =
    g_io.init(board, factory_rig())
    g_ui.init(board, g_io.engine.config)
    xcore_init(g_io.engine.config)
    start_mirroring(addr g_ui)     # (a headless board's mirror records nothing to show)

proc main() =
  let board = DEFAULT_BOARD
  when defined(esp32):
    # Called from the pedal task (esp32/main/icap_esp_main.c, through NimMain).
    icap_esp_log("iCap'n: " & board.name & "\n")
    setup(board)
    while true:
      discard g_io.tick()
      let t = uint32(icap_esp_time_us() div 1000)
      if g_ui.tick(t): g_ui.draw()
      g_io.apply_backlight()
      let due = g_io.clock_due_us()       # (the MIDI clock out: its next tick, to the ms)
      let left = if due < 0: int64(PACE_MS) else: (due - int64(icap_esp_time_us())) div 1000
      icap_esp_wait_ms(uint32(clamp(left, 0'i64, int64(PACE_MS))))
  elif defined(pico):
    setup(board)
    # The simulator has no USB: MIDI goes through RAM there, with one core or two.
    if in_simulator(): sim_tap_on()
    idle_init(PACE_US)
    var wake_mask = 0'u32                 # footswitch edges end the WFI at once
    for p in g_io.hal.board.switches:
      if p.is_known and p < 32: wake_mask = wake_mask or (1'u32 shl uint32(p))
    idle_wake_on_pins(wake_mask)
    var last_tick = 0'u32
    var drawn = false
    while true:
      if g_io.tick() and g_dual_core:
        render_mark_dirty()               # wake core1
      if g_dual_core:
        drawn = render_first_frame()
      else:
        ui_pass(last_tick, framed = false)
        discard lv_timer_handler()
        drawn = true
      if drawn: g_io.apply_backlight()
      let due = g_io.clock_due_us()       # (the MIDI clock out: woken for its next tick)
      if due >= 0: idle_wake_at(uint64(due))
      idle_wait()                         # park until the next pace tick or IRQ
  else:
    # Host smoke run: boot both sides, pass a few events through, exit.
    var io = IoApp.init(board, factory_rig())
    var ui = UiApp.init(board, io.engine.config)
    xcore_init(io.engine.config)
    for t in [0'u32, 10]:
      discard io.tick()
      if ui.tick(t): ui.draw()
    io.hal.sw_down[0] = true
    discard io.tick()
    io.hal.sw_down[0] = false
    discard io.tick()
    discard ui.tick(20)
    stdout.write "iCap'n host build booted; board=" & io.hal.board.name & "\n"
    stdout.write "events logged: " & $ui.view.log.len & "\n"

when is_main_module:
  main()
