## The host build's hardware (`-d:sim_host`): the board's inputs and outputs as
## plain memory, which the host (the simulator's JS, through `sim/host/api.nim`)
## writes and reads between passes. `hal_host.nim` is the HAL over it and
## `display.nim` LVGL's display; neither knows what drives them.
##
## Single-threaded: the host and the firmware take turns, so nothing here is
## shared concurrently.

type
  HostIo* = object
    now_us*: uint64             ## the clock, advanced by the host
    # --- inputs -------------------------------------------------------------
    switches*: seq[bool]        ## footswitch levels (true = down)
    enc_delta*: int             ## encoder detents turned since the last read
    enc_pushed*: bool           ## encoder button level
    enc_presses*: int           ## button press edges since the last read
    exp_raw*: seq[int]          ## expression jacks, 12-bit ADC counts (0..4095)
    on_usb*: bool               ## USB power present (VBUS sense)
    battery_mv*: int            ## the pack's voltage (0: no pack)
    midi_in*: seq[uint8]        ## bytes in over USB, not yet read by the firmware...
    ctl_in*: seq[uint8]         ## ...and on its Controllers port (CONTROLLERS.md)
    # --- outputs ------------------------------------------------------------
    pixels*: seq[uint32]        ## every NeoPixel, 0xRRGGBB
    pixels_dirty*: bool         ## a pixel changed since the host last looked
    midi_out*: seq[uint8]       ## bytes out over USB, not yet taken by the host...
    ctl_out*: seq[uint8]        ## ...and on its Controllers port
    backlight*: int             ## display backlight, percent (recorded)
    charging*: bool             ## battery charge-enable (recorded)
    rebooted*: bool             ## the firmware asked for a restart
    serial*: string             ## CDC output (the hardware probe's report)
    # --- the display: the panel's memory ------------------------------------
    lcd_w*, lcd_h*: int
    fb*: seq[uint8]             ## RGBA, decoded as the emulator's ST7789 does
    fb_wire*: seq[uint8]        ## RGB565, two bytes a pixel in the panel's wire order
    fb_dirty*: bool             ## a flush since the host last took the frame
    areas*: seq[int16]          ## flushed rectangles since the host last took them (x1, y1, x2, y2)
    last_flush_us*: uint64
    # --- flash: the config and the rules program ----------------------------
    config*: string             ## the config blob (`config_io.config_blob`), "" = none
    rules*: seq[uint8]          ## the rules program, empty = none
    rigs*: seq[uint8]           ## the saved rigs' region (`rig_store.nim`; made when first used)
    live*: seq[uint8]           ## the kept state's region (`live_store.nim`; made when first used)
    unique_id*: array[8, uint8] ## the pedal's unique ID ("ICAPHOST" unless the host sets one)

var host_io*: HostIo

proc host_io_reset*(switches, pedals, pixels, lcd_w, lcd_h: int) =
  ## Size everything for a board; keeps the flash (config, rules, saved rigs, kept state).
  let config = host_io.config
  let rules = host_io.rules
  var rigs = move host_io.rigs
  var live = move host_io.live
  var id = host_io.unique_id
  if id == default(array[8, uint8]):
    for i, c in "ICAPHOST": id[i] = uint8(ord(c))
  host_io = HostIo(config: config, rules: rules, unique_id: id)
  host_io.rigs = move rigs
  host_io.live = move live
  host_io.switches = new_seq[bool](switches)
  host_io.exp_raw = new_seq[int](pedals)
  host_io.pixels = new_seq[uint32](max(1, pixels))
  host_io.on_usb = true
  host_io.battery_mv = 2600
  host_io.lcd_w = lcd_w
  host_io.lcd_h = lcd_h
  host_io.fb = new_seq[uint8](lcd_w * lcd_h * 4)
  for i in 0 ..< lcd_w * lcd_h: host_io.fb[i * 4 + 3] = 255   # black, opaque
  host_io.fb_wire = new_seq[uint8](lcd_w * lcd_h * 2)
  host_io.fb_dirty = true
